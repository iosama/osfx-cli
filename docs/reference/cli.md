# `osfx` CLI

<!-- description: Every osfx command and flag: new, add, make, migrate, check, client, map, agent, update and telemetry. -->

The `osfx` tool creates apps and features, adds batteries and checks your work. [Install it](../getting-started.md#1-install), then update it with:

```bash
osfx update self
```

## Everyday commands

```bash
osfx new Shop --with mail,files          # a new app
osfx make:feature Notes/DeleteNote       # an endpoint and a failing test
osfx make:migration AddNoteBody          # after you change the model
osfx add jobs                            # a battery, later
osfx check                               # build, analyzers, tests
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

Commands ask only for what you didn't pass. Slow steps show a spinner with the time and what is running.

| At a terminal | |
|---|---|
| `check` | A progress bar for the build and one for the tests, then tables: problems, tests per project, failures |
| `map` | Tables of endpoints, models, handlers and AppHosts |
| `--help` | Tables of commands and options |
| Run from a folder that isn't a project | `make:*`, `map` and `check` search it and its subfolders, and offer what they find |

You get plain lines instead when output is piped, `CI`, `CLAUDECODE` or `OSFX_NON_INTERACTIVE` is set, `TERM=dumb`, or you pass `--non-interactive`. Plain mode has no questions, colour or animation, and a missing name is an error. A variable set to `0` or `false` doesn't count. `NO_COLOR` turns off colour only.

## `--project`

Every command except `new`, `update self` and `telemetry` takes `--project <folder|.csproj>`. The default is the current folder.

From an app's root, `make:*`, `migrate:*` and `map` use the only app project below. With several and no terminal, the error names them. In a modular monolith the projects are the modules, and `map` indexes all of them.

## `osfx new <Name>`

Creates an app: the API with sign-up and sign-in, an [Aspire AppHost](../guide/aspire.md) with Postgres and migrations, tests on SQLite, and the agent skill. It includes only the [batteries](../guide/modules.md) you choose.

```bash
osfx new Shop --with mail,files --frontend react
```

| Option | Default |
|---|---|
| `--with` | Batteries besides identity, comma separated: `cache`, `files`, `mail`, `broadcasting`, `messaging`, `webhooks`, `jobs`, `tenancy`, `mcp`, `ai`, `search`. Asked for in a terminal. The others are added afterwards with [`osfx add`](#osfx-add-battery) |
| `--without` | Batteries to leave out. `--without identity` makes a service that takes tokens from an identity provider |
| `--apphost` | `project`; `file` writes a single `apphost.cs` |
| `--structure` | `single`, or `modular-monolith`: an API project and modules that own their endpoints, domain and data. See [project structures](../guide/structures.md) |
| `--module` | With `modular-monolith`: the first module's name. `Core` (the default) gives `<App>.Core`, `Posts` gives `<App>.Posts` |
| `--frontend` | `react`: also create `web/` (Vite+, React, shadcn/ui) and serve it with the API through the AppHost. See [the web app](../guide/frontend.md) |
| `--ui` | With `--frontend react`: the library under shadcn/ui, `ui-sdk` (default) or `base-ui` |
| `--output`, `-o` | A folder named after the app |

The name is letters and digits, starting with a capital, at most 40 characters, and not `Osfx`. It won't write into a folder that isn't empty.

## `osfx add <battery>...`

Adds batteries to an existing app: the package, the line in `Program.cs`, the AppHost resource (either style), and a migration for new tables.

```bash
osfx add files jobs
osfx add files --project src/Shop.Core   # modular monolith: the module that owns the data
```

Batteries: `cache`, `files`, `mail`, `broadcasting`, `messaging`, `webhooks`, `webhook-inbox`, `jobs`, `tenancy`, `api-keys`, `ai`, `search`, `agents`, `mcp`, `agent-auth`, `operator`. Without a name, a terminal asks which. What each does: [choosing batteries](../guide/modules.md).

| Battery | Also |
|---|---|
| `webhooks`, `webhook-inbox` | Adds `messaging` |
| `api-keys`, `operator` | Adds `tenancy` |
| `search`, `agents` | Adds `ai` |
| `agent-auth` | Needs identity, which is chosen at `osfx new` and can't be added |
| `mail` | Switches password reset back on in an app created without mail |
| `operator` | In an app with `web/`, also creates the `operator/` console |

A migration is created for `jobs`, `webhooks`, `webhook-inbox`, `tenancy`, `api-keys`, `agents`, `agent-auth` and `operator`.

| Option | Default |
|---|---|
| `--project` | The current folder |
| `--no-migration` | Don't create the migration for the batteries' tables; run `osfx make:migration` yourself |

It changes nothing it isn't sure about, prints the lines to add by hand and exits with 1. Running it twice is harmless.

## `osfx make:module <Name>`

In a modular monolith, adds a module and its `.Contracts` project: the solution entries, the API's reference and its `Add<Name>`/`Use<Name>` lines, the AppHost's migrations resource, the tests' reference, and a first migration. With messaging in the app, its context is registered with Wolverine. It changes nothing it isn't sure about, prints the lines to add by hand and exits with 1.

| Option | Default |
|---|---|
| `--project` | The current folder |
| `--no-migration` | Don't create the first migration |

## `osfx make:feature <Area>/<ClassName>`

Creates `Features/<Area>/<ClassName>.cs`, plus a failing test in `<App>.Tests` if that project exists.

```
$ osfx make:feature Notes/DeleteNote
created src/Shop/Features/Notes/DeleteNote.cs  (DELETE /notes/{id:guid})
created tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs  (fails until written)
```

| Option | Default |
|---|---|
| `--method` | From the class name's first word, below |
| `--route` | From the folder and the class name, below |
| `--access` | `authenticated` (or `anyone`, or a policy name) |
| `--no-test` | Skip the test file |
| `--tool` | Also mark it a [tool](../guide/tools.md) for AI agents |
| `--tool-only` | A tool with no HTTP endpoint |

| Class name starts with | Method | Route, for the folder `Notes` |
|---|---|---|
| `List` | GET | `/notes` |
| `Create`, `Add` | POST | `/notes` |
| `Show`, `Get` | GET | `/notes/{id:guid}` |
| `Update`, `Edit`, `Rename`, `Replace` | PUT | `/notes/{id:guid}` |
| `Delete`, `Remove` | DELETE | `/notes/{id:guid}` |
| `Register`, `Login`, `Logout`, `Send`, `Publish` | POST | `/notes/<class-name>` |
| anything else | GET | `/notes/<class-name>` |

When the entity has `[TypedId]` (folder `Posts`, id `PostId`), `{id:guid}` becomes `{id}`.

It refuses to overwrite an existing file or reuse a method and route that's already taken.

It warns when the folder is named like one of your types (`Features/Members` beside a `Members` type): the folder becomes a namespace, which would hide the type. `make:handler` and `make:agent` warn too.

## `osfx make:handler <Area>/<ClassName>`

Creates a [message handler](../guide/messaging.md) in `Features/<Area>/`, plus a failing test. `--message <Type>` names the message; it is declared in the new file unless it already exists (default `<ClassName>Requested`). `--no-test` skips the test.

## `osfx make:webhook <Source>`

Receives another sender's [webhooks](../guide/webhooks.md#receive): `POST /hooks/<source>` that verifies the signature, a message, its handler and a failing test. Adds the `webhook-inbox` battery if the app lacks it. `--no-test`, `--no-migration`.

## `osfx make:entity <Name>`

Creates `Data/<Name>.cs`: the entity, with its EF rules in a nested `Configuration`, and its `DbSet` in your DbContext. The entity belongs to the caller (`IOwned`); `--tenant` gives it to a tenant (`ITenanted`), `--shared` to nobody. It adds `ApplyConfigurationsFromAssembly` to a DbContext that lacks it. Then add its properties and [make a migration](../guide/domain-and-data.md).

## `osfx make:factory <Entity>`, `make:seeder <Name>`

Fake data. See [factories and seeders](../guide/testing.md#fake-data-and-seeders). `make:factory` adds the Bogus package if the project lacks it.

## `osfx make:agent <Area>/<ClassName>`

Creates an [agent](../guide/agents-in-app.md): a `POST` endpoint that runs a model with your `[Tool]` classes, and a failing test. `--route` (default: `/<class-name>`), `--access` (`authenticated`, `anyone` or a policy name) and `--no-test`.

## `osfx make:job <Name>`

Creates a [scheduled job](../guide/jobs.md) in `Jobs/` and says what to add to `Program.cs`.

## `osfx make:saga <Name>`

Creates a [workflow](../guide/workflows.md) in `Sagas/`: its start message, a completing message, a timeout, and a `NotFound` for each. It says which `DbSet` and key to add to your `DbContext`.

## `osfx make:migration <Name>`, `migrate:status`, `migrate:remove`

`dotnet ef` with the project, folder and tool restore taken care of.

| Command | Does |
|---|---|
| `make:migration AddNoteBody` | Adds a migration in `Data/Migrations`, and warns when it can lose data (a dropped column or table) |
| `migrate:status` | Lists migrations; exit code 1 if the model changed without one (use it in CI) |
| `migrate:remove` | Removes the last migration's files, without connecting to a database. Only for one that no database has applied |

There is no command to apply them: the [AppHost](../guide/aspire.md) does that before the app starts.

## `osfx check`

Builds (with analyzers), then runs tests, and prints one line per problem:

```
error OSFX002 Features/Notes/Report.cs:14 'CountAsync' runs a query on every loop iteration (N+1). ...
FAIL Shop.Tests.Features.Notes.CreateNoteTests.CreateNote_works (tests/Shop.Tests/Features/Notes/CreateNoteTests.cs:33): Expected 201 but got 400
osfx check: tests failed (11 passed, 1 failed)
```

In an app with a web app, it also runs `pnpm run check` in `web/` and `operator/` before the tests. If one isn't set up yet, it says so and skips it: run `osfx client`.

Every place that switches a rule off (`[AllOwners]`, `#pragma warning disable OSFX…`, `[SuppressMessage]`, `NoWarn`, a lowered severity) is listed before the verdict, each time. It doesn't fail the check; it makes sure the skip is seen:

```
1 rule skipped (check that each is meant):
  [AllOwners]  src/Shop/Features/Notes/ListEveryonesNotes.cs:9
osfx check: ok (12 passed, 0 failed)
```

Layout warnings are listed the same way, and don't fail the check either. They name code that drifts from [the app layout](../concepts.md#an-app): more than one type in a file, a `DbContext` file that declares an entity or configures one inline, a file over 250 lines, an endpoint no test calls. Migrations and generated files are left out.

```
2 layout warnings (the check still passes; fix those in code you wrote):
  src/Shop/Features/Orders/CreateOrder.cs:31  2 types in one file (CreateOrder, OrderPricing): one per file
  src/Shop/Features/Orders/CancelOrder.cs:9  no test calls CancelOrder
```

| Option | Use |
|---|---|
| `--filter "Category!=Aspire"` | Passed to `dotnet test` |
| `--no-tests` | Build and analyze only |
| `--warnings` | Also print warnings |
| `--max <n>` | Most problems to print (default 30) |
| `-p:Name=Value` | Passed to `dotnet build` and `dotnet test`. `/p:` and `--property:` work too |

A file-based `apphost.cs` is compiled too, since no solution includes it.

Exit code 0 means everything passed.

## `osfx hook stop`

For the stop hook of the [agent plugin](../guide/agents.md#as-a-plugin); you don't run it yourself. It reads the agent's JSON on stdin and, when the change added a [layout warning](#osfx-check) in a file it touched (compared with the last commit), prints `{"decision":"block","reason":"..."}` so the agent fixes it. When the agent was already sent back once (`stop_hook_active`), outside a git repository or an Osfx app, or on input it can't read, it prints nothing and exits 0.

## `osfx client`

In an app with a web app: refreshes `web/openapi.json` from the API and regenerates `web/src/api` (the types and the typed error codes), and `operator/` when the app has one. Needs Node 22.18+ and pnpm. See [the web app](../guide/frontend.md).

It reads the API through the `ContractFile` test in `tests/`, which `osfx new --frontend react` writes. Keep that file.

## `osfx map`

Prints a compact index of the project: endpoints (method, route, class, access, file), models from `DbSet`s with their fields, features, and the [AppHost](../guide/aspire.md#how-osfx-finds-the-apphost) with its style (`project` or `file`). Message handlers are listed too, and the identity endpoints if mapped. `--out <file>` also writes it to a file. Run it before exploring a codebase.

## `osfx agent init`, `agent update`

Writes the agent skill to `.agents/skills/osfx` and `.claude/skills/osfx` (`osfx new` does this already). In an app whose `web/` is on UI SDK or Base UI, also the `shadcn` skill, and `ui-sdk` for UI SDK. `init` keeps files you changed; `update` replaces them with this tool's version. `--global` writes to your home folder instead, adding the `osfx-new` skill. See [coding agents](../guide/agents.md).

## `osfx update self`

Updates the `osfx` command to the newest version, the way it was installed:

| Installed with | What it does |
|---|---|
| `dotnet tool install` | `dotnet tool update` (global, or the `--tool-path` it lives in), from NuGet.org; a daily build uses your NuGet sources |
| The install script (`~/.osfx/bin`) | Downloads the release archive for your system from GitHub, checks its SHA-256 and replaces the binary |
| Anything else | Says so and prints the command to use; it doesn't guess |

`--check` only says whether a newer version exists. For a dotnet tool it asks the feed's search, which can lag a few minutes behind a new release, so `osfx update self` itself is the reliable way to get the newest.

`--version 0.5.3-preview` installs that version instead of the newest; a dotnet tool can also go back to a lower one.

A released `osfx` looks only on NuGet.org; a daily build (`-daily`) looks on all your NuGet sources. Prereleases count: while every version is a prerelease, the newest is the newest. After an update, run `osfx agent update` in your apps so the skill matches.

## `osfx telemetry status`, `enable`, `disable`

Anonymous usage statistics, off unless you turn them on. [What is collected](telemetry.md).
