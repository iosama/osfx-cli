#:package Aspire.Hosting.AppHost
#:package Aspire.Hosting.Dotnet
#:package Aspire.Hosting.PostgreSQL
#:package Aspire.Hosting.EntityFrameworkCore
#:package Scalar.Aspire
#:property UserSecretsId=todolist-apphost
#:property PublishAot=false

using Aspire.Hosting;
using Scalar.Aspire;

var builder = DistributedApplication.CreateBuilder(args);

// Postgres in a container, data kept in a volume between runs, with pgAdmin to look inside.
var postgres = builder.AddPostgres("postgres").WithDataVolume().WithPgAdmin();
var db = postgres.AddDatabase("todolistdb"); // matches Database.ConnectionName

var api = builder.AddDotnetProject("api", "src/TodoList/TodoList.csproj")
    .WithReference(db)
    .WaitFor(db)
    .WithHttpHealthCheck("/health")
    .WithExternalHttpEndpoints();

// A browsable API reference with a "try it" client, next to the dashboard. Local runs only.
if (builder.ExecutionContext.IsRunMode)
{
    var scalar = builder.AddScalarApiReference(options => options
            .PreferHttpsEndpoint()
            .AllowSelfSignedCertificates() // the local development certificate
            .DisableDefaultFonts()
            .DisableTelemetry())
        .WithApiReference(api);

    // People type passwords into it, so serve it with the development certificate too.
#pragma warning disable ASPIRECERTIFICATES001 // Aspire's certificate API is still marked experimental
    scalar.WithHttpsCertificateConfiguration(context =>
        {
            context.EnvironmentVariables["Kestrel__Certificates__Default__Path"] = context.CertificatePath;
            context.EnvironmentVariables["Kestrel__Certificates__Default__KeyPath"] = context.KeyPath;
            return Task.CompletedTask;
        })
        .SubscribeHttpsEndpointsUpdate(_ => scalar
            .WithEndpoint("http", endpoint => endpoint.UriScheme = "https")
            .WithEnvironment("ASPNETCORE_HTTPS_PORTS", "8080")
            .WithEnvironment("ASPNETCORE_HTTP_PORTS", ""));
#pragma warning restore ASPIRECERTIFICATES001
}

// EF Core migrations as their own resource: applied once, before the API starts.
var migrations = api.AddEFMigrations("migrations")
    .WithReference(db)
    .WaitFor(db)
    .RunDatabaseUpdateOnStart()
    .PublishAsMigrationBundle(publishContainer: true);

api.WaitForCompletion(migrations);

builder.Build().Run();
