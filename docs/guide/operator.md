# Operator

For whoever runs a multi-tenant service, not its customers. The operator sees every tenant, suspends and resumes them, and leaves a trail of what they did. It needs [tenancy](tenancy.md).

```bash
osfx add operator        # the package, three lines in Program.cs, a migration for the audit table, and, if the app has a web/ folder, the console
```

`osfx new` doesn't take it: the audit table isn't in a new app's ready-made first migration, so it comes afterwards (the add command makes the migration).

## Who is an operator

Someone you name on the server, in one of two ways:

- `Osfx:Operator:Emails`, a list in configuration (`["ana@example.com"]`, or `Osfx__Operator__Emails__0` in the environment), or
- the identity role `operator`, which you give with the identity APIs, never from a tenant.

**A listed email must be verified** outside Development and Testing (the `email_verified` claim is `true`), so registering an operator's address does not make someone an operator. Osfx Identity adds the claim once the address is confirmed: by the confirmation link, a provider sign-in or a password reset. With no `ConfirmEmailUrl`, use forgot password once, then sign in again. If someone else registered the address first, delete that account instead: a passkey they added would survive the reset. An identity provider of your own has to send the claim. `RequireVerifiedEmail = false` turns the check off.

No tenant role grants it, and a tenant's owner is not an operator. The check is a policy named `operator` (`OsfxOperator.Policy`) on every endpoint below.

**Two-factor is required** outside Development and Testing: the sign-in must have used a second factor (`amr` is `mfa`), so a stolen password alone doesn't open every tenant. Turn it off with `RequireTwoFactor = false` in `AddOsfxOperator`, and don't.

## Endpoints

| What | Path |
|---|---|
| Tenants, with member counts, `?search=` (name or slug), paged | `GET /operator/tenants` |
| Suspend, with an optional `{ "reason": "..." }` | `POST /operator/tenants/{id}/suspend` |
| Resume | `POST /operator/tenants/{id}/resume` |
| The audit log, newest first, paged, `?tenantId=` | `GET /operator/audit` |
| A tenant's usage: members, open invitations, and your own counts | `GET /operator/tenants/{id}/usage` |
| Scheduled jobs and when each last ran (needs `AddOsfxScheduling`) | `GET /operator/jobs` |
| Users across tenants, `?search=` (email), paged, with how many tenants each is in | `GET /operator/users` |
| Lock (until unlocked, and it ends their sessions), unlock, each with an optional `{ "reason" }` | `POST /operator/users/{id}/lock`, `.../unlock` |
| Mail a password reset code (you never see it) | `POST /operator/users/{id}/reset-password` |

The user routes come from `app.MapOsfxOperatorUsers<AppDb, AppUser>()` (`osfx add operator` writes it when the app has identity). You can't lock your own account. Lock, unlock and reset are in the audit log (`user.lock`, `user.unlock`, `user.reset-password`).

They name no tenant, so a stale `X-Tenant` header does no harm. **Suspending takes effect on the very next request**: every member of that tenant gets `403 tenant_forbidden`, jobs skip it, and nothing is deleted. Resuming gives it all back.

### Usage counts of your own

```csharp
builder.AddOperatorUsage<AppDb>("notes", (db, ct) => db.Notes.LongCountAsync(ct));
```

The delegate runs once per request with that tenant in scope, so a tenant-owned set is already filtered to it. Keep them cheap (counts, not scans).

### Dead letters and webhooks

When the app has messaging or webhooks, `osfx add operator` also maps `/operator/dead-letters` (list, summary, replay, discard) and `/operator/webhooks` (every owner's endpoints, `?disabled=true`, `POST /{id}/enable`) behind the `operator` policy. Replaying, discarding and enabling are written to the audit log (`deadletters.replay`, `deadletters.discard`, `webhook.enable`). Signing secrets are never returned. Mapping them yourself: `MapOsfxDeadLetters("operator", prefix)` and `MapOsfxWebhooksAdmin<AppDb>("operator", prefix)`.

## The audit log

Every operator write adds one row to `OsfxOperatorAudit`: when, which operator (id and email), what (`tenant.suspend`), which tenant, and the reason given. The change and its row are saved together, so one can't happen without the other. The log is **append-only**: changing or deleting a row throws, whatever code asks (an EF interceptor; for the database itself, also revoke `UPDATE` and `DELETE` on the table from the app's login).

```csharp
builder.AddOsfxOperator<AppDb>();     // Program.cs
app.MapOsfxOperator<AppDb>();         // after app.MapOsfxTenancy<AppDb>()
model.MapOsfxOperator();              // OnModelCreating, then osfx make:migration
```

## Support access

Sometimes an operator has to see what a customer sees. A **support session** lets them into one tenant, for a stated reason and a limited time, without being a member.

| What | Path |
|---|---|
| Start (needs a `reason` of 5 characters or more; `minutes` up to the maximum) | `POST /operator/tenants/{id}/support` |
| The current session (`active: false` when none) | `GET /operator/support` |
| End it | `DELETE /operator/support` |

- The session is a signed cookie (`osfx_support`). Inside it, requests naming that tenant are treated as an **admin** of it (`SupportRole`; the tenancy manager role by default), so support can help but can't hand over or delete the tenant. Other tenants stay closed.
- It works for a **suspended** tenant too, which is when it is most needed.
- It lasts 30 minutes unless asked for less, and never more than 2 hours (`SupportSession`, `SupportSessionMax`). The caller must still be an operator on every request, so removing someone from the list ends their sessions at once. Someone else's cookie, or a forged one, opens nothing.
- **Audited:** `support.start` (with the reason and the end time), a `support.request` row for **every request that changes something** (`POST /tenant/invitations`; reads aren't logged), and `support.end`.
- The tenants' app shows a banner on every page of a session, with an **End session** button.
- If the operator console and the tenants' app are on different hosts, set `Osfx:Operator:SupportCookieDomain` to the domain they share, so the tenants' app sees the cookie.

## The operator console

In an app made with `osfx new --frontend react --with tenancy`, `osfx add operator` also writes **`operator/`**, a second React app, and gives the AppHost a second gateway (`operator-gateway`), so it has an address of its own that the tenants' app can't reach. It uses the same component library as `web/`. Then `osfx client` (it generates the client for both apps) and `aspire run`.

- **Tenants:** search, a page at a time, **Suspend** / **Resume** and **Support**, each asking for a reason that goes to the audit log. Support opens the tenants' app inside the session.
- **Usage:** per tenant, members, open invitations and the counts you registered.
- **Users:** search by email, **Lock** / **Unlock** (with a reason) and **Reset password**.
- **Operations:** scheduled jobs and their last run; dead letters with Replay and Discard; webhook endpoints that are off, with Enable. A part the app doesn't have (no messaging, no webhooks) is left out.
- **Audit log:** newest first, paged.
- Signed in as someone who isn't an operator, it says so. While running locally the AppHost lists `operator@example.com` as an operator (register that address once); in production name the operators in `Osfx:Operator:Emails`.
- `osfx check` checks both apps; `pnpm e2e` (in `operator/`) runs its browser tests against `aspire run`: suspend and resume, the audit log, and a support session that opens the tenants' app.
