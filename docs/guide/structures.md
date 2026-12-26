# Project structures

<!-- description: Single project or modular monolith: what osfx new makes, the module rules and how to add modules. -->

`osfx new` makes a single project or a modular monolith. Both keep the [vertical slice](../concepts.md): an endpoint is one static class, with its data next to it. Neither has `Core`/`Infrastructure` layers or repositories, so a slice uses its `DbContext` directly.

| | Single project (default) | Modular monolith |
|---|---|---|
| Projects | One | An API project, one or more modules, each module’s Contracts |
| Use it for | Small services and most new apps | An app whose parts change for different reasons, or are owned by different teams |
| Boundaries | Folders | Projects, enforced by the compiler and the build |
| Create | `osfx new Shop` | `osfx new Shop --structure modular-monolith` |

After `osfx new`, run `osfx check` in the app’s folder to build and test either structure.

## Single project

A single project keeps features, data and `Program.cs` together, with one test project:

```text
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

Create one, and name the first module if you like:

```bash
osfx new Shop --structure modular-monolith                    # first module: Shop.Core
osfx new Shop --structure modular-monolith --module Posts     # first module: Shop.Posts
```

Name the first module `Core` when you don’t know the boundaries yet, and split it later. Name it for what it holds (`Posts`) when you do. The rules are the same, but watch `Core`, because it tends to collect everything.

`Api`, `Tests`, `Contracts`, `Identity`, `Shared` and `Kernel` can’t be module names.

### The rules

The compiler, the build or `osfx check` enforce most module boundaries, and the rest are conventions:

| Rule | Enforced by |
|---|---|
| A module’s types are `internal`; only its Contracts project is public | The compiler |
| A module references only Contracts projects, never the API or another module | The build: [OSFX027](../reference/analyzers.md) |
| A Contracts project references no package, no ASP.NET and only other Contracts projects | The build: OSFX027 |
| Every module project is referenced by the API (so `MapFeatures` can map it) | [`osfx check`](../reference/cli.md#osfx-check) |
| Each module’s model matches its migrations | [`osfx check`](../reference/cli.md#osfx-check) (pending model changes) |
| The API project has no `[Endpoint]` classes | The analyzer: OSFX028 |
| A module has its own `DbContext`, schema and migrations; no joins or foreign keys across modules | Convention, and the compiler: another module’s `DbContext` isn’t visible |
| Modules talk through Contracts or [messages](messaging.md), never entities | Convention |

Each project declares its role in its `.csproj` (`<OsfxProject>api|module|contracts</OsfxProject>`), and `Directory.Build.props` declares `<OsfxStructure>modular</OsfxStructure>`. The generator, the build and the `osfx` commands read them.

### How it fits together

The API project composes the modules at build and run time:

- **Endpoints.** Each module gets one public entry that the generator writes (`[assembly: FeatureAssembly(...)]` plus `MapFeatures`); `app.MapFeatures()` in the API project maps every referenced module. A normal build writes both files under `obj/.../generated/Osfx.Generators/.../OsfxEndpointMappings.g.cs`. `Routes.CreateNote()` is in the module’s namespace (`Shop.Core.Routes`), and the test project has it in scope.
- **Data.** One database, one schema per module (`core`, `identity`), each with its own `__EFMigrationsHistory`. Postgres under Aspire; SQLite for the tests, where the modules share one file.
- **Migrations.** The AppHost runs one migrations resource per module, before the API starts. Create one with `osfx make:migration AddTags --project src/Shop.Core`.
- **Commands.** `osfx map` indexes every module. `osfx make:feature Notes/DeleteNote --project src/Shop.Core` writes the endpoint into the module and its test into the tests project; with several modules, name one with `--project` (the error lists them).

### More modules, and batteries

`osfx make:module Billing` in a modular monolith adds a second app module, with:

- Its project and `Billing.Contracts`
- The solution entries
- The API’s reference and its two lines in `Program.cs`
- The AppHost’s migrations resource
- The tests’ reference
- A first migration

The command changes nothing it isn’t sure about. Instead, it prints what to do by hand and exits with 1. It refuses names the app uses (`Api`, `Tests`, `Contracts`, `Identity`…).

In the Osfx source tree, the same command (or `osfx make:module Billing --framework`) scaffolds a built-in `modules/billing/` folder instead; see [Module contract](../reference/module-contract.md).

Batteries (`osfx new --with messaging,cache`, `osfx add jobs`) go in these places:

- The package: the module and the API project
- The service lines: the module’s `Add<Module>` and `Use<Module>`
- The middleware line: the API’s `Program.cs`
- The tables: the module’s context and migration

With several modules, `osfx add` needs `--project src/Shop.Core` to say which module owns the data.

### Messages between modules

Modules send each other messages that the publisher defines. Put the message in the publisher’s Contracts project (`public sealed record NoteCreated(...)`), reference that Contracts project from the listener, and write the handler as a **public** static class (Wolverine can’t call internal ones). Publish with `IDbContextOutbox<CoreDb>`, so the message is saved with the data.

 With messaging in the app, `osfx make:module` registers each new module’s context with Wolverine (`AddDbContextWithWolverineIntegration`) so its handlers can take it. A handler that takes a module’s context makes that context and its entities public; that is the one place a module’s data type is public.

### Not yet

Modular monoliths have two gaps:

- Moving a single project into a modular monolith isn’t automated.
- The AppHost’s migrations resources run under `aspire run` (checked by hand on a generated app with three modules) but not under the Aspire testing builder, so an end-to-end test has to apply each module’s migrations itself.
