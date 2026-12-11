# Changelog

Osfx is a preview, so the API can change between versions. The [GitHub releases](https://github.com/iosama/osfx-cli/releases) are the full record. This page lists them, with the notes that were written. A NuGet.org version is never replaced: a bad release is unlisted and a newer one follows.

## 0.6.21-preview (2026-12-11)

**Added**

- New web apps get `web/AGENTS.md` and agent skills for their components.
- New web apps ask before removing something, and cache each organisation's data apart.
- `osfx make:feature`, `make:handler` and `make:agent` warn when the folder has the same name as one of your types.
- `osfx add api-keys` lets a tenant's servers and scripts call the endpoints you mark `[ApiKey("scope")]`, with keys its managers make and revoke
- Receive webhooks with `osfx make:webhook`: a signed endpoint whose events are each handled once, through the messaging outbox.
- Web apps made with `osfx new --frontend react` have an approval page and a list of connected agents for Agent Auth.

**Changed**

- New web apps and operator consoles keep the same local address on every `aspire run`, and `pnpm e2e` finds it without `BASE_URL`.
- New web apps use shadcn/ui on UI SDK (beta), or on Base UI with `--ui base-ui`, in a sidebar layout with a setup checklist.
- Forms in new web apps show the API's message under the field it is about.

**Fixed**

- `osfx make:migration` now warns when the new migration can lose data.
- In new web apps and operator consoles, a page that can't load shows the error and a way to try again, not an empty list.
- `shadcn add` in a new web app now writes components into `web/src`.
- Cancelling an invitation or removing a passkey in a new web app no longer ignores a failure.
- In new web apps, signing in with another provider now returns to the page you were heading to.

## 0.6.9-preview (2026-12-10)

**Added**

- osfx add ai and the new Osfx.Ai package give an app IChatClient, with Foundry Local on your machine and Microsoft Foundry when deployed.
- in-app agents. osfx add agents and osfx make:agent give an app an AG-UI endpoint that uses your [Tool] endpoints as the signed-in user and asks before it changes anything.
- search by meaning (`osfx add search`, `ISearchIndex` over Qdrant) and daily token budgets per user and tenant for model calls.
- Agent Auth (preview of a draft protocol): `osfx add agent-auth` lets an agent register its own key and, once your user approves it, call your [Tool] endpoints as that user.

**Changed**

- `osfx add ai` runs `qwen2.5-0.5b` locally, a model of about 0.5 GB that can call tools.

**Fixed**

- the list of tools, over MCP too, no longer includes a tool whose role or inline authorization rule the user doesn't pass.
- `osfx add` works from the app's root folder without `--project`, as the `make:` commands do.
- a read tool marked `Approval = User` is no longer offered over MCP, a change whose answer is too large still reports success, a null `idempotency_key` or route value is no longer sent as the text "null", OSFX033 finds `Secret<T>` in a record declared outside the tool class, and the `make:feature --tool-only` test names the right tool.
- a tool's input schema gives each argument one type, so a required string no longer says it may be null and a number no longer says it may be a string.
- `osfx new --without webhooks` no longer drops messaging too.

## 0.5.22-preview (2026-12-10)

**Added**

- Mark an endpoint with [Tool] and the new Osfx.Mcp package lets AI agents call it under the same access, ownership and tenant rules.
- Build rules OSFX031 and OSFX032 refuse a writing tool that states no approval or lets anyone call it.
- A [Tool] class with no [Endpoint] gives AI agents an operation the HTTP API doesn't have, under the same access rules.
- osfx add mcp, make:feature --tool and --tool-only, tools marked in osfx map, and CallTool for testing them.
- Build rule OSFX033 refuses a tool that takes a file, form, header or secret.

**Fixed**

- New apps and the Osfx packages no longer pull Identity and cryptography packages with known vulnerabilities.
- An endpoint with [Access("tenant")] and [TenantFromRoute] let any signed-in user in, member or not. Upgrade if you use both.
- `osfx add --project` accepts a .csproj path, as its hint suggests, instead of crashing, and reports a path that doesn't exist.

## 0.5.17-preview (2026-12-10)

**Added**

- Production logs a startup warning when webhook secrets depend on data protection keys kept in the default place.

**Fixed**

- A webhook endpoint whose secret can no longer be decrypted, for example after the data protection keys changed, is now disabled with a reason and its owner is told, instead of every delivery failing.

## 0.5.16-preview (2026-12-09)

**Added**

- [EndpointFilter<T>] runs an ASP.NET Core endpoint filter on one endpoint, after validation.
- An endpoint can define Configure(RouteHandlerBuilder) to use any Minimal API builder feature, such as Accepts, WithOrder or WithMetadata.
- Two build rules, OSFX029 and OSFX030, check the Configure method.

**Fixed**

- An app that registers its own CORS policies can use [EnableCors] on Handle; it returned a 500 before.

## 0.5.11-preview (2026-12-08)

**Check when upgrading**

- Someone naming a tenant they don't belong to now gets `403 tenant_forbidden` on `tenant`-policy endpoints too (was `forbidden`).
- Idempotency keys are now per tenant. Stored ids changed for requests with a tenant, so a key used before the upgrade runs again if retried after it.

**Fixed**

- A user's idempotency key no longer replays one tenant's answer in another.
- A `[TenantFromRoute]` endpoint with a tenant policy answers `404 tenant_not_found` for an unknown tenant.
- `osfx add` and `osfx make:module` indent the lines they write.

**Added**

- `Problem.Forbidden(code, detail)`.
- `AddOsfxIdempotency<TDb>(o => o.Retention = ...)`.
- `ITenantPrincipal`: let API keys and service tokens act for one tenant.

## Earlier releases

No notes were written for these. The links show every change.

| Version | Date | Changes |
|---|---|---|
| 0.5.10-preview | 2026-12-08 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.9-preview...v0.5.10-preview) |
| 0.5.9-preview | 2026-12-08 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.8-preview...v0.5.9-preview) |
| 0.5.8-preview | 2026-12-07 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.7-preview...v0.5.8-preview) |
| 0.5.7-preview | 2026-12-07 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.6-preview...v0.5.7-preview) |

The first public version was 0.5.7-preview.
