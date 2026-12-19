# OSFX error codes

Docs: https://osfx.dev/docs/reference/analyzers

| Code | Meaning | Fix |
|---|---|---|
| OSFX001 | Endpoint has no `[Access]` | Add `[Access(Access.Anyone)]`, `[Access(Access.Authenticated)]` or `[Access("Policy")]` |
| OSFX002 | Query runs per loop iteration | Load before the loop |
| OSFX003 | Lazy loading enabled | Remove it; use Include/Select |
| OSFX004 | Secret reachable from response | Return a DTO without it |
| OSFX005 | Endpoint not static or not exactly one `Handle` | Make it `static class` with one `public static Handle` |
| OSFX006 | Two endpoints share a class name | Rename one |
| OSFX007 | Two endpoints share a method and route | Change one |
| OSFX008 | Untyped response (`IResult`, `object`) | Declare each outcome in `Results<...>` |
| OSFX009 | Aggregate has a public setter or field | `private set`; change state via a method |
| OSFX010 | Aggregate exposes a mutable collection | Private `List<T>`, expose `IReadOnlyList<T>` |
| OSFX011 | Throwing your own exception type | Return a union case or `Error` |
| OSFX012 | `_`/`default` arm in a switch over a union | Handle each case |
| OSFX013 | Endpoint uses the bus directly or as a mediator | `IDbContextOutbox<T>`; call code directly |
| OSFX014 | Message queued, never flushed | `SaveChangesAndFlushMessagesAsync()` |
| OSFX015 | Handler returns a union | Return `Task`; switch inside |
| OSFX016 | Error codes unknown to OpenAPI | `[Fails(status, "code")]` on `Handle` |
| OSFX017 | Owned data read for every user, or a row written that wasn't loaded through `OwnedBy` | Load it with `.OwnedBy(user)`, or `[AllOwners]` if meant |
| OSFX018 | Bad or shared id prefix | Lowercase and underscores, unique |
| OSFX019 | `[TypedId]` class without its id | `public PostId Id { get; init; } = PostId.New();` |
| OSFX020 | Entities with timestamps or soft delete, never switched on | `ConfigureDbContext<AppDb>(o => o.UseOsfxEntities())` |
| OSFX021 | `ExecuteDelete` on soft-deletable rows | `db.Remove(entity)` and save |
| OSFX022 | One user's or tenant's data cached under a shared key | `$"notes:{user.UserId()}"`, `TenantScope.Key("projects")` |
| OSFX023 | A public broadcast channel named by a variable | `BroadcastChannel.Public("news")`; `ForUser(user)` for one user |
| OSFX024 | A saga handles a message but has no `NotFound` for it | `public static void NotFound(Timeout message) { }` |
| OSFX025 | Tenant data in an endpoint without a tenant policy | `[Access("tenant")]` or `"tenant:role"`; non-members: `[TenantFromRoute]` |
| OSFX026 | Tenant rows queried inside a plain `GetOrCreateAsync` factory | `cache.GetOrCreateForTenantAsync(key, factory)` |
| OSFX027 | A project references across a module boundary (build error) | Reference the module's Contracts, or send a message |
| OSFX028 | `[Endpoint]` in the API project of a modular monolith | Move it into a module's `Features/` |
| OSFX029 | `Configure` on an endpoint isn't `public static void Configure(RouteHandlerBuilder endpoint)` | Fix the signature |
| OSFX030 | `Configure` calls `AllowAnonymous` or `RequireAuthorization` | Change `[Access]` instead |
| OSFX031 | A `[Tool]` that isn't GET states no `Approval` | `Approval = ToolApproval.User` or `.Client` |
| OSFX032 | A `[Tool]` that writes is `[Access(Access.Anyone)]` | Require sign-in, or remove `[Tool]` |
| OSFX033 | A `[Tool]` takes a file, form, header or `Secret<T>` | Remove it or `[Tool]` |
| OSFX034 | `[ApiKey]` on an endpoint anyone may call | Require sign-in, or remove `[ApiKey]` |
