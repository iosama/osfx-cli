# Tools for AI agents

Mark an endpoint with `[Tool]`, and an AI agent can call it under the same sign-in, ownership and tenant rules as your user. A tool call is a request: it passes authorization, tenancy, validation and the endpoint's filters, and fails with the same [error codes](../reference/error-codes.md).

```csharp
[Endpoint("DELETE", "/projects/{id}")]
[Access("tenant:admin")]
[Tool("Delete one project by id.", Approval = ToolApproval.Client)]
public static class DeleteProject
{
    // Handle is unchanged
}
```

The tool is named after the class (`delete_project`). Its input is the route values, query values and body properties, as one object. Write the description for the agent: it decides from it when to call the tool.

```bash
osfx make:feature Projects/ArchiveProject --tool        # an endpoint that is also a tool
osfx make:feature Projects/CountProjects --tool-only    # a tool with no HTTP endpoint
```

A tool that writes starts with `ToolApproval.User`, so nothing outside can call it until you decide to. `osfx map` marks every tool.

## A tool with no endpoint

When an agent needs something your API doesn't offer, leave out `[Endpoint]`:

```csharp
[Access("tenant")]
[Tool("Count the current tenant's projects whose name contains a text.", ReadOnly = true)]
public static class CountProjects
{
    public sealed record Input(string? Contains);
    public sealed record Response(int Count);

    public static async Task<Ok<Response>> Handle(Input input, AppDb db, CancellationToken ct) =>
        TypedResults.Ok(new Response(await db.Projects.CountAsync(p => input.Contains == null || p.Name.Contains(input.Contains), ct)));
}
```

It is written and checked like an endpoint: `[Access]` is required, and every [build rule](../reference/analyzers.md) applies. HTTP requests can't reach it, and it isn't in the OpenAPI document or `Routes`. Without `ReadOnly = true` it counts as writing, so it states an `Approval`.

## Serve them over MCP

Add the `Osfx.Mcp` package, then:

```csharp
builder.AddOsfxMcp();
// ...
app.MapFeatures();
app.MapOsfxMcp(); // /mcp
```

MCP clients send a token, so a person's cookie is refused. Configure your [identity provider](authentication.md) (`Osfx:Auth:Authority` and `Osfx:Auth:Audience`); the client sends its token in the `Authorization` header.

A caller is listed only the tools its `[Access]` allows, and calling one checks again. `[Access(Access.Anyone)]` tools can only read, and `/mcp` still asks for a sign-in.

With `Osfx:Auth:Authority` set, a client without a token is answered with where to get one: the `WWW-Authenticate` header points to `/.well-known/oauth-protected-resource/mcp` ([RFC 9728](https://www.rfc-editor.org/rfc/rfc9728)), which names your provider. Registering the client with the provider is the provider's job.

## Agents with their own identity

MCP clients act with a token from your identity provider. To have each agent register its own key and be approved by your user, with limits and its own off switch, add [Agent Auth](agent-auth.md). It offers the same tools.

## Calls that change something

A tool that writes (an endpoint that isn't GET) must say who confirms the call:

| `Approval` | Meaning |
|---|---|
| `ToolApproval.Client` | Offered over MCP and marked destructive. The client asks its user. **Osfx can't enforce that it does**, so offer only what you accept being called. Also offered over [Agent Auth](agent-auth.md), where your user approves it first |
| `ToolApproval.User` | Your own app's user confirms. Not offered over MCP or Agent Auth |

## Retries

An [`[Idempotent]`](results-and-errors.md#safe-retries-idempotency-keys) endpoint gets an `idempotency_key` input. The agent sends a new value for each intended change and the same value to retry, and a repeat is answered from the first call. With `Required = true` the input is required.

## Test a tool

`CallTool` calls it as an agent acting for a caller would, with no MCP client. The result carries the endpoint's status and body:

```csharp
var result = await app.CallTool("delete_project", new { id }, tenant: "acme", (ClaimTypes.NameIdentifier, userId));
Assert.Equal(404, result.Status);
```

## Limits

- Middleware you add with `app.Use(...)` doesn't run for a tool call. Put a rule that must apply in an [endpoint filter](endpoints.md#minimal-api-features).
- A tool can't have a rate limit policy, a request timeout or `RequireHost`, because a call would skip it: the app says so when tools are first listed. Write a separate tool-only class for that operation.
- A tool-only class has no route, so it can't use `[TenantFromRoute]`. An endpoint's tool can: the tenant is then one of its inputs, and its `tenant` policy is checked at the call, so the tool is listed to every signed-in caller. The general per-caller rate limit counts each call.
- A tool takes no file, form, header or `Secret<T>` (OSFX033).
- The whole answer goes to the model, so one over 100,000 bytes (`Osfx:Tools:MaxResultBytes`) is refused as `result_too_large`. A change that succeeded still answers with its status, saying the answer was left out, so the agent doesn't make it again. Return a [page](domain-and-data.md).
