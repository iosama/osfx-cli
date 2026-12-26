# Osfx compared with project templates

A project template writes files once. Osfx also keeps checking the code you write after the first day. If you only need a good starting point, a template is enough.

## At a glance

The main difference is what happens after you create the project:

| | A project template | Osfx |
|---|---|---|
| Gives you | A set of starting files | A starting app, plus packages, a generator, analyzers and a CLI |
| After the first day | Nothing checks the code | [39 rules](../reference/analyzers.md) fail the build, and `osfx check` lists every skipped rule |
| Adding a feature | You copy a file or ask your agent to | `osfx make:feature` writes the endpoint file and a test that fails until you write it |
| Routes and URLs | Written by hand | Generated from each endpoint class |
| Agent instructions | Whatever you write | Skills and an `AGENTS.md` written into the app |
| Your code depends on | Only what you add | The Osfx packages |
| Source of what you depend on | Yours to read and change | The package source is [not published](../license.md) |
| .NET versions | Any | Built for .NET 11, the current release |
| Structure | Whatever the template chose | One endpoint per file, no controllers or repositories by default |

## What a template does well

A template leaves you in full control:

- You own every line. No package sets your conventions.
- It works with any .NET version and any structure you prefer.
- You have nothing to learn beyond .NET itself.
- It’s stable: the files don’t change under you.

If your team already has strong conventions and a review process that holds, a template leaves you less to manage.

## What Osfx adds

Osfx keeps working after it creates the app:

- **Checks that last.** A rule such as “an endpoint must not read every user’s data by accident” fails the build every time. Nobody has to remember it. See [How Osfx works](../concepts.md).
- **A loop for new code.** `osfx map` shows the app, `osfx make:feature` adds an endpoint and a failing test, and `osfx check` builds, runs the analyzers and runs the tests. [Getting started](../getting-started.md) walks through it.
- **Batteries.** A new app includes sign-in. You pick options such as jobs, mail, files, caching, webhooks, messaging and tenancy with `osfx new --with`, or add them later with `osfx add`.
- **An Aspire AppHost.** A new app comes with one that runs Postgres, applies the migrations and starts the API. See [Aspire](../guide/aspire.md).

## Trade-offs of Osfx

Osfx asks you to accept these limits:

- It is opinionated. If you prefer controllers, repositories or a mediator, you will work against it. The [manifesto](../manifesto.md) says what it won’t do.
- It is a preview, so the API can change between versions.
- It is built for .NET 11, the current release, so it needs the .NET 11 SDK. It moves to each new release after testing.
- Your app references Osfx packages. You can read the generated code, but not the package source.
- The rules catch specific mistakes. They don’t make an app secure by themselves.

## When not to use Osfx

Choose a template instead in these cases:

- You need a stable API today, or you have to stay on an older .NET release.
- You want to read or change the source of every dependency.
- Your team’s structure is already set and differs from one endpoint per file.
- You are building something other than an API backend.

## Using both

You can keep a template of your own for other projects and use Osfx for new API backends. Osfx doesn’t wrap ASP.NET Core, so [leaving the paved road](../concepts.md#leaving-the-paved-road) in one place doesn’t affect the rest.
