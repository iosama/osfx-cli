using Microsoft.Data.Sqlite;
using Osfx.Testing;

namespace TodoList.Tests;

/// <summary>The whole app in memory with a private SQLite file per fixture. No server needed.</summary>
public sealed class TestApp : OsfxTestApp<Program>
{
    private readonly string _database = Path.Combine(Path.GetTempPath(), $"todolist-tests-{Guid.NewGuid():N}.db");

    protected override void ConfigureSettings(IDictionary<string, string?> settings) =>
        settings["ConnectionStrings:Default"] = $"Data Source={_database}";

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        if (!disposing)
            return;
        SqliteConnection.ClearAllPools();
        File.Delete(_database);
    }
}
