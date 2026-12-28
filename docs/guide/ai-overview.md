# AI overview

<!-- description: Choose between coding, external and in-app agents, see what Osfx adds to Microsoft.Extensions.AI and Agent Framework, and where to customize. -->

An agent is a program in which a model picks the next tool to call. Osfx supports coding agents that change your code, external agents that call it, and in-app agents.

## Get started

Create an app with all three surfaces:

```bash
osfx new Shop       # coding agents: the app includes AGENTS.md and the Osfx skills
cd Shop
osfx add mcp        # external agents: serves your tools at /mcp
osfx add agents     # in-app agents: Agent Framework over AG-UI, plus a model
osfx check
```

Next, open `Shop` in your coding agent. To let the other agents call your app, [mark an endpoint with `[Tool]`](tools.md#get-started).

## Choose an agent surface

| Surface | What it does | How it reaches your app | Start here |
|---|---|---|---|
| **Coding agent** (Claude Code, Codex, Cursor and others) | Builds and maintains your app | Your files, the `osfx` CLI, skills and `OSFX` build errors | [Using coding agents](agents.md) |
| **External agent** | Calls your app for one of your users | MCP at `/mcp`, with your identity provider’s token | [MCP server and client](mcp.md) |
| **In-app agent** | Answers your users inside your app | Agent Framework, served over [AG-UI](https://docs.ag-ui.com) | [Agents in your app](../reference/agents.md) |

An external agent without an identity provider can use [Agent Auth](agent-auth.md). It offers the same tools over its own protocol, not MCP.

`osfx mcp` belongs to the first row. It gives a coding agent the app’s batteries, rules and check as tools. It doesn’t serve your endpoints.

External and in-app agents both use [`[Tool]` endpoints](tools.md). You write the rule once, and each call passes your `[Access]`, tenant, ownership and validation checks.

## What Osfx adds

Osfx connects these libraries to your app. It doesn’t replace their types.

| You work with | Osfx adds | You change it with |
|---|---|---|
| `IChatClient` (Microsoft.Extensions.AI) | `AddOsfxAi`: connection string, [token budget](ai.md#token-budgets), logging, traces | `AddOsfxAiProvider`, or your own `IChatClient` |
| `AIFunction` | `OsfxTools.AsAIFunction` runs a `[Tool]` as the signed-in user | `AIFunctionFactory` for your own functions |
| `ApprovalRequiredAIFunction` | Wraps tools that need a yes | `requireApproval`, per tool or per MCP client |
| `ChatClientAgent` (Agent Framework) | Builds one from each `OsfxAgentDefinition` | `ConfigureOptions` |
| `AIAgentBuilder` | Adds logging and OpenTelemetry | `ConfigureBuilder` |
| `AgentSkillsProvider` | `UseSkills`, with approval off for reading your skills | [`AgentSkillsProviderBuilder`, or your own provider](../reference/skills.md) |
| `CompactionProvider` | `UseCompaction` | Any `CompactionStrategy` |
| `AgentWorkflowBuilder` | Nothing | Call it with your keyed `AIAgent` services |
| MCP server | `MapOsfxMcp`: your tools, sign-in and OAuth metadata | `AddMcpServer()` from the MCP C# SDK |
| MCP client | `AddOsfxMcpClient`: settings, secrets, tool filters, approval | The SDK’s `McpClient` |
| AG-UI `MapAGUIServer` | `MapOsfxAgents` adds access, rate limits, stored threads and a trust filter | Exposure route, policy and rate limit |

## Customize with native MAF

Osfx’s glue ends at the Agent Framework objects. It hands you both of them:

- `ConfigureOptions` receives the `ChatClientAgentOptions` before Osfx creates the `ChatClientAgent`.
- `ConfigureBuilder` receives the `AIAgentBuilder` before Osfx builds the agent.

Register agents with `builder.AddOsfxAgents()` and `app.MapOsfxAgents()`. `osfx make:agent` adds both lines to `Program.cs`.

This agent adds a plain function and caps the answer length:

```csharp
using Microsoft.Agents.AI;
using Microsoft.Extensions.AI;

namespace Shop.Features.Assistant;

public sealed class ClockAssistant : OsfxAgentDefinition
{
    public override string Name => "ClockAssistant";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseInstructions("Tell the user the time.");

    public override void ConfigureOptions(ChatClientAgentOptions options, IServiceProvider services)
    {
        options.ChatOptions!.MaxOutputTokens = 500;
        options.ChatOptions.Tools =
        [
            AIFunctionFactory.Create(() => DateTimeOffset.UtcNow, "utc_now", "The current UTC time."),
        ];
    }

    public override void ConfigureBuilder(AIAgentBuilder builder, IServiceProvider services) =>
        builder.Use(inner => new MyDelegatingAgent(inner));
}

public sealed class MyDelegatingAgent(AIAgent inner) : DelegatingAIAgent(inner);
```

A function you add this way is your code, not a tool call into your app. `[Access]`, ownership and validation don’t run for it. Check the caller yourself, and wrap a function that changes data in `ApprovalRequiredAIFunction`.

Keep Osfx’s `ChatHistoryProvider` on an exposed agent. Its AG-UI endpoint stores threads and pending approvals on the server.

You can also skip `OsfxAgentDefinition`. Build any Agent Framework agent yourself, and pass it [your tools as `AIFunction` objects](tools.md#customize-with-native-meai).

## Workflows vs agents

Use an agent when the model must choose the steps. Use code or a workflow when you know them.

| Use | Who picks the next step | State after a restart | Choose it when |
|---|---|---|---|
| Endpoint or handler | Your code | Only what you save | The work fits one request or message |
| [Osfx workflow](workflows.md) (`OsfxSaga`) | Your code, on messages and timeouts | Saved as a row in your database | A process waits for payment, approval or time |
| [One agent](../reference/agents.md) | The model, among the tools you list | Exposed agents save their threads | A user asks in their own words |
| [Agent Framework workflow](../reference/agents.md#hand-off-between-agents) (`AgentWorkflowBuilder`) | Your graph, or a model at a handoff | Osfx saves no workflow state | Several agents share one request |

An agent can call a tool that starts an Osfx workflow. The model then decides whether to start it, and your code decides how it runs.

## Limits, security and errors

Treat everything a model sends as input from a stranger:

- Access rules and approval are your defense. A model can be talked into asking for the wrong thing.
- Over MCP, the client asks its user to confirm. Osfx can’t enforce that it does.
- A tool from another MCP server runs with your app’s credential, whoever asked.
- A subagent can’t ask for approval, so its tools that need one don’t run.

| Topic | Reference |
|---|---|
| Tool limits and tool errors | [Tools for AI agents](tools.md#limits-security-and-errors) |
| MCP protocol, sign-in and errors | [MCP server and client](mcp.md#protocol-limits-security-and-errors) |
| Agent run limits and errors | [Agents in your app](../reference/agents.md#limits) |
| Skill files, approvals and script runners | [Agent skills](../reference/skills.md) |
| Agent tests, traces and evaluations | [Evaluate agents](../reference/evals.md) |
| `ai_unavailable` (503), `ai_budget_spent` (429) | [Error codes](../reference/error-codes.md) |
| Tool declarations: `OSFX031` to `OSFX033` | [Analyzer rules](../reference/analyzers.md) |
| Agent wiring: `OSFX041` to `OSFX044` | [Analyzer rules](../reference/analyzers.md) |
