# Changelog

Osfx is a preview, so the API can change between versions. The [GitHub releases](https://github.com/iosama/osfx-cli/releases) are the full record. This page lists them, with the notes that were written. A NuGet.org version is never replaced: a bad release is unlisted and a newer one follows.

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
