# Questions and answers

## What is Osfx?

A thin layer over .NET 11 and Aspire that makes common backend mistakes fail the build. It comes with ready-made pieces such as sign-in and jobs, a CLI, and skills for coding agents.

## Is it a replacement for ASP.NET Core or Aspire?

No. Endpoints become normal Minimal API mappings, data is plain EF Core, and Aspire runs the app. You can still map endpoints and configure options the usual way.

## Isn't an endpoint class just a controller written differently?

The class itself is nothing special. It has a predictable shape, so the build can check it: who may call it, whose data it reads, and every outcome it can return. [How Osfx works](concepts.md) shows what is generated.

## How is it different from Aspire configuration sources or project templates?

Those give a new project shared starting points. Osfx also checks the code written afterwards: [28 rules](reference/analyzers.md) fail the build.

## What if I want to read every user's rows?

Put [`[AllOwners]`](guide/authorization.md#users-own-data) on `Handle`. The rule stops doing it by accident, not on purpose.

## Can a coding agent just skip a rule?

It can write the code that skips one, but not quietly: `osfx check` lists every skipped rule each time. Review that list.

## Which coding agents does it work with?

Any that supports Agent Skills, including Claude Code, Codex, GitHub Copilot and Cursor. See [Coding agents](guide/agents.md).

## Is it free? Is it open source?

The packages and the tool are free under Apache-2.0. The source isn't public.

## Is it ready for production?

It's a preview maintained by one developer, so the API can change between versions. The rules catch specific mistakes; they don't make an app secure by themselves.
