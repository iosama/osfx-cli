# Questions and answers

<!-- description: Short answers about what Osfx is, what it works with, what you can change later, licensing, data and production. -->

Find short answers about what Osfx is, what it works with, what you can change later, licensing, data and production.

## What is Osfx?

Osfx is an opinionated .NET backend stack for coding agents: a thin layer over .NET 11 and Aspire, with a CLI and agent skills. Common backend mistakes fail the build. It’s free to use, and you can add pieces such as sign-in and jobs.

## How does Osfx help a coding agent build a .NET backend?

Your agent gets skills that describe one way to build a feature, and `osfx map` lists your endpoints and models. `osfx check` builds your app, runs the analyzers and runs your tests. When a build rule fails, the error message names the fix. See [work in an app](guide/agents.md#work-in-an-app).

## Can AI agents call your app’s endpoints?

Yes, once you mark them with `[Tool]`. The same sign-in, ownership and tenant rules apply to agent calls as to your users. Agents connect from outside or run inside your app, and each path needs its own setup. See [let an agent use your app](guide/agents.md#let-an-agent-use-your-app).

## Is it a replacement for ASP.NET Core or Aspire?

No. Endpoints become normal Minimal API mappings, data is plain EF Core, and Aspire runs the app. You can still map endpoints and configure options the usual way.

## Isn’t an endpoint class a controller written differently?

The class itself is nothing special. It has a predictable shape, so the build can check it: who may call it, whose data it reads, and every outcome it can return. [How Osfx works](concepts.md) shows what is generated.

## How is it different from Aspire configuration sources or project templates?

Those give a new project shared starting points. Osfx also checks the code written afterwards: its [build rules](reference/analyzers.md) fail the build. See [Osfx compared with project templates](compare/templates.md) and [compared with AGENTS.md alone](compare/agents-md.md).

## Can I add Osfx to an app I already have?

There is no command for that. `osfx new` creates apps, and `osfx add` adds batteries to them. Setting up an existing ASP.NET Core project by hand is not documented.

## What can I only choose when I create an app?

Choose these when you run `osfx new`.

| Choice | Option |
|---|---|
| Sign-in with your own accounts | On by default; `--without identity` leaves it out |
| One project, a modular monolith, or multi-service | `--structure` |
| A React web app | `--frontend react` |
| Organisation screens in that web app | `--with tenancy`, together with `--frontend react` |

You can add the rest later with [`osfx add`](reference/cli.md#osfx-add-battery).

## Which database does it use?

Postgres under `aspire run`, SQLite under `dotnet run` and in tests. [How Osfx works](concepts.md#where-the-data-lives) shows where each schema comes from.

## I changed the model and now I get a 500

The SQLite file is created once and never migrated. See [change the model](guide/domain-and-data.md#change-the-model).

## What if I want to read every user’s rows?

Put [`[AllOwners]`](guide/authorization.md#users-own-data) on `Handle`. The rule stops you doing it by accident, not on purpose.

## Can a coding agent skip a rule?

It can write the code that skips one, but not quietly: `osfx check` lists every skipped rule each time. Review that list.

## Which coding agents does it work with?

Any that supports Agent Skills, including Claude Code, Codex, GitHub Copilot and Cursor. See [Coding agents](guide/agents.md).

## How do I upgrade?

Update the tool with `osfx update self`, then run `osfx upgrade` in your app. See [upgrade an app](troubleshooting.md#upgrade-an-app).

## Is it ready for production?

It’s a preview, so the API can change between versions. The rules catch specific mistakes; they don’t make an app secure by themselves. There is no deployment guide yet. Before you go live, read [before production](guide/authentication.md#before-production), [security](guide/security.md) and, if you send webhooks, [keep the keys](guide/webhooks.md#keep-the-keys).

## Which .NET version does it need?

The .NET 11 SDK. Osfx is built for .NET 11, the current release, and moves to each new release after testing it. See the [support policy](reference/versions.md#support-policy); [Versions](reference/versions.md) also lists everything Osfx pins.

## What changed in the latest version?

See the [changelog](changelog.md).

## Is it free? Is it open source?

It is free under Apache-2.0: the packages, the tool, the docs, the skills and the install scripts. The source of the packages isn’t published, so it is free software with published docs, not open source in the usual sense. See [License](license.md).

## Is the install script safe?

It downloads a release from GitHub, checks its SHA-256 and unpacks the `osfx` program into your home folder. It needs no admin rights. [Install](install.md#what-the-script-does) lists every step, and `dotnet tool install -g Osfx.Cli --prerelease` avoids a script altogether.

## Does it send data?

Not unless you say yes. The `osfx` command asks once and the default is no. Your code, names, paths and error messages are never sent, and the packages and the apps you build send nothing. See [Telemetry](reference/telemetry.md).
