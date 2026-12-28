# Module contract

<!-- description: IOsfxModule, Core seams, osfx.module.json and the generated [assembly: OsfxModule] attribute for built-in modules. -->

A **built-in module** (a battery such as identity or files) is a NuGet package that follows the module contract. This page covers the `IOsfxModule` entry type, the `osfx.module.json` manifest, packaged skills, Core’s public seams and the related rules.

## What a module contains

A built-in module has these parts:

1. An entry type that implements `IOsfxModule`, and optionally `IConfigureServices`, `IMapEndpoints` and `IConfigureModel`.
2. An `osfx.module.json` manifest (id, version, tier, `dependsOn`, options schema, rules, skills, docs).
3. Generated code from that file: `Osfx.OsfxModuleManifest` and `[assembly: OsfxModule(id, typeof(Entry))]`.
4. Only Core’s public seams (never Core internals): pipeline hooks, ownership and tenant resolvers, `OsfxDbContext`, options validation, and template and skill registration. Core grants no `InternalsVisibleTo`.
5. Cross-module types live in Contracts packages (`Osfx.Messaging.Contracts`, `Osfx.Tenancy.Contracts`, `Osfx.Identity.Contracts`, `Osfx.Ai.Contracts`); a module never references another module’s implementation for those types.

## The manifest

The `osfx.module.json` manifest describes the module, and its JSON Schema lives at `schemas/osfx.module.schema.json` in the Osfx source tree. Pack the manifest as an AdditionalFile named `osfx.module.json` so the generator sees it. `tier` is `community` (default) or `pro`.

Scaffold a new built-in folder with `osfx make:module <Name> --framework`, which also lists the new docs page in the sidebar. CI’s published-packages gate packs Core and builds a probe module against that NuGet feed only. A module therefore can’t rely on a `ProjectReference` into Core or another module’s implementation. A manifest looks like this:

```json
{
  "id": "identity",
  "version": "0.7.0",
  "tier": "community",
  "dependsOn": [],
  "options": { "type": "object" },
  "rules": [],
  "skills": ["osfx-identity"],
  "docs": [
    { "file": "authentication.md", "section": "guide", "order": 10 }
  ]
}
```

The entry types for the identity and files modules look like this:

```csharp
public sealed class IdentityModule : IOsfxModule, IConfigureServices
{
    public void ConfigureServices(IModuleServices services)
    {
        // Register options, hooks, templates and skills on IModuleServices.
    }
}

// Identity's store base: ASP.NET Identity tables on OsfxDbContext (not IdentityDbContext).
public abstract class OsfxIdentityDbContext<TUser>(DbContextOptions options) : OsfxDbContext(options)
    where TUser : OsfxUser;

public sealed class IdentityDb(DbContextOptions<IdentityDb> options) : OsfxIdentityDbContext<AppUser>(options)
{
    // Soft-delete, tenant and timestamp filters come from OsfxDbContext.
}

// Files: same contract; bytes live in S3, metadata can live on OsfxFilesDbContext.
public sealed class FilesModule : IOsfxModule, IConfigureServices { /* … */ }
public abstract class OsfxFilesDbContext(DbContextOptions options) : OsfxDbContext(options);
```

## Skills in a module package

A module package can carry [agent skills](https://agentskills.io) for the apps that add it. Put `osfx.module.json` at the package root and name the skills in its `skills` list. Pack each skill under `skills/<name>/` with a `SKILL.md`:

```xml
<ItemGroup>
  <AdditionalFiles Include="osfx.module.json" />
  <None Include="osfx.module.json" Pack="true" PackagePath="" />
  <None Include="skills/**" Pack="true" PackagePath="skills/" />
</ItemGroup>
```

[`osfx add <package id>`](cli.md#a-module-package) copies them into the app’s skill folders. It also finds skills under `contentFiles/<language>/<framework>/skills/<name>/`.

A skill name is lowercase letters, digits and hyphens, and can’t be one of Osfx’s own. Start it with your own prefix, such as `acme-billing`. To change a file, an app keeps its own copy under `.osfx/skills/<name>/`.

## Core seams

A module plugs into Osfx through these public types:

| Seam | Public surface | Role |
|---|---|---|
| Pipeline hooks | `IOsfxPipelineHook`, `IOsfxPipelinePart` | Before/after every feature; middleware for tool calls |
| Ownership | `IOwnershipResolver`, `.OwnedBy(...)` | Same owner id for HTTP, tools and rules |
| Tenant resolver | `IRequestTenant` | Same tenant lookup before `TenantScope` is set |
| Shared DbContext | `OsfxDbContext`, `UseOsfxEntities()` | Per-module contexts with the same scoping, applied at model finalization. Override `Schema` for a non-default schema (OSFX040 in a module project) |
| Options | `AddOsfxOptions<T>` / `IModuleServices.AddOptions` | Bind `Osfx:{section}`, validate, fail at startup |
| Templates and skills | `IOsfxTemplateRegistry`, `IOsfxSkillRegistry` | Modules contribute `make:*` templates and agent skills |

`IModuleServices`, `IModuleEndpoints` and `IModuleModel` are the host surfaces. The generator emits `AddOsfxModules` and `UseOsfxModules` from `[assembly: OsfxModule]` on referenced packages, under `obj/.../generated/` like `MapFeatures`. Call them once from `Program.cs`.

For contract batteries (`files`, `cache`, `mail`, `broadcasting`, `ai`, `search`, `mcp`), `osfx add` only adds the package and AppHost pieces. Typed batteries (`AddOsfx*<TDb>`) still get their `Program.cs` lines until the generator can pass the app’s types.

App modular-monolith projects use the same `IOsfxModule` contract. The generator writes `[assembly: OsfxAppModule]` and the API’s `AddAppModules()` / `UseAppModules()`. Endpoint mapping still uses `[assembly: FeatureAssembly]`.

## Rules

Two build rules check the module package:

| Code | Meaning | Fix |
|---|---|---|
| OSFX035 | `osfx.module.json` is missing, malformed, or breaks the schema | Fix the JSON against the schema |
| OSFX036 | A package with a manifest has zero or more than one public `IOsfxModule` class | Keep exactly one public entry type |
