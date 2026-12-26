# Tenancy

<!-- description: Keep customer organisations apart in one app: roles, invitations, tenant-filtered data, and a test that proves the isolation. -->

Keep customer organisations apart in one app, so each one sees and changes only its own projects. You add tenancy, send invitations, mark tenant-owned data, set roles, and test the isolation.

A **tenant** is a customer organisation (a company, a team, a workspace). A person can belong to more than one, with a **role** in each, and joins by **invitation**. To suspend a customer as the person who runs the service, see [operator](operator.md).

## Set it up

Before you start, you need the `osfx` CLI ([Quickstart](../getting-started.md)). The web app also needs Node 22.18+ and pnpm, and running it needs the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.

### Add tenancy

**New app, with organisation pages:**

```sh
osfx new Shop --frontend react --with tenancy,mail && cd Shop
osfx client        # generates the web app's API client
```

This wires invitations to mail, writes the organisation pages in `web/`, and makes the sample notes tenant-owned. Under `aspire run`, invitations land in a local mail server. (`osfx new Shop --with tenancy` is the same without the web app.)

**Existing app:**

```sh
osfx add tenancy
```

It adds the package, the lines in `Program.cs`, `model.MapOsfxTenancy()` and the migration. It leaves your tables alone. It adds **no organisation pages** to a web app, and **no `SendInvitation`**: do the next step.

By hand, these are the lines:

```csharp
builder.AddOsfxTenancy<AppDb>();
// ...
app.UseOsfx();
app.UseOsfxTenancy();   // after sign-in is known, before the endpoints
// ...
app.MapOsfxTenancy<AppDb>();
```

In the model, add the tables with `model.MapOsfxTenancy()`, have `UseOsfxEntities()` on the context (a new app already does), then add a migration.

### Deliver invitations

Outside Development and Testing the app does not start without `SendInvitation`. In Development and Testing, an invitation without it is only logged.

With [mail](mail.md) (`osfx add mail`), in `Program.cs`:

```csharp
builder.AddOsfxTenancy<AppDb>(tenancy => tenancy.SendInvitation = (invitation, services, ct) =>
    services.GetRequiredService<IMailer>().SendAsync(
        new Email(invitation.Email, $"Join {invitation.TenantName}", $"Accept your invitation: {invitation.Link}"), ct));
```

`invitation.Link` is built from `Osfx:Tenancy:AcceptUrl` (or `options.AcceptUrl`), with `{token}` in it:

```
Osfx__Tenancy__AcceptUrl=https://app.example.com/accept?token={token}
```

The AppHost of an app made with `--frontend react --with tenancy` sets it. `dotnet run` does not, and without it `Link` is empty.

## Mark what belongs to a tenant

Add `src/Shop/Data/Project.cs`:

```csharp
namespace Shop.Data;

/// <summary>ITenanted: it belongs to one tenant. Osfx stamps TenantId on insert and filters every query by it.</summary>
public sealed class Project : ITenanted, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public Guid TenantId { get; private set; }
    public required string Name { get; set; }
    public DateTime CreatedAt { get; private set; }
    public DateTime UpdatedAt { get; private set; }
}
```

In `src/Shop/Data/AppDb.cs`, add the set:

```csharp
public DbSet<Project> Projects => Set<Project>();
```

Its rules go inside the `Project` class, so `AppDb` stays a list of sets. `Project.cs` then needs `using Microsoft.EntityFrameworkCore;` and `using Microsoft.EntityFrameworkCore.Metadata.Builders;`:

```csharp
internal sealed class Configuration : IEntityTypeConfiguration<Project>
{
    public void Configure(EntityTypeBuilder<Project> project)
    {
        project.Property(p => p.Name).HasMaxLength(100);
        project.HasIndex(p => new { p.TenantId, p.Name }).IsUnique(); // unique per tenant, not across tenants
    }
}
```

What `ITenanted` does:

- Queries see only the current tenant’s rows. With no tenant, they see nothing.
- An insert gets the current tenant. With no tenant, saving throws: a place that forgot to set one fails, it doesn’t leak.
- A row can’t be moved to another tenant.
- `ExecuteUpdate` and `ExecuteDelete` go through the same filter.

Writes are held to the tenant too: every `UPDATE` and `DELETE` of a tenant row also matches its `TenantId`. So load a row before you change or remove it. An object you build from an id alone matches nothing, and saving it is `409 concurrency_conflict`.

Without a request (a message handler, a job, a seeder), say which tenant you are working for:

```csharp
using (TenantScope.Use(tenantId))
    await db.SaveChangesAsync();
```

An admin tool that must look across tenants asks for it by name: `IgnoreQueryFilters([OsfxEntities.TenantFilter])`.

In an app made with `--with tenancy`, the sample notes are already tenant-owned (`Note : IOwned, ITenanted`), so you have an example to copy. In a modular monolith the sample stays per user.

## Add the endpoints

`[Access("tenant")]` lets any member in. `[Access("tenant:admin")]` needs that role or above (one policy per role).

`src/Shop/Features/Projects/ListProjects.cs`:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Projects;

[Endpoint("GET", "/projects")]
[Access("tenant")]
public static class ListProjects
{
    public sealed record Response(Guid Id, string Name, DateTime CreatedAt);

    // No Where(TenantId == ...): the tenant filter is already there.
    public static async Task<Ok<Paged<Response>>> Handle([AsParameters] PageQuery page, AppDb db, CancellationToken ct) =>
        TypedResults.Ok(await db.Projects
            .OrderBy(p => p.Name).ThenBy(p => p.Id)
            .ToPageAsync(page, p => new Response(p.Id, p.Name, p.CreatedAt), ct));
}
```

`src/Shop/Features/Projects/CreateProject.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Projects;

[Endpoint("POST", "/projects")]
[Access("tenant")] // any member of the tenant named by X-Tenant
public static class CreateProject
{
    public sealed record Input([Required, StringLength(100)] string Name);

    public static async Task<Results<Created<ListProjects.Response>, ProblemHttpResult>> Handle(
        Input input, AppDb db, CancellationToken ct)
    {
        var name = input.Name.Trim();
        // Sees this tenant's rows only, so another tenant's "Site" does not count.
        if (await db.Projects.AnyAsync(p => p.Name == name, ct))
            return Problem.Conflict("project_exists", "A project with this name already exists.");

        var project = new Project { Name = name }; // TenantId is stamped on save
        db.Projects.Add(project);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ListProjects(), new ListProjects.Response(project.Id, project.Name, project.CreatedAt));
    }
}
```

`src/Shop/Features/Projects/RenameProject.cs`. Load a tenant row before you change or remove it. **Never build one from an id and `Attach` or `Update` it:**

```csharp
using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Projects;

[Endpoint("PUT", "/projects/{id:guid}")]
[Access("tenant")]
public static class RenameProject
{
    public sealed record Input([Required, StringLength(100)] string Name);

    public static async Task<Results<NoContent, ProblemHttpResult>> Handle(Guid id, Input input, AppDb db, CancellationToken ct)
    {
        // Load the row, then change it. The query is tenant-filtered, so another tenant's id is not found.
        // Never build a row from an id alone and Attach or Update it.
        if (await db.Projects.FirstOrDefaultAsync(p => p.Id == id, ct) is not { } project)
            return Problem.NotFound("Project");

        var name = input.Name.Trim();
        if (await db.Projects.AnyAsync(p => p.Name == name && p.Id != id, ct))
            return Problem.Conflict("project_exists", "A project with this name already exists.");

        project.Name = name;
        await db.SaveChangesAsync(ct);
        return TypedResults.NoContent();
    }
}
```

`src/Shop/Features/Projects/DeleteProject.cs`:

```csharp
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Projects;

[Endpoint("DELETE", "/projects/{id:guid}")]
[Access("tenant:admin")] // admin or above; a member gets 403
public static class DeleteProject
{
    public static async Task<Results<NoContent, ProblemHttpResult>> Handle(Guid id, AppDb db, CancellationToken ct)
    {
        if (await db.Projects.FirstOrDefaultAsync(p => p.Id == id, ct) is not { } project)
            return Problem.NotFound("Project");

        db.Projects.Remove(project);
        await db.SaveChangesAsync(ct);
        return TypedResults.NoContent();
    }
}
```

Then make the migration:

```sh
osfx make:migration AddProjects
```

With a web app, run `osfx client` too. To read the tenant or role in an endpoint, take `ITenantContext` (`Id`, `Slug`, `Role`, `HasRole("admin")`).

## Test the isolation and invitations

Test that one tenant can’t reach another’s rows, and that an invitation admits only the invited email. In `tests/Shop.Tests/TestApp.cs`, the generated `ConfigureSettings` has one statement and no braces. Replace the whole member with this block body:

```csharp
protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings["Osfx:Tenancy:AcceptUrl"] = "https://localhost:8557/accept?token={token}"; // under Aspire, the AppHost sets it
    settings["Osfx:Operator:Emails:0"] = "operator@example.com";
}
```

Keep an isolation test like this for every tenant table. `tests/Shop.Tests/Features/Projects/TenantIsolationTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Projects;

/// <summary>One tenant must never see or change another's rows. Keep a test like this for every tenant table.</summary>
public class TenantIsolationTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Project(Guid Id, string Name);

    private async Task<HttpClient> OwnerOf(string slug)
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, $"owner-of-{slug}"));
        (await client.PostAsJsonAsync(OsfxTenancyRoutes.Tenants, new { name = slug, slug })).EnsureSuccessStatusCode();
        client.DefaultRequestHeaders.Add(OsfxTenancy.Header, slug);
        return client;
    }

    private static async Task<IReadOnlyList<Project>> Projects(HttpClient client) =>
        (await client.GetFromJsonAsync<Paged<Project>>(Routes.ListProjects()))!.Items;

    [Fact]
    public async Task Another_tenant_cannot_see_change_or_enter()
    {
        var acme = await OwnerOf("acme");
        var globex = await OwnerOf("globex");
        var created = await acme.PostAsJsonAsync(Routes.CreateProject(), new { name = "Site" });
        var id = (await created.Content.ReadFromJsonAsync<Project>())!.Id;

        // See
        Assert.Empty(await Projects(globex));

        // Change: owner of its own tenant, yet Acme's id does not exist for them.
        var rename = await globex.PutAsJsonAsync(Routes.RenameProject(id), new { name = "Taken over" });
        Assert.Equal(HttpStatusCode.NotFound, rename.StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await globex.DeleteAsync(Routes.DeleteProject(id))).StatusCode);
        Assert.Equal("Site", Assert.Single(await Projects(acme)).Name);

        // Enter: naming a tenant you don't belong to is refused, and so is naming none.
        var intruder = app.ClientAs((ClaimTypes.NameIdentifier, "owner-of-globex"));
        Assert.Equal(HttpStatusCode.Forbidden, (await intruder.GetAsync(Routes.ListProjects())).StatusCode);
        intruder.DefaultRequestHeaders.Add(OsfxTenancy.Header, "acme");
        var refused = await intruder.GetAsync(Routes.ListProjects());
        Assert.Equal(HttpStatusCode.Forbidden, refused.StatusCode);
        Assert.Contains("\"tenant_forbidden\"", await refused.Content.ReadAsStringAsync());

        // Names are unique per tenant only.
        Assert.Equal(HttpStatusCode.Created, (await globex.PostAsJsonAsync(Routes.CreateProject(), new { name = "Site" })).StatusCode);
        var again = await acme.PostAsJsonAsync(Routes.CreateProject(), new { name = "Site" });
        Assert.Equal(HttpStatusCode.Conflict, again.StatusCode);
        Assert.Contains("\"project_exists\"", await again.Content.ReadAsStringAsync());
    }
}
```

The next test invites by mail, accepts, and checks each role with real accounts and cookies. It reads the invitation from a `RecordingMailer`. `tests/Shop.Tests/Features/Projects/TeamTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.TestHost;
using Microsoft.Extensions.DependencyInjection;

namespace Shop.Tests.Features.Projects;

/// <summary>Create a tenant, invite by mail, accept, then what each role may do. Real accounts and cookies.</summary>
public class TeamTests(TestApp app) : IClassFixture<TestApp>
{
    private const string Password = "a long enough password";

    [Fact]
    public async Task Invite_by_mail_accept_and_roles()
    {
        var mail = new RecordingMailer();
        var host = app.WithWebHostBuilder(b => b.ConfigureTestServices(s => s.AddSingleton<IMailer>(mail)));
        async Task<HttpClient> Register(string email)
        {
            var client = host.CreateClient();
            (await client.PostAsJsonAsync(OsfxIdentityRoutes.Register, new { email, password = Password })).EnsureSuccessStatusCode();
            return client; // signed in: it holds the cookie
        }

        var ana = await Register("ana@example.com");
        var tenant = await ana.PostAsJsonAsync(OsfxTenancyRoutes.Tenants, new { name = "Acme", slug = "acme" });
        Assert.Equal(HttpStatusCode.Created, tenant.StatusCode);
        ana.DefaultRequestHeaders.Add(OsfxTenancy.Header, "acme");

        var invited = await ana.PostAsJsonAsync(OsfxTenancyRoutes.Invitations, new { email = "bob@example.com", role = "member" });
        Assert.Equal(HttpStatusCode.Created, invited.StatusCode);

        var sent = Assert.Single(mail.Sent);
        Assert.Equal("bob@example.com", sent.To);
        Assert.Equal("Join Acme", sent.Subject);
        var token = Uri.UnescapeDataString(Regex.Match(sent.Text, @"https://localhost:8557/accept\?token=(\S+)").Groups[1].Value);
        Assert.NotEmpty(token);

        // The token alone is not enough: the signed-in email must be the invited one.
        var eve = await Register("eve@example.com");
        var stolen = await eve.PostAsJsonAsync(OsfxTenancyRoutes.Accept, new { token });
        await AssertProblem(HttpStatusCode.NotFound, "invitation_invalid", stolen);

        var bob = await Register("bob@example.com");
        (await bob.PostAsJsonAsync(OsfxTenancyRoutes.Accept, new { token })).EnsureSuccessStatusCode();
        bob.DefaultRequestHeaders.Add(OsfxTenancy.Header, "acme");
        await AssertProblem(HttpStatusCode.NotFound, "invitation_invalid",
            await bob.PostAsJsonAsync(OsfxTenancyRoutes.Accept, new { token })); // used once

        var created = await bob.PostAsJsonAsync(Routes.CreateProject(), new { name = "Site" });
        Assert.Equal(HttpStatusCode.Created, created.StatusCode);
        var project = (await created.Content.ReadFromJsonAsync<Project>())!;

        // A member may not delete, and may not invite.
        Assert.Equal(HttpStatusCode.Forbidden, (await bob.DeleteAsync(Routes.DeleteProject(project.Id))).StatusCode);
        await AssertProblem(HttpStatusCode.Forbidden, "tenant_forbidden",
            await bob.PostAsJsonAsync(OsfxTenancyRoutes.Invitations, new { email = "carol@example.com", role = "member" }));

        // The owner makes Bob an admin; the next request has the new role.
        var members = await ana.GetFromJsonAsync<Paged<MemberResponse>>(OsfxTenancyRoutes.Members);
        var bobId = members!.Items.Single(m => m.Email == "bob@example.com").UserId;
        (await ana.PutAsJsonAsync(OsfxTenancyRoutes.Member.Replace("{userId}", bobId), new { role = "admin" })).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.NoContent, (await bob.DeleteAsync(Routes.DeleteProject(project.Id))).StatusCode);
    }

    private sealed record Project(Guid Id, string Name);

    private static async Task AssertProblem(HttpStatusCode status, string code, HttpResponseMessage response)
    {
        Assert.Equal(status, response.StatusCode);
        Assert.Contains($"\"{code}\"", await response.Content.ReadAsStringAsync());
    }
}
```

Run `osfx check`. In a web app, run `osfx client` first after any endpoint change:

```bash
osfx make:migration AddProjects --project src/Shop
osfx migrate:status --project src/Shop
osfx client          # required after any endpoint change
osfx check           # ok: 7 tests, and the web checks
```

After you [add the operator](operator.md) and its test, `osfx check` runs 8 tests and also checks the console.

## Run the app and invite someone

Start the app and its mail server with Aspire:

```bash
aspire run
```

| Open | For |
|---|---|
| `https://localhost:8557` | The app. Register and create an organisation |
| `https://localhost:9557` | The [operator console](operator.md#the-operator-console), after `osfx add operator` |
| The `mail-server` link in the Aspire dashboard | Invitation mail and reset codes |

In the React app, invite a second address from the **Invitations** page, open the mail, and follow the link. The web app has no projects page yet: [add a screen](frontend.md#add-a-screen).

## Choosing the tenant

A request names its tenant one of two ways. Either way, **membership is checked on every request**, so a cookie or header proves nothing by itself.

| How | For |
|---|---|
| `POST /tenants/{id}/activate` sets a cookie | Browsers |
| An `X-Tenant` header, by id or slug | Tokens, scripts, tests |

A header naming a tenant the caller doesn’t belong to is `403 tenant_forbidden`. The routes that manage tenants (`/tenants`, `/invitations`) ignore the header, so a stale one can’t lock anyone out of fixing it. A stale cookie is ignored, and the endpoint answers as if no tenant was chosen.

## Pages for people who aren’t members

A shop’s menu, a public booking page: the caller doesn’t belong to the tenant, so the header and cookie don’t apply. Let the route name it:

```csharp
[Endpoint("GET", "/shops/{shop}/menu")]
[Access(Access.Anyone)]          // who may call, as always
[TenantFromRoute("shop")]        // which tenant: its id or slug
public static class ShowMenu { /* queries see this shop's rows; inserts get its id */ }
```

An unknown, deleted or suspended tenant is a `404` (`tenant_not_found`). With `[Access("tenant")]` or a role, only members of the named tenant get in. **Every caller the endpoint allows sees what it reads in that tenant**, so return only what is meant for them. Keep a customer’s own rows `IOwned` and read through `.OwnedBy(user)`.

OSFX025 looks only inside endpoint classes. A query moved into a helper class isn’t checked.

## Roles

Roles are a list, most powerful first. The default is `owner`, `admin`, `member`; change it with `options.Roles`.

- The **first** role does everything, including deleting the tenant, and a tenant always keeps at least one (`409 last_owner`). To hand over, make the other person an owner first, then leave.
- `options.ManagerRole` (default: the second role) and above can invite, remove and change roles.
- Nobody can hand out, change or remove a role at or above their own, unless they hold the first one.

## Members and invitations

The battery adds these routes for members and invitations.

| | Who | Route |
|---|---|---|
| Create a tenant (you become owner) | Anyone signed in | `POST /tenants` with `{ "name", "slug" }` |
| My tenants | Anyone signed in | `GET /tenants` |
| Choose a tenant for this browser | A member | `POST /tenants/{id}/activate` |
| The roles, and which one manages | Anyone signed in | `GET /tenants/roles` |
| Delete a tenant | Owner | `DELETE /tenants/{id}` |
| List members (a page: `?page=&pageSize=`) | Any member | `GET /tenant/members` |
| Change a role | Manager and above | `PUT /tenant/members/{userId}` |
| Remove a member | Manager and above | `DELETE /tenant/members/{userId}` |
| Leave | Any member | `POST /tenant/leave` |
| Invite | Manager and above | `POST /tenant/invitations` with `{ "email", "role" }` |
| List (a page at a time) or cancel invitations | Manager and above | `GET`, `DELETE /tenant/invitations[/{id}]` |
| Invitations sent to me | Anyone signed in | `GET /invitations` |
| Accept or reject, with `{ "token" }` | The invited email | `POST /invitations/accept`, `/reject` |

A name is 2 to 100 characters. A slug is 2 to 40: lower-case letters, digits and single hyphens.

An invitation is for **one email**, used **once**, and expires (default 7 days). The link carries a random token that is stored only as a hash, so accepting always needs the link.

Accepting needs the token **and** a signed-in account with the invited email. Set [`ConfirmEmailUrl`](authentication.md) so that an account has to prove its address: without it, whoever holds a leaked link can register the invited address, if it has no account yet, and accept. Inviting someone who already belongs, or already has an open invitation, is refused (`409`).

Limits, all in `OsfxTenancyOptions`: tenants per person (10), members per tenant (500), open invitations per tenant (100).

Deleting a tenant hides it and ends everyone’s access; its data stays until you purge it.

## API keys and service tokens

For keys your customers make and revoke themselves, use [API keys](api-keys.md). The below is for a machine identity of your own, such as a service token.

It acts for one tenant but is no member of it. Authenticate it with your own scheme, giving the principal a name identifier of its own, then say what it may do:

```csharp
internal sealed class ServiceTokenTenant(AppDb db) : ITenantPrincipal
{
    public async Task<TenantGrant?> GrantAsync(HttpContext http, CancellationToken ct)
    {
        if (http.User.FindFirst("service_token") is not { Value: var id })
            return null;   // not a token: membership applies as usual
        var token = await db.ServiceTokens.SingleAsync(t => t.Id == Guid.Parse(id), ct);   // your own table
        return new TenantGrant(token.TenantId, "member");
    }
}

builder.Services.AddScoped<ITenantPrincipal, ServiceTokenTenant>();
```

`[Access("tenant")]`, role policies, data filtering and idempotency then work as for a member. No `X-Tenant` header is needed, and naming another tenant is `403 tenant_forbidden`. So is a suspended or deleted tenant, and every route where people manage their own tenants (`/tenants`, `/invitations`). Give the lowest role that does the job: a manager role can invite people.

If your token table is `ITenanted`, look the token up with `.IgnoreQueryFilters([OsfxEntities.TenantFilter])`: no tenant is chosen yet.

## Messages

A message carries the tenant it was published for, and its handler runs for that tenant: new rows get it, queries see only it, and cascaded messages carry it on. You write nothing for this. A message published outside any tenant (a job, a startup task) carries none; its handler then sees no tenant rows and can’t save one.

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

One tenant failing is logged and doesn’t stop the others; the run then fails as a whole. Tenants run one after the other. Deleted tenants are skipped. A plain `IJob` still runs for no tenant, so it sees no tenant rows: use `TenantScope.Use` inside it, or `ITenantDirectory.ActiveAsync` to list tenants.

## Cache

Cached tenant data needs the tenant in its key, or one tenant is served another’s. Use the tenant-aware call, which also runs the factory for the tenant. A plain `GetOrCreateAsync` can’t: HybridCache runs the factory outside the request. A tenant-filtered query would find nothing there and cache that:

```csharp
await cache.GetOrCreateForTenantAsync("projects", async ct => await db.Projects.ToArrayAsync(ct), tags: ["projects"]);
await cache.RemoveByTagAsync(TenantScope.Tag("projects"), ct);   // after a write: only this tenant's entry goes
```

A plain `GetOrCreateAsync` whose factory queries tenant rows doesn’t build (OSFX026), because the factory would see no tenant. OSFX022 also refuses a value that reads the user or tenant under a key without them.

## Files

Give each tenant its own folder: `files.SaveAsync(TenantScope.Folder("logos"), ...)` saves under `tenants/{id}/logos`. Store the returned key on a tenant row, so reading it back goes through the tenant filter. Never take a key from the request.

## Live events

`BroadcastChannel.ForTenant("projects")` is a channel for everyone in the current tenant. It reads the tenant from the request or message, not from anything a caller sends. So an endpoint with a tenant policy can only listen to its own tenant’s events.

## Webhooks

A webhook endpoint belongs to an “owner” id. For a tenant’s webhooks, use the tenant id as the owner, when you register URLs and when you send. See [webhooks](webhooks.md#send).

## When a user deletes their account

Osfx registers an `IAccountDeletionHandler` for you (see [delete account](authentication.md#delete-account)). It refuses while the user is the only owner of a tenant that has other members (`409 account_not_deletable`: make someone else an owner, or delete the tenant). Otherwise it removes the user from every tenant, and a tenant left with nobody is deleted like `DELETE /tenants/{id}`.

## Suspending a tenant

You, the operator, can lock a tenant out without deleting anything (unpaid, abuse, an incident). [`osfx add operator`](operator.md) maps the endpoints for this; to write your own instead:

```csharp
app.MapPost("/admin/tenants/{id}/suspend", async (Guid id, ITenantAdmin tenants) => await tenants.SuspendAsync(id) ? Results.NoContent() : Results.NotFound())
   .RequireAuthorization("admin");   // a policy only you pass
```

`ITenantAdmin` also has `ResumeAsync` and `ListAsync` (every tenant, with member counts). It takes effect on the next request:

- A request naming the tenant in `X-Tenant` is `403 tenant_forbidden`. A cookie naming it is ignored, so a tenant endpoint refuses with `403`.
- A `[TenantFromRoute]` page is `404 tenant_not_found`.
- `POST /tenants/{id}/activate` answers `tenant_suspended`, and `GET /tenants` marks it `suspended: true`.
- Per-tenant jobs skip it.

Everything is kept; resuming gives it all back.

## Common errors

These are the answers you may see.

| What you see | Why |
|---|---|
| The app does not start: `Invitations need delivering` | No `SendInvitation` outside Development and Testing |
| `403` on a tenant endpoint | No tenant named: send `X-Tenant` or activate one |
| `403 tenant_forbidden` | Not a member, the tenant is suspended, or your role is too low |
| `409 already_invited` after a failed send | The invitation is saved before `SendInvitation` runs. Cancel it, then invite again |
| `404 invitation_invalid` | Expired, used, or the signed-in email isn’t the invited one |
| `404` for a row you know exists | It belongs to another organisation |
| `409 concurrency_conflict` on a write | The row was built from an id instead of loaded |
| An empty link in the mail | `AcceptUrl` isn’t set. The AppHost sets it; `dotnet run` doesn’t |
| `422 tenant_limit` | The person belongs to 10 tenants. Deleted tenants still count |

## What this doesn’t do yet

Plan around these gaps.

- **A separate database or schema per tenant.** The tenant column is logical isolation: cheap to run and migrate, but the filter is what protects you. If a customer needs their own database, that is a different design (a connection per tenant, migrations per tenant), and nothing here prevents adding it later.
- Webhook endpoints are tied to a tenant through their owner id, not a foreign key.
- Roles are fixed per app, not edited at runtime; no teams inside a tenant.
- No way to act across tenants other than `IgnoreQueryFilters`.
- Users are identified by their id. A member list shows the email they had when they joined.
- The invitation is sent during the request. If the mail server is down, the invitation is saved and the call fails; cancel it before you invite again. To retry safely, [send from a message handler](mail.md).
- Without `ConfirmEmailUrl`, whoever holds a leaked link can register the invited address, if it has no account yet, and accept.
- Not tried: deployment, a real mail provider, and subdomain mode for this app.
