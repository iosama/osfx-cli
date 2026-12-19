# Files, mail, cache and live events

## Files

Docs: https://osfx.dev/docs/guide/files, https://osfx.dev/docs/use-cases/upload-a-file

`osfx add files`. Inject `IFileStore files`.

```csharp
[Endpoint("PUT", "/orders/{id:guid}/receipt")]
[Access(Access.Authenticated)]
public static class SetOrderReceipt
{
    [Fails(422, "file_too_large", "file_type_not_allowed", "file_empty", "file_infected")]
    public static async Task<Results<NoContent, NotFound, ProblemHttpResult>> Handle(
        Guid id, IFormFile file, AppDb db, IFileStore files, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct); // ownership before storing
        if (order is null)
            return TypedResults.NotFound();

        await using var content = file.OpenReadStream();
        var saved = await files.SaveAsync("receipts", content, file.ContentType, FileRules.Pdf(maxBytes: 1024 * 1024), ct);
        return saved switch                     // a switch expression with both cases, no _ arm
        {
            StoredFile stored => await ReplaceAsync(order, stored, db, files, ct),
            FileRefused refused => Problem.Rule(refused.Code, refused.Detail),
        };
    }

    private static async Task<NoContent> ReplaceAsync(Order order, StoredFile stored, AppDb db, IFileStore files, CancellationToken ct)
    {
        var old = order.ReceiptKey;
        order.ReceiptKey = stored.Key;
        await db.SaveChangesAsync(ct);
        if (old is not null)
            await files.DeleteAsync(old, ct);   // only after the new key is saved
        return TypedResults.NoContent();
    }
}
```

- Store the key; hand out `files.TemporaryUrlAsync(key, lifetime, ct)`. Never accept a key or folder from the request. Never `.DisableAntiforgery()` an upload. Delete the file when you delete the row.
- Direct uploads: `CreateUploadAsync` returns a ticket (the client PUTs the bytes), then `CompleteUploadAsync(yourStoredKey, rules)` checks and deletes bad files.
- Virus scan: `ConnectionStrings:clamav` or your own `IFileScanner`.
- Tests: set `OsfxFiles.PathKey` to a temporary folder in `ConfigureSettings`.

## Mail

Docs: https://osfx.dev/docs/guide/mail

`osfx add mail`. Send from a message handler, not an endpoint: `await mailer.SendAsync(new Email(to, subject, text), ct);` (`IMailer`). Tests: register a `RecordingMailer` as `IMailer` and read `Sent`.

## Cache

Docs: https://osfx.dev/docs/guide/caching

`osfx add cache`. Inject `HybridCache cache`.

```csharp
var count = await cache.GetOrCreateAsync($"orders:{user.UserId()}",          // user id in the key (OSFX022)
    async token => await db.Orders.OwnedBy(user).CountAsync(token),
    tags: ["orders"], cancellationToken: ct);
await cache.RemoveByTagAsync("orders", ct);                                  // after writes
```

Don't cache balances or permissions. Tenant data: [tenancy](tenancy.md).

## Live events

Docs: https://osfx.dev/docs/guide/broadcasting

`osfx add broadcasting`. Inject `IBroadcaster live`.

```csharp
// Listen (GET endpoint)
return TypedResults.ServerSentEvents(live.Subscribe<OrderChanged>(BroadcastChannel.ForUser(user), ct));
// Send
await live.PublishAsync(BroadcastChannel.ForUser(user), new OrderChanged(order.Id), ct: ct);
```

- Channels: `ForUser(user)`, `Public("constant")` (OSFX023), `ForTenant(name)`, or `Of(kind, id)` after you check the caller may read it.
- Best effort: send a nudge, keep the record in the database.
