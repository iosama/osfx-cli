# Models, search and in-app agents

Docs: https://osfx.dev/docs/guide/ai, https://osfx.dev/docs/guide/search, https://osfx.dev/docs/guide/agents-in-app

## Call a model

`osfx add ai`, then take `IChatClient`.

```csharp
var note = await db.Notes.OwnedBy(user).FirstOrDefaultAsync(n => n.Id == id, ct);
if (note is null)
    return TypedResults.NotFound();
var answer = await chat.GetResponseAsync($"Summarize in one sentence: {note.Title}", cancellationToken: ct);
return TypedResults.Ok(new Response(answer.Text));
```

- `ConnectionStrings:chat`; none gives 503 `ai_unavailable` (`IAiAvailability.IsAvailable`). Treat the answer as untrusted input.
- Tests need no model: `services.AddSingleton<IChatClient>(new MyFakeChat())` in `TestApp.ConfigureServices`.
- Agents have daily token budgets (429 `ai_budget_spent`). For other calls: `AddOsfxAiBudget<AppDb>()`, `model.MapOsfxAiBudget()`, a migration. Embeddings count too.

## Search by meaning

`osfx add search`, then `ISearchIndex search`.

```csharp
await search.SaveAsync("notes", note.Id, note.Title, owner: note.OwnerId, ct: ct);   // where data changes
await search.RemoveAsync("notes", note.Id, ct);                                      // check the caller may first
var hits = await search.FindAsync("notes", q, owner: user.UserId(), take: 5, ct: ct);
```

The tenant is applied for you; never take `owner` from the request. An entry is at most 10,000 characters. Index from a message handler so writes work when the model is down.

## An agent in your app

`osfx add agents`, then `osfx make:agent Assistant/ProjectAssistant`.

```csharp
[Endpoint("POST", "/project-assistant")]
[Access(Access.Authenticated)]
public static class ProjectAssistant
{
    private static readonly OsfxAgent Agent = new("Help the user with their notes.", typeof(ListNotes), typeof(DeleteNote));

    public static void Configure(RouteHandlerBuilder endpoint) => endpoint.RequireRateLimiting(OsfxRateLimits.Agent);

    public static Task<AgentRun> Handle(AgentRequest request, AgentRunner runner, CancellationToken ct) =>
        runner.RunAsync(Agent, request, ct);
}
```

- List only `[Tool]` classes. They run as the signed-in user, and anything but a GET waits for the user's approval.
- Pick a model that calls tools: the local default does, `Phi4Mini` in Foundry Local does not.
