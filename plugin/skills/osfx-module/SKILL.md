---
name: osfx-module
description: Add a battery to an Osfx app, or work with modules (app modules in a modular monolith, or built-in IOsfxModule packages). Use when the app needs files, mail, tenancy, jobs or another battery, a new module, or code crosses a module boundary (OSFX027, OSFX028).
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI (dotnet tool Osfx.Cli).
metadata:
  version: "0.8-preview"
---

# Batteries and modules

"Module" means two things: a built-in module (a battery, a NuGet package) and an app module (a project pair in a modular monolith).

## Add a battery

`osfx add <name>` writes the package, the `Program.cs` line, the AppHost resource and any migration. Never add one by hand, and don't write your own version of one. Then read its skill.

| Need | Battery (skill `osfx-<name>`) |
|---|---|
| Cache, files, mail, live events | `cache`, `files`, `mail`, `broadcasting` |
| Work after a request, schedules | `messaging`, `jobs` (workflows come with messaging) |
| Webhooks in or out | `webhooks` (`webhook-inbox` to receive only) |
| Organisations, their API keys, running the service | `tenancy`, `api-keys`, `operator` |
| Models, search, agents | `ai`, `search`, `agents` |
| Tools for outside agents | `mcp`, `agent-auth` |

`identity` is chosen only at `osfx new`. `osfx add web` adds the React app (`web/`). If `add` prints lines to paste, paste them. A module outside Osfx is added by its package id (`osfx add Acme.Billing@1.2.0`), which installs the skills it ships.

## App modules (modular monolith)

`Directory.Build.props` has `OsfxStructure` = `modular`.

- `src/<App>.Api` only composes (no endpoints, OSFX028). Features, data and migrations are in `src/<App>.<Module>`, whose types are `internal`. `<Module>.Contracts` holds what other modules may use (ids, messages, read models; no packages).
- Each module has one `internal` `IOsfxModule` (`ConfigureServices` / `MapEndpoints`). The API calls generated `AddAppModules()` / `UseAppModules()` once; do not add per-module lines to `Program.cs`.
- The API must `ProjectReference` every module (`osfx check` fails on an orphan; otherwise `MapFeatures` never maps it).
- A module references only other modules' Contracts (OSFX027). Cross a module with a Contracts type or a message, never an entity or `DbContext`. A handler for another module's message is in a module that references that Contracts project.
- A module `OsfxDbContext` sets a non-default schema: override `Schema` (OSFX040).
- `osfx make:module <Name>` adds one and does not edit `Program.cs`. Pass `--project src/<App>.<Module>` to `make:*` commands. `osfx map` indexes every module. `osfx check --module <Name>` (or `--service <Name>` in multi-service) checks that slice; unscoped `osfx check` is the full gate.
- Multi-service (`OsfxStructure` = `multi-service`): hosts share `src/<App>.Contracts`. Add a host with `osfx make:service <Name>` (`--kind api|worker`). Each added API has its own database and AppHost migrations. `osfx make:module` needs `--service <Api>` when several APIs exist; the module uses that host's `ConnectionName`.
- `osfx add <battery> --project src/<App>.<Module>` puts it in the module that owns the data.

## Built-in modules

A built-in module is a package with one public `IOsfxModule` entry type (OSFX036) and an `osfx.module.json` (OSFX035). Writing one (`osfx make:module <Name> --framework`), its hooks, resolvers and `OsfxDbContext`: [references/modules.md](references/modules.md).
