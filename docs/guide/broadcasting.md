# Broadcasting

<!-- description: Push live events to browsers over server-sent events: channels per user, public or per tenant, shared through the cache, testable. -->

Push an event to a signed-in user’s browser when something happens in your app.

Osfx uses [Server-Sent Events (SSE)](https://developer.mozilla.org/docs/Web/API/Server-sent_events), not SignalR. Events flow one way, server to client, over plain HTTP, and the browser’s `EventSource` reconnects by itself. If clients must also send over the same connection, set up SignalR yourself.

**You need:** an app from `osfx new Shop`.

## 1. Add the battery

One command adds the module:

```bash
osfx add broadcasting
```

Generated `AddOsfxModules()` registers broadcasting (your `Program.cs` already calls it once):

```csharp
builder.AddOsfxModules(); // includes Broadcasting when the package is referenced
```

## 2. An endpoint to listen on

Browsers subscribe through an endpoint you write in `src/Shop/Features/Notes/NoteEvents.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Notes;

[Endpoint("GET", "/notes/events")]
[Access(Access.Authenticated)]
public static class NoteEvents
{
    public sealed record Added(Guid Id, string Title);

    public static ServerSentEventsResult<Added> Handle(IBroadcaster live, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.ServerSentEvents(live.Subscribe<Added>(BroadcastChannel.ForUser(user), ct));
}
```

It’s an ordinary endpoint, so `[Access]`, rate limits and the OpenAPI contract apply.

## 3. Publish after the save

Publish the event once the database has the record. In `CreateNote.cs`, take `IBroadcaster live` as a parameter of `Handle`, and add this after `SaveChangesAsync`:

```csharp
await live.PublishAsync(BroadcastChannel.ForUser(user), new NoteEvents.Added(note.Id, note.Title), ct: ct);
```

The event name is the type’s name (`Added`) unless you pass `eventType`. When the server is unreachable, `PublishAsync` logs instead of throwing, because the request has already succeeded.

## 4. Listen in the browser

Open an `EventSource` and listen for the event by name:

```js
const events = new EventSource("/notes/events");          // sends the session cookie
events.addEventListener("Added", e => console.log(JSON.parse(e.data)));
```

## 5. Check it

Test the stream end to end in `tests/Shop.Tests/Features/Notes/NoteEventsTests.cs`:

```csharp
using System.Security.Claims;
using Osfx.Testing;

namespace Shop.Tests.Features.Notes;

public class NoteEventsTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Added(Guid Id, string Title);

    [Fact]
    public async Task A_new_note_reaches_its_owner()
    {
        var client = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        await using var events = await client.OpenEventsAsync<Added>(Routes.NoteEvents());

        (await client.PostAsJsonAsync(Routes.CreateNote(), new { title = "Breaking" })).EnsureSuccessStatusCode();
        var heard = await events.NextAsync();          // throws after 10 seconds

        Assert.Equal("Added", heard.EventType);
        Assert.Equal("Breaking", heard.Data.Title);
    }
}
```

Run the check:

```bash
osfx check
```

`OpenEventsAsync` returns once the stream is live, so you won’t miss anything you publish next.

## Channels decide who hears what

You can’t build a channel from a string a caller sent. Pick one of these:

| Channel | Who hears it |
|---|---|
| `BroadcastChannel.ForUser(user)` | One signed-in user, on all their tabs and devices. Use `ForUser(userId)` where you only have the id, such as a message handler |
| `BroadcastChannel.Public("posts")` | Everyone who can reach the endpoint. The name must be a constant (OSFX023) |
| `BroadcastChannel.ForTenant("projects")` | Everyone in the current [tenant](tenancy.md#live-events) |
| `BroadcastChannel.Of("order", id)` | Listeners of one resource. **You** check the caller may read it before returning the stream |

For one resource, check access before you subscribe:

```csharp
public static async Task<Results<ServerSentEventsResult<Shipped>, NotFound>> Handle(
    Guid id, AppDb db, IBroadcaster live, ClaimsPrincipal user, CancellationToken ct)
{
    if (!await db.Orders.OwnedBy(user).AnyAsync(o => o.Id == id, ct))
        return TypedResults.NotFound();
    return TypedResults.ServerSentEvents(live.Subscribe<Shipped>(BroadcastChannel.Of("order", id), ct));
}
```

`Shipped` is your event record.

## Several instances

With `ConnectionStrings:cache`, an event published on any instance reaches listeners on all of them. It’s the Valkey that [caching](caching.md) uses, and `osfx add cache` sets it up. Without it, only listeners on the same instance hear the event.

## Common errors

These are the failures you’re likely to see:

| You see | Cause |
|---|---|
| `ArgumentException`: `... is not a channel name part` | A name or ID has a character other than letters, digits, `-`, `_`, `.` and `@`, or is over 200 characters. This includes user IDs from an identity provider |
| Nothing arrives behind nginx or another proxy | Turn response buffering off for the route |
| Nothing arrives with several instances | No `cache` connection |

## Limits

Delivery is best effort, so keep these limits in mind:

- A listener hears events published while it’s connected, once or not at all. It misses those sent before it connected or during a reconnect.
- A connection that falls behind (256 events queued) drops its oldest.
- Order across instances isn’t guaranteed.

Treat an event as a signal to fetch the current state, and put the record in the database.

A stream sends a `heartbeat` event as soon as it’s live, and another after every 20 quiet seconds (`Osfx:Broadcasting:HeartbeatSeconds`). This keeps proxies from closing the connection. `EventSource` sees these events only if it listens for that name.
