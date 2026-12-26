# Webhooks

<!-- description: Send signed, retried webhooks to your customers' servers, and verify the ones you receive, following Standard Webhooks. -->

Send signed, retried webhooks to your customers’ servers, and verify the ones you receive. You add the battery, send events, let customers register URLs, receive a provider’s webhook, and test both directions.

Both directions follow the [Standard Webhooks](https://github.com/standard-webhooks/standard-webhooks/blob/main/spec/standard-webhooks.md) signing scheme, so your customers can verify with any library for it:

- **[Sending](#send)** to URLs your users register: signed, retried for about three days, never sent for a change that failed to save.
- **[Receiving](#receive)** from someone else (a payment provider, say): verify the signature before you trust a byte, and act on each event once.

## Send

Before you start:

- A `Shop` app with tenancy and the `Order` endpoints from [API keys](api-keys.md#2-open-an-endpoint-to-keys). Here the organisation owns the webhooks.
- Without tenancy, use `user.UserId()` as the owner and `[Access(Access.Authenticated)]`.

### 1. Add the battery

```bash
osfx add webhooks       # or, for a new app: osfx new Shop --with webhooks. Adds messaging too, if missing
```

It adds `builder.AddOsfxWebhooks<AppDb>();` after messaging in `Program.cs`, `model.MapOsfxWebhooks()` in the `DbContext`, and the `Webhooks` migration. The table holds each endpoint’s URL, event types and encrypted secret.

### 2. Name your events and send one

Add `src/Shop/Features/Orders/OrderEvents.cs`:

```csharp
namespace Shop.Features.Orders;

/// <summary>The events a customer can subscribe to. A name is part of your API: don't change one.</summary>
public static class OrderEvents
{
    public const string Created = "order.created";

    public static readonly string[] All = [Created];
}
```

Change `CreateOrder.cs` to send the event in the same transaction as the order:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;
using Wolverine.EntityFrameworkCore;

namespace Shop.Features.Orders;

[Endpoint("POST", "/orders")]
[Access("tenant")]
[ApiKey("orders:write")]
public static class CreateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Results<Created<ShowOrder.Response>, ValidationProblem>> Handle(
        Input input, IDbContextOutbox<AppDb> outbox, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    {
        var order = new Order { CreatedBy = user.UserId(), Product = input.Product, Quantity = input.Quantity };
        outbox.DbContext.Add(order);

        // The organisation owns its webhooks. The event is saved with the order, or not at all.
        await outbox.SendWebhookAsync(TenantScope.Required.ToString(), OrderEvents.Created,
            new { id = order.Id, product = order.Product, quantity = order.Quantity }, clock, ct);
        await outbox.SaveChangesAndFlushMessagesAsync(ct);   // without this nothing is sent

        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
}
```

Every endpoint of that owner that wants `order.created` (or all events) gets a message. If the save fails, none is sent. The body is `{"type", "timestamp", "data"}`. Keep it small (the spec suggests under 20 KB) and send ids, not the whole record.

### 3. Let customers register a URL

`IWebhookStore` holds the endpoints. Add `src/Shop/Features/Webhooks/CreateWebhook.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Features.Orders;

namespace Shop.Features.Webhooks;

[Endpoint("POST", "/webhooks")]
[Access("tenant:admin")]
public static class CreateWebhook
{
    private const int Limit = 10;

    /// <summary>No event types means all of them.</summary>
    public sealed record Input([Required, StringLength(2000)] string Url, string[]? EventTypes = null);

    /// <summary>The secret is sent this once: the app keeps it only encrypted.</summary>
    public sealed record Response(Guid Id, string Url, string Secret);

    public static async Task<Results<Created<Response>, ValidationProblem, ProblemHttpResult>> Handle(
        Input input, IWebhookStore webhooks, IConfiguration config, IWebHostEnvironment environment, CancellationToken ct)
    {
        // http and private addresses only on your own machine (or where you allow them on purpose).
        var allowLocal = config.GetValue(OsfxWebhooks.AllowPrivateKey, environment.IsDevelopment());
        if (WebhookUrl.Problem(input.Url, allowLocal) is { } problem)
            return TypedResults.ValidationProblem(new Dictionary<string, string[]> { ["url"] = [problem] });
        if (input.EventTypes?.Except(OrderEvents.All).FirstOrDefault() is { } unknown)
            return TypedResults.ValidationProblem(new Dictionary<string, string[]> { ["eventTypes"] = [$"There is no event '{unknown}'."] });

        var owner = TenantScope.Required.ToString();
        if ((await webhooks.ListAsync(owner, ct)).Count >= Limit)
            return Problem.Rule("webhook_limit", $"An organisation can have {Limit} webhooks. Delete one first.");

        var (endpoint, secret) = await webhooks.CreateAsync(owner, input.Url, input.EventTypes, ct);
        return TypedResults.Created($"/webhooks/{endpoint.Id}", new Response(endpoint.Id, endpoint.Url, secret));
    }
}
```

### 4. List, inspect, switch on and delete

Each goes in its own file in `src/Shop/Features/Webhooks/`. `ListWebhooks.cs`:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Webhooks;

[Endpoint("GET", "/webhooks")]
[Access("tenant:admin")]
public static class ListWebhooks
{
    // Not paged: CreateWebhook allows 10. The secret is not part of WebhookEndpointInfo.
    public static async Task<Ok<IReadOnlyList<WebhookEndpointInfo>>> Handle(IWebhookStore webhooks, CancellationToken ct) =>
        TypedResults.Ok(await webhooks.ListAsync(TenantScope.Required.ToString(), ct));
}
```

`ListWebhookDeliveries.cs`:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Webhooks;

[Endpoint("GET", "/webhooks/{id:guid}/deliveries")]
[Access("tenant:admin")]
public static class ListWebhookDeliveries
{
    public sealed record Response(string MessageId, string EventType, int Attempt, int? StatusCode, bool Succeeded, string? Error, int DurationMs, DateTime At);

    public static async Task<Results<Ok<Response[]>, NotFound>> Handle(Guid id, IWebhookStore webhooks, CancellationToken ct) =>
        // Newest first. The app keeps the latest 50 per endpoint. Null when it isn't this organisation's.
        await webhooks.DeliveriesAsync(id, TenantScope.Required.ToString(), 50, ct) is { } deliveries
            ? TypedResults.Ok<Response[]>([.. deliveries.Select(d =>
                new Response(d.MessageId, d.EventType, d.Attempt, d.StatusCode, d.Succeeded, d.Error, d.DurationMs, d.At))])
            : TypedResults.NotFound();
}
```

`EnableWebhook.cs`:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Webhooks;

[Endpoint("POST", "/webhooks/{id:guid}/enable")]
[Access("tenant:admin")]
public static class EnableWebhook
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, IWebhookStore webhooks, CancellationToken ct) =>
        await webhooks.EnableAsync(id, TenantScope.Required.ToString(), ct)
            ? TypedResults.NoContent()
            : TypedResults.NotFound();
}
```

`IWebhookStore` has no delete, so `DeleteWebhook.cs` uses the tables. These rows are not tenant-filtered: **filter by owner yourself**.

```csharp
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Webhooks;

[Endpoint("DELETE", "/webhooks/{id:guid}")]
[Access("tenant:admin")]
public static class DeleteWebhook
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, AppDb db, CancellationToken ct)
    {
        // IWebhookStore has no delete, so use the table. These rows are not ITenanted: filter by owner yourself.
        var owner = TenantScope.Required.ToString();
        if (await db.Set<WebhookEndpoint>().Where(e => e.Id == id && e.OwnerId == owner).ExecuteDeleteAsync(ct) == 0)
            return TypedResults.NotFound();
        await db.Set<WebhookDelivery>().Where(d => d.EndpointId == id).ExecuteDeleteAsync(ct);
        return TypedResults.NoContent();
    }
}
```

Messages still queued for a deleted endpoint are dropped.

### 5. Check it

Save this as `receiver.py` outside the app. It plays the customer and needs Python 3:

```python
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers['Content-Length']))
        for h in ('webhook-id', 'webhook-timestamp', 'webhook-signature'):
            print(f"{h}: {self.headers[h]}")
        print(body.decode(), flush=True)
        self.send_response(200); self.end_headers()
http.server.HTTPServer(('127.0.0.1', 9999), H).serve_forever()
```

Run `python3 -u receiver.py`. SQLite does not apply the new migration to an existing database, so delete it, then run the app:

```sh
rm -f src/Shop/shop.db src/Shop/shop.db-*
dotnet run --project src/Shop
```

In another terminal:

```sh
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c jar -H "$H" $B/auth/register -d '{"email":"ana@example.com","password":"a long enough password"}'
curl --http1.1 -b jar -H "$H" $B/tenants -d '{"name":"Acme","slug":"acme"}'
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/webhooks -d '{"url":"http://localhost:9999/hook","eventTypes":["order.created"]}'
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/orders -d '{"product":"Coffee","quantity":1}'
```

The first answers `201` with a `secret` (`whsec_...`). The receiver prints the event. `GET /webhooks/{id}/deliveries` shows attempt 1 with status 200. `http://` to `localhost` is accepted in Development only.

### 6. Test it

In `tests/Shop.Tests/TestApp.cs`, add to `ConfigureSettings`:

```csharp
settings[OsfxWebhooks.AllowPrivateKey] = "true"; // the test receiver listens on 127.0.0.1
```

Add a receiver, `tests/Shop.Tests/Features/Webhooks/Receiver.cs`:

```csharp
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Hosting.Server;
using Microsoft.AspNetCore.Hosting.Server.Features;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

namespace Shop.Tests.Features.Webhooks;

/// <summary>Plays the customer: a real server on a free loopback port that keeps what it is sent.</summary>
public sealed class Receiver : IAsyncDisposable
{
    public sealed record Request(string Id, string Timestamp, string Signature, byte[] Body);

    private readonly WebApplication _app;

    public List<Request> Requests { get; } = [];

    /// <summary>What it answers next.</summary>
    public int Status { get; set; } = 200;

    public string Url => _app.Services.GetRequiredService<IServer>().Features.Get<IServerAddressesFeature>()!.Addresses.First() + "/hook";

    private Receiver()
    {
        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseUrls("http://127.0.0.1:0");
        _app = builder.Build();
        _app.MapPost("/hook", async (HttpRequest request) =>
        {
            var body = new MemoryStream();
            await request.Body.CopyToAsync(body);
            lock (Requests)
                Requests.Add(new(request.Headers["webhook-id"]!, request.Headers["webhook-timestamp"]!,
                    request.Headers["webhook-signature"]!, body.ToArray()));
            return Results.StatusCode(Status);
        });
    }

    public static async Task<Receiver> Start()
    {
        var receiver = new Receiver();
        await receiver._app.StartAsync();
        return receiver;
    }

    public ValueTask DisposeAsync() => _app.DisposeAsync();
}
```

And `tests/Shop.Tests/Features/Webhooks/WebhookTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Webhooks;

public class WebhookTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Created(Guid Id, string Url, string Secret);

    [Fact]
    public async Task A_new_order_is_delivered_signed()
    {
        await using var receiver = await Receiver.Start();
        var owner = app.ClientAs((ClaimTypes.NameIdentifier, "ana"), (ClaimTypes.Email, "ana@example.com"));
        Assert.Equal(HttpStatusCode.Created, (await owner.PostAsJsonAsync("/tenants", new { name = "Acme", slug = "acme" })).StatusCode);
        owner.DefaultRequestHeaders.Add("X-Tenant", "acme");

        var response = await owner.PostAsJsonAsync(Routes.CreateWebhook(), new { url = receiver.Url, eventTypes = new[] { "order.created" } });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var hook = (await response.Content.ReadFromJsonAsync<Created>())!;

        await app.Services.WaitForMessages(() => owner.PostAsJsonAsync(Routes.CreateOrder(), new { product = "Tea", quantity = 2 }));

        var sent = Assert.Single(receiver.Requests);
        // What the customer does with the secret.
        Assert.True(StandardWebhooks.Verify([hook.Secret], sent.Id, sent.Timestamp, sent.Signature, sent.Body,
            app.Clock.GetUtcNow(), TimeSpan.FromMinutes(5)));
    }
}
```

Outgoing webhooks are stamped with `app.Clock`, so verify with `app.Clock.GetUtcNow()`. `WaitForMessages` fails if a handler fails, so for a receiver that answers an error, poll the delivery log instead.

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
| Answers anything else, redirects (3xx) included, times out (20 s) or can’t be reached | Retries after 5 s, 5 min, 30 min, 2 h, 5 h, 10 h, 14 h, 20 h, 24 h, then moves it to the dead-letter table |
| Answers `410 Gone` | Disables the endpoint (`DisabledAt`, with the reason); nothing more is sent |
| Has failed every delivery for 5 days | Disables the endpoint the same way, and stops retrying that message |

Delivery is at least once.

**SQLite and non-Gregorian calendars:** if the machine’s culture uses a non-Gregorian calendar (`ar-SA`, `en-SA`, `fa-IR`), webhook retries on SQLite never run. This is a bug in Wolverine, the messaging library; releases after 0.6.21-preview work around it (see [messaging](messaging.md#sqlite-and-non-gregorian-cultures)). Postgres (`aspire run`) is not affected.

### The delivery log and switching off

Every attempt is kept, the latest 50 per endpoint: when, the status the receiver answered, how long it took, and which try it was. `error` is filled only when the receiver couldn’t be reached. Never the response body. Show it to the owner so they can see why events aren’t arriving:

```csharp
await webhooks.ListAsync(ownerId, ct);                    // endpoints: failingSince, disabledAt, disabledReason (no secret)
await webhooks.DeliveriesAsync(id, ownerId, 50, ct);      // null if it isn't theirs
await webhooks.EnableAsync(id, ownerId, ct);              // after they fixed the receiver; missed events are not replayed
```

An endpoint that has failed every delivery for `Osfx:Webhooks:DisableAfterDays` is switched off. The default is 5 days, and a message alone is retried for about 3. That way so a dead receiver doesn’t cost retries forever. To tell the owner, register an `IWebhookDisabledHandler`; it runs when the endpoint is disabled this way or by `410 Gone`:

```csharp
builder.Services.AddSingleton<IWebhookDisabledHandler, TellOwnerWebhookDisabled>();
```

Change the limits in code with `builder.AddOsfxWebhooks<AppDb>(o => { o.DisableAfter = TimeSpan.FromDays(2); o.KeepDeliveries = 100; })`. Messages that exhaust their retries still go to the dead-letter table (see [messaging](messaging.md)).

For an operator to see every owner’s endpoints and switch them on, see [operator](operator.md#dead-letters-and-webhooks).

### Your network stays closed

A customer controls the URL, so it must not be able to aim your server at your database, your cloud’s metadata address or an admin page. The delivery client:

- connects only to public addresses, checked on the address it actually connects to (so DNS tricks fail), and
- never follows redirects.

`WebhookUrl.Problem` refuses such URLs when they are registered, with a message to show the user. To send to `localhost`, the delivery client relaxes in Development and Testing (elsewhere `Osfx:Webhooks:AllowPrivateNetworks=true`, for example for services inside your own cluster). Registration relaxes only through `WebhookUrl.Problem`’s second argument, as in `CreateWebhook` above.

## Keep the keys

Each endpoint’s secret is stored encrypted with ASP.NET Core [Data Protection](https://learn.microsoft.com/aspnet/core/security/data-protection/configuration/overview) keys. By default those keys live in a folder on the machine that made them, so a second instance can’t read the stored secrets. Neither can a redeploy that loses the folder. Before production, keep the keys somewhere shared and lasting:

```csharp
builder.Services.AddDataProtection()
    .SetApplicationName("shop")           // the same on every instance
    .PersistKeysToDbContext<AppDb>();     // or a shared folder, Redis, blob storage
```

`PersistKeysToDbContext` needs the `Microsoft.AspNetCore.DataProtection.EntityFrameworkCore` package and your `DbContext` to implement `IDataProtectionKeyContext` (a `DbSet<DataProtectionKey> DataProtectionKeys` property), with a migration. Keys stored in the same database as the secrets protect little if the database leaks; where that matters, add `ProtectKeysWith...` (a certificate or a key vault).

If the keys are lost, Osfx can’t sign for the affected endpoints.

It disables each one with the reason “The signing secret can no longer be read…”, tells its owner through `IWebhookDisabledHandler`, and the owner registers the endpoint again to get a new secret. In Production the app also logs a warning at startup when the keys are in the default place.

## Receive

Take in another service’s events. No tenancy is needed.

### 1. Scaffold it

```bash
osfx make:webhook Payments
```

That writes `Features/Payments/PaymentsWebhook.cs`, a `POST /hooks/payments` endpoint. It also writes `Features/Payments/HandlePaymentsReceived.cs` with the message and its handler, and a test. It adds the inbox if the app lacks it (`osfx add webhook-inbox`: messaging, `AddOsfxWebhookInbox<AppDb>()`, `MapOsfxWebhookInbox()` and a migration).

```csharp
// Features/Payments/PaymentsWebhook.cs
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Payments;

[Endpoint("POST", "/hooks/payments")]
[Access(Access.Anyone)] // the signature is the credential
public static class PaymentsWebhook
{
    public static async Task<Results<NoContent, UnauthorizedHttpResult>> Handle(
        HttpRequest request, IConfiguration config, IWebhookInbox inbox, CancellationToken ct)
    {
        // The sender signs differently? WebhookSignature.HmacSha256("X-Signature", secret) or .SharedSecret("X-Token", secret).
        var signature = WebhookSignature.StandardWebhooks(config["Payments:WebhookSecret"]!);
        if (await request.ReceiveAsync(signature, ct) is not { } hook)
            return TypedResults.Unauthorized();

        // The sender's id for this event: a retry carries the same one and is then ignored.
        // With HmacSha256 or SharedSecret, hook.Id is empty: take the id from the body.
        await inbox.AcceptAsync("payments", hook.Id, new PaymentsReceived(hook.Id, hook.Text), ct);
        return TypedResults.NoContent();
    }
}
```

```csharp
// Features/Payments/HandlePaymentsReceived.cs
using Wolverine.Attributes;

namespace Shop.Features.Payments;

public sealed record PaymentsReceived(string Id, string Body);

// Runs at least once, so it must be safe to repeat. DbContext changes are saved when it returns.
[WolverineHandler]
public static class HandlePaymentsReceived
{
    public static Task Handle(PaymentsReceived message, CancellationToken ct)
    {
        throw new NotImplementedException("TODO: handle PaymentsReceived");
    }
}
```

### 2. Set the secret

```bash
dotnet user-secrets init --project src/Shop
dotnet user-secrets set Payments:WebhookSecret "whsec_..." --project src/Shop
```

With no real provider yet, generate a secret for local testing:

```bash
SECRET="whsec_$(openssl rand -base64 32)"
dotnet user-secrets set Payments:WebhookSecret "$SECRET" --project src/Shop
```

### 3. Write the handler and finish the test

The generated test checks that an unsigned request is refused and a signed one accepted. It then fails on purpose (`Now assert what handling it does.`) until you replace that line.

### Match the sender’s signature

| The sender | Use |
|---|---|
| Follows Standard Webhooks (id, timestamp and signature headers) | `WebhookSignature.StandardWebhooks(secret)` |
| Sends an HMAC-SHA256 of the body in a header | `WebhookSignature.HmacSha256("X-Signature", secret)`; add `WebhookEncoding.Base64` or `prefix: "sha256="` as they write it |
| Only repeats a secret in a header | `WebhookSignature.SharedSecret("X-Token", secret)` |

Each takes more than one secret while you rotate, refuses an empty one, reads the raw body (256 KB at most) and compares in constant time. `ReceiveAsync` returns `null` when the request doesn’t check out.

The last two carry no timestamp and no message id. `hook.Id` is empty, so take the event’s id from the body. The inbox is what stops a captured request from being acted on again. A shared secret says nothing about the body; use it only when the sender offers nothing better. A sender that signs something else (a timestamp joined to the body, say) needs its own library; Osfx has no provider connectors.

### Once per event

`AcceptAsync(source, eventId, message)` records the id and publishes your message in one transaction, or neither. It returns `false` for an event it already has.

It throws when no handler takes the message, so an event is never recorded and lost. It also throws for a blank `source` or `eventId`, or one over 100 or 200 characters. Ids are kept 30 days.

- **Verify the raw body.** Don’t bind it to a model first; re-serialising changes the bytes. Parse it in the handler.
- **Do the work in the [handler](messaging.md)**, not the endpoint: senders expect a prompt 2xx. Handlers are retried, so make the work safe to repeat; one that keeps failing goes to the dead-letter table, and replaying it is how you redeliver.
- **A handler that calls another service** holds no transaction while it waits ([messaging](messaging.md)).
- Without the inbox, `ReceiveAsync` alone still verifies: pass it a list of Standard Webhooks secrets or a `WebhookSignature`.

## For a tenant

In a [tenant](tenancy.md#webhooks) app, use the tenant id as the owner: its webhooks are then the tenant’s, not one user’s.

When receiving, put the tenant in the address and give the provider one address per organisation: ids are then remembered per tenant, and the handler runs for it.

```csharp
using System.Text.Json;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;
using Wolverine.Attributes;

namespace Shop.Features.Payments;

public sealed record PaymentsReceived(string Id, string Body);

/// <summary>The provider is given one address per organisation: /hooks/payments/{slug}.</summary>
[Endpoint("POST", "/hooks/payments/{tenant}")]
[Access(Access.Anyone)] // the signature is the credential
[TenantFromRoute("tenant")] // the handler then runs for this organisation, and ids are remembered per organisation
public static class PaymentsWebhook
{
    public static async Task<Results<NoContent, UnauthorizedHttpResult>> Handle(
        HttpRequest request, IConfiguration config, IWebhookInbox inbox, CancellationToken ct)
    {
        var signature = WebhookSignature.StandardWebhooks(config["Payments:WebhookSecret"]!);
        if (await request.ReceiveAsync(signature, ct) is not { } hook)
            return TypedResults.Unauthorized();

        await inbox.AcceptAsync("payments", hook.Id, new PaymentsReceived(hook.Id, hook.Text), ct);
        return TypedResults.NoContent();
    }
}

// Runs at least once, so it must be safe to repeat. DbContext changes are saved when it returns.
[WolverineHandler]
public static class HandlePaymentsReceived
{
    private sealed record Payment(string Type, Guid OrderId);

    public static async Task Handle(PaymentsReceived message, AppDb db, TimeProvider clock, CancellationToken ct)
    {
        var payment = JsonSerializer.Deserialize<Payment>(message.Body, JsonSerializerOptions.Web)!;
        if (payment.Type != "payment.succeeded")
            return;

        // Sees only this organisation's orders, so another one's order id finds nothing.
        if (await db.Orders.FirstOrDefaultAsync(o => o.Id == payment.OrderId, ct) is { } order)
            order.PaidAt ??= clock.GetUtcNow().UtcDateTime;
    }
}
```

The signature does not cover the address, so a captured request can be sent to another organisation’s address within 5 minutes. Here it finds no order. Keep that in mind in a handler that creates rows. If you change the route, change the address in the generated test too.

## Try it on your machine

**Sending** needs nothing extra: see [check it](#5-check-it).

**Receiving from a real provider** (a payment service, a Git host) needs a public URL for your machine, which they can post to. Aspire has one for that: [Dev Tunnels](https://aspire.dev/integrations/devtools/dev-tunnels/), through the `Aspire.Hosting.DevTunnels` package (`aspire add devtunnels`). In the AppHost, after the line that declares the API:

```csharp
var tunnel = builder.AddDevTunnel("webhooks")
    .WithReference(api, "https", allowAnonymous: true);   // the provider can't sign in to Microsoft
```

The tunnel’s public address is in the dashboard (the *Show tunnel URLs* command). Give `https://<that address>/hooks/payments` to the provider, and set the secret it gives you in your app’s configuration.

Know what this does:

- **Anonymous access is per port, not per route.** Everything the API serves on that port is reachable from the internet while the tunnel runs. Your sign-in, `[Access]` rules and rate limits still apply, but treat it as public: don’t leave it running, don’t use it with real data.
- **The signature is what protects the webhook route.** Anyone who finds the URL can post to it; only a message signed with your secret and sent in the last 5 minutes gets through `ReceiveAsync`.
- The tunnel needs the `devtunnel` command-line tool and a login (`devtunnel user login`). It is for development only: Aspire leaves it out when you publish.
- Osfx has not been run through a tunnel yet. The snippet follows Aspire’s documentation for version 17; if a name differs, trust the documentation.

**Stripe** has its own tool for this: the Community Toolkit’s `CommunityToolkit.Aspire.Hosting.Stripe` runs the Stripe CLI next to your app and forwards test events to it. Stripe signs a timestamp with the body, so verify its messages with Stripe’s library, then hand the event id to `IWebhookInbox`.

## Test a receiver

`StandardWebhooks.Sign(secret, id, unixSeconds, body)` makes a valid signature for a request you send to your receiver, as the generated test does. **`ReceiveAsync` checks the timestamp against the real clock**, so sign with `DateTimeOffset.UtcNow`, not `app.Clock`.

The tests below use the [`Organisation` and `Refused` helpers](api-keys.md#test-more-cases) and the [tenant receiver](#for-a-tenant), with a `PaidAt` field on `ShowOrder.Response`. If you replace the endpoint that `make:webhook` wrote, delete its test, which fails on purpose. Give `TestApp` a secret, and let the test receivers listen on `127.0.0.1`:

```csharp
/// <summary>The secret the payment provider signs with, in tests only.</summary>
public string PaymentsSecret { get; } = StandardWebhooks.NewSecret();

protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings["Payments:WebhookSecret"] = PaymentsSecret;
    settings[OsfxWebhooks.AllowPrivateKey] = "true"; // the test receivers listen on 127.0.0.1
}
```

`tests/Shop.Tests/Features/Webhooks/PaymentsWebhookTests.cs` signs requests with a `Send` helper:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Text;
using System.Text.Json;

namespace Shop.Tests.Features.Webhooks;

public class PaymentsWebhookTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Order(Guid Id, DateTime? PaidAt);

    private static async Task<Order> NewOrder(Organisation organisation) =>
        (await (await organisation.Owner.PostAsJsonAsync(Routes.CreateOrder(), new { product = "Tea", quantity = 1 }))
            .Content.ReadFromJsonAsync<Order>())!;

    private static async Task<DateTime?> PaidAt(Organisation organisation, Guid id) =>
        (await organisation.Owner.GetFromJsonAsync<Order>(Routes.ShowOrder(id)))!.PaidAt;

    /// <summary>A request as the payment provider would send it.</summary>
    private Task<HttpResponseMessage> Send(Organisation organisation, string eventId, Guid orderId, string? secret = null, DateTimeOffset? at = null)
    {
        var body = JsonSerializer.SerializeToUtf8Bytes(new { type = "payment.succeeded", orderId });
        // ReceiveAsync checks the timestamp against the real clock, not app.Clock.
        var now = (at ?? DateTimeOffset.UtcNow).ToUnixTimeSeconds();
        var request = new HttpRequestMessage(HttpMethod.Post, Routes.PaymentsWebhook(organisation.Slug)) { Content = new ByteArrayContent(body) };
        request.Headers.Add(StandardWebhooks.IdHeader, eventId);
        request.Headers.Add(StandardWebhooks.TimestampHeader, $"{now}");
        request.Headers.Add(StandardWebhooks.SignatureHeader, StandardWebhooks.Sign(secret ?? app.PaymentsSecret, eventId, now, body));
        return app.CreateClient().SendAsync(request);
    }

    [Fact]
    public async Task A_payment_marks_the_order_paid_once()
    {
        var acme = await Organisation.Create(app);
        var order = await NewOrder(acme);
        var other = await NewOrder(acme);

        var session = await app.Services.WaitForMessages(async () =>
            Assert.Equal(HttpStatusCode.NoContent, (await Send(acme, "evt_1", order.Id)).StatusCode));
        Assert.Single(session.Executed.MessagesOf<Shop.Features.Payments.PaymentsReceived>());
        var paid = await PaidAt(acme, order.Id);
        Assert.NotNull(paid);

        // The same event again, even with another body: the same answer, and nothing happens.
        app.Clock.Advance(TimeSpan.FromHours(1));
        session = await app.Services.WaitForMessages(async () =>
            Assert.Equal(HttpStatusCode.NoContent, (await Send(acme, "evt_1", other.Id)).StatusCode));
        Assert.Empty(session.Executed.MessagesOf<Shop.Features.Payments.PaymentsReceived>());
        Assert.Null(await PaidAt(acme, other.Id));
        Assert.Equal(paid, await PaidAt(acme, order.Id));
    }

    [Fact]
    public async Task A_bad_or_old_signature_is_401_and_changes_nothing()
    {
        var acme = await Organisation.Create(app);
        var order = await NewOrder(acme);

        await Send(acme, "evt_2", order.Id, secret: StandardWebhooks.NewSecret()).Refused(HttpStatusCode.Unauthorized);
        await Send(acme, "evt_2", order.Id, at: DateTimeOffset.UtcNow.AddMinutes(-10)).Refused(HttpStatusCode.Unauthorized);
        await app.CreateClient().PostAsync(Routes.PaymentsWebhook(acme.Slug), new StringContent("{}", Encoding.UTF8, "application/json"))
            .Refused(HttpStatusCode.Unauthorized);

        Assert.Null(await PaidAt(acme, order.Id));
    }

    [Fact]
    public async Task One_organisations_address_cannot_pay_anothers_order()
    {
        var acme = await Organisation.Create(app);
        var other = await Organisation.Create(app);
        var order = await NewOrder(acme);

        await app.Services.WaitForMessages(async () =>
            Assert.Equal(HttpStatusCode.NoContent, (await Send(other, "evt_3", order.Id)).StatusCode));

        Assert.Null(await PaidAt(acme, order.Id));
    }
}
```

## Test failures and refused addresses

Test what your app does when a customer’s server fails, and which URLs it refuses. A `410 Gone` disables the endpoint at once. For the 5 day rule, move the test clock with `app.Clock.Advance`.

A failed delivery makes its handler throw, so `WaitForMessages` can’t wait for one. Poll the delivery log instead. `tests/Shop.Tests/Features/Webhooks/DeliveryTests.cs`, using the [`Receiver`](#6-test-it):

```csharp
using System.Net;
using System.Net.Http.Json;
using Microsoft.AspNetCore.Hosting;

namespace Shop.Tests.Features.Webhooks;

public class DeliveryTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Created(Guid Id, string Url, string Secret);
    private sealed record Endpoint(Guid Id, string Url, string EventTypes, DateTime? FailingSince, DateTime? DisabledAt, string? DisabledReason);
    private sealed record Delivery(string MessageId, string EventType, int Attempt, int? StatusCode, bool Succeeded);

    private static async Task<Created> Register(Organisation organisation, string url, params string[] eventTypes)
    {
        var response = await organisation.Owner.PostAsJsonAsync(Routes.CreateWebhook(), new { url, eventTypes });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<Created>())!;
    }

    private static async Task<HttpResponseMessage> Order(Organisation organisation)
    {
        var response = await organisation.Owner.PostAsJsonAsync(Routes.CreateOrder(), new { product = "Tea", quantity = 2 });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return response;
    }

    private static async Task<Endpoint> Show(Organisation organisation) =>
        Assert.Single((await organisation.Owner.GetFromJsonAsync<Endpoint[]>(Routes.ListWebhooks()))!);

    private static async Task<Delivery[]> Deliveries(Organisation organisation, Guid id) =>
        (await organisation.Owner.GetFromJsonAsync<Delivery[]>(Routes.ListWebhookDeliveries(id)))!;

    /// <summary>
    /// A failed delivery makes its handler throw, to be retried, so WaitForMessages can't be used for one.
    /// Wait for the log instead.
    /// </summary>
    private static async Task<Delivery[]> WaitForDeliveries(Organisation organisation, Guid id, int count)
    {
        for (var i = 0; i < 200; i++)
        {
            var deliveries = await Deliveries(organisation, id);
            if (deliveries.Length >= count)
                return deliveries;
            await Task.Delay(50);
        }
        throw new TimeoutException($"Fewer than {count} deliveries.");
    }

    [Fact]
    public async Task A_gone_receiver_is_disabled_and_can_be_enabled_again()
    {
        await using var receiver = await Receiver.Start();
        var acme = await Organisation.Create(app);
        var hook = await Register(acme, receiver.Url);

        receiver.Status = 410;
        await app.Services.WaitForMessages(() => Order(acme));

        var disabled = await Show(acme);
        Assert.NotNull(disabled.DisabledAt);
        Assert.Equal("The receiver answered 410 Gone.", disabled.DisabledReason);

        // Nothing is queued for a disabled endpoint, and missed events are not sent later.
        await app.Services.WaitForMessages(() => Order(acme));
        Assert.Single(receiver.Requests);

        receiver.Status = 200;
        Assert.Equal(HttpStatusCode.NoContent, (await acme.Owner.PostAsync(Routes.EnableWebhook(hook.Id), null)).StatusCode);
        Assert.Null((await Show(acme)).DisabledAt);
        Assert.Single(receiver.Requests);

        await app.Services.WaitForMessages(() => Order(acme));
        Assert.Equal(2, receiver.Requests.Count);
    }

    [Fact]
    public async Task A_receiver_that_fails_for_five_days_is_disabled()
    {
        await using var receiver = await Receiver.Start();
        var acme = await Organisation.Create(app);
        var hook = await Register(acme, receiver.Url);
        receiver.Status = 500;

        await Order(acme);
        var first = Assert.Single(await WaitForDeliveries(acme, hook.Id, 1));
        Assert.Equal((500, false), (first.StatusCode!.Value, first.Succeeded));
        Assert.NotNull((await Show(acme)).FailingSince);
        Assert.Null((await Show(acme)).DisabledAt);

        app.Clock.Advance(TimeSpan.FromDays(6));
        await Order(acme);
        await WaitForDeliveries(acme, hook.Id, 2);

        var disabled = await Show(acme);
        Assert.NotNull(disabled.DisabledAt);
        Assert.Equal("The receiver kept failing for 5 days.", disabled.DisabledReason);
    }

    [Fact]
    public async Task A_private_or_http_address_is_refused_and_so_is_an_eleventh_webhook()
    {
        // As in production: private addresses are not allowed.
        await using var strict = app.WithWebHostBuilder(host => host.UseSetting(OsfxWebhooks.AllowPrivateKey, "false"));
        var acme = await Organisation.Create(app);
        var client = strict.CreateClient();
        foreach (var header in acme.Owner.DefaultRequestHeaders)
            client.DefaultRequestHeaders.Add(header.Key, header.Value);

        foreach (var url in new[] { "http://example.com/hook", "https://localhost/hook", "https://10.0.0.1/hook", "https://169.254.169.254/", "nonsense" })
            await client.PostAsJsonAsync(Routes.CreateWebhook(), new { url }).Refused(HttpStatusCode.BadRequest, "invalid");

        for (var i = 0; i < 10; i++)
            await Register(acme, $"https://example.com/{i}");
        await acme.Owner.PostAsJsonAsync(Routes.CreateWebhook(), new { url = "https://example.com/11" })
            .Refused(HttpStatusCode.UnprocessableEntity, "webhook_limit");
    }
}
```

Also check that an organisation can’t touch another’s webhook: list, read deliveries, enable and delete it. Expect an empty list and `404`. An anonymous caller gets `401`, an API key gets `403 api_key_not_allowed`, another organisation’s order reaches no receiver, and an unknown event type gets `400 invalid`.


## Common errors

These are the failures you may see.

| What you see | Why |
|---|---|
| Nothing is delivered | `SaveChangesAndFlushMessagesAsync` is missing, the endpoint is disabled, the owner id differs between register and send, or it didn’t ask for that event |
| `400`, `It must be https.` or `It must be a public address.` | `WebhookUrl.Problem` refused the URL |
| `401` when receiving | Wrong secret, changed body, or a timestamp more than 5 minutes off |
| `404 tenant_not_found` when receiving | No organisation has that slug |
| No retries on SQLite | A [non-Gregorian calendar culture](#when-it-fails) on a release up to 0.6.21-preview. Update, or use Postgres |

## Limits

Know these before you rely on webhooks.

- `IWebhookStore` has no delete and no paging of endpoints. `CreateWebhook` above caps an organisation at 10.
- The delivery log’s `error` is empty for an HTTP error such as `500`. Read `statusCode`.
- Not tried: a real payment provider, a public tunnel and secret rotation.
- Before production, [keep the Data Protection keys](#keep-the-keys), or stored secrets can become unreadable.
- Deleting a user’s account leaves the webhook endpoints they own.
