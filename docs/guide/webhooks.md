# Webhooks

Two directions, both following the [Standard Webhooks](https://github.com/standard-webhooks/standard-webhooks/blob/main/spec/standard-webhooks.md) signing scheme, so your customers can verify with any library for it:

- **Sending** to URLs your users register: signed, retried for about three days, never sent for a request that failed.
- **Receiving** from someone else (a payment provider, say): verify the signature before you trust a byte, and act on each event once.

Sending needs [messaging](messaging.md) (it rides on the outbox) and the `Osfx.Webhooks` package.

## Send

```bash
osfx add webhooks       # or: osfx new Shop --with webhooks. Adds messaging too, if missing
```

It adds `builder.AddOsfxWebhooks<AppDb>();` after messaging in `Program.cs`, `model.MapOsfxWebhooks()` in the `DbContext`, and the `Webhooks` migration. The table holds each endpoint's URL, event types and encrypted secret.

**Let users register a URL.** Take their URL through `WebhookUrl.Problem` (https only, nothing inside your network) and create the endpoint; the secret is returned once, because the app keeps it only encrypted:

```csharp
if (WebhookUrl.Problem(input.Url, environment.IsDevelopment()) is { } problem)
    return TypedResults.ValidationProblem(new() { ["url"] = [problem] });

var (endpoint, secret) = await webhooks.CreateAsync(user.UserId(), input.Url, input.EventTypes, ct);
return TypedResults.Created($"/me/webhooks/{endpoint.Id}", new Response(endpoint.Id, endpoint.Url, secret));
```

**Send an event** in the same transaction as the change that caused it:

```csharp
outbox.DbContext.Posts.Add(post);
await outbox.SendWebhookAsync(post.OwnerId, "post.created", new { id = post.Id, title = post.Title }, ct: ct);
await outbox.SaveChangesAndFlushMessagesAsync(ct);   // without this nothing is sent
```

Every endpoint of that owner that wants `post.created` (or `*`) gets a message. If the save fails, none is sent. The body is `{"type", "timestamp", "data"}`; keep it small (the spec suggests under 20 KB) and send ids, not the whole record.

### What the receiver sees

```
POST /their/url
webhook-id: msg_0193...            same on every retry: they should do the work once per id
webhook-timestamp: 1767700000      fresh on every attempt
webhook-signature: v1,K5oZfz...    HMAC-SHA256 of  id.timestamp.body  with their whsec_ secret
```

### When it fails

| The receiver | Osfx |
|---|---|
| Answers 2xx | Done |
| Answers anything else, redirects (3xx) included, times out (20 s) or can't be reached | Retries after 5 s, 5 min, 30 min, 2 h, 5 h, 10 h, 14 h, 20 h, 24 h, then moves it to the dead-letter table |
| Answers `410 Gone` | Disables the endpoint (`DisabledAt`, with the reason); nothing more is sent |
| Has failed every delivery for 5 days | Disables the endpoint the same way, and stops retrying that message |

Deleting an endpoint stops its queued messages too. Delivery is at least once.

### The delivery log and switching off

Every attempt is kept, the latest 50 per endpoint: when, the status the receiver answered (or that it couldn't be reached), how long it took, and which try it was. Never the response body, and never the URL's path (it may hold a secret). Show it to the owner so they can see why events aren't arriving:

```csharp
await webhooks.ListAsync(ownerId, ct);                    // endpoints: failingSince, disabledAt, disabledReason (no secret)
await webhooks.DeliveriesAsync(id, ownerId, 50, ct);      // null if it isn't theirs
await webhooks.EnableAsync(id, ownerId, ct);              // after they fixed the receiver; missed events are not replayed
```

An endpoint that has failed every delivery for `Osfx:Webhooks:DisableAfterDays` (default 5; a message alone is retried for about 3) is switched off, so a dead receiver doesn't cost retries forever. To tell the owner, register an `IWebhookDisabledHandler`; it runs when the endpoint is disabled this way or by `410 Gone`:

```csharp
builder.Services.AddSingleton<IWebhookDisabledHandler, TellOwnerWebhookDisabled>();
```

Change the limits in code with `builder.AddOsfxWebhooks<AppDb>(o => { o.DisableAfter = TimeSpan.FromDays(2); o.KeepDeliveries = 100; })`. Messages that exhaust their retries still go to the dead-letter table (see [messaging](messaging.md)).

### Your network stays closed

A customer controls the URL, so it must not be able to aim your server at your database, your cloud's metadata address or an admin page. The delivery client:

- connects only to public addresses, checked on the address it actually connects to (so DNS tricks fail), and
- never follows redirects.

`WebhookUrl.Problem` refuses such URLs when they are registered, with a message to show the user. To send to `localhost`, the delivery client relaxes in Development and Testing (elsewhere `Osfx:Webhooks:AllowPrivateNetworks=true`, for example for services inside your own cluster). Registration relaxes only through `WebhookUrl.Problem`'s second argument, as in the snippet above.

## Keep the keys

Each endpoint's secret is stored encrypted with ASP.NET Core [Data Protection](https://learn.microsoft.com/aspnet/core/security/data-protection/configuration/overview) keys. By default those keys live in a folder on the machine that made them, so a second instance, or a redeploy that loses the folder, cannot read the stored secrets. Before production, keep the keys somewhere shared and lasting:

```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("shop")           // the same on every instance
    .PersistKeysToDbContext<AppDb>();     // or a shared folder, Redis, blob storage
```

`PersistKeysToDbContext` needs the `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore` package and your `DbContext` to implement `IDataProtectionKeyContext` (a `DbSet<DataProtectionKey> DataProtectionKeys` property), with a migration. Keys stored in the same database as the secrets protect little if the database leaks; where that matters, add `ProtectKeysWith...` (a certificate or a key vault).

If the keys are lost, Osfx can't sign for the affected endpoints. It disables each one with the reason "The signing secret can no longer be read…", tells its owner through `IWebhookDisabledHandler`, and the owner registers the endpoint again to get a new secret. The receiver was shown the old one only once. In Production the app also logs a warning at startup when the keys are in the default place.

## Receive

```bash
osfx make:webhook Payments
```

That writes `Features/Payments/PaymentsWebhook.cs` (a `POST /hooks/payments` endpoint, a message and its handler) and a test that signs a request, and adds the inbox if the app lacks it (`osfx add webhook-inbox`: messaging, `AddOsfxWebhookInbox<AppDb>()`, `MapOsfxWebhookInbox()` and a migration).

```csharp
[Endpoint("POST", "/hooks/payments")]
[Access(Access.Anyone)]      // the signature is the credential
public static class PaymentsWebhook
{
    public static async Task<Results<NoContent, UnauthorizedHttpResult>> Handle(
        HttpRequest request, IConfiguration config, IWebhookInbox inbox, CancellationToken ct)
    {
        var signature = WebhookSignature.StandardWebhooks(config["Payments:WebhookSecret"]!);
        if (await request.ReceiveAsync(signature, ct) is not { } hook)
            return TypedResults.Unauthorized();

        await inbox.AcceptAsync("payments", hook.Id, new PaymentsReceived(hook.Id, hook.Text), ct);
        return TypedResults.NoContent();     // a repeat of the same id answers the same and does nothing
    }
}
```

### Match the sender's signature

| The sender | Use |
|---|---|
| Follows Standard Webhooks (id, timestamp and signature headers) | `WebhookSignature.StandardWebhooks(secret)` |
| Sends an HMAC-SHA256 of the body in a header | `WebhookSignature.HmacSha256("X-Signature", secret)`; add `WebhookEncoding.Base64` or `prefix: "sha256="` as they write it |
| Only repeats a secret in a header | `WebhookSignature.SharedSecret("X-Token", secret)` |

Each takes several secrets while you rotate, refuses an empty one, reads the raw body (256 KB at most) and compares in constant time. `ReceiveAsync` returns `null` when the request doesn't check out.

The last two carry no timestamp and no message id: `hook.Id` is empty, so take the event's id from the body, and the inbox is what stops a captured request from being acted on again. A shared secret says nothing about the body; use it only when the sender offers nothing better. A sender that signs something else (a timestamp joined to the body, say) needs its own library; Osfx has no provider connectors.

### Once per event

`AcceptAsync(source, eventId, message)` records the id and publishes your message in one transaction, or neither. It returns `false` for an event it already has. It throws when no handler takes the message, so an event is never recorded and lost. Ids are kept 30 days.

- **Verify the raw body.** Don't bind it to a model first; re-serialising changes the bytes. Parse it in the handler.
- **Do the work in the [handler](messaging.md)**, not the endpoint: senders expect a quick 2xx. Handlers are retried, so make the work safe to repeat; one that keeps failing goes to the dead-letter table, and replaying it is how you redeliver.
- **A handler that calls another service** holds no transaction while it waits ([messaging](messaging.md)).
- Without the inbox, `ReceiveAsync` alone still verifies: pass it a list of Standard Webhooks secrets or a `WebhookSignature`.

## For a tenant

In a [tenant](tenancy.md#webhooks) app, use the tenant id as the owner: its webhooks are then the tenant's, not one user's. When receiving, put the tenant in the address (`/hooks/payments/{tenant}` with `[TenantFromRoute("tenant")]`): ids are then per tenant and the handler runs for it.

## Try it on your machine

**Sending** needs nothing extra. In Development a webhook may go to `http://localhost:...`, so point a registered URL at any local receiver (a second app, or a small script that prints what it gets). Check the signature on it with `request.ReceiveAsync`, as a customer would.

**Receiving from a real provider** (a payment service, a Git host) needs a public URL for your machine, which they can post to. Aspire has one for that: [Dev Tunnels](https://aspire.dev/integrations/devtools/dev-tunnels/), through the `Aspire.Hosting.DevTunnels` package (`aspire add devtunnels`). In the AppHost, after the line that declares the API:

```csharp
var tunnel = builder.AddDevTunnel("webhooks")
    .WithReference(api, "https", allowAnonymous: true);   // the provider can't sign in to Microsoft
```

The tunnel's public address is in the dashboard (the *Show tunnel URLs* command). Give `https://<that address>/hooks/payments` to the provider, and set the secret it gives you in your app's configuration.

Know what this does:

- **Anonymous access is per port, not per route.** Everything the API serves on that port is reachable from the internet while the tunnel runs. Your sign-in, `[Access]` rules and rate limits still apply, but treat it as public: don't leave it running, don't use it with real data.
- **The signature is what protects the webhook route.** Anyone who finds the URL can post to it; only a message signed with your secret and sent in the last 5 minutes gets through `ReceiveAsync`.
- The tunnel needs the `devtunnel` command-line tool and a login (`devtunnel user login`). It is for development only: Aspire leaves it out when you publish.
- Osfx has not been run through a tunnel yet. The snippet follows Aspire's documentation for version 17; if a name differs, trust the documentation.

**Stripe** has its own tool for this: the Community Toolkit's `CommunityToolkit.Aspire.Hosting.Stripe` runs the Stripe CLI next to your app and forwards test events to it. Stripe signs a timestamp with the body, so verify its messages with Stripe's library, then hand the event id to `IWebhookInbox`.

## Test

`StandardWebhooks.Sign(secret, id, unixSeconds, body)` makes a valid signature for a request you send to your receiver, as the test `make:webhook` writes does. To test delivery end to end, start a real server on a loopback port that verifies what it is sent.
