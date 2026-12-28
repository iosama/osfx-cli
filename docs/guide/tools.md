# Tools for AI agents

<!-- description: Mark an endpoint with [Tool] so an AI agent can call it under your access rules, with approval, validation and tests. -->

A tool is an endpoint or class marked `[Tool]` that an AI agent can call. A tool call is a request: it passes the same access, tenant, ownership and validation checks as HTTP.

## Get started

You need an app made with `osfx new Shop`. Run every command in its folder.

In `src/Shop/Features/Notes/ListNotes.cs` and `CreateNote.cs`, add one attribute to each class. The rest of each file stays.

```csharp
[Endpoint("GET", "/notes")]
[Access(Access.Authenticated)]
[Tool("List the signed-in user's notes, newest first.")]
public static class ListNotes
```

```csharp
[Endpoint("POST", "/notes")]
[Access(Access.Authenticated)]
[Tool("Create a note for the signed-in user.", Approval = ToolApproval.Client)]
public static class CreateNote
```

Add `tests/Shop.Tests/Features/Agents/ToolTests.cs`:

```csharp
using System.Security.Claims;

namespace Shop.Tests.Features.Agents;

public class ToolTests(TestApp app) : IClassFixture<TestApp>
{
    private static (string, string) User(string id) => (ClaimTypes.NameIdentifier, id);

    [Fact]
    public async Task A_tool_runs_as_the_caller_and_sees_only_their_notes()
    {
        var created = await app.CallTool("create_note", new { title = "From a tool" }, tenant: null, User("tool-ana"));
        Assert.Equal(201, created.Status);

        Assert.Contains("From a tool", (await app.CallTool("list_notes", new { }, tenant: null, User("tool-ana"))).Body);
        Assert.DoesNotContain("From a tool", (await app.CallTool("list_notes", new { }, tenant: null, User("tool-bob"))).Body);
    }

    [Fact]
    public async Task A_tool_call_is_validated_like_a_request()
    {
        var result = await app.CallTool("create_note", new { title = "" }, tenant: null, User("tool-ana"));

        Assert.Equal(400, result.Status);
        Assert.Contains("\"title\"", result.Body);
    }
}
```

Run `osfx check`. `osfx map` marks every tool.

## Core concepts

### Names, descriptions and schemas

Osfx names a tool after its class in snake case: `ListNotes` becomes `list_notes`. The model reads the description to decide when to call it. Say what the tool does, and to whose data.

The input schema is one JSON object. It holds the route values, query values and body properties. Query inputs keep their C# spelling (`Page`, `PageSize`), and body inputs are camel case (`title`).

### Who may call a tool

Each tool’s `[Access]` decides who sees it and who calls it. A caller’s list has only the tools it may call, and Osfx checks again on each call.

| Rule | In a tool call |
|---|---|
| `[Access]` | Checked against the caller. `[Access(Access.Anyone)]` tools can only read |
| [Tenancy](tenancy.md) | The caller’s tenant applies. A `[TenantFromRoute]` tool takes the tenant as an input |
| [Ownership](authorization.md#users-own-data) | `OwnedBy(user)` filters rows to the caller |
| [Validation](endpoints.md) | Invalid input answers 400 `invalid`, with `errors` by field |
| [Endpoint filters](endpoints.md#minimal-api-features) | Run as they do for HTTP |

### Approval

A tool that writes, meaning any method except GET, must say who confirms the call:

| `Approval` | Meaning |
|---|---|
| `ToolApproval.User` | Your app’s own user confirms. Not offered over MCP or Agent Auth |
| `ToolApproval.Client` | Offered over MCP and marked destructive. The client asks its user. Also offered over [Agent Auth](agent-auth.md), where your user approves it first |

Osfx can’t enforce that an MCP client asks. Offer only what you accept being called.

Generate a delete tool that outside clients can’t call:

```bash
osfx make:feature Notes/DeleteNote --tool --project src/Shop
```

A generated tool that writes starts as `ToolApproval.User`. Replace `src/Shop/Features/Notes/DeleteNote.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("DELETE", "/notes/{id:guid}")]
[Access(Access.Authenticated)]
[Tool("Delete one of the signed-in user's notes by id.", Approval = ToolApproval.User)]
public static class DeleteNote
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Notes.OwnedBy(user).Where(n => n.Id == id).ExecuteDeleteAsync(ct) == 0
            ? TypedResults.NotFound()
            : TypedResults.NoContent();
}
```

The command also wrote a failing test. Replace `tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Notes;

public class DeleteNoteTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Note(Guid Id);

    [Fact]
    public async Task Only_the_owner_can_delete_a_note()
    {
        var ana = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        var bob = app.ClientAs((ClaimTypes.NameIdentifier, "bob"));
        var created = await ana.PostAsJsonAsync(Routes.CreateNote(), new { title = "Keep" });
        var note = (await created.Content.ReadFromJsonAsync<Note>())!;

        Assert.Equal(HttpStatusCode.NotFound, (await bob.DeleteAsync(Routes.DeleteNote(note.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await ana.DeleteAsync(Routes.DeleteNote(note.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await ana.GetAsync(Routes.ShowNote(note.Id))).StatusCode);
    }
}
```

### Retries and idempotency

An [`[Idempotent]`](results-and-errors.md#safe-retries-idempotency-keys) endpoint gets an `idempotency_key` input. The agent sends a new value for each intended change, and the same value to retry. The first answer serves every repeat. With `Required = true`, the input is required.

### A tool with no endpoint

When an agent needs something your API doesn’t offer, leave out `[Endpoint]`:

```bash
osfx make:feature Notes/CountNotes --tool-only --project src/Shop
```

The class looks like this:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

[Access(Access.Authenticated)]
[Tool("Count the signed-in user's notes whose title contains a text.", ReadOnly = true)]
public static class CountNotes
{
    public sealed record Input(string? Contains);
    public sealed record Response(int Count);

    public static async Task<Ok<Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(new Response(await db.Notes.OwnedBy(user)
            .CountAsync(n => input.Contains == null || n.Title.Contains(input.Contains), ct)));
}
```

HTTP requests can’t reach it, and it isn’t in the OpenAPI document or `Routes`. `[Access]` and every [build rule](../reference/analyzers.md) still apply. Without `ReadOnly = true` it counts as writing, so it must state an `Approval`.

The command also wrote `tests/Shop.Tests/Features/Notes/CountNotesTests.cs`, which fails on purpose. Delete that file, and add this test to `ToolTests`:

```csharp
    [Fact]
    public async Task A_tool_with_no_endpoint_counts_the_callers_notes()
    {
        await app.CallTool("create_note", new { title = "Standup" }, tenant: null, User("count-ana"));

        var result = await app.CallTool("count_notes", new { contains = "Stand" }, tenant: null, User("count-ana"));

        Assert.Equal(200, result.Status);
        Assert.Contains("\"count\":1", result.Body);
    }
```

### Test a tool

`CallTool` calls a tool as an agent acting for a user would, without an MCP client. The result has the endpoint’s status and body.

Always pass a user claim. A call with no claims isn’t anonymous: the caller counts as signed in with no id. `list_notes` then answers 500, not 401.

## Serve them over MCP

`osfx add mcp` serves your tools at `/mcp`. See [MCP server and client](mcp.md) for sign-in and testing.

## Use another server’s tools

`AddOsfxMcpClient` gives your app another server’s tools. See [use another server’s tools](mcp.md#connect-to-another-server).

## Customize with native M.E.AI

`AsAIFunction` turns a `[Tool]` class into a `Microsoft.Extensions.AI` `AIFunction`. It ships in the `Osfx.Agents` package, which `osfx add agents` adds. Use the function with your own chat client or Agent Framework agent:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.Extensions.AI;

namespace Shop.Features.Notes;

[Endpoint("POST", "/notes/questions")]
[Access(Access.Authenticated)]
public static class AskNotes
{
    public sealed record Question(string Text);

    public static async Task<Ok<string>> Handle(
        Question question, OsfxTools tools, IChatClient chat, HttpContext http, CancellationToken ct)
    {
        var client = new ChatClientBuilder(chat).UseFunctionInvocation().Build(); // disposing it would dispose the app's model
        var options = new ChatOptions
        {
            Tools =
            [
                tools.AsAIFunction(typeof(ListNotes), http),
                AIFunctionFactory.Create(() => DateTimeOffset.UtcNow, "utc_now", "The current UTC time."),
            ],
        };
        return TypedResults.Ok((await client.GetResponseAsync(question.Text, options, ct)).Text);
    }
}
```

The two functions differ:

| Made with | What runs on a call |
|---|---|
| `AsAIFunction` | Your endpoint, as this request’s user, with every check above. The result is its JSON, or ProblemDetails |
| `AIFunctionFactory.Create` | Your delegate only. No `[Access]`, ownership or validation |

Use an `AsAIFunction` result only while its request lasts. To offer every tool the user may call, pass each tool of `await tools.ForAsync(http.User)` instead of a type.

A read-only tool with no `Approval` is a plain `AIFunction`. Any other is an `ApprovalRequiredAIFunction`. With `FunctionInvokingChatClient`, the model’s call comes back as a `ToolApprovalRequestContent`. Ask your user, then send the answer:

```csharp
List<ChatMessage> messages = [new(ChatRole.User, question.Text)];
var response = await client.GetResponseAsync(messages, options, ct);
var asked = response.Messages.SelectMany(m => m.Contents).OfType<ToolApprovalRequestContent>().ToList();

messages.AddMessages(response);
messages.Add(new ChatMessage(ChatRole.User, [.. asked.Select(a => a.CreateResponse(approved: true))])); // your user's answer
response = await client.GetResponseAsync(messages, options, ct);
```

The wrapper only asks. Code that calls `InvokeAsync` on the function is not stopped.

| Argument | Effect |
|---|---|
| `requireApproval` | `true` or `false` replaces the rule above. `false` on a change runs it with no one asked |
| `conversationId` | An `[Idempotent]` tool’s retry key comes from it and the model’s call id. Without it, the model sends `idempotency_key`. Your model server must not repeat call ids within a conversation |

A function you call this way doesn’t keep the conversation. For stored threads and approval over HTTP, use [an agent](../reference/agents.md).

## Limits, security and errors

Tool calls differ from HTTP requests in these ways:

- Middleware you add with `app.Use(...)` doesn’t run for a tool call. Put a rule that must apply in an [endpoint filter](endpoints.md#minimal-api-features).
- A tool can’t have a rate limit policy, a request timeout or `RequireHost`, because a call would skip it. The app throws when tools are first listed. Write a separate tool-only class for that operation.
- A tool-only class has no route, so it can’t use `[TenantFromRoute]`. An endpoint’s tool can: the tenant is then one of its inputs. Osfx checks its `tenant` policy at the call, so every signed-in caller sees the tool.
- The general per-caller rate limit counts each call.
- A tool takes no file, form, header or `Secret<T>`.
- The whole answer goes to the model. The limit is 100,000 bytes (`Osfx:Tools:MaxResultBytes`). A read over it is refused. A change that succeeded keeps its status and says the answer was left out, so the agent doesn’t repeat it.

Text in your data reaches the model and can carry instructions. Keep writes behind approval, and never let a model decide who may see what.

### Errors and diagnostics

| You see | Cause |
|---|---|
| `OSFX031` | A tool that isn’t GET states no `Approval` |
| `OSFX032` | A tool that changes data is `[Access(Access.Anyone)]` |
| `OSFX033` | A tool takes a file, form, header or secret |
| `OSFX041` | An agent’s `UseOsfxTool` names a type that isn’t a tool |
| 400 `invalid` | An input failed validation |
| 401 `unauthenticated`, 403 `forbidden` | The caller fails the tool’s `[Access]` |
| 422 `result_too_large` | The answer is over the limit. Return a [page](domain-and-data.md) |
| `InvalidOperationException`: `… isn't a mapped [Tool].` | `AsAIFunction` got a type that no mapped tool declares |

See [analyzer rules](../reference/analyzers.md) and [error codes](../reference/error-codes.md).
