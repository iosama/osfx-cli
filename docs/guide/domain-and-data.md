# Domain and data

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

- Change state only through methods, and return a union of outcomes.
- Value objects are records.
- Domain code doesn't call the database or other services; features do that around it.

## Timestamps and soft delete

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

Then add a migration (`osfx make:migration PostLifecycle`). For a table that has rows, set `UpdatedAt` from `CreatedAt` in that migration.

- **Times** are UTC, from the app's `TimeProvider`, so tests control them. A `CreatedAt` you set yourself (imports, seed data) is kept.
- **Delete** as usual: `db.Posts.Remove(post)` then save. The row is hidden from every query, and what belongs to it (owned values, loaded children) is kept.
- **See deleted rows:** `db.Posts.IgnoreQueryFilters([OsfxEntities.SoftDeleteFilter])`.
- **Restore:** `db.Restore(post)` then save.

Know the limits:

- `ExecuteDelete` and `ExecuteUpdate` go straight to the database. `ExecuteUpdate` doesn't touch `UpdatedAt`. `ExecuteDelete` would delete for real, so it doesn't build (OSFX021) unless the chain says `IgnoreQueryFilters()`:

  ```csharp
  // purge what was deleted over 30 days ago
  await db.Posts.IgnoreQueryFilters().Where(p => p.DeletedAt < cutoff).ExecuteDeleteAsync(ct);
  ```
- Children aren't hidden with their parent. Query them through the parent, or make them `ISoftDeletable` and delete them too.
- A unique index still counts deleted rows.
- EF doesn't mix named and unnamed query filters: name your own (`HasQueryFilter("Tenant", ...)`) on a soft-deletable entity.

## Ids

Every key is a UUIDv7 the class assigns itself: unguessable, still in creation order, and known before the save.

```csharp
public Guid Id { get; init; } = Guid.CreateVersion7();
```

```csharp
protected override void ConfigureConventions(ModelConfigurationBuilder builder) =>
    builder.UseUtcDateTimes().UseGuidKeys();   // new apps have this
```

`UseGuidKeys` tells EF these keys are never its to generate. Without it, a new child added to a loaded parent is saved as an update and fails. An id tells whoever sees it when the row was created; don't use it where that is a secret.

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
| Database | A `uuid` column; the prefix isn't stored |
| Endpoints | `[Endpoint("GET", "/posts/{id}")]` with `Handle(PostId id, ...)`, and `Routes.ShowPost(post.Id)` |
| Another prefix, or a bare UUID | Refused with `400` `invalid` before `Handle` runs |
| OpenAPI | A string with its pattern |

- It works on aggregates and plain entities alike; `[Aggregate]` is a separate thing.
- Treat the prefix as part of your API: changing it breaks every id clients have kept. Adding `[TypedId]` to an existing `Guid` key needs no data migration, but does change what clients see.
- Prefixes are lowercase letters and underscores (OSFX018).
- Identity users keep `Guid` ids, so `[TypedId]` doesn't apply to your user class.

Need a column that can point at **any** kind of entity, such as an audit log's subject? Use `TypeId` from [FastIDs.TypeId](https://github.com/firenero/TypeId), which keeps the prefix:

```csharp
using FastIDs.TypeId;

public required TypeId Subject { get; init; }          // TypeId.Parse(post.Id.ToString())

builder.UseTypeIdColumns();                            // in ConfigureConventions; UseTypedIds() already does this
```

It's stored as text and reads and writes as a string in JSON. Don't use the `FastIDs.TypeId.EntityFramework` package: 1.0.0 targets EF Core 8 and fails on 11.

## EF Core rules

| Rule | Enforced by |
|---|---|
| No query inside a loop: load once with `Where(x => ids.Contains(x.Id))`, `Include` or a projection | OSFX002 |
| No lazy loading | OSFX003 |
| A user's rows are read through `OwnedBy` ([ownership](authorization.md#users-own-data)) | OSFX017 |
| Read-only queries project to a response record or use `AsNoTracking()` | review |
| Concurrent writes: give contended aggregates a concurrency token (Postgres `xmin`) | review |

A concurrency conflict surfaces as 409 `concurrency_conflict` without a try/catch.

## Time

Use `TimeProvider`, store UTC, and add this to your DbContext (new apps have it) so SQLite and Postgres agree:

```csharp
protected override void ConfigureConventions(ModelConfigurationBuilder builder) => builder.UseUtcDateTimes().UseGuidKeys();
```

## Migrations

After changing the model, from the repository root:

```bash
dotnet tool restore     # once
osfx make:migration <Name> --project src/MyService
osfx migrate:status --project src/MyService
```

SQLite (`dotnet run`) doesn't use migrations: delete the `.db` file to rebuild it.

Give each service an `IDesignTimeDbContextFactory` so the tools build the Postgres model without running the app. EF prefers the factory over the app's setup, so it must read `ConnectionStrings__<name>` when set (the AppHost's migrations resource passes it), with a placeholder otherwise. The AppHost applies migrations before the service starts (`AddEFMigrations`). Never call `EnsureCreated` or `Migrate` from features.

## Idempotency

For your own callers, use [`[Idempotent]`](results-and-errors.md#safe-retries-idempotency-keys). For calls you make:

Anything that calls another system with side effects (a ledger, a payment provider) sends an idempotency key built from the request's own identifiers, e.g. `hold:{id}:capture:{reference}`. Then the HTTP resilience handler, the client and background jobs can all retry safely.

## Pagination

`Osfx.Data` pages any ordered query. Return lists this way rather than unbounded or with a fixed `Take`.

```csharp
public static async Task<Ok<Paged<Response>>> Handle([AsParameters] PageQuery page, AppDb db, CancellationToken ct) =>
    TypedResults.Ok(await db.Posts
        .OrderByDescending(p => p.CreatedAt).ThenByDescending(p => p.Id)
        .ToPageAsync(page, p => new Response(p.Id, p.Title), ct));
```

`?page=2&pageSize=50` answers `{ "items": [...], "page": 2, "pageSize": 50, "total": 120 }`. The default size is 20 and the maximum 100; out-of-range values are brought into range. The query must be ordered (it won't compile otherwise); end with a unique column.

This is offset paging: rows inserted while a client pages can shift between pages.

