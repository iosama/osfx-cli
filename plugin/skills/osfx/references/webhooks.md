# Webhooks

Docs: https://osfx.dev/docs/guide/webhooks, https://osfx.dev/docs/use-cases/webhooks-for-customers

## Send

`osfx add webhooks` (adds messaging and the migration).

```csharp
// Register: an endpoint takes IWebhookStore webhooks. owner = user.UserId() or TenantScope.Required.ToString().
if (WebhookUrl.Problem(input.Url) is { } problem)
    return TypedResults.ValidationProblem(new Dictionary<string, string[]> { ["url"] = [problem] });
var (endpoint, secret) = await webhooks.CreateAsync(owner, input.Url, input.EventTypes, ct); // show the secret once

// Send: take IDbContextOutbox<AppDb> outbox. The event is saved with the data, or not at all.
outbox.DbContext.Add(order);
await outbox.SendWebhookAsync(owner, "order.created", new { id = order.Id }, clock, ct);
await outbox.SaveChangesAndFlushMessagesAsync(ct);
```

- Give owners the log and re-enable: `ListAsync(owner, ct)`, `DeliveriesAsync(id, owner, take, ct)`, `EnableAsync(id, owner, ct)`. `IWebhookDisabledHandler` tells them when one is switched off.
- `IWebhookStore` has no delete: query `db.Set<WebhookEndpoint>()` filtered by `OwnerId` (nothing filters it for you) and delete its `WebhookDelivery` rows.
- `WebhookUrl.Problem(url, true)` allows http and private addresses, for your own machine only.
- Retries do not run on SQLite (`dotnet run`); use `aspire run` to see them.
- Never fetch a user's URL with your own `HttpClient`.
- Secrets are encrypted with Data Protection keys. In production share and persist them (`AddDataProtection().SetApplicationName(...).PersistKeysTo...`), or a redeploy or second instance can't read the secrets and the endpoint is disabled.

## Receive

`osfx make:webhook <Source>` writes the endpoint, handler and a failing test.

```csharp
[Endpoint("POST", "/hooks/payments/{tenant}")]
[Access(Access.Anyone)]          // the signature is the credential
[TenantFromRoute("tenant")]      // only with tenancy
public static class PaymentsWebhook
{
    public static async Task<Results<NoContent, UnauthorizedHttpResult>> Handle(
        HttpRequest request, IConfiguration config, IWebhookInbox inbox, CancellationToken ct)
    {
        var signature = WebhookSignature.StandardWebhooks(config["Payments:WebhookSecret"]!);
        if (await request.ReceiveAsync(signature, ct) is not { } hook)
            return TypedResults.Unauthorized();

        await inbox.AcceptAsync("payments", hook.Id, new PaymentsReceived(hook.Id, hook.Text), ct); // once per id
        return TypedResults.NoContent();
    }
}
```

- Do the work in the handler of the message, never in the endpoint.
- Also `.HmacSha256(header, secret)` and `.SharedSecret(header, secret)`; then `hook.Id` is empty, so take the id from the body. A provider that also signs a timestamp (Stripe): use their library, then the inbox.
- Test signing: `StandardWebhooks.Sign(secret, id, unixSeconds, body)` with `DateTimeOffset.UtcNow`, not `app.Clock`.
