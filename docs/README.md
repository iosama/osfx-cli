# Osfx documentation

<!-- description: Start here. Create a .NET app with Osfx yourself or with a coding agent, then pick the job you need to finish. -->

Osfx is an opinionated backend stack for .NET: a thin layer over .NET 11 and Aspire, with a CLI, optional batteries and agent skills. Common backend mistakes fail the build.

## Choose your way in

| I write the code | My coding agent writes the code |
|---|---|
| 1. [Install](install.md) | 1. [Set up your agent](guide/agents.md#start-from-nothing) |
| 2. [Getting started](getting-started.md): run a new app and add a feature | 2. [Give it a job](guide/agents.md#work-in-an-app) |
| 3. [Build your first feature](use-cases/first-feature.md) | 3. [Review what it did](guide/agents.md#review-what-it-did) |

Then pick a job below. [How Osfx works](concepts.md) explains the parts.

## Finish a job

The how-to pages use one app, `Shop`, made by `osfx new`.

| I want to | Read |
|---|---|
| Add an entity with create, read, update, delete and tests | [First feature](use-cases/first-feature.md) |
| Add or rename a column without losing data | [Change the model](use-cases/change-the-model.md) |
| Let users upload a file and download it again | [Upload a file](use-cases/upload-a-file.md) |
| Let a customer's server call my API | [Customer API](use-cases/customer-api.md) |
| Tell customers' servers when something happens, or receive a provider's webhook | [Webhooks for customers](use-cases/webhooks-for-customers.md) |
| Sell to teams: tenants, invitations, roles, operator | [Team app](use-cases/team-app.md) |
| Add a page to the web app | [Add a screen](use-cases/add-a-screen.md) |
| Let an AI agent use my app | [Agent access](use-cases/agent-access.md) |
| Upgrade an app to a newer Osfx | [Upgrade](use-cases/upgrade.md) |

## Look something up

### Build

| Topic | Read |
|---|---|
| Add or change an endpoint, validate input | [Endpoints](guide/endpoints.md) |
| Return errors clients can rely on | [Results and errors](guide/results-and-errors.md) |
| Model data, migrate, paginate | [Domain and data](guide/domain-and-data.md) |
| Sign users in: passwords, two-factor, passkeys, providers, Keycloak | [Authentication](guide/authentication.md) |
| Decide who may do what; keep users' data apart | [Authorization](guide/authorization.md) |
| Test | [Testing](guide/testing.md) |
| Add a React web app with a typed client | [The web app](guide/frontend.md) |

### Add a capability

| Topic | Read |
|---|---|
| Choose which batteries an app has | [Batteries](guide/modules.md) |
| Cache, files, mail, live events | [Caching](guide/caching.md), [File storage](guide/files.md), [Mail](guide/mail.md), [Broadcasting](guide/broadcasting.md) |
| Work after the response, on a schedule, or over days | [Messaging](guide/messaging.md), [Jobs](guide/jobs.md), [Workflows](guide/workflows.md) |
| Integrations | [API keys](guide/api-keys.md), [Webhooks](guide/webhooks.md) |
| Multi-tenant service and support access | [Tenancy](guide/tenancy.md), [Operator](guide/operator.md) |
| AI | [AI models](guide/ai.md), [Search](guide/search.md), [Tools](guide/tools.md), [Agent Auth](guide/agent-auth.md), [Agents in your app](guide/agents-in-app.md) |

### Ship

| Topic | Read |
|---|---|
| Run with Postgres, see logs and traces | [Aspire](guide/aspire.md) |
| One project or a modular monolith | [Project structures](guide/structures.md) |
| Know what's protected by default; set CORS and limits | [Security](guide/security.md) |
| Fix a build error or odd behaviour | [Troubleshooting](troubleshooting.md) |

### Reference

[CLI](reference/cli.md), [configuration](reference/configuration.md), [build rules](reference/analyzers.md), [error codes](reference/error-codes.md), [identity endpoints](reference/identity-api.md), [versions](reference/versions.md), [telemetry](reference/telemetry.md)

### About

[Questions and answers](faq.md), [compared with templates](compare/templates.md), [compared with AGENTS.md](compare/agents-md.md), [manifesto](manifesto.md), [license](license.md), [changelog](changelog.md), [report an issue](https://github.com/iosama/osfx-cli/issues)
