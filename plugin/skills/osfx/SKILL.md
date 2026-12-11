---
name: osfx
description: Build or change features in an Osfx app (ASP.NET Core 11 + EF Core 11, endpoints as static classes under Features/, the `osfx` CLI). Use when adding an endpoint, changing a feature, writing its tests, adding a battery (cache, files, mail, messaging, webhooks, jobs, tenancy, API keys, AI, agent auth), publishing or handling a message, or fixing an OSFX error (OSFX001-OSFX034). Not for other .NET apps.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI (dotnet tool Osfx.Cli). Works with any agent that can run shell commands.
---

# Working in an Osfx app

Osfx apps put each HTTP endpoint in its own static class under `Features/<Area>/`. A source generator maps them and builds typed URLs; analyzers turn unsafe patterns into build errors. Follow the loop below and you rarely need to read other files.

## The loop

Pass names and options to `osfx` as arguments; don't rely on its prompts.

1. `osfx map` to see endpoints, models and features (one short read instead of crawling the repo).
2. `osfx make:feature <Area>/<VerbNoun>` to scaffold the endpoint and a failing test. Verbs set the defaults: Create/Add → POST, Update/Edit → PUT, Delete/Remove → DELETE, Show/Get → GET `/{id:guid}` (`/{id}` for a `[TypedId]` entity), List → GET. Use `--route`, `--method`, `--access anyone|authenticated|<Policy>` to override.
3. Implement `Handle`, then write the test.
4. `osfx check --filter "Category!=Aspire"` until it prints `osfx check: ok`. It prints only errors and failing tests. Run without the filter (needs Docker) before finishing a change that touches data or startup.
5. Never skip a rule (`[AllOwners]`, `#pragma`, `NoWarn`) to get a build passing: ask the user first. `check` lists every skip; report new ones.

## Structure

`Directory.Build.props` has `OsfxStructure` = `modular` in a modular monolith; otherwise it is one project.

- Modular: `src/<App>.Api` only composes (no endpoints). Features, data and migrations are in `src/<App>.<Module>`, whose types are `internal`. `<Module>.Contracts` holds what other modules may use (ids, messages, read models: no packages).
- Pass `--project src/<App>.<Module>` to `make:feature`, `make:migration` and the other `make:*` commands. `osfx map` indexes every module.
- A module never references the API or another module, only Contracts (OSFX027). Cross a module with a Contracts type or a message, never an entity or its `DbContext`.
- `osfx add <battery> --project src/App.Core` puts a battery in the module that owns the data; `osfx make:module <Name>` adds a module. A handler for another module's message is a public static class on that module's Contracts record, in a module that references that Contracts project.


## Endpoint shape

```csharp
[Endpoint("POST", "/posts")]
[Access(Access.Authenticated)]           // required (OSFX001)
public static class CreatePost           // static, one public static Handle (OSFX005)
{
    public sealed record Input([Required, StringLength(200)] string Title, [Required] string Body);

    public static async Task<Results<Created<ShowPost.Response>, ValidationProblem>> Handle(
        Input input, AppDb db, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    { ... return TypedResults.Created(Routes.ShowPost(post.Id), response); }
}
```

- `Handle` parameters bind like Minimal APIs: route values by name, the `Input` record from the JSON body, services (DbContext, `TimeProvider`, `ClaimsPrincipal`, `HttpContext`) by type.
- `Input` is validated before `Handle` runs (DataAnnotations on positional parameters work; implement `IValidatableObject` for cross-field rules). Nested objects and list items are validated too (keys like `items[0].name`). Failures return 400 with camelCase field keys. Don't re-validate in `Handle`.
- Return `TypedResults.*` and declare every outcome in `Results<...>`.
- Never hard-code paths. Use `Routes.<EndpointClassName>(args)`, generated from each `[Endpoint]`.
- Use `TimeProvider` for the current time, never `DateTime.Now`.


## Outcomes and errors (no exceptions for expected failures)

- An operation with several outcomes returns a C# 15 union of case records: `public union CaptureResult(Captured, HoldExpired, ExceedsRemaining);`. Name cases after what happened.
- `Handle` maps it with one `switch`, one arm per case, no `_` arm (OSFX012). Non-exhaustive switches don't build, so a new case shows every place to update.
- Map failures with `Problem.Conflict/Rule/Forbidden(code, detail)`, `Problem.NotFound(what)`, `Problem.Forbidden()` or `Problem.Unavailable(dependency)` (returns `ProblemHttpResult`). Codes are snake_case and part of the API contract; never change one.
- Simple load-or-404: `Result<T>` (value or `Error`) and `.ToHttp()`.
- A `POST` a client may retry: `[Idempotent]` on `Handle` (needs `AddOsfxIdempotency<AppDb>()` and `model.MapOsfxIdempotency()`). Make `SaveChanges` its last step. Kept 24 hours; change with `AddOsfxIdempotency<AppDb>(o => o.Retention = ...)`.
- Agents call an endpoint marked `[Tool("what it does")]`, under its `[Access]`, ownership and tenant rules. Not GET: add `Approval = ToolApproval.User` (the app's user confirms) or `.Client` (offered over MCP) (OSFX031, 032). A class with `[Tool]` and no `[Endpoint]` is a tool only (`ReadOnly = true` if it changes nothing); `make:feature --tool` or `--tool-only`. Test with `app.CallTool(name, args, tenant, claims)`. No file, form, header or secret inputs (OSFX033). Serve with the `Osfx.Mcp` package: `builder.AddOsfxMcp();` and `app.MapOsfxMcp();` after `MapFeatures`. No tool on an endpoint with a rate limit policy or request timeout.
- Outside agents with their own keys (Agent Auth, a draft): `osfx add agent-auth`, then set `Osfx:AgentAuth:ApprovalUrl`, `:Issuer` (production) and `Osfx:Identity:PasskeyDomain`, and give users an approval page. The React web app has one (`/agents/approve`, which `osfx add agent-auth` points the AppHost at); another front end builds it: `GET /agent-approvals/{code}`, then `POST` it with `{ approve, passkey }`. Show the agent's name, machine, reason, every capability and its limits; never approve without a click. It offers the same tools as MCP. A rule only a person may pass checks `user.HasClaim(c => c.Type == OsfxAgentAuth.AgentClaim)`. Don't write your own agent keys or endpoints.
- Calling a model: `osfx add ai`, then take `IChatClient` in `Handle` (`ConnectionStrings:chat`; none gives 503 `ai_unavailable`, `IAiAvailability.IsAvailable` says so). Treat its answer as untrusted input. Tests replace `IChatClient` in `TestApp.ConfigureServices`. Agents come with daily token budgets (429 `ai_budget_spent`); `AddOsfxAiBudget<AppDb>()` adds them to other calls.
- Search by meaning: `osfx add search`, then `ISearchIndex.SaveAsync(index, id, text, owner)` where data changes and `FindAsync(index, query, owner: user.UserId())`. The tenant is applied for you; never take `owner` from the request.
- In-app agent: `osfx add agents`, then `osfx make:agent Assistant/ProjectAssistant`. List its tools as `typeof(SomeTool)`; it runs them as the signed-in user, and anything but a GET waits for their approval. Pick a model that calls tools: the local default does, `Phi4Mini` in Foundry Local does not.
- Your own Minimal API features: attributes on `Handle` become endpoint metadata (`[OutputCache]`, `[EnableCors("name")]`; register the services and middleware yourself). A filter for one endpoint is `[EndpointFilter<T>]` on the class; it runs after validation, in the order written. For all endpoints: `app.MapGroup("").AddEndpointFilter<T>().MapFeatures()`. Builder-only features (`Accepts<T>()`, `WithOrder()`, `RequireHost()`, `WithMetadata()`): `public static void Configure(RouteHandlerBuilder endpoint)` on the class (OSFX029); it may not call `AllowAnonymous` or `RequireAuthorization` (OSFX030).
- Versions are in the route (`/v2/...`, a new class); mark the old `Handle` `[Deprecated("yyyy-MM-dd", Sunset = ...)]`. A common prefix is `[assembly: RoutePrefix("/api")]`, never typed into routes.
- Another sender's webhooks: `osfx make:webhook <Source>` (signature check, once per event, handler, test). Do the work in the handler, never in the endpoint.
- Fake data: `osfx make:factory <Entity>` (Bogus), used in tests and seeders. Development data: `osfx make:seeder <Name>` + `builder.AddOsfxSeeder<Name>()`; it runs every start, so return early if present.
- Batteries: an app has only what it needs. Add one with `osfx add cache|files|mail|broadcasting|messaging|webhooks|webhook-inbox|jobs|tenancy|api-keys|ai|search|agents|mcp|agent-auth|operator` (package, `Program.cs` line, AppHost resource); identity is chosen at `osfx new` (`--without identity` for token-only services).
- Errors are one `Problem` schema in OpenAPI, with codes in `x-error-codes`; send numbers as JSON numbers.
- OpenAPI lists codes from `Problem.X("code", ...)` written in `Handle`. For helpers, `Problem.From`, `ToHttp()` or variable codes, add `[Fails(409, "code")]` to `Handle` (OSFX016).
- Throw only for bugs and outages, and only BCL exceptions. Defining and throwing your own exception type is OSFX011.
- EF concurrency conflicts become 409 `concurrency_conflict` and unique-index violations 409 `unique_conflict` automatically; don't catch them. Back every uniqueness check with a unique index.
- Every call that moves money or calls another system carries an idempotency key derived from the request (e.g. `hold:{id}:capture:{reference}`), so retries are safe.

## Domain model (DDD only where rules live)

- Mark a class `[Aggregate]` when it guards real rules (balances, state machines, limits). Plain entities and projections are fine elsewhere.
- `ITimestamped` (`CreatedAt`, `UpdatedAt`) and `ISoftDeletable` (`DeletedAt`) are set by Osfx: declare them `private set` and never assign them. `Remove` soft-deletes; `ExecuteUpdate` bypasses `UpdatedAt`; `ExecuteDelete` on soft-deletable rows is OSFX021 (OSFX020 if not switched on).
- Aggregates: `private set` only (OSFX009), collections as `IReadOnlyList<T>` over a private `List<T>` (OSFX010), changes only through methods that return a union.
- Value objects are records. No repositories over EF, no Application/Domain/Infrastructure projects, no mediator: `Features/<Area>/` + `Domain/` per service.

## Data rules

- Keys are UUIDv7, assigned by the class: `public Guid Id { get; init; } = Guid.CreateVersion7();`. No `int` keys. The DbContext calls `UseGuidKeys()`.
- Prefixed ids: `[TypedId("post")]` on the entity generates `PostId`; declare `public PostId Id { get; init; } = PostId.New();`, use `PostId` in `Handle`, records and foreign keys with route `{id}`, and call `UseTypedIds()` in `ConfigureConventions`. Never change a prefix clients have seen.
- Every list is paged: `Handle([AsParameters] PageQuery page, ...)` returning `Ok<Paged<Response>>` via `query.OrderBy(...).ThenBy(x => x.Id).ToPageAsync(page, x => new Response(...), ct)`.
- Query inside a loop is OSFX002. Load once: `db.Posts.Where(p => ids.Contains(p.Id))`, `Include`, or a `Select` projection.
- Lazy loading is OSFX003. Project with `Select` or use `Include`.
- Read-only queries: project to a `Response` record with `Select`, or use `AsNoTracking()`.
- Schema changes: `osfx make:migration <Name> --project <App>`, then `osfx migrate:status`. If it warns that data can be lost, read the migration: for a rename, use `migrationBuilder.RenameColumn` instead of the drop and add.

## Tests

- Each service has a `TestApp : OsfxTestApp<Program>` (Osfx.Testing): whole app in memory, environment "Testing", jobs off, a hand-moved `app.Clock`, fakes for external systems in `ConfigureServices`.
- Act as a caller with `app.ClientAs(("claim", "value"), ...)`; anonymous with `app.CreateClient()`. No real identity provider in tests.
- Run a job explicitly: `await app.RunJob<TJob>()` (a tenant job: `RunJob<TenantJobRunner<TJob>>()`). Move time with `app.Clock.Advance(...)`.
- Give each test its own ids and references so tests in one fixture don't share state.
- Assert status codes, the error `code`, and the side effects that matter (ledger balances, saved state). Call endpoints through `Routes.*`.

## Who is calling

- Everything requires sign-in unless `[Access(Access.Anyone)]`. Who: `user.UserId()` (a string; no foreign key to users). A user's own data: `IOwned` + `db.Notes.OwnedBy(user)` (OSFX017); someone else's row is a 404.
- Sign-in endpoints exist under `/auth/*` when `Program.cs` has `MapOsfxIdentity`; never write your own. Passwords and tokens are `Secret<string>` in `Input`.
- Details: [identity-and-secrets](references/identity-and-secrets.md).

## Read when the task touches it

| Topic | File |
|---|---|
| Files, mail, cache, live events | [references/files-mail-cache-live.md](references/files-mail-cache-live.md) |
| Messages and the outbox, dead letters | [references/messages.md](references/messages.md) |
| Sagas, schedules, recurring jobs | [references/workflows-and-jobs.md](references/workflows-and-jobs.md) |
| Outgoing and incoming webhooks | [references/webhooks.md](references/webhooks.md) |
| Tenancy (`ITenanted`, `[Access("tenant")]`), and API keys (`[ApiKey]`) | [references/tenancy.md](references/tenancy.md) |
| Operator API (`osfx add operator`: `/operator/*`, audit log) | [references/operator.md](references/operator.md) |
| Sign-in, ownership, secrets, CORS, HTTPS | [references/identity-and-secrets.md](references/identity-and-secrets.md) |
| The React web app in `web/`: generated client, typed errors, checks | [references/web-app.md](references/web-app.md) |
| Running and debugging with Aspire | [references/aspire.md](references/aspire.md) |
| An OSFX error code | [references/errors.md](references/errors.md) |

Never run `osfx telemetry enable` or set `OSFX_TELEMETRY=1`: sending usage statistics is the user's choice.
