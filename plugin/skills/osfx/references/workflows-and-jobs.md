# Workflows, schedules and background jobs

- Workflows: `osfx make:saga <Name>`; derive from `OsfxSaga` (not `Saga`), `static Start(Msg)` returns `(Saga, TimeoutMsg)`, instance `Handle(Msg)` + `MarkCompleted()`, and a `static void NotFound(Msg)` for every handled message (OSFX024). Map a `DbSet` + key in the DbContext, then `osfx make:migration`. A message finds its saga by `[SagaIdentity]`, `<Saga>Id`, `SagaId` or `Id`. Test timeouts by `bus.InvokeAsync(timeout)`, not by waiting.
- Schedules: `osfx make:job <Name>` (`IJob`) + `builder.Services.AddScheduledJob<Name>("0 3 * * *")` + `builder.AddOsfxScheduling<AppDb>()` and `model.MapOsfxScheduling()`. One instance runs each time; failed or missed runs are not repeated, so take everything due. Frequent sweeps on every instance: `IRecurringJob`.

- Recurring work is a class implementing `IRecurringJob` (`Interval`, `RunAsync`), registered with `builder.Services.AddRecurringJob<TJob>()`. Each run gets its own scope; inject the DbContext directly.
- Assume several instances run the job at once: take a bounded batch, reuse the same flow the endpoint uses (aggregate method + ledger call with idempotency key), and on `DbUpdateConcurrencyException` detach the entity and move on.
- Stop the batch when a dependency is down; the next run continues. Failures are logged and counted (`osfx.job.failures`); the schedule keeps going.
