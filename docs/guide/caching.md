# Caching

<!-- description: Cache query results with .NET's HybridCache: per-user keys, tags, invalidation, and a shared Valkey cache under Aspire. -->

Cache the result of a query, and drop it when a write changes it. You code against .NET’s own [`HybridCache`](https://learn.microsoft.com/aspnet/core/performance/caching/hybrid), which Osfx registers and connects to the shared level.

**You need:** an app from `osfx new Shop`. It has the `Notes` feature used below.

## 1. Add the battery

One command adds the module:

```bash
osfx add cache
```

It adds the `Osfx.Cache` package and a Valkey resource in the AppHost. Generated `AddOsfxModules()` registers the cache (your `Program.cs` already calls it once):

```csharp
builder.AddOsfxModules(); // includes Cache when the package is referenced
```

`dotnet run` and tests need no server, because entries live in the process’s memory.

## 2. Cache a query

Wrap the query in `GetOrCreateAsync`, as in `src/Shop/Features/Notes/CountMyNotes.cs`:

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

The key has the user in it. A shared key would serve one user another’s data, so the build rejects it (OSFX022).

## 3. Drop it after a write

Remove the tag whenever a write changes the result. In `CreateNote.cs`, add `using Microsoft.Extensions.Caching.Hybrid;` and take `HybridCache cache` as a parameter of `Handle`. Then remove the tag after the save:

```csharp
await db.SaveChangesAsync(ct);
await cache.RemoveByTagAsync($"notes:{note.OwnerId}", ct);
```

Do the same in any other endpoint that adds or removes notes.

## 4. Check it

Prove that a write refreshes the count in `tests/Shop.Tests/Features/Notes/CountMyNotesTests.cs`:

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

Run the check:

```bash
osfx check
```

If the second assert gets `0`, the write doesn’t remove the tag.

## A shared cache with Aspire

With a `ConnectionStrings:cache`, instances share entries. Rate limits count across instances too, unless you set `Osfx:RateLimit:Shared=false`.

`osfx add cache` adds `Osfx.Cache.Hosting` to the AppHost and calls its extensions:

```csharp
var cache = builder.AddOsfxCache();
api.WithOsfxCache(cache);
```

`api` is your API project’s resource. In a file-based `apphost.cs`, add the package line with the other `#:package` lines, at the same Osfx version:

```csharp
#:package Osfx.Cache.Hosting
```

Name the resource `cache`, which is the default. The Hosting package uses [Valkey](https://valkey.io), which is BSD-licensed, under Aspire.

## Defaults

An entry lives 5 minutes, and 1 minute in an instance’s memory. Change these per call (`HybridCacheEntryOptions`) or for all calls with `builder.AddOsfxCache(options => ...)`.

## Limits

Check these limits before you cache sensitive data:

- **Tenant data**: use `GetOrCreateForTenantAsync` (see [tenancy](tenancy.md#cache)). Key and tags carry the tenant, and the factory runs for it.
- **Build check blind spot**: OSFX022 sees the user read inside the call. It can’t see into a method that gets only a plain ID from you.
- **Other instances’ memory**: removing doesn’t reach it. They can serve the old value until it expires there. Don’t cache balances or permissions.
- **Factory runs**: one factory per key per instance runs at a time. It isn’t a distributed lock.
- **Serialization**: values go through System.Text.Json, so cache plain records, not entities.
