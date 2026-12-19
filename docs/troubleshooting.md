# Troubleshooting

<!-- description: Symptoms and fixes for building, starting and calling an Osfx app: database, messages, sign-in, tenancy, agents and Aspire. -->

Build errors starting `OSFX` say their own fix; the [rule list](reference/analyzers.md) has them all.

## Database and messages

### 500 after changing the model on SQLite

A request answers 500 after you add an entity, a property or a feature with tables (`osfx add agent-auth`, `agents`, `jobs`...). The log says `no such table` or `no such column`.

The local SQLite database is created once and never altered. Stop the app and delete it. This deletes your local data:

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
```

Then start the app again. With Postgres, add a migration instead (`osfx make:migration <Name>`). `relation does not exist` means a migration is missing.

### Delayed messages never run on SQLite

Messages published with a delay never run when the app runs on SQLite under a culture whose calendar is not Gregorian, such as `ar-SA`, `en-SA` or `fa-IR`. Releases after 0.6.21-preview switch the calendar to Gregorian for you when `AddOsfxMessaging<Db>("db")` picks SQLite. On older releases, or when you choose the store yourself, run the app under a culture with the Gregorian calendar (the invariant culture, or `en-US`). See [messaging](guide/messaging.md#sqlite-and-non-gregorian-cultures).

## Building

| Symptom | Cause and fix |
|---|---|
| `osfx new` app can't restore `Osfx` packages (`NU1101` or 401) | A released version is on NuGet.org: check that your NuGet sources include it (`dotnet nuget list source`). Installing it as a .NET tool needs `--prerelease`. A `-daily` version is on the private feed: refresh that login |
| Changed Osfx, but the app still behaves the same | NuGet cached the old package of the same version. Delete `osfx*` from your global packages folder (`dotnet nuget locals global-packages --list`) |
| `'Routes' does not contain a definition for ...` | The endpoint lacks `[Access]` or has the wrong shape, so it isn't mapped; fix the `OSFX` error first |
| `NU1008` in a file-based `apphost.cs` | With central package management, `#:package` lines take no version |

## Starting

| Message | Fix |
|---|---|
| `Password reset, email confirmation and email change need mail: register an IEmailSender<...>` | Register a sender, or set `PasswordReset = false` and leave `ConfirmEmailUrl` and `ChangeEmailUrl` unset. [How](guide/authentication.md#password-reset-and-mail) |
| `Osfx:Identity:Providers:...:ClientId must be set` | Complete the provider's settings |
| `Osfx:Auth:Authority is set, so Osfx:Auth:Audience must be set too` | Set the audience |
| `... has no outbox tables` | Add `model.MapOsfxMessaging()` in `OnModelCreating` |
| `no such table` / `relation does not exist` | [Database](#500-after-changing-the-model-on-sqlite) |
| `Invitations need delivering: set SendInvitation in AddOsfxTenancy` | Set `SendInvitation`; outside Development and Testing it is required. [Tenancy](guide/tenancy.md) |

## Requests

| Symptom | Likely cause |
|---|---|
| `401` on a route that should be `404` | Anonymous callers aren't told which routes exist |
| `401` with a token | Wrong audience or issuer; the `WWW-Authenticate` header says which. Keycloak needs an audience mapper |
| Signed in, but `[Access("Policy")]` gives `403` | Roles apply from the next sign-in; with a provider, set `Osfx:Auth:RoleClaim` |
| `403 cross_site_request` from your front end | Add its origin to `Osfx:Cors:Origins` |
| The browser blocks the call | Same: the origin isn't listed |
| `404` for your own row in a test | The test client's user id differs from the row's `OwnerId` |
| Passkey rejected | `PasskeyDomain` doesn't match the page's domain, or its origin isn't in `Osfx:Cors:Origins` |
| The provider rejects the redirect URI | Register `https://<your API>/auth/signin/<name>`; behind a proxy, configure forwarded headers |
| `429` in a load test | [Rate limits](guide/security.md#rate-limits) |
| Everyone shares one rate limit in production | Configure forwarded headers for your proxy |
| Signed out after a deploy, or at random with several instances | Share the data protection keys |
| A webhook endpoint is disabled: "The signing secret can no longer be read" | The data protection keys changed. [Keep the keys](guide/webhooks.md#keep-the-keys); the owner registers the endpoint again |

## Tenancy, API keys and the web app

| Symptom | Likely cause |
|---|---|
| `403 tenant_forbidden` | Not a member of the tenant, or the role is too low. [Tenancy](guide/tenancy.md) |
| An invitation never arrives in development | Until `SendInvitation` is set, invitations are only logged |
| `422 unknown_scope` when making an API key | No mapped endpoint has `[ApiKey]` with that scope. [API keys](guide/api-keys.md) |
| `/agents/approve` in the React app shows nothing to approve | Add [Agent Auth](guide/agent-auth.md) to the API: `osfx add agent-auth` |

## Agents and MCP

| Symptom | Likely cause |
|---|---|
| `401` from `/mcp` when signed in to the app | MCP takes a token from an external identity provider, not your app's cookie. [Tools](guide/tools.md) |
| An MCP user doesn't see what they made in the browser | The provider's users are not your app's users |
| A tool is missing over MCP or Agent Auth | Its approval is `ToolApproval.User`, or the caller fails its `[Access]` |
| Keycloak: `Offline tokens not allowed for the user or client` | Give the user the realm's `default-roles-<realm>` role |
| `503` from Agent Auth | Set `Osfx:AgentAuth:ApprovalUrl`, and in production `Issuer` |
| `403 agent_passkey_required` | Approving a change takes a passkey: set `Osfx:Identity:PasskeyDomain` and have the user add one |
| `503 ai_unavailable` | No [model](guide/ai.md#where-the-model-runs) is configured. Under `aspire run`, install the `foundry` command |

## Aspire

| Symptom | Fix |
|---|---|
| Under `aspire run` the service lacks its connection string, or behaves as in Production | Configure everything [before `AddEFMigrations`](guide/aspire.md#order-around-migrations); we saw it go missing once when it came after |
| `Container runtime 'docker' could not be found` | Start Docker or OrbStack; check that `docker version` answers |
| Postgres rejects the password after recreating the app | An old data volume holds another password. Remove that volume if its data can go |
| Browser or `curl` rejects the certificate | `dotnet dev-certs https --trust`. On Linux, trust support is partial; see [Microsoft's guide](https://learn.microsoft.com/aspnet/core/security/enforcing-ssl) |
| `Failed to determine the https port for redirect` | The app has no HTTPS address; expected behind a TLS-ending proxy. Run with the `https` launch profile locally |
| Signed in over `http://` outside Development, but the next call is `401` | The cookie is `Secure`; use `https://` |
| Port 5000 in use on macOS | AirPlay holds it. Osfx apps use 7080 and 5080 |
