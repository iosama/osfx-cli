<div align="center">

# Osfx

**Your coding agent's backend mistakes fail the build.**

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE) ![Status](https://img.shields.io/badge/status-pre--release-orange.svg)

</div>

Here an agent loads a todo by id and forgets to check whose it is:

```csharp
var todo = await db.Todos.FirstOrDefaultAsync(t => t.Id == id, ct);   // any user's todo
```

In a plain .NET app this compiles and ships. In Osfx the build stops and says how to fix it:

```text
error OSFX017  Endpoint 'CompleteTodo' touches every user's 'Todo'. Chain .OwnedBy(user), or put [AllOwners] on Handle if that is meant.
```

Meant to load everyone's? Say so with `[AllOwners]`. `osfx check` lists every rule that was skipped, so you see it.

Osfx is a thin layer over .NET 11 and Aspire. It doesn't replace them. It adds:

- **Build rules** for mistakes like this one, a query inside a loop, or an endpoint nobody decided who may call.
- **Ready-made pieces**, such as sign-in, jobs, mail and tenancy, so they aren't written again in each project.
- **A CLI and agent skills**, so a new app or feature comes out the same way every time.

## An endpoint

```csharp
[Endpoint("GET", "/notes/{id:guid}")]
[Access(Access.Authenticated)]
public static class ShowNote
{
    public sealed record Response(Guid Id, string Title, DateTime CreatedAt);

    public static async Task<Results<Ok<Response>, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Notes.OwnedBy(user).Where(n => n.Id == id)       // leave OwnedBy out and it won't build
            .Select(n => new Response(n.Id, n.Title, n.CreatedAt)).FirstOrDefaultAsync(ct) is { } note
            ? TypedResults.Ok(note)
            : TypedResults.NotFound();
}
```

That class alone gives you the route, the sign-in check, the OpenAPI entry with every error code, and a typed URL, `Routes.ShowNote(note.Id)`.

## Manifesto

**A rule that matters should fail the build.** Wiki pages get skipped and reviews miss things. If forgetting a line can show one user another user's data, the compiler should stop you and tell you the line.

**One obvious way.** One endpoint, one class, one file. No time spent choosing between five good patterns, and no hunting for which one this project chose.

**The platform first.** Osfx is ASP.NET Core, EF Core and Aspire with decisions made. If the platform already does it, Osfx configures and guards it. Everything underneath stays within reach.

**Closed by default.** Opening something up is a decision you can see in the code.

**The contract is the product.** Clients depend on your API, not your classes. The OpenAPI document and the error codes should be complete and true.

**Boring parts, done once.** Sign-in, jobs, files, mail and tenancy are not why your app exists.

**Written for people and agents.** Conventions that are few, written down and checked by the compiler help whoever writes the code, including a coding agent.

**What we won't do.** No repositories over EF Core, no mediator, no layered project set to fill in. No hiding the platform.

## Status

Osfx is a **preview**. The API can change between versions, it needs .NET 11, and one developer maintains it. The packages and the tool are free under Apache-2.0; the source isn't public.

The build rules catch specific mistakes. They don't make an app secure by themselves.

## Get started

You need the [.NET 11 SDK](https://dotnet.microsoft.com/download).

**1. Install the `osfx` command.**

macOS and Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex
```

On macOS and Linux the script prints the line that adds `osfx` to your PATH. Prefer a .NET tool? `dotnet tool install -g Osfx.Cli --prerelease`.

**2. Create an app and check it.**

```bash
osfx new Shop
cd Shop && git init && osfx check     # prints "osfx check: ok"
dotnet dev-certs https --trust        # once per machine
dotnet run --project src/Shop         # https://localhost:7080, SQLite, no Docker
```

Then follow [Getting started](docs/getting-started.md): register a user, call the API, add a feature.

## Let your coding agent do it

Works with Claude Code, Codex, Copilot, Cursor, OpenCode and other agents that read [Agent Skills](https://agentskills.io).

**1. Install the skills** (once). They teach the agent how to install Osfx and how to write code in an Osfx app:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/install-skills.sh | bash
```

This puts two skills in `~/.agents/skills` and `~/.claude/skills`. Restart your agent afterwards. The script needs bash (on Windows, use Git Bash or WSL).

**2. Paste this prompt** into your agent, in the folder where the app should go:

```text
Use the osfx-new skill to set up Osfx and create my first app.

- If `osfx` isn't installed, install it as the skill says.
- Ask me for the app name and which batteries I want (identity, cache, files, mail, messaging, webhooks, jobs, tenancy), then run `osfx new` with those options as arguments.
- Run `osfx check` until it prints "osfx check: ok".
- Then tell me how to run the app, and use the osfx skill for every change after that.
```

Every app that `osfx new` creates also carries the `osfx` skill and an `AGENTS.md`, so the agent already knows the rules there. [More on agents](docs/guide/agents.md).

## Examples

[TodoList](https://github.com/iosama/osfx-cli/tree/main/examples/TodoList): a small API with sign-in, one rule and Aspire, with a step that shows the build catching a security mistake.

## What is included

| | |
|---|---|
| Endpoints | One static class each; routes, validation, auth and typed URLs are generated. [Guide](docs/guide/endpoints.md) |
| Sign-in | Passwords, two-factor, passkeys, email confirmation, social providers; or tokens from Keycloak, Entra ID or any OpenID Connect provider. [Guide](docs/guide/authentication.md) |
| Authorization | Closed by default. Roles, policies, and per-user data that can't be read by mistake. [Guide](docs/guide/authorization.md) |
| Errors and API contract | Outcomes as C# unions, every error a ProblemDetails with a stable `code`, an OpenAPI document that lists them all. [Guide](docs/guide/results-and-errors.md) |
| Data | EF Core with Postgres (SQLite in tests), migrations, pagination, soft delete, UUIDv7 keys. [Guide](docs/guide/domain-and-data.md) |
| Background work | Messages with a transactional outbox, scheduled jobs, sagas. [Messaging](docs/guide/messaging.md) · [Jobs](docs/guide/jobs.md) · [Workflows](docs/guide/workflows.md) |
| Cache, files, mail | HybridCache, private file storage on disk or S3, SMTP. [Cache](docs/guide/caching.md) · [Files](docs/guide/files.md) · [Mail](docs/guide/mail.md) |
| Multi-tenancy | Organisations, members, roles, invitations; every query kept to the current tenant, plus an operator console for whoever runs the service. [Tenancy](docs/guide/tenancy.md) · [Operator](docs/guide/operator.md) |
| Webhooks and live events | Signed, retried deliveries; server-sent events to browsers. [Webhooks](docs/guide/webhooks.md) · [Broadcasting](docs/guide/broadcasting.md) |
| Testing | The whole app in memory, sign in as anyone, move the clock. [Guide](docs/guide/testing.md) |
| Aspire | Postgres, pgAdmin and Scalar wired in, with a project or file-based AppHost. [Guide](docs/guide/aspire.md) |
| Web app | Optional React app next to the API with a typed client: `osfx new --frontend react`. [Guide](docs/guide/frontend.md) |
| Guardrails | 28 rules; each is a build error that says its fix. [Reference](docs/reference/analyzers.md) |

You choose what goes in: `osfx new --with cache,jobs --without identity`, or `osfx add mail` later. A modular monolith is `--structure modular-monolith`. [Batteries](docs/guide/modules.md) · [Structures](docs/guide/structures.md) · [CLI reference](docs/reference/cli.md)

## Update

```bash
osfx update self        # the command itself (osfx update self --check only looks)
osfx agent update       # in an app: the skill that matches the new version
```

## Telemetry

Off unless you say yes. `osfx` asks once; `osfx telemetry disable` or `DO_NOT_TRACK=1` turns it off. [What is collected](docs/reference/telemetry.md).

## Trouble?

- Something doesn't work: [Troubleshooting](docs/troubleshooting.md). A bug or a missing piece: [open an issue](https://github.com/iosama/osfx-cli/issues).

## License

[Apache-2.0](LICENSE). [Contributing](CONTRIBUTING.md) ([daily builds](CONTRIBUTING.md#daily-builds)) · [Third-party notices](THIRD-PARTY-NOTICES.md)
