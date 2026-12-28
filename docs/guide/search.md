# Search by meaning

<!-- description: Find text by meaning with embeddings in Qdrant, kept to the current tenant and owner. -->

Find text that means the same thing, not text that shares words: “I cannot log in” finds “Reset a forgotten password”. An embedding model turns each text into a vector, and [Qdrant](https://qdrant.tech) keeps the vectors. Your database stays the source of truth.

**You need:**

- an app made with `osfx new Shop`
- Docker for Qdrant
- [a model](ai.md#where-the-model-runs)

## 1. Add it

One command adds search and what it depends on:

```bash
osfx add search        # also adds the model (osfx add ai), and Qdrant to the AppHost
```

It adds the `Osfx.Search` and `Osfx.Ai` packages, plus `Osfx.Search.Hosting` / `Osfx.Ai.Hosting` on the AppHost (`AddOsfxSearch` / `AddOsfxChat`). Generated `AddOsfxModules()` registers search, and the AI module registers the embedding generator.

App-side `AddOsfxSearch()` remains for call sites that need Search alone. It doesn’t register embeddings, so do one of these:

- Call `AddOsfxEmbeddings()`
- Keep the AI package so `AddOsfxModules()` runs
- Register your own `IEmbeddingGenerator<string, Embedding<float>>`

Resolving `ISearchIndex` without an embedding generator fails with a message that says so.

## 2. Index what changes

Call these where your data changes:

```csharp
// search is an ISearchIndex
await search.SaveAsync("notes", note.Id, note.Title, owner: note.OwnerId, ct: ct);
await search.RemoveAsync("notes", note.Id, ct);
```

An index name is lower-case letters, digits and dashes (at most 51, not starting with a dash).

## 3. Search

Add a search endpoint in `src/Shop/Features/Notes/SearchNotes.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Notes;

[Endpoint("GET", "/notes/search")]
[Access(Access.Authenticated)]
public static class SearchNotes
{
    public static async Task<Ok<IReadOnlyList<SearchHit>>> Handle(string q, ISearchIndex search, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(await search.FindAsync("notes", q, owner: user.UserId(), take: 5, ct: ct));
}
```

A `SearchHit` has the id you saved, the text and a score. When you need more than the text, load your rows by id through your usual queries. Their access rules then apply again. Osfx keeps `take` between 1 and 50, and a blank query finds nothing.

Add [`[Tool]`](tools.md) to the endpoint so [agents](../reference/agents.md) can search too.

## Who finds what

Osfx tags everything you save with the current tenant and the owner you name. It filters every search by both:

| Saved | Found by |
|---|---|
| Without an owner | Everyone in the tenant (without tenancy, everyone) |
| With `owner: "ann"` | A search that passes `owner: "ann"`, in the same tenant |

A search never returns another tenant’s entries, even under the same id. In an app with tenancy, saving or searching with no tenant throws.

Osfx doesn’t check `owner`; it uses what you pass. Pass the signed-in user’s id, never an id from the request. Check that the caller may change something before you call `RemoveAsync`. Deleting an account removes what it owned.

## Keeping it current

Nothing updates the index by itself: call `SaveAsync` and `RemoveAsync` where your data changes. Saving calls the embedding model and Qdrant, so a request that saves in line fails when either is down. To keep writes working, publish a [message](messaging.md) and index in its handler, which retries on failure.

An entry is at most 10,000 characters. Split long documents into passages of a few paragraphs, and give each its own id.

## Where it runs

Qdrant and the model run in different places locally and in production:

| When | Qdrant | Model |
|---|---|---|
| `aspire run` | A container, kept in a volume | `qwen3-embedding-0.6b` on your machine, through Foundry Local |
| Deploying | Deployed with your app | `text-embedding-3-small` in Microsoft Foundry |

The app reads `ConnectionStrings:search` (`Endpoint=...;Key=...`), which Aspire writes. To use another model, give the AppHost `ConnectionStrings:embedding`, written like the [chat model’s](ai.md#another-model). You can’t compare vectors from different models. After you change the model, delete the index in Qdrant’s dashboard and save everything again.

## Common errors

Each error answer points to one cause:

| Answer | Cause |
|---|---|
| `503 search_unavailable` | No `ConnectionStrings:search`. The app still starts |
| `503 ai_unavailable` | No embedding model |
| `429 ai_budget_spent` | In an app with [token budgets](ai.md#token-budgets): searching and saving count. A spent budget refuses a search but never a save, so rate limit saves per user |

## Test it

Tests don’t need Qdrant or a model. Register your own `ISearchIndex` in the test host.
