# Tenancy

One app, many customers, kept apart. A **tenant** is a customer organisation (a company, a team, a workspace). A person can belong to several, with a **role** in each, and joins by **invitation**.

Osfx keeps tenants apart with a **tenant column** in shared tables. Every query on a tenant's data is filtered by the current tenant, and every insert is stamped with it. It is logical isolation: cheap to run and migrate, but the filter is what protects you, so it is built in and tested. If a customer needs their own database, see [what this doesn't do](#what-this-doesnt-do-yet).

## Set it up

`osfx add tenancy` does all of this for an existing app (or `osfx new Shop --with tenancy`): the package, the three lines in `Program.cs`, `model.MapOsfxTenancy()` and the migration. It is not in the defaults. By hand:

```csharp
builder.AddOsfxTenancy<AppDb>(options =>
{
    options.AcceptUrl = "https://app.example.com/accept?token={token}";
    options.SendInvitation = async (invitation, services, ct) =>
        await services.GetRequiredService<IMailer>().SendAsync(
            new Email(invitation.Email, $"Join {invitation.TenantName}", $"Accept your invitation: {invitation.Link}"), ct);
});

var app = builder.Build();
app.UseOsfx();
app.UseOsfxTenancy();   // after sign-in is known, before the endpoints
app.MapOsfxTenancy<AppDb>();
```

In the model, add the three tables with `model.MapOsfxTenancy()`, switch the context on with `UseOsfxEntities()` (you already have this), then add a migration.

Outside Development and Testing you must set `SendInvitation`: without it an invitation is only logged, and there Osfx refuses to start without a way to deliver it.

## Mark what belongs to a tenant

```csharp
public sealed class Project : ITenanted
{
    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public Guid TenantId { get; private set; }     // stamped for you
    public string Name { get; set; } = "";
}
```

- Queries see only the current tenant's rows. With no tenant, they see nothing.
- An insert gets the current tenant. With no tenant, saving throws: a place that forgot to set one fails, it doesn't leak.
- A row can't be moved to another tenant.
- Make unique indexes include `TenantId`, so two tenants can both have a project called "site".
- `ExecuteUpdate` and `ExecuteDelete` go through the same filter.

Without a request (a message handler, a job, a seeder), say which tenant you are working for:

```csharp
using (TenantScope.Use(tenantId))
    await db.SaveChangesAsync();
```

An admin tool that must look across tenants asks for it by name: `IgnoreQueryFilters([OsfxEntities.TenantFilter])`.

Writes are held to the tenant too: every `UPDATE` and `DELETE` of a tenant row also matches its `TenantId`. So load a row before you change or remove it. An object you build from an id alone matches nothing, and saving it is `409 concurrency_conflict`.

In an app made with `osfx new --with tenancy`, the sample notes are already tenant-owned (`Note : IOwned, ITenanted`, endpoints behind `[Access("tenant")]`), so you have a working example to copy and its tests show how to call a tenant endpoint. `osfx add tenancy` to an existing app leaves your tables alone. (In a modular monolith the sample stays per user.)

## Choosing the tenant

A request names its tenant one of two ways. Either way, **membership is checked on every request**, so a cookie or header proves nothing by itself.

| How | For |
|---|---|
| `POST /tenants/{id}/activate` sets a cookie | Browsers |
| An `X-Tenant` header, by id or slug | Tokens, scripts, tests |

A header naming a tenant the caller doesn't belong to is `403 tenant_forbidden`. The routes that manage tenants (`/tenants`, `/invitations`) ignore the header, so a stale one can't lock anyone out of fixing it. A stale cookie is ignored, and the endpoint answers as if no tenant was chosen.

In an endpoint, protect it with the `tenant` policy (any member), or `tenant:admin` (that role or above, one policy per role):

```csharp
[Endpoint("DELETE", "/projects/{id}")]
[Access("tenant:admin")]
public static partial class DeleteProject { ... }
```

To read the tenant or role, take `ITenantContext` (`Id`, `Slug`, `Role`, `HasRole("admin")`).

## API keys and service tokens

For keys your customers make and revoke themselves, use the [API keys battery](api-keys.md). The below is for a machine identity of your own, such as a service token.

A key acts for one tenant but is no member of it. Authenticate it with your own scheme, giving the principal a name identifier of its own, then say what it may do:

```csharp
internal sealed class ApiKeyTenant(AppDb db) : ITenantPrincipal
{
    public async Task<TenantGrant?> GrantAsync(HttpContext http, CancellationToken ct)
    {
        if (http.User.FindFirst("api_key") is not { Value: var id })
            return null;   // not a key: membership applies as usual
        var key = await db.ApiKeys.SingleAsync(k => k.Id == Guid.Parse(id), ct);
        return new TenantGrant(key.TenantId, "member");
    }
}

builder.Services.AddScoped<ITenantPrincipal, ApiKeyTenant>();
```

`[Access("tenant")]`, role policies, data filtering and idempotency then work as for a member. The key needs no `X-Tenant` header, and naming another tenant is `403 tenant_forbidden`. So is a suspended or deleted tenant, and every route where people manage their own tenants (`/tenants`, `/invitations`). Give the lowest role that does the job: a manager role can invite people.

If your key table is `ITenanted`, look the key up with `.IgnoreQueryFilters([OsfxEntities.TenantFilter])`: no tenant is chosen yet.

## Pages for people who aren't members

A shop's menu, a public booking page: the caller doesn't belong to the tenant, so the header and cookie don't apply. Let the route name it:

```csharp
[Endpoint("GET", "/shops/{shop}/menu")]
[Access(Access.Anyone)]          // who may call, as always
[TenantFromRoute("shop")]        // which tenant: its id or slug
public static class ShowMenu { /* queries see this shop's rows; inserts get its id */ }
```

An unknown, deleted or suspended tenant is a `404` (`tenant_not_found`). With `[Access("tenant")]` or a role, only members of the named tenant get in. **Every caller the endpoint allows sees what it reads in that tenant**, so return only what is meant for them, and keep a customer's own rows `IOwned` and read through `.OwnedBy(user)`.

OSFX025 looks only inside endpoint classes. A query moved into a helper class isn't checked.

## Roles

Roles are a list, most powerful first. The default is `owner`, `admin`, `member`; change it with `options.Roles`.

- The **first** role does everything, including deleting the tenant, and a tenant always keeps at least one (`409 last_owner`). To hand over, make the other person an owner first, then leave.
- `options.ManagerRole` (default: the second role) and above can invite, remove and change roles.
- Nobody can hand out, change or remove a role at or above their own, unless they hold the first one.

## Members and invitations

| | Who | Route |
|---|---|---|
| Create a tenant (you become owner) | Anyone signed in | `POST /tenants` |
| My tenants | Anyone signed in | `GET /tenants` |
| The roles, and which one manages | Anyone signed in | `GET /tenants/roles` |
| Delete a tenant | Owner | `DELETE /tenants/{id}` |
| List members (a page: `?page=&pageSize=`) | Any member | `GET /tenant/members` |
| Change a role | Manager and above | `PUT /tenant/members/{userId}` |
| Remove a member | Manager and above | `DELETE /tenant/members/{userId}` |
| Leave | Any member | `POST /tenant/leave` |
| Invite | Manager and above | `POST /tenant/invitations` |
| List (a page at a time) or cancel invitations | Manager and above | `GET`, `DELETE /tenant/invitations[/{id}]` |
| Invitations sent to me | Anyone signed in | `GET /invitations` |
| Accept or reject | The invited email | `POST /invitations/accept`, `/reject` |

An invitation is for **one email**, used **once**, and expires (default 7 days). The link carries a random token that is stored only as a hash. Accepting needs the token **and** a signed-in account with the invited email. Set [`ConfirmEmailUrl`](authentication.md) so that an account has to prove its address: without it, whoever holds a leaked link can register the invited address, if it has no account yet, and accept. Inviting someone who already belongs, or already has an open invitation, is refused (`409`).

Limits, all in `OsfxTenancyOptions`: tenants per person (10), members per tenant (500), open invitations per tenant (100).

Deleting a tenant hides it and ends everyone's access; its data stays until you purge it.

## Test it

Sign in with `AddOsfxTestAuth`, send `X-Tenant`, and check that a second tenant sees nothing.

## Messages

A message carries the tenant it was published for, and its handler runs for that tenant: new rows get it, queries see only it, and cascaded messages carry it on. Nothing to write. A message published outside any tenant (a job, a startup task) carries none; its handler then sees no tenant rows and can't save one.

```csharp
[WolverineHandler]
public static class RecordActivity
{
    public static void Handle(ProjectCreated message, AppDb db, TimeProvider clock) =>
        db.Activities.Add(new Activity { Text = "...", At = clock.GetUtcNow().UtcDateTime }); // stamped with the sender's tenant
}
```

## Jobs

A job has no request, so no tenant. Write it for one tenant and let Osfx run it for each active tenant, in a scope of its own:

```csharp
public sealed class ProjectDigest(AppDb db, TimeProvider clock) : ITenantJob
{
    public async Task RunAsync(CancellationToken ct) { /* this tenant's rows only */ }
}

builder.Services.AddScheduledTenantJob<ProjectDigest>("0 7 * * *");        // once across instances, like AddScheduledJob
builder.Services.AddRecurringTenantJob<ProjectDigest>(TimeSpan.FromMinutes(5)); // on every instance, like AddRecurringJob
```

In a test, `await app.RunJob<TenantJobRunner<ProjectDigest>>()` runs it for every active tenant.

One tenant failing is logged and doesn't stop the others; the run then fails as a whole. Tenants run one after the other. Deleted tenants are skipped. A plain `IJob` still runs for no tenant, so it sees no tenant rows: use `TenantScope.Use` inside it, or `ITenantDirectory.ActiveAsync` to list tenants.

## Cache

Cached tenant data needs the tenant in its key, or one tenant is served another's. Use the tenant-aware call; it also runs the factory for the tenant, which a plain `GetOrCreateAsync` can't (HybridCache runs the factory outside the request, where a tenant-filtered query would find nothing and cache that):

```csharp
await cache.GetOrCreateForTenantAsync("projects", async ct => await db.Projects.ToArrayAsync(ct), tags: ["projects"]);
await cache.RemoveByTagAsync(TenantScope.Tag("projects"), ct);   // after a write: only this tenant's entry goes
```

A plain `GetOrCreateAsync` whose factory queries tenant rows doesn't build (OSFX026), because the factory would see no tenant. OSFX022 also refuses a value that reads the user or tenant under a key without them.

## Files

Give each tenant its own folder: `files.SaveAsync(TenantScope.Folder("logos"), ...)` saves under `tenants/{id}/logos`. Store the returned key on a tenant row, so reading it back goes through the tenant filter. Never take a key from the request.

## Live events

`BroadcastChannel.ForTenant("projects")` is a channel for everyone in the current tenant. It reads the tenant from the request or message, not from anything a caller sends, so an endpoint with a tenant policy can only listen to its own tenant's events.

## Webhooks

A webhook endpoint belongs to an "owner" id. For a tenant's webhooks, use the tenant id as the owner: `outbox.SendWebhookAsync(TenantScope.Required.ToString(), "project.created", data)`, and register URLs with the tenant id as the owner too.

## When a user deletes their account

Osfx registers an `IAccountDeletionHandler` for you (see [delete account](authentication.md#delete-account)). It refuses while the user is the only owner of a tenant that has other members (`409 account_not_deletable`: make someone else an owner, or delete the tenant). Otherwise it removes the user from every tenant, and a tenant left with nobody is deleted like `DELETE /tenants/{id}`.

## Suspending a tenant

You, the operator, can lock a tenant out without deleting anything (unpaid, abuse, an incident). [`osfx add operator`](operator.md) maps the endpoints for this; to write your own instead:

```csharp
app.MapPost("/admin/tenants/{id}/suspend", async (Guid id, ITenantAdmin tenants) => await tenants.SuspendAsync(id) ? Results.NoContent() : Results.NotFound())
   .RequireAuthorization("admin");   // a policy only you pass
```

`ITenantAdmin` also has `ResumeAsync` and `ListAsync` (every tenant, with member counts). A suspended tenant's members get `403` at once, `POST /tenants/{id}/activate` answers `tenant_suspended`, `GET /tenants` marks it `suspended: true`, and per-tenant jobs skip it. Everything is kept; resuming gives it all back.

## What this doesn't do yet

- **A separate database or schema per tenant.** The tenant column is logical isolation. If a customer needs their own database, that is a different design (a connection per tenant, migrations per tenant), and nothing here prevents adding it later.
- Webhook endpoints are tied to a tenant through their owner id, not a foreign key.
- Roles are fixed per app, not edited at runtime; no teams inside a tenant.
- No way to act across tenants other than `IgnoreQueryFilters`.
- Users are identified by their id. A member list shows the email they had when they joined.
