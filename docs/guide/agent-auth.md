# Agent Auth

<!-- description: Let each agent register its own key, have your user approve what it may do, and disconnect it at any time. -->

Let an agent outside your app call your tools as one of your users, with a key of its own and only what the user approved. You add the battery, write or reuse an approval page, limit arguments, and disconnect agents.

With [Agent Auth](https://agentauthprotocol.com), an agent has its own key and identity. It asks your app for the [tools](tools.md) it needs, your user approves them on your page, and every call is the user’s call, never beyond what they approved. You need no identity provider: your app’s [accounts](authentication.md) are enough.

Agent Auth is a draft (1.0-draft), so this battery may change with it.

| Use | When |
|---|---|
| Agent Auth | Your app has its own accounts, or each agent needs its own approval, limits and off switch |
| [MCP](tools.md#serve-them-over-mcp) | The client is an MCP client and your users are in an external identity provider |
| [Agents in your app](agents-in-app.md) | The agent is yours and runs on your server |

**You need** an app made with `osfx new Shop` (it includes identity) and at least one [tool](tools.md).

## 1. Add it

Add the battery, then migrate.

```bash
osfx add agent-auth
```

That adds the package, the migration and these lines:

```csharp
builder.AddOsfxAgentAuth<AppUser, AppDb>();   // before builder.Build()
// ...
app.UseOsfxModules();                         // maps /agent-auth and the approval endpoints
// and in AppDb.OnModelCreating
model.MapOsfxAgentAuth();
```

If you already ran the app on SQLite, stop it and delete the local database, which has no tables for this yet: `rm -f src/Shop/shop.db src/Shop/shop.db-*`.

## 2. Say where users approve

An app made with [`--frontend react`](frontend.md) already has the approval page (`/agents/approve`) and the list of connected agents. The gateway sends agents to the API, and `osfx add agent-auth` tells the AppHost where the page is.

With an API-only app or your own front end, set the page and turn on passkeys. For local work, `src/Shop/appsettings.Development.json`:

```json
{
  "Osfx": {
    "Identity": { "PasskeyDomain": "localhost" },
    "AgentAuth": { "ApprovalUrl": "https://localhost:7080/agents/approve.html" }
  }
}
```

Merge these keys into the file if it exists. In production, set your real address and also `Issuer`:

```json
{
  "Osfx": {
    "AgentAuth": { "ApprovalUrl": "https://app.example.com/agents/approve", "Issuer": "https://app.example.com" },
    "Identity": { "PasskeyDomain": "app.example.com" }
  }
}
```

`Issuer` is the https address agents use. In Development it is taken from the request; in production Agent Auth answers 503 without it. `/.well-known/agent-configuration` and `/agent-auth/*` must reach the API there.

Tests run as `Testing`, not Development, so give `TestApp` the settings too:

```csharp
protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings["Osfx:Identity:PasskeyDomain"] = "localhost";
    settings["Osfx:AgentAuth:ApprovalUrl"] = "http://localhost/agents/approve.html";
}
```

## 3. Write the approval page

Skip this with the React web app. Otherwise you write two screens: the approval page, and somewhere for the user to [add a passkey](authentication.md#passkeys).

The agent shows its user a link to your `ApprovalUrl` with `?code=XXXX-XXXX`. The user signs in, sees what is asked, and approves with their passkey. The page below does that, adds a passkey, and lists connected agents. It hasn’t been tried in a browser.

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

The calls that matter for your own page are these:

```js
const code = new URLSearchParams(location.search).get("code");
const asked = await (await fetch(`/agent-approvals/${encodeURIComponent(code)}`)).json();
// { agentName, hostName, reason, newHost, requiresPasskey, expiresInSeconds, tenant,
//   capabilities: [{ name, description, changesData, allowed, constraints }] }

// When the user presses Approve:
const options = await (await fetch("/agent-approvals/passkey-options", { method: "POST" })).json();
const passkey = await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options) });
const approve = asked.capabilities.filter(c => c.allowed).map(c => c.name);
await fetch(`/agent-approvals/${encodeURIComponent(code)}`, {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ approve, passkey: passkey.toJSON() }),
});
// Or refuse: fetch(`/agent-approvals/${encodeURIComponent(code)}`, { method: "DELETE" })
```

The server side of these calls is tested with a software passkey; try your page in a real browser before you rely on it. What is left out of `approve` is denied.

Anything that changes data takes a passkey, because an agent that drives the user’s browser can type a password but can’t touch their fingerprint reader. Reads alone also accept `password` (and `twoFactorCode`). A code lasts five minutes. If the page is on another origin than the API, add `credentials: "include"` to each `fetch` and list the origin in `Osfx:Cors:Origins`.

**Someone else can start this.** Anyone can register an agent and send your user the link. So show `agentName`, `hostName`, `reason` and every capability with its limits. Say clearly when `newHost` is true. Tell the user to approve only what they started themselves a moment ago, and never approve without a click. The names are the agent’s own words: show them as text, not HTML.

**Never let the page be framed**: a click on it grants access. If the API serves it from `wwwroot/`, add this to `Program.cs`, before `app.UseOsfx()`:

```csharp
app.UseStaticFiles(new StaticFileOptions
{
    OnPrepareResponse = file => file.Context.Response.Headers.ContentSecurityPolicy = "default-src 'self'; frame-ancestors 'none'",
});
```

With `default-src 'self'`, keep the script in its own `.js` file.

## 4. Check it worked

Ask the app for its discovery document.

```bash
dotnet run --project src/Shop
curl https://localhost:7080/.well-known/agent-configuration
```

It answers with the app’s Agent Auth description. A test for the page and its header:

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

## What happens

An agent registers, gets approved and then calls your tools.

1. The agent reads `/.well-known/agent-configuration`, registers with a token that carries its key, and shows the user a link to your page.
2. The user approves or denies.
3. The agent calls `POST /agent-auth/capability/execute` with a fresh signed token each time. A token works once.
4. The user disconnects it, or its machine revokes it (`POST /agent-auth/agent/revoke`).

The agent’s token does not open your own routes: on `GET /notes` or `/connected-agents` it gets 401.

## What an agent may ask for

Your `[Tool]` endpoints that MCP would offer: those that only read, and those with `Approval = ToolApproval.Client`. A tool with `Approval = ToolApproval.User` is never offered. An agent gets nothing its user’s `[Access]` doesn’t allow, and each call checks again. With [tenancy](tenancy.md), an agent acts only in the tenant the user was in when they approved it. A tool that takes the tenant from its route is refused any other with `tenant_forbidden`.

## Limits on arguments

An agent may propose limits, and the app enforces them on every call. The user sees them and approves:

```json
{ "name": "create_note", "constraints": { "title": { "in": ["Standup", "Retro"] } } }
```

The operators are `max`, `min`, `in`, `not_in` and an exact value, on the tool’s top-level inputs; on a list they judge every item. A call that breaks one, or leaves the limited argument out, is refused as `constraint_violated`. Use the schema’s own spelling of a name (`PageSize`, not `pageSize`).

`in` names what may pass and is the stronger limit. `not_in` sees through letter case and the usual spellings of ids and times, but your endpoint may read other text as the same thing.

Optional numbers such as `int?` are limited like required ones. A `null`, or a number sent as text, is refused.

## Connected agents

Give users a list and an off switch. The React web app shows them on the Account page.

| Request | Does |
|---|---|
| `GET /connected-agents` | The user’s active agents and what each may do |
| `DELETE /connected-agents/{id}` | Disconnects one agent |
| `DELETE /connected-agents/hosts/{id}` | Disconnects a machine and every agent on it, if its key may be stolen |

An agent also ends on its own: after 60 idle minutes or 24 hours it expires, and comes back with nothing until the user approves again. After 30 days it is revoked. A new password or other change to how the user signs in revokes their agents, and deleting the account deletes them.

## In your code

An agent’s call arrives as the user, with one extra claim that names the agent. Use it to keep something for people only:

```csharp
if (user.HasClaim(c => c.Type == OsfxAgentAuth.AgentClaim))
    return Problem.Forbidden("people_only", "Do this yourself, in the app.");
```

## Common errors

These are the answers an agent may get.

| Answer | Cause |
|---|---|
| `400 invalid_capabilities` | The agent asked for a tool that doesn’t exist or isn’t offered (`ToolApproval.User`) |
| `403 host_pending` | Called before the user approved |
| `403 capability_not_granted` | This tool wasn’t approved. The agent can request it, which asks the user again |
| `403 agent_passkey_required` | Password used to approve something that changes data |
| `403 agent_proof_failed` | The passkey or password wasn’t accepted |
| `404` on the approval page | The code was used or is older than five minutes, or the user may not answer it |
| `403 agent_expired` / `agent_revoked` | Idle too long, or disconnected |
| `403 constraint_violated` | An argument is outside the approved limit |
| `401 invalid_jwt` | The token was reused or isn’t valid |
| `503` | No `ApprovalUrl`, or in production no `Issuer` |
| `500`, log says `no such table` | The SQLite file is older than the battery. Delete `src/Shop/shop.db` and `src/Shop/shop.db-*` |

## Settings

These keys configure the battery.

| Key | Default | What |
|---|---|---|
| `Osfx:AgentAuth:Issuer` | the request, in Development and Testing only | The app’s public address |
| `Osfx:AgentAuth:ApprovalUrl` | none | Your approval page. Without it no agent can register |
| `Osfx:AgentAuth:ListCapabilitiesPublicly` | `false` | Lists every capability’s name and description to anyone |
| `Osfx:AgentAuth:SessionMinutes` | `60` | Idle time before an agent expires |
| `Osfx:AgentAuth:MaxHours` | `24` | Longest an agent stays active before it has to come back |
| `Osfx:AgentAuth:AbsoluteDays` | `30` | When an agent is revoked for good |

## What is not here

The battery leaves these parts of the protocol out.

- Agents with no user behind them (`autonomous` mode).
- Keys by URL (`jwks_uri`): the app would have to fetch whatever address a stranger names.
- Approval without a person, push approval (CIBA) and enrollment tokens.

These weren’t tried: Agent Auth in an app that also has `Osfx:Auth:Authority` set, tools with tenancy, and deployment.

It was tried with the protocol’s own JavaScript client, `@auth/agent` 0.6.2. Everything worked except that client’s agent key rotation: it signs the request with the agent’s key, where the specification asks for the host’s.
