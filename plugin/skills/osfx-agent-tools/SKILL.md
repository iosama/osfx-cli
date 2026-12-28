---
name: osfx-agent-tools
description: Let AI agents call an Osfx app's endpoints as tools ([Tool], approval, app.CallTool). Use when adding or changing a tool, deciding who approves it, or fixing OSFX031, OSFX032 or OSFX033. Serving tools is in the osfx-mcp, osfx-agents and osfx-agent-auth skills.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI.
metadata:
  version: "0.8-preview"
---

# Tools for AI agents

A tool is an endpoint marked `[Tool]`: `osfx make:feature Notes/DeleteNote --tool` (or `--tool-only`: a tool with no HTTP route).

```csharp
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

## Rules

- Same `[Access]`, ownership, tenant and validation rules as HTTP.
- Not GET: state `Approval` (OSFX031). `.User`: only your app's user confirms, so MCP and outside agents never see it. `.Client`: offered to them. `--tool` writes `.User`.
- `ReadOnly = true` on a tool-only class that changes nothing.
- No anonymous writes (OSFX032). No file, form, header or `Secret<T>` inputs (OSFX033). No tool on an endpoint with a rate limit policy or request timeout.
- Write the description for a model: what it does, to whose data.

## Test

`await app.CallTool("create_note", new { title = "x" }, tenant: null, (ClaimTypes.NameIdentifier, "ana"))`. Always pass claims; test anonymous over HTTP. Show that one user can't reach another's row.

## Serve them

| Who calls | Battery and skill |
|---|---|
| An agent inside your app | `osfx add agents` (`osfx-agents`) |
| An MCP client with your identity provider's token | `osfx add mcp` (`osfx-mcp`) |
| An outside agent with its own key | `osfx add agent-auth` (`osfx-agent-auth`) |
| Your own `IChatClient` or `AIAgent` | `OsfxTools.AsAIFunction` (`osfx-agents`) |

Docs: https://osfx.dev/docs/guide/tools
