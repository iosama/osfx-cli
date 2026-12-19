# Tools for AI agents

Docs: https://osfx.dev/docs/guide/tools, https://osfx.dev/docs/guide/agent-auth, https://osfx.dev/docs/use-cases/agent-access

## A tool

`osfx make:feature Notes/DeleteNote --tool` (or `--tool-only`: a tool with no HTTP route).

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

- Same `[Access]`, ownership, tenant and validation rules as HTTP.
- Not GET: state `Approval` (OSFX031). `.User`: only your app's user confirms, so MCP and outside agents never see it. `.Client`: offered to them. `--tool` writes `.User`.
- `ReadOnly = true` on a tool-only class that changes nothing.
- No anonymous writes (OSFX032). No file, form, header or `Secret<T>` inputs (OSFX033). No tool on an endpoint with a rate limit policy or request timeout.
- Test with `app.CallTool` ([testing](testing.md)).

## MCP

`osfx add mcp` serves `/mcp`. Clients send `Authorization: Bearer <token>`; cookies are refused. The app issues no tokens: set `Osfx:Auth:Authority` and `Audience` to an identity provider. Its users are not the app's own accounts.

## Outside agents with their own keys (Agent Auth, a draft)

`osfx add agent-auth` (needs identity). Works with the app's own accounts.

- Set `Osfx:AgentAuth:ApprovalUrl`, `Osfx:Identity:PasskeyDomain`, and in production `Osfx:AgentAuth:Issuer`.
- Users need an approval page. A React web app has one (`/agents/approve`). Otherwise build it: `GET /agent-approvals/{code}`, then `POST` it with `{ approve, passkey }`. Show the agent's name, machine, reason, every capability and its limits; never approve without a click.
- A rule only a person may pass: check `user.HasClaim(c => c.Type == OsfxAgentAuth.AgentClaim)`.
- Don't write your own agent keys or endpoints.
