# How Osfx works

<!-- description: The parts of Osfx, what happens to a request, how an app is laid out, and the rules the build enforces. -->

Osfx has four parts, and you can read what each one does. This page shows the parts, a request, an app’s layout, where data lives and the rules. Nothing happens by reflection scanning or a convention you can’t see.

| Part | Does |
|---|---|
| **Runtime** (`Osfx`, `Osfx.Identity`, …) | `AddOsfx()` and `UseOsfx()` configure ASP.NET Core: auth, errors, OpenAPI, CORS, limits. |
| **Source generator** | At build time, turns each `[Endpoint]` class into a normal Minimal API mapping (`app.MapFeatures()`) and a typed URL (`Routes.X()` or `Routes.<Feature>.X()`). The mapping file is also written under `obj/.../generated/` on a normal build. |
| **Analyzers** | Turn known mistakes into build errors (`OSFX...`), each saying the fix. |
| **CLI** | `osfx` creates files and keeps build output short. |

## One endpoint

This is the one a new app comes with:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("POST", "/notes")]
[Access(Access.Authenticated)]
public static class CreateNote
{
    public sealed record Input([Required, StringLength(200)] string Title);

    public static async Task<Created<ShowNote.Response>> Handle(
        Input input, AppDb db, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    {
        var note = new Note { OwnerId = user.UserId(), Title = input.Title.Trim(), CreatedAt = clock.GetUtcNow().UtcDateTime };
        db.Notes.Add(note);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ShowNote(note.Id), new ShowNote.Response(note.Id, note.Title, note.CreatedAt));
    }
}
```

`Osfx` itself needs no `using`: the package adds it to every file. It also makes every `OSFX` rule an error.

## A request

Each request passes the same checks in the same order.

1. Errors, CORS, authentication, rate limiting, cross-site check, authorization, in that order (`app.UseOsfx()`).
2. The input is validated. Invalid: `400` with field errors; `Handle` never runs.
3. `Handle` runs with its parameters bound as in any Minimal API.
4. What it returns is one of the outcomes declared in its signature.

## An app

Every app has the same layout.

```
src/Shop/
  Program.cs          wiring
  Features/<Area>/    one file per endpoint or message handler
  Domain/             aggregates and outcome unions, only where there are real rules
  Data/               DbContext and migrations
src/Shop.AppHost/     Aspire: Postgres, migrations, the API
tests/Shop.Tests/     the whole app in memory
```

There are no controllers, services-by-default, repositories or mediator. Shared logic is a normal class you write when two features need it. For an app split into modules, see [project structures](guide/structures.md).

## Where the data lives

How you run the app decides the database.

| You run | Database | Schema comes from |
|---|---|---|
| `dotnet run --project src/Shop` | SQLite, `src/Shop/shop.db` | The model, when the file is first created. Never updated |
| `aspire run` | Postgres in a container | EF migrations, applied before the API starts |
| `dotnet test`, `osfx check` | SQLite, a temporary file | The model |

To change it safely, see [change the model](guide/domain-and-data.md#change-the-model).

## Batteries

An app has only what you chose. `osfx new --with cache,jobs` picks at the start; `osfx add mail` adds later. Each one is a package; modules on the contract are wired by generated `AddOsfxModules` / `UseOsfxModules`, and where needed an AppHost resource or a migration. See [Batteries](guide/modules.md).

## The rules on one screen

These conventions hold in every Osfx app.

- One endpoint is one static class in `Features/<Area>/`, with `[Endpoint]`, `[Access]` and one `Handle`.
- Input is a record, validated before `Handle` runs.
- Expected failures are values (unions, `Problem`), never exceptions. Every error has a stable `code`.
- A user’s rows are `IOwned` and read through `.OwnedBy(user)`.
- Aggregates only where business rules live; change them only through methods.
- No query inside a loop, no lazy loading, no secrets in responses: the compiler enforces it.
- Run `osfx check` until it prints `osfx check: ok`.

Every rule is in the [build rules](reference/analyzers.md).

## Why unions and `Results<...>`

`Handle`’s signature lists every outcome. The compiler checks that each is handled, and the OpenAPI document is built from the same list, so the contract can’t drift from the code. See [Results and errors](guide/results-and-errors.md).

## Leaving the paved road

Osfx doesn’t wrap ASP.NET Core. Map any endpoint with `app.MapGet`, add middleware, or configure options as usual. Endpoints you map yourself still require sign-in unless you call `.AllowAnonymous()`.
