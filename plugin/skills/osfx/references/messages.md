# Messages (Osfx.Messaging)

- Work that must happen after the request and not be lost goes in a message, never in a fire-and-forget task.
- Publish: take `IDbContextOutbox<AppDb>`, change `outbox.DbContext`, `await outbox.PublishAsync(msg)`, then `await outbox.SaveChangesAndFlushMessagesAsync(ct)` (OSFX014). Ids are assigned by the class, so they can go in the message before saving.
- Handle: `osfx make:handler <Area>/<Name> --message <Type>`: a `[WolverineHandler]` static class, returns `Task` (OSFX015), never calls `SaveChanges`.
- Handlers run at least once: make them safe to repeat. Not a mediator: endpoints never use `IMessageBus` or `InvokeAsync` (OSFX013).
- Test: `await app.Services.WaitForMessages(() => client.Post...)`, then assert the effect.
