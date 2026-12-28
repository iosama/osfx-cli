# Third-party notices

Osfx depends on the packages below. Each is used under its own license; the version is the one Osfx pins (`Directory.Packages.props`). Generated from the packages' metadata.

| Package | Version | License |
|---|---|---|
| Aspire.Hosting | 17.0.2 | MIT |
| Aspire.Hosting.AppHost | 17.0.2 | MIT |
| Aspire.Hosting.Dotnet | 17.0.2 | MIT |
| Aspire.Hosting.EntityFrameworkCore | 17.0.2-preview.1.26615.6 | MIT |
| Aspire.Hosting.Foundry | 17.0.2-preview.1.26615.6 | MIT |
| Aspire.Hosting.JavaScript | 17.0.2 | MIT |
| Aspire.Hosting.Keycloak | 17.0.2-preview.1.26615.6 | MIT |
| Aspire.Hosting.PostgreSQL | 17.0.2 | MIT |
| Aspire.Hosting.Qdrant | 17.0.2 | MIT |
| Aspire.Hosting.Testing | 17.0.2 | MIT |
| Aspire.Hosting.Valkey | 17.0.2 | MIT |
| Aspire.Hosting.Yarp | 17.0.2 | MIT |
| Aspire.Npgsql.EntityFrameworkCore.PostgreSQL | 17.0.2 | MIT |
| Aspire.StackExchange.Redis.DistributedCaching | 17.0.2 | MIT |
| AWSSDK.S3 | 4.1.100.2 | Apache-2.0 |
| Azure.Identity | 1.21.0 | MIT |
| Bogus | 35.6.5 | MIT |
| BouncyCastle.Cryptography | 2.7.0 | MIT |
| Cronos | 0.13.0 | MIT |
| FastIDs.TypeId | 1.3.1 | Apache-2.0 |
| FastIDs.TypeId.Serialization.SystemTextJson | 1.1.1 | Apache-2.0 |
| MailKit | 5.2.1 | MIT |
| Microsoft.Agents.AI | 1.29.0 | MIT |
| Microsoft.Agents.AI.Hosting | 1.29.0-preview.261207.1 | MIT |
| Microsoft.Agents.AI.Hosting.AGUI.AspNetCore | 1.29.0-preview.261207.1 | MIT |
| Microsoft.AspNetCore.Authentication.JwtBearer | 11.0.1 | MIT |
| Microsoft.AspNetCore.Authentication.OpenIdConnect | 11.0.1 | MIT |
| Microsoft.AspNetCore.Identity.EntityFrameworkCore | 11.0.1 | MIT |
| Microsoft.AspNetCore.Mvc.Testing | 11.0.1 | MIT |
| Microsoft.AspNetCore.OpenApi | 11.0.1 | MIT |
| Microsoft.Bcl.Cryptography | 11.0.1 | MIT |
| Microsoft.CodeAnalysis | 5.12.0 | MIT |
| Microsoft.CodeAnalysis.CSharp | 5.12.0 | MIT |
| Microsoft.CodeAnalysis.CSharp.Scripting | 5.12.0 | MIT |
| Microsoft.CodeAnalysis.PublicApiAnalyzers | 5.6.0 | MIT |
| Microsoft.CodeAnalysis.Scripting | 5.12.0 | MIT |
| Microsoft.CodeAnalysis.Workspaces.MSBuild | 5.12.0 | MIT |
| Microsoft.EntityFrameworkCore | 11.0.1 | MIT |
| Microsoft.EntityFrameworkCore.Design | 11.0.1 | MIT |
| Microsoft.EntityFrameworkCore.Relational | 11.0.1 | MIT |
| Microsoft.EntityFrameworkCore.Sqlite | 11.0.1 | MIT |
| Microsoft.Extensions.Caching.Hybrid | 11.1.0 | MIT |
| Microsoft.Extensions.Http.Resilience | 11.1.0 | MIT |
| Microsoft.Extensions.ServiceDiscovery | 11.1.0 | MIT |
| Microsoft.Kiota.Bundle | 2.2.0 | MIT |
| ModelContextProtocol.AspNetCore | 2.5.0 | Apache-2.0 |
| ModelContextProtocol.Core | 2.5.0 | Apache-2.0 |
| Microsoft.Extensions.AI | 11.1.0 | MIT |
| Microsoft.Extensions.AI.OpenAI | 11.1.0 | MIT |
| Microsoft.NET.Test.Sdk | 18.13.0 | MIT |
| Nerdbank.GitVersioning | 3.10.94 | MIT |
| Npgsql.EntityFrameworkCore.PostgreSQL | 11.0.0 | PostgreSQL |
| OpenTelemetry.Exporter.OpenTelemetryProtocol | 1.22.0 | Apache-2.0 |
| OpenTelemetry.Extensions.Hosting | 1.22.0 | Apache-2.0 |
| OpenTelemetry.Instrumentation.AspNetCore | 1.22.0 | Apache-2.0 |
| OpenTelemetry.Instrumentation.Http | 1.22.0 | Apache-2.0 |
| OpenTelemetry.Instrumentation.Runtime | 1.22.0 | Apache-2.0 |
| Qdrant.Client | 1.21.0 | Apache-2.0 |
| Scalar.Aspire | 1.7.0 | MIT |
| Spectre.Console | 0.57.2 | MIT |
| Spectre.Console.Testing | 0.57.2 | MIT |
| StackExchange.Redis | 3.6.0 | MIT |
| System.CommandLine | 3.0.1 | MIT |
| WolverineFx | 7.4.3 | MIT |
| WolverineFx.EntityFrameworkCore | 7.4.3 | MIT |
| WolverineFx.Postgresql | 7.4.3 | MIT |
| WolverineFx.RuntimeCompilation | 7.4.3 | MIT |
| WolverineFx.Sqlite | 7.4.3 | MIT |
| xunit.runner.visualstudio | 4.0.2 | Apache-2.0 |
| xunit.v3.mtp-off | 4.0.4 | Apache-2.0 |

Containers that Osfx's development defaults start (SeaweedFS, Mailpit, Valkey, Postgres, pgAdmin) are separate programs under their own licenses; Osfx doesn't redistribute them.

## Contributor agent skills (this repository only)

`.agents/skills/` vendors a small set of [dotnet/skills](https://github.com/dotnet/skills) (`33c0c744b09ba5c8c0f73b0ec12cbedbc8806412`) and [microsoft/aspire-skills](https://github.com/microsoft/aspire-skills) (`e529b608336cd41c1b1262aa76d00d9e4ef1bff8`) for agents working in this private repo. They are not shipped to apps, NuGet packages, templates or `iosama/osfx-cli`. See `.agents/skills/SOURCE.md`, `LICENSE.dotnet` and `LICENSE.aspire`. Both upstreams are MIT.

## Code Osfx copies into your app

`osfx new --frontend react` and `osfx add web` write [shadcn/ui](https://github.com/shadcn-ui/ui) components into `web/src/components/ui`. They are under this license:

```
MIT License

Copyright (c) 2023 shadcn

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
