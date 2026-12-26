# Messaging and the outbox

<!-- description: Do work after a request without losing it: a transactional outbox on Wolverine, handlers, retries, dead letters and tests. -->

Do work after a request, and don’t lose it: mail, calls to other systems, slow processing. Messaging is built on [Wolverine](https://wolverinefx.net/). It’s **not** a mediator: endpoints still call the domain directly.

**You need:** an app from `osfx new Shop`.

## Add it to an app

One command adds messaging to an existing app or a new one:

```bash
osfx add messaging       # or: osfx new Shop --with messaging
```

It adds the `Osfx.Messaging` and `Osfx.Workflows` packages, this line in `Program.cs`, and `model.MapOsfxMessaging();` to the `DbContext`:

```csharp
builder.AddOsfxMessaging<AppDb>(Database.ConnectionName);
```

The message store is Postgres when the AppHost provides the database connection, and a SQLite file otherwise. Your database makes the same choice. You don’t need a migration or an AppHost change.

## 1. Give the handler something to do

This example marks a note as announced, after the request. Add this property to `Note` in `Data/Note.cs`:

```csharp
public DateTime? AnnouncedAt { get; set; }
```

Create a migration for the new column:

```bash
osfx make:migration NoteAnnouncedAt
```

`dotnet run` uses SQLite, which doesn’t apply migrations. Stop the app and delete the database (all local data is lost):

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
```

## 2. Handle

A handler does the work when a message arrives. Generate one:

```bash
osfx make:handler Notes/AnnounceNote --message NoteCreated
```

The command writes the handler and a failing test. Replace `src/Shop/Features/Notes/AnnounceNote.cs` with:

```csharp
using Microsoft.EntityFrameworkCore;
using Shop.Data;
using Wolverine.Attributes;

namespace Shop.Features.Notes;

public sealed record NoteCreated(Guid NoteId);

// Runs at least once, so it must be safe to repeat. DbContext changes are saved when it returns.
[WolverineHandler]
public static class AnnounceNote
{
    public static async Task Handle(NoteCreated message, AppDb db, TimeProvider clock, CancellationToken ct)
    {
        var note = await db.Notes.SingleOrDefaultAsync(n => n.Id == message.NoteId, ct);
        if (note is not { AnnouncedAt: null })
            return;

        note.AnnouncedAt = clock.GetUtcNow().UtcDateTime;
    }
}
```

## 3. Publish

Publish through the outbox so the data and the message save together. In `CreateNote.cs`, take `IDbContextOutbox<AppDb>` instead of `AppDb`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;
using Wolverine.EntityFrameworkCore;

namespace Shop.Features.Notes;

[Endpoint("POST", "/notes")]
[Access(Access.Authenticated)]
public static class CreateNote
{
    public sealed record Input([Required, StringLength(200)] string Title);

    public static async Task<Created<ShowNote.Response>> Handle(
        Input input, IDbContextOutbox<AppDb> outbox, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    {
        var note = new Note { OwnerId = user.UserId(), Title = input.Title.Trim(), CreatedAt = clock.GetUtcNow().UtcDateTime };
        outbox.DbContext.Notes.Add(note);
        await outbox.PublishAsync(new NoteCreated(note.Id));
        await outbox.SaveChangesAndFlushMessagesAsync(ct);   // data and message, one transaction

        return TypedResults.Created(Routes.ShowNote(note.Id), new ShowNote.Response(note.Id, note.Title, note.CreatedAt));
    }
}
```

Publishing through the outbox follows these rules:

- If the save fails, nothing is sent.
- You know ids before the save, because [the class assigns them](domain-and-data.md#ids), so they can go into the message.
- Forgetting to flush is a build error (OSFX014).

## Test

The test creates a note, waits for the handler and checks the result. Replace `tests/Shop.Tests/Features/Notes/AnnounceNoteTests.cs` with:

```csharp
using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Shop.Data;
using Shop.Features.Notes;

namespace Shop.Tests.Features.Notes;

public class AnnounceNoteTests(TestApp app) : IClassFixture<TestApp>
{
    [Fact]
    public async Task A_new_note_is_announced_after_the_request()
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));

        var session = await app.Services.WaitForMessages(() => client.PostAsJsonAsync(Routes.CreateNote(), new { title = "Hi" }));

        var id = session.Executed.SingleMessage<NoteCreated>().NoteId;
        await using var scope = app.Services.CreateAsyncScope();
        var db = scope.ServiceProvider.GetRequiredService<AppDb>();
        Assert.NotNull((await db.Notes.SingleAsync(n => n.Id == id)).AnnouncedAt);
    }
}
```

Run the checks:

```bash
osfx check
```

Handlers run in tests. `WaitForMessages` waits for them and throws if one failed. The message store needs a SQLite **file**, not an in-memory database. The app’s `TestApp` already uses a file.

If two handlers take the same message, it executes twice and `SingleMessage` fails. Use `session.Executed.MessagesOf<NoteCreated>().Distinct().Single()`.

## Handler rules

Write every handler with these rules in mind:

- Several handlers for one message each succeed, fail and retry on their own.
- **Delivery is at least once.** A handler must be safe to repeat; give external calls an idempotency key.
- Osfx saves DbContext changes, and messages the handler publishes, in one `SaveChanges` after it returns. `ExecuteUpdate`, `ExecuteDelete` and raw SQL run immediately, outside that save.
- Return `Task`. Wolverine treats a return value as a new message, and would drop a returned union (OSFX015).
- Failures retry after 0.1s, 0.5s and 2s, then after 30s and 5 min. After that, the message goes to the dead-letter table (`wolverine.wolverine_dead_letters` on Postgres).
- With [tenancy](tenancy.md), the handler runs for the tenant the message was published for.

## Calling another service

A handler is the place to call someone else’s API.

- No database transaction is open while the handler runs, so a slow answer holds no locks. Osfx saves the handler’s changes after it returns.
- If the call succeeds and the save then fails, Wolverine handles the message again and the call repeats. Send an idempotency key made from the message.
- HTTP clients don’t retry a `POST`, `PUT`, `PATCH` or `DELETE` by themselves ([service defaults](aspire.md)). To try again later, let the exception out.

To choose how much later, add a rule. It takes precedence over the defaults. In `Program.cs`, add it with `using Wolverine.ErrorHandling;`:

```csharp
builder.AddOsfxMessaging<AppDb>(Database.ConnectionName, m =>
    m.Policies.OnException<HttpRequestException>().ScheduleRetry(TimeSpan.FromMinutes(1), TimeSpan.FromMinutes(10)));
```

## SQLite and non-Gregorian cultures

Wolverine’s SQLite store has a bug with non-Gregorian calendars, such as those of `ar-SA`, `en-SA` or `fa-IR`. When the machine’s .NET culture uses one, scheduled messages, delayed messages and delayed retries never run. That includes the 30s and 5 min retries above. With `th-TH`, they run at once instead. The bug doesn’t affect Postgres or Gregorian cultures.

`osfx new` writes `AddOsfxMessaging<Db>("db")`, which works around the bug when it picks SQLite. It switches the default culture’s calendar to Gregorian and keeps its language and formats. This applies to releases after 0.6.21-preview; older ones need the following line.

If you call the overload that takes a `configure` action and choose the store yourself, set the culture first thing in `Program.cs`:

```csharp
using System.Globalization;

CultureInfo.DefaultThreadCurrentCulture = CultureInfo.InvariantCulture;
```

This also changes how the rest of the app formats dates and numbers by default.

## Dead letters

A message that used every retry waits in the dead-letter table. Fix the cause, then replay or discard it with `IDeadLetterAdmin` (registered for you):

```csharp
await admin.SummaryAsync();                  // how many, by message type and exception
await admin.ListAsync("NoteCreated", take: 20);  // newest first, with the exception message. A full type name may be needed
await admin.ReplayAsync([id]);                // handled again, with fresh retries
await admin.DiscardAsync([id]);               // gone for good
```

To reach them over HTTP, map the endpoints behind a policy only you pass. There is no default policy, because they show failures and can delete messages:

```csharp
builder.Services.AddAuthorizationBuilder().AddPolicy("operator", p => p.RequireRole("operator"));
app.MapOsfxDeadLetters("operator");
```

The policy then guards these routes:

| Route | Does |
|---|---|
| `GET /admin/dead-letters?messageType=&take=` | List, 50 by default, at most 500 |
| `GET /admin/dead-letters/summary` | Counts, over the newest 500 |
| `POST /admin/dead-letters/replay` | Body: a JSON array of ids. Answers `{ "replayed": n }` |
| `POST /admin/dead-letters/discard` | Body: a JSON array of ids. Answers `{ "discarded": n }` |

## Without `osfx add`

You can wire messaging up by hand. Choose the message store where the app configures its database (`using Wolverine.Postgresql;` or `using Wolverine.Sqlite;`):

```csharp
builder.AddOsfxMessaging<AppDb>(m => m.PersistMessagesWithPostgresql(connectionString, OsfxMessaging.Schema));
// or, without Postgres (file database only, not in-memory):
builder.AddOsfxMessaging<AppDb>(m => m.PersistMessagesWithSqlite(connectionString));
```

Then map the outbox tables:

```csharp
protected override void OnModelCreating(ModelBuilder model)
{
    base.OnModelCreating(model);   // needed with IdentityDbContext
    model.MapOsfxMessaging();
}
```

The app refuses to start without that mapping.

## Before production

Check these points before you deploy:

- Wolverine creates and updates its own tables at startup, outside EF migrations. The database user needs that right.
- Wolverine compiles handler code at runtime on first use. Osfx doesn’t set up pre-generating it.
- Queues are local to the app (no broker). Several instances share them through the database.
- Wolverine publishes no `net11.0` build; Osfx runs its `net10.0` build.

## Next

Read [Workflows](workflows.md) to build processes that wait for messages and time.
