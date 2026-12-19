# Jobs

<!-- description: Run scheduled (cron) and recurring jobs in your app: once across instances, with overlap protection, catch-up and tests. -->

Work your app does on its own: send a digest each morning, expire holds, sweep old data.

| You need | Use | Runs |
|---|---|---|
| A time of day, once however many instances there are | `IJob` + `AddScheduledJob` | When the cron expression says, on one instance |
| Something repeated often | `IRecurringJob` + `AddRecurringJob` | Every interval, on every instance |

For work caused by a request, [publish a message](messaging.md) instead.

**You need:** an app from `osfx new Shop`. The steps below delete notes older than 30 days, every night.

## 1. Add the battery

```bash
osfx add jobs
```

It adds `builder.AddOsfxScheduling<AppDb>();` to `Program.cs`, `model.MapOsfxScheduling();` to `AppDb`, and the `ScheduledRuns` migration.

`dotnet run` uses SQLite, which does not apply migrations. Stop the app and delete the database (all local data is lost):

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
```

## 2. Write the job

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

In `Program.cs`, with `using Shop.Jobs;`:

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("0 3 * * *");   // 03:00 UTC
```

Cron expressions have five fields (minute, hour, day, month, weekday), or six starting with seconds. The time zone is UTC unless you give one:

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("0 7 * * 1-5", TimeZoneInfo.FindSystemTimeZoneById("Europe/London"));
```

[crontab.guru](https://crontab.guru) explains an expression.

## 4. Check it

Tests have jobs turned off, so you run one yourself, with a clock you move. `tests/Shop.Tests/Features/Notes/PurgeOldNotesTests.cs`:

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

```bash
osfx check
```

`RunJob` runs the job now, whatever its schedule, without claiming an occurrence. A [tenant job](tenancy.md#jobs) is run for every active tenant with `RunJob<TenantJobRunner<TJob>>()`.

## Common errors

| You see | Fix |
|---|---|
| Startup: `... is scheduled, which needs somewhere to record each run` | Call `builder.AddOsfxScheduling<AppDb>()` |
| Startup: `... is already scheduled; one schedule per job.` | Register the job once |
| Startup: an exception from the cron parser | Fix the expression |
| Log: `was skipped: the run could not be recorded` | The database is unreachable, or the `OsfxScheduledRuns` table is missing |
| Log: `was skipped: the previous run is still going` | Expected, see [no overlap](#no-overlap) |

## What "once" means

Every instance wakes at the due time and tries to record the run; the one that succeeds runs it.

- A run that **fails** is not repeated. Neither is one cut off by a restart.
- A time that comes due while the previous run is **still going**, on any instance, is skipped and logged.
- Times that pass while the **app is down** are skipped, unless you ask to [catch up](#catching-up).
- If the database is unreachable at the due time, the occurrence is skipped and logged.

So write the job to take everything that is due, not only today's. When each item must happen, have the job [publish a message](messaging.md) per item: messages are retried.

### No overlap

A run takes a lock in the same table that records the runs (`OsfxScheduledRuns`). The running instance renews it while it works, so a job can take hours. If the instance dies, the lock lapses after the lease (10 minutes) and the next occurrence runs.

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("*/5 * * * *", configure: o =>
{
    o.WithoutOverlapping = true;                 // the default; false lets runs overlap
    o.Lease = TimeSpan.FromMinutes(30);          // how long a dead run keeps the lock
});
```

### Catching up

By default time the app was down is missed. With `CatchUp`, a starting instance runs the most recent occurrence it missed, once however many there were. A job that never ran before has nothing to catch up.

```csharp
builder.Services.AddScheduledJob<PurgeOldNotes>("0 8 * * *", configure: o => o.CatchUp = true);
```

A job is recorded by its full type name. Renaming or moving the class loses that history.

**Upgrading an app** that had the table before the lock existed: run `osfx make:migration JobLocks`; the lock adds a column.

## Recurring

For something repeated often. It needs no table and no battery:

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

```csharp
builder.Services.AddRecurringJob<SweepNotes>();
```

The interval is measured from the end of one run to the start of the next. Every instance runs it, so:

- Take a bounded batch and let the next run pick up the rest.
- Make each item safe when two instances take it. On `DbUpdateConcurrencyException`, detach that entity and continue.
- When a dependency is down, stop the batch and wait for the next run.

## Both kinds

- Each run gets its own DI scope, so inject scoped services (`DbContext`) directly.
- A failed run is logged, counted (`osfx.job.failures`) and traced (`osfx.job <Name>`); the schedule continues.
- `Osfx:Jobs:Enabled=false` turns all jobs off (`OsfxTestApp` does this).
