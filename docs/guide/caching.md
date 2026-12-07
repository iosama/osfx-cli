# Caching

You code against .NET's own [`HybridCache`](https://learn.microsoft.com/aspnet/core/performance/caching/hybrid). Osfx registers it and connects the shared level.

```bash
osfx add cache      # or: dotnet add src/Shop package Osfx.Cache
```

```csharp
builder.AddOsfxCache();
```

```csharp
public static async Task<Ok<Response[]>> Handle(AppDb db, HybridCache cache, CancellationToken ct) =>
    TypedResults.Ok(await cache.GetOrCreateAsync("authors",
        async token => await Query(db).ToArrayAsync(token),
        tags: ["posts"], cancellationToken: ct));

// after a write that changes it
await cache.RemoveByTagAsync("posts", ct);
```

Without a `ConnectionStrings:cache`, entries live in each process's memory, so tests and `dotnet run` need nothing.

## A shared cache with Aspire

The AppHost needs `Aspire.Hosting.Valkey`.

Project AppHost (`AppHost.cs`):

```csharp
var cache = builder.AddValkey("cache");
builder.AddDotnetProject("api", "../Shop/Shop.csproj")
    .WithReference(cache)
    .WaitFor(cache);
```

File-based AppHost (`apphost.cs`): add the package line with the other `#:package` lines, at the same version, then the same two calls on your resource.

```csharp
#:package Aspire.Hosting.Valkey@17.0.1
```

The resource must be named `cache`. [Valkey](https://valkey.io) is BSD-licensed; `AddRedis` works the same way if you prefer Redis ([its licenses](https://redis.io/legal/licenses/)).

## Defaults

An entry lives 5 minutes, and 1 minute in an instance's memory. Change them per call (`HybridCacheEntryOptions`) or for all: `builder.AddOsfxCache(options => ...)`.

## What to watch

- **Tenant data**: use `GetOrCreateForTenantAsync` (see [tenancy](tenancy.md#cache)): key and tags carry the tenant and the factory runs for it.
- **Per-user data needs the user in the key.** `$"notes:{user.UserId()}"`. A shared key would serve one user another's data, so it doesn't build (OSFX022). The check sees the user read inside the call; it can't see into a method you pass only a plain id to.
- **Removing doesn't reach other instances' memory.** They can serve the old value until it expires there. Don't cache balances or permissions.
- **One factory per key per instance** runs at a time. It is not a distributed lock.
- **Values are serialized** with System.Text.Json: cache plain records, not entities.
