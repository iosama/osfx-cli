# Jobs, schedules and workflows

Docs: https://osfx.dev/docs/guide/jobs, https://osfx.dev/docs/guide/workflows

## Scheduled: one instance runs each time

`osfx add jobs`, then `osfx make:job SendDigest`.

```csharp
public sealed class SendDigest(AppDb db) : IJob
{
    public async Task RunAsync(CancellationToken ct) { /* take everything due, not just today's */ }
}
```

```csharp
// Program.cs
builder.Services.AddScheduledJob<SendDigest>("0 3 * * *");   // daily, 03:00 UTC
builder.AddOsfxScheduling<AppDb>();
// in OnModelCreating, keeping base.OnModelCreating(model): model.MapOsfxScheduling();  then a migration
```

Failed or missed runs are not repeated.

## Repeated: every instance, with a pause between runs

Implement `IRecurringJob` (`TimeSpan Interval`, `RunAsync`), register with `builder.Services.AddRecurringJob<T>()`. Each run has its own scope.

- Several instances run at once: take a bounded batch, reuse the flow the endpoint uses, and on `DbUpdateConcurrencyException` detach the entity and move on.
- Stop the batch when a dependency is down. Failures are logged and counted (`osfx.job.failures`); the schedule continues.

Test either: `await app.RunJob<SendDigest>()`.

## Workflows (sagas)

`osfx make:saga <Name>` (needs messaging).

```csharp
public sealed class Onboarding : OsfxSaga            // not Saga
{
    public string Id { get; set; } = "";

    public static (Onboarding, OnboardingTimedOut) Start(StartOnboarding message) =>
        (new Onboarding { Id = message.Id }, new OnboardingTimedOut(message.Id));

    public void Handle(CompleteOnboarding message) => MarkCompleted();
    public void Handle(OnboardingTimedOut message) => MarkCompleted();

    public static void NotFound(CompleteOnboarding message) { }   // one per handled message (OSFX024)
    public static void NotFound(OnboardingTimedOut message) { }
}

public sealed record StartOnboarding(string Id);
public sealed record CompleteOnboarding(string Id);
public sealed record OnboardingTimedOut(string Id) : TimeoutMessage(TimeSpan.FromDays(1));
```

Map a `DbSet` and key in the DbContext, then `osfx make:migration`. A message finds its saga by `[SagaIdentity]`, `<Saga>Id`, `SagaId` or `Id`. Test a timeout with `bus.InvokeAsync(timeout)`, not by waiting.
