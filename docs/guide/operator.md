# Operator

<!-- description: Run a multi-tenant service: name your operators, suspend and resume tenants, read the audit log, and help a customer with a support session. -->

Name the people who run your multi-tenant service, suspend and resume tenants, read the audit log, and help a customer in a support session. You add the battery, name operators, verify them in production, and test it.

The operator is not a customer. The operator sees every tenant, suspends and resumes them, and leaves a trail of what they did.

## Before you start

You need tenancy first.

- An app with [tenancy](tenancy.md). The test below uses the `Project` endpoints from that page.
- [Mail](mail.md) (`osfx add mail`), to verify an operator’s email and to send password resets.

## 1. Add the battery

Add the package and map the operator routes.

```bash
osfx add operator
```

It adds the package, the lines in `Program.cs`, a migration for the audit table, and, if the app has a `web/` folder, the [console](#the-operator-console). `osfx new` doesn’t take it: add it afterwards.

The core lines are:

```csharp
builder.AddOsfxOperator<AppDb>();     // Program.cs
app.MapOsfxOperator<AppDb>();         // after app.MapOsfxTenancy<AppDb>()
model.MapOsfxOperator();              // OnModelCreating
```

## 2. Name the operators

Someone you name on the server, in one of two ways:

- `Osfx:Operator:Emails`, a list in configuration (`["ana@example.com"]`, or `Osfx__Operator__Emails__0` in the environment), or
- the identity role `operator`, which you give with the identity APIs, never from a tenant.

No tenant role grants it, and a tenant’s owner is not an operator. The check is a policy named `operator` (`OsfxOperator.Policy`) on every endpoint below.

**A listed email must be verified** outside Development and Testing (the `email_verified` claim is `true`), so registering an operator’s address does not make someone an operator.

Osfx Identity adds the claim once the address is confirmed: by the confirmation link, a provider sign-in or a password reset. With no `ConfirmEmailUrl`, use forgot password once, then sign in again. If someone else registered the address first, delete that account instead: a passkey they added would survive the reset. An identity provider of your own has to send the claim. `RequireVerifiedEmail = false` turns the check off.

Follow [operators in production](#operators-in-production) to verify a listed address.

**Two-factor is required** outside Development and Testing: the sign-in must have used a second factor (`amr` is `mfa`), as a password followed by a two-factor code does. So a stolen password alone doesn’t open every tenant. Turn it off with `RequireTwoFactor = false` in `AddOsfxOperator`, and don’t.

### Operators in production

List your operators in `Osfx:Operator:Emails`. Outside Development and Testing, releases after 0.6.21-preview count a listed email only when it’s **verified**, and the sign-in needs two factors. With no `ConfirmEmailUrl`, verify it once:

1. Register the address in the app.
2. Select **Forgot your password?** The mail holds a code.
3. Enter the code and a new password.
4. Sign in again.

The console has no forgot-password link, so use the app. If someone else registered the address first, delete that account instead of resetting it. These steps weren’t run end to end.

## 3. Call it

Register the listed address in your app, then call with its cookie. In Development, no verification or second factor is asked.

SQLite does not apply the new migration to an existing database, so delete it first.

```sh
rm -f src/Shop/shop.db src/Shop/shop.db-*
Osfx__Operator__Emails__0=operator@example.com dotnet run --project src/Shop
```

```sh
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c op -H "$H" $B/auth/register -d '{"email":"operator@example.com","password":"a long enough password"}'
curl --http1.1 -b op $B/operator/tenants
```

The second call lists every tenant. Use the address your app printed.

## 4. Test it

In `tests/Shop.Tests/TestApp.cs`, add to `ConfigureSettings`:

```csharp
settings["Osfx:Operator:Emails:0"] = "operator@example.com";
```

The operator suspends and resumes, and both are logged. `tests/Shop.Tests/Features/Projects/OperatorTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Projects;

public class OperatorTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Tenant(Guid Id, string Slug, bool Suspended);

    [Fact]
    public async Task Suspend_resume_and_audit()
    {
        var owner = app.ClientAs((ClaimTypes.NameIdentifier, "ana"), (ClaimTypes.Email, "ana@example.com"));
        var created = await owner.PostAsJsonAsync(OsfxTenancyRoutes.Tenants, new { name = "Acme", slug = "acme" });
        var id = (await created.Content.ReadFromJsonAsync<Tenant>())!.Id;
        owner.DefaultRequestHeaders.Add(OsfxTenancy.Header, "acme");

        // Named in Osfx:Operator:Emails (see TestApp).
        var operatorClient = app.ClientAs(
            (ClaimTypes.NameIdentifier, "op"), (ClaimTypes.Email, "operator@example.com"), ("email_verified", "true"));
        string Route(string template) => template.Replace("{id}", id.ToString());

        // Owning a tenant does not make you an operator.
        Assert.Equal(HttpStatusCode.Forbidden, (await owner.GetAsync(OsfxOperatorRoutes.Tenants)).StatusCode);
        Assert.Equal(HttpStatusCode.Forbidden,
            (await owner.PostAsJsonAsync(Route(OsfxOperatorRoutes.Suspend), new { reason = "no" })).StatusCode);

        var suspended = await operatorClient.PostAsJsonAsync(Route(OsfxOperatorRoutes.Suspend), new { reason = "unpaid invoice" });
        Assert.Equal(HttpStatusCode.NoContent, suspended.StatusCode);

        var refused = await owner.GetAsync(Routes.ListProjects());
        Assert.Equal(HttpStatusCode.Forbidden, refused.StatusCode);
        Assert.Contains("\"tenant_forbidden\"", await refused.Content.ReadAsStringAsync());
        Assert.True(Assert.Single((await owner.GetFromJsonAsync<Tenant[]>(OsfxTenancyRoutes.Tenants))!).Suspended);

        app.Clock.Advance(TimeSpan.FromMinutes(1)); // the test clock stands still; the log is ordered by time
        var resumed = await operatorClient.PostAsJsonAsync(Route(OsfxOperatorRoutes.Resume), new { reason = "paid" });
        Assert.Equal(HttpStatusCode.NoContent, resumed.StatusCode);
        Assert.Equal(HttpStatusCode.OK, (await owner.GetAsync(Routes.ListProjects())).StatusCode);

        var log = await operatorClient.GetFromJsonAsync<Paged<OperatorAuditResponse>>($"{OsfxOperatorRoutes.Audit}?tenantId={id}");
        Assert.Equal(
            [("tenant.resume", "paid"), ("tenant.suspend", "unpaid invoice")],
            log!.Items.Select(e => (e.Action, e.Detail!)));
        Assert.All(log.Items, e => Assert.Equal("operator@example.com", e.OperatorEmail));
    }
}
```

## Endpoints

The battery adds these operator routes.

| What | Path |
|---|---|
| Tenants, with member counts, `?search=` (name or slug), paged | `GET /operator/tenants` |
| Suspend, with an optional `{ "reason": "..." }` | `POST /operator/tenants/{id}/suspend` |
| Resume | `POST /operator/tenants/{id}/resume` |
| The audit log, newest first, paged, `?tenantId=` | `GET /operator/audit` |
| A tenant’s usage: members, open invitations, and your own counts | `GET /operator/tenants/{id}/usage` |
| Scheduled jobs and when each was last due (needs `AddOsfxScheduling`) | `GET /operator/jobs` |
| Users across tenants, `?search=` (email), paged, with how many tenants each is in | `GET /operator/users` |
| Lock (until unlocked, and it ends their sessions), unlock, each with an optional `{ "reason" }` | `POST /operator/users/{id}/lock`, `.../unlock` |
| Mail a password reset code (you never see it; needs mail) | `POST /operator/users/{id}/reset-password` |

The user routes come from `app.MapOsfxOperatorUsers<AppDb, AppUser>()` (`osfx add operator` writes it when the app has identity). You can’t lock your own account. Lock, unlock and reset are in the audit log (`user.lock`, `user.unlock`, `user.reset-password`).

These routes name no tenant, so a stale `X-Tenant` header does no harm. **Suspending takes effect on the next request**: members’ requests naming the tenant are refused, jobs skip it, and nothing is deleted. Resuming gives it all back. See [what suspension refuses](tenancy.md#suspending-a-tenant).

### Usage counts of your own

```csharp
builder.AddOperatorUsage<AppDb>("notes", (db, ct) => db.Notes.LongCountAsync(ct));
```

The delegate runs once per request with that tenant in scope, so a tenant-owned set is already filtered to it. Keep them cheap (counts, not scans).

### Dead letters and webhooks

When the app has messaging or webhooks, `osfx add operator` also maps `/operator/dead-letters` (list, summary, replay, discard) and `/operator/webhooks` (every owner’s endpoints, `?disabled=true`, `POST /{id}/enable`) behind the `operator` policy. Replaying, discarding and enabling are written to the audit log (`deadletters.replay`, `deadletters.discard`, `webhook.enable`). Signing secrets are never returned. Mapping them yourself: `MapOsfxDeadLetters("operator", prefix)` and `MapOsfxWebhooksAdmin<AppDb>("operator", prefix)`.

## The audit log

Every operator write adds a row to `OsfxOperatorAudit`: when, which operator (id and email), what (`tenant.suspend`), which tenant, and the reason given. A suspend or resume is saved together with its row, so one can’t happen without the other. The log is **append-only**: an EF interceptor throws when any code changes or deletes a row. For the database itself, also revoke `UPDATE` and `DELETE` on the table from the app’s login.

## Support access

Sometimes an operator has to see what a customer sees. A **support session** lets them into one tenant, for a stated reason and a limited time, without being a member.

| What | Path |
|---|---|
| Start (needs a `reason` of 5 characters or more; `minutes` up to the maximum) | `POST /operator/tenants/{id}/support` |
| The current session (`active: false` when none) | `GET /operator/support` |
| End it | `DELETE /operator/support` |

- The session is a signed cookie (`osfx_support`). Inside it, requests naming that tenant are treated as an **admin** of it (`SupportRole`; the tenancy manager role by default), so support can help but can’t hand over or delete the tenant. Other tenants stay closed.
- Requests still name the tenant (`X-Tenant` or the `osfx_tenant` cookie). `POST /tenants/{id}/activate` answers `404` to a non-member. A session has no effect on `[TenantFromRoute]` routes.
- It works for a **suspended** tenant too, which is when you need it.
- It lasts 30 minutes unless asked for less or more, and never more than 2 hours (`SupportSession`, `SupportSessionMax`). The caller must still be an operator on every request, so removing someone from the list ends their sessions at once. Someone else’s cookie, or a forged one, opens nothing.
- **Audited:** `support.start` (with the reason and the end time), a `support.request` row for **every request that changes something** (`POST /tenant/invitations`; reads aren’t logged), and `support.end`.
- The tenants’ app shows a banner on every page of a session, with an **End session** button.
- If the operator console and the tenants’ app are on different hosts, set `Osfx:Operator:SupportCookieDomain` to the domain they share, so the tenants’ app sees the cookie.
- With more than one instance, share the Data Protection keys ([keep the keys](webhooks.md#keep-the-keys)), or a cookie signed by one is rejected by another.

## The operator console

Create the app, add the operator, and generate both clients:

```bash
osfx new Shop --frontend react --with tenancy,mail && cd Shop
osfx client          # generates the web app's API client
osfx add operator    # the operator console, in operator/
osfx client          # now also generates the console's client
osfx check
```

Under `aspire run`, open the console at `https://localhost:9557` for an app named `Shop`. Register `operator@example.com` in the app once, then sign in there.

In an app made with `osfx new --frontend react --with tenancy`, `osfx add operator` also writes **`operator/`**, a second React app. It gives the AppHost a second gateway (`operator-gateway`), so the console has an address of its own that the tenants’ app can’t reach. It uses the same component library as `web/`. Then `osfx client` (it generates the client for both apps) and `aspire run`.

- **Tenants:** search, a page at a time, **Suspend** / **Resume** and **Support**, each asking for a reason that goes to the audit log. Support opens the tenants’ app inside the session.
- **Usage:** per tenant, members, open invitations and the counts you registered.
- **Users:** search by email, **Lock** / **Unlock** (with a reason) and **Reset password**.
- **Operations:** scheduled jobs and their last run; dead letters with Replay and Discard; webhook endpoints that are off, with Enable. A part the app doesn’t have (no messaging, no webhooks) is left out.
- **Audit log:** newest first, paged.
- Signed in as someone who isn’t an operator, it says so. While running locally the AppHost lists `operator@example.com` as an operator (register that address once, in the tenants’ app); in production name the operators in `Osfx:Operator:Emails`.
- `osfx check` checks both apps; `pnpm e2e` (in `operator/`) runs its browser tests against `aspire run`: suspend and resume, the audit log, and a support session that opens the tenants’ app.

## Common errors

These are the answers you may see.

| What you see | Why |
|---|---|
| `403` on `/operator/...` outside Development | The email is not verified, or the sign-in had no second factor |
| `403` although the email is listed | A different address is signed in, or you have not signed in again since confirming it |
| `409 cannot_lock_yourself` | You tried to lock your own account |

## Limits

Know these before you rely on the battery.

- One level of operator: everyone listed can do everything here.
- No operator screens without `web/`; the endpoints work without them.
