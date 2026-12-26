# Jobs

<!-- description: Run scheduled (cron) and recurring jobs in your app: once across instances, with overlap protection, catch-up and tests. -->

Jobs are work your app does on its own, such as sending a morning digest, expiring holds, or deleting old data. Pick the kind that matches your schedule:

| You need | Use | Runs |
|---|---|---|
| A time of day, once, regardless of the instance count | `IJob` + `AddScheduledJob` | When the cron expression says, on one instance |
| Repetition at a short interval | `IRecurringJob` + `AddRecurringJob` | Every interval, on every instance |

For work caused by a request, [publish a message](messaging.md) instead.

**You need:** an app from `osfx new Shop`. The steps below delete notes older than 30 days, every night.

## 1. Add the battery

One command adds the module:

```bash
osfx add jobs
```

It adds the `Osfx.Jobs` package, `builder.AddOsfxScheduling<AppDb>();` to `Program.cs`, `model.MapOsfxScheduling();` to `AppDb`, and the `ScheduledRuns` migration.

`dotnet run` uses SQLite, which doesn’t apply migrations. Stop the app and delete the database. You’ll lose all local data:

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
```

## 2. Write the job

Generate the job class:

```bash
osfx make:job PurgeOldNotes
```

Fill in `src/Shop/Jobs/PurgeOldNotes.cs`:

```csharp
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Jobs;

/// <summary>Runs once per scheduled time, on one instance. A run that fails is not repeated: take what is due, not just today's.</summary>
public sealed class PurgeOldNotes(AppDb db, TimeProvider clock) : IJob
{
    public Task RunAsync(CancellationToken ct)
    {
        var before = clock.GetUtcNow().UtcDateTime.AddDays(-30);
        return db.Notes.Where(n => n.CreatedAt < before).ExecuteDeleteAsync(ct);
    }
}
```

## 3. Schedule it

Register the job with a cron expression in `Program.cs`, with `using Shop.Jobs;`:

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("0 3 * * *");   // 03:00 UTC
```

Cron expressions have five fields (minute, hour, day, month, weekday), or six starting with seconds. The time zone is UTC unless you give one:

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("0 7 * * 1-5", TimeZoneInfo.FindSystemTimeZoneById("Europe/London"));
```

To decode an expression, paste it into [crontab.guru](https://crontab.guru).

## 4. Check it

Tests have jobs turned off, so you run one yourself, with a clock you move. Add `tests/Shop.Tests/Features/Notes/PurgeOldNotesTests.cs`:

```csharp
using System.Net;
using System.Security.Claims;
using Shop.Jobs;

namespace Shop.Tests.Features.Notes;

public class PurgeOldNotesTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Note(Guid Id);

    [Fact]
    public async Task A_month_old_note_is_removed()
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        var created = await client.PostAsJsonAsync(Routes.CreateNote(), new { title = "Old" });
        var id = (await created.Content.ReadFromJsonAsync<Note>())!.Id;

        app.Clock.Advance(TimeSpan.FromDays(31));
        await app.RunJob<PurgeOldNotes>();

        Assert.Equal(HttpStatusCode.NotFound, (await client.GetAsync(Routes.ShowNote(id))).StatusCode);
    }
}
```

Run the check:

```bash
osfx check
```

`RunJob` runs the job now, whatever its schedule, without claiming an occurrence. To run a [tenant job](tenancy.md#jobs) for every active tenant, call `RunJob<TenantJobRunner<TJob>>()`.

## Common errors

Match the startup error or log message to its fix:

| You see | Fix |
|---|---|
| Startup: `... is scheduled, which needs somewhere to record each run` | Call `builder.AddOsfxScheduling<AppDb>()` |
| Startup: `... is already scheduled; one schedule per job.` | Register the job once |
| Startup: an exception from the cron parser | Fix the expression |
| Log: `was skipped: the run could not be recorded` | The database is unreachable, or the `OsfxScheduledRuns` table is missing |
| Log: `was skipped: the previous run is still going` | Expected, see [no overlap](#no-overlap) |

## What “once” means

Every instance wakes at the due time and tries to record the run; the one that succeeds runs it.

That guarantee has these limits:

- A run that fails isn’t repeated, and neither is one cut off by a restart
- A time that comes due while the previous run is still going, on any instance, is skipped and logged
- Times that pass while the app is down are skipped, unless you ask to [catch up](#catching-up)
- If the database is unreachable at the due time, the occurrence is skipped and logged

So write the job to take everything that’s due, not only today’s. When each item must happen, have the job [publish a message](messaging.md) per item, because messages are retried.

### No overlap

A lock stops a new run from starting while the previous one works. The lock lives in the table that records the runs (`OsfxScheduledRuns`). The running instance renews it, so a job can take hours. If the instance dies, the lock lapses after the lease (10 minutes) and the next occurrence runs.

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("*/5 * * * *", configure: o =>
{
    o.WithoutOverlapping = true;                 // the default; false lets runs overlap
    o.Lease = TimeSpan.FromMinutes(30);          // how long a dead run keeps the lock
});
```

### Catching up

By default, the job misses occurrences that passed while the app was down. With `CatchUp`, a starting instance runs the most recent missed occurrence, and runs it once even if it missed several. A job that never ran before has nothing to catch up.

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("0 8 * * *", configure: o => o.CatchUp = true);
```

Osfx records a job by its full type name. Renaming or moving the class loses that history.

If you’re upgrading an app that had the table before the lock existed, run `osfx make:migration JobLocks`. The lock adds a column.

## Recurring

Use a recurring job for work that repeats at a short interval. It needs no table and no battery:

```csharp
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Jobs;

public sealed class SweepNotes(AppDb db, TimeProvider clock) : IRecurringJob
{
    public TimeSpan Interval => TimeSpan.FromSeconds(30);

    public Task RunAsync(CancellationToken ct)
    {
        var before = clock.GetUtcNow().UtcDateTime.AddDays(-30);
        return db.Notes.Where(n => n.CreatedAt < before).OrderBy(n => n.CreatedAt).Take(100).ExecuteDeleteAsync(ct);
    }
}
```

Register it in `Program.cs`:

```csharp
builder.Services.AddRecurringJob<SweepNotes>();
```

The interval runs from the end of one run to the start of the next. Every instance runs the job, so follow these rules:

- Take a bounded batch and let the next run pick up the rest.
- Make each item safe when two instances take it. On `DbUpdateConcurrencyException`, detach that entity and continue.
- When a dependency is down, stop the batch and wait for the next run.

## Both kinds

Scheduled and recurring jobs share this behavior:

- Each run gets its own dependency injection (DI) scope, so inject scoped services (`DbContext`) directly.
- A failed run is logged, counted (`osfx.job.failures`) and traced (`osfx.job <Name>`); the schedule continues.
- `Osfx:Jobs:Enabled=false` turns all jobs off (`OsfxTestApp` does this).
