# Questions and answers

## What is Osfx?

Osfx is a free, opinionated backend stack for .NET that gives AI coding agents one consistent way to build, check and run an API. It is a thin layer over .NET 11 and Aspire that makes common backend mistakes fail the build, with ready-made pieces such as sign-in and jobs, a CLI, and skills for coding agents.

## Is it a replacement for ASP.NET Core or Aspire?

No. Endpoints become normal Minimal API mappings, data is plain EF Core, and Aspire runs the app. You can still map endpoints and configure options the usual way.

## Isn't an endpoint class just a controller written differently?

The class itself is nothing special. It has a predictable shape, so the build can check it: who may call it, whose data it reads, and every outcome it can return. [How Osfx works](concepts.md) shows what is generated.

## How is it different from Aspire configuration sources or project templates?

Those give a new project shared starting points. Osfx also checks the code written afterwards: [30 rules](reference/analyzers.md) fail the build. See [Osfx compared with project templates](compare/templates.md) and [compared with AGENTS.md alone](compare/agents-md.md).

## What if I want to read every user's rows?

Put [`[AllOwners]`](guide/authorization.md#users-own-data) on `Handle`. The rule stops doing it by accident, not on purpose.

## Can a coding agent just skip a rule?

It can write the code that skips one, but not quietly: `osfx check` lists every skipped rule each time. Review that list.

## Which coding agents does it work with?

Any that supports Agent Skills, including Claude Code, Codex, GitHub Copilot and Cursor. See [Coding agents](guide/agents.md).

## Is it free? Is it open source?

It is free under Apache-2.0: the packages, the tool, the docs, the skills and the install scripts. The source of the packages isn't published, so it is free software with published docs, not open source in the usual sense. See [License](license.md).

## Is the install script safe?

It downloads a release from GitHub, checks its SHA-256 and unpacks the `osfx` program into your home folder. It needs no admin rights. [What the install script does](install.md) lists every step, and `dotnet tool install -g Osfx.Cli --prerelease` avoids a script altogether.

## Does it send data?

Not unless you say yes. The `osfx` command asks once and the default is no. Your code, names, paths and error messages are never sent, and the packages and the apps you build send nothing. See [Telemetry](reference/telemetry.md).

## Which .NET version does it need?

The .NET 11 SDK. Osfx is built for .NET 11, the current release, and moves to each new release after testing it. See the [support policy](reference/versions.md#support-policy); [Versions](reference/versions.md) also lists everything Osfx pins.

## What changed in the latest version?

See the [changelog](changelog.md).

## Is it ready for production?

It's a preview, so the API can change between versions. The rules catch specific mistakes; they don't make an app secure by themselves.
