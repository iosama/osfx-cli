# Testing

<!-- description: Test endpoints over real HTTP in memory: sign in as any user, control the clock, run jobs. No Docker needed. -->

Test an endpoint through the real HTTP pipeline, in memory. No Docker, no certificate.

**You need** an app made by `osfx new Shop`. It already has a test project, `tests/Shop.Tests`, that uses xUnit v3 and the `Osfx.Testing` package.

| Kind of test | What | Speed |
|---|---|---|
| Endpoint | The whole app via `OsfxTestApp`, fakes for external systems | Fast |
| Domain | Aggregate methods with a hand-moved `TimeProvider` | Instant |

An Aspire end-to-end test with real Postgres (`Aspire.Hosting.Testing`) is optional, tagged `Category=Aspire`.

## Write a test

Each test calls your app over HTTP with its own database.

1. Look at `tests/Shop.Tests/TestApp.cs`. It gives each test class its own SQLite file:

   ```csharp
   using Microsoft.Data.Sqlite;
   using Osfx.Testing;

   namespace Shop.Tests;

   /// <summary>The whole app in memory with a private SQLite file per fixture. No server needed.</summary>
   public sealed class TestApp : OsfxTestApp<Program>
   {
       private readonly string _database = Path.Combine(Path.GetTempPath(), $"shop-tests-{Guid.NewGuid():N}.db");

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
   ```

2. Write the test, for example in `tests/Shop.Tests/Features/Notes/NotesTests.cs`:

   ```csharp
   using System.Net;
   using System.Net.Http.Json;
   using System.Security.Claims;

   namespace Shop.Tests.Features.Notes;

   public class NotesTests(TestApp app) : IClassFixture<TestApp>
   {
       private sealed record Note(Guid Id, string Title);

       // A signed-in caller without registering: test auth, no passwords.
       private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

       [Fact]
       public async Task A_note_is_visible_to_its_owner_only()
       {
           var created = await As("alice").PostAsJsonAsync(Routes.CreateNote(), new { title = "First" });
           Assert.Equal(HttpStatusCode.Created, created.StatusCode);
           var note = await created.Content.ReadFromJsonAsync<Note>();

           Assert.Equal("First", (await As("alice").GetFromJsonAsync<Note>(Routes.ShowNote(note!.Id)))?.Title);
           Assert.Equal(HttpStatusCode.NotFound, (await As("bob").GetAsync(Routes.ShowNote(note.Id))).StatusCode);
       }

       [Fact]
       public async Task A_note_without_a_title_is_rejected()
       {
           var response = await As("alice").PostAsJsonAsync(Routes.CreateNote(), new { title = "" });

           Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
           Assert.Contains("\"title\"", await response.Content.ReadAsStringAsync());
       }
   }
   ```

   `Xunit` and `Osfx` are global usings in the test project.

3. Run it:

   ```bash
   dotnet test
   osfx check      # build, analyzers and tests; prints only failures
   ```

## Common errors

These failures come up when you start testing.

| Symptom | Fix |
|---|---|
| “Write this test.” | A test from `osfx make:feature` you have not written yet |
| Rows sort in a random order | The clock stands still, so they have the same `CreatedAt`. Call `app.Clock.Advance(TimeSpan.FromSeconds(1))` between them |
| `401` for `ClientAs` | Claims don’t match what the endpoint needs; start with `ClaimTypes.NameIdentifier` |
| `Routes` is not found in a new test project | Add `<InternalsVisibleTo Include="Shop.Tests" />` to the app’s `.csproj` (a new app has it) |

## What `OsfxTestApp<TProgram>` gives you

The base class has these members.

| Member | Use |
|---|---|
| `ClientAs(("azp", "shop"), ("scope", "holds"))` | A client authenticated with exactly these claims |
| `CreateClient()` | An anonymous client that keeps cookies, so it can register or log in for real |
| `Clock` | The app’s `TimeProvider`. Starts at 2026-01-01 09:00 UTC and moves only by `Advance(...)` or `Set(...)`. It doesn’t fire timers |
| `RunJob<TJob>()` | One pass of a job; for a tenant job, `RunJob<TenantJobRunner<TJob>>()` |
| `CallTool(name, arguments, tenant, claims)` | Call a [`[Tool]`](tools.md) as an agent would; `tenant` is `null` without tenancy |
| `ConfigureSettings`, `ConfigureServices` | Override to set configuration or replace services |

It also:

- sets the environment to `Testing`;
- turns recurring jobs and rate limits off;
- checks that every registered service can be constructed, so a registration that would stop the app at startup fails the tests;
- adds the test sign-in. Requests without its header use the app’s own.

For [live events](broadcasting.md), `client.OpenEventsAsync<T>(url)` reads a stream; `NextAsync` gives up after 10 seconds. For messages, see [Messaging](messaging.md#test). For mail, see [Mail](mail.md#tests).

## Replace settings and services

Replace [file storage](files.md) with the in-process test store, in `TestApp`:

```csharp
protected override void ConfigureSettings(IDictionary<string, string?> settings)
{
    settings["ConnectionStrings:Default"] = $"Data Source={_database}";
    settings[$"ConnectionStrings:{OsfxFiles.ConnectionName}"] = MemoryFileStore.PlaceholderConnection;
}

protected override void ConfigureServices(IServiceCollection services) => MemoryFileStore.Replace(services);
```

To fake another external system, override `ConfigureServices`, remove the real registration (`services.RemoveAll<T>()`) and add yours. Make fakes behave like the real system where it matters, such as failures and idempotency. Don’t only return success.

## Signing in

`ClientAs` is the everyday way: any claims, no passwords.

```csharp
var alice = app.ClientAs((ClaimTypes.NameIdentifier, "alice"));
var editor = app.ClientAs((ClaimTypes.NameIdentifier, "bo"), (ClaimTypes.Role, "editor"));
```

To test the sign-in itself, use the app’s endpoints with `CreateClient()`:

```csharp
var account = new { email = "ana@example.com", password = "a long enough password" };
(await app.CreateClient().PostAsJsonAsync(OsfxIdentityRoutes.Register, account)).EnsureSuccessStatusCode();

// A new client has no cookie until it logs in.
var client = app.CreateClient();
(await client.PostAsJsonAsync(OsfxIdentityRoutes.Login, account)).EnsureSuccessStatusCode();
```

## Guidelines

Follow these to keep tests reliable.

- Give every test its own ids and users; tests in one fixture share the app and its database.
- Assert the status, the error `code` and the side effects that matter (saved state, calls to fakes).
- Call endpoints through `Routes.*`.
- Always test that a second user gets `404`.

## Fake data and seeders

A factory makes fake objects with [Bogus](https://github.com/bchavez/Bogus). `osfx make:factory Note --project src/Shop` writes `Data/Factories/NoteFactory.cs` with a rule per property. The class must already exist; a new app has `Note`:

```csharp
db.AddRange(NoteFactory.New().Generate(10));
var mine = NoteFactory.New().RuleFor(n => n.OwnerId, userId).UseSeed(1).Generate();   // override; same values every run
```

A seeder fills an app you are trying out. `osfx make:seeder DemoData`, then in `Program.cs`:

```csharp
builder.AddOsfxSeeder<DemoData>();
```

It runs after the app starts, **in Development only** (`Osfx:Seeding:Enabled=false` turns it off). It runs at every start, so return early when the data is there. A seeder might add an account and posts. Elsewhere, including the fast tests, nothing is registered.

An AppHost test runs in Development and has no tables when the app starts (Aspire’s migration resource doesn’t run under `dotnet test`), so set `Osfx__Seeding__Enabled` to `false` on the app there.

## Next

[Build a whole resource](../getting-started.md#build-a-whole-resource) · [Authorization](authorization.md)
