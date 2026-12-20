---
name: osfx
description: Build or change features in an Osfx app (ASP.NET Core 11 + EF Core 11, endpoints as static classes under Features/, the `osfx` CLI). Use when adding an endpoint, changing a feature or the data model, writing tests, adding a battery (cache, files, mail, messaging, webhooks, jobs, tenancy, API keys, AI, search, agents, MCP, agent auth), publishing or handling a message, or fixing an OSFX error (OSFX001-OSFX034). Not for other .NET apps.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI (dotnet tool Osfx.Cli). Works with any agent that can run shell commands.
---

# Working in an Osfx app

Each HTTP endpoint is a static class in `Features/<Area>/`. A source generator maps them and builds typed URLs. Analyzers turn unsafe patterns into build errors.

## The loop

Pass names and options to `osfx` as arguments; don't rely on its prompts.

1. `osfx map`: endpoints, models and features in one short read.
2. A new entity first: `osfx make:entity <Name>` (`--tenant`, `--shared`), then its properties. `osfx make:feature <Area>/<VerbNoun>`: an endpoint and a failing test. The verb sets the method: Create/Add → POST, Update/Edit/Rename → PUT, Delete/Remove → DELETE, others → GET. Override with `--route`, `--method`, `--access anyone|authenticated|<Policy>`.
3. Finish the scaffold: its `Input`, `Response`, ownership or tenant filter and paging are placeholders. Then write the test.
4. `osfx check --filter "Category!=Aspire"` until it prints `osfx check: ok`. It prints only errors and failing tests. Run without the filter (needs Docker) before finishing a change that touches data or startup. It lists layout warnings too (several types in a file, an entity in the DbContext file, a file over 250 lines, an untested endpoint): fix the ones in code you wrote.
5. Never skip a rule (`[AllOwners]`, `#pragma`, `NoWarn`) to get a build passing: ask the user first. `check` lists every skip; report new ones.

With a `web/` folder, also run `osfx client` after changing an endpoint.

## Shape

```csharp
[Endpoint("POST", "/orders")]
[Access(Access.Authenticated)]   // required (OSFX001)
public static class CreateOrder  // static, one public static Handle (OSFX005)
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Created<ShowOrder.Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = new Order { OwnerId = user.UserId(), Product = input.Product.Trim(), Quantity = input.Quantity };
        db.Orders.Add(order);
        await db.SaveChangesAsync(ct);
        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
}
```

`Directory.Build.props` has `OsfxStructure` = `modular` in a modular monolith; otherwise the app is one project.

- Modular: `src/<App>.Api` only composes (no endpoints, OSFX028). Features, data and migrations are in `src/<App>.<Module>`, whose types are `internal`. `<Module>.Contracts` holds what other modules may use (ids, messages, read models; no packages).
- Pass `--project src/<App>.<Module>` to `make:*` commands. `osfx map` indexes every module.
- A module references only other modules' Contracts (OSFX027). Cross a module with a Contracts type or a message, never an entity or `DbContext`.
- `osfx add <battery> --project src/<App>.<Module>` puts it in the module that owns the data; `osfx make:module <Name>` adds one. A handler for another module's message is in a module that references that Contracts project.

## Where code goes

```
Features/Orders/CreateOrder.cs   endpoint, with its Input and Response
Features/Orders/OrderPricing.cs  logic the Orders endpoints share
Data/Order.cs                    entity, with its EF rules in a nested Configuration
Data/AppDb.cs                    DbSets and wiring only
Integrations/<System>/           client for another system
```

One top-level type per file (a union and its cases may share one). Keep a file under 250 lines. More in [references/structure.md](references/structure.md). Where another .NET skill says otherwise, these win.

## Rules

- `Input` is validated before `Handle`. Don't re-validate. Never hard-code a path: `Routes.<Class>(args)`. Time comes from `TimeProvider`.
- Return `TypedResults.*` and declare every outcome in `Results<...>`. Expected failures are results, not exceptions (OSFX011). Error codes are API contract: never change one.
- Everything needs sign-in unless `[Access(Access.Anyone)]`. A user's own rows: `IOwned` + `.OwnedBy(user)` (OSFX017). Someone else's row is a 404.
- Tenant rows: `ITenanted` + `[Access("tenant")]`. Never filter by `TenantId` yourself.
- Change or remove only a row you loaded through that filter. Never build one from an id and `Attach` or `Update` it.
- Every list is paged. No queries in loops (OSFX002), no lazy loading (OSFX003).
- Keys are `Guid.CreateVersion7()` or a `[TypedId]`, never `int`.
- A schema change needs a migration. SQLite (`dotnet run`) does not apply them: see [data](references/data.md#change-the-model).
- A battery is added with `osfx add <name>`, not by hand: `cache files mail broadcasting messaging webhooks webhook-inbox jobs tenancy api-keys ai search agents mcp agent-auth operator`. Identity is chosen only at `osfx new`.
- No repositories over EF, no Application/Domain/Infrastructure projects, no mediator.
- A call that moves money or calls another system carries an idempotency key derived from the request.

## Read when the task touches it

| Job | File |
|---|---|
| Endpoints, validation, errors, retries, filters, versions | [references/endpoints.md](references/endpoints.md) |
| Where new code goes, when to extract it | [references/structure.md](references/structure.md) |
| Model, ownership, paging, migrations, aggregates | [references/data.md](references/data.md) |
| Tests | [references/testing.md](references/testing.md) |
| Sign-in, roles, secrets, CORS, HTTPS | [references/identity-and-secrets.md](references/identity-and-secrets.md) |
| Organisations (tenancy) | [references/tenancy.md](references/tenancy.md) |
| API keys for customers' machines | [references/api-keys.md](references/api-keys.md) |
| Outgoing and incoming webhooks | [references/webhooks.md](references/webhooks.md) |
| Messages, outbox, dead letters | [references/messages.md](references/messages.md) |
| Jobs, schedules, sagas | [references/workflows-and-jobs.md](references/workflows-and-jobs.md) |
| Files, mail, cache, live events | [references/files-mail-cache-live.md](references/files-mail-cache-live.md) |
| `[Tool]`, MCP, Agent Auth | [references/tools.md](references/tools.md) |
| Model calls, search, in-app agents | [references/ai.md](references/ai.md) |
| Operator API | [references/operator.md](references/operator.md) |
| The React web app in `web/` | [references/web-app.md](references/web-app.md) |
| Run and debug with Aspire | [references/aspire.md](references/aspire.md) |
| An OSFX error code | [references/errors.md](references/errors.md) |

Not covered here: fetch https://osfx.dev/llms.txt and read the page it lists.

Never run `osfx telemetry enable` or set `OSFX_TELEMETRY=1`: sending usage statistics is the user's choice.
