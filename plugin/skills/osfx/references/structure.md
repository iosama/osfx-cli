# Where code goes

| Code | File |
|---|---|
| An endpoint, its `Input`, `Response` and result union | `Features/<Area>/<VerbNoun>.cs` |
| Rules or calculations two endpoints of an area need, or a `Handle` past about 40 lines | `Features/<Area>/<Job>.cs` |
| A message handler | `Features/<Area>/<Name>.cs` |
| An entity and its EF rules | `Data/<Name>.cs` |
| An enum or value object | its own file beside the entity |
| `DbSet`s, conventions, `MapOsfx...` calls | `Data/AppDb.cs` |
| A client for another system, with its request and response types | `Integrations/<System>/` |

In a modular monolith the same folders are inside `src/<App>.<Module>`.

## Rules

- One top-level type per file, named like the file. A union and its cases may share. Nested types (`Input`, `Configuration`) don't count.
- No `Domain/`, `Services/`, `Models/`, `Helpers/` or `Dtos/` folders: use the places above.
- Extract when a second caller needs it, it calls another system, or `Handle` is long. Not before.
- Extracted logic is a concrete class named for its job (`OrderPricing`, not `OrderService`). Add an interface only for a second implementation. Register it in `Program.cs`, or make it `static` when it needs no services.
- A response shared by several endpoints of an area stays nested in the `Show...` endpoint.

## An entity file

```csharp
namespace Shop.Data;

public sealed class Order : IOwned, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public required string OwnerId { get; set; }
    public required string Product { get; set; }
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

The DbContext reads every `Configuration` with `model.ApplyConfigurationsFromAssembly(typeof(AppDb).Assembly);`. In an older app without that line, `osfx make:entity` adds it. Move an existing entity out of the DbContext file only when asked or when you are already changing it.
