# Data

Docs: https://osfx.dev/docs/guide/domain-and-data, https://osfx.dev/docs/getting-started

## An owned entity

`osfx make:entity Order` writes `Data/Order.cs` and adds the `DbSet`. `--tenant` for `ITenanted`, `--shared` for rows everyone sees.

```csharp
namespace Shop.Data;

public sealed class Order : IOwned, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public required string OwnerId { get; set; }   // user.UserId(); no foreign key to users
    public required string Product { get; set; }
    public int Quantity { get; set; }
    public DateTime CreatedAt { get; private set; }
    public DateTime UpdatedAt { get; private set; }

    internal sealed class Configuration : IEntityTypeConfiguration<Order>
    {
        public void Configure(EntityTypeBuilder<Order> order)
        {
            order.Property(o => o.Product).HasMaxLength(200);
            order.HasIndex(o => o.OwnerId);
        }
    }
}
```

The entity's rules go there, not in `OnModelCreating`.

## A paged list

```csharp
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

- End the ordering on a unique column. `?page=2&pageSize=50`; 20 by default, 100 at most.
- Read-only: project to a `Response` with `Select`, or `AsNoTracking()`. Load related rows once (`Include`, projection, `ids.Contains(...)`).
- `[AllOwners]` on `Handle` is only for public or admin access.

## Change the model

1. `osfx make:migration <Name> --project <App>`, then `osfx migrate:status --project <App>` (or `osfx check`: it fails on pending model changes for every DbContext with migrations, with no database).
2. Read the migration. A rename must be `RenameColumn`, not drop and add. Rename in one migration and change the type or length in another.
3. SQLite (`dotnet run`) creates the database once and ignores migrations. After a change it fails with `no such table` or `no such column` (500). Delete `shop.db` and `shop.db-*` (loses local data; ask first) or `ALTER TABLE` by hand. `aspire run` applies migrations to Postgres.

Undo a migration no database has applied: `osfx migrate:remove`. If `make:migration` only says the build failed, run `osfx check`.

## What Osfx does for you

- `ITimestamped` (`CreatedAt`, `UpdatedAt`) and `ISoftDeletable` (`DeletedAt`): declare `private set`, never assign. `Remove` soft-deletes. `ExecuteUpdate` skips `UpdatedAt`. `ExecuteDelete` on soft-deletable rows is OSFX021 (OSFX020: not switched on).
- Prefixed ids: `[TypedId("post")]` on the entity generates `PostId`. Declare `public PostId Id { get; init; } = PostId.New();`, use `PostId` in `Handle`, records and foreign keys, route `{id}`, and call `UseTypedIds()` in `ConfigureConventions`. Never change a prefix clients have seen.
- The DbContext calls `UseGuidKeys()`.

## Aggregates (only where rules live)

`[Aggregate]` for balances, state machines, limits: `private set` only (OSFX009), collections as `IReadOnlyList<T>` over a private `List<T>` (OSFX010), changes through methods that return a union. Value objects are records.

## Fake data

`osfx make:factory <Entity>` (Bogus). Development data: `osfx make:seeder <Name>` + `builder.AddOsfxSeeder<Name>()`; it runs every start, so return early if data exists.
