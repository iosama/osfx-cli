# Built-in modules

A built-in module is a NuGet package: `IOsfxModule` entry type, `osfx.module.json` (id, version, `tier` `community`|`pro`, dependsOn, options, rules, skills, docs), generated `[assembly: OsfxModule]`. Use only Core's public seams — never Core internals (Core grants no `InternalsVisibleTo`). Shared types for other modules live in `Osfx.*.Contracts` (Messaging, Tenancy, Identity, Ai). Scaffold with `osfx make:module <Name> --framework`.

## Skills for apps

List them in the manifest's `skills`, and pack `osfx.module.json` at the package root and each skill under `skills/<name>/` (with `SKILL.md`): `osfx add <package id>` installs them. Prefix the names with your own, not `osfx-`.

## Host wiring

`Program.cs` calls generated `AddOsfxModules()` / `UseOsfxModules()` once. They run each referenced module's `IConfigureServices` / `IMapEndpoints` in `dependsOn` order. After a normal build the wiring is under `obj/.../generated/Osfx.Generators/.../OsfxModuleWiring.g.cs`. Contract batteries (`files`, `cache`, `mail`, `broadcasting`, `ai`, `search`, `mcp`) need no extra `AddOsfx*` lines; typed ones (`messaging`, `jobs`, `tenancy`, …) still call `AddOsfx*<TDb>` until the generator can pass the app's types. `Osfx.Workflows` (`OsfxSaga`) is added with messaging.

```csharp
builder.AddOsfxModules();
// …
app.UseOsfxModules();
```

```csharp
public sealed class FilesModule : IOsfxModule, IConfigureServices
{
    public void ConfigureServices(IModuleServices services)
    {
        services.AddOptions<FilesOptions>("Files");
        services.AddPipelineHook<FilesHook>();
        services.AddTemplate(new OsfxTemplate("upload", "...", "files"));
        services.AddSkill(new OsfxSkill("osfx-files", [new OsfxSkillFile("SKILL.md", "...")], "files"));
    }
}
```

- Options: `AddOptions<T>("Files")` binds `Osfx:Files`, validates, fails at startup.
- Pipeline: `IOsfxPipelineHook` (before/after every feature and tool call) or `IOsfxPipelinePart` for tool middleware.
- Ownership and tenant: `IOwnershipResolver` and `IRequestTenant`. `.OwnedBy(user)` or `.OwnedBy(ownership)`.

## The module DbContext

```csharp
// Files: module store base on OsfxDbContext (S3 bytes stay in the object store).
public abstract class OsfxFilesDbContext(DbContextOptions options) : OsfxDbContext(options);
public sealed class FilesDb(DbContextOptions<FilesDb> options) : OsfxFilesDbContext(options) { }

// Identity: store base on OsfxDbContext (not IdentityDbContext).
public abstract class OsfxIdentityDbContext<TUser>(DbContextOptions options) : OsfxDbContext(options)
    where TUser : OsfxUser;
```

`OsfxDbContext` applies tenant, soft-delete and timestamp scoping at model finalization. Override `ConfigureConventions` only with `base.ConfigureConventions`. Do not query another module's context.
