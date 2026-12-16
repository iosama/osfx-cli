# Jobs

Work a service does on its own: send a digest each morning, expire holds, sweep stale data.

| You need | Use | Runs |
|---|---|---|
| A time of day, once however many instances there are | `IJob` + `AddScheduledJob` | When the cron expression says, on one instance |
| Something repeated often | `IRecurringJob` + `AddRecurringJob` | Every interval, on every instance |

For work caused by a request, [publish a message](messaging.md) instead.

## Scheduled

```bash
osfx make:job SendDigest
```

```csharp
public sealed class SendDigest(AppDb db, IMailer mail) : IJob
{
    public async Task RunAsync(CancellationToken ct) { ... }
}
```

```csharp
builder.AddOsfxScheduling<AppDb>();
builder.Services.AddScheduledJob<SendDigest>("0 7 * * 1-5", TimeZoneInfo.FindSystemTimeZoneById("Europe/London"));
```

Once per app, add the table and a migration:

```csharp
protected override void OnModelCreating(ModelBuilder model)
{
    base.OnModelCreating(model);   // keeps Identity's tables
    model.MapOsfxScheduling();
}
```

```bash
osfx make:migration ScheduledRuns
```

Cron expressions have five fields (minute, hour, day, month, weekday), or six starting with seconds. The time zone is UTC unless you give one. A bad expression, a missing store or a job scheduled twice stops the app at startup. [crontab.guru](https://crontab.guru) explains an expression.

### What "once" means

Every instance wakes at the due time and tries to record the run; the one that succeeds runs it.

- A run that **fails** is not repeated. Neither is one cut off by a restart.
- A time that comes due while the previous run is **still going**, on any instance, is skipped and logged (a warning). See [no overlap](#no-overlap).
- Times that pass while the **app is down** are skipped, unless you ask to [catch up](#catching-up).
- If the database is unreachable at the due time, the occurrence is skipped and logged.

So write the job to take everything that is due ("unsent digests"), not only today's. When each item must happen, have the job [publish a message](messaging.md) per item: messages are retried.

### No overlap

A run takes a lock in the same table that records the runs (`OsfxScheduledRuns`). While it holds it, an occurrence that comes due on any instance is skipped, so a slow nightly job never runs twice at once. The running instance renews the lock while it works, so a job can take hours; if the instance dies, the lock lapses after the lease (10 minutes) and the next occurrence runs.

```csharp
builder.Services.AddScheduledJob<Rebuild>("*/5 * * * *", configure: o =>
{
    o.WithoutOverlapping = true;                 // the default; false lets runs overlap
    o.Lease = TimeSpan.FromMinutes(30);          // how long a dead run keeps the lock
});
```

### Catching up

By default time the app was down is simply missed. With `CatchUp`, the first thing a starting instance does is run the most recent occurrence it missed, once however many there were (the other instances don't run it again: it is claimed like any occurrence). A job that never ran before has nothing to catch up.

```csharp
builder.Services.AddScheduledJob<SendDigests>("0 8 * * *", configure: o => o.CatchUp = true);
```

**Upgrading an app** that already has the table: run `osfx make:migration JobLocks`; the lock adds a column.

## Recurring

```csharp
public sealed class ExpireHoldsJob(HoldsDb db, ILedger ledger, TimeProvider clock) : IRecurringJob
{
    public TimeSpan Interval => TimeSpan.FromSeconds(30);

    public async Task RunAsync(CancellationToken ct)
    {
        var expired = await db.Holds.Where(...).Take(100).ToListAsync(ct);
        foreach (var hold in expired) { ... }
    }
}

builder.Services.AddRecurringJob<ExpireHoldsJob>();
```

The interval is measured from the end of one run to the start of the next. Every instance runs it, so make it safe to:

- Take a bounded batch and let the next run pick up the rest.
- Reuse the same flow the endpoint uses (aggregate method plus idempotent external call), so rules stay in one place.
- On `DbUpdateConcurrencyException`, detach that entity and continue: another instance handled it.
- When a dependency is down, stop the batch and wait for the next run.

## Both

- Each run gets its own DI scope, so inject scoped services (DbContext) directly.
- A failed run is logged, counted (`osfx.job.failures`) and traced (`osfx.job <Name>`); the schedule continues.
- `Osfx:Jobs:Enabled=false` turns all jobs off (tests do this).

## Testing

```csharp
app.Clock.Advance(TimeSpan.FromMinutes(11));
await app.RunJob<ExpireHoldsJob>();
```

`RunJob` runs the job now, whatever its schedule, without claiming an occurrence. A [tenant job](tenancy.md#jobs) is run for every active tenant with `RunJob<TenantJobRunner<TJob>>()`.
