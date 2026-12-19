# Tenancy

Docs: https://osfx.dev/docs/guide/tenancy, https://osfx.dev/docs/use-cases/team-app

`osfx add tenancy` (with a web app, choose it at `osfx new --with tenancy,mail`: `add` writes no organisation pages). Outside Development and Testing the app does not start until `AddOsfxTenancy` sets `SendInvitation`.

## A tenant row and an endpoint

```csharp
public sealed class Project : ITenanted, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public Guid TenantId { get; private set; }   // Osfx sets it and filters every query
    public required string Name { get; set; }
    public DateTime CreatedAt { get; private set; }
    public DateTime UpdatedAt { get; private set; }
}
```

```csharp
[Endpoint("PUT", "/projects/{id:guid}")]
[Access("tenant")]                 // any member; "tenant:admin" = that role or above
public static class RenameProject
{
    public sealed record Input([Required, StringLength(100)] string Name);

    public static async Task<Results<NoContent, ProblemHttpResult>> Handle(Guid id, Input input, AppDb db, CancellationToken ct)
    {
        if (await db.Projects.FirstOrDefaultAsync(p => p.Id == id, ct) is not { } project)
            return Problem.NotFound("Project");

        project.Name = input.Name.Trim();
        await db.SaveChangesAsync(ct);
        return TypedResults.NoContent();
    }
}
```

## Test isolation (one per tenant table)

```csharp
var acme = app.ClientAs((ClaimTypes.NameIdentifier, "owner-of-acme"));
(await acme.PostAsJsonAsync(OsfxTenancyRoutes.Tenants, new { name = "acme", slug = "acme" })).EnsureSuccessStatusCode();
acme.DefaultRequestHeaders.Add(OsfxTenancy.Header, "acme");
```

Make a second tenant the same way; reading or changing the first one's id from it must be 404.

## Rules

- Never write `Where(x => x.TenantId == ...)`. Unique indexes include `TenantId`.
- Load a row before changing or removing it (one built from an id alone saves as `concurrency_conflict`).
- The request's tenant is the `X-Tenant` header (id or slug) or the cookie from `POST /tenants/{id}/activate`. Messages carry it to their handler. `ITenantContext` has `Id`, `Role`, `HasRole`.
- Outside a request (seeder, startup): `using (TenantScope.Use(id))`. Without a tenant, queries find nothing and saving throws.
- Jobs per tenant: `ITenantJob` + `AddScheduledTenantJob<T>(cron)` / `AddRecurringTenantJob<T>(interval)`.
- Cache: `cache.GetOrCreateForTenantAsync(key, factory, tags)`, `RemoveByTagAsync(TenantScope.Tag(t))` (OSFX026). Files: `TenantScope.Folder("logos")`. Live events: `BroadcastChannel.ForTenant(name)`. Webhooks: the tenant id is the owner.
- Non-members (public menu, customers): `[TenantFromRoute("shop")]` with `{shop}` in the route. It chooses the tenant (404 if unknown), `[Access]` still says who may call, and all it reads is visible to them.
- Don't move queries into helpers to get past OSFX025.
- Cross-tenant admin: `IgnoreQueryFilters([OsfxEntities.TenantFilter])`. Suspend: `ITenantAdmin` (`SuspendAsync`, `ResumeAsync`, `ListAsync`), or the ready [operator API](operator.md).
- Service tokens or your own key scheme: implement `ITenantPrincipal` (returns `TenantGrant(tenantId, role)`, or null); register it scoped. Never give them a membership row. For API keys use [api-keys](api-keys.md). `ITenantSupportAccess` is for operator support only.
