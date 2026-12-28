# Analyzer rules

<!-- description: Every OSFX build error: what causes it and how to fix it. -->

All OSFX rules are build errors by default, and each message is one line that names the fix. Find yours in the table, fix it and run `osfx check`.

## Change a rule’s severity

You can change a rule’s severity in `.editorconfig` (Roslyn’s usual form) or in `osfx.json` at the app root:

```ini
# .editorconfig
[*.cs]
dotnet_diagnostic.OSFX007.severity = warning
```

```json
{
  "rules": {
    "OSFX007": "warning"
  }
}
```

Severities: `error`, `warning`, `suggestion`, `none`. A build writes each project’s `obj/.../osfx.globalconfig` from `osfx.json` (gitignored), so severities apply on `dotnet build` and `osfx check`. See [the CLI](cli.md#osfx-check).

## All rules

The table lists each rule with its problem and fix. Two rules have limits:

- OSFX002 can’t follow a query into a helper method that is called from a loop.
- OSFX016 only reads `Handle`. If `Handle` has one `Problem.Conflict("a", ...)` and a helper that returns code `b`, the build passes and `b` is missing from OpenAPI. Declare `b` with `[Fails]`.

| Rule | Problem | Fix |
|---|---|---|
| OSFX001 | Endpoint has no `[Access]` | Add `[Access(Access.Anyone)]`, `[Access(Access.Authenticated)]` or `[Access("Policy")]` |
| OSFX002 | A query runs once per item: in a loop, or in a lambda such as `ids.Select(id => db...)` (N+1) | Load once before the loop: `Where(x => ids.Contains(x.Id))`, `Include`, a projection |
| OSFX003 | Lazy loading enabled | Remove it; use `Include` or `Select` |
| OSFX004 | A response type can reach `Secret<T>`, `PasswordHash` or an Identity user | Return a DTO without it |
| OSFX005 | Endpoint isn’t a static class with exactly one `public static Handle` | Fix the shape |
| OSFX006 | Two endpoints share a class name, including across referenced modules | Rename one |
| OSFX007 | Two endpoints share a method and route, including across referenced modules | Change one |
| OSFX008 | An untyped response (`IResult`, `object`, `dynamic`) | Declare each outcome in `Results<...>` |
| OSFX009 | An `[Aggregate]` has a public setter, init accessor or mutable field | `private set`; change state through a method |
| OSFX010 | An `[Aggregate]` exposes a mutable collection | A private `List<T>` exposed as `IReadOnlyList<T>` |
| OSFX011 | Throwing an exception type defined in your code | Return a union case or `Error` |
| OSFX012 | A `_` or `default` arm in a switch over a union | Handle each case |
| OSFX013 | An endpoint takes `IMessageBus`, or calls `InvokeAsync` | [`IDbContextOutbox<T>`](../guide/messaging.md); call code directly |
| OSFX014 | A method queues an outbox message and never flushes | `SaveChangesAndFlushMessagesAsync()` |
| OSFX015 | A message handler returns a union | Return `Task`; handle each case inside |
| OSFX016 | An endpoint returns `ProblemHttpResult` whose codes can’t be read from `Handle` | `[Fails(status, "code")]` on `Handle` |
| OSFX017 | An endpoint touches a `DbSet` of an `IOwned` type without narrowing it | Chain [`.OwnedBy(user)`](../guide/authorization.md#users-own-data), or `[AllOwners]` on `Handle` |
| OSFX018 | A `[TypedId]` prefix breaks the TypeID rules, or two classes share one | Lowercase letters and underscores, letter at each end, at most 63; one per class |
| OSFX019 | A `[TypedId]` class doesn’t declare its id with a value | [`public PostId Id { get; private set; } = PostId.New();`](../guide/domain-and-data.md#ids) |
| OSFX020 | An app, or a library that registers a `DbContext`, has `ITimestamped`, `ISoftDeletable`, `IVersioned` or `ITenanted` entities and never calls `UseOsfxEntities` | [Call `UseOsfxEntities()`](../guide/domain-and-data.md#timestamps-and-soft-delete) |
| OSFX021 | `ExecuteDelete` on an `ISoftDeletable` entity | `Remove` and save; `IgnoreQueryFilters()` in the chain for a deliberate purge |
| OSFX022 | A `HybridCache` value that depends on the user or the tenant, under a key that doesn’t | [Put `user.UserId()` or `TenantScope.Key(...)` in the key](../guide/caching.md) |
| OSFX023 | `BroadcastChannel.Public` with a name that isn’t a constant | [Use `ForUser(user)`, or `Of(kind, id)` after checking access](../guide/broadcasting.md) |
| OSFX024 | A saga’s `Handle(T)` with no `NotFound(T)` | [Add `public static void NotFound(T message) { }`](../guide/workflows.md#late-messages) |
| OSFX025 | An endpoint uses an `ITenanted` set but its `[Access]` isn’t a tenant policy | [`[Access("tenant")]` or `"tenant:admin"`; `[TenantFromRoute]` for non-members; `IgnoreQueryFilters` for an admin tool](../guide/tenancy.md) |
| OSFX026 | A plain `HybridCache.GetOrCreateAsync` whose factory queries tenant rows | [Use `GetOrCreateForTenantAsync`](../guide/tenancy.md#cache) |
| OSFX027 | A [modular monolith](../guide/structures.md#the-rules) project references what it may not: a module references the API or another module, or a Contracts project references anything but Contracts. A build error, not an analyzer | Reference the other module’s Contracts, or send a message |
| OSFX028 | An `[Endpoint]` class in the API project of a modular monolith | Move it to a module’s `Features/` folder |
| OSFX029 | An endpoint’s `Configure` isn’t `public static void Configure(RouteHandlerBuilder endpoint)` | [Fix the signature](../guide/endpoints.md#minimal-api-features) |
| OSFX030 | An endpoint’s `Configure` calls `AllowAnonymous` or `RequireAuthorization` | Change `[Access]` instead |
| OSFX031 | A `[Tool]` endpoint that isn’t GET states no `Approval` | Set `ToolApproval.User` or `ToolApproval.Client` |
| OSFX032 | A `[Tool]` that changes data is `[Access(Access.Anyone)]` | Require sign-in, or remove `[Tool]` |
| OSFX033 | A `[Tool]` takes a file, form, header or secret | Remove the parameter or `[Tool]` |
| OSFX034 | `[ApiKey]` on an endpoint anyone may call | Require sign-in with `[Access]`, or remove `[ApiKey]` |
| OSFX035 | `osfx.module.json` is invalid | Fix the JSON against the [module contract](module-contract.md) schema |
| OSFX036 | A module package has zero or more than one public `IOsfxModule` entry type | Keep exactly one public entry type |
| OSFX037 | An app, or an API project that references modules, never calls `MapFeatures` (test projects are not checked) | Add `app.MapFeatures()` after `UseOsfx()` |
| OSFX038 | An endpoint removes, updates or attaches an `IOwned` row it did not load through `OwnedBy` | [Load it with `.OwnedBy(user)` first](../guide/authorization.md#users-own-data), or `[AllOwners]` on `Handle` |
| OSFX039 | A `#pragma warning disable OSFX…` or `[SuppressMessage]` for an Osfx rule states no reason | [Say why](#suppressing): `// reason: ...` on the line, or `Justification = "..."` |
| OSFX040 | A module `OsfxDbContext` has no schema | Override `Schema` with the module's schema name, or call `HasDefaultSchema` in `OnModelCreating` |
| OSFX041 | An [agent](agents.md)’s `UseOsfxTool` names a type that isn’t a tool | Pass a static class with `[Tool]` and one public static `Handle` method |
| OSFX042 | `UseOsfxMcpClient(..., requireApproval: false)`, or `RequireApproval = _ => false` on an MCP client | Keep approval on, or [say why](#suppressing) you trust the server |
| OSFX043 | `AgentExposure.AgUi` gets an `Access` other than `Authenticated`, or an empty policy | Pass `Access.Authenticated` or a policy name, or leave the argument out |
| OSFX044 | `UseSubagent<T>` calls of `OsfxAgentDefinition` classes make a cycle | Remove one `UseSubagent` call of the cycle the message shows |

## Code fixes

Your editor can apply some fixes for you if it supports Roslyn code fixes (Visual Studio, Rider, VS Code with C#). The `Osfx` package brings them. You see a fix only where it keeps the code compiling, and no fix lets more people see or change data.

| Rule | Fix | Offered when |
|---|---|---|
| OSFX001 | Adds `[Access(Access.Authenticated)]` | Always |
| OSFX014 | `SaveChangesAsync` becomes `outbox.SaveChangesAndFlushMessagesAsync` | It is the method’s one save, after the publish, on the outbox’s context, and its row count isn’t used |
| OSFX017 | Chains `.OwnedBy(user)` | `Handle` takes a `ClaimsPrincipal` and a LINQ call follows the set |
| OSFX019 | Declares the typed `Id` | The class has no `Id` |
| OSFX024 | Adds an empty `NotFound` | Always |
| OSFX031 | Sets `Approval = ToolApproval.User` | Always |

## Why each rule

Each rule guards against a specific failure. `osfx explain OSFX017` prints a rule with its reason and fix in the terminal.

| Rule | Why |
|---|---|
| OSFX001 | An endpoint with no stated access is one nobody decided about; it must not be public by accident. |
| OSFX002 | A query per item makes response time grow with the data and can exhaust the connection pool. |
| OSFX003 | Lazy loading runs queries where no one sees them, so N+1 problems hide until production. |
| OSFX004 | A secret or password hash in a response leaks it to every caller and into the OpenAPI contract. |
| OSFX005 | The generator maps one static Handle per class; another shape is not mapped as written. |
| OSFX006 | Endpoint names become route names and Routes helpers, so two of them collide. |
| OSFX007 | Two endpoints on one method and route make every such request ambiguous at run time. |
| OSFX008 | An untyped response leaves the OpenAPI document and the typed client without the outcomes. |
| OSFX009 | State set from outside skips the aggregate’s own rules. |
| OSFX010 | A mutable collection lets callers change an aggregate without its rules running. |
| OSFX011 | Exceptions for expected failures are invisible to callers and to the API contract. |
| OSFX012 | A catch-all arm silently swallows a case added later instead of breaking the build. |
| OSFX013 | Sending outside the outbox can lose a message or send one for data that was never saved. |
| OSFX014 | A queued outbox message that is never flushed is silently never sent. |
| OSFX015 | Wolverine sends a handler’s return value as a message, so a returned failure is dropped. |
| OSFX016 | An error code missing from OpenAPI is one clients can’t know to handle. |
| OSFX017 | Without narrowing to the owner, one user can read or change another user’s rows. |
| OSFX018 | The prefix is part of every id the app hands out, so it must be valid and unique. |
| OSFX019 | Without the initialised Id the typed id has nothing to identify. |
| OSFX020 | Timestamps, soft delete, versions and tenant filters do nothing until UseOsfxEntities runs. |
| OSFX021 | ExecuteDelete bypasses soft delete and removes rows that were meant to be recoverable. |
| OSFX022 | A cache key without the user or tenant serves one caller’s data to another. |
| OSFX023 | A channel name a caller can influence lets them listen to events that aren’t theirs. |
| OSFX024 | A late message to a finished saga would otherwise throw, retry and dead-letter. |
| OSFX025 | With no tenant chosen, tenant data is empty on reads and saving throws. |
| OSFX026 | The factory runs without the request’s tenant, so an empty result gets cached for everyone. |
| OSFX027 | Modules that reference each other’s internals can no longer change on their own. |
| OSFX028 | The API project only composes modules; features there belong to no module. |
| OSFX029 | Osfx calls Configure only with that exact signature; any other is silently ignored. |
| OSFX030 | Access stated in two places can disagree, and [Access] is the one that is reviewed. |
| OSFX031 | An agent must not change data unless someone said who approves it. |
| OSFX032 | Anyone’s agent could change data without signing in. |
| OSFX033 | An agent can’t send files or headers, and must never see secrets. |
| OSFX034 | A key that an anonymous caller doesn’t need protects nothing. |
| OSFX035 | The module’s wiring is generated from the manifest, so a bad one means a module that isn’t wired. |
| OSFX036 | The generated wiring needs exactly one entry type to call. |
| OSFX037 | Without MapFeatures no [Endpoint] is served. |
| OSFX038 | Writing a row without an ownership check lets one user change another’s data. |
| OSFX039 | A suppression with no reason can’t be reviewed later. |
| OSFX040 | Two modules sharing a database would otherwise create tables in the same default schema. |
| OSFX041 | The agent fails on its first run when a named type isn’t a tool. The build tells you sooner. |
| OSFX042 | Another server decides what its tools do, so you decide whether each write runs. |
| OSFX043 | An agent spends model tokens and uses your tools, so it needs a signed-in user. |
| OSFX044 | Agents that call each other in a circle spend tokens without an end. |

## Rule packs

A rule pack adds your own or a third party’s rules to the build. It’s a Roslyn analyzer with ids under its own prefix, such as `ACME001` or `MYORG001`. Add it to the app like any analyzer, by package or by project:

```xml
<ProjectReference Include="../Acme.Rules/Acme.Rules.csproj" OutputItemType="Analyzer" ReferenceOutputAssembly="false" />
```

Its errors fail `dotnet build` and `osfx check` like the rules below, and its severities are set the same way:

```json
{
  "rules": {
    "ACME001": "warning"
  }
}
```

[`osfx check`](cli.md#osfx-check) lists the packs in the build and their ids.

An id in `osfx.json` is 2 to 12 letters followed by 3 or 4 digits. `OSFX` is Osfx’s own prefix, always with 3 digits. An id in any other form fails the build, so set it in `.editorconfig` instead.

## Suppressing

Don’t suppress a rule, except in test stand-ins. If a rule is wrong for a real case, open an issue so we can fix the rule.

Prefer lowering severity in `.editorconfig` or `osfx.json` over `#pragma` or `NoWarn`. `osfx check` lists every rule you’ve switched off and every active override.

A `#pragma warning disable` or `[SuppressMessage]` that names an Osfx rule must say why, or the build fails with `OSFX039`:

```csharp
#pragma warning disable OSFX002 // reason: at most two ids, both from the route

[SuppressMessage("Osfx", "OSFX011", Justification = "A test stand-in for a provider that throws.")]
```

`OSFX039` can’t be lowered in `.editorconfig` or `osfx.json`, or switched off with a pragma or `NoWarn`. .NET still lets a `[SuppressMessage]` that names `OSFX039` hide it.
