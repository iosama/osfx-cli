# Messaging and the outbox

For work that must happen after a request, and must not be lost: mail, calls to other systems, slow processing. Built on [Wolverine](https://wolverinefx.net/). It is **not** a mediator: endpoints still call the domain directly.

## Add it to an app

In an app made with `osfx new`:

```bash
osfx add messaging       # or: osfx new Shop --with messaging
```

It adds the package, `builder.AddOsfxMessaging<AppDb>(Database.ConnectionName);` to `Program.cs` and `model.MapOsfxMessaging();` to the `DbContext`. The store is Postgres when the AppHost provides the database connection, and a SQLite file otherwise (`ConnectionStrings:Default`, or `<app>.db`), the same choice the database makes. There is no migration, and no AppHost change.

By hand, add `<PackageReference Include="Osfx.Messaging" />` and its version to `Directory.Packages.props`.

Choose the message store where the app configures its database:

```csharp
builder.AddOsfxMessaging<AppDb>(m => m.PersistMessagesWithPostgresql(connectionString, OsfxMessaging.Schema));
// or, without Postgres (file database only, not in-memory):
builder.AddOsfxMessaging<AppDb>(m => m.PersistMessagesWithSqlite(connectionString));
```

and map the outbox tables in the `DbContext`:

```csharp
protected override void OnModelCreating(ModelBuilder model)
{
    base.OnModelCreating(model);   // needed with IdentityDbContext
    model.MapOsfxMessaging();
}
```

The app refuses to start without that mapping. No AppHost change is needed: messages live in the app's own database.

## Publish

Take `IDbContextOutbox<AppDb>` instead of `AppDb`:

```csharp
public static async Task<...> Handle(Input input, IDbContextOutbox<AppDb> outbox, CancellationToken ct)
{
    outbox.DbContext.Users.Add(user);
    await outbox.PublishAsync(new UserRegistered(email));
    await outbox.SaveChangesAndFlushMessagesAsync(ct);   // data and message, one transaction
```

- If the save fails, nothing is sent.
- **Ids are known before the save**, because [the class assigns them](domain-and-data.md#ids), so they can go straight into the message.
- Forgetting to flush is a build error (OSFX014).

## Handle

`osfx make:handler Users/WelcomeUser --message UserRegistered`

```csharp
public sealed record UserRegistered(string Email);

[WolverineHandler]
public static class WelcomeUser
{
    public static async Task Handle(UserRegistered message, AppDb db, CancellationToken ct) { ... }
}
```

- Several handlers for one message each succeed, fail and retry on their own.
- **Delivery is at least once.** A handler must be safe to repeat; give external calls an idempotency key.
- DbContext changes, and messages the handler publishes, are saved in one `SaveChanges` after it returns. `ExecuteUpdate`, `ExecuteDelete` and raw SQL run immediately, outside that save.
- Return `Task`. Wolverine treats a return value as a new message; a returned union would be dropped (OSFX015).
- Failures retry after 0.1s, 0.5s and 2s, then after 30s and 5 min, then go to `wolverine.wolverine_dead_letters`. Add your own rules in the `AddOsfxMessaging` callback; they take precedence.

### Calling another service

A handler is the place to call someone else's API. There is nothing to turn off first:

- No database transaction is open while the handler runs, so a slow answer holds no locks. Its changes are saved after it returns.
- If the call succeeds and the save then fails, the message is handled again and the call repeats. Send an idempotency key made from the message.
- HTTP clients don't retry a `POST`, `PUT`, `PATCH` or `DELETE` by themselves ([service defaults](aspire.md)). To try again later, let the exception out; to choose how much later, add a rule:

```csharp
using Wolverine.ErrorHandling;

builder.AddOsfxMessaging<AppDb>(Database.ConnectionName, m =>
    m.Policies.OnException<HttpRequestException>().ScheduleRetry(TimeSpan.FromMinutes(1), TimeSpan.FromMinutes(10)));
```

With [tenancy](tenancy.md), the handler runs for the tenant the message was published for.

## Dead letters

A message that used every retry waits in the dead-letter table. Look at it, and when the cause is fixed put it back, or throw it away, with `IDeadLetterAdmin` (registered for you):

```csharp
await admin.SummaryAsync();                  // how many, by message type and exception
await admin.ListAsync("Poisoned", take: 20);  // newest first, with the exception message
await admin.ReplayAsync([id]);                // handled again, with fresh retries
await admin.DiscardAsync([id]);               // gone for good
```

To get at them over HTTP, map the operator endpoints behind a policy only you pass. There is no default policy, because they show failures and can delete messages:

```csharp
builder.Services.AddAuthorizationBuilder().AddPolicy("operator", p => p.RequireRole("operator"));
app.MapOsfxDeadLetters("operator");           // GET /admin/dead-letters, /summary; POST /replay, /discard (a JSON array of ids)
```

## Test

```csharp
var session = await app.Services.WaitForMessages(() => client.PostAsJsonAsync(OsfxIdentityRoutes.Register, input));
session.Executed.SingleMessage<UserRegistered>();
```

Handlers really run. Without Docker the store is a SQLite **file**, so the test app needs a temporary file instead of an in-memory database. The environment must be `Testing` (`OsfxTestApp` sets it).

See [workflows](workflows.md) for processes that wait for messages and time.

## What to know before production

- Wolverine creates and updates its own tables at startup, outside EF migrations. The database user needs that right.
- Handler code is compiled at runtime on first use. Pre-generating it is not set up in Osfx yet.
- Queues are local to the app (no broker). Several instances share them through the database.
- Wolverine publishes no `net11.0` build; Osfx runs its `net10.0` build, pins Roslyn so `dotnet ef` keeps working, and covers it with tests on SQLite and Postgres.
