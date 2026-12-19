# Let an AI agent use your app

<!-- description: Offer endpoints to AI agents as tools, connect them with Agent Auth or MCP, limit what they may do, and test it. -->

Goal: an agent outside your app lists and creates notes as a user, and can never delete them.

## Choose how the agent signs in

| Your users are | Use |
|---|---|
| Accounts in your app (what `osfx new` gives you) | **Agent Auth** |
| In an external identity provider | **MCP** |

**MCP cannot sign in your app's own accounts.** `/mcp` refuses cookies and your app issues no tokens. The provider's users are not your app's users, even with the same email.

## Before you start

- The .NET 11 SDK and `osfx`.
- For MCP only: Docker, to run a local Keycloak.

```bash
osfx new Shop && cd Shop
osfx add mcp agent-auth
```

## 1. Make endpoints into tools

```bash
osfx make:feature Notes/DeleteNote --tool --project src/Shop
```

A tool that writes must say who confirms it:

| `Approval` | Outside agents |
|---|---|
| `ToolApproval.Client` | Offered. Over Agent Auth your user approves it first. Over MCP the client is asked to confirm, and Osfx cannot enforce that |
| `ToolApproval.User` | Not offered |

Add one attribute to `src/Shop/Features/Notes/ListNotes.cs` and `CreateNote.cs`. The rest of each file stays.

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

Replace `src/Shop/Features/Notes/DeleteNote.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

// ToolApproval.User: only your own app may confirm it, so no outside agent is offered this tool.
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

Replace its test, `tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs`:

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

## 2. Test the tools

`CallTool` calls a tool as an agent acting for a user would. `tests/Shop.Tests/Features/Agents/ToolTests.cs`:

```csharp
using System.Security.Claims;

namespace Shop.Tests.Features.Agents;

/// <summary>The tools themselves, called as a caller would, with no protocol in between.</summary>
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

Always pass a user claim. `CallTool` with no claims is not anonymous.

## 3. Agent Auth

The agent has its own key. It asks for tools, your user approves on your page, and every call runs as that user. Agent Auth is a draft protocol, so this may change.

It was proven by in-memory tests only. It has not been run against a running app with a published agent client, and the approval page below has not been tried in a browser.

### Settings

`src/Shop/appsettings.Development.json`:

```json
{
  "Osfx": {
    "Identity": { "PasskeyDomain": "localhost" },
    "AgentAuth": { "ApprovalUrl": "https://localhost:7080/agents/approve.html" }
  }
}
```

Tests run as `Testing`, so give `TestApp` the settings too. In `tests/Shop.Tests/TestApp.cs` the generated `ConfigureSettings` has one statement and no braces. Replace the whole member with this block body:

```csharp
protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    // What appsettings.Development.json sets for `dotnet run`: tests run as "Testing".
    settings["Osfx:Identity:PasskeyDomain"] = "localhost";
    settings["Osfx:AgentAuth:ApprovalUrl"] = "http://localhost/agents/approve.html";
}
```

In production set your real https address, and also `Osfx:AgentAuth:Issuer`.

### The approval page

An app made with `--frontend react` already has one. An API-only app writes it.

Serve it so it can never be framed: a click on it grants access. In `src/Shop/Program.cs`, before `app.UseOsfx()`:

```csharp
// The agent approval page in wwwroot/. It must never be framed: a click on it grants access.
app.UseStaticFiles(new StaticFileOptions
{
    OnPrepareResponse = file => file.Context.Response.Headers.ContentSecurityPolicy = "default-src 'self'; frame-ancestors 'none'",
});
```

`src/Shop/wwwroot/agents/approve.html`:

```html
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Approve an agent</title>
<main>
  <h1>Approve an agent</h1>
  <p id="message" role="status"></p>

  <form id="sign-in" hidden>
    <label>Email <input name="email" type="email" autocomplete="username" required></label>
    <label>Password <input name="password" type="password" autocomplete="current-password" required></label>
    <button>Sign in</button>
  </form>

  <section id="account" hidden>
    <button id="add-passkey">Add a passkey</button>

    <div id="request" hidden>
      <p><strong id="who"></strong> asks to act as you. Its words: "<span id="reason"></span>"</p>
      <p id="new-host" hidden><strong>You have never approved anything from this machine.</strong></p>
      <p>Approve only what you started yourself, just now.</p>
      <ul id="capabilities"></ul>
      <button id="approve">Approve with passkey</button>
      <button id="deny">Deny</button>
    </div>

    <h2>Connected agents</h2>
    <ul id="agents"></ul>
  </section>
</main>
<script src="approve.js" type="module"></script>
</html>
```

`src/Shop/wwwroot/agents/approve.js`:

```js
const $ = (id) => document.getElementById(id);
const code = new URLSearchParams(location.search).get("code");
let asked;

const send = (method, url, body) => fetch(url, {
  method,
  headers: body ? { "Content-Type": "application/json" } : {},
  body: body ? JSON.stringify(body) : undefined,
});

const say = (text) => { $("message").textContent = text; };

async function fail(response) {
  const problem = await response.json().catch(() => ({}));
  say(problem.detail ?? problem.title ?? `Failed (${response.status}).`);
}

// textContent only: the agent chose these words.
function item(text) {
  const li = document.createElement("li");
  li.textContent = text;
  return li;
}

async function show() {
  const me = await fetch("/auth/me");
  $("sign-in").hidden = me.ok;
  $("account").hidden = !me.ok;
  if (!me.ok) return;

  $("request").hidden = true;
  if (code) {
    const found = await fetch(`/agent-approvals/${encodeURIComponent(code)}`);
    if (found.ok) {
      asked = await found.json();
      $("who").textContent = `${asked.agentName} on ${asked.hostName ?? "an unnamed machine"}`;
      $("reason").textContent = asked.reason ?? "";
      $("new-host").hidden = !asked.newHost;
      $("capabilities").replaceChildren(...asked.capabilities.map((c) => item(
        `${c.name}: ${c.description} (${c.changesData ? "changes data" : "reads only"})` +
        (c.constraints ? ` Limits: ${JSON.stringify(c.constraints)}` : "") +
        (c.allowed ? "" : " Not allowed: you may not do this yourself."))));
      $("request").hidden = false;
    } else {
      say("This code was answered already, or is out of date.");
    }
  }

  const agents = await (await fetch("/connected-agents")).json();
  $("agents").replaceChildren(...agents.map((a) => {
    const li = item(`${a.name} on ${a.hostName ?? "an unnamed machine"}: ${a.capabilities.join(", ")} `);
    const button = document.createElement("button");
    button.textContent = "Disconnect";
    button.onclick = async () => {
      const response = await send("DELETE", `/connected-agents/${a.id}`);
      if (!response.ok) return fail(response);
      say("Disconnected.");
      await show();
    };
    li.append(button);
    return li;
  }));
}

$("sign-in").onsubmit = async (event) => {
  event.preventDefault();
  const response = await send("POST", "/auth/login", Object.fromEntries(new FormData(event.target)));
  if (!response.ok) return fail(response);
  say("");
  await show();
};

$("add-passkey").onclick = async () => {
  const options = await (await send("POST", "/auth/passkeys/options")).json();
  const created = await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(options) });
  const response = await send("POST", "/auth/passkeys", { credential: created.toJSON(), name: "My passkey" });
  if (!response.ok) return fail(response);
  say("Passkey added.");
};

$("approve").onclick = async () => {
  const options = await (await send("POST", "/agent-approvals/passkey-options")).json();
  const passkey = await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options) });
  const approve = asked.capabilities.filter((c) => c.allowed).map((c) => c.name);
  const response = await send("POST", `/agent-approvals/${encodeURIComponent(code)}`, { approve, passkey: passkey.toJSON() });
  if (!response.ok) return fail(response);
  say("Approved.");
  await show();
};

$("deny").onclick = async () => {
  const response = await send("DELETE", `/agent-approvals/${encodeURIComponent(code)}`);
  if (!response.ok) return fail(response);
  say("Denied.");
  await show();
};

await show();
```

Test that it is served and cannot be framed. `tests/Shop.Tests/Features/Agents/ApprovalPageTests.cs`:

```csharp
using System.Net;

namespace Shop.Tests.Features.Agents;

public class ApprovalPageTests(TestApp app) : IClassFixture<TestApp>
{
    [Fact]
    public async Task The_approval_page_is_served_and_cannot_be_framed()
    {
        var page = await app.CreateClient().GetAsync("/agents/approve.html");

        Assert.Equal(HttpStatusCode.OK, page.StatusCode);
        Assert.Contains("frame-ancestors 'none'", page.Headers.GetValues("Content-Security-Policy").Single());
    }
}
```

### What the agent does

1. Reads `/.well-known/agent-configuration`, registers with its key, and shows the user a link to your page.
2. The user approves. Anything that changes data needs a passkey.
3. Calls `POST /agent-auth/capability/execute` with a fresh signed token each time.
4. The user disconnects it (`DELETE /connected-agents/{id}`), or its machine revokes it.

### Limits on arguments

An agent may propose limits, and the user approves them:

```json
{ "name": "create_note", "constraints": { "title": { "in": ["Standup", "Retro"] } } }
```

A call outside the limit is refused with `403 constraint_violated`. Names use the schema's spelling (`PageSize`, not `pageSize`).

> **Optional numbers are not protected.** For an input like `int?`, `max` and `min` are refused at registration (`invalid_request`), and `not_in` can be bypassed: with `not_in: [100]`, the number `100` is refused but the text `"100"` is accepted. If a number must be limited, make it a required input (`int`), or enforce the limit in the endpoint.

## 4. MCP

`/mcp` takes `Authorization: Bearer <token>` from the provider in `Osfx:Auth:Authority`, for the audience in `Osfx:Auth:Audience`. A local Keycloak, saved as `keycloak/shop-realm.json` (these passwords are for your machine only):

```json
{
  "realm": "shop",
  "enabled": true,
  "clients": [
    {
      "clientId": "shop-mcp",
      "enabled": true,
      "publicClient": true,
      "standardFlowEnabled": true,
      "redirectUris": ["http://localhost:8765/callback"],
      "attributes": { "pkce.code.challenge.method": "S256" },
      "protocolMappers": [
        {
          "name": "shop-api audience",
          "protocol": "openid-connect",
          "protocolMapper": "oidc-audience-mapper",
          "config": { "included.custom.audience": "shop-api", "access.token.claim": "true" }
        }
      ]
    }
  ],
  "users": [
    {
      "username": "ana",
      "enabled": true,
      "email": "ana@example.com",
      "emailVerified": true,
      "firstName": "Ana",
      "lastName": "Example",
      "realmRoles": ["default-roles-shop"],
      "credentials": [{ "type": "password", "value": "ana-local-password", "temporary": false }]
    }
  ]
}
```

```bash
docker run -d --name shop-keycloak -p 8180:8080 \
  -e KC_BOOTSTRAP_ADMIN_USERNAME=admin -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin \
  -v "$PWD/keycloak:/opt/keycloak/data/import:ro" quay.io/keycloak/keycloak:26.8 start-dev --import-realm

rm -f src/Shop/shop.db src/Shop/shop.db-*
Osfx__Auth__Authority=http://localhost:8180/realms/shop \
Osfx__Auth__Audience=shop-api \
Osfx__Auth__AllowHttpAuthority=true \
dotnet run --project src/Shop
```

`AllowHttpAuthority` is for this local Keycloak only. In another terminal:

```bash
curl -i -X POST https://localhost:7080/mcp -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
# 401

curl https://localhost:7080/.well-known/oauth-protected-resource/mcp
# {"resource":"https://localhost:7080/mcp","authorization_servers":["http://localhost:8180/realms/shop"],"bearer_methods_supported":["header"]}
```

Give your MCP client the URL `https://localhost:7080/mcp`, the client id `shop-mcp` and the redirect address, as its documentation describes. The sign-in (authorization code with PKCE, `tools/list`, `tools/call`) was run with the official C# MCP client 2.4.1 against this Keycloak. Claude Code, other desktop or editor clients, a static token and other providers have not been tried.

To test MCP without a provider, see [Tools](../guide/tools.md#test-mcp-without-a-provider).

## Check it worked

```bash
osfx check
osfx map --project src/Shop      # marks every tool and its approval
```

With `dotnet run`, `curl https://localhost:7080/.well-known/agent-configuration` answers with the app's Agent Auth description.

## Common errors

| What you see | Why |
|---|---|
| `401` from `/mcp` | No token, or a wrong audience, issuer, key or lifetime. A cookie is refused |
| `Unknown tool 'delete_note'.` | Its approval is `User`, so it is not offered |
| Keycloak: `Offline tokens not allowed` | The user lacks the `default-roles-shop` role |
| `400 invalid_capabilities` | The agent asked for a tool that is not offered |
| `403 host_pending`, `capability_not_granted` | Not approved yet, or not that tool |
| `403 agent_passkey_required` | A password was used to approve something that changes data |
| `500 no such table` | Delete `src/Shop/shop.db` and `src/Shop/shop.db-*`, and start again |

## Limits

- Over MCP, `ToolApproval.Client` relies on the client asking. Offer only what you accept being called.
- Query inputs keep their C# spelling in the tool schema (`Page`, `PageSize`). Body inputs are camelCase.
- Not tried: Agent Auth in an app that also has `Osfx:Auth:Authority` set, tools with tenancy, deployment.

## Next

- [Tools](../guide/tools.md), [Agent Auth](../guide/agent-auth.md), [agents in your app](../guide/agents-in-app.md)
