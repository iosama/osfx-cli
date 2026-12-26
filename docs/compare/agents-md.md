# Osfx compared with AGENTS.md alone

`AGENTS.md` is a plain Markdown file that coding agents read for instructions. It works with any language and costs nothing. Osfx is for the cases where a written instruction is not enough on its own.

## At a glance

The main difference is who enforces a rule:

| | AGENTS.md alone | Osfx |
|---|---|---|
| What it is | Instructions in a file | Instructions, plus a generator, analyzers and a CLI |
| Who enforces a rule | The agent, if it follows the file | The compiler: a broken rule fails the build |
| Creating code | The agent writes it from the instructions | `osfx new` and `osfx make:feature` write it |
| Checking the result | Whatever tests and commands you list | `osfx check` builds, runs the [analyzers](../reference/analyzers.md) and runs the tests |
| Seeing a skipped rule | You read the diff | `osfx check` lists every skipped rule |
| Stack | Any | .NET (built for .NET 11, the current release), ASP.NET Core, EF Core and Aspire |
| Rules | Yours | The [ones Osfx ships](../reference/analyzers.md), plus your own [rule packs](../reference/analyzers.md#rule-packs) |
| Setup | Write a file | Install a tool; the app comes with its own `AGENTS.md` |

## What AGENTS.md alone does well

A single file costs the least and fits anywhere:

- It takes no setup, costs nothing and works with every agent that reads it.
- It fits any language, framework or house style.
- Your rules are exactly the ones you wrote.
- There is no tool to install and nothing that can go out of date with a package version.

For a small project, or one with a style of its own, a good `AGENTS.md` may be all you need.

## Where a file is not enough

A file is advice, and a capable agent with a clear file can follow it well. The difference shows when an agent misses a rule. That can happen with a weaker agent, a long session, a vague file or a rule nobody wrote down, and the build still passes.

Osfx moves the rules that matter from the file into the build. For example, an endpoint that reads every user’s rows fails with `OSFX017`, and the message names the fix. The agent sees the error in the loop it already runs.

To skip a rule on purpose, you write it in code, such as `[AllOwners]`, and `osfx check` lists it.

Osfx also removes work from the file. An instruction like “put one endpoint per file, with a route, an access attribute and a test” becomes a command: `osfx make:feature Notes/DeleteNote`. See [Coding agents](../guide/agents.md) for what is written into an app.

## Trade-offs of Osfx

Osfx asks you to accept these limits:

- It covers .NET backends built its way, on .NET 11, the current release.
- To enforce a rule of your own, you write a Roslyn analyzer (a [rule pack](../reference/analyzers.md#rule-packs)). A rule in your `AGENTS.md` alone is advice.
- It is a preview, so the API can change.
- The package source is [not published](../license.md).
- The rules catch specific mistakes. They don’t replace review or testing.

## When not to use Osfx

Stay with `AGENTS.md` alone in these cases:

- Your project is not a .NET API, or can’t use .NET 11 yet.
- You have an existing app with its own architecture that you don’t want to change.
- You care most about style or naming rules. Osfx’s rules cover structure, data, security and messaging, not style.
- You want to read the source of everything your build depends on.

## Using both

Osfx writes an `AGENTS.md` into each new app that points at its skills, so the two work together. Add your own rules to that file. After you update the tool, run `osfx upgrade` in the app. It moves the packages to the tool’s version and refreshes the skills.
