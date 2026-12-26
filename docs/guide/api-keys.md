# API keys

<!-- description: Let a customer's server, script or CI job call your app with a key its managers make: add the battery, open an endpoint, call it, test it. -->

Let a customer’s server, script or continuous integration (CI) job call your app with a key its managers make and revoke. You add the battery, open endpoints to keys, call them, and test them.

A key belongs to a [tenant](tenancy.md) (a customer organisation) and reaches only the endpoints you open to keys.

## Before you start

You need an app with tenancy.

- An app made with `osfx new Shop` ([Quickstart](../getting-started.md)). Run the commands in its folder.
- Apps without tenants can’t have keys.

## 1. Add API keys

Add the battery, then migrate.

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

Keep `src/Shop/Features/Orders/ListOrders.cs` closed to keys, so people can list orders and keys can’t:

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

Then make the migration:

```sh
osfx make:migration AddOrders
```

**Without `[ApiKey]` no key can call an endpoint**, whatever its `[Access]` says: sign-in and account routes, `/tenants`, hubs and `/mcp` included. The scope is a name you choose, without spaces. A key holds scopes, and needs the endpoint’s one. You can only give a key a scope that an endpoint names.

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
curl --http1.1 -b jar -H 'X-Tenant: acme' $B/tenant/api-keys/scopes
# ["orders:read","orders:write"]
curl --http1.1 -b jar -H 'X-Tenant: acme' -H "$H" $B/tenant/api-keys -d '{"name":"ci","scopes":["orders:write"]}'
```

The last answer is `201` with `{"id":"...","key":"key_..."}`. The key is shown this once. Call with it:

```sh
KEY=key_...        # from the answer
curl --http1.1 -H "Authorization: Bearer $KEY" -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'
curl --http1.1 -H "Authorization: Bearer $KEY" $B/orders      # 403 api_key_not_allowed
```

The first call answers `201`, and `createdBy` starts with `key_`. No `X-Tenant` is needed: the key says which organisation it is.

### List and revoke the key

A manager lists keys by name, role, scopes, maker and last use, then revokes one by its `id`:

```bash
ID=...        # the key's id
curl --http1.1 -b jar -H 'X-Tenant: acme' $B/tenant/api-keys                  # name, role, scopes, who, last use
curl --http1.1 -b jar -H 'X-Tenant: acme' -X DELETE $B/tenant/api-keys/$ID    # 204
curl --http1.1 -H "Authorization: Bearer $KEY" -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'
# 401 unauthenticated
```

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

### Test more cases

Add these helpers, so each test gets its own organisation and shares nothing. `tests/Shop.Tests/Organisation.cs`:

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

Cover these cases for every endpoint you open to keys:

- A key writes in its own organisation, `createdBy` is `key_{id:N}`, and another organisation gets `404` for the row.
- A key gets `403 api_key_not_allowed` on endpoints without `[ApiKey]`, including `/tenant/api-keys`.
- A key with another scope gets `403 api_key_scope`, and `X-Tenant` naming another organisation gets `403 tenant_forbidden`.
- A revoked, expired or made-up key gets `401`. Make a key with `expiresInDays = 30`, then call `app.Clock.Advance(TimeSpan.FromDays(31))`.
- A suspended organisation’s key gets `403 tenant_forbidden`. Suspend it with `ITenantAdmin.SuspendAsync`.
- An unknown scope gets `422 unknown_scope`. A member can’t make keys, and an admin can’t make an `owner` key (`403 tenant_forbidden`).
- The key list shows the role (`member` by default) and never the key.

## Manage keys

Managers (`admin` and above by default) use these, or the **API keys** page that a multi-tenant [web app](frontend.md) shows once the app has keys. A key, an agent or an operator on a support visit may not.

| Request | Does |
|---|---|
| `GET /tenant/api-keys` | The tenant’s keys: name, role, scopes, who made it, expiry, last use. Never the key |
| `GET /tenant/api-keys/scopes` | The scopes your endpoints name |
| `POST /tenant/api-keys` | `{ "name", "scopes", "role"?, "expiresInDays"? }`; answers with `{ "id", "key" }` |
| `DELETE /tenant/api-keys/{id}` | Revokes it at once; not a key with a role above yours |

`name` is 1 to 100 characters. `expiresInDays` is 1 to 3650; without it the key never expires. A tenant has at most 100 keys. “Last use” is updated at most once a minute.

## What a key is

A key lets a customer’s program call chosen endpoints.

- **It belongs to the tenant**, not to who made it, and keeps working when they leave. Every query is kept to that tenant.
- **It has a role there**, the lowest unless asked for more, and never more than its maker’s. `[Access("tenant:admin")]` applies to it as to a member.
- **It is not a user.** `user.IsApiKey()` is true, and `user.UserId()` is the key’s id (`key_...`): don’t look it up as a person. Rate limits and [idempotency keys](endpoints.md) count per key. So **rows owned by a person are not a key’s**: `OwnedBy(user)` matches only what the key itself made. For an endpoint keys use, decide by tenant and role instead.
- **Only its hash is stored.**

## Common errors

The caller sends the key as `Authorization: Bearer key_...`.

| Answer | Why |
|---|---|
| `401` | The key is wrong, revoked or expired, or none was sent |
| `403 api_key_not_allowed` | The endpoint has no `[ApiKey]` |
| `403 api_key_scope` | The key lacks the endpoint’s scope |
| `403 tenant_forbidden` | The tenant is suspended or deleted, or `X-Tenant` names another one. When managing keys: not a manager, or a role above yours |
| `422 unknown_scope` | No endpoint names that scope |
| `422 unknown_role` | Not one of the tenancy roles |
| `422 api_key_limit` | 100 keys already |

On an `[Access(Access.Anyone)]` endpoint (which can’t have `[ApiKey]`), a request with a key is not refused: it runs as anonymous.

## Limits

These features aren’t available or have bounds.

- Not available: personal access tokens, keys in apps without tenants, keys over MCP, and a rate limit you set per key.
- A key without `expiresInDays` never expires.
- A key isn’t a user. `OwnedBy(user)` matches only rows the key made, so decide by tenant and role.
- A key stores its role’s name. If you remove a role from the app, requests with such a key fail with `500`. Revoke those keys first.

Next: [tell their server what happened, with webhooks](webhooks.md).
