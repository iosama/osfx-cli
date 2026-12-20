# Change the model

<!-- description: Add a column and rename it without losing data, on local SQLite and on Postgres. -->

Goal: add `ShippingNote` to orders, then rename it to `DeliveryInstructions`, and keep the data.

## Before you start

- The app from [your first feature](first-feature.md), with its `Order` entity.
- For Postgres: the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.
- For the SQLite commands: the `sqlite3` tool.

Know where your data lives:

| You run | Database | After a model change |
|---|---|---|
| `aspire run` | Postgres | Migrations are applied before the API starts |
| `dotnet run` | SQLite, `src/Shop/shop.db` | Nothing happens. You delete the file or change it yourself |
| Tests | SQLite, a new file | Built from the model. Nothing to do |

## 1. Add the column

Add the property in `src/Shop/Data/Order.cs`:

```csharp
public string? ShippingNote { get; set; }
```

In the same file, inside `Configure` of its `Configuration` class:

```csharp
order.Property(o => o.ShippingNote).HasMaxLength(500);
```

Then let the API read and write it. `src/Shop/Features/Orders/ShowOrder.cs`:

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
    public sealed record Response(Guid Id, string Product, int Quantity, string? ShippingNote, DateTime CreatedAt, DateTime UpdatedAt)
    {
        public static Response From(Order o) => new(o.Id, o.Product, o.Quantity, o.ShippingNote, o.CreatedAt, o.UpdatedAt);
    }

    public static async Task<Results<Ok<Response>, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Orders.OwnedBy(user).AsNoTracking().FirstOrDefaultAsync(o => o.Id == id, ct) is { } order
            ? TypedResults.Ok(Response.From(order))
            : TypedResults.NotFound();
}
```

`src/Shop/Features/Orders/ListOrders.cs`:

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
            .ToPageAsync(page, o => new ShowOrder.Response(o.Id, o.Product, o.Quantity, o.ShippingNote, o.CreatedAt, o.UpdatedAt), ct));
}
```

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
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity, [StringLength(500)] string? ShippingNote = null);

    public static async Task<Created<ShowOrder.Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = new Order { OwnerId = user.UserId(), Product = input.Product.Trim(), Quantity = input.Quantity, ShippingNote = input.ShippingNote };
        db.Orders.Add(order);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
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
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity, [StringLength(500)] string? ShippingNote = null);

    public static async Task<Results<Ok<ShowOrder.Response>, NotFound, ValidationProblem>> Handle(
        Guid id, Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
        if (order is null)
            return TypedResults.NotFound();

        order.Product = input.Product.Trim();
        order.Quantity = input.Quantity;
        order.ShippingNote = input.ShippingNote;
        await db.SaveChangesAsync(ct);

        return TypedResults.Ok(ShowOrder.Response.From(order));
    }
}
```

## 2. Make the migration

```bash
osfx make:migration AddShippingNote --project src/Shop
osfx migrate:status --project src/Shop
```

The new file in `src/Shop/Data/Migrations/` adds a nullable column. Existing rows are safe.

## 3. Apply it

**Postgres.** Run the app. The migration is applied before the API starts, and the data stays between runs.

```bash
aspire run
```

**SQLite.** An existing `shop.db` is not changed. Without a fix, `GET /orders` answers `500` and the log says `no such column`. Stop the app, then pick one:

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*       # start over: all local data is lost

# or keep the rows
sqlite3 src/Shop/shop.db 'ALTER TABLE "Orders" ADD COLUMN "ShippingNote" TEXT NULL;'
```

## 4. Rename the column

Rename `ShippingNote` to `DeliveryInstructions` in the entity, in `AppDb` and in the four endpoints. Do **not** rename it in old files under `Data/Migrations/`.

```bash
osfx make:migration RenameShippingNote --project src/Shop
```

**Open the new file.** A rename looks like this:

```csharp
protected override void Up(MigrationBuilder migrationBuilder)
{
    migrationBuilder.RenameColumn(
        name: "ShippingNote",
        table: "Orders",
        newName: "DeliveryInstructions");
}
```

A rename alone is written as `RenameColumn`, with no warning. If you rename **and** change the length in one migration, EF writes `DropColumn` and `AddColumn` instead, and the data is lost. Do not rely on a warning: always open the file. Rename in one migration, and change the type or length in another. To undo a migration that no database has applied: `osfx migrate:remove --project src/Shop`.

For an existing `shop.db`:

```bash
sqlite3 src/Shop/shop.db 'ALTER TABLE "Orders" RENAME COLUMN "ShippingNote" TO "DeliveryInstructions";'
```

On Postgres, `aspire run` applies it.

## Check it worked

```bash
osfx check
osfx migrate:status --project src/Shop
```

Then start the app and list your orders. The values you saved before the rename are there, under `deliveryInstructions`:

```bash
curl --http1.1 -b jar https://localhost:7080/orders
```

If you deleted the database, register again first ([first feature, step 6](first-feature.md#6-check-it)).

## Common errors

| What you see | Do |
|---|---|
| `500`, log says `no such column` | The SQLite file has the old schema. Delete it or use `ALTER TABLE` |
| `migrate:status` exits with 1 | You changed the model and made no migration |
| An empty migration | The model did not change. `osfx migrate:remove` |
| `Build failed` from `make:migration` or `migrate:status` | Run `osfx check` to see the error |

## Limits

- Renaming a property also renames the JSON field. This breaks clients that use the old name. Change the API contract on purpose.
- The migrations are generated for Postgres. Do not apply them to SQLite.
- Rolling back with `Down`, and applying migrations in production, are not covered here.

## Next

- [Upload a file](upload-a-file.md)
- [Migrations](../guide/domain-and-data.md#migrations)
