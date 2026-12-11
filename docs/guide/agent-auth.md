# Agent Auth

With [Agent Auth](https://agentauthprotocol.com), an agent has its own key and its own identity. It asks your app for the [tools](tools.md) it needs, your user approves them on your page, and every call is the user's call, never beyond what they approved. You need no identity provider: your app's [accounts](authentication.md) are enough, and the user can disconnect one agent without signing out anywhere.

Agent Auth is a draft (1.0-draft), so this battery may change with it.

| Use | When |
|---|---|
| [MCP](tools.md#serve-them-over-mcp) | The client is an MCP client and you have an identity provider |
| Agent Auth | Each agent needs its own approval, limits and off switch |
| [Agents in your app](agents-in-app.md) | The agent is yours and runs on your server |

```sh
osfx add agent-auth        # needs identity, which osfx new includes
```

That adds the package, the migration and these lines:

```csharp
builder.AddOsfxAgentAuth<AppUser, AppDb>();
// ...
app.MapOsfxAgentAuth();
// and in AppDb.OnModelCreating
model.MapOsfxAgentAuth();
```

In an app made with [`--frontend react`](frontend.md) that is all in development: the web app has the approval page and the list of connected agents, the gateway sends agents to the API, and `osfx add agent-auth` tells the AppHost where the page is. In production, or with your own front end, say where your users approve, and turn on passkeys:

```json
{
  "Osfx": {
    "AgentAuth": { "ApprovalUrl": "https://app.example.com/agents/approve", "Issuer": "https://app.example.com" },
    "Identity": { "PasskeyDomain": "app.example.com" }
  }
}
```

`Issuer` is the address agents use. In Development it is taken from the request; anywhere else Agent Auth answers 503 without it. It is an origin: `/.well-known/agent-configuration` and `/agent-auth/*` must reach the API there. The gateway that `osfx new --frontend react` makes sends both there.

## What an agent may ask for

The capabilities are your `[Tool]` endpoints that MCP would offer: those that only read, and those with `Approval = ToolApproval.Client`. A tool with `Approval = ToolApproval.User` is never offered. An agent gets nothing its user's `[Access]` doesn't allow, and each call checks again. With [tenancy](tenancy.md), an agent acts in the tenant the user was in when they approved it, and no other: a tool that [takes the tenant from its route](tenancy.md) is refused any other with `tenant_forbidden`.

An agent may propose limits on a capability, and the app enforces them on every call:

```json
{ "name": "create_invoice", "constraints": { "amount": { "max": 500 }, "currency": { "in": ["USD", "EUR"] } } }
```

The operators are `max`, `min`, `in`, `not_in` and an exact value, on the tool's top-level inputs; on a list they judge every item. A call that breaks one is refused as `constraint_violated`, and so is a limited argument not written as its type says (a number sent as text). `in` names what may pass and is the stronger limit: `not_in` sees through letter case and the usual spellings of ids and times, but your endpoint may read other text as the same thing.

## The approval page

The agent shows its user a link to your `ApprovalUrl`, with `?code=XXXX-XXXX`. The page is part of your front end: the user signs in, sees what is asked, and says yes with their [passkey](authentication.md#passkeys). The React web app has it at `/agents/approve` (`web/src/pages/agents/approve.tsx`). To write your own:

```js
const code = new URLSearchParams(location.search).get("code");
const asked = await (await fetch(`/agent-approvals/${code}`)).json();
// { agentName, hostName, reason, newHost, requiresPasskey, expiresInSeconds, tenant,
//   capabilities: [{ name, description, changesData, allowed, constraints }] }

// When the user presses Approve:
const options = await (await fetch("/agent-approvals/passkey-options", { method: "POST" })).json();
const passkey = await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options) });
await fetch(`/agent-approvals/${code}`, {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ approve: ["list_invoices", "create_invoice"], passkey: passkey.toJSON() }),
});
// Or refuse: fetch(`/agent-approvals/${code}`, { method: "DELETE" })
```

What is left out of `approve` is denied. Anything that changes data takes a passkey, because an agent that drives the user's browser can type a password but can't touch their fingerprint reader. Reads alone also accept `password` (and `twoFactorCode`). A code lasts five minutes.

**Someone else can start this.** Anyone can register an agent and send your user the link. So show `agentName`, `hostName`, `reason` and every capability with its limits, say clearly when `newHost` is true, tell the user to approve only what they just started themselves, and never approve without a click. The names are the agent's own words: show them as text, not HTML.

## Connected agents

Give users a list and an off switch. The React web app shows them on the Account page.

| Request | Does |
|---|---|
| `GET /connected-agents` | The user's active agents and what each may do |
| `DELETE /connected-agents/{id}` | Disconnects one agent |
| `DELETE /connected-agents/hosts/{id}` | Disconnects a machine and every agent on it, if its key may be stolen |

An agent also ends on its own: after 60 idle minutes or 24 hours it expires, and comes back with nothing until the user approves again. After 30 days it is revoked. A new password or other change to how the user signs in revokes their agents, and deleting the account deletes them.

## In your code

An agent's call arrives as the user, with one extra claim that names the agent. Use it to keep something for people only:

```csharp
if (user.HasClaim(c => c.Type == OsfxAgentAuth.AgentClaim))
    return Problem.Forbidden("people_only", "Do this yourself, in the app.");
```

## Settings

| Key | Default | What |
|---|---|---|
| `Osfx:AgentAuth:Issuer` | the request, in Development only | The app's public address |
| `Osfx:AgentAuth:ApprovalUrl` | none | Your approval page. Without it no agent can register |
| `Osfx:AgentAuth:ListCapabilitiesPublicly` | `false` | Lists every capability's name and description to anyone |
| `Osfx:AgentAuth:SessionMinutes` | `60` | Idle time before an agent expires |
| `Osfx:AgentAuth:MaxHours` | `24` | Longest an agent stays active before it has to come back |
| `Osfx:AgentAuth:AbsoluteDays` | `30` | When an agent is revoked for good |

## What is not here

- Agents with no user behind them (`autonomous` mode).
- Keys by URL (`jwks_uri`): the app would have to fetch whatever address a stranger names.
- Approval without a person, push approval (CIBA) and enrollment tokens.

It was tried with the protocol's own JavaScript client, `@auth/agent` 0.6.2. Everything worked except that client's agent key rotation: it signs the request with the agent's key, where the specification asks for the host's.
