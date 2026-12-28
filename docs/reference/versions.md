# Versions

<!-- description: The .NET release Osfx supports and the versions of its main packages and containers. -->

Osfx needs the .NET 11 SDK. This page states the support policy and the versions of the main components Osfx is built on.

## Support policy

Osfx is built and tested on .NET 11, the current release. When a new .NET release ships, Osfx moves to it once it passes the tests, and the [changelog](../changelog.md) says so. Osfx makes no promise about releases that don’t exist yet.

See Microsoft’s [.NET support policy](https://dotnet.microsoft.com/platform/support/policy/dotnet-core) for how long each release is supported.

## Component versions

These are the versions Osfx pins:

| Component | Version | Note |
|---|---|---|
| .NET / C# | 11 (SDK 11.0.101) / 15 | The current release, and what Osfx is built and tested on |
| Aspire | 17.0.2 | |
| Aspire EF Core and Keycloak hosting | 17.0.2-preview.1.26615.6 | Previews only; change `AspireEfPreviewVersion` when stable ships |
| FastIDs.TypeId | 1.3.1 (JSON 1.1.1) | Apache-2.0. Built for .NET 8; these two work on 11. Its EF package (1.0.0) does not, so `Osfx.Data` maps `TypeId` itself |
| Kiota (tool 1.40.0, bundle 2.2.0) | | Only the generated-client test |
| Aspire Valkey hosting and Redis client | 17.0.2 | |
| StackExchange.Redis | 3.6.0 | Broadcasting’s pub/sub |
| HybridCache | 11.1.0 | |
| AWSSDK.S3 | 4.1.100.2 | Apache-2.0 |
| SeaweedFS (container) | 4.56 | The S3 server for local development and tests |
| MailKit | 5.2.1 | MIT |
| Mailpit (container) | v1.34.1 | The mail server for local development and tests |
| Cronos | 0.13.0 | MIT |
| Bogus | 35.6.5 | Factories (MIT). Added to an app by `osfx make:factory` |
| Scalar.Aspire | 1.7.0 | The API reference in the AppHost |
| ASP.NET Core, Identity | 11.0.1 | |
| EF Core | 11.0.1 | |
| Npgsql EF Core provider | 11.0.0 | Npgsql pinned to the EF Core major |
| ModelContextProtocol.AspNetCore | 2.5.0 | [MCP](../guide/mcp.md) |
| Microsoft Agent Framework | 1.29.0 (hosting 1.29.0-preview.261207.1) | [In-app agents](agents.md). Its ASP.NET Core hosting ships only as previews |
| Qdrant.Client | 1.21.0 | [Search](../guide/search.md) |
| OpenTelemetry | 1.22.0 | |
| Roslyn | 5.12.0 | One version for analyzers, CLI, EF tools and Wolverine; no newer than the SDK’s compiler |
| System.CommandLine | 3.0.1 | Parses `osfx` commands |
| Spectre.Console | 0.57.2 | Draws its menus and spinners |
| Wolverine | 7.4.3 | MIT. Ships a `net11.0` build |
| xUnit | 4.0.4 (`xunit.v3.mtp-off`) | The build that runs under `dotnet test` as before. Moving to Microsoft Testing Platform would change `--filter` syntax |

Last checked against NuGet: 2026-12-28.
