# Changelog

Osfx is a preview, so the API can change between versions. The [GitHub releases](https://github.com/iosama/osfx-cli/releases) are the full record. This page lists them, with the notes that were written. A NuGet.org version is never replaced: a bad release is unlisted and a newer one follows.

## Move from `OsfxAgent`

The next release removes `OsfxAgent`, `AgentRunner`, `AgentRequest` and `AgentRun`. An agent is now an `OsfxAgentDefinition` class on [Microsoft Agent Framework](reference/agents.md). `osfx upgrade` names the files that still use the old types.

Before, an endpoint ran the agent:

```csharp
private static readonly OsfxAgent Agent = new("You help with notes.", typeof(ListNotes), typeof(DeleteNote));

public static Task<AgentRun> Handle(AgentRequest request, AgentRunner runner, CancellationToken ct) =>
    runner.RunAsync(Agent, request, ct);
```

After, the class declares the route, and you delete the endpoint:

```csharp
public sealed class NoteAssistant : OsfxAgentDefinition
{
    public override string Name => "NoteAssistant";

    public override AgentExposure? Exposure => AgentExposure.AgUi("/assistant"); // keep your old route

    public override void Configure(IOsfxAgentConfigurator osfx) => osfx
        .UseInstructions("You help with notes.")
        .UseOsfxTool(typeof(ListNotes))
        .UseOsfxTool(typeof(DeleteNote));
}
```

1. Replace each agent endpoint with an `OsfxAgentDefinition`.
2. Call `builder.AddOsfxAgents()` and `app.MapOsfxAgents()` in `Program.cs`. Keep `AddOsfxAgents<AppDb>()`.
3. Add a migration with `dotnet ef migrations add AgentsOnAgentFramework`. `OsfxAgentThreads` has new columns and a new key.
4. Update your client to send [AG-UI](reference/agents.md#ag-ui-protocol) requests. A request that isn’t JSON gets `415`.

No agent reads conversations stored before the upgrade. `osfx make:agent` no longer accepts `--access anyone`.

## 0.8.12-preview (2026-12-30)

**Added**

- osfx offers to install the Foundry Local CLI when you add the ai battery, with a non-interactive opt-in via OSFX_INSTALL_FOUNDRY.

**Changed**

- dotnet build updates client/openapi.json only; regenerate TypeScript with osfx client or osfx check. osfx.json openApi.documentName picks which ASP.NET document to copy.

**Fixed**

- Projects without the identity battery get a web app that type-checks, and osfx add web works on them too.
- osfx new and osfx add ai no longer fail when Foundry Local is not installed, and osfx add web without identity no longer writes identity-only settings.
- Modular monolith and migration builds no longer crash with MSB0001 under Aspire coordinated build.
- React scaffolds with tenancy but no identity pass osfx check again, and the operator console keeps meQuery in shared auth.
- The Osfx NuGet package ships Osfx.ProjectConfig.dll beside Osfx.BuildTasks.dll so MSBuild tasks load under Aspire.

## 0.8.4-preview (2026-12-28)

**Check when upgrading**

- Replace each OsfxAgent endpoint with an OsfxAgentDefinition class registered with AddOsfxAgent, then add a migration; earlier agent conversations are no longer read.
- .NET SDK 11.0.101, MailKit 5.2.1, and Aspire EF hosting previews 17.0.2-preview.1.26615.6.

**Added**

- Frontends can import runtime helpers, call and typed error codes from "client".
- Modular apps wire referenced app modules with generated AddAppModules() and UseAppModules(); osfx make:module no longer edits Program.cs.
- Module OsfxDbContext types must set a schema (OSFX040), and osfx check compares pending model changes in parallel without rebuilding.
- A modular API build fails with OSFX006 or OSFX007 when referenced modules share an endpoint name or a method and route.
- Routes helpers are grouped by feature as Routes.<Feature>.<Endpoint>, and unique names still work as Routes.<Endpoint>.
- osfx new --structure multi-service and osfx make:service so one solution can host several API and worker services.
- osfx check --module and --service limit build, pending migrations and tests to one module or host and its project references.
- Register more than one model by name with AddOsfxAi(name, connectionName) or AddOsfxAiProvider, each with the same token budget, logging and traces as the default.
- OsfxTools.AsAIFunction in Osfx.Agents turns a [Tool] endpoint into a Microsoft.Extensions.AI AIFunction, wrapped in ApprovalRequiredAIFunction when it needs approval.
- AddOsfxMcpClient in Osfx.Mcp gives your app another MCP server's tools as AI functions, with allow and deny lists and approval required for tools not marked read-only.
- Osfx.Mcp.Contracts lets a library take an MCP client's tools through IOsfxMcpTools without serving /mcp in your app.
- builder.AddOsfxAgents() and app.MapOsfxAgents() are generated and register and map every OsfxAgentDefinition, including those in app modules.
- rules OSFX041 to OSFX044 reject an agent tool that isn't a [Tool], unapproved external MCP tools, an exposed agent without a signed-in user and cyclic subagents.
- The new Osfx.Agents.Testing package scripts a model and asserts an agent's tool calls, approval requests and reply.
- Osfx agents can load skills, compact long conversations and use other agents as tools with UseSkills, UseCompaction and UseSubagent.
- An AI overview guide explains the three agent surfaces, how to customize them, and when to use a workflow or an agent.
- osfx upgrade names the files that still use the removed OsfxAgent and AgentRunner types and links the migration steps.

**Changed**

- Messaging now runs on Wolverine 7.4.3. Workflow apps need a migration for the saga LastModified and CompletedAt columns.
- Module docs placement for the site and osfx-cli sync
- The benchmarks page is temporarily hidden on osfx.dev until new agent eval results are published.
- The Osfx and Osfx.Cli package descriptions now name coding agents, .NET 11 and Aspire, and package tags add coding-agents, dotnet and csharp.
- Agents are Microsoft Agent Framework agents you define in an OsfxAgentDefinition class, with access to its options and middleware.
- osfx make:agent calls the generated AddOsfxAgents and MapOsfxAgents, and osfx map and make commands now see agent routes.
- The MCP server and client have their own guide at osfx.dev/docs/guide/mcp, and osfx add mcp points to it.
- The in-app agent docs are now three pages, for agents, agent skills and agent evaluations, and the old URL redirects.
- The osfx agent skills for AI, agents, MCP, Agent Auth, workflows and search teach the v0.8 APIs.

**Fixed**

- osfx map --project now indexes the named app even when the repo also contains unrelated module projects.
- osfx map from a nested module or API folder now indexes that modular app.
- Upgrading Osfx no longer regenerates an older app's client on every build just because client/index.ts is missing.
- osfx add inserts battery lines at the end of ConfigureServices and MapEndpoints without relying on a trailing return.
- osfx check --project on one module rebuilds sibling DbContexts instead of failing when they were not built.
- Editing a method body no longer regenerates endpoint mappings and Routes.
- Grouped Routes helpers compile when a feature is named Routes, when suffixed group names collide, and when an ungrouped endpoint is named Root.
- multi-service hosts now pass osfx check, keep a per-service database, and attach module migrations to the chosen API.
- make:service rejects names that would redeclare catalogDb or catalogMigrations, and make:module --service writes that host's database connection name.
- osfx check no longer fails with OSFX037 when a multi-service test project references a module.
- Scoped osfx check --module and --service now select test projects by the resolved project name, so a sibling with the same short name is left out.
- osfx check --module and --service now run a test project only when every app project it references stays in that slice, so a shared app test project no longer builds sibling modules.
- OSFX042 no longer rejects a block-bodied RequireApproval predicate that returns true inside an if or switch.
- WaitForMessages waits up to two minutes instead of 30 seconds, so tests no longer time out on a busy machine while Wolverine compiles handlers.
- Messaging integration tests no longer cancel after 30 seconds on a busy runner while handlers are still finishing.

## 0.7.2-preview (2026-12-26)

**Check when upgrading**

- Outside Development and Testing, an operator named by email needs a verified address: confirm it or use forgot password once, then sign in again; your own identity provider must send email_verified.
- In an endpoint, removing, updating or attaching an IOwned row now needs it to have been loaded through OwnedBy (or [AllOwners] on Handle); otherwise the build fails with OSFX017.
- TenantId is now part of every UPDATE and DELETE of a tenant row, so load a row before changing or removing it; one built from an id alone now fails with concurrency_conflict.
- A cross-site write is now refused even with an Authorization header unless Osfx:Auth:Authority is set and the header is a Bearer token; clients that sent some other header with a session cookie will get 403 cross_site_request.
- osfx new --ui is gone; new web apps use shadcn/ui on Base UI.
- Delete tests/*/ContractFile.cs, and put startup work that needs a database behind `if (!OsfxBuildTime.IsWritingOpenApi)`, because the build now runs Program.cs.
- Writing an owned row you didn't load through OwnedBy is now OSFX038, so move any OSFX017 severity or suppression meant for writes to OSFX038.
- A #pragma warning disable or [SuppressMessage] for an OSFX rule now needs a reason ("// reason: ..." or Justification), or the build fails with OSFX039.
- Run osfx agent update to replace the old osfx skill, and point any skills/osfx/ path in your AGENTS.md or CLAUDE.md at skills/osfx-feature/.
- Use `osfx skills install` instead of `osfx agent update`; `osfx agent` still works for one release.

**Added**

- `osfx make:entity`, and new apps keep each entity and its EF rules in its own file instead of in the DbContext.
- osfx check lists layout warnings, and the osfx plugin adds a stop hook for Claude Code and Codex that sends the agent back once to fix new ones.
- IOsfxModule, the osfx.module.json schema, and generated [assembly: OsfxModule] manifests
- Core seams for pipeline hooks, ownership and tenant resolvers, OsfxDbContext, options validation, and template and skill registration.
- A normal build writes MapFeatures / FeatureAssembly wiring under obj/.../generated so agents can inspect it without EmitCompilerGeneratedFiles.
- osfx check fails when a module is not referenced by the API
- Generated AddOsfxModules() and UseOsfxModules() wire referenced [assembly: OsfxModule] packages without editing Program.cs.
- Public API gate on Osfx.Core, Osfx.Identity and Osfx.Files fails the build on unreviewed public API changes.
- osfx check fails when a DbContext has pending model changes, and names the fix.
- Cache, Mail and Broadcasting implement the module contract and register via AddOsfxModules
- Ai, Search, and Mcp ship osfx.module.json and IOsfxModule entry types for generated module wiring.
- Built-in messaging, webhooks, tenancy, api-keys, agents, agent-auth, and operator packages now ship osfx.module.json and hybrid module entry types.
- published-packages CI gate and osfx make:module --framework for built-in module folders
- Osfx.Jobs and Osfx.Workflows are built-in modules; job and saga APIs no longer live in Core/Messaging
- Osfx.*.Hosting packages for Aspire AppHost resources (Valkey, SeaweedFS, Mailpit, Foundry, Qdrant)
- osfx.json can set OSFX rule severities, and .osfx/ can override templates and skills
- osfx.json now sets the severity of third-party rule pack ids such as ACME001, as it does for OSFX rules.
- `osfx <name>` runs an `osfx-<name>` plugin found on PATH, and `osfx --help` lists the plugins.
- `dotnet build` writes openapi.json and, once the client's packages are installed, regenerates client/ when the API changed.
- `osfx add web` adds the React web app to an existing app.
- `osfx check` type-checks client/, web/ and operator/ with TypeScript, so an API change that breaks the frontend fails the check.
- Editors can now apply safe code fixes for OSFX001, OSFX014, OSFX017, OSFX019, OSFX024 and OSFX031.
- osfx check lists the third-party rule packs in the build and their rule ids.
- `osfx skills install` and `osfx skills check` install the agent skills and report missing or stale ones, with `--target` to pick the agent.
- `osfx skills install --with dotnet,aspire` adds the .NET team's and Aspire's agent skills as optional companions, saved in osfx.json.
- The osfx plugin has builder and reviewer agents, recipes for Claude Code, and an after-edit reminder for Claude Code and Codex.
- osfx explain <rule|topic> says why an OSFX rule exists and how to fix it.
- osfx upgrade moves an app's Osfx packages and skills to the tool's version, with --dry-run to preview.
- osfx mcp serves an app's batteries, rules, wiring and osfx check to coding agents over MCP.
- osfx add takes a module package id and installs the agent skills the package carries.

**Changed**

- Identity is a module on OsfxDbContext with a public contract and no Core internals
- Files is S3-only on the module contract; local disk storage is removed
- Messaging, Tenancy, Identity and Ai expose Contracts packages; Core no longer uses InternalsVisibleTo
- The Osfx package now ships Osfx.Analyzers.dll and Osfx.Generators.dll instead of Osfx.Compiler.dll.
- osfx add leaves Program.cs alone for batteries wired by AddOsfxModules
- the typed client lives in client/ and is generated with cookie credentials, the tenant header and typed error codes.
- `osfx client` builds the API for its OpenAPI document instead of running a test, and new apps have no ContractFile test.
- shadcn/ui's skill is no longer written into new web apps; add it if you want it with `osfx agent init --with shadcn`.
- `osfx check` fails when the client's packages are installed and regenerating client/ fails.
- The single osfx agent skill is now several smaller skills, one for each kind of task and one for each module, each stamped with the version it was written for.
- Apps now get the `osfx-new` skill with the other core skills.

**Fixed**

- OSFX020 now also reports a library, such as a module, that registers a DbContext without UseOsfxEntities().
- The help of osfx add no longer lists only some batteries, and the operator app's README links to the public guide.
- Agent Auth grants can limit an optional number (int?) with max, min and not_in, and a number sent as text no longer slips past not_in.
- On SQLite, scheduled messages, delayed retries and saga timeouts now run on machines whose culture uses a non-Gregorian calendar (ar-SA, fa-IR, th-TH).
- Module manifests accept a prerelease and build suffix together, and reject malformed JSON in options.
- osfx check fails when an app never calls MapFeatures()
- module DbContexts keep tenant and soft-delete filters for entities registered after OnModelCreating, and pipeline hooks clean up when a later hook fails.
- OSFX037 only accepts the generated app MapFeatures call
- Identity keeps SQLite passkey JSON and personal-data protection after the OsfxDbContext rebuild
- Identity encrypts [ProtectedPersonalData] user and token values when Stores.ProtectPersonalData is on
- apps with Files configure test storage automatically, and test file-store replacements keep the registered scanner
- Interactive osfx add still offers Files, jobs, and the webhook inbox after Program.cs stopped carrying battery markers.
- osfx add still writes Program.cs for batteries that are not yet on the module contract, and apps that reference a shared library still get AddOsfxModules().
- upgrading an app that still maps MCP or Agent Auth, or calls AddOsfxSearch without embeddings, no longer returns 500 or a raw DI error.
- osfx make:module --framework lists the new module docs page in the sidebar
- osfx add no longer duplicates pre-Hosting AppHost resources (Foundry chat, Valkey, …)
- commented-out osfx.json rules no longer change analyzer severity, and parallel builds write a config file per project
- osfx new template override tests no longer change the process working directory
- osfx client installs web/ and operator/ again, and writes openapi.json to the client folder set in osfx.json.
- new web apps no longer fail `pnpm run check` because Vite+ cannot ignore paths outside the web folder.
- a new web app's README commands table matches the formatter, so `pnpm run check` passes.
- osfx client reads the output folder from osfx.json "client".outDir.
- `osfx skills install --target` no longer leaves an older companion skill in the other agent's folder while reporting it as current.
- osfx skills check now fails on a broken module package and on skill files a newer package version removed.

**Removed**

- the UI SDK templates and the ui-sdk skill.

## 0.6.21-preview (2026-12-11)

**Added**

- New web apps get `web/AGENTS.md` and agent skills for their components.
- New web apps ask before removing something, and cache each organisation's data apart.
- `osfx make:feature`, `make:handler` and `make:agent` warn when the folder has the same name as one of your types.
- `osfx add api-keys` lets a tenant's servers and scripts call the endpoints you mark `[ApiKey("scope")]`, with keys its managers make and revoke
- Receive webhooks with `osfx make:webhook`: a signed endpoint whose events are each handled once, through the messaging outbox.
- Web apps made with `osfx new --frontend react` have an approval page and a list of connected agents for Agent Auth.

**Changed**

- New web apps and operator consoles keep the same local address on every `aspire run`, and `pnpm e2e` finds it without `BASE_URL`.
- New web apps use shadcn/ui on UI SDK (beta), or on Base UI with `--ui base-ui`, in a sidebar layout with a setup checklist.
- Forms in new web apps show the API's message under the field it is about.

**Fixed**

- `osfx make:migration` now warns when the new migration can lose data.
- In new web apps and operator consoles, a page that can't load shows the error and a way to try again, not an empty list.
- `shadcn add` in a new web app now writes components into `web/src`.
- Cancelling an invitation or removing a passkey in a new web app no longer ignores a failure.
- In new web apps, signing in with another provider now returns to the page you were heading to.

## 0.6.9-preview (2026-12-10)

**Added**

- osfx add ai and the new Osfx.Ai package give an app IChatClient, with Foundry Local on your machine and Microsoft Foundry when deployed.
- in-app agents. osfx add agents and osfx make:agent give an app an AG-UI endpoint that uses your [Tool] endpoints as the signed-in user and asks before it changes anything.
- search by meaning (`osfx add search`, `ISearchIndex` over Qdrant) and daily token budgets per user and tenant for model calls.
- Agent Auth (preview of a draft protocol): `osfx add agent-auth` lets an agent register its own key and, once your user approves it, call your [Tool] endpoints as that user.

**Changed**

- `osfx add ai` runs `qwen2.5-0.5b` locally, a model of about 0.5 GB that can call tools.

**Fixed**

- the list of tools, over MCP too, no longer includes a tool whose role or inline authorization rule the user doesn't pass.
- `osfx add` works from the app's root folder without `--project`, as the `make:` commands do.
- a read tool marked `Approval = User` is no longer offered over MCP, a change whose answer is too large still reports success, a null `idempotency_key` or route value is no longer sent as the text "null", OSFX033 finds `Secret<T>` in a record declared outside the tool class, and the `make:feature --tool-only` test names the right tool.
- a tool's input schema gives each argument one type, so a required string no longer says it may be null and a number no longer says it may be a string.
- `osfx new --without webhooks` no longer drops messaging too.

## 0.5.22-preview (2026-12-10)

**Added**

- Mark an endpoint with [Tool] and the new Osfx.Mcp package lets AI agents call it under the same access, ownership and tenant rules.
- Build rules OSFX031 and OSFX032 refuse a writing tool that states no approval or lets anyone call it.
- A [Tool] class with no [Endpoint] gives AI agents an operation the HTTP API doesn't have, under the same access rules.
- osfx add mcp, make:feature --tool and --tool-only, tools marked in osfx map, and CallTool for testing them.
- Build rule OSFX033 refuses a tool that takes a file, form, header or secret.

**Fixed**

- New apps and the Osfx packages no longer pull Identity and cryptography packages with known vulnerabilities.
- An endpoint with [Access("tenant")] and [TenantFromRoute] let any signed-in user in, member or not. Upgrade if you use both.
- `osfx add --project` accepts a .csproj path, as its hint suggests, instead of crashing, and reports a path that doesn't exist.

## 0.5.17-preview (2026-12-10)

**Added**

- Production logs a startup warning when webhook secrets depend on data protection keys kept in the default place.

**Fixed**

- A webhook endpoint whose secret can no longer be decrypted, for example after the data protection keys changed, is now disabled with a reason and its owner is told, instead of every delivery failing.

## 0.5.16-preview (2026-12-09)

**Added**

- [EndpointFilter<T>] runs an ASP.NET Core endpoint filter on one endpoint, after validation.
- An endpoint can define Configure(RouteHandlerBuilder) to use any Minimal API builder feature, such as Accepts, WithOrder or WithMetadata.
- Two build rules, OSFX029 and OSFX030, check the Configure method.

**Fixed**

- An app that registers its own CORS policies can use [EnableCors] on Handle; it returned a 500 before.

## 0.5.11-preview (2026-12-08)

**Check when upgrading**

- Someone naming a tenant they don't belong to now gets `403 tenant_forbidden` on `tenant`-policy endpoints too (was `forbidden`).
- Idempotency keys are now per tenant. Stored ids changed for requests with a tenant, so a key used before the upgrade runs again if retried after it.

**Fixed**

- A user's idempotency key no longer replays one tenant's answer in another.
- A `[TenantFromRoute]` endpoint with a tenant policy answers `404 tenant_not_found` for an unknown tenant.
- `osfx add` and `osfx make:module` indent the lines they write.

**Added**

- `Problem.Forbidden(code, detail)`.
- `AddOsfxIdempotency<TDb>(o => o.Retention = ...)`.
- `ITenantPrincipal`: let API keys and service tokens act for one tenant.

## Earlier releases

No notes were written for these. The links show every change.

| Version | Date | Changes |
|---|---|---|
| 0.5.10-preview | 2026-12-08 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.9-preview...v0.5.10-preview) |
| 0.5.9-preview | 2026-12-08 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.8-preview...v0.5.9-preview) |
| 0.5.8-preview | 2026-12-07 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.7-preview...v0.5.8-preview) |
| 0.5.7-preview | 2026-12-07 | [Compare](https://github.com/iosama/osfx-cli/compare/v0.5.6-preview...v0.5.7-preview) |

The first public version was 0.5.7-preview.
