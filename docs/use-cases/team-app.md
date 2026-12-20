# An app for teams

<!-- description: Sell to teams: organisations, invitations by mail, roles, isolation tests and an operator who can suspend a customer. -->

Goal: organisations own projects. Members add and rename them, only admins delete them, and you can suspend an organisation.

## Before you start

- The .NET 11 SDK, `osfx`, Node 22.18+ and pnpm.
- To run it: the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.
- A **new** app made with the command below. The organisation pages of the web app exist only if you choose tenancy now. `osfx add tenancy` later does not add them.

## 1. Create the app

```bash
osfx new Shop --frontend react --with tenancy,mail && cd Shop
osfx client          # generates the web app's API client
osfx check
osfx add operator    # the operator console, in operator/
osfx client          # now also generates the console's client
osfx check
```

Invitations are already sent by mail. `Program.cs` has:

```csharp
builder.AddOsfxTenancy<AppDb>(tenancy => tenancy.SendInvitation = (invitation, services, ct) =>
    services.GetRequiredService<IMailer>().SendAsync(
        new Email(invitation.Email, $"Join {invitation.TenantName}", $"Accept your invitation: {invitation.Link}"), ct));
```

## 2. Add a tenant-owned entity

`src/Shop/Data/Project.cs`:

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

## 3. Write the endpoints

`[Access("tenant")]` means any member. `[Access("tenant:admin")]` means admin or owner. You write no `Where` on the tenant.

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

`src/Shop/Features/Projects/RenameProject.cs`. Load a tenant row before you change or remove it. Never build one from an id and `Attach` or `Update` it:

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

## 4. Test it

In `tests/Shop.Tests/TestApp.cs`, the generated `ConfigureSettings` has one statement and no braces. Replace the whole member with this block body:

```csharp
protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings["Osfx:Tenancy:AcceptUrl"] = "https://localhost:8557/accept?token={token}"; // under Aspire, the AppHost sets it
    settings["Osfx:Operator:Emails:0"] = "operator@example.com";
}
```

Invite by mail, accept, and roles. `tests/Shop.Tests/Features/Projects/TeamTests.cs`:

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

Isolation. Keep a test like this for every tenant table. `tests/Shop.Tests/Features/Projects/TenantIsolationTests.cs`:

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

## 5. Migrate and check

```bash
osfx make:migration AddProjects --project src/Shop
osfx migrate:status --project src/Shop
osfx client          # required after any endpoint change
osfx check           # ok: 8 tests, and the web and console checks
```

## 6. Run it

```bash
aspire run
```

| Open | For |
|---|---|
| `https://localhost:8557` | The app. Register and create an organisation |
| `https://localhost:9557` | The operator console. Register `operator@example.com` in the app once, then sign in here |
| The `mail-server` link in the Aspire dashboard | Invitation mail and reset codes |

Invite a second address from the **Invitations** page, open the mail, and follow the link. The web app has no projects page yet: [add one](add-a-screen.md).

## Operators in production

List them in `Osfx:Operator:Emails`. Outside Development and Testing, releases after 0.6.21-preview count a listed email only when it is **verified**, and the sign-in needs two factors. With no `ConfirmEmailUrl`, verify it once:

1. Register the address in the app.
2. Use **Forgot your password?** The mail holds a code.
3. Enter the code and a new password.
4. Sign in again.

The console has no forgot-password link; use the app. If someone else registered the address first, delete that account instead of resetting it. These steps were not run end to end. See [operator](../guide/operator.md#2-name-the-operators).

## Common errors

| What you see | Why |
|---|---|
| `403 tenant_forbidden` | Not a member, not the role, or the organisation is suspended |
| `404 invitation_invalid` | Used, expired, or you are signed in with another email |
| `404` for a row you know exists | It belongs to another organisation |
| `409 concurrency_conflict` on a write | The row was built from an id instead of loaded |
| `403` on `/operator/...` | Not a listed or role operator, or (in production) not verified or no second factor |
| An empty link in the mail | `AcceptUrl` is not set. The AppHost sets it; `dotnet run` does not |

## Limits

- The invitation is sent during the request. If the mail server is down, the invitation is saved and the call fails; cancel it before inviting again. To retry safely, [send from a message handler](../guide/mail.md).
- Without `ConfirmEmailUrl`, whoever holds a leaked link can register the invited address, if it has no account yet, and accept.
- Not tried: deployment, a real mail provider, subdomain mode for this app.

## Next

- [Add a screen](add-a-screen.md): the projects page.
- [Tenancy](../guide/tenancy.md) and [Operator](../guide/operator.md)
