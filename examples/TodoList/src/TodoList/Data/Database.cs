using Microsoft.EntityFrameworkCore;
using Microsoft.EntityFrameworkCore.Design;

namespace TodoList.Data;

public static class Database
{
    /// <summary>Aspire passes this connection string name via WithReference(db) in the AppHost.</summary>
    public const string ConnectionName = "todolistdb";

    /// <summary>
    /// Under Aspire: Postgres, with pooling, retries, a health check and tracing.
    /// Otherwise: SQLite, used by the tests and by a plain `dotnet run`.
    /// </summary>
    public static WebApplicationBuilder AddAppDb(this WebApplicationBuilder builder)
    {
        // Timestamps (ITimestamped) and soft delete (ISoftDeletable).
        builder.Services.ConfigureDbContext<AppDb>(options => options.UseOsfxEntities());

        if (!string.IsNullOrEmpty(builder.Configuration.GetConnectionString(ConnectionName)))
        {
            builder.AddNpgsqlDbContext<AppDb>(ConnectionName);
        }
        else
        {
            var sqlite = builder.Configuration.GetConnectionString("Default") ?? "Data Source=todolist.db";
            builder.Services.AddDbContext<AppDb>(options => options.UseSqlite(sqlite));
        }
        return builder;
    }

    /// <summary>SQLite only. The Postgres schema comes from EF migrations.</summary>
    public static WebApplication EnsureLocalDatabase(this WebApplication app)
    {
        using var scope = app.Services.CreateScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDb>();
        if (db.Database.IsSqlite())
            db.Database.EnsureCreated();
        return app;
    }
}

/// <summary>Lets `dotnet ef` build the Postgres model without running the app.</summary>
public sealed class AppDbDesignTimeFactory : IDesignTimeDbContextFactory<AppDb>
{
    public AppDb CreateDbContext(string[] args) =>
        new(new DbContextOptionsBuilder<AppDb>()
            .UseNpgsql(Environment.GetEnvironmentVariable($"ConnectionStrings__{Database.ConnectionName}")
                ?? "Host=localhost;Database=todolistdb")
            .Options);
}
