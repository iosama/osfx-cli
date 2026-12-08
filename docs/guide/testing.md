# Testing

Two kinds of tests per service:

| Kind | What | Speed |
|---|---|---|
| Domain | Aggregate methods with a hand-moved `TimeProvider` | Instant |
| Endpoint | Real HTTP pipeline via `OsfxTestApp`, fakes for external systems | Fast, no Docker |

Tests use xUnit v3 and plain HTTP in memory; no certificate is involved.

An Aspire end-to-end test with real Postgres (`Aspire.Hosting.Testing`) is optional, tagged `Category=Aspire`.

## TestApp

```csharp
public sealed class TestApp : OsfxTestApp<Program>
{
    public FakeLedger Ledger { get; } = new();

    protected override void ConfigureSettings(IDictionary<string, string?> settings) =>
        settings["ConnectionStrings:holds-sqlite"] = "...";        // in-memory SQLite

    protected override void ConfigureServices(IServiceCollection services)
    {
        services.RemoveAll<ILedger>();
        services.AddSingleton<ILedger>(Ledger);
    }
}
```

`OsfxTestApp<TProgram>` gives you:

| Member | Use |
|---|---|
| `ClientAs(("azp", "shop"), ("scope", "holds"))` | A client authenticated with exactly these claims |
| `CreateClient()` | An anonymous client that keeps cookies, so it can register or log in for real |
| `Clock` | The app's `TimeProvider`; call `Clock.Advance(...)` |
| `RunJob<TJob>()` | One pass of a job; for a tenant job, `RunJob<TenantJobRunner<TJob>>()` |

It also sets the environment to `Testing`, turns jobs off, and checks that every registered service can be constructed, so a registration that would stop the app at startup fails the tests.

## Signing in

`ClientAs` is the everyday way: any claims, no passwords.

```csharp
var alice = app.ClientAs((ClaimTypes.NameIdentifier, "alice"));
var editor = app.ClientAs((ClaimTypes.NameIdentifier, "bo"), (ClaimTypes.Role, "editor"));
```

To test the sign-in itself, use the app's endpoints with `CreateClient()`:

```csharp
var client = app.CreateClient();
await client.PostAsJsonAsync(OsfxIdentityRoutes.Register, new { email = "ana@example.com", password = "a long enough password" });
await client.GetAsync(Routes.ListNotes());   // signed in by cookie
```

To read a password reset code, replace the mail sender in `ConfigureServices` with one that records it.

## A test

```csharp
public class CaptureHoldTests(TestApp app) : IClassFixture<TestApp>
{
    [Fact]
    public async Task Repeating_a_capture_moves_money_once()
    {
        var shop = app.Merchant();
        var hold = await (await shop.Place(Ref(), app.FundedUser(), 100)).Hold();

        await shop.Capture(hold.Id, "c1", 40);
        var replay = await shop.Capture(hold.Id, "c1", 40);

        Assert.Equal(HttpStatusCode.OK, replay.StatusCode);
        Assert.Single(app.Ledger.Moves, m => m.Destination.StartsWith("merchants:"));
    }
}
```

## Guidelines

- Give every test its own ids and references; tests in one fixture share the app.
- Assert the status, the error `code` and the side effects that matter (saved state, ledger moves).
- Call endpoints through `Routes.*`.
- Fakes should behave like the real system where it matters (insufficient funds, idempotency), not just return success.

## Fake data and seeders

A factory makes fake objects with [Bogus](https://github.com/bchavez/Bogus). `osfx make:factory Post` writes `Data/Factories/PostFactory.cs` with a rule per property:

```csharp
db.AddRange(PostFactory.New().Generate(10));
var mine = PostFactory.New().RuleFor(p => p.OwnerId, userId).UseSeed(1).Generate();   // override; same values every run
```

A seeder fills an app you are trying out. `osfx make:seeder DemoData`, then in `Program.cs`:

```csharp
builder.AddOsfxSeeder<DemoData>();
```

It runs after the app starts, **in Development only** (`Osfx:Seeding:Enabled=false` turns it off). It runs at every start, so return early when the data is there. A seeder might add an account and some posts. Elsewhere, including the fast tests, nothing is registered. An AppHost test runs in Development and has no tables when the app starts (Aspire's migration resource doesn't run under `dotnet test`), so set `Osfx__Seeding__Enabled` to `false` on the app there.
