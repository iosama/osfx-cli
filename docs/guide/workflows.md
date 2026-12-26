# Workflows

<!-- description: Long-running processes that wait for messages and time, as rows in your own database: Wolverine sagas with timeouts and tests. -->

Run a process that takes longer than a request and waits for things: a welcome sequence, an order that waits for payment then shipping, an approval that expires.

Osfx uses [Wolverine sagas](https://wolverinefx.net/guide/durability/sagas.html). The process is a row in your own database, which Wolverine finds by an id in each message. The methods of a class advance it. You don’t run anything else.

**You need:** an app from `osfx new Shop` with [messaging](messaging.md) (`osfx add messaging`). That also adds `Osfx.Workflows` (`OsfxSaga`).

> On SQLite with a non-Gregorian machine culture, delayed messages such as timeouts never run. With `th-TH`, they run at once. Releases after 0.6.21-preview handle this. For older ones, see [the SQLite culture workaround](messaging.md#sqlite-and-non-gregorian-cultures).

## 1. Make the workflow

Generate a saga class:

```bash
osfx make:saga NoteReview
```

The command writes `src/Shop/Sagas/NoteReview.cs`:

```csharp
using Wolverine;

namespace Shop.Sagas;

public sealed record StartNoteReview(string Id);

public sealed record CompleteNoteReview(string Id);

/// <summary>Sent by StartNoteReview and delivered a day later, unless the workflow has finished by then.</summary>
public sealed record NoteReviewTimedOut(string Id) : TimeoutMessage(TimeSpan.FromDays(1));

/// <summary>
/// A workflow: one row in your database, found by Id in each message, moved on by the methods below and
/// deleted when it calls MarkCompleted. A message can arrive after that, so each one has a NotFound (OSFX024).
/// Methods may take services as parameters; their changes and any message they return are saved together.
/// </summary>
public sealed class NoteReview : OsfxSaga
{
    public string Id { get; set; } = "";

    public static (NoteReview, NoteReviewTimedOut) Start(StartNoteReview message) =>
        (new NoteReview { Id = message.Id }, new NoteReviewTimedOut(message.Id));

    public void Handle(CompleteNoteReview message) => MarkCompleted();

    public void Handle(NoteReviewTimedOut message) => MarkCompleted();

    public static void NotFound(CompleteNoteReview message) { }

    public static void NotFound(NoteReviewTimedOut message) { }
}
```

## 2. Add its table

The workflow needs a table for its rows. Add a `DbSet` in `Data/AppDb.cs` (with `using Shop.Sagas;`):

```csharp
public DbSet<NoteReview> NoteReviews => Set<NoteReview>();
```

In `OnModelCreating`:

```csharp
model.Entity<NoteReview>(saga =>
{
    saga.HasKey(x => x.Id);
    saga.Property(x => x.Id).HasMaxLength(64);
});
```

Create the migration:

```bash
osfx make:migration NoteReviews
```

`dotnet run` uses SQLite, which doesn’t apply migrations. Stop the app and delete the database (all local data is lost):

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
```

## 3. Start it

Publish the start message through the outbox, as in [messaging](messaging.md#3-publish). In `CreateNote.cs` (with `using Shop.Sagas;` and `IDbContextOutbox<AppDb> outbox`):

```csharp
outbox.DbContext.Notes.Add(note);
await outbox.PublishAsync(new StartNoteReview(note.Id.ToString()));
await outbox.SaveChangesAndFlushMessagesAsync(ct);
```

## 4. Check it

Don’t wait a day: send the messages yourself. Add `tests/Shop.Tests/Features/Notes/NoteReviewTests.cs`:

```csharp
using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using Microsoft.Extensions.DependencyInjection;
using Shop.Data;
using Shop.Sagas;
using Wolverine;

namespace Shop.Tests.Features.Notes;

public class NoteReviewTests(TestApp app) : IClassFixture<TestApp>
{
    [Fact]
    public async Task A_new_note_waits_for_review_until_completed()
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));

        var session = await app.Services.WaitForMessages(() => client.PostAsJsonAsync(Routes.CreateNote(), new { title = "Hi" }));
        var id = session.Scheduled.SingleMessage<NoteReviewTimedOut>().Id;   // the timeout, waiting

        await using var scope = app.Services.CreateAsyncScope();
        var bus = scope.ServiceProvider.GetRequiredService<IMessageBus>();
        await bus.InvokeAsync(new CompleteNoteReview(id));
        await bus.InvokeAsync(new NoteReviewTimedOut(id));                  // late: nothing happens

        var db = scope.ServiceProvider.GetRequiredService<AppDb>();
        Assert.False(await db.NoteReviews.AnyAsync(r => r.Id == id));
    }
}
```

Run the checks:

```bash
osfx check
```

In your tests, cover starting, finishing early, the timeout once, and a timeout that arrives late.

## How it works

A saga’s methods and messages follow these conventions:

- **`Start`**: runs when no workflow with that id exists. Its state is saved, and the messages it returns are sent, in one transaction.
- **`Handle`**: runs for an existing workflow. Instance methods may take services (`IMailer`, your `DbContext`, `ILogger`) as parameters. Return a message, or a tuple of them, to send more.
- **`MarkCompleted()`**: deletes the row when the method returns.
- **Finding the row**: a message names its workflow by a property marked `[SagaIdentity]` (`using Wolverine.Persistence.Sagas;`), else `<Saga>Id`, `SagaId` or `Id`. Wolverine also passes the id along on messages the workflow itself sends.
- **`TimeoutMessage`**: delivered after its delay, from the database, so it survives restarts and deploys. Days and weeks are fine.

Derive from `OsfxSaga`, not Wolverine’s `Saga`: it adds a revision that changes on every save. Two messages for one workflow at the same moment then can’t overwrite each other. One save fails, and Wolverine retries that message against the new state. The `DbContext` must use `UseOsfxEntities()`, as in any Osfx app.

## A bigger example

This workflow sends one nudge to a user who hasn’t written a post three days after registering. `UserRegistered` and `PostWritten` are messages the app publishes.

```csharp
public sealed record JourneyNudge(string Id) : TimeoutMessage(TimeSpan.FromDays(3));
public sealed record PostWritten([property: SagaIdentity] string Email);

public sealed class WelcomeJourney : OsfxSaga
{
    public string Id { get; set; } = "";            // the email

    public static (WelcomeJourney, JourneyNudge) Start(UserRegistered registered) =>
        (new WelcomeJourney { Id = registered.Email }, new JourneyNudge(registered.Email));

    public void Handle(PostWritten written) => MarkCompleted();

    public async Task Handle(JourneyNudge nudge, IMailer mail, CancellationToken ct)
    {
        await mail.SendAsync(new Email(Id, "Your first post is waiting", "You haven't written anything yet."), ct);
        MarkCompleted();
    }

    public static void NotFound(PostWritten written) { }
    public static void NotFound(JourneyNudge nudge) { }
}
```

## Late messages

A message that arrives after the workflow finished finds no row. Examples are a timeout after completion, a duplicate, or a user who acted twice. Without a `NotFound` for it, Wolverine throws, retries, and puts it in the dead-letter table. So each message a workflow handles needs one, and a missing one is a build error (OSFX024):

```csharp
public static void NotFound(NoteReviewTimedOut message) { }       // nothing left to do
```

A message that also starts the workflow doesn’t need it. If ignoring a late message is wrong, use `NotFound` to do something instead, such as telling the sender.

## Things to keep in mind

Keep these rules in mind as your workflows grow:

- **Methods run at least once.** A retry runs the method again, so keep side effects safe to repeat (an idempotency key when calling out). Osfx saves changes to the workflow’s own fields together with the messages it returns, so those happen once.
- **Don’t call `bus.InvokeAsync` on the workflow’s own messages from inside it.** Return the message instead.
- **Several workflow types may handle one message.** Osfx keeps their handlers separate, as in all Osfx messaging.
- **State is yours.** Put in the row what the next step needs; load anything bigger by id. Add columns like any entity, with a migration.
- **Querying them** is plain EF Core: `db.NoteReviews.CountAsync()`. Finished ones are gone, so keep a record in your own table if you need history.

## One delay, no workflow

You don’t need a saga to delay one message. For “do this later” with no state, return the message delayed (`using Wolverine;`):

```csharp
public static object Handle(OrderPaid paid) => new SendReceipt(paid.OrderId).DelayedFor(TimeSpan.FromMinutes(10));
```

`OrderPaid` and `SendReceipt` are your own messages. For work at fixed times, see [jobs](jobs.md).

## When a saga is not enough

A saga is a state machine: each message advances it one step. That reads well with few states. Some processes are long, branch heavily, loop, or need compensation across services. For those, use a workflow engine that runs ordinary code, such as [Temporal](https://temporal.io/). Temporal needs its own server, and Osfx doesn’t wrap it.
