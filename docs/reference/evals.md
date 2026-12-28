# Evaluate agents

<!-- description: Test agents with a scripted chat client, assert on tools, approvals, handoffs and traces, and score answers with Agent Framework evaluators. -->

An agent test replaces the model with a script, so you can assert on what your code does. An evaluation scores the answers of a model against your checks.

## Get started

You need [an in-app agent](agents.md#get-started). Add the test kit, with the same version as your other Osfx packages:

```bash
dotnet add tests/Shop.Tests package Osfx.Agents.Testing --version <your Osfx version>
```

Create `src/Shop/Features/Assistant/Writer.cs`:

```csharp
namespace Shop.Features.Assistant;

public sealed class Writer : OsfxAgentDefinition
{
    public override string Name => "Writer";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx.UseInstructions("You write greetings.");
}
```

Create `tests/Shop.Tests/Features/Assistant/WriterTests.cs`:

```csharp
using Microsoft.Agents.AI;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.AI;
using Microsoft.Extensions.DependencyInjection;
using Osfx.Testing;

namespace Shop.Tests.Features.Assistant;

public class WriterTests
{
    [Fact]
    public async Task The_writer_replies()
    {
        var model = new ScriptedChatClient().Reply("Hello.");
        using var app = new TestApp();
        using var host = app.WithWebHostBuilder(b => b.ConfigureTestServices(
            services => services.AddSingleton<IChatClient>(model)));
        using var scope = host.Services.CreateScope();
        var agent = scope.ServiceProvider.GetRequiredKeyedService<AIAgent>("Writer");

        var response = await agent.RunAsync("Say hello.");

        response.ShouldReply("Hello.");
        model.ShouldBeUsedUp();
    }
}
```

Run `osfx check`.

## Core concepts

### Script the model

`ScriptedChatClient` is an `IChatClient` that answers from your script, one turn for each model request. A request past the script fails the test.

| Member | What it does |
|---|---|
| `Reply`, `ReplyStreaming` | Answers with text, whole or in pieces |
| `CallTool` | Asks for a tool with your arguments |
| `Respond` | Answers from the request, or with any `AIContent` |
| `Requests` | The messages, tools and tool results that the model read |
| `ShouldBeUsedUp` | Fails when turns are left |

A named model from `UseModel("small")` needs `AddKeyedSingleton<IChatClient>("small", model)`.

### Assert on tools and approvals

These assertions read an `AgentResponse`:

| Assertion | Passes when |
|---|---|
| `ShouldHaveCalled(tool)` | The run called the tool. A call waiting for approval doesn’t count |
| `ShouldNotHaveCalled(tool)` | The run didn’t call the tool |
| `ShouldRequestApproval(tool)` | The run asks the user before the tool |
| `ShouldNotRequestApproval()` | Nothing waits for approval |
| `ShouldReply(text)` | The last answer is this text |

For a streaming run, call `ToAgentResponseAsync()` before you assert.

This test loads a skill of the [`SupportAssistant`](skills.md#get-started), which needs no approval. Add it to `WriterTests`:

```csharp
    [Fact]
    public async Task The_assistant_loads_the_refund_skill()
    {
        var model = new ScriptedChatClient()
            .CallTool("load_skill", new() { ["skillName"] = "refunds" })
            .Reply("Original card only.");
        using var app = new TestApp();
        using var host = app.WithWebHostBuilder(b => b.ConfigureTestServices(
            services => services.AddSingleton<IChatClient>(model)));
        using var scope = host.Services.CreateScope();
        var agent = scope.ServiceProvider.GetRequiredKeyedService<AIAgent>("SupportAssistant");

        var response = await agent.RunAsync("How do refunds work?");

        response.ShouldHaveCalled("load_skill");
        response.ShouldNotRequestApproval().ShouldReply("Original card only.");
        Assert.Contains("original card", model.Requests[^1].ToolResults[^1]);
    }
```

For a call that needs approval, keep the session and answer the request:

```csharp
var session = await agent.CreateSessionAsync();
var asked = await agent.RunAsync("Clean up.", session);
var request = asked.ShouldRequestApproval("run_skill_script");

var done = await agent.RunAsync(new ChatMessage(ChatRole.User, [request.CreateResponse(true)]), session);
done.ShouldReply("Done.");
```

### Test an exposed agent

To test one tool without a model, use [`app.CallTool`](../guide/tools.md#test-a-tool). A `[Tool]` runs as the caller of a request, so test an agent with tools through the agent’s route. This test uses the [`NoteAssistant`](agents.md#get-started) and replaces the file that `make:agent` wrote, `NoteAssistantTests.cs`:

```csharp
using System.Net.Http.Json;
using System.Security.Claims;
using System.Text.Json;
using Microsoft.Data.Sqlite;
using Microsoft.Extensions.AI;
using Microsoft.Extensions.DependencyInjection;
using Osfx.Testing;

namespace Shop.Tests.Features.Assistant;

public sealed class AgentApp : OsfxTestApp<Program>
{
    private readonly string _database = Path.Combine(Path.GetTempPath(), $"agent-tests-{Guid.NewGuid():N}.db");

    public ScriptedChatClient Model { get; } = new();

    protected override void ConfigureSettings(IDictionary<string, string?> settings) =>
        settings["ConnectionStrings:Default"] = $"Data Source={_database}";

    protected override void ConfigureServices(IServiceCollection services) => services.AddSingleton<IChatClient>(Model);

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        if (!disposing)
            return;
        SqliteConnection.ClearAllPools();
        File.Delete(_database);
    }
}

public class NoteAssistantTests
{
    private static object Run(object[] messages, object[]? resume = null) =>
        new { threadId = "t1", runId = Guid.NewGuid(), messages, resume, tools = Array.Empty<object>(), context = Array.Empty<object>() };

    [Fact]
    public async Task A_note_is_created_only_after_approval()
    {
        using var app = new AgentApp();
        app.Model.CallTool("create_note", new() { ["title"] = "Standup" }).Reply("Created.");
        var ana = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));

        var asked = await (await ana.PostAsJsonAsync("/assistant",
            Run([new { id = "1", role = "user", content = "Add a note called Standup" }]))).Content.ReadAsStringAsync();

        Assert.DoesNotContain("Standup", await ana.GetStringAsync("/notes"));
        var finished = asked.Split('\n').Last(line => line.StartsWith("data: "))[6..];
        var interrupt = JsonDocument.Parse(finished).RootElement
            .GetProperty("outcome").GetProperty("interrupts")[0].GetProperty("id").GetString();

        await (await ana.PostAsJsonAsync("/assistant", Run([],
            [new { interruptId = interrupt, status = "resolved", payload = new { approved = true } }]))).Content.ReadAsStringAsync();

        Assert.Contains("Standup", await ana.GetStringAsync("/notes"));
        app.Model.ShouldBeUsedUp();
    }
}
```

### Test a handoff

The Agent Framework names its handoff tools, so pick the tool from the request. Add `Triage` and `Billing` agents:

```csharp
namespace Shop.Features.Assistant;

public sealed class Triage : OsfxAgentDefinition
{
    public override string Name => "Triage";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx.UseInstructions("Route the question.");
}

public sealed class Billing : OsfxAgentDefinition
{
    public override string Name => "Billing";

    public override string Description => "Answers questions about invoices.";

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx.UseInstructions("You handle invoices.");
}
```

The test runs a [handoff workflow](agents.md#hand-off-between-agents) on one script. Add `using Microsoft.Agents.AI.Workflows;` and this method to `WriterTests`:

```csharp
    [Fact]
    public async Task Triage_hands_billing_questions_over()
    {
        var model = new ScriptedChatClient()
            .CallTool(request => request.ToolNames.Single(name => name.StartsWith("handoff_to_")))
            .Reply("Invoice 7 is paid.");
        using var app = new TestApp();
        using var host = app.WithWebHostBuilder(b => b.ConfigureTestServices(
            services => services.AddSingleton<IChatClient>(model)));
        using var scope = host.Services.CreateScope();
        var triage = scope.ServiceProvider.GetRequiredKeyedService<AIAgent>("Triage");
        var billing = scope.ServiceProvider.GetRequiredKeyedService<AIAgent>("Billing");
        var workflow = AgentWorkflowBuilder.CreateHandoffBuilderWith(triage).WithHandoffs(triage, [billing]).Build();

        var response = await workflow.AsAIAgent().RunAsync("Is invoice 7 paid?");

        Assert.Contains("Invoice 7 is paid.", response.Text);
        Assert.Equal("You handle invoices.", model.Requests[^1].Options!.Instructions);
    }
```

### Verify tracing

Listen on the `Osfx` source and assert on the [GenAI attributes](agents.md#trace-a-run). Add `using System.Collections.Concurrent;` and `using System.Diagnostics;` to `WriterTests`, then this method:

```csharp
    [Fact]
    public async Task A_run_is_traced()
    {
        var spans = new ConcurrentQueue<Activity>();
        using var listener = new ActivityListener
        {
            ShouldListenTo = source => source.Name == OsfxTelemetry.Name,
            Sample = (ref ActivityCreationOptions<ActivityContext> _) => ActivitySamplingResult.AllDataAndRecorded,
            ActivityStopped = spans.Enqueue,
        };
        ActivitySource.AddActivityListener(listener);
        var model = new ScriptedChatClient().Reply("Hello.");
        using var app = new TestApp();
        using var host = app.WithWebHostBuilder(b => b.ConfigureTestServices(
            services => services.AddSingleton<IChatClient>(model)));
        using var scope = host.Services.CreateScope();
        var agent = scope.ServiceProvider.GetRequiredKeyedService<AIAgent>("Writer");
        using var root = new Activity("test").Start();

        await agent.RunAsync("Say hello.");

        var run = Assert.Single(spans, s => s.TraceId == root.TraceId
            && (string?)s.GetTagItem("gen_ai.operation.name") == "invoke_agent");
        Assert.Equal("Writer", run.GetTagItem("gen_ai.agent.name"));
        Assert.Equal("scripted-model", run.GetTagItem("gen_ai.request.model"));
    }
```

### Evaluate behavior

A script proves that your wiring works, not that a model answers well. To judge answers, run the agent with your real model and the Agent Framework’s evaluators:

```csharp
var evaluator = new LocalEvaluator(
    EvalChecks.NonEmpty(),
    EvalChecks.KeywordCheck("card"),
    EvalChecks.ToolCalledCheck("load_skill"));

var results = await agent.EvaluateAsync(["How do refunds work?"], evaluator);

results.AssertAllPassed();
```

`EvaluateAsync` runs the agent once for each query. Write your own rule with `FunctionEvaluator.Create`:

```csharp
var brief = FunctionEvaluator.Create("brief", (string response) => response.Length <= 500);
var results = await agent.EvaluateAsync(["How do refunds work?"], new LocalEvaluator(brief));
```

## Extending and overriding with native MAF

The test kit needs no Osfx types in your agent. `ScriptedChatClient` works with any `ChatClientAgent`, and the assertions read any `AgentResponse`.

`EvaluateAsync` also accepts an `IAgentEvaluator` of your own, or an `IEvaluator` from `Microsoft.Extensions.AI.Evaluation`. See the [Agent Framework documentation](https://learn.microsoft.com/agent-framework/).

## Reference

### Limits

- A scripted model returns no token usage unless you add `UsageContent` with `Respond`.
- Registering your own `IChatClient` replaces the Osfx pipeline, so token budgets don’t apply in that test.
- Evaluations against a real model can differ between runs. Keep them out of the tests that must always pass.
- A tool of an MCP server or a `[Tool]` runs for real in a test. Point it at test data.

### Errors

| You see | Cause |
|---|---|
| `AgentAssertionException`: `The script has no turn` | The agent asked the model more times than you scripted |
| `AgentAssertionException`: `turns left` | `ShouldBeUsedUp` found unused turns |
| `InvalidOperationException`: `A [Tool] runs as the caller of a request` | You ran a tool agent outside a request. Test it through its route |
| `503 ai_unavailable` | The route test registered no `IChatClient` |
