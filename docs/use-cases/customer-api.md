# An API for your customers

<!-- description: Let a customer's server call your app with an API key: add keys, open an endpoint, call it, revoke it, and test it. -->

Goal: a customer's server creates orders with a key. The customer's managers make and revoke the key.

## Before you start

- The .NET 11 SDK and `osfx`.
- A new app. Run every command in its folder.

```bash
osfx new Shop && cd Shop
osfx add api-keys
```

`add api-keys` also adds tenancy (a "tenant" is your customer's organisation), the routes `/tenants` and `/tenant/api-keys`, and a migration.

Outside Development and Testing the app does not start until you [deliver invitations](../guide/tenancy.md#deliver-invitations).

## 1. Add the order

`src/Shop/Data/Order.cs`:

```csharp
namespace Shop.Data;

/// <summary>ITenanted: every query sees only the current organisation's orders, and inserts are stamped with it.</summary>
public sealed class Order : ITenanted, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public Guid TenantId { get; private set; }

    /// <summary>A user's id, or an API key's id (key_...).</summary>
    public required string CreatedBy { get; init; }

    public required string Product { get; set; }
    public int Quantity { get; set; }
    public DateTime? PaidAt { get; set; }
    public DateTime CreatedAt { get; private set; }
    public DateTime UpdatedAt { get; private set; }
}
```

In `src/Shop/Data/AppDb.cs`, add the set:

```csharp
public DbSet<Order> Orders => Set<Order>();
```

Its rules go inside the `Order` class, so `AppDb` stays a list of sets. `Order.cs` then needs `using Microsoft.EntityFrameworkCore;` and `using Microsoft.EntityFrameworkCore.Metadata.Builders;`:

```csharp
internal sealed class Configuration : IEntityTypeConfiguration<Order>
{
    public void Configure(EntityTypeBuilder<Order> order)
    {
        order.Property(o => o.Product).HasMaxLength(200);
        order.HasIndex(o => o.TenantId);
    }
}
```

## 2. Open endpoints to keys

A key can call only an endpoint with `[ApiKey("scope")]`. The scope is a name you choose.

`src/Shop/Features/Orders/CreateOrder.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("POST", "/orders")]
[Access("tenant")]           // members
[ApiKey("orders:write")]     // and keys that hold this scope
public static class CreateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Results<Created<ShowOrder.Response>, ValidationProblem>> Handle(
        Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = new Order { CreatedBy = user.UserId(), Product = input.Product, Quantity = input.Quantity };
        db.Orders.Add(order);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
}
```

`src/Shop/Features/Orders/ShowOrder.cs`:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("GET", "/orders/{id:guid}")]
[Access("tenant")]
[ApiKey("orders:read")]
public static class ShowOrder
{
    public sealed record Response(Guid Id, string Product, int Quantity, string CreatedBy, DateTime? PaidAt)
    {
        public static Response From(Order order) => new(order.Id, order.Product, order.Quantity, order.CreatedBy, order.PaidAt);
    }

    public static async Task<Results<Ok<Response>, NotFound>> Handle(Guid id, AppDb db, CancellationToken ct) =>
        await db.Orders.AsNoTracking().FirstOrDefaultAsync(o => o.Id == id, ct) is { } order
            ? TypedResults.Ok(Response.From(order))
            : TypedResults.NotFound();
}
```

`src/Shop/Features/Orders/ListOrders.cs` stays closed to keys:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Orders;

/// <summary>No [ApiKey]: people can list orders, keys can't.</summary>
[Endpoint("GET", "/orders")]
[Access("tenant")]
public static class ListOrders
{
    public static async Task<Ok<Paged<ShowOrder.Response>>> Handle([AsParameters] PageQuery page, AppDb db, CancellationToken ct) =>
        TypedResults.Ok(await db.Orders
            .OrderBy(o => o.CreatedAt).ThenBy(o => o.Id)
            .ToPageAsync(page, o => new ShowOrder.Response(o.Id, o.Product, o.Quantity, o.CreatedBy, o.PaidAt), ct));
}
```

```bash
osfx make:migration AddOrders --project src/Shop
```

## 3. Make a key and call with it

SQLite does not apply migrations to an existing database. Delete it first if you ran the app before (loses local data).

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
dotnet run --project src/Shop
```

In another terminal, sign up, make an organisation and make a key:

```bash
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c jar -H "$H" $B/auth/register -d '{"email":"ana@example.com","password":"a long enough password"}'
curl --http1.1 -b jar -H "$H" $B/tenants -d '{"name":"Acme","slug":"acme"}'
curl --http1.1 -b jar -H 'X-Tenant: acme' $B/tenant/api-keys/scopes
# ["orders:read","orders:write"]
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/tenant/api-keys -d '{"name":"ci","scopes":["orders:write"]}'
# 201 {"id":"...","key":"key_..."}
```

The key is shown this once. Now play the customer's server:

```bash
KEY=key_...   # from the answer
curl --http1.1 -H "Authorization: Bearer $KEY" -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'
# 201, "createdBy":"key_..."
curl --http1.1 -H "Authorization: Bearer $KEY" $B/orders
# 403 api_key_not_allowed
```

No `X-Tenant` is needed. The key says which organisation it is.

## 4. Revoke it

```bash
ID=...        # the key's id
curl --http1.1 -b jar -H 'X-Tenant: acme' $B/tenant/api-keys                  # name, role, scopes, who, last use
curl --http1.1 -b jar -H 'X-Tenant: acme' -X DELETE $B/tenant/api-keys/$ID    # 204
curl --http1.1 -H "Authorization: Bearer $KEY" -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'
# 401 unauthenticated
```

## 5. Test it

Two helpers. `tests/Shop.Tests/Organisation.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Json;

namespace Shop.Tests;

/// <summary>A new organisation and its owner, signed in with test auth. One per test, so tests share nothing.</summary>
public sealed record Organisation(Guid Id, string Slug, HttpClient Owner)
{
    private sealed record Tenant(Guid Id, string Slug);
    private sealed record Key(Guid Id, [property: System.Text.Json.Serialization.JsonPropertyName("key")] string Token);

    public static async Task<Organisation> Create(TestApp app)
    {
        var slug = $"org-{Guid.NewGuid():N}"[..20];
        var owner = app.ClientAs((ClaimTypes.NameIdentifier, $"owner-{slug}"), (ClaimTypes.Email, $"owner@{slug}.test"));
        var response = await owner.PostAsJsonAsync("/tenants", new { name = slug, slug });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var tenant = (await response.Content.ReadFromJsonAsync<Tenant>())!;
        owner.DefaultRequestHeaders.Add("X-Tenant", slug);
        return new(tenant.Id, slug, owner);
    }

    /// <summary>A real key, made the way a manager makes one, and a client that sends it.</summary>
    public async Task<(Guid Id, HttpClient Client)> CreateKey(TestApp app, params string[] scopes)
    {
        var response = await Owner.PostAsJsonAsync("/tenant/api-keys", new { name = "ci", scopes, expiresInDays = 30 });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var key = (await response.Content.ReadFromJsonAsync<Key>())!;
        return (key.Id, ClientWith(app, key.Token));
    }

    public static HttpClient ClientWith(TestApp app, string token)
    {
        var client = app.CreateClient();
        client.DefaultRequestHeaders.Authorization = new("Bearer", token);
        return client;
    }
}

public static class Assertions
{
    /// <summary>The status and the error code, which is the part of an error clients rely on.</summary>
    public static async Task Refused(this Task<HttpResponseMessage> call, HttpStatusCode status, string? code = null)
    {
        var response = await call;
        Assert.Equal(status, response.StatusCode);
        if (code is not null)
            Assert.Equal(code, (await response.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("code").GetString());
    }
}
```

`tests/Shop.Tests/Features/ApiKeys/ApiKeyTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.Extensions.DependencyInjection;

namespace Shop.Tests.Features.ApiKeys;

public class ApiKeyTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Order(Guid Id, string Product, string CreatedBy);

    private static object Tea => new { product = "Tea", quantity = 2 };

    [Fact]
    public async Task A_key_creates_an_order_in_its_own_organisation()
    {
        var acme = await Organisation.Create(app);
        var (keyId, key) = await acme.CreateKey(app, "orders:write");

        // No X-Tenant: the key says which organisation it is.
        var response = await key.PostAsJsonAsync(Routes.CreateOrder(), Tea);

        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var order = (await response.Content.ReadFromJsonAsync<Order>())!;
        Assert.Equal($"key_{keyId:N}", order.CreatedBy);
        Assert.Equal("Tea", (await acme.Owner.GetFromJsonAsync<Order>(Routes.ShowOrder(order.Id)))!.Product);

        var other = await Organisation.Create(app);
        await other.Owner.GetAsync(Routes.ShowOrder(order.Id)).Refused(HttpStatusCode.NotFound);
        var (_, otherKey) = await other.CreateKey(app, "orders:read");
        await otherKey.GetAsync(Routes.ShowOrder(order.Id)).Refused(HttpStatusCode.NotFound);
    }

    [Fact]
    public async Task A_key_gets_no_further_than_it_was_opened()
    {
        var acme = await Organisation.Create(app);
        var (_, writer) = await acme.CreateKey(app, "orders:write");

        // No [ApiKey] on the endpoint: the app's own, and the ones Osfx maps.
        await writer.GetAsync(Routes.ListOrders()).Refused(HttpStatusCode.Forbidden, "api_key_not_allowed");
        await writer.GetAsync("/tenant/api-keys").Refused(HttpStatusCode.Forbidden, "api_key_not_allowed");
        await writer.PostAsJsonAsync("/tenant/api-keys", new { name = "more", scopes = new[] { "orders:write" } })
            .Refused(HttpStatusCode.Forbidden, "api_key_not_allowed");

        // Opened to keys, but to another scope.
        await writer.GetAsync(Routes.ShowOrder(Guid.NewGuid())).Refused(HttpStatusCode.Forbidden, "api_key_scope");

        // Naming another organisation doesn't move the key there.
        var other = await Organisation.Create(app);
        writer.DefaultRequestHeaders.Add("X-Tenant", other.Slug);
        await writer.PostAsJsonAsync(Routes.CreateOrder(), Tea).Refused(HttpStatusCode.Forbidden, "tenant_forbidden");
    }

    [Fact]
    public async Task A_revoked_expired_or_made_up_key_is_401()
    {
        var acme = await Organisation.Create(app);
        var (id, key) = await acme.CreateKey(app, "orders:write");
        Assert.Equal(HttpStatusCode.Created, (await key.PostAsJsonAsync(Routes.CreateOrder(), Tea)).StatusCode);

        Assert.Equal(HttpStatusCode.NoContent, (await acme.Owner.DeleteAsync($"/tenant/api-keys/{id}")).StatusCode);
        await key.PostAsJsonAsync(Routes.CreateOrder(), Tea).Refused(HttpStatusCode.Unauthorized);

        var (_, expiring) = await acme.CreateKey(app, "orders:write"); // 30 days
        app.Clock.Advance(TimeSpan.FromDays(31));
        await expiring.PostAsJsonAsync(Routes.CreateOrder(), Tea).Refused(HttpStatusCode.Unauthorized);

        await Organisation.ClientWith(app, "key_nonsense").PostAsJsonAsync(Routes.CreateOrder(), Tea)
            .Refused(HttpStatusCode.Unauthorized);
        await app.CreateClient().PostAsJsonAsync(Routes.CreateOrder(), Tea).Refused(HttpStatusCode.Unauthorized);
    }

    [Fact]
    public async Task A_suspended_organisations_keys_are_refused()
    {
        var acme = await Organisation.Create(app);
        var (_, key) = await acme.CreateKey(app, "orders:write");

        await app.Services.GetRequiredService<ITenantAdmin>().SuspendAsync(acme.Id);

        await key.PostAsJsonAsync(Routes.CreateOrder(), Tea).Refused(HttpStatusCode.Forbidden, "tenant_forbidden");
    }

    [Fact]
    public async Task Only_a_manager_makes_keys_and_only_for_scopes_that_exist()
    {
        var acme = await Organisation.Create(app);
        var request = new { name = "ci", scopes = new[] { "orders:write" } };

        await acme.Owner.PostAsJsonAsync("/tenant/api-keys", new { name = "ci", scopes = new[] { "orders:delete" } })
            .Refused(HttpStatusCode.UnprocessableEntity, "unknown_scope");
        Assert.Equal(["orders:read", "orders:write"], (await acme.Owner.GetFromJsonAsync<string[]>("/tenant/api-keys/scopes"))!);

        var member = await Join(acme, "member");
        await member.PostAsJsonAsync("/tenant/api-keys", request).Refused(HttpStatusCode.Forbidden, "tenant_forbidden");

        var admin = await Join(acme, "admin");
        await admin.PostAsJsonAsync("/tenant/api-keys", new { name = "ci", scopes = new[] { "orders:write" }, role = "owner" })
            .Refused(HttpStatusCode.Forbidden, "tenant_forbidden");
        Assert.Equal(HttpStatusCode.Created, (await admin.PostAsJsonAsync("/tenant/api-keys", request)).StatusCode);

        // The list shows what each key is, never the key itself.
        var list = await acme.Owner.GetFromJsonAsync<JsonElement>("/tenant/api-keys");
        Assert.Equal("member", list[0].GetProperty("role").GetString());
        Assert.False(list[0].TryGetProperty("key", out _));
    }

    /// <summary>Invites someone, takes the token from the mail the app would send, and accepts as them.</summary>
    private async Task<HttpClient> Join(Organisation organisation, string role)
    {
        var token = "";
        app.Services.GetRequiredService<OsfxTenancyOptions>().SendInvitation = (invitation, _, _) =>
        {
            token = invitation.Token;
            return Task.CompletedTask;
        };
        var email = $"{role}@{organisation.Slug}.test";
        (await organisation.Owner.PostAsJsonAsync("/tenant/invitations", new { email, role })).EnsureSuccessStatusCode();

        var person = app.ClientAs((ClaimTypes.NameIdentifier, email), (ClaimTypes.Email, email));
        (await person.PostAsJsonAsync("/invitations/accept", new { token })).EnsureSuccessStatusCode();
        person.DefaultRequestHeaders.Add("X-Tenant", organisation.Slug);
        return person;
    }
}
```

```bash
osfx check
```

## Common errors

| Answer | Why |
|---|---|
| `401` | The key is wrong, revoked or expired, or none was sent |
| `403 api_key_not_allowed` | The endpoint has no `[ApiKey]` |
| `403 api_key_scope` | The key lacks the endpoint's scope |
| `403 tenant_forbidden` | The organisation is suspended, or `X-Tenant` names another one |
| `422 unknown_scope` | No endpoint names that scope |

## Limits

- A key without `expiresInDays` never expires.
- A key is not a user. `OwnedBy(user)` matches only rows the key made. Decide by tenant and role.
- Not available: keys in apps without tenants, personal access tokens, keys over MCP, a rate limit you set per key.
- More: [API keys](../guide/api-keys.md).

## Next

- [Webhooks for your customers](webhooks-for-customers.md): tell their server when something happens.
