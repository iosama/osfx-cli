# `osfx` CLI

The `osfx` tool creates apps and features, adds batteries and checks your work. [Install it](../getting-started.md#1-install), then update it with:

```bash
osfx update self
```

## In a terminal, and everywhere else

Type `osfx` for a menu, or a command without its name and it asks:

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

`new`, `make:feature` and `make:handler` ask only for what you didn't pass; slow steps show a spinner with the time and what is running.

| At a terminal | |
|---|---|
| `check` | A progress bar for the build and one for the tests, then tables: problems, tests per project, failures |
| `map` | Tables of endpoints, models, handlers and AppHosts |
| `--help` | Tables of commands and options |
| Run from a folder that isn't a project | `make:*`, `map` and `check` search it and its subfolders, and offer what they find |

Piped output, CI (`CI` set), Claude Code (`CLAUDECODE` set), `OSFX_NON_INTERACTIVE=1` and `--non-interactive` get plain lines instead: no questions, colour or animation, and a missing name is an error. `NO_COLOR` turns off colour only.

Except for `new`, `update self` and `telemetry`, commands take `--project <folder|.csproj>` (default: the current folder). From an app's root, `make:*`, `migrate:*` and `map` use the only app project below; with several and no terminal, the error names them. In a modular monolith the projects are the modules, and `map` indexes all of them.

## `osfx new <Name>`

Creates an app: the API with sign-up and sign-in, an [Aspire AppHost](../guide/aspire.md) with Postgres and migrations, tests on SQLite, and the agent skill. It includes only the [batteries](../guide/modules.md) you choose.

| Option | Default |
|---|---|
| `--with` | Batteries besides identity, comma separated: `cache`, `files`, `mail`, `broadcasting`, `messaging`, `webhooks`, `jobs`, `tenancy`, `mcp`, `ai`, `search`. Asked for in a terminal |
| `--without` | Batteries to leave out. `--without identity` makes a service that takes tokens from an identity provider |
| `--apphost` | `project`; `file` writes a single `apphost.cs` |
| `--structure` | `single`, or `modular-monolith`: an API project and modules that own their endpoints, domain and data. See [project structures](../guide/structures.md). |
| `--frontend` | `react`: also create `web/` (Vite+, React, shadcn/ui) and serve it with the API through the AppHost. See [the web app](../guide/frontend.md) |
| `--ui` | With `--frontend react`: the library under shadcn/ui, `ui-sdk` (default) or `base-ui` |
| `--module` | With `modular-monolith`: the first module's name; `Core` gives `<App>.Core`, `Posts` gives `<App>.Posts` |
| `--output`, `-o` | A folder named after the app |

The name is letters and digits, starting with a capital, at most 40 characters, and not `Osfx`. It won't write into a folder that isn't empty.

## `osfx add <battery>...`

In a modular monolith, add `--project src/Shop.Core` (the module that owns the data).

Adds `cache`, `files`, `mail`, `broadcasting`, `messaging`, `webhooks`, `jobs`, `tenancy`, `mcp`, `ai`, `agents`, `search`, `webhook-inbox`, `api-keys`, `agent-auth` or `operator` to an existing app: the package, the line in `Program.cs`, the AppHost resource (either style), and for `jobs`, `webhooks`, `webhook-inbox`, `tenancy`, `api-keys`, `agents`, `agent-auth` and `operator` the migration for their tables. See [choosing batteries](../guide/modules.md).

| Option | Default |
|---|---|
| `--project` | The current folder |
| `--no-migration` | Don't create the migration for the battery's tables |

It changes nothing it isn't sure about, prints the lines to add by hand and exits with 1. Running it twice is harmless.

## `osfx make:module <Name>`

In a modular monolith, adds a module and its `.Contracts` project: the solution entries, the API's reference and its `Add<Name>`/`Use<Name>` lines, the AppHost's migrations resource, the tests' reference, and a first migration. With messaging in the app, its context is registered with Wolverine. It changes nothing it isn't sure about, prints the lines to add by hand and exits with 1.

| Option | Default |
|---|---|
| `--project` | The current folder |
| `--no-migration` | Don't create the first migration |

## `osfx make:feature <Area>/<ClassName>`

Creates `Features/<Area>/<ClassName>.cs`, plus a failing test in `<App>.Tests` if that project exists.

| Option | Default |
|---|---|
| `--method` | From the class name: Create/Add/Register → POST, Update/Edit → PUT, Delete/Remove → DELETE, otherwise GET |
| `--route` | `/<area>`; Show/Get/Update/Delete add `/{id:guid}`, or `/{id}` with the entity's typed id when it has `[TypedId]` (`Posts` → `PostId`); other verbs add `/<class-name>` |
| `--access` | `authenticated` (or `anyone`, or a policy name) |
| `--no-test` | Skip the test file |
| `--tool` | Also mark it a [tool](../guide/tools.md) for AI agents |
| `--tool-only` | A tool with no HTTP endpoint |

It refuses to overwrite an existing file or reuse a method and route that's already taken.

It warns when the folder is named like one of your types (`Features/Members` beside a `Members` type): the folder becomes a namespace, which would hide the type. `make:handler` and `make:agent` warn too.

## `osfx make:handler <Area>/<ClassName>`

Creates a [message handler](../guide/messaging.md) in `Features/<Area>/`, plus a failing test. `--message <Type>` names the message; it is declared in the new file unless it already exists (default `<ClassName>Requested`). `--no-test` skips the test.

## `osfx make:webhook <Source>`

Receives another sender's [webhooks](../guide/webhooks.md#receive): `POST /hooks/<source>` that verifies the signature, a message, its handler and a failing test. Adds the `webhook-inbox` battery if the app lacks it. `--no-test`, `--no-migration`.

## `osfx make:factory <Entity>`, `make:seeder <Name>`

Fake data. See [factories and seeders](../guide/testing.md#fake-data-and-seeders). `make:factory` adds the Bogus package if the project lacks it.

## `osfx make:agent <Area>/<ClassName>`

Creates an [agent](../guide/agents-in-app.md): a `POST` endpoint that runs a model with your `[Tool]` classes, and a failing test. `--route`, `--access` (`authenticated`, `anyone` or a policy name) and `--no-test` work as in `make:feature`.

## `osfx make:job <Name>`

Creates a [scheduled job](../guide/jobs.md) in `Jobs/` and says what to add to `Program.cs`.

## `osfx make:saga <Name>`

Creates a [workflow](../guide/workflows.md) in `Sagas/`: its start message, a completing message, a timeout, and a `NotFound` for each. It says which `DbSet` and key to add to your `DbContext`.

## `osfx make:migration <Name>`, `migrate:status`, `migrate:remove`

`dotnet ef` with the project, folder and tool restore taken care of.

| Command | Does |
|---|---|
| `make:migration AddPostTags` | Adds a migration in `Data/Migrations`, and warns when it can lose data (a dropped column or table) |
| `migrate:status` | Lists migrations; exit code 1 if the model changed without one (use it in CI) |
| `migrate:remove` | Removes the last migration's files, without connecting to a database. Only for one that no database has applied |

There is no command to apply them: the [AppHost](../guide/aspire.md) does that before the app starts.

## `osfx update self`

Updates the `osfx` command to the newest version, the way it was installed:

| Installed with | What it does |
|---|---|
| `dotnet tool install` | `dotnet tool update` (global, or the `--tool-path` it lives in), from NuGet.org; a daily build uses your NuGet sources |
| The install script (`~/.osfx/bin`) | Downloads the release archive for your system from GitHub, checks its SHA-256 and replaces the binary |
| Anything else | Says so and prints the command to use; it doesn't guess |

`--check` only says whether a newer version exists; for a dotnet tool it asks the feed's search, which can lag a few minutes behind a new release, so `osfx update self` itself is the reliable way to get the newest. `--version 0.5.3-preview` installs that version instead of the newest; a dotnet tool can also go back to a lower one. A released `osfx` looks only on NuGet.org; a daily build (`-daily`) looks on all your NuGet sources. Prereleases count: while every version is a prerelease, the newest is the newest. After an update, run `osfx agent update` in your apps so the skill matches.

## `osfx telemetry status`, `enable`, `disable`

Anonymous usage statistics, off unless you turn them on. [What is collected](telemetry.md).

## `osfx agent init`, `agent update`

Writes the agent skill to `.agents/skills/osfx` and `.claude/skills/osfx` (`osfx new` does this already). In an app whose `web/` is on UI SDK or Base UI, also the `shadcn` skill, and `ui-sdk` for UI SDK. `init` keeps files you changed; `update` replaces them with this tool's version. `--global` writes to your home folder instead, adding the `osfx-new` skill. See [coding agents](../guide/agents.md).

## `osfx check`

Builds (with analyzers), then runs tests, and prints one line per problem:

```
error OSFX002 Features/Posts/Report.cs:14 'CountAsync' runs a query on every loop iteration (N+1). ...
FAIL Blog.Tests.PostsTests.Creates (Features/Posts/PostsTests.cs:33): Expected 201 but got 400
osfx check: tests failed (11 passed, 1 failed)
```

Every place that switches a rule off (`[AllOwners]`, `#pragma warning disable OSFX…`, `[SuppressMessage]`, `NoWarn`, a lowered severity) is listed before the verdict, each time. It doesn't fail the check; it makes sure the skip is seen:

```
1 rule skipped (check that each is meant):
  [AllOwners]  src/Blog/Features/Posts/ListEveryonesPosts.cs:9
osfx check: ok (12 passed, 0 failed)
```

| Option | Use |
|---|---|
| `--filter "Category!=Aspire"` | Passed to `dotnet test` |
| `--no-tests` | Build and analyze only |
| `--warnings` | Also print warnings |
| `--max <n>` | Most problems to print (default 30) |
| `-p:Name=Value` | Passed to `dotnet build` and `dotnet test` |

A file-based `apphost.cs` is compiled too, since no solution includes it.

Exit code 0 means everything passed.

## `osfx client`

In an app with a web app: refreshes `web/openapi.json` from the API (by running the `ContractFile` test with `OSFX_UPDATE_CONTRACT=1`) and regenerates `web/src/api` (the types and the typed error codes). Needs Node 22.18+ and pnpm. See [the web app](../guide/frontend.md).

## `osfx map`

Prints a compact index of the project: endpoints (method, route, class, access, file), models from `DbSet`s with their fields, features, and the [AppHost](../guide/aspire.md#how-osfx-finds-the-apphost) with its style (`project` or `file`). Message handlers are listed too, and the identity endpoints if mapped. `--out <file>` also writes it to a file. Run it before exploring a codebase.
