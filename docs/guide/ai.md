# AI models

`osfx add ai` gives the app an [`IChatClient`](https://learn.microsoft.com/dotnet/ai/microsoft-extensions-ai) to call a model with. For a model that uses your endpoints and asks before it changes anything, see [agents in your app](agents-in-app.md).

```csharp
[Endpoint("POST", "/notes/{id}/summary")]
[Access(Access.Authenticated)]
public static class SummarizeNote
{
    public sealed record Response(string Summary);

    public static async Task<Results<Ok<Response>, NotFound>> Handle(
        Guid id, AppDb db, IChatClient chat, ClaimsPrincipal user, CancellationToken ct)
    {
        var note = await db.Notes.OwnedBy(user).FirstOrDefaultAsync(n => n.Id == id, ct);
        if (note is null)
            return TypedResults.NotFound();

        var answer = await chat.GetResponseAsync($"Summarize in one sentence: {note.Title}", cancellationToken: ct);
        return TypedResults.Ok(new Response(answer.Text));
    }
}
```

Your code sees only `IChatClient`, so the model behind it can change without a code change. Calls are logged and traced under the `Osfx` source, which the service defaults already export, without what was asked or answered.

Treat what a model answers as input from a stranger: validate it before you act on it, and never let it decide who may see what.

## Where the model runs

| When | Model |
|---|---|
| `aspire run` | `Qwen2505b` (about 0.5 GB) on your machine, through [Foundry Local](https://learn.microsoft.com/azure/foundry-local/). Install the [`foundry` command](https://learn.microsoft.com/azure/foundry-local/how-to/how-to-use-foundry-local-cli) first. The first run downloads the model |
| Deploying | `gpt-5-mini` in Microsoft Foundry, created in your Azure subscription and called with the app's identity, no key |

Without Foundry Local the app still starts. Calls to the model fail until there is one.

### A Foundry Local service you already run

An app that hosts Foundry Local with its [SDK](https://learn.microsoft.com/azure/foundry-local/reference/reference-sdk-current) serves the same API, without the `foundry` command. Use it on Linux, or when the command won't install (its macOS download was [broken](https://github.com/microsoft/homebrew-foundrylocal/issues/40) in December 2026). Load the model in the service, then name its address and the model's full id in the AppHost:

```csharp
chat = builder.AddFoundry("foundry").RunAsFoundryLocal("http://127.0.0.1:55588")
    .AddDeployment("chat", Aspire.Hosting.Foundry.FoundryModel.Local.Qwen2505b)
    .WithProperties(model => model.LocalModelId = "qwen2.5-0.5b-instruct-generic-gpu:4");
```

To use another model, set `ConnectionStrings:chat` for the AppHost, or for the app when you run it alone:

```text
Endpoint=https://<resource>.openai.azure.com;Deployment=<name>;Key=<key>     # Microsoft Foundry
Endpoint=http://localhost:11434/v1;Model=<name>                              # any OpenAI-compatible server
```

An Azure endpoint without a `Key` is called with your Entra sign-in (`az login`) or the app's managed identity. Keep keys in [user secrets](endpoints.md#secrets), not in `appsettings.json`.

## When there is no model

The app starts. A request that calls the model answers `503` with `ai_unavailable`. To hide a feature, ask first:

```csharp
if (!ai.IsAvailable) ... // IAiAvailability
```

## Test it

Tests need no model: replace the client with your own `IChatClient` in `TestApp`.

```csharp
protected override void ConfigureServices(IServiceCollection services) => services.AddSingleton<IChatClient>(new MyFakeChat());
```

## Token budgets

A model costs money by the token, so cap what one user or tenant can use in a day:

```csharp
builder.AddOsfxAiBudget<AppDb>();   // AddOsfxAgents<AppDb>() already does this
```

```csharp
model.MapOsfxAiBudget();            // in OnModelCreating, then add a migration; MapOsfxAgents() already does this
```

Every call to `IChatClient` or the embedding generator made for a signed-in user or inside a tenant counts, including each round of an agent's tools. The count is in your database, so all instances share it. When nothing is left, the call is not made and the request answers 429 `ai_budget_spent`, with `Retry-After` until midnight UTC.

The limits are 200,000 tokens per user and 2,000,000 per tenant a day, set with [`Osfx:Ai:Budget:*`](../reference/configuration.md). The check is made before a call, so the last one can go over, and calls running at the same moment can each pass it. A server that reports no usage is counted by length, about four characters a token. Work with no user and no tenant, such as a scheduled job, isn't limited.

Embeddings don't count.
