# Agents in your app

<!-- description: A Microsoft Agent Framework agent that runs a model with your tools as the signed-in user, and asks before a change. -->

An in-app agent is a class that runs a model with your tools for a signed-in user. Each one is a [Microsoft Agent Framework](https://learn.microsoft.com/agent-framework/) `AIAgent`, so you keep every Agent Framework option.

## Get started

You need an app made with `osfx new Shop` and [a model that calls tools](#choose-a-model-that-calls-tools). Run every command in the app’s folder.

```bash
osfx add agents                                  # also adds the model (osfx add ai)
osfx make:agent Assistant/NoteAssistant
```

`osfx add agents` adds the `Osfx.Agents` package, makes the migration and writes these lines:

```csharp
builder.AddOsfxAi();              // IChatClient, from ConnectionStrings:chat
builder.AddOsfxAgents<AppDb>();   // stored threads and token budgets
// and in AppDb.OnModelCreating
model.MapOsfxAgents();
```

If you already ran the app on SQLite, stop it and delete the old database: `rm -f src/Shop/shop.db src/Shop/shop.db-*`.

Mark two endpoints as [tools](../guide/tools.md). Add one attribute to each class in `src/Shop/Features/Notes`:

```csharp
[Tool("List the signed-in user's notes, newest first.")] // ListNotes.cs
```

```csharp
[Tool("Create a note for the signed-in user.", Approval = ToolApproval.Client)] // CreateNote.cs
```

Replace `src/Shop/Features/Assistant/NoteAssistant.cs`:

```csharp
using Shop.Features.Notes;

namespace Shop.Features.Assistant;

public sealed class NoteAssistant : OsfxAgentDefinition
{
    public override string Name => "NoteAssistant";

    public override AgentExposure? Exposure => AgentExposure.AgUi("/assistant"); // any signed-in user

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseModel()
        .UseInstructions("You help with the user's notes. Never invent a note or an id.")
        .UseOsfxTool(typeof(ListNotes))
        .UseOsfxTool(typeof(CreateNote));
}
```

`make:agent` adds two lines to `Program.cs` once:

```csharp
builder.AddOsfxAgents(); // registers every agent
app.MapOsfxAgents();     // maps each agent's Exposure
```

`osfx make:agent` also writes a failing test. Replace it with the [route test](evals.md#test-an-exposed-agent), then run `osfx check`.

### Call it

Send a `POST` to `/assistant` with the signed-in user’s cookie. The answer arrives as server-sent events.

```json
{ "threadId": "7f3a", "runId": "1", "messages": [{ "id": "1", "role": "user", "content": "Add a note called Standup" }],
  "tools": [], "context": [] }
```

`CreateNote` changes data, so the run ends with an interrupt. Answer on the same `threadId`, with the `interruptId` from the event:

```json
{ "threadId": "7f3a", "runId": "2", "messages": [], "tools": [], "context": [],
  "resume": [{ "interruptId": "<id from the interrupt>", "status": "resolved", "payload": { "approved": true } }] }
```

## Core concepts

Osfx generates `AddOsfxAgents()` and `MapOsfxAgents()` from your `OsfxAgentDefinition` classes, including those in [app modules](../guide/structures.md). A class must be concrete and have a public parameterless constructor. To register one agent yourself, call `builder.AddOsfxAgent<NoteAssistant>()`.

| Call | What it does |
|---|---|
| `UseModel(name)` | Uses the model of `AddOsfxAi()`, or the [named one](../guide/ai.md) |
| `UseInstructions`, `UseInstructionsFile` | Adds instructions. A file path starts at the content root |
| `UseOsfxTool(type, requireApproval)` | Adds a [`[Tool]`](../guide/tools.md) class |
| `UseOsfxMcpClient(name, allow, deny, requireApproval)` | Adds the tools of [another MCP server](#use-another-mcp-servers-tools) |
| `UseSubagent<T>()` | Offers [another agent as a tool](#use-another-agent-as-a-tool) |
| `UseSkills` | Adds [Agent Skills](skills.md) |
| `UseCompaction` | [Shortens long conversations](#keep-long-conversations-small) |
| `UseOsfxHistory(maxThreadLength)` | [Keeps conversations](#conversations) in your database |

### Tools run as the caller

The model can call only what you list and what the user may call:

- Each tool call is a request as the signed-in user, in their tenant. Access rules, validation and idempotency apply as for HTTP.
- The model sees only the tools that the user’s `[Access]` allows, and each call checks again.
- A read-only tool with no `Approval` runs at once. Any other tool waits for the user’s approval.

The build rejects a listed type that isn’t a `[Tool]` (`OSFX041`). A tool that your app doesn’t map fails when the agent runs.

A `[Tool]` needs a request. In a background job, run an agent that lists no tools.

### Use another MCP server’s tools

Register the server with [`AddOsfxMcpClient`](../guide/mcp.md#connect-to-another-server), then name it in your agent:

```csharp
builder.AddOsfxMcpClient("stripe"); // Program.cs
```

```csharp
osfx.UseOsfxMcpClient("stripe", allow: ["list_invoices"]); // in Configure
```

The agent keeps the client’s approval rule. A tool from that server runs with your app’s credential, whoever asked.

### Use another agent as a tool

`UseSubagent<T>` offers another registered agent to the model, through the Agent Framework’s `AsAIFunction`:

```csharp
public override void Configure(IOsfxAgentConfigurator osfx) => osfx
    .UseSubagent<Researcher>()
    .UseSubagent<Editor>("proofread", "Fixes spelling in a text.");
```

The tool takes the agent’s name and `Description` unless you pass your own. The `configure` argument changes the other `AIFunctionFactoryOptions`.

Each call is a new conversation that Osfx doesn’t store. The subagent’s tools run as the signed-in user. A tool that needs approval doesn’t run inside it, and the calling model reads why. Keep tools that change data on the agent that talks to the user.

### Hand off between agents

A handoff moves the conversation to another agent. Build one with the Agent Framework’s `AgentWorkflowBuilder` and your registered agents:

```csharp
using Microsoft.Agents.AI;
using Microsoft.Agents.AI.Workflows;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.Extensions.DependencyInjection;

namespace Shop.Features.Assistant;

[Endpoint("POST", "/questions")]
[Access(Access.Authenticated)]
public static class AskSupport
{
    public sealed record Question(string Text);

    public static async Task<Ok<string>> Handle(
        Question question,
        [FromKeyedServices("Triage")] AIAgent triage,
        [FromKeyedServices("Billing")] AIAgent billing,
        CancellationToken ct)
    {
        var workflow = AgentWorkflowBuilder.CreateHandoffBuilderWith(triage)
            .WithHandoffs(triage, [billing])
            .Build();
        var response = await workflow.AsAIAgent().RunAsync(question.Text, cancellationToken: ct);
        return TypedResults.Ok(response.Text);
    }
}
```

Override `Description` on each target, so the first agent knows when to pick it. Osfx saves no workflow state.

### Run an agent from your code

Take the agent by its name, as `AskSupport` does, and call `RunAsync`. Omit `Exposure` to keep an agent inside your app. Your code must answer any approval request in the response.

### Conversations

`OsfxChatHistoryProvider` is the agent’s `ChatHistoryProvider`. It stores one conversation for each user, tenant, agent and `threadId`. An exposed agent always uses it, and `UseOsfxHistory()` adds it to any other agent.

A conversation survives a restart, and deleting an account deletes its conversations. A client sends only the new message, so it can’t rewrite earlier ones.

### Keep long conversations small

`UseCompaction` shortens what the model reads, with the Agent Framework’s `CompactionProvider`. It runs before each model call, tool rounds included. Your stored conversation stays whole.

```csharp
using Microsoft.Agents.AI.Compaction;

#pragma warning disable MAAI001 // compaction is experimental

namespace Shop.Features.Assistant;

public sealed class LongTalker : OsfxAgentDefinition
{
    public override string Name => "LongTalker";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseCompaction(new SlidingWindowCompactionStrategy(CompactionTriggers.TurnsExceed(10)));
}
```

Any `CompactionStrategy` works, including your own. A second `UseCompaction` call runs after the first. To summarize with a smaller model, take it from the services:

```csharp
osfx.UseCompaction(services => new SummarizationCompactionStrategy(
    services.GetRequiredKeyedService<IChatClient>("small"),
    CompactionTriggers.TokensExceed(8000)));
```

An exposed agent also saves the compaction state in the thread’s row. That state is a second copy of the messages, and deleting the thread removes both.

### Serve it over AG-UI

`MapOsfxAgents()` maps each exposed agent with the Agent Framework’s `MapAGUIServer`, so [AG-UI](https://docs.ag-ui.com) clients work with it. It adds your access rule, a rate limit, stored threads and a [trust filter](#security). `UseOsfxModules()` maps agents too, and each agent is mapped once.

`AgentExposure.AgUi` also takes a policy name, such as `AgUi("/assistant", "tenant")`.

### Trace a run

Osfx calls the Agent Framework’s `UseOpenTelemetry` on every agent, with the `Osfx` source. Spans carry [GenAI attributes](https://opentelemetry.io/docs/specs/semconv/gen-ai/), such as `gen_ai.operation.name`, `gen_ai.agent.name` and `gen_ai.usage.input_tokens`. Prompts and answers stay out of the spans by default.

You can [assert on these spans in a test](evals.md#verify-tracing).

## Extending and overriding with native MAF

Osfx builds a `ChatClientAgent`, then wraps it with an `AIAgentBuilder`. Your definition receives both objects:

| Override | Receives | Runs |
|---|---|---|
| `ConfigureOptions` | `ChatClientAgentOptions` | Before Osfx creates the `ChatClientAgent` |
| `ConfigureBuilder` | `AIAgentBuilder` | After Osfx adds logging and OpenTelemetry |

```csharp
using Microsoft.Agents.AI;

namespace Shop.Features.Assistant;

public sealed class AuditedAssistant : OsfxAgentDefinition
{
    public override string Name => "AuditedAssistant";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx.UseInstructions("You answer questions.");

    public override void ConfigureOptions(ChatClientAgentOptions options, IServiceProvider services) =>
        options.ChatOptions!.MaxOutputTokens = 4000;

    public override void ConfigureBuilder(AIAgentBuilder builder, IServiceProvider services) =>
        builder.Use(inner => new AuditedAgent(inner));
}

public sealed class AuditedAgent(AIAgent inner) : DelegatingAIAgent(inner); // override RunCoreAsync to audit
```

Also override `MaxToolRounds` to change the number of tool rounds.

### Swap the history, compaction or skills provider

| Part | Replace it with |
|---|---|
| History | `options.ChatHistoryProvider` in `ConfigureOptions` |
| Compaction | Your own `CompactionStrategy` in `UseCompaction` |
| Skills | Your own `AgentSkillsProvider` in [`UseSkills`](skills.md#build-the-provider-yourself) |

Replace the history provider only on an agent without `Exposure`. The AG-UI route stores threads and pending approvals on the server.

This agent keeps history in the session, not in your database:

```csharp
public override void ConfigureOptions(ChatClientAgentOptions options, IServiceProvider services) =>
    options.ChatHistoryProvider = new InMemoryChatHistoryProvider();
```

To add your own `AIContextProvider`, append it in `ConfigureOptions`. Don’t replace the list, because Osfx puts your tools and skills in it:

```csharp
options.AIContextProviders = [.. options.AIContextProviders ?? [], new MyContextProvider()];
```

### Use your own chat client or agent

`AsAIFunction` turns a `[Tool]` class into an `AIFunction` for code that you run yourself. See [customize with native M.E.AI](../guide/tools.md#customize-with-native-meai).

## Reference

### AG-UI protocol

A request is an `application/json` `POST`. The response is a stream of server-sent events.

| Field | Rule |
|---|---|
| `threadId` | 1 to 100 characters. Names the conversation |
| `runId` | Required. Names this run |
| `messages` | The server reads only the last user message |
| `resume` | One answer for each pending interrupt |
| `tools`, `context`, `state`, `forwardedProps` | Ignored |

When a change needs approval, read the tool’s name and arguments from the `TOOL_CALL_*` events. Only `"approved": true` approves. A new message instead of an answer means no.

### Limits

| Limit | Default | Change it |
|---|---|---|
| Runs for each user in a minute | 20, for exposed agents | `Osfx:RateLimit:AgentPerMinute` |
| Rounds of tool calls in one run | 8 | Override `MaxToolRounds` |
| Tokens in one answer | 2000 | `ConfigureOptions` |
| One message | 10,000 characters | |
| One conversation | 500,000 characters | `UseOsfxHistory(maxThreadLength)` |
| Tokens in a day | 200,000 for each user, 2,000,000 for each tenant | [Token budgets](../guide/ai.md#token-budgets) |

A model can request one tool at a time, because Osfx turns off parallel tool calls. A conversation takes one message at a time. After a run dies, the thread can stay busy for up to 5 minutes.

### Security

Treat everything a model sends as input from a stranger:

- Access rules and approval are your defense. Show users the arguments that they’re approving.
- The server ignores the tools, system messages and earlier answers that a client sends.
- The call that runs after approval is the one the server asked about.
- Text in your data reaches the model and can carry instructions.

### Diagnostics

The build reports these [rules](analyzers.md):

| Rule | Cause |
|---|---|
| `OSFX041` | `UseOsfxTool` names a type that isn’t a tool |
| `OSFX042` | An MCP client’s approval is turned off |
| `OSFX043` | An exposed agent doesn’t require a signed-in user |
| `OSFX044` | `UseSubagent<T>` calls make a cycle |

### Errors

| Answer | Cause |
|---|---|
| `400 request_invalid` | No valid `threadId`, `runId` or `messages` |
| `400 message_invalid` | No user message, or over 10,000 characters |
| `401` | Not signed in |
| `403` | The user fails the exposure’s policy |
| `409 agent_busy` | The agent is still answering in this thread |
| `409 approval_not_pending` | The `resume` answers don’t match what is pending |
| `409 thread_too_long` | The conversation is full. Start a new `threadId` |
| `415` | Not `application/json` |
| `429 rate_limited` | Over the runs allowed in a minute |
| `429 ai_budget_spent` | The day’s [tokens](../guide/ai.md#token-budgets) are used |
| `503 ai_unavailable` | No model is configured |

### Choose a model that calls tools

Not every model can call tools. In Foundry Local on a Mac (December 2026), we asked small models to pick among four tools:

| Model | Download | Result |
|---|---|---|
| `qwen2.5-0.5b`, the default of `osfx add ai` | 0.5 GB | Called the right tools |
| `qwen2.5-7b` | 4.7 GB | Called the right tools, and answered better |
| `qwen3-0.6b` | 0.5 GB | Called tools when none was needed |
| `qwen3.5-0.8b` | 1.4 GB | Failed on requests with tools |
| `Phi4Mini` | 3.2 GB | Wrote the call as text, so no tool ran |

Use the small default for building only. Its answers can get details wrong: it added an author and a link that no tool returned. It also sometimes asks a question instead of calling the tool.

Test the model you plan to ship. Ask for something only a tool can answer, and look for `TOOL_CALL_RESULT` in the events.

### Upgrade from `OsfxAgent`

The `OsfxAgent` and `AgentRunner` types are gone. See [move from `OsfxAgent`](../changelog.md#move-from-osfxagent).
