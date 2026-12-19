# Analyzer rules

<!-- description: Every OSFX build error: what causes it and how to fix it. -->

All rules are build errors. Each message is one line that names the fix. Find yours in the table, fix it and run `osfx check`.

Two limits:

- OSFX002 can't follow a query into a helper method that is called from a loop.
- OSFX016 only reads `Handle`. If `Handle` has one `Problem.Conflict("a", ...)` and a helper that returns code `b`, the build passes and `b` is missing from OpenAPI. Declare `b` with `[Fails]`.

| Rule | Problem | Fix |
|---|---|---|
| OSFX001 | Endpoint has no `[Access]` | Add `[Access(Access.Anyone)]`, `[Access(Access.Authenticated)]` or `[Access("Policy")]` |
| OSFX002 | A query runs once per item: in a loop, or in a lambda such as `ids.Select(id => db...)` (N+1) | Load once before the loop: `Where(x => ids.Contains(x.Id))`, `Include`, a projection |
| OSFX003 | Lazy loading enabled | Remove it; use `Include` or `Select` |
| OSFX004 | A response type can reach `Secret<T>`, `PasswordHash` or an Identity user | Return a DTO without it |
| OSFX005 | Endpoint isn't a static class with exactly one `public static Handle` | Fix the shape |
| OSFX006 | Two endpoints share a class name | Rename one |
| OSFX007 | Two endpoints share a method and route | Change one |
| OSFX008 | An untyped response (`IResult`, `object`, `dynamic`) | Declare each outcome in `Results<...>` |
| OSFX009 | An `[Aggregate]` has a public setter, init accessor or mutable field | `private set`; change state through a method |
| OSFX010 | An `[Aggregate]` exposes a mutable collection | A private `List<T>` exposed as `IReadOnlyList<T>` |
| OSFX011 | Throwing an exception type defined in your code | Return a union case or `Error` |
| OSFX012 | A `_` or `default` arm in a switch over a union | Handle each case |
| OSFX013 | An endpoint takes `IMessageBus`, or calls `InvokeAsync` | [`IDbContextOutbox<T>`](../guide/messaging.md); call code directly |
| OSFX014 | A method queues an outbox message and never flushes | `SaveChangesAndFlushMessagesAsync()` |
| OSFX015 | A message handler returns a union | Return `Task`; handle each case inside |
| OSFX016 | An endpoint returns `ProblemHttpResult` whose codes can't be read from `Handle` | `[Fails(status, "code")]` on `Handle` |
| OSFX017 | An endpoint touches a `DbSet` of an `IOwned` type without narrowing it, or removes, updates or attaches a row it did not load through `OwnedBy` | Chain [`.OwnedBy(user)`](../guide/authorization.md#users-own-data), or `[AllOwners]` on `Handle` |
| OSFX018 | A `[TypedId]` prefix breaks the TypeID rules, or two classes share one | Lowercase letters and underscores, letter at each end, at most 63; one per class |
| OSFX019 | A `[TypedId]` class doesn't declare its id with a value | [`public PostId Id { get; private set; } = PostId.New();`](../guide/domain-and-data.md#ids) |
| OSFX020 | An app, or a library that registers a `DbContext`, has `ITimestamped`, `ISoftDeletable`, `IVersioned` or `ITenanted` entities and never calls `UseOsfxEntities` | [Switch them on](../guide/domain-and-data.md#timestamps-and-soft-delete) |
| OSFX021 | `ExecuteDelete` on an `ISoftDeletable` entity | `Remove` and save; `IgnoreQueryFilters()` in the chain for a deliberate purge |
| OSFX022 | A `HybridCache` value that depends on the user or the tenant, under a key that doesn't | [Put `user.UserId()` or `TenantScope.Key(...)` in the key](../guide/caching.md) |
| OSFX023 | `BroadcastChannel.Public` with a name that isn't a constant | [Use `ForUser(user)`, or `Of(kind, id)` after checking access](../guide/broadcasting.md) |
| OSFX024 | A saga's `Handle(T)` with no `NotFound(T)` | [Add `public static void NotFound(T message) { }`](../guide/workflows.md#late-messages) |
| OSFX025 | An endpoint uses an `ITenanted` set but its `[Access]` isn't a tenant policy | [`[Access("tenant")]` or `"tenant:admin"`; `[TenantFromRoute]` for non-members; `IgnoreQueryFilters` for an admin tool](../guide/tenancy.md) |
| OSFX026 | A plain `HybridCache.GetOrCreateAsync` whose factory queries tenant rows | [Use `GetOrCreateForTenantAsync`](../guide/tenancy.md#cache) |
| OSFX027 | A [modular monolith](../guide/structures.md#the-rules) project references what it may not: a module references the API or another module, or a Contracts project references anything but Contracts. A build error, not an analyzer | Reference the other module's Contracts, or send a message |
| OSFX028 | An `[Endpoint]` class in the API project of a modular monolith | Move it to a module's `Features/` folder |
| OSFX029 | An endpoint's `Configure` isn't `public static void Configure(RouteHandlerBuilder endpoint)` | [Fix the signature](../guide/endpoints.md#minimal-api-features) |
| OSFX030 | An endpoint's `Configure` calls `AllowAnonymous` or `RequireAuthorization` | Change `[Access]` instead |
| OSFX031 | A `[Tool]` endpoint that isn't GET states no `Approval` | Set `ToolApproval.User` or `ToolApproval.Client` |
| OSFX032 | A `[Tool]` that changes data is `[Access(Access.Anyone)]` | Require sign-in, or remove `[Tool]` |
| OSFX033 | A `[Tool]` takes a file, form, header or secret | Remove the parameter or `[Tool]` |
| OSFX034 | `[ApiKey]` on an endpoint anyone may call | Require sign-in with `[Access]`, or remove `[ApiKey]` |

## Suppressing

Don't, except in test stand-ins. If a rule is wrong for a real case, open an issue so the rule can be fixed. `osfx check` lists every rule that is switched off.
