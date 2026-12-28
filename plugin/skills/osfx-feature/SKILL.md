---
name: osfx-feature
description: Build or change a feature in an Osfx app (ASP.NET Core 11 + EF Core 11, one static class per endpoint under Features/). Use when adding or changing an endpoint, entity, query, migration, test, access rule or web screen. Not for other .NET apps.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI (dotnet tool Osfx.Cli). Works with any agent that can run shell commands.
metadata:
  version: "0.8-preview"
---

# Features in an Osfx app

Each HTTP endpoint is a static class in `Features/<Area>/`. A source generator maps them and builds typed URLs. Analyzers turn unsafe patterns into build errors.

## The loop

Pass names and options to `osfx` as arguments; don't rely on its prompts.

1. `osfx map`: endpoints, models and features in one short read.
2. A new entity first: `osfx make:entity <Name>` (`--tenant`, `--shared`), then its properties. `osfx make:feature <Area>/<VerbNoun>`: an endpoint and a failing test. The verb sets the method: Create/Add → POST, Update/Edit/Rename → PUT, Delete/Remove → DELETE, others → GET. Override with `--route`, `--method`, `--access anyone|authenticated|<Policy>`.
3. Finish the scaffold: its `Input`, `Response`, ownership or tenant filter and paging are placeholders. Then write the test.
4. A model change needs `osfx make:migration <Name>`.
5. `osfx check --filter "Category!=Aspire"` until it prints `osfx check: ok` (the `osfx-check` skill). In a modular monolith or multi-service app, `osfx check --module <Name>` or `--service <Name>` checks one slice while you work.

With a `web/` folder, the build regenerates `client/`: commit it with the endpoint.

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

## Where code goes

```
Features/Orders/CreateOrder.cs   endpoint, with its Input and Response
Features/Orders/OrderPricing.cs  logic the Orders endpoints share
Data/Order.cs                    entity, with its EF rules in a nested Configuration
Data/AppDb.cs                    DbSets and wiring only
Integrations/<System>/           client for another system
```

One top-level type per file (a union and its cases may share one). Keep a file under 250 lines. More in [references/structure.md](references/structure.md). Where another .NET skill says otherwise, these win. A modular monolith (`OsfxStructure` = `modular` in `Directory.Build.props`) or a multi-service app (`multi-service`): the `osfx-module` skill. Pass `--project` for the host or module you are changing.

## Rules

- `Input` is validated before `Handle`. Don't re-validate. Never hard-code a path: `Routes.<Class>(args)` or `Routes.<Feature>.<Class>(args)`. Time comes from `TimeProvider`.
- Return `TypedResults.*` and declare every outcome in `Results<...>`. Expected failures are results, not exceptions (OSFX011). Error codes are API contract: never change one.
- Everything needs sign-in unless `[Access(Access.Anyone)]`. A user's own rows: `IOwned` + `.OwnedBy(user)` (OSFX017 reads, OSFX038 writes). Someone else's row is a 404.
- Tenant rows: `ITenanted` + `[Access("tenant")]`. Never filter by `TenantId` yourself.
- Change or remove only a row you loaded through that filter. Never build one from an id and `Attach` or `Update` it.
- Every list is paged. No queries in loops (OSFX002), no lazy loading (OSFX003).
- Keys are `Guid.CreateVersion7()` or a `[TypedId]`, never `int`.
- A schema change needs a migration. SQLite (`dotnet run`) does not apply them: see [data](references/data.md#change-the-model).
- A battery is added with `osfx add <name>`, not by hand; each has its own `osfx-<name>` skill (`osfx-tenancy`, `osfx-files`, `osfx-messaging`, …).
- No repositories over EF, no Application/Domain/Infrastructure projects, no mediator.
- A call that moves money or calls another system carries an idempotency key derived from the request.
- Never skip a rule to get a build passing: ask the user first (the `osfx-fix-rule` skill).

## Read when the task touches it

| Job | File |
|---|---|
| Endpoints, validation, errors, retries, filters, versions | [references/endpoints.md](references/endpoints.md) |
| Where new code goes, when to extract it | [references/structure.md](references/structure.md) |
| Model, ownership, paging, migrations, aggregates | [references/data.md](references/data.md) |
| Tests | [references/testing.md](references/testing.md) |
| Sign-in, roles, secrets, CORS, HTTPS | [references/identity-and-secrets.md](references/identity-and-secrets.md) |
| The React web app in `web/` | [references/web-app.md](references/web-app.md) |
| Run and debug with Aspire | [references/aspire.md](references/aspire.md) |

Not covered here: fetch https://osfx.dev/llms.txt and read the page it lists.

Never run `osfx telemetry enable` or set `OSFX_TELEMETRY=1`: sending usage statistics is the user's choice.
