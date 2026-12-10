# Search by meaning

Find text that means the same thing, not text that shares words: "I cannot log in" finds "Reset a forgotten password". An embedding model turns each text into a vector, and [Qdrant](https://qdrant.tech) keeps the vectors. Your database stays the source of truth.

```sh
osfx add search        # also adds the model (osfx add ai), and Qdrant to the AppHost
```

```csharp
// When something changes.
await search.SaveAsync("notes", note.Id, note.Title + "\n" + note.Body, owner: note.OwnerId, ct: ct);
await search.RemoveAsync("notes", note.Id, ct);

// When someone looks.
[Endpoint("GET", "/notes/search")]
[Access(Access.Authenticated)]
public static class SearchNotes
{
    public static async Task<Ok<IReadOnlyList<SearchHit>>> Handle(string q, ISearchIndex search, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(await search.FindAsync("notes", q, owner: user.UserId(), take: 5, ct: ct));
}
```

A `SearchHit` has the id you saved, the text and a score. Load your rows by id when you need more than the text, through your usual queries, so their access rules apply again.

Add [`[Tool]`](tools.md) to the endpoint and [agents](agents-in-app.md) can search too.

## Who finds what

Osfx stamps everything you save with the current tenant and the owner you name, and filters every search by both:

| Saved | Found by |
|---|---|
| Without an owner | Everyone in the tenant (without tenancy, everyone) |
| With `owner: "ann"` | A search that passes `owner: "ann"`, in the same tenant |

Another tenant's entries are never returned, even under the same id. In an app with tenancy, saving or searching with no tenant throws.

`owner` is what you pass, not something Osfx checks: pass the signed-in user's id, never an id from the request. Check that the caller may change something before you call `RemoveAsync`. Deleting an account removes what it owned.

## Keeping it current

Nothing updates the index by itself: call `SaveAsync` and `RemoveAsync` where your data changes. Saving calls the embedding model and Qdrant, so a request that saves in line fails when either is down. Publish a [message](messaging.md) and index in its handler to keep writes working, with retries.

An entry is at most 10,000 characters. Split long documents into passages of a few paragraphs, and give each its own id.

## Where it runs

| When | Qdrant | Model |
|---|---|---|
| `aspire run` | A container, kept in a volume | `qwen3-embedding-0.6b` on your machine, through Foundry Local |
| Deploying | Deployed with your app | `text-embedding-3-small` in Microsoft Foundry |

To use another model, give the AppHost `ConnectionStrings:embedding`, written like the [chat model's](ai.md). Vectors from different models don't compare: after changing it, delete the index in Qdrant's dashboard and save everything again.

Without `ConnectionStrings:search` the app runs and a search answers 503 `search_unavailable`; without a model it answers 503 `ai_unavailable`.

In an app with [token budgets](ai.md#token-budgets), searching and saving count against them. A spent budget refuses a search (429 `ai_budget_spent`) but never a save, so nothing is lost; limit how often users can save.

## Testing

Register your own `ISearchIndex` in the test host, so tests need neither Qdrant nor a model.
