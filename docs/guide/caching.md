# Caching

<!-- description: Cache query results with .NET's HybridCache: per-user keys, tags, invalidation, and a shared Valkey cache under Aspire. -->

Cache the result of a query, and drop it when a write changes it. You code against .NET's own [`HybridCache`](https://learn.microsoft.com/aspnet/core/performance/caching/hybrid). Osfx registers it and connects the shared level.

**You need:** an app from `osfx new Shop`. It has the `Notes` feature used below.

## 1. Add the battery

```bash
osfx add cache
```

It adds the `Osfx.Cache` package, a Valkey resource in the AppHost, and this line in `Program.cs`:

```csharp
builder.AddOsfxCache();
```

`dotnet run` and tests need no server: entries live in the process's memory.

## 2. Cache a query

`src/Shop/Features/Notes/CountMyNotes.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.Caching.Hybrid;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("GET", "/notes/count")]
[Access(Access.Authenticated)]
public static class CountMyNotes
{
    public sealed record Response(int Count);

    public static async Task<Ok<Response>> Handle(AppDb db, HybridCache cache, ClaimsPrincipal user, CancellationToken ct)
    {
        var count = await cache.GetOrCreateAsync($"notes:count:{user.UserId()}",
            async token => await db.Notes.OwnedBy(user).CountAsync(token),
            tags: [$"notes:{user.UserId()}"], cancellationToken: ct);
        return TypedResults.Ok(new Response(count));
    }
}
```

The key has the user in it. A shared key would serve one user another's data, so it doesn't build (OSFX022).

## 3. Drop it after a write

In `CreateNote.cs`, add `using Microsoft.Extensions.Caching.Hybrid;`, take `HybridCache cache` as a parameter of `Handle`, and after the save:

```csharp
await db.SaveChangesAsync(ct);
await cache.RemoveByTagAsync($"notes:{note.OwnerId}", ct);
```

Do the same in any other endpoint that adds or removes notes.

## 4. Check it

`tests/Shop.Tests/Features/Notes/CountMyNotesTests.cs`:

```csharp
using System.Security.Claims;

namespace Shop.Tests.Features.Notes;

public class CountMyNotesTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Total(int Count);

    [Fact]
    public async Task A_new_note_changes_the_cached_count()
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        Assert.Equal(0, (await client.GetFromJsonAsync<Total>(Routes.CountMyNotes()))!.Count);

        (await client.PostAsJsonAsync(Routes.CreateNote(), new { title = "Hi" })).EnsureSuccessStatusCode();

        Assert.Equal(1, (await client.GetFromJsonAsync<Total>(Routes.CountMyNotes()))!.Count);
    }
}
```

```bash
osfx check
```

If the second assert gets `0`, the write doesn't remove the tag.

## A shared cache with Aspire

With a `ConnectionStrings:cache`, instances share entries, and rate limits count across instances too (`Osfx:RateLimit:Shared=false` turns that off).

`osfx add cache` writes the AppHost lines. By hand, the AppHost needs `Aspire.Hosting.Valkey`:

```csharp
var cache = builder.AddValkey("cache");
api.WithReference(cache).WaitFor(cache);
```

`api` is your API project's resource. In a file-based `apphost.cs`, add the package line with the other `#:package` lines, at the same version:

```csharp
#:package Aspire.Hosting.Valkey@17.0.1
```

The resource must be named `cache`. [Valkey](https://valkey.io) is BSD-licensed; `AddRedis` works the same way if you prefer Redis ([its licenses](https://redis.io/legal/licenses/)).

## Defaults

An entry lives 5 minutes, and 1 minute in an instance's memory. Change them per call (`HybridCacheEntryOptions`) or for all: `builder.AddOsfxCache(options => ...)`.

## Limits

- **Tenant data**: use `GetOrCreateForTenantAsync` (see [tenancy](tenancy.md#cache)). Key and tags carry the tenant, and the factory runs for it.
- **The build check has a blind spot.** OSFX022 sees the user read inside the call. It can't see into a method you pass only a plain id to.
- **Removing doesn't reach other instances' memory.** They can serve the old value until it expires there. Don't cache balances or permissions.
- **One factory per key per instance** runs at a time. It is not a distributed lock.
- **Values are serialized** with System.Text.Json: cache plain records, not entities.
