# Osfx documentation

New here? Do [Getting started](getting-started.md); it takes you from nothing to a tested feature. Then read [How Osfx works](concepts.md).

## I want to…

| | Read |
|---|---|
| Choose which batteries an app has | [Batteries](guide/modules.md) |
| Choose one project or a modular monolith; keep module boundaries | [Project structures](guide/structures.md) |
| Add a React web app with a typed client | [The web app](guide/frontend.md) |
| Add or change an endpoint, validate input | [Endpoints](guide/endpoints.md) |
| Return errors clients can rely on | [Results and errors](guide/results-and-errors.md) |
| Sign users in (password, two-factor, passkeys, other providers), or accept Keycloak tokens | [Authentication](guide/authentication.md) |
| Decide who may do what; keep users' data apart | [Authorization](guide/authorization.md) |
| Know what's protected by default; set CORS and limits | [Security](guide/security.md) |
| Model data, migrate, paginate | [Domain and data](guide/domain-and-data.md) |
| Do work after the response, reliably | [Messaging](guide/messaging.md) |
| Run something on a schedule, once across instances | [Jobs](guide/jobs.md) |
| Cache | [Caching](guide/caching.md) |
| Store uploads | [File storage](guide/files.md) |
| Send mail | [Mail](guide/mail.md) |
| Run a process that waits for events and time | [Workflows](guide/workflows.md) |
| Call your users' URLs, or accept someone's webhooks | [Webhooks](guide/webhooks.md) |
| Let AI agents call your API | [Tools](guide/tools.md) |
| Let each agent have its own key, approved by your user | [Agent Auth](guide/agent-auth.md) |
| Let a customer's servers call your API | [API keys](guide/api-keys.md) |
| Call a model from your app | [AI models](guide/ai.md) |
| Search your data by meaning | [Search](guide/search.md) |
| Give your app an agent that uses your tools | [Agents in your app](guide/agents-in-app.md) |
| Push live events to browsers | [Broadcasting](guide/broadcasting.md) |
| Test | [Testing](guide/testing.md) |
| Use Claude Code, Codex, Copilot or another coding agent | [Coding agents](guide/agents.md) |
| Run it with Postgres, see logs and traces | [Aspire](guide/aspire.md) |
| See and support every tenant of a multi-tenant service | [Operator](guide/operator.md) |
| Decide whether Osfx fits, next to a project template or an `AGENTS.md` file | [Compared with templates](compare/templates.md), [compared with AGENTS.md](compare/agents-md.md) |
| Fix a build error or odd behavior | [Troubleshooting](troubleshooting.md) |

## Reference

[License](license.md) · [Install script](install.md) · [Changelog](changelog.md) · [CLI](reference/cli.md) · [Configuration](reference/configuration.md) · [Identity endpoints](reference/identity-api.md) · [Error codes](reference/error-codes.md) · [Analyzer rules](reference/analyzers.md) · [Versions](reference/versions.md) · [Telemetry](reference/telemetry.md)

## The rules on one screen

- One endpoint is one static class in `Features/<Area>/`, with `[Endpoint]`, `[Access]` and one `Handle`.
- Input is a record, validated before `Handle` runs.
- Expected failures are values (unions, `Problem`), never exceptions. Every error has a stable `code`.
- A user's rows are `IOwned` and read through `.OwnedBy(user)`.
- Aggregates only where business rules live; change them only through methods.
- No query inside a loop, no lazy loading, no secrets in responses: the compiler enforces it.
- Run `osfx check` until it prints `ok`.

## About the project

[Questions and answers](faq.md) · [Report an issue or suggest a change](https://github.com/iosama/osfx-cli/issues)
