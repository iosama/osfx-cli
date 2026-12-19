# Messages

Docs: https://osfx.dev/docs/guide/messaging

Work that must happen after the request and not be lost is a message, never a fire-and-forget task. `osfx add messaging`.

```csharp
// In Handle, with IDbContextOutbox<AppDb> outbox (using Wolverine.EntityFrameworkCore).
outbox.DbContext.Add(order);
await outbox.PublishAsync(new OrderPlaced(order.Id));   // ids are assigned by the class, so usable before saving
await outbox.SaveChangesAndFlushMessagesAsync(ct);      // without it nothing is sent (OSFX014)
```

```csharp
// osfx make:handler Orders/NotifyWarehouse --message OrderPlaced
[WolverineHandler]                                      // using Wolverine.Attributes
public static class NotifyWarehouse
{
    public static Task Handle(OrderPlaced message, AppDb db, CancellationToken ct) => ...; // no SaveChanges: saved on return
}
```

- Handlers run at least once: make them safe to repeat. They return `Task` (OSFX015).
- A handler may call another service directly (no transaction is open; no `[NonTransactional]`). Send an idempotency key made from the message; throw to retry. Own delays: `m.Policies.OnException<T>().ScheduleRetry(...)` in `AddOsfxMessaging`.
- Not a mediator: endpoints never use `IMessageBus` or `InvokeAsync` (OSFX013).
- Failed messages: `app.MapOsfxDeadLetters("policy")` maps them under `/admin/dead-letters`; in code `IDeadLetterAdmin` (`SummaryAsync`, `ListAsync`, `ReplayAsync`, `DiscardAsync`). Don't query `wolverine_dead_letters`.
- Test: [testing](testing.md).
