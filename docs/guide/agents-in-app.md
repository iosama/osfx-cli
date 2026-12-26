# Agents in your app

<!-- description: An endpoint that runs a model with your tools as the signed-in user, and asks before it changes anything. -->

An agent is an endpoint that runs a model with your tools. It uses them as the signed-in user and asks that user before it changes anything.

**You need** an app made with `osfx new Shop`, some [tools](tools.md), and [a model](ai.md#where-the-model-runs).

## 1. Add agents

Add the module, then create your first agent:

```bash
osfx add agents                                  # also adds the model (osfx add ai)
osfx make:agent Assistant/NoteAssistant
```

`osfx add agents` also writes these lines and makes the migration:

```csharp
builder.AddOsfxAi();              // IChatClient, from ConnectionStrings:chat
builder.AddOsfxAgents<AppDb>();   // also turns on token budgets
// and in AppDb.OnModelCreating
model.MapOsfxAgents();
```

Your existing SQLite database has no tables for agents yet. If you already ran the app, stop it and delete that database: `rm -f src/Shop/shop.db src/Shop/shop.db-*`.

## 2. Name the tools

An agent is a regular endpoint that lists the tools it may use:

```csharp
using Shop.Features.Notes;

namespace Shop.Features.Assistant;

[Endpoint("POST", "/assistant")]
[Access(Access.Authenticated)]                    // who may talk to it
public static class NoteAssistant
{
    private static readonly OsfxAgent Agent = new(
        "You help with the user's notes. Never invent a note or an id.",
        typeof(ListNotes), typeof(CreateNote), typeof(DeleteNote));

    public static void Configure(RouteHandlerBuilder endpoint) => endpoint.RequireRateLimiting(OsfxRateLimits.Agent);

    public static Task<AgentRun> Handle(AgentRequest request, AgentRunner runner, CancellationToken ct) =>
        runner.RunAsync(Agent, request, ct);
}
```

The names are your [`[Tool]`](tools.md) classes, so the compiler catches a rename you missed. A listed class that isn’t a mapped `[Tool]` fails when the agent runs.

## 3. Call it

The endpoint implements [AG-UI](https://docs.ag-ui.com), so AG-UI clients work with it. Send an `application/json` `POST` with the signed-in user’s cookie. The answer arrives as server-sent events. `threadId` is 1 to 100 characters.

```json
{ "threadId": "7f3a", "runId": "1", "messages": [{ "id": "1", "role": "user", "content": "Delete my Standup note" }],
  "tools": [], "context": [] }
```

When a change needs a yes, the run ends with an interrupt that names the tool call. Read the tool’s name and arguments from the `TOOL_CALL_*` events before it. Answer on the same `threadId`, with the `interruptId` from the event:

```json
{ "threadId": "7f3a", "runId": "2", "messages": [], "tools": [], "context": [],
  "resume": [{ "interruptId": "<id from the interrupt>", "status": "resolved", "payload": { "approved": true } }] }
```

Only `"approved": true` approves. Answer every pending interrupt. A new message instead of an answer means no.

## What it may do

Your app treats an agent as another caller:

- Each tool call is a request as the signed-in user, in their tenant, through the same access rules, validation and idempotency as HTTP.
- The model is offered only the tools that user’s `[Access]` allows, and each call checks again.
- A read-only tool with no `Approval` runs at once. Any other tool waits for the user’s yes, whether its `Approval` is `User` or `Client`.
- Tools come from the server. The server ignores tools, system messages and earlier answers that the client sends.

Someone can still talk the model into asking for the wrong thing. The access rules and the approval are your defense, so show users the arguments they’re approving.

## Conversations

The server keeps conversations in your database, one per user, tenant and `threadId`. A conversation survives a restart, and deleting an account deletes its conversations. A client sends only the new message, so it can’t rewrite what was said.

A conversation takes one message at a time. Another message sent while the agent is answering gets 409 `agent_busy`. After a run that died, this can last up to 5 minutes.

## Common errors

The endpoint answers with these status and error codes:

| Answer | Cause |
|---|---|
| `400` | Not `application/json`, or no valid `threadId`, `runId` or `messages` |
| `400 message_invalid` | No user message, or over 10,000 characters |
| `401` | Not signed in |
| `409 agent_busy` | The agent is still answering in this thread |
| `409 approval_not_pending` | The `resume` answers don’t match what is pending |
| `409 thread_too_long` | The conversation is full. Start a new `threadId` |
| `429 ai_budget_spent` | The day’s [tokens](ai.md#token-budgets) are used |
| `503 ai_unavailable` | No model is configured |

## Limits

These limits cap what runs and conversations can use:

| Limit | Default | Change it |
|---|---|---|
| Runs per user per minute | 20, with `RequireRateLimiting(OsfxRateLimits.Agent)` | `Osfx:RateLimit:AgentPerMinute` |
| Rounds of tool calls in one run | 8 | `MaxToolRounds` |
| Tokens in one answer | 2000 | `MaxOutputTokens` |
| One message | 10,000 characters | |
| One conversation | 500,000 characters | the client starts a new `threadId` |
| Tokens a day | 200,000 per user, 2,000,000 per tenant | [token budgets](ai.md#token-budgets) |

## Choose a model that calls tools

Not every model can call tools. In Foundry Local on a Mac (December 2026), we asked small models to pick among four tools:

| Model | Download | Result |
|---|---|---|
| `qwen2.5-0.5b`, the default of `osfx add ai` | 0.5 GB | Called the right tools |
| `qwen2.5-7b` | 4.7 GB | Called the right tools, and answered better |
| `qwen3-0.6b` | 0.5 GB | Called tools when none was needed |
| `qwen3.5-0.8b` | 1.4 GB | Failed on requests with tools |
| `Phi4Mini` | 3.2 GB | Wrote the call as text, so no tool ran |

Use the small default for building only. Its answers can get details wrong: it added an author and a link that no tool had returned. It also sometimes asks a question instead of calling the tool.

Test the model you plan to ship. Ask for something only a tool can answer, and look for `TOOL_CALL_RESULT` in the events.

## Test it

You can test tools and agents without a model. Test the tools directly with [`app.CallTool`](tools.md#4-test-a-tool). To test the agent itself, register your own `IChatClient` in the test host and script what it asks for.
