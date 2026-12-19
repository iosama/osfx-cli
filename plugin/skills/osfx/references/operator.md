# Operator (for whoever runs a multi-tenant service)

Docs: https://osfx.dev/docs/guide/operator

Needs tenancy. Add with `osfx add operator` (not `osfx new --with`: the audit table needs its own migration, which `add` makes; run `osfx make:migration` if it says so).

- Who: `Osfx:Operator:Emails` (a list) or the identity role `operator`. No tenant role grants it. The policy is `operator` (`OsfxOperator.Policy`). Two-factor (`amr` = `mfa`) is required outside Development and Testing, and a listed email counts only when verified (`email_verified` = `true`; Osfx Identity adds it once confirmed).
- Endpoints (`app.MapOsfxOperator<AppDb>()`, after `MapOsfxTenancy`): `GET /operator/tenants?search=`, `POST /operator/tenants/{id}/suspend|resume` (optional `{ reason }`), `GET /operator/audit?tenantId=`. They are tenant-free: a stale `X-Tenant` header is harmless.
- Every operator write adds an `OperatorAuditEntry` in the same save; the log is append-only (an EF interceptor throws on update or delete). Add a new operator action by writing the entry with the change, never separately.
- Support access: `POST /operator/tenants/{id}/support` ({ reason, minutes? }) sets a signed cookie; the tenant resolver then lets the operator into that one tenant as `SupportRole` (default: the tenancy manager role), even suspended. Every changing request is audited as `support.request`. `ITenantSupportAccess` (in Osfx.Tenancy) is the hook; the tenants' web app shows a banner.
- Console: with a `web/` folder, `osfx add operator` writes `operator/` (its own React app) and an `operator-gateway` in the AppHost; `osfx client` and `osfx check` cover both apps. Pages live in `operator/src/pages`.
- Users: `MapOsfxOperatorUsers<AppDb, AppUser>()` (`GET /operator/users?search=`, `POST .../lock|unlock|reset-password`; audited; can't lock yourself). Usage: `GET /operator/tenants/{id}/usage`, plus `builder.AddOperatorUsage<AppDb>("name", (db, ct) => ...)` for your own counts. Jobs: `GET /operator/jobs`.
- `add operator` also maps `MapOsfxDeadLetters("operator", "/operator/dead-letters")` and `MapOsfxWebhooksAdmin<AppDb>("operator", "/operator/webhooks")` when messaging/webhooks are present. Anything that acts for an operator writes through `IOperatorAudit` (Osfx.Core), never its own table.
