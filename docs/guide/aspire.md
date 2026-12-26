# Aspire

<!-- description: How a new Osfx app runs under Aspire: the AppHost, HTTPS, migrations, service defaults and telemetry. -->

Aspire runs everything around your services, and Osfx shapes what’s inside them. This page covers the AppHost, HTTPS, migrations, service defaults and telemetry.

## Run an app

`aspire run` starts the whole app. You need the Aspire CLI and Docker (see [Getting started](../getting-started.md)). In the app’s folder, run:

```bash
aspire run
```

Aspire starts Postgres, applies the migrations, then starts the API. For logs and traces, open the dashboard URL that `aspire run` prints. Without Docker, `dotnet run --project src/Shop` runs the API alone on SQLite.

## AppHost (Aspire 17 format)

The AppHost is the C# program that describes what Aspire runs. Osfx supports both C# AppHost styles and detects which one a repository has (see [below](#how-osfx-finds-the-apphost)).

| | Project-based | File-based |
|---|---|---|
| Files | `MyApp.AppHost.csproj` + `AppHost.cs` | a single `apphost.cs` |
| In the solution | Yes | No (a solution can’t hold a `.cs` file); `osfx check` compiles it |
| Typed end-to-end test (`CreateAsync<Projects.X>`) | Yes | No: a test project has nothing to reference |

### Project-based

Use plain `Microsoft.NET.Sdk` with `Aspire.Hosting.AppHost` and `Aspire.Hosting.Dotnet`; `Aspire.AppHost.Sdk` is obsolete.

This is the core of a `Shop` app’s `AppHost.cs`; the generated one adds HTTPS settings for Scalar:

```csharp
using Scalar.Aspire;

var builder = DistributedApplication.CreateBuilder(args);

var postgres = builder.AddPostgres("postgres").WithDataVolume().WithPgAdmin();
var db = postgres.AddDatabase("shopdb"); // matches Database.ConnectionName

var api = builder.AddDotnetProject("api", "../Shop/Shop.csproj")
    .WithReference(db)
    .WaitFor(db)
    .WithHttpHealthCheck("/health")
    .WithExternalHttpEndpoints();

if (builder.ExecutionContext.IsRunMode)
    builder.AddScalarApiReference().WithApiReference(api);   // Scalar.Aspire

var migrations = api.AddEFMigrations("migrations")
    .WithReference(db)
    .WaitFor(db)
    .RunDatabaseUpdateOnStart()
    .PublishAsMigrationBundle(publishContainer: true);

api.WaitForCompletion(migrations);

builder.Build().Run();
```

One service means one database, one project entry and one migrations resource.

### What a new app’s AppHost includes

A generated AppHost sets up these resources:

| | |
|---|---|
| Postgres, with a data volume | and pgAdmin (`WithPgAdmin`) |
| EF migrations resource | applied before the API starts |
| Scalar (`Scalar.Aspire`) | one API reference for your services, from their OpenAPI documents. Local runs only |

### HTTPS locally

Local runs use HTTPS except for pgAdmin and Postgres:

| | Served over |
|---|---|
| Dashboard, API, Scalar, Keycloak | HTTPS, with .NET’s development certificate (`dotnet dev-certs https --trust`) |
| pgAdmin | HTTP on localhost: its container can’t be given the certificate without overriding its startup |
| Postgres | Aspire’s own settings; not changed by Osfx |

Scalar needs extra lines for this, which use an Aspire API still marked experimental. The generated AppHost includes them.

### Order around migrations

Finish configuring the service (`WithReference`, `WithEnvironment`) **before** calling `AddEFMigrations` on it. We saw environment added afterwards go missing once: the app started without its connection string and not in Development.

We couldn’t reproduce it on Aspire 17.0.1 with `Aspire.Hosting.EntityFrameworkCore` 17.0.1-preview.1.26602.2 in a minimal AppHost, so it may not affect your version. Keeping the order costs nothing. Tests under `dotnet test` wouldn’t catch it, because they skip the migrations resource.

### File-based

A file-based AppHost holds the same code, with packages declared at the top of `apphost.cs` instead of in a project:

```csharp
#:package Aspire.Hosting.AppHost@17.0.1
#:package Aspire.Hosting.Dotnet@17.0.1
#:package Aspire.Hosting.PostgreSQL@17.0.1
#:package Aspire.Hosting.EntityFrameworkCore@17.0.1-preview.1.26602.2
#:package Scalar.Aspire@1.4.3

var builder = DistributedApplication.CreateBuilder(args);
// ... as above
```

If the repository uses central package management (`Directory.Packages.props`), drop every `@version` and list the versions there; otherwise the build fails with NU1008.

`aspire init --file-based` creates the file with its `aspire.config.json`.

### How Osfx finds the AppHost

Osfx looks in this order:

1. The nearest `aspire.config.json` (from the app up to the repository root), as the Aspire CLI does.
2. Otherwise, every `apphost.cs` with an `Aspire.Hosting.AppHost` directive and every AppHost project under the repository root. With several, those that mention the app’s `.csproj` win.

`osfx map` prints the result. TypeScript and other non-C# AppHosts are ignored.

In project-based end-to-end tests, the migrations resource doesn’t work under `dotnet test`. Aspire 17’s Entity Framework (EF) integration takes dotnet-ef’s framework from the test host. Skip the resource there and apply the migrations from the test.

## Keycloak

Keycloak is optional and issues tokens. See [Keycloak with Aspire](authentication.md#keycloak-with-aspire).

## Service defaults

Service defaults add telemetry, health checks and HTTP resilience to a service. Reference `Osfx.ServiceDefaults`, which replaces the `aspire-servicedefaults` template. Then call `builder.AddServiceDefaults()` and `app.MapDefaultEndpoints()`.

| It adds | Detail |
|---|---|
| OpenTelemetry | Logs, metrics and traces, including Osfx’s and Wolverine’s; exported when Aspire sets the endpoint |
| Health | `/health` and `/alive`, Development only |
| HTTP clients | Service discovery and the standard resilience handler, **without retries for POST, PUT, PATCH and DELETE** |
| Kestrel | No `Server` header; slow request headers time out after 10s |

## What Osfx emits

Osfx adds these signals to your telemetry:

| Signal | Content |
|---|---|
| Span tag `osfx.endpoint` | Endpoint class name on every request span |
| Span event `osfx.validation.failed` | Failing field names (never values) |
| Counter `osfx.validation.failures` | Per endpoint |
| Span `osfx.job <Name>`, counter `osfx.job.failures` | Per job run |

Filter traces and logs in the dashboard by `osfx.endpoint` to see one feature.

## Agents

Run `aspire agent init` in the AppHost folder so coding agents can read resources, logs and traces through Aspire’s Model Context Protocol (MCP) server. Agents use `osfx map` for structure, `osfx check` for build and tests, and Aspire MCP for runtime.
