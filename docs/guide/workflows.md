# Workflows

A process that takes longer than a request and waits for things: a welcome sequence, an order that waits for payment then shipping, an approval that expires. Osfx uses [Wolverine sagas](https://wolverinefx.net/guide/durability/sagas.html): the process is a row in your own database, found again by an id each message carries, and moved on by the methods of a class. It needs [messaging](messaging.md); there is nothing else to run.

```bash
osfx make:saga OrderFulfilment
```

## A workflow

An example, `WelcomeJourney`: a user who registers and hasn't written a post within three days gets one nudge.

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
        await mail.SendAsync(new Email(Id, "Your first post is waiting", "..."), ct);
        MarkCompleted();
    }

    public static void NotFound(PostWritten written) { }
    public static void NotFound(JourneyNudge nudge) { }
}
```

And in the `DbContext`: a `DbSet<WelcomeJourney>`, a key (`Id` is picked up by name; set a max length for strings), then `osfx make:migration WelcomeJourneys`. The context must call `UseOsfxEntities()`, as for any Osfx app.

- **`Start`** runs when no workflow with that id exists. What it returns is saved, and the messages it returns are sent, in one transaction.
- **`Handle`** runs for an existing workflow. Instance methods may take services (`IMailer`, your `DbContext`, `ILogger`) as parameters. Return a message, or a tuple of them, to send more.
- **`MarkCompleted()`** deletes the row when the method returns.
- **Finding the row.** A message names its workflow by a property marked `[SagaIdentity]`, else `<Saga>Id`, `SagaId` or `Id`. Wolverine also passes the id along on messages the workflow itself sends.
- **A `TimeoutMessage`** is delivered after its delay, from the database, so it survives restarts and deploys. Days and weeks are fine.

Derive from `OsfxSaga`, not Wolverine's `Saga`: it adds a revision that changes on every save. Two messages for one workflow at the same moment can't then overwrite each other; the loser fails and is retried against the new state.

## Late messages

A message that arrives after the workflow finished (a timeout once the post was written, a duplicate, a user who acted twice) finds no row. Without a `NotFound` for it, Wolverine throws, retries, and puts it in the dead-letter table. So each message a workflow handles needs one, and it is a build error without (OSFX024):

```csharp
public static void NotFound(JourneyNudge nudge) { }       // nothing left to do
```

A message that also starts the workflow doesn't need it. Use `NotFound` to do something instead, such as telling the sender, if ignoring is wrong.

## Things to keep in mind

- **Methods run at least once.** A retry after a failure runs the method again, so keep side effects safe to repeat (an idempotency key when calling out). Changes to the workflow's own fields and the messages it returns are saved together, so those happen once.
- **Don't call `bus.InvokeAsync` on the workflow's own messages from inside it.** Return the message instead.
- **Several workflow types may handle one message**; handlers are kept separate, as in all Osfx messaging.
- **State is yours.** Put in the row what the next step needs; load anything bigger by id. Add columns like any entity, with a migration.
- **Querying them** is plain EF Core: `db.WelcomeJourneys.CountAsync()`. Finished ones are gone, so keep a record in your own table if you need history.

## One delay, no workflow

For "do this later" with no state, return the message delayed instead of writing a saga:

```csharp
public static object Handle(OrderPaid paid) => new SendReceipt(paid.OrderId).DelayedFor(TimeSpan.FromMinutes(10));
```

For work at fixed times, see [jobs](jobs.md).

## When a saga is not enough

A saga is a state machine: each message moves it one step. That reads well up to a few states. If your process is long, branches a lot, loops, or calls for compensation across services, written as steps like that it gets hard to follow. Then use a workflow engine that runs ordinary code, such as [Temporal](https://temporal.io/), which needs its own server. Osfx doesn't wrap one: its own client is the interface.

## Test

```csharp
var session = await app.Services.WaitForMessages(() => client.PostAsJsonAsync(OsfxIdentityRoutes.Register, input));
Assert.Equal(email, session.Scheduled.SingleMessage<JourneyNudge>().Id);     // the timeout, waiting
```

Don't wait three days: send the timeout yourself with `bus.InvokeAsync(new JourneyNudge(email))`, and check the mail and that the row is gone. Cover starting, finishing early, the nudge once, and a nudge that arrives late.
