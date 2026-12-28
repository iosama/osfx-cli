# Choosing what’s in your app

<!-- description: Pick batteries for a new Osfx app or add them later with osfx add: cache, files, mail, messaging, jobs, tenancy, AI and more. -->

A battery is an optional feature, such as `cache`, `files` or `mail`, that you pick when you create an app or add later. An app that never sends mail has no mail code, no mail package and no mail server in its AppHost.

A battery is not a *module* of a [modular monolith](structures.md), which is a part of your own app. Batteries work there too (see [Structures](structures.md#more-modules-and-batteries)).

## The batteries

Each battery has a name you pass to `osfx new --with` or `osfx add`, with exceptions for `--with` listed below:

| Battery | Gives you | Guide |
|---|---|---|
| `identity` | Users, sign-in, two-factor, passkeys. **On by default** | [Authentication](authentication.md) |
| `cache` | `HybridCache`, with Valkey under Aspire | [Caching](caching.md) |
| `files` | Private S3-compatible file storage, expiring links | [File storage](files.md) |
| `mail` | SMTP mail, with Identity’s mail wired in | [Mail](mail.md) |
| `broadcasting` | Live events over server-sent events, shared through the cache | [Broadcasting](broadcasting.md) |
| `messaging` | Work after the request with a transactional outbox (Wolverine); the base for workflows and webhooks | [Messaging](messaging.md) |
| `webhooks` | Signed, retried webhooks to your users’ URLs; verifying received ones. Needs `messaging`, which it adds | [Webhooks](webhooks.md) |
| `webhook-inbox` | Take in other senders’ webhooks, each event once. Needs `messaging`, which it adds | [Webhooks](webhooks.md) |
| `jobs` | Scheduled jobs (cron), run once across instances | [Jobs](jobs.md) |
| `ai` | A chat model: Foundry Local on your machine, Microsoft Foundry when deployed | [AI models](ai.md) |
| `search` | Find text by meaning, in Qdrant (brings `ai`) | [Search](search.md) |
| `agents` | In-app agents that use your tools and ask before a change (brings `ai`) | [Agents in your app](../reference/agents.md) |
| `mcp` | Your `[Tool]` endpoints for AI agents, over the Model Context Protocol | [MCP](mcp.md) |
| `agent-auth` | Agents with their own revocable keys, approved by your user. Needs `identity` | [Agent Auth](agent-auth.md) |
| `tenancy` | Organisations with members, roles and invitations; every query kept to the current tenant | [Tenancy](tenancy.md) |
| `api-keys` | Keys a tenant’s machines call your `[ApiKey]` endpoints with. Needs `tenancy`, which it adds | [API keys](api-keys.md) |
| `operator` | For whoever runs the service: every tenant, suspend and resume, an audit log. Needs `tenancy`, which it adds | [Operator](operator.md) |

Every app has endpoints, validation, errors, OpenAPI and data.

[Workflows](workflows.md) are classes you write on top of `messaging` (`osfx make:saga`). They live in the `Osfx.Workflows` package, added with messaging, and aren’t a separate `osfx add` battery.

## Pick them when you create the app

Name the batteries with `--with`, or drop identity with `--without`:

```bash
osfx new Shop                                     # identity only
osfx new Shop --with cache,files,mail,messaging,webhooks,jobs   # identity and these
osfx new Shop --without identity                  # a service that takes tokens from an identity provider
osfx new Shop --without identity --with jobs
```

In a terminal, `osfx new` asks, with identity ticked. Each battery you pick gets its package. Generated `AddOsfxModules()` / `UseOsfxModules()` wire the modules on the contract, with one call each in `Program.cs`. Batteries that need a server also get it in the AppHost (either style).

`--with` does not take `webhook-inbox`, `agents`, `agent-auth`, `api-keys` or `operator`. Add those with `osfx add` once the app exists.

## Add them later

Run `osfx add` in your app’s folder:

```bash
osfx add cache
osfx add files mail jobs
```

In a modular monolith, name the module that owns the data: `osfx add jobs --project src/Shop.Core`.

`osfx add` makes the same edits `osfx new` would have, except for batteries on the module contract (`files`, `cache`, `mail`, `broadcasting`, `ai`, `search`, `mcp`). The generated `AddOsfxModules()` / `UseOsfxModules()` calls already in `Program.cs` wire those packages. Typed batteries (`messaging`, `tenancy`, …) still get their `Program.cs` lines, and it’s safe to run the command twice.

For `jobs`, `webhooks`, `webhook-inbox`, `tenancy`, `api-keys`, `agents`, `agent-auth` and `operator` the command also creates the migration for their tables (one migration if several). `messaging` needs none: Wolverine creates its tables when the app starts.

Check it worked:

```bash
osfx check
```

> **SQLite and new tables:** `dotnet run` creates `shop.db` once and never changes it. After a battery that added a migration, stop the app and run `rm -f src/Shop/shop.db src/Shop/shop.db-*` (all local data is lost). Postgres under Aspire applies the migration.

### When it prints lines for you to paste

When `osfx add` can’t change a file with certainty, it leaves the file alone, prints the lines to paste and exits with 1. This happens when, for example:

- the AppHost has several projects, or the API’s variable isn’t clear;
- a variable the battery wants (`cache`, `files`, `mail`, `chat`, `search`) is already in use;
- it can’t find `var app = builder.Build();` in `Program.cs`, your `DbContext`, or `base.OnModelCreating(...)` in it.

Paste the lines where it says, then run `osfx check`.

You can’t add `identity` later because it changes the database’s base class and the first migration. Create the app with it, or follow [Your own users](authentication.md#your-own-users) by hand.

## Without identity

Without identity, the app has a plain `AppDb`, the sample `Notes` feature, and one migration without user tables. Callers bring a token from an identity provider: set `Osfx:Auth:Authority` and `Osfx:Auth:Audience` ([Authentication](authentication.md#tokens-from-an-identity-provider)). Tests still sign in with `app.ClientAs(...)`.

## Identity without mail

Password reset is off when you create an app without the `mail` battery. `osfx new` writes `identity.PasswordReset = false`, so the app starts without a mail server and has no reset endpoints. To turn them on, either:

- Run `osfx add mail`, which removes that option for you
- Register your own `IEmailSender<AppUser>`, for example one that publishes a message to a notification service (see [Authentication](authentication.md))
