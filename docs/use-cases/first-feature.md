# Build your first feature

<!-- description: Add an Order entity to a new app, with a migration, create, read, update, delete, per-user ownership, paging and tests. -->

Goal: signed-in users create, list, change and delete their own orders, and nobody else can.

## Before you start

- The [Quickstart](../getting-started.md) tools: the .NET 11 SDK and `osfx`.
- A new app. Run every command in its folder.

```bash
osfx new Shop && cd Shop
git init
osfx check
```

## 1. Scaffold the endpoints

```bash
osfx make:feature Orders/CreateOrder --project src/Shop
osfx make:feature Orders/ShowOrder --project src/Shop
osfx make:feature Orders/ListOrders --project src/Shop
osfx make:feature Orders/UpdateOrder --project src/Shop
osfx make:feature Orders/DeleteOrder --project src/Shop
```

Each command writes an endpoint in `src/Shop/Features/Orders/` and a test that fails until you write it. You replace all of them below.

## 2. Add the entity

`src/Shop/Data/Order.cs`:

```csharp
namespace Shop.Data;

/// <summary>IOwned: endpoints must filter it by owner (OSFX017). ITimestamped: Osfx sets both times.</summary>
public sealed class Order : IOwned, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public required string OwnerId { get; set; }
    public required string Product { get; set; }
    public int Quantity { get; set; }
    public DateTime CreatedAt { get; private set; }
    public DateTime UpdatedAt { get; private set; }
}
```

In `src/Shop/Data/AppDb.cs`, add the set next to `Notes`:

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
        order.HasIndex(o => o.OwnerId);
    }
}
```

## 3. Add the migration

```bash
osfx make:migration AddOrders --project src/Shop
osfx migrate:status --project src/Shop
```

`migrate:status` ends with exit code 0 when the model and the migrations match. It exits with 1 when you changed the model and made no migration.

## 4. Write the endpoints

`OwnedBy(user)` keeps a query to the caller's rows. Without it the build fails with `OSFX017`.

`src/Shop/Features/Orders/CreateOrder.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("POST", "/orders")]
[Access(Access.Authenticated)]
public static class CreateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Created<ShowOrder.Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = new Order { OwnerId = user.UserId(), Product = input.Product.Trim(), Quantity = input.Quantity };
        db.Orders.Add(order);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
}
```

`src/Shop/Features/Orders/ShowOrder.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("GET", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class ShowOrder
{
    public sealed record Response(Guid Id, string Product, int Quantity, DateTime CreatedAt, DateTime UpdatedAt)
    {
        public static Response From(Order o) => new(o.Id, o.Product, o.Quantity, o.CreatedAt, o.UpdatedAt);
    }

    public static async Task<Results<Ok<Response>, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Orders.OwnedBy(user).AsNoTracking().FirstOrDefaultAsync(o => o.Id == id, ct) is { } order
            ? TypedResults.Ok(Response.From(order))
            : TypedResults.NotFound();
}
```

`src/Shop/Features/Orders/ListOrders.cs` returns a page:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("GET", "/orders")]
[Access(Access.Authenticated)]
public static class ListOrders
{
    public static async Task<Ok<Paged<ShowOrder.Response>>> Handle(
        [AsParameters] PageQuery page, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(await db.Orders.OwnedBy(user)
            .OrderByDescending(o => o.CreatedAt).ThenByDescending(o => o.Id)
            .ToPageAsync(page, o => new ShowOrder.Response(o.Id, o.Product, o.Quantity, o.CreatedAt, o.UpdatedAt), ct));
}
```

`src/Shop/Features/Orders/UpdateOrder.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("PUT", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class UpdateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Results<Ok<ShowOrder.Response>, NotFound, ValidationProblem>> Handle(
        Guid id, Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
        if (order is null)
            return TypedResults.NotFound();

        order.Product = input.Product.Trim();
        order.Quantity = input.Quantity;
        await db.SaveChangesAsync(ct);

        return TypedResults.Ok(ShowOrder.Response.From(order));
    }
}
```

`src/Shop/Features/Orders/DeleteOrder.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("DELETE", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class DeleteOrder
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Orders.OwnedBy(user).Where(o => o.Id == id).ExecuteDeleteAsync(ct) == 0
            ? TypedResults.NotFound()
            : TypedResults.NoContent();
}
```

## 5. Write the tests

Delete the five generated test files in `tests/Shop.Tests/Features/Orders/`. Add `OrdersTests.cs` there:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Orders;

public class OrdersTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Order(Guid Id, string Product, int Quantity, DateTime CreatedAt, DateTime UpdatedAt);

    private sealed record Page(List<Order> Items, int Total);

    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    private async Task<Order> CreateAsync(HttpClient client, string product = "Tea")
    {
        var response = await client.PostAsJsonAsync(Routes.CreateOrder(), new { product, quantity = 2 });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<Order>())!;
    }

    [Fact]
    public async Task The_owner_can_create_read_update_and_delete_an_order()
    {
        var ana = As("ana-crud");
        var created = await CreateAsync(ana);

        Assert.Equal("Tea", (await ana.GetFromJsonAsync<Order>(Routes.ShowOrder(created.Id)))!.Product);

        app.Clock.Advance(TimeSpan.FromMinutes(1));
        var updated = await ana.PutAsJsonAsync(Routes.UpdateOrder(created.Id), new { product = "Coffee", quantity = 3 });
        Assert.Equal(HttpStatusCode.OK, updated.StatusCode);
        var order = (await updated.Content.ReadFromJsonAsync<Order>())!;
        Assert.Equal(("Coffee", 3), (order.Product, order.Quantity));
        Assert.Equal(created.CreatedAt, order.CreatedAt);
        Assert.True(order.UpdatedAt > created.UpdatedAt);

        Assert.Equal(HttpStatusCode.NoContent, (await ana.DeleteAsync(Routes.DeleteOrder(created.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await ana.GetAsync(Routes.ShowOrder(created.Id))).StatusCode);
    }

    [Fact]
    public async Task Another_user_can_neither_see_nor_change_an_order()
    {
        var order = await CreateAsync(As("ana-owner"));
        var bob = As("bob-other");

        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync(Routes.ShowOrder(order.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound,
            (await bob.PutAsJsonAsync(Routes.UpdateOrder(order.Id), new { product = "Stolen", quantity = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.DeleteAsync(Routes.DeleteOrder(order.Id))).StatusCode);
        Assert.Equal(0, (await bob.GetFromJsonAsync<Page>(Routes.ListOrders()))!.Total);

        Assert.Equal("Tea", (await As("ana-owner").GetFromJsonAsync<Order>(Routes.ShowOrder(order.Id)))!.Product);
    }

    [Fact]
    public async Task The_list_is_paged()
    {
        var ana = As("ana-paging");
        foreach (var product in new[] { "One", "Two", "Three" })
        {
            await CreateAsync(ana, product);
            app.Clock.Advance(TimeSpan.FromSeconds(1)); // the test clock stands still unless moved
        }

        var first = (await ana.GetFromJsonAsync<Page>($"{Routes.ListOrders()}?page=1&pageSize=2"))!;
        var second = (await ana.GetFromJsonAsync<Page>($"{Routes.ListOrders()}?page=2&pageSize=2"))!;

        Assert.Equal(3, first.Total);
        Assert.Equal(["Three", "Two"], first.Items.Select(o => o.Product));
        Assert.Equal(["One"], second.Items.Select(o => o.Product));
    }

    [Fact]
    public async Task Orders_need_a_signed_in_caller() =>
        Assert.Equal(HttpStatusCode.Unauthorized, (await app.CreateClient().GetAsync(Routes.ListOrders())).StatusCode);

    [Fact]
    public async Task A_bad_order_is_rejected()
    {
        var response = await As("ana-invalid").PostAsJsonAsync(Routes.CreateOrder(), new { product = "", quantity = 0 });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync();
        Assert.Contains("\"product\"", body);
        Assert.Contains("\"quantity\"", body);
    }
}
```

`ClientAs` signs a test in without a password. `Routes` is generated from your endpoints.

## 6. Check it

```bash
osfx check        # ends with: osfx check: ok (9 passed, 0 failed)
```

Try it by hand. SQLite never migrates an existing database, so delete the old one first (this loses local data):

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
dotnet run --project src/Shop
```

In another terminal:

```bash
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c jar -H "$H" $B/auth/register -d '{"email":"ana@example.com","password":"a long enough password"}'
curl --http1.1 -b jar -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'    # 201
curl --http1.1 -b jar "$B/orders?page=1&pageSize=2"                            # {"items":[...],"page":1,"pageSize":2,"total":1}
curl --http1.1 $B/orders                                                       # 401 unauthenticated
```

## Common errors

| What you see | Do |
|---|---|
| `error OSFX017 ... touches every user's 'Order'` | Chain `.OwnedBy(user)` |
| `500` `server_error`, and the log says `no such table: Orders` | Delete `src/Shop/shop.db` and `src/Shop/shop.db-*`, and start again |
| `'Routes' does not contain a definition for ...` | Fix the `OSFX` error on that endpoint first |
| The list test gets the wrong order | The test clock stands still. Call `app.Clock.Advance` between creates |
| `osfx check` fails with `Write this test.` | A generated test file is still there. Delete it |

## Limits

- The scaffolds are a starting point. They have no `OwnedBy`, and the list is not paged.
- `OwnedBy` is for rows that belong to one person. For rows that belong to an organisation, see [an app for teams](team-app.md).

## Next

- [Change the model](change-the-model.md): add and rename a column without losing data.
- [Upload a file](upload-a-file.md): attach a receipt to an order.
- [Authorization](../guide/authorization.md#users-own-data)
