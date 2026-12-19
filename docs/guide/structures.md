# Project structures

<!-- description: Single project or modular monolith: what osfx new makes, the module rules and how to add modules. -->

`osfx new` makes one of two structures. Both keep the [vertical slice](../concepts.md): an endpoint is one static class, with its data next to it. Neither is layered (no `Core`/`Infrastructure` layers, no repositories): a slice talks to its `DbContext` directly.

| | Single project (default) | Modular monolith |
|---|---|---|
| Projects | One | An API project, one or more modules, each module's Contracts |
| Use it for | Small services and most new apps | An app whose parts change for different reasons, or are owned by different teams |
| Boundaries | Folders | Projects, enforced by the compiler and the build |
| Create | `osfx new Shop` | `osfx new Shop --structure modular-monolith` |

After `osfx new`, run `osfx check` in the app's folder: it builds and tests either structure.

## Single project

```
src/Shop/            Features/, Data/, Program.cs
tests/Shop.Tests/
```

## Modular monolith

One deployable app, built from modules. Each module owns its endpoints, its domain and its data. The API project only composes them.

```
src/Shop.Api/               Program.cs, appsettings. No endpoints, no data
src/Shop.Core/              Features/, Data/CoreDb + Migrations (types are internal)
src/Shop.Core.Contracts/    what other modules may use: ids, messages, read models
src/Shop.Identity/          users and sign-in, with its own IdentityDb (unless --without identity)
tests/Shop.Tests/           the whole app in memory
```

```bash
osfx new Shop --structure modular-monolith                    # first module: Shop.Core
osfx new Shop --structure modular-monolith --module Posts     # first module: Shop.Posts
```

Name the first module `Core` when you don't know the boundaries yet; split it later. Name it for what it holds (`Posts`) when you do. The rules are the same. `Core` is the name that collects everything, so keep an eye on it. `Api`, `Tests`, `Contracts`, `Identity`, `Shared` and `Kernel` can't be module names.

### The rules

| Rule | Enforced by |
|---|---|
| A module's types are `internal`; only its Contracts project is public | The compiler |
| A module references only Contracts projects, never the API or another module | The build: [OSFX027](../reference/analyzers.md) |
| A Contracts project references no package, no ASP.NET and only other Contracts projects | The build: OSFX027 |
| The API project has no `[Endpoint]` classes | The analyzer: OSFX028 |
| A module has its own `DbContext`, schema and migrations; no joins or foreign keys across modules | Convention, and the compiler: another module's `DbContext` isn't visible |
| Modules talk through Contracts or [messages](messaging.md), never entities | Convention |

Each project says what it is in its `.csproj` (`<OsfxProject>api|module|contracts</OsfxProject>`), and `Directory.Build.props` says `<OsfxStructure>modular</OsfxStructure>`. The generator, the build and the `osfx` commands read them.

### How it fits together

- **Endpoints.** Each module gets one public entry that the generator writes; `app.MapFeatures()` in the API project maps every referenced module. `Routes.CreateNote()` is in the module's namespace (`Shop.Core.Routes`), and the test project has it in scope.
- **Data.** One database, one schema per module (`core`, `identity`), each with its own `__EFMigrationsHistory`. Postgres under Aspire; SQLite for the tests, where the modules share one file.
- **Migrations.** The AppHost runs one migrations resource per module, before the API starts. Create one with `osfx make:migration AddTags --project src/Shop.Core`.
- **Commands.** `osfx map` indexes every module. `osfx make:feature Notes/DeleteNote --project src/Shop.Core` writes the endpoint into the module and its test into the tests project; with several modules, name one with `--project` (the error lists them).

### More modules, and batteries

`osfx make:module Billing` adds a second module: its project and `Billing.Contracts`, the solution entries, the API's reference and its two lines in `Program.cs`, the AppHost's migrations resource, the tests' reference and a first migration. It changes nothing it isn't sure about, prints what to do by hand and exits with 1. Names the app uses (`Api`, `Tests`, `Contracts`, `Identity`...) are refused.

Batteries (`osfx new --with messaging,cache`, `osfx add jobs`) go where they belong: the package into the module and the API project, the service lines into the module's `Add<Module>` and `Use<Module>`, the middleware line into the API's `Program.cs`, the tables into the module's context and migration. With several modules, `osfx add` needs `--project src/Shop.Core` to say which module owns the data.

### Messages between modules

Put the message in the publisher's Contracts project (`public sealed record NoteCreated(...)`), reference that Contracts project from the listener, and write the handler as a **public** static class (Wolverine can't call internal ones). Publish with `IDbContextOutbox<CoreDb>`, so the message is saved with the data. With messaging in the app, `osfx make:module` registers each new module's context with Wolverine (`AddDbContextWithWolverineIntegration`) so its handlers can take it. A handler that takes a module's context makes that context and its entities public; that is the one place a module's data type is public.

### Not yet

- Moving a single project into a modular monolith isn't automated.
- The AppHost's migrations resources run under `aspire run` (checked by hand on a generated app with three modules) but not under the Aspire testing builder, so an end-to-end test has to apply each module's migrations itself.
