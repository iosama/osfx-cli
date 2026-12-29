# AI models

<!-- description: Call a model through IChatClient: local by default, Microsoft Foundry when deployed, with token budgets. -->

Call a model from an endpoint through [`IChatClient`](https://learn.microsoft.com/dotnet/ai/microsoft-extensions-ai). For a model that uses your endpoints and asks before it changes anything, see [agents in your app](../reference/agents.md).

**You need** an app made with `osfx new Shop`, and for `aspire run` the [model tools](#where-the-model-runs).

## 1. Add it

One command adds the AI module:

```bash
osfx add ai
```

It adds the package, plus `Osfx.Ai.Hosting` in the AppHost (`AddOsfxChat` / `WithOsfxChat`). Generated `AddOsfxModules()` registers `IChatClient` from `ConnectionStrings:chat` and embeddings from `ConnectionStrings:embedding`:

```csharp
builder.AddOsfxModules(); // includes AI when the package is referenced
```

`AddOsfxAi("name")` reads another connection string. For vectors, the AI module registers `builder.AddOsfxEmbeddings();` (`ConnectionStrings:embedding`). [Search](search.md) needs that generator.

## 2. Call the model

Inject `IChatClient` into an endpoint like any other service, as in `src/Shop/Features/Notes/SummarizeNote.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.AI;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("POST", "/notes/{id:guid}/summary")]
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

Your code sees only `IChatClient`, so you can change the model behind it without changing code. Osfx logs and traces calls under the `Osfx` source, which the service defaults already export. The logs and traces leave out what was asked and answered.

Treat what a model answers as input from a stranger: validate it before you act on it, and never let it decide who may see what.

## More than one model

Give each extra model a name. It becomes a keyed `IChatClient`, with the same token budget, logging and traces. The unnamed client stays as it is.

```csharp
// ConnectionStrings:reasoning, written like ConnectionStrings:chat
builder.AddOsfxAi("smart", "reasoning");

// The third argument adds a keyed IEmbeddingGenerator<string, Embedding<float>> too
builder.AddOsfxAi("docs", "chat", "embedding");
```

Take one by its name:

```csharp
public static async Task<Ok<Response>> Handle(Input input, [FromKeyedServices("smart")] IChatClient chat, CancellationToken ct)
```

For a provider that is not OpenAI-compatible, pass any `IChatClient` (`chat:`), embedding generator (`embeddings:`) or both:

```csharp
builder.AddOsfxAiProvider("local", services => new MyChatClient());
```

A name can have one chat client and one embedding generator; registering a second one through Osfx throws at startup. For a keyed client without the budget, logging and traces, call [`builder.Services.AddKeyedChatClient`](https://learn.microsoft.com/dotnet/api/microsoft.extensions.dependencyinjection.chatclientbuilderservicecollectionextensions.addkeyedchatclient) yourself. `IAiAvailability` and [agents](../reference/agents.md) use the unnamed client.

## Where the model runs

The model depends on how you run the app:

| When | Model |
|---|---|
| `aspire run` | `Qwen2505b` (about 0.5 GB) on your machine, through [Foundry Local](https://learn.microsoft.com/azure/foundry-local/). `osfx new --with ai` and `osfx add ai` offer to install the [`foundry` command](https://learn.microsoft.com/azure/foundry-local/how-to/how-to-use-foundry-local-cli) when it is missing. The first run downloads the model |
| Deploying | `gpt-5-mini` in Microsoft Foundry, created in your Azure subscription and called with the app’s identity, no key |

Without Foundry Local, the app still starts. Calls to the model fail until you install it.

In a terminal, `osfx add ai` (and choosing **ai** when you run `osfx new`) explains that it will install Foundry Local and asks before it runs `winget`, Homebrew, or the official Linux tarball installer. Piped commands, CI, and agents skip that install unless you set `OSFX_INSTALL_FOUNDRY=1`; set `OSFX_INSTALL_FOUNDRY=0` to opt out. You can still install or update Foundry Local yourself any time.

### A Foundry Local service you already run

An app that hosts Foundry Local with its [SDK](https://learn.microsoft.com/azure/foundry-local/reference/reference-sdk-current) serves the same API, without the `foundry` command. Use it on Linux, or when the command won’t install. Its macOS download was [broken](https://github.com/microsoft/homebrew-foundrylocal/issues/40) in December 2026.

Load the model in the service, then name its address and the model’s full ID in the AppHost:

```csharp
chat = builder.AddFoundry("foundry").RunAsFoundryLocal("http://127.0.0.1:55588")
    .AddDeployment("chat", Aspire.Hosting.Foundry.FoundryModel.Local.Qwen2505b)
    .WithProperties(model => model.LocalModelId = "qwen2.5-0.5b-instruct-generic-gpu:4");
```

### Another model

Set `ConnectionStrings:chat` for the AppHost, or for the app when you run it alone:

```text
Endpoint=https://<resource>.openai.azure.com;Deployment=<name>;Key=<key>     # Microsoft Foundry
Endpoint=http://localhost:11434/v1;Model=<name>                              # any OpenAI-compatible server
```

With an `Endpoint`, you must name `Deployment` (or `Model`). Without a `Key`, Osfx calls an Azure endpoint with your Entra sign-in (`az login`) or the app’s managed identity. Keep keys in [user secrets](endpoints.md#secrets), not in `appsettings.json`.

## When there is no model

The app still starts without a model. A request that calls the model answers `503` with `ai_unavailable`. To hide a feature, check availability first:

```csharp
if (!ai.IsAvailable) ... // IAiAvailability
```

## Test it

Tests need no model: register your own `IChatClient` in `TestApp`. Start with a fake that always answers the same text, in `tests/Shop.Tests/FakeChat.cs`:

```csharp
using Microsoft.Extensions.AI;

namespace Shop.Tests;

public sealed class FakeChat : IChatClient
{
    public Task<ChatResponse> GetResponseAsync(IEnumerable<ChatMessage> messages, ChatOptions? options = null, CancellationToken cancellationToken = default) =>
        Task.FromResult(new ChatResponse(new ChatMessage(ChatRole.Assistant, "A short summary.")));

    public IAsyncEnumerable<ChatResponseUpdate> GetStreamingResponseAsync(IEnumerable<ChatMessage> messages, ChatOptions? options = null, CancellationToken cancellationToken = default) =>
        throw new NotSupportedException();

    public object? GetService(Type serviceType, object? serviceKey = null) => null;

    public void Dispose() { }
}
```

In `tests/Shop.Tests/TestApp.cs`, add `using Microsoft.Extensions.AI;` and `using Microsoft.Extensions.DependencyInjection;`, and this member to the class:

```csharp
protected override void ConfigureServices(IServiceCollection services) => services.AddSingleton<IChatClient>(new FakeChat());
```

Then add a test for `SummarizeNote` in `tests/Shop.Tests/Features/Notes/SummarizeNoteTests.cs`:

```csharp
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Notes;

public class SummarizeNoteTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Note(Guid Id);
    private sealed record Answer(string Summary);

    [Fact]
    public async Task A_note_is_summarized_by_the_model()
    {
        var ana = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        var created = await ana.PostAsJsonAsync(Routes.CreateNote(), new { title = "Standup notes" });
        var note = (await created.Content.ReadFromJsonAsync<Note>())!;

        var response = await ana.PostAsync(Routes.SummarizeNote(note.Id), null);

        response.EnsureSuccessStatusCode();
        Assert.Equal("A short summary.", (await response.Content.ReadFromJsonAsync<Answer>())!.Summary);
    }
}
```

## Token budgets

A model costs money by the token, so cap what one user or tenant can use in a day. Register the budget:

```csharp
builder.AddOsfxAiBudget<AppDb>();   // AddOsfxAgents<AppDb>() already does this
```

Then map its table:

```csharp
model.MapOsfxAiBudget();            // in OnModelCreating, then add a migration; MapOsfxAgents() already does this
```

On SQLite, delete the local database after adding the table (`rm -f src/Shop/shop.db src/Shop/shop.db-*`).

Calls to `IChatClient` or the embedding generator, named ones too, count when made for a signed-in user or inside a tenant. That includes each round of an agent’s tools. Your database holds the count, so all instances share it. When nothing is left, Osfx skips the call and answers 429 `ai_budget_spent`, with `Retry-After` until midnight UTC.

The daily limits are 200,000 tokens per user and 2,000,000 per tenant. Change them with [`Osfx:Ai:Budget:*`](../reference/configuration.md) (0 is no limit).

Osfx checks the budget before a call, so the last call can go over. Calls running at the same moment can each pass the check. When a server reports no usage, Osfx counts by length, about four characters a token. It doesn’t limit work with no user and no tenant, such as a scheduled job.
