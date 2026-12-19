# Choosing what's in your app

<!-- description: Pick batteries for a new Osfx app or add them later with osfx add: cache, files, mail, messaging, jobs, tenancy, AI and more. -->

A battery is a piece an app takes only if it needs it (`cache`, `files`, `mail`...). An app that never sends mail has no mail code, no mail package and no mail server in its AppHost.

A battery is not a *module* of a [modular monolith](structures.md), which is a part of your own app. Batteries work there too (see [Structures](structures.md#more-modules-and-batteries)).

## The batteries

| Battery | Gives you | Guide |
|---|---|---|
| `identity` | Users, sign-in, two-factor, passkeys. **On by default** | [Authentication](authentication.md) |
| `cache` | `HybridCache`, with Valkey under Aspire | [Caching](caching.md) |
| `files` | Private file storage on disk or S3, expiring links | [File storage](files.md) |
| `mail` | SMTP mail, with Identity's mail wired in | [Mail](mail.md) |
| `broadcasting` | Live events over server-sent events, shared through the cache | [Broadcasting](broadcasting.md) |
| `messaging` | Work after the request with a transactional outbox (Wolverine); the base for workflows and webhooks | [Messaging](messaging.md) |
| `webhooks` | Signed, retried webhooks to your users' URLs; verifying received ones. Needs `messaging`, which it adds | [Webhooks](webhooks.md) |
| `webhook-inbox` | Take in other senders' webhooks, each event once. Needs `messaging`, which it adds | [Webhooks](webhooks.md) |
| `jobs` | Scheduled jobs (cron), run once across instances | [Jobs](jobs.md) |
| `ai` | A chat model: Foundry Local on your machine, Microsoft Foundry when deployed | [AI models](ai.md) |
| `search` | Find text by meaning, in Qdrant (brings `ai`) | [Search](search.md) |
| `agents` | In-app agents that use your tools and ask before a change (brings `ai`) | [Agents in your app](agents-in-app.md) |
| `mcp` | Your `[Tool]` endpoints for AI agents, over the Model Context Protocol | [Tools](tools.md) |
| `agent-auth` | Agents with their own revocable keys, approved by your user. Needs `identity` | [Agent Auth](agent-auth.md) |
| `tenancy` | Organisations with members, roles and invitations; every query kept to the current tenant | [Tenancy](tenancy.md) |
| `api-keys` | Keys a tenant's machines call your `[ApiKey]` endpoints with. Needs `tenancy`, which it adds | [API keys](api-keys.md) |
| `operator` | For whoever runs the service: every tenant, suspend and resume, an audit log. Needs `tenancy`, which it adds | [Operator](operator.md) |

Endpoints, validation, errors, OpenAPI and data are always there.

[Workflows](workflows.md) are classes you write on top of `messaging` (`osfx make:saga`), so they are not a battery.

## Pick them when you create the app

```bash
osfx new Shop                                     # identity only
osfx new Shop --with cache,files,mail,messaging,webhooks,jobs   # identity and these
osfx new Shop --without identity                  # a service that takes tokens from an identity provider
osfx new Shop --without identity --with jobs
```

In a terminal, `osfx new` asks, with identity ticked. Each battery you pick gets its package and its line in `Program.cs`. Those that need a server also get it in the AppHost (either style).

`--with` does not take `webhook-inbox`, `agents`, `agent-auth`, `api-keys` or `operator`. Add those with `osfx add` once the app exists.

## Add them later

Run it in your app's folder.

```bash
osfx add cache
osfx add files mail jobs
```

In a modular monolith, name the module that owns the data: `osfx add jobs --project src/Shop.Core`.

`osfx add` makes the same edits `osfx new` would have. It is safe to run twice.

For `jobs`, `webhooks`, `webhook-inbox`, `tenancy`, `api-keys`, `agents`, `agent-auth` and `operator` it also creates the migration for their tables (one migration if several). `messaging` needs none: Wolverine creates its tables when the app starts.

Check it worked:

```bash
osfx check
```

> **SQLite and new tables:** `dotnet run` creates `shop.db` once and never changes it. After a battery that added a migration, stop the app and run `rm -f src/Shop/shop.db src/Shop/shop.db-*` (all local data is lost). Postgres under Aspire applies the migration.

### When it prints lines for you to paste

When it can't change something with certainty, it leaves that file alone, prints the lines to paste, and exits with 1. For example:

- the AppHost has several projects, or the API's variable isn't clear;
- a variable the battery wants (`cache`, `storage`, `files`, `mailpit`, `mail`, `chat`, `search`, `embedding`) is already in use;
- it can't find `var app = builder.Build();` in `Program.cs`, your `DbContext`, or `base.OnModelCreating(...)` in it.

Paste the lines where it says, then run `osfx check`.

`identity` can't be added later: it changes the database's base class and the first migration. Create the app with it, or follow [Your own users](authentication.md#your-own-users) by hand.

## Without identity

The app has a plain `AppDb`, the sample `Notes` feature, and one migration without user tables. Callers bring a token from an identity provider: set `Osfx:Auth:Authority` and `Osfx:Auth:Audience` ([Authentication](authentication.md#tokens-from-an-identity-provider)). Tests still sign in with `app.ClientAs(...)`.

## Identity without mail

`osfx new` without the `mail` battery writes `identity.PasswordReset = false`, so the app starts everywhere without a mail server and has no reset endpoints. To turn them on, either:

- `osfx add mail` (it removes that option for you), or
- register your own `IEmailSender<AppUser>`, for example one that publishes a message to a notification service. See [Authentication](authentication.md).
