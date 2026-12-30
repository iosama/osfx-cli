# `osfx` CLI

<!-- description: Every osfx command and flag: new, add, make, migrate, check, explain, upgrade, mcp, client, map, skills, update, telemetry and plugins. -->

The `osfx` command-line interface (CLI) creates apps and features, adds [batteries](../guide/modules.md) (optional modules) and checks your work. This page lists its commands and flags.

[Install the tool](../getting-started.md#1-install), then update it with:

```bash
osfx update self
```

## Everyday commands

These commands cover creating an app, changing it and checking it:

```bash
osfx new Shop --with mail,files          # a new app
osfx make:feature Notes/DeleteNote       # an endpoint and a failing test
osfx make:migration AddNoteBody          # after you change the model
osfx add jobs                            # a battery, later
osfx check                               # build, analyzers, tests
osfx explain OSFX017                     # why a rule exists and how to fix it
osfx upgrade --dry-run                   # what moving to this osfx would change
```

## In a terminal, and everywhere else

In a terminal, `osfx` prompts you for missing input. Type `osfx` for a menu, or type a command without its name:

```
$ osfx new
App name: Shop
Which AppHost?
> project   an AppHost project in src/ (default)
  file      a single apphost.cs at the root
...
✓ created Shop in Shop (project AppHost)
Initialize a git repository? [y/n] (y):
Build and test it now? [y/n] (y):
```

Commands ask only for what you didn’t pass. Slow steps show a spinner with the elapsed time and the current step.

| At a terminal | |
|---|---|
| `check` | A progress bar for the build and one for the tests, then tables: problems, tests per project, failures |
| `map` | Tables of endpoints, models, handlers and AppHosts |
| `--help` | Tables of commands and options |
| Run from a folder that isn’t a project | `make:*`, `map` and `check` search it and its subfolders, and offer what they find |

You get plain lines instead in any of these cases:

- Output is piped
- `CI`, `CLAUDECODE` or `OSFX_NON_INTERACTIVE` is set
- `TERM=dumb`
- You pass `--non-interactive`

Plain mode has no questions, color or animation, and a missing name is an error. A variable set to `0` or `false` doesn’t count. `NO_COLOR` turns off color only.

## `--project`

The `--project <folder|.csproj>` option picks what a command works on. Every command except `new`, `update self` and `telemetry` takes it, and the default is the current folder.

From an app’s root, `make:*`, `migrate:*` and `map` use the only app project below. With more than one and no terminal, the error names them. In a modular monolith the projects are the modules, and `map` indexes all of them.

## `osfx new <Name>`

`osfx new` creates an app with the API, sign-up and sign-in, tests on SQLite and the agent skills. It also adds an [Aspire AppHost](../guide/aspire.md) with Postgres and migrations. The app includes only the [batteries](../guide/modules.md) you choose.

```bash
osfx new Shop --with mail,files --frontend react
```

| Option | Default |
|---|---|
| `--with` | Batteries besides identity, comma separated: `cache`, `files`, `mail`, `broadcasting`, `messaging`, `webhooks`, `jobs`, `tenancy`, `mcp`, `ai`, `search`. In a terminal, the command asks for them. Add the other batteries later with [`osfx add`](#osfx-add-battery) |
| `--without` | Batteries to leave out. `--without identity` makes a service that takes tokens from an identity provider |
| `--apphost` | `project`; `file` writes a single `apphost.cs` |
| `--structure` | `single`, `modular-monolith` (an API project and modules that own their endpoints, domain and data), or `multi-service` (API and worker hosts sharing an AppHost and Contracts). See [project structures](../guide/structures.md) |
| `--module` | With `modular-monolith`: the first module’s name. `Core` (the default) gives `<App>.Core`, `Posts` gives `<App>.Posts` |
| `--frontend` | `react`: also create `web/` (Vite+, React, shadcn/ui on Base UI), `client/` and serve the app with the API through the AppHost. See [the web app](../guide/frontend.md) |
| `--output`, `-o` | A folder named after the app |

The name is letters and digits, starting with a capital, at most 40 characters, and not `Osfx`. The command won’t write into a folder that isn’t empty.

## `osfx add <battery>...`

`osfx add` adds batteries, or the web app ([`web`](#osfx-add-web)), to an existing app. For each battery it adds:

- The package
- The line in `Program.cs`
- The AppHost resource (either style)
- A migration for new tables

```bash
osfx add files jobs
osfx add files --project src/Shop.Core   # modular monolith: the module that owns the data
```

The batteries are `cache`, `files`, `mail`, `broadcasting`, `messaging`, `webhooks`, `webhook-inbox`, `jobs`, `tenancy`, `api-keys`, `ai`, `search`, `agents`, `mcp`, `agent-auth` and `operator`. Without a name, a terminal asks which one you want. To compare them, read [choosing batteries](../guide/modules.md).

Some batteries bring extra changes or requirements:

| Battery | Also |
|---|---|
| `webhooks`, `webhook-inbox` | Adds `messaging` |
| `api-keys`, `operator` | Adds `tenancy` |
| `search`, `agents` | Adds `ai` |
| `agent-auth` | Needs identity, which you choose at `osfx new` and can’t add later |
| `mail` | Switches password reset back on in an app created without mail |
| `operator` | In an app with `web/`, also creates the `operator/` console |

The command creates a migration for `jobs`, `webhooks`, `webhook-inbox`, `tenancy`, `api-keys`, `agents`, `agent-auth` and `operator`.

| Option | Default |
|---|---|
| `--project` | The current folder |
| `--no-migration` | Don’t create the migration for the batteries’ tables; run `osfx make:migration` yourself |

It changes nothing it isn’t sure about, prints the lines to add by hand and exits with 1. Running it twice is harmless.

### `osfx add web`

`osfx add web` adds the React web app of `osfx new --frontend react` to an existing app. It creates `web/`, `client/` (or `"client".outDir` in `osfx.json`) and the AppHost gateway. When you name batteries too (`osfx add web mail`), it adds them first.

Unlike a battery, you can add the web app only once. When `web/` exists, the command says so, exits with 1 and changes nothing. It keeps files already in `client/`. For the requirements, read [add the web app to an existing app](../guide/frontend.md#add-it-to-an-existing-app).

### A module package

`osfx add` also takes a NuGet package ID, with or without a version, for a module that isn’t part of Osfx:

```bash
osfx add Acme.Billing          # the newest stable version
osfx add Acme.Billing@1.2.0    # a version; a prerelease needs one
```

The command references the package from your NuGet sources (`dotnet package add`). It also installs the package’s [agent skills](module-contract.md#skills-in-a-module-package) into the app’s skill folders. The generated `AddOsfxModules` and `UseOsfxModules` wire the module.

The command refuses a package without an `osfx.module.json` and restores the project files. It leaves alone a skill folder of the same name that the package didn’t write. `osfx skills install` and `skills check` keep these skills current too.

## `osfx make:module <Name>`

`osfx make:module` scaffolds a module in one of two modes:

- **Built-in (framework) module**: in the Osfx repo, or with `--framework`, scaffolds `modules/<id>/` with `osfx.module.json` (`tier`: `community` or `pro`), `src/Osfx.<Name>/`, `docs/`, `skills/`, `templates/` and `tests/`. It also adds the project to `Osfx.slnx` and lists the docs page in the site sidebar registries.
- **App module**: in a modular monolith, adds a module and its `.Contracts` project. It also adds the solution entries, the API’s reference, the AppHost’s migrations resource, the tests’ reference and a first migration. `Program.cs` is left alone: generated `AddAppModules()` / `UseAppModules()` wire the new module. With messaging in the app, it registers the module’s context with Wolverine.

It changes nothing it isn’t sure about, prints the lines to add by hand and exits with 1.

| Option | Default |
|---|---|
| `--project` | The current folder |
| `--framework` | Scaffold `modules/<id>/` (default when the Osfx source tree is the target) |
| `--no-migration` | In a modular monolith: don’t create the first migration |
| `--service` | In a multi-service app: the API host that will reference the module. The module's `ConnectionName` is that host's database |

## `osfx make:service <Name>`

`osfx make:service` adds an API or worker host to a [multi-service](../guide/structures.md#multi-service) app. It writes the project, the solution entry, a reference to the shared Contracts project, tests for an API, and the AppHost resource.

```bash
osfx make:service Catalog
osfx make:service Mailer --kind worker
```

| Option | Default |
|---|---|
| `--kind` | `api`; `worker` writes a background host |
| `--worker` | Same as `--kind worker` |
| `--no-migration` | Don't create the first migration for an API host |
| `--project` | The current folder |

`--kind api --worker` is rejected. A name that is already an AppHost local (`Db`, `Postgres`, `Migrations`, `Scalar`, `Builder`, `Args`) is rejected, as is a name whose generated locals (`catalog`, `catalogDb`, `catalogMigrations`) already exist.

## `osfx make:feature <Area>/<ClassName>`

`osfx make:feature` creates `Features/<Area>/<ClassName>.cs`, plus a failing test in `<App>.Tests` if that project exists.

```
$ osfx make:feature Notes/DeleteNote
created src/Shop/Features/Notes/DeleteNote.cs  (DELETE /notes/{id:guid})
created tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs  (fails until written)
```

| Option | Default |
|---|---|
| `--method` | From the class name’s first word, below |
| `--route` | From the folder and the class name, below |
| `--access` | `authenticated` (or `anyone`, or a policy name) |
| `--no-test` | Skip the test file |
| `--tool` | Also mark it a [tool](../guide/tools.md) for AI agents |
| `--tool-only` | A tool with no HTTP endpoint |

The class name’s first word sets the default method and route:

| Class name starts with | Method | Route, for the folder `Notes` |
|---|---|---|
| `List` | GET | `/notes` |
| `Create`, `Add` | POST | `/notes` |
| `Show`, `Get` | GET | `/notes/{id:guid}` |
| `Update`, `Edit`, `Rename`, `Replace` | PUT | `/notes/{id:guid}` |
| `Delete`, `Remove` | DELETE | `/notes/{id:guid}` |
| `Register`, `Login`, `Logout`, `Send`, `Publish` | POST | `/notes/<class-name>` |
| anything else | GET | `/notes/<class-name>` |

When the entity has `[TypedId]` (folder `Posts`, ID `PostId`), `{id:guid}` becomes `{id}`.

The command refuses to overwrite an existing file or reuse a taken method and route.

It warns when the folder is named like one of your types (`Features/Members` beside a `Members` type). The folder becomes a namespace, which would hide the type. `make:handler` and `make:agent` warn too.

## `osfx make:handler <Area>/<ClassName>`

`osfx make:handler` creates a [message handler](../guide/messaging.md) in `Features/<Area>/`, plus a failing test. `--message <Type>` names the message (default `<ClassName>Requested`). The new file declares the message unless it already exists. `--no-test` skips the test.

## `osfx make:webhook <Source>`

`osfx make:webhook` receives another sender’s [webhooks](../guide/webhooks.md#receive). It creates `POST /hooks/<source>`, which verifies the signature, plus a message, its handler and a failing test. It adds the `webhook-inbox` battery if the app lacks it, and takes `--no-test` and `--no-migration`.

## `osfx make:entity <Name>`

`osfx make:entity` creates `Data/<Name>.cs`: the entity, with its EF rules in a nested `Configuration`, and its `DbSet` in your DbContext. The entity belongs to the caller (`IOwned`). `--tenant` gives it to a tenant (`ITenanted`), and `--shared` to nobody.

The command adds `ApplyConfigurationsFromAssembly` to a DbContext that lacks it. Next, add the entity’s properties and [make a migration](../guide/domain-and-data.md).

## `osfx make:factory <Entity>`, `make:seeder <Name>`

These commands create fake data classes; see [factories and seeders](../guide/testing.md#fake-data-and-seeders). `make:factory` adds the Bogus package if the project lacks it.

## `osfx make:agent <Area>/<ClassName>`

`osfx make:agent` creates an [agent](agents.md): a class that runs a model with your `[Tool]` classes over AG-UI, and a failing test. It adds `builder.AddOsfxAgents()` and `app.MapOsfxAgents()` to `Program.cs` if they’re missing. It takes `--route` (default: `/<class-name>`), `--access` (`authenticated` or a policy name) and `--no-test`.

## `osfx make:job <Name>`

`osfx make:job` creates a [scheduled job](../guide/jobs.md) in `Jobs/` and says what to add to `Program.cs`.

## `osfx make:saga <Name>`

`osfx make:saga` creates a [workflow](../guide/workflows.md) in `Sagas/`: its start message, a completing message, a timeout, and a `NotFound` for each. It says which `DbSet` and key to add to your `DbContext`.

## `osfx make:migration <Name>`, `migrate:status`, `migrate:remove`

These commands run `dotnet ef` and take care of the project, folder and tool restore.

| Command | Does |
|---|---|
| `make:migration AddNoteBody` | Adds a migration in `Data/Migrations`, and warns when it can lose data (a dropped column or table) |
| `migrate:status` | Lists migrations; exit code 1 if the model changed without one (use it in CI) |
| `migrate:remove` | Removes the last migration’s files, without connecting to a database. Only for one that no database has applied |

No command applies migrations: the [AppHost](../guide/aspire.md) does that before the app starts.

## `osfx check`

`osfx check` builds your app with its analyzers, runs the tests and prints one line per problem:

```
error OSFX002 Features/Notes/Report.cs:14 'CountAsync' runs a query on every loop iteration (N+1). ...
FAIL Shop.Tests.Features.Notes.CreateNoteTests.CreateNote_works (tests/Shop.Tests/Features/Notes/CreateNoteTests.cs:33): Expected 201 but got 400
osfx check: tests failed (11 passed, 1 failed)
```

### Frontend type check

When `client/` has `node_modules`, the check builds with `OsfxClientRequired` so the [typed client](../guide/frontend.md#the-typed-client) is regenerated and must match the API. It then type-checks `client/` (or `osfx.json`’s `"client".outDir`), `web/` and `operator/` with `tsc --noEmit`. An API change that breaks the frontend fails the check with TypeScript’s errors.

A `web/` or `operator/` that type-checks then runs its own `pnpm run check` (format and lint). An app with none of these folders skips this step.

The command skips a folder whose packages aren’t installed and prints a note (run `osfx client`). With `OsfxClientRequired=true`, as in CI, that is an error.

### Skipped rules, rule packs and overrides

Before the verdict, the command lists every place that switches a rule off: `[AllOwners]`, `#pragma warning disable OSFX…`, `[SuppressMessage]`, `NoWarn` or a lowered severity. The list appears on each run. It doesn’t fail the check; it makes sure you see the skip:

```
1 rule skipped (check that each is meant):
  [AllOwners]  src/Shop/Features/Notes/ListEveryonesNotes.cs:9
osfx check: ok (12 passed, 0 failed)
```

A `#pragma` or `[SuppressMessage]` for an Osfx rule also needs [a stated reason](analyzers.md#suppressing).

A rule pack is an analyzer the app adds itself: a package it references directly, a project or a DLL. The command lists the build’s [rule packs](analyzers.md#rule-packs) with every ID each brings, whatever its severity. It leaves out Microsoft’s analyzers and ones that another package brings in, and prints nothing when there are no packs.

```
1 rule pack:
  Acme.Rules  ACME001
```

The command lists `osfx.json` rule severities, `.osfx/templates/*` and `.osfx/skills/*` the same way, and omits the list when there are none:

```
3 overrides:
  OSFX007=warning  osfx.json
  make/feature.cs.tpl  .osfx/templates
  osfx-feature/SKILL.md  .osfx/skills
```

### Settings in `osfx.json`

The `osfx.json` file at the repo root holds project settings:

- `"rules"`: maps an `OSFX` or [rule pack](analyzers.md#rule-packs) ID to `error`, `warning`, `suggestion` or `none`
- `"client"`: `outDir` (default `client`), `document` (file name in that folder, default `openapi.json`), and `generateOnBuild` (`true` runs `pnpm run generate` on `dotnet build` when the document changed)
- `"openApi"`: `documentName` (ASP.NET document, e.g. `v1` or `v2`; matches `AddOpenApi("…")`) and `buildFileName` (MSBuild `--file-name`, default `openapi`)
- `"skills"`: the [companion skills](../guide/agents.md#companion-skills) the app installed, with their pins

OpenAPI **spec** version (3.0, 3.1, 3.2) is configured in app code on `AddOpenApi` or via `OpenApiGenerateDocumentsOptions` in the `.csproj`; Osfx copies whichever build file those settings produce.

A bad file fails the check with a clear line. Rule severities also apply on a plain `dotnet build`. Template and skill files under `.osfx/` override the embedded copies that `make:*`, `osfx new` and `osfx skills` use.

### Layout warnings

Layout warnings name code that differs from [the app layout](../concepts.md#an-app), and they don’t fail the check. They report:

- More than one type in a file
- A `DbContext` file that declares an entity or configures one inline
- A file over 250 lines
- An endpoint no test calls

The command leaves out migrations and generated files.

```
2 layout warnings (the check still passes; fix those in code you wrote):
  src/Shop/Features/Orders/CreateOrder.cs:31  2 types in one file (CreateOrder, OrderPricing): one per file
  src/Shop/Features/Orders/CancelOrder.cs:9  no test calls CancelOrder
```

### Unreferenced modules

In a [modular monolith](../guide/structures.md) or a [multi-service](../guide/structures.md#multi-service) app, a module project that no API or worker host references fails the check, because `MapFeatures` never sees it. A module referenced by any host is fine. Contracts, tests, AppHost and ServiceDefaults aren’t modules, so the check ignores them. A single-project app has no modules.

```
error src/Shop.Billing/Shop.Billing.csproj: Shop.Billing is a module that Shop.Api does not reference. Add a ProjectReference to it so MapFeatures can map its endpoints.
osfx check: 1 module not referenced by the API
```

### Pending model changes

After a successful build, the command compares every project with migrations under `Data/Migrations` to its compiled model, without a database. Projects this check already built use `dotnet ef … --no-build`; a sibling module that `--project` did not build is rebuilt. `--module` and `--service` compare only the contexts in that project and its transitive `ProjectReference`s. The comparisons run up to four at a time. The check fails when no migration covers a model change, for example after `osfx add` or an entity edit. The error names the DbContext:

```
error src/Shop/Shop.csproj: AppDb has pending model changes. Run: osfx make:migration <Name> --project src/Shop
osfx check: 1 DbContext with pending model changes
```

The check skips projects without EF migrations (for example, an app that only uses `EnsureCreated`).

### Options and exit code

These options change what the command runs and prints:

| Option | Use |
|---|---|
| `--filter "Category!=Aspire"` | Passed to `dotnet test` |
| `--no-tests` | Build and analyze only |
| `--warnings` | Also print warnings |
| `--max <n>` | Most problems to print (default 30) |
| `--module <Name>` | Modular monolith: build, pending migrations and tests for this module and its `ProjectReference`s. Short name (`Billing`) or full project name (`Shop.Billing`). Runs a test project only when every app project it references stays in that slice, so shared `<App>.Tests` stays on unscoped `osfx check`. Skips other modules, the AppHost and frontends |
| `--service <Name>` | Multi-service: the same slice for this API or worker host, e.g. `Catalog` or `Shop.Catalog`. `<App>.Catalog.Tests` runs when its app references stay in that host's slice |
| `-p:Name=Value` | Passed to `dotnet build` and `dotnet test`. `/p:` and `--property:` work too |

`--module` and `--service` cannot be combined with each other or with `--project`. An unknown or ambiguous name exits with 1 and lists the modules or services in the repo. Unscoped `osfx check` remains the full CI gate.

The command compiles a file-based `apphost.cs` too, since no solution includes it.

Exit code 0 means everything passed.

## `osfx explain <rule|topic>`

`osfx explain` prints an [`OSFX` rule](analyzers.md): its title, severity (from the app’s `osfx.json`), message, reason, fix and editor code fix, if there is one.

```
$ osfx explain OSFX017
OSFX017: Owned data read for every user
Severity: error
...
Code fix: yes, "Chain .OwnedBy(user)"
```

A topic such as `tenancy` prints that [skill](../guide/agents.md#what-is-in-the-skills), and another word lists the rules that mention it. `--json` prints JSON, and `--project <folder>` names the app whose `osfx.json` the command reads. An unknown rule or topic exits with 1.

## `osfx upgrade`

`osfx upgrade` updates an app to the version of the `osfx` you run. Update the tool first, with `osfx update self`:

```bash
osfx upgrade --dry-run    # list the changes; write nothing
osfx upgrade
```

The command does three things:

1. Rewrites the versions of the `Osfx` packages in `PackageReference`, `PackageVersion`, `GlobalPackageReference` and `#:package` lines. It also rewrites `osfx.cli` in `.config/dotnet-tools.json` and an MSBuild property that only Osfx packages use. If the restore then fails, it puts the versions back.
2. Refreshes the [skills](#osfx-skills-install-skills-check), as `osfx skills install` does.
3. Runs [`osfx check --no-tests`](#osfx-check), which names a model change that needs a migration. Run `osfx check` afterwards for the tests.

It changes no code of yours. When your app uses `Osfx.Agents` with `OsfxAgent` or `AgentRunner`, it names the files and links the [migration steps](../changelog.md#move-from-osfxagent).

It never lowers a version, and says which references it left alone (a range, a property shared with other packages, a newer version). It exits with 1 when the restore or the check fails.

| Option | Use |
|---|---|
| `--dry-run` | Report only |
| `--no-check` | Skip `osfx check` |
| `--project <folder>` | The app, when it isn’t the current folder |

## `osfx mcp`

`osfx mcp` starts a [Model Context Protocol (MCP)](https://modelcontextprotocol.io) server on stdin and stdout. A coding agent uses it to read and verify the app without parsing terminal output. Configure the agent’s MCP client to start it:

```json
{ "mcpServers": { "osfx": { "command": "osfx", "args": ["mcp", "--project", "."] } } }
```

The server offers these tools:

| Tool | Gives |
|---|---|
| `osfx_modules` | The batteries, module packages, `osfx.json` settings and overrides |
| `osfx_explain` | What `osfx explain` prints, as JSON |
| `osfx_map` | [`osfx map`](#osfx-map) |
| `osfx_wiring` | The generated wiring files and the state of the typed client |
| `osfx_skills_check` | [`osfx skills check`](#osfx-skills-install-skills-check) |
| `osfx_check` | [`osfx check`](#osfx-check), without tests unless asked for. It builds and runs the app’s code |

This server is for working on the app. To offer your app’s own endpoints to MCP clients, use the [`mcp` battery](../guide/mcp.md).

## `osfx hook stop`

`osfx hook stop` serves the stop hook of the [agent plugin](../guide/agents.md#as-a-plugin); you don’t run it yourself. It reads the agent’s JSON on stdin and compares the files the change touched with the last commit. When the change added a [layout warning](#osfx-check) in one of them, it prints `{"decision":"block","reason":"..."}` so the agent fixes it.

It prints nothing and exits 0 in these cases:

- The hook already sent the agent back once (`stop_hook_active`)
- The folder isn’t in a git repository or an Osfx app
- It can’t read the input

## `osfx client`

In an app with a web app, `osfx client` builds the API, which writes `client/openapi.json`. It then regenerates `client/`: the SDK, the cookie-auth runtime, the tenant header and the typed error codes. The path is `client/` unless `osfx.json` sets `"client": { "outDir": "..." }`.

The command installs `client/`, `web/` and `operator/` when `node_modules` is missing. It needs Node 22.18+ and pnpm. See [the web app](../guide/frontend.md).

`dotnet build` writes the OpenAPI document to `client/` (or `osfx.json`’s `client.document`). It does not run `pnpm` unless you set `"client".generateOnBuild`, pass `-p:OsfxClientGenerate=true`, or run `osfx check` / CI with the client installed (`OsfxClientRequired`). Use `osfx client` after API changes (and once per new clone) to regenerate the typed client. `--project <the API's .csproj>` or `--service <Name>` names the API when there is more than one web project.

## `osfx map`

`osfx map` prints a compact index of the project. Run it before exploring a codebase. `--project` names that app: a single-project app is mapped as itself, and a modular monolith maps its own modules. A nested folder such as `src/Shop.Core/Features` maps the enclosing app. Unrelated module projects elsewhere in the same repo are ignored. The index covers:

- Endpoints: method, route, class, access and file
- The AG-UI route of each exposed [agent](agents.md), marked `agent`
- Models from `DbSet`s, with their fields
- Features
- The [AppHost](../guide/aspire.md#how-osfx-finds-the-apphost) and its style (`project` or `file`)
- Message handlers
- The identity endpoints, if mapped

`--out <file>` also writes the index to a file.

## `osfx skills install`, `skills check`

`install` writes the [agent skills](../guide/agents.md#what-is-in-the-skills) to `.agents/skills/` and `.claude/skills/` (`osfx new` does this already). It replaces older or edited copies, and files under `.osfx/skills/` win. It also removes the single `osfx` skill older tools wrote.

`check` writes nothing. It lists each skill that is missing or stale (by `metadata.version`, then by content) and each `.osfx/skills/` override, and exits 1 when something is out of date. Without `--target` it looks at the folders that have Osfx skills.

| Option | Use |
|---|---|
| `--target <name>` | `claude` (`.claude/skills`), `codex`, `cursor` or `agents` (`.agents/skills`), or `all` (default). Comma separated or repeated |
| `--with <names>` | `install` only: [companion skills](../guide/agents.md#companion-skills) `shadcn`, `dotnet`, `aspire`, comma separated or repeated. Saved in `osfx.json`. Needs pnpm and GitHub |
| `--global` | Your home folder instead of an app. Can’t be used with `--with` |
| `--project <folder>` | The app, when it isn’t the current folder |

`osfx agent init`, `update` and `check` are the old names. They work for one release and print a deprecation note; `init` still keeps files you changed.

## `osfx update self`

`osfx update self` updates the `osfx` command to the newest version, the way you installed it:

| Installed with | What it does |
|---|---|
| `dotnet tool install` | `dotnet tool update` (global, or the `--tool-path` it’s installed in), from NuGet.org; a daily build uses your NuGet sources |
| The install script (`~/.osfx/bin`) | Downloads the release archive for your system from GitHub, checks its SHA-256 and replaces the binary |
| Anything else | Says so and prints the command to use; it doesn’t guess |

`--check` only says whether a newer version exists. For a dotnet tool it asks the feed’s search, which can lag minutes behind a new release. To get the newest version reliably, run `osfx update self` itself.

`--version 0.5.3-preview` installs that version instead of the newest. A dotnet tool can also go back to a lower one.

A released `osfx` looks only on NuGet.org, and a daily build (`-daily`) looks on all your NuGet sources. Prereleases count: while every version is a prerelease, the newest prerelease counts as the newest version. After an update, run `osfx skills install` in your apps so the skills match.

## Plugins

You can add your own command as an executable named `osfx-<name>` (`osfx-<name>.exe` on Windows) in a folder on `PATH`:

```bash
osfx deploy staging --dry-run            # runs: osfx-deploy staging --dry-run
```

The plugin gets the arguments after `<name>` as typed, `--help` included. It uses the same stdin, stdout and stderr, runs in the current folder, and its exit code is `osfx`’s. `--non-interactive` before the name sets `OSFX_NON_INTERACTIVE=1` for it.

These rules apply:

- Built-in commands win: an `osfx-check` on `PATH` never runs.
- The first folder on `PATH` that has the name wins. Empty and relative entries are ignored.
- On Linux and macOS the file must be executable.
- `osfx --help` lists the plugins it finds.

**A plugin is a program that runs with your permissions: install only ones you trust.**

## `osfx telemetry status`, `enable`, `disable`

These commands show and change anonymous usage statistics, which are off unless you turn them on. Read [what Osfx collects](telemetry.md).
