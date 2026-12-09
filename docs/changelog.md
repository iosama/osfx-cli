# Changelog

Osfx is a preview, so the API can change between versions. The [GitHub releases](https://github.com/iosama/osfx-cli/releases) are the full record. This page lists them, with the notes that were written. A NuGet.org version is never replaced: a bad release is unlisted and a newer one follows.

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
