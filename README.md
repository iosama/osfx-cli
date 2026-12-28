<div align="center">

# Osfx

**An opinionated .NET backend stack for coding agents.**

[![License](https://img.shields.io/badge/license-Apache--2.0-blue.svg)](LICENSE) ![Status](https://img.shields.io/badge/status-pre--release-orange.svg)

</div>

A thin layer over .NET 11 and Aspire, not a replacement: start an app, build features, and verify them with one CLI. Common backend mistakes fail the build.

```csharp
var todo = await db.Todos.FirstOrDefaultAsync(t => t.Id == id, ct);   // any user's todo
```

```text
error OSFX017  Endpoint 'CompleteTodo' touches every user's 'Todo'. Chain .OwnedBy(user), or put [AllOwners] on Handle if that is meant.
```

A plain .NET app ships that line. Osfx stops the build and says how to fix it.

**Skipping a rule on purpose?** Say so in code, such as `[AllOwners]`. `osfx check` lists every skipped rule, so none goes unnoticed.

## Get started

You need the [.NET 11 SDK](https://dotnet.microsoft.com/download).

**You write the code:**

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash      # macOS, Linux
irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex             # Windows PowerShell
```

Or as a .NET tool: `dotnet tool install -g Osfx.Cli --prerelease`. On macOS and Linux the script prints a line to add to your PATH; add it and open a new terminal.

```bash
osfx new Shop
cd Shop && git init && osfx check
dotnet run --project src/Shop           # https://localhost:7080, no Docker
```

Next: [Getting started](docs/getting-started.md), then [build a whole resource](docs/getting-started.md#build-a-whole-resource).

**Your coding agent writes the code:** install the skills once, restart the agent, then paste the prompt.

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/install-skills.sh | bash
```

```text
Use the osfx-new skill to set up Osfx and create my first app.

- If `osfx` isn't installed, install it as the skill says.
- Ask me for the app name and which batteries I want (cache, files, mail, broadcasting, messaging, webhooks, jobs, tenancy, ai, search, mcp), then run `osfx new` with those options as arguments.
- Run `osfx check` until it prints "osfx check: ok".
- Then tell me how to run the app, and use the osfx-feature skill for every change after that.
```

Next: [set up and check your agent’s work](docs/guide/agents.md).

## Finish a job

[Build a resource](docs/getting-started.md#build-a-whole-resource) · [Change the model](docs/guide/domain-and-data.md#change-the-model) · [Upload a file](docs/guide/files.md) · [Customer API](docs/guide/api-keys.md) · [Webhooks for customers](docs/guide/webhooks.md) · [Team app](docs/guide/tenancy.md) · [Add a screen](docs/guide/frontend.md#add-a-screen) · [Agent access](docs/guide/agents.md#let-an-agent-use-your-app) · [Upgrade](docs/troubleshooting.md#upgrade-an-app) · [All docs](docs/README.md)

## How it works

Osfx gives each concern one convention.

| Concept | What you get |
|---|---|
| **Source generation** | One class per endpoint. Routes and typed URLs are [generated](docs/concepts.md). |
| **Build guardrails** | [Build rules](docs/reference/analyzers.md) that fail the build. Each error says its fix, and `osfx check` lists any you skip. |
| **CLI** | `new`, `make:feature`, `add`, `check`: the [same result every time](docs/reference/cli.md). |
| **Agent skills** | Your agent [knows the conventions](docs/guide/agents.md) from the first prompt. |

## Features

Pick what you need: `osfx new --with cache,jobs`, or `osfx add mail` later.

| Area | Features |
|---|---|
| **Auth** | [Sign-in](docs/guide/authentication.md) with passwords, passkeys, 2FA or your identity provider; [authorization](docs/guide/authorization.md) closed by default |
| **API** | [Validation](docs/guide/endpoints.md), [typed errors and OpenAPI](docs/guide/results-and-errors.md) |
| **Data** | [EF Core, Postgres, migrations, pagination](docs/guide/domain-and-data.md) |
| **Background** | [Messaging with an outbox](docs/guide/messaging.md), [jobs](docs/guide/jobs.md), [workflows](docs/guide/workflows.md) |
| **AI** | [Agent surfaces](docs/guide/ai-overview.md), [your endpoints as agent tools](docs/guide/tools.md) over [MCP](docs/guide/mcp.md), [Agent Auth](docs/guide/agent-auth.md) (preview of a draft protocol), [models with token budgets](docs/guide/ai.md), [in-app agents that ask before a change](docs/reference/agents.md), [search by meaning](docs/guide/search.md) |
| **Services** | [Cache](docs/guide/caching.md), [files](docs/guide/files.md), [mail](docs/guide/mail.md), [webhooks](docs/guide/webhooks.md), [live events](docs/guide/broadcasting.md) |
| **SaaS** | [Multi-tenancy](docs/guide/tenancy.md), [API keys](docs/guide/api-keys.md), [operator console](docs/guide/operator.md) |
| **Dev** | [Aspire](docs/guide/aspire.md), [in-memory testing](docs/guide/testing.md), [React app](docs/guide/frontend.md) |

## Agents are another caller

Mark an endpoint with `[Tool]`, and an AI agent can call it under the same sign-in, ownership and tenant rules as your user:

```csharp
[Endpoint("DELETE", "/projects/{id}")]
[Access("tenant:admin")]
[Tool("Delete one project by id.", Approval = ToolApproval.Client)]
public static class DeleteProject
```

Serve it to MCP clients (`osfx add mcp`), take another server's tools with `AddOsfxMcpClient`, or let each agent register its own key and have your user approve what it may do (`osfx add agent-auth`).

## Status

**Preview**: the API can change. The build rules catch specific mistakes, not every one.

## What is licensed

Osfx is free to use under the Apache License 2.0. That covers the published NuGet packages, the `osfx` CLI, the documentation, the agent skills, the install scripts and the examples in this repository. You can use Osfx in personal and commercial projects. The code that `osfx new` and `osfx make:feature` generate for you is yours.

The source code of the packages is not published. This repository holds the docs, skills, scripts and examples only. Osfx is therefore free software with published docs, not open source in the usual sense.

The Osfx name is not licensed for use as a product or project name. Apache-2.0 does not grant that right.

Contributions to this repository are accepted under Apache-2.0.

[Manifesto](docs/manifesto.md) · [Troubleshooting](docs/troubleshooting.md) · [Issues](https://github.com/iosama/osfx-cli/issues) · [Contributing](CONTRIBUTING.md) ([daily builds](CONTRIBUTING.md#daily-builds)) · [License](LICENSE) · [Third-party notices](THIRD-PARTY-NOTICES.md)
