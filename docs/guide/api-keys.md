# API keys

<!-- description: Let a customer's server, script or CI job call your app with a key its managers make: add the battery, open an endpoint, call it, test it. -->

Goal: a customer's server creates an order in your app with a key.

A key belongs to a [tenant](tenancy.md) (a customer organisation), and reaches only the endpoints you open to keys. For the whole job, from customer to revoked key, see [an API for your customers](../use-cases/customer-api.md).

## Before you start

- An app made with `osfx new Shop` ([Quickstart](../getting-started.md)). Run the commands in its folder.
- Apps without tenants can't have keys.

## 1. Add API keys

```sh
osfx add api-keys        # adds tenancy too, if missing
```

That adds the packages, the migration and the registration lines. For keys, they are:

```csharp
builder.AddOsfxApiKeys<AppDb>();
// ...
app.MapOsfxApiKeys<AppDb>();      // after app.MapOsfxTenancy<AppDb>()
// and in AppDb.OnModelCreating
model.MapOsfxApiKeys();
```

Tenancy needs a way to send invitations before the app will start outside Development and Testing: [set `SendInvitation`](tenancy.md#deliver-invitations).

## 2. Open an endpoint to keys

An order belongs to an organisation. Add `src/Shop/Data/Order.cs`:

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

Add `src/Shop/Features/Orders/ShowOrder.cs`:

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

And `src/Shop/Features/Orders/CreateOrder.cs`:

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

Then make the migration:

```sh
osfx make:migration AddOrders
```

**Without `[ApiKey]` no key can call an endpoint**, whatever its `[Access]` says: sign-in and account routes, `/tenants`, hubs and `/mcp` included. The scope is a name you choose, without spaces. A key holds some scopes, and needs the endpoint's one. A key can only be given a scope that some endpoint names.

`[ApiKey]` on `[Access(Access.Anyone)]` is a build error (OSFX034). The OpenAPI document shows which operations take a key, and with which scope.

## 3. Make a key and call with it

SQLite does not apply migrations to an existing database, so delete the old one first if you ran the app before. Then run the app.

```sh
rm -f src/Shop/shop.db src/Shop/shop.db-*
dotnet run --project src/Shop
```

In another terminal, sign up, make an organisation and make a key. Use the address the app printed.

```sh
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c jar -H "$H" $B/auth/register -d '{"email":"ana@example.com","password":"a long enough password"}'
curl --http1.1 -b jar -H "$H" $B/tenants -d '{"name":"Acme","slug":"acme"}'
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/tenant/api-keys -d '{"name":"ci","scopes":["orders:write"]}'
```

The last answer is `201` with `{"id":"...","key":"key_..."}`. The key is shown this once. Call with it:

```sh
KEY=key_...        # from the answer
curl --http1.1 -H "Authorization: Bearer $KEY" -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'
```

It answers `201`, and `createdBy` starts with `key_`. No `X-Tenant` is needed: the key says which organisation it is.

## 4. Test it

Add `tests/Shop.Tests/Features/ApiKeys/ApiKeyTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Json.Serialization;

namespace Shop.Tests.Features.ApiKeys;

public class ApiKeyTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Key(Guid Id, [property: JsonPropertyName("key")] string Token);

    [Fact]
    public async Task A_key_creates_an_order_until_it_is_revoked()
    {
        // A signed-in owner of a new organisation.
        var owner = app.ClientAs((ClaimTypes.NameIdentifier, "ana"), (ClaimTypes.Email, "ana@example.com"));
        var tenant = await owner.PostAsJsonAsync("/tenants", new { name = "Acme", slug = "acme" });
        Assert.Equal(HttpStatusCode.Created, tenant.StatusCode);
        owner.DefaultRequestHeaders.Add("X-Tenant", "acme");

        var made = await owner.PostAsJsonAsync("/tenant/api-keys", new { name = "ci", scopes = new[] { "orders:write" } });
        Assert.Equal(HttpStatusCode.Created, made.StatusCode);
        var key = (await made.Content.ReadFromJsonAsync<Key>())!;

        var client = app.CreateClient();
        client.DefaultRequestHeaders.Authorization = new("Bearer", key.Token);
        var order = new { product = "Tea", quantity = 2 };
        Assert.Equal(HttpStatusCode.Created, (await client.PostAsJsonAsync(Routes.CreateOrder(), order)).StatusCode);

        // Not opened to keys.
        Assert.Equal(HttpStatusCode.Forbidden, (await client.GetAsync("/tenant/api-keys")).StatusCode);

        Assert.Equal(HttpStatusCode.NoContent, (await owner.DeleteAsync($"/tenant/api-keys/{key.Id}")).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.PostAsJsonAsync(Routes.CreateOrder(), order)).StatusCode);
    }
}
```

```sh
dotnet test
```

## Manage keys

Managers (`admin` and above by default) use these, or the **API keys** page that a multi-tenant [web app](frontend.md) shows once the app has keys. A key, an agent or an operator on a support visit may not.

| Request | Does |
|---|---|
| `GET /tenant/api-keys` | The tenant's keys: name, role, scopes, who made it, expiry, last use. Never the key |
| `GET /tenant/api-keys/scopes` | The scopes your endpoints name |
| `POST /tenant/api-keys` | `{ "name", "scopes", "role"?, "expiresInDays"? }`; answers with `{ "id", "key" }` |
| `DELETE /tenant/api-keys/{id}` | Revokes it at once; not a key with a role above yours |

`name` is 1 to 100 characters. `expiresInDays` is 1 to 3650; without it the key never expires. A tenant has at most 100 keys. "Last use" is updated at most once a minute.

## What a key is

- **It belongs to the tenant**, not to who made it, and keeps working when they leave. Every query is kept to that tenant.
- **It has a role there**, the lowest unless asked for more, and never more than its maker's. `[Access("tenant:admin")]` applies to it as to a member.
- **It is not a user.** `user.IsApiKey()` is true, and `user.UserId()` is the key's id (`key_...`): don't look it up as a person. Rate limits and [idempotency keys](endpoints.md) count per key. So **rows owned by a person are not a key's**: `OwnedBy(user)` matches only what the key itself made. For an endpoint keys use, decide by tenant and role instead.
- **Only its hash is stored.**

## Common errors

The caller sends the key as `Authorization: Bearer key_...`.

| Answer | Why |
|---|---|
| `401` | The key is wrong, revoked or expired, or none was sent |
| `403 api_key_not_allowed` | The endpoint has no `[ApiKey]` |
| `403 api_key_scope` | The key lacks the endpoint's scope |
| `403 tenant_forbidden` | The tenant is suspended or deleted, or `X-Tenant` names another one. When managing keys: not a manager, or a role above yours |
| `422 unknown_scope` | No endpoint names that scope |
| `422 unknown_role` | Not one of the tenancy roles |
| `422 api_key_limit` | 100 keys already |

On an `[Access(Access.Anyone)]` endpoint (which can't have `[ApiKey]`), a request with a key is not refused: it runs as anonymous.

## Limits

- Not here: personal access tokens, keys in apps without tenants, keys over MCP, a rate limit you set per key.
- A key stores its role's name. If you remove a role from the app, requests with such a key fail with `500`. Revoke those keys first.

Next: [tell their server what happened, with webhooks](webhooks.md).
