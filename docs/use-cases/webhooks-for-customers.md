# Webhooks for your customers

<!-- description: Let customers register a URL, send them signed events, show deliveries and re-enable a webhook, and receive a payment provider's webhook. -->

Goal: a customer's server is told about each new order. A payment provider tells your app when an order is paid.

## Before you start

- The app from [an API for your customers](customer-api.md), steps 1, 2 and 5: orders, and the test helpers.
- For `curl` testing: Python 3.

## 1. Add webhooks

```bash
osfx add webhooks
osfx make:webhook Payments --project src/Shop
```

The first adds sending (and messaging, which carries the events). The second adds receiving: an inbox, an endpoint, a handler and a failing test. Both add migrations for their tables.

## 2. Send an event when an order is created

`src/Shop/Features/Orders/OrderEvents.cs`:

```csharp
namespace Shop.Features.Orders;

/// <summary>The events a customer can subscribe to. A name is part of your API: don't change one.</summary>
public static class OrderEvents
{
    public const string Created = "order.created";

    public static readonly string[] All = [Created];
}
```

Replace `src/Shop/Features/Orders/CreateOrder.cs`. The order and the event are saved together, or neither:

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
        await outbox.SaveChangesAndFlushMessagesAsync(ct);

        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
}
```

## 3. Let customers manage their webhooks

Five endpoints in `src/Shop/Features/Webhooks/`. Only admins and owners may call them.

`CreateWebhook.cs`:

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

`ListWebhooks.cs`:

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

`EnableWebhook.cs` turns a switched-off webhook back on:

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

`DeleteWebhook.cs`. `IWebhookStore` has no delete, so use the tables. **Keep the owner filter**, or one organisation can delete another's webhook:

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

## 4. Receive the payment webhook

The provider gets one address per organisation. Replace `src/Shop/Features/Payments/PaymentsWebhook.cs`:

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

The signature does not cover the address. A captured request can be sent to another organisation's address within 5 minutes. Here it finds no order. Keep this in mind in a handler that creates rows.

## 5. Test it

Delete the test that `make:webhook` wrote. It fails on purpose.

`tests/Shop.Tests/TestApp.cs`:

```csharp
using Microsoft.Data.Sqlite;
using Osfx.Testing;

namespace Shop.Tests;

/// <summary>The whole app in memory with a private SQLite file per fixture. No server needed.</summary>
public sealed class TestApp : OsfxTestApp<Program>
{
    /// <summary>The secret the payment provider signs with, in tests only.</summary>
    public string PaymentsSecret { get; } = StandardWebhooks.NewSecret();

    private readonly string _database = Path.Combine(Path.GetTempPath(), $"shop-tests-{Guid.NewGuid():N}.db");

    protected override void ConfigureSettings(IDictionary<string, string?> settings)
    {
        settings["ConnectionStrings:Default"] = $"Data Source={_database}";
        settings["Payments:WebhookSecret"] = PaymentsSecret;
        settings[OsfxWebhooks.AllowPrivateKey] = "true"; // the test receivers listen on 127.0.0.1
    }

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        if (!disposing)
            return;
        SqliteConnection.ClearAllPools();
        File.Delete(_database);
    }
}
```

`tests/Shop.Tests/Features/Webhooks/Receiver.cs` plays the customer:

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

`tests/Shop.Tests/Features/Webhooks/WebhookTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Hosting;

namespace Shop.Tests.Features.Webhooks;

public class WebhookTests(TestApp app) : IClassFixture<TestApp>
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
    public async Task A_new_order_is_delivered_signed_and_logged()
    {
        await using var receiver = await Receiver.Start();
        var acme = await Organisation.Create(app);
        var hook = await Register(acme, receiver.Url, "order.created");

        await app.Services.WaitForMessages(() => Order(acme));

        var sent = Assert.Single(receiver.Requests);
        // What the customer does with the secret.
        Assert.True(StandardWebhooks.Verify([hook.Secret], sent.Id, sent.Timestamp, sent.Signature, sent.Body,
            app.Clock.GetUtcNow(), TimeSpan.FromMinutes(5)));
        var body = JsonSerializer.Deserialize<JsonElement>(sent.Body);
        Assert.Equal("order.created", body.GetProperty("type").GetString());
        Assert.Equal("Tea", body.GetProperty("data").GetProperty("product").GetString());

        var delivery = Assert.Single(await Deliveries(acme, hook.Id));
        Assert.Equal((sent.Id, "order.created", 1, 200, true),
            (delivery.MessageId, delivery.EventType, delivery.Attempt, delivery.StatusCode!.Value, delivery.Succeeded));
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
    public async Task Only_the_events_asked_for_are_sent()
    {
        await using var receiver = await Receiver.Start();
        var acme = await Organisation.Create(app);
        var other = await Organisation.Create(app);
        await Register(other, receiver.Url);

        // Another organisation's order reaches nobody here.
        await app.Services.WaitForMessages(() => Order(acme));
        Assert.Empty(receiver.Requests);

        await acme.Owner.PostAsJsonAsync(Routes.CreateWebhook(), new { url = receiver.Url, eventTypes = new[] { "order.lost" } })
            .Refused(HttpStatusCode.BadRequest, "invalid");
    }

    [Fact]
    public async Task An_organisation_can_touch_only_its_own_webhooks()
    {
        var acme = await Organisation.Create(app);
        var other = await Organisation.Create(app);
        var hook = await Register(acme, "https://example.com/hook");

        Assert.Empty((await other.Owner.GetFromJsonAsync<Endpoint[]>(Routes.ListWebhooks()))!);
        await other.Owner.GetAsync(Routes.ListWebhookDeliveries(hook.Id)).Refused(HttpStatusCode.NotFound);
        await other.Owner.PostAsync(Routes.EnableWebhook(hook.Id), null).Refused(HttpStatusCode.NotFound);
        await other.Owner.DeleteAsync(Routes.DeleteWebhook(hook.Id)).Refused(HttpStatusCode.NotFound);
        await app.CreateClient().GetAsync(Routes.ListWebhooks()).Refused(HttpStatusCode.Unauthorized);

        Assert.Equal(HttpStatusCode.NoContent, (await acme.Owner.DeleteAsync(Routes.DeleteWebhook(hook.Id))).StatusCode);
        Assert.Empty((await acme.Owner.GetFromJsonAsync<Endpoint[]>(Routes.ListWebhooks()))!);
        await acme.Owner.GetAsync(Routes.ListWebhookDeliveries(hook.Id)).Refused(HttpStatusCode.NotFound);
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

`tests/Shop.Tests/Features/Webhooks/PaymentsWebhookTests.cs`:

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

You can now also add this line to `A_key_gets_no_further_than_it_was_opened` in `ApiKeyTests`:

```csharp
await writer.PostAsJsonAsync(Routes.CreateWebhook(), new { url = "https://example.com/hook" })
    .Refused(HttpStatusCode.Forbidden, "api_key_not_allowed");
```

```bash
osfx check        # ok: 18 tests
```

## 6. Try it

Set the provider's secret, delete the old SQLite database (loses local data), and run:

```bash
SECRET="whsec_$(openssl rand -base64 32)"
dotnet user-secrets init --project src/Shop
dotnet user-secrets set Payments:WebhookSecret "$SECRET" --project src/Shop
rm -f src/Shop/shop.db src/Shop/shop.db-*
dotnet run --project src/Shop
```

Save this outside the app as `receiver.py`. It plays the customer:

```python
import http.server
class H(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        body = self.rfile.read(int(self.headers['Content-Length']))
        for h in ('webhook-id', 'webhook-timestamp', 'webhook-signature', 'content-type'):
            print(f"{h}: {self.headers[h]}")
        print(body.decode(), flush=True)
        self.send_response(200); self.end_headers()
http.server.HTTPServer(('127.0.0.1', 9999), H).serve_forever()
```

Run `python3 -u receiver.py`. In a third terminal:

```bash
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c jar -H "$H" $B/auth/register -d '{"email":"ana@example.com","password":"a long enough password"}'
curl --http1.1 -b jar -H "$H" $B/tenants -d '{"name":"Acme","slug":"acme"}'
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/webhooks -d '{"url":"http://localhost:9999/hook","eventTypes":["order.created"]}'
# 201 {"id":"...","url":"...","secret":"whsec_..."}
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/orders -d '{"product":"Coffee","quantity":1}'
curl --http1.1 -b jar -H 'X-Tenant: acme' $B/webhooks/<id>/deliveries
# attempt 1, statusCode 200, succeeded true
```

The receiver prints `{"type":"order.created","timestamp":"...","data":{...}}`. `http://localhost` is accepted in Development only.

## When a delivery fails

| The customer's server | What happens |
|---|---|
| Answers 2xx | Done |
| Answers anything else, times out or can't be reached | Retried, starting after 5 seconds |
| Answers `410 Gone` | The webhook is switched off. `POST /webhooks/{id}/enable` turns it on. Missed events are not sent |
| Fails every delivery for 5 days | Switched off the same way |

The full schedule: [when it fails](../guide/webhooks.md#when-it-fails).

**SQLite and some calendars:** if the machine's culture uses a non-Gregorian calendar (`ar-SA`, `en-SA`, `fa-IR`), retries on SQLite never run. Postgres (`aspire run`) is not affected.

## Common errors

| What you see | Why |
|---|---|
| Nothing is delivered | `SaveChangesAndFlushMessagesAsync` is missing, the webhook is off, or it did not ask for the event |
| `400`, `It must be https.` | `WebhookUrl.Problem` refused the URL |
| `401` from `/hooks/payments/...` | Wrong secret, changed body, or a timestamp over 5 minutes off |
| `404 tenant_not_found` | No organisation has that slug |

## Limits

- `IWebhookStore` has no delete and no paging. This page caps an organisation at 10 webhooks.
- The delivery log's `error` is empty for an HTTP error such as 500. Read `statusCode`.
- Deleting a user's account leaves the webhook endpoints they own.
- Not tried: a real payment provider, a public tunnel, secret rotation.
- Before production, [keep the Data Protection keys](../guide/webhooks.md#keep-the-keys), or stored secrets can become unreadable.

## Next

- [Webhooks](../guide/webhooks.md): other signature schemes, being told when a webhook is switched off.
- [An app for teams](team-app.md)
