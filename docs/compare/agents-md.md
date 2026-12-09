# Osfx compared with AGENTS.md alone

`AGENTS.md` is a plain Markdown file that coding agents read for instructions. It works with any language and costs nothing. Osfx is for the cases where a written instruction is not enough on its own.

## At a glance

| | AGENTS.md alone | Osfx |
|---|---|---|
| What it is | Instructions in a file | Instructions, plus a generator, analyzers and a CLI |
| Who enforces a rule | The agent, if it follows the file | The compiler: a broken rule fails the build |
| Creating code | The agent writes it from the instructions | `osfx new` and `osfx make:feature` write it |
| Checking the result | Whatever tests and commands you list | `osfx check` builds, runs the [analyzers](../reference/analyzers.md) and runs the tests |
| Seeing a skipped rule | You read the diff | `osfx check` lists every skipped rule |
| Stack | Any | .NET (built for .NET 11, the current release), ASP.NET Core, EF Core and Aspire |
| Rules | Yours | The [ones Osfx ships](../reference/analyzers.md); no way to add your own is documented |
| Setup | Write a file | Install a tool; the app comes with its own `AGENTS.md` |

## What AGENTS.md alone does well

- It is instant, free and works with every agent that reads it.
- It fits any language, framework or house style.
- Your rules are exactly the ones you wrote.
- There is no tool to install and nothing that can go out of date with a package version.

For a small project, or one with a style of its own, a good `AGENTS.md` may be all you need.

## Where a file is not enough

A file is advice, and a strong agent with a clear file often follows it. The difference shows when it doesn't: a weaker agent, a long session, a file that grew vague, or a rule that nobody wrote down. Nothing stops the build when a line is missed.

Osfx moves the rules that matter from the file into the build. For example, an endpoint that reads every user's rows fails with `OSFX017` and the message names the fix. The agent sees the error in the same loop it already runs, and fixes it. Skipping a rule has to be written in code, such as `[AllOwners]`, and `osfx check` lists it.

It also removes work from the file. An instruction like "put one endpoint per file, with a route, an access attribute and a test" becomes a command: `osfx make:feature Notes/DeleteNote`. See [Coding agents](../guide/agents.md) for what is written into an app.

## Trade-offs of Osfx

- It covers .NET backends built its way, on .NET 11, the current release.
- You can't add your own analyzer rules (no way to is documented). A rule that is not there goes in your `AGENTS.md`, where it is advice only.
- It is a preview, so the API can change.
- The package source is [not published](../license.md).
- The rules catch specific mistakes. They don't replace review or testing.

## When not to use Osfx

- Your project is not a .NET API, or can't use .NET 11 yet.
- You have an existing app with its own architecture that you don't want to change.
- The rules you care about are about style or naming. Osfx's rules cover structure, data, security and messaging, not style.
- You want to read the source of everything your build depends on.

## Using both

Osfx writes an `AGENTS.md` into each new app that points at its skill, so the two work together. Add your own rules to that file. Run `osfx agent update` after you upgrade the tool, so the skill matches the packages.
