# Domain and data

<!-- description: Add an entity and a migration, write rows safely, and use timestamps, soft delete, ids, aggregates and paging with EF Core. -->

Add an entity and a migration, write rows safely, and add or rename a column without losing data. This page also covers timestamps, soft delete, ids, aggregates and paging with Entity Framework Core (EF Core).

**You need** an app made by `osfx new Shop` ([Quickstart](../getting-started.md)). The commands run in the `Shop` folder.

## Add an entity

Add the class, register it on the `DbContext`, then migrate.

1. Create `src/Shop/Data/Order.cs`:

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

2. In `src/Shop/Data/AppDb.cs`, add the set:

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

3. Add the migration:

   ```bash
   osfx make:migration AddOrders --project src/Shop
   osfx migrate:status --project src/Shop      # ok: the model matches
   ```

4. Delete the local database, so `dotnet run` creates it with the new table. **All local data is lost.**

   ```bash
   rm -f src/Shop/shop.db src/Shop/shop.db-*
   ```

For the endpoints and tests, see [build a whole resource](../getting-started.md#build-a-whole-resource). To add or rename a column, see [change the model](#change-the-model).

## Writing rows

A row of an [owned](authorization.md#users-own-data) entity (`IOwned`) is loaded through `OwnedBy`, then changed. From a `DELETE` endpoint:

```csharp
var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
if (order is null)
    return TypedResults.NotFound();

db.Remove(order);
await db.SaveChangesAsync(ct);
```

`Add` needs no load: set `OwnerId = user.UserId()`.

In an endpoint, `Remove`, `Update`, `Attach` and `Entry` on a row that did not come from `OwnedBy` don’t build. A row made from the caller’s id could be somebody else’s:

```
error OSFX038: Endpoint 'DeleteOrder' writes a 'Order' it didn't load through .OwnedBy(user). Load it that way first, or put [AllOwners] on Handle if that is meant.
```

**Tenant rows** ([tenancy](tenancy.md), `ITenanted`) must be loaded before you write them too. Every `UPDATE` and `DELETE` also matches on the tenant. A row built from an id, never loaded, matches nothing and the request answers `409 concurrency_conflict`.

## DDD where it pays

Use an aggregate only where real rules live: balances, limits, state machines. Plain entities and `Select` projections are fine everywhere else. There are no repositories over EF Core, no Application/Domain/Infrastructure projects and no mediator.

```csharp
[Aggregate]
public sealed class Hold
{
    private readonly List<HoldCapture> _captures = [];
    private Hold() { }                                   // EF Core

    public long Amount { get; private set; }             // private set only (OSFX009)
    public IReadOnlyList<HoldCapture> Captures => _captures;  // read-only view (OSFX010)

    public CaptureResult Capture(string reference, long amount, TimeProvider clock) { ... }
}
```

- Change state only through methods, and return a [union of outcomes](results-and-errors.md#operation-outcomes-unions).
- Value objects are records.
- Domain code doesn’t call the database or other services; features do that around it.

## Timestamps and soft delete

Osfx can stamp rows and hide deleted ones for you.

```csharp
public sealed class Post : ITimestamped, ISoftDeletable
{
    // ...
    public DateTime CreatedAt { get; private set; }   // set when added
    public DateTime UpdatedAt { get; private set; }   // set on every change
    public DateTime? DeletedAt { get; private set; }  // set instead of deleting
}
```

Switch them on once, where the context is registered (a new app already does, in `Data/Database.cs`):

```csharp
builder.Services.ConfigureDbContext<AppDb>(options => options.UseOsfxEntities());
```

A built-in module’s own context derives from `OsfxDbContext` instead: the same filters come from the base, including entities the derived context registers after `base.OnModelCreating`. Override `Schema` (or call `HasDefaultSchema`) so each module keeps its tables in its own schema; a module project that skips that fails with OSFX040.

Then add a migration (`osfx make:migration PostLifecycle --project src/Shop`). For a table that has rows, set `UpdatedAt` from `CreatedAt` in that migration.

- **Times** are UTC, from the app’s `TimeProvider`, so tests control them. A `CreatedAt` you set yourself (imports, seed data) is kept.
- **Delete** as usual: `db.Posts.Remove(post)` then save. The row is hidden from every query, and what belongs to it (owned values, loaded children) is kept.
- **See deleted rows:** `db.Posts.IgnoreQueryFilters([OsfxEntities.SoftDeleteFilter])`.
- **Restore:** `db.Restore(post)` then save.

Limits:

- `ExecuteDelete` and `ExecuteUpdate` go straight to the database. `ExecuteUpdate` doesn’t touch `UpdatedAt`. `ExecuteDelete` would delete for real, so it doesn’t build (OSFX021) unless the chain says `IgnoreQueryFilters()`:

  ```csharp
  // purge what was deleted over 30 days ago
  await db.Posts.IgnoreQueryFilters().Where(p => p.DeletedAt < cutoff).ExecuteDeleteAsync(ct);
  ```
- Children aren’t hidden with their parent. Query them through the parent, or make them `ISoftDeletable` and delete them too.
- A unique index still counts deleted rows.
- EF doesn’t mix named and unnamed query filters: name your own (`HasQueryFilter("Archived", ...)`) on a soft-deletable entity.

## Ids

Every key is a UUIDv7 the class assigns itself: unguessable, still in creation order, and known before the save.

```csharp
public Guid Id { get; init; } = Guid.CreateVersion7();
```

A new app’s `AppDb` already has:

```csharp
protected override void ConfigureConventions(ModelConfigurationBuilder builder) => builder.UseUtcDateTimes().UseGuidKeys();
```

`UseGuidKeys` tells EF these keys are never its to generate. Without it, a new child added to a loaded parent is saved as an update and fails. An id tells whoever sees it when the row was created; don’t use it where that is a secret.

### Prefixed ids

Add `[TypedId]` to give an entity its own id type, written as a [TypeID](https://github.com/jetify-com/typeid):

```csharp
[TypedId("post")]
public sealed class Post
{
    public PostId Id { get; init; } = PostId.New();   // PostId is generated
}

public sealed class Comment
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public required PostId PostId { get; init; }      // can't be given a UserId by mistake
}
```

and add `UseTypedIds()`:

```csharp
builder.UseUtcDateTimes().UseGuidKeys().UseTypedIds();
```

| Where | What you get |
|---|---|
| URLs and JSON | `post_01h455vb4pex5vsknk084sn02q` |
| Database | A `uuid` column; the prefix isn’t stored |
| Endpoints | `[Endpoint("GET", "/posts/{id}")]` with `Handle(PostId id, ...)`, and `Routes.ShowPost(post.Id)` |
| Another prefix, or a bare UUID | Refused with `400` `invalid` before `Handle` runs |
| OpenAPI | A string with its pattern |

- It works on aggregates and plain entities alike; `[Aggregate]` is a separate thing.
- Treat the prefix as part of your API: changing it breaks every id clients have kept. Adding `[TypedId]` to an existing `Guid` key needs no data migration, but does change what clients see.
- Prefixes are lowercase letters and underscores (OSFX018).
- Identity users keep `Guid` ids, so `[TypedId]` doesn’t apply to your user class.

Need a column that can point at **any** kind of entity, such as an audit log’s subject? Use `TypeId` from [FastIDs.TypeId](https://github.com/firenero/TypeId), which keeps the prefix:

```csharp
using FastIDs.TypeId;

public required TypeId Subject { get; init; }          // TypeId.Parse(post.Id.ToString())

builder.UseTypeIdColumns();                            // in ConfigureConventions; UseTypedIds() already does this
```

It’s stored as text and reads and writes as a string in JSON. Don’t use the `FastIDs.TypeId.EntityFramework` package: 1.0.0 targets EF Core 8 and fails on 11.

## EF Core rules

The analyzers enforce these rules for queries and saves.

| Rule | Enforced by |
|---|---|
| No query inside a loop: load once with `Where(x => ids.Contains(x.Id))`, `Include` or a projection | OSFX002 |
| No lazy loading | OSFX003 |
| A user’s rows are read through `OwnedBy`, and written only if loaded that way ([ownership](authorization.md#users-own-data)) | OSFX017, OSFX038 |
| Read-only queries project to a response record or use `AsNoTracking()` | review |
| Concurrent writes: give contended aggregates a concurrency token (Postgres `xmin`) | review |

A concurrency conflict surfaces as 409 `concurrency_conflict` without a try/catch.

## Time

Use `TimeProvider` and store UTC. `UseUtcDateTimes()` (above) makes SQLite and Postgres agree.

## Migrations

After changing the model, from the repository root:

```bash
osfx make:migration <Name> --project src/Shop
osfx migrate:status --project src/Shop
```

Read the new file in `Data/Migrations` before you commit it. `osfx migrate:remove --project src/Shop` removes the last one, only if no database has applied it.

| Database | What applies the change |
|---|---|
| Postgres (`aspire run`) | The migrations, before the app starts |
| SQLite (`dotnet run`, tests) | No migrations. An existing `shop.db` is left as it is |

So after a model change, delete `shop.db` (loses local data), or add the column yourself with `ALTER TABLE`. [Change the model](#change-the-model) shows both, and how to rename without losing data.

| Error | Fix |
|---|---|
| `500`, log says `no such table` or `no such column` | The old `shop.db`: see above |
| `migrate:status` or `osfx check` says the model changed | Run `osfx make:migration <Name>` |
| `Build failed` from a migration command | Run `osfx check` to see the errors |
| Warning: “this migration can lose data” | Read `Up`. For a rename, use `RenameColumn` or `RenameTable`, not drop and add |

`osfx check` runs the same pending-model comparison as `migrate:status` for every DbContext that has migrations, without a database.

Each service needs an `IDesignTimeDbContextFactory` so the tools build the Postgres model without running the app (a new app has one). EF prefers the factory over the app’s setup, so it must read `ConnectionStrings__<name>` when set (the AppHost’s migrations resource passes it), with a placeholder otherwise. The AppHost applies migrations before the service starts (`AddEFMigrations`). Never call `EnsureCreated` or `Migrate` from features.

## Change the model

Add a `ShippingNote` column to orders, rename it to `DeliveryInstructions`, and keep the data. The steps use the `Order` entity and endpoints from [build a whole resource](../getting-started.md#build-a-whole-resource). For Postgres you need the [Aspire CLI](https://aspire.dev) and Docker or OrbStack; for the SQLite commands, the `sqlite3` tool.

| You run | Database | After a model change |
|---|---|---|
| `aspire run` | Postgres | Migrations are applied before the API starts |
| `dotnet run` | SQLite, `src/Shop/shop.db` | Nothing happens. You delete the file or change it yourself |
| Tests | SQLite, a new file | Built from the model. Nothing to do |

### Add a column

Add the property in `src/Shop/Data/Order.cs`:

```csharp
public string? ShippingNote { get; set; }
```

In the same file, add this inside `Configure` of its `Configuration` class:

```csharp
order.Property(o => o.ShippingNote).HasMaxLength(500);
```

Then let the API read and write it. Change these lines in the files under `src/Shop/Features/Orders/`:

```csharp
// ShowOrder.cs
public sealed record Response(Guid Id, string Product, int Quantity, string? ShippingNote, DateTime CreatedAt, DateTime UpdatedAt)
{
    public static Response From(Order o) => new(o.Id, o.Product, o.Quantity, o.ShippingNote, o.CreatedAt, o.UpdatedAt);
}

// ListOrders.cs, the projection
.ToPageAsync(page, o => new ShowOrder.Response(o.Id, o.Product, o.Quantity, o.ShippingNote, o.CreatedAt, o.UpdatedAt), ct));

// CreateOrder.cs and UpdateOrder.cs, the Input record
public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity, [StringLength(500)] string? ShippingNote = null);

// CreateOrder.cs, in Handle
var order = new Order { OwnerId = user.UserId(), Product = input.Product.Trim(), Quantity = input.Quantity, ShippingNote = input.ShippingNote };

// UpdateOrder.cs, in Handle, next to the other assignments
order.ShippingNote = input.ShippingNote;
```

Make the migration:

```bash
osfx make:migration AddShippingNote --project src/Shop
osfx migrate:status --project src/Shop
```

The new file in `src/Shop/Data/Migrations/` adds a nullable column, so existing rows are safe.

### Apply the column

On Postgres, run the app. The migration is applied before the API starts, and the data stays between runs.

```bash
aspire run
```

SQLite doesn’t change an existing `shop.db`. Without a fix, `GET /orders` answers `500` and the log says `no such column`. Stop the app, then pick one command:

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*       # start over: all local data is lost

# or keep the rows
sqlite3 src/Shop/shop.db 'ALTER TABLE "Orders" ADD COLUMN "ShippingNote" TEXT NULL;'
```

### Rename a column

Rename `ShippingNote` to `DeliveryInstructions` in the entity, in its configuration and in the four endpoints. **Don’t rename it in old files under `Data/Migrations/`.**

```bash
osfx make:migration RenameShippingNote --project src/Shop
```

**Open the new file before you apply it.** A rename alone looks like this, with no warning:

```csharp
protected override void Up(MigrationBuilder migrationBuilder)
{
    migrationBuilder.RenameColumn(
        name: "ShippingNote",
        table: "Orders",
        newName: "DeliveryInstructions");
}
```

If you rename **and** change the length in one migration, EF writes `DropColumn` and `AddColumn` instead, and **the data is lost**. `osfx make:migration` warns that the migration can lose data. Rename in one migration, and change the type or length in another.

To undo a migration that no database has applied, run `osfx migrate:remove --project src/Shop`.

For an existing `shop.db`, rename the column yourself. On Postgres, `aspire run` applies the migration.

```bash
sqlite3 src/Shop/shop.db 'ALTER TABLE "Orders" RENAME COLUMN "ShippingNote" TO "DeliveryInstructions";'
```

### Check the change

Run the check and the migration status:

```bash
osfx check
osfx migrate:status --project src/Shop
```

Then start the app and list your orders. The values you saved before the rename are under `deliveryInstructions`:

```bash
curl --http1.1 -b jar https://localhost:7080/orders
```

If you deleted the database, [register again](../getting-started.md#try-the-orders-by-hand) first.

| What you see | Do |
|---|---|
| `500`, log says `no such column` | The SQLite file has the old schema. Delete it or use `ALTER TABLE` |
| `migrate:status` exits with 1 | You changed the model and made no migration |
| An empty migration | The model didn’t change. Run `osfx migrate:remove` |
| `Build failed` from `make:migration` or `migrate:status` | Run `osfx check` to see the error |

Keep these limits in mind:

- Renaming a property also renames the JSON field. This breaks clients that use the old name, so change the API contract on purpose.
- The migrations are generated for Postgres. Don’t apply them to SQLite.
- These steps don’t cover rolling back with `Down`, or applying migrations in production.

## Idempotency

For your own callers, use [`[Idempotent]`](results-and-errors.md#safe-retries-idempotency-keys). For calls you make:

Anything that calls another system with side effects (a ledger, a payment provider) sends an idempotency key built from the request’s own identifiers, e.g. `hold:{id}:capture:{reference}`. Then the HTTP resilience handler, the client and background jobs can all retry safely.

## Pagination

Return lists a page at a time. A complete endpoint, `src/Shop/Features/Orders/ListOrders.cs`, using a response record in `ShowOrder`:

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

with, in `ShowOrder.cs`:

```csharp
public sealed record Response(Guid Id, string Product, int Quantity, DateTime CreatedAt, DateTime UpdatedAt);
```

`?page=2&pageSize=50` answers `{ "items": [...], "page": 2, "pageSize": 50, "total": 120 }`. The default size is 20 and the maximum 100; out-of-range values are brought into range. The query must be ordered (it won’t compile otherwise); end with a unique column.

This is offset paging: rows inserted while a client pages can shift between pages.

## Next

[Build a whole resource](../getting-started.md#build-a-whole-resource) · [Testing](testing.md)
