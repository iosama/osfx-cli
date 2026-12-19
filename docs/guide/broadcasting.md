# Broadcasting

<!-- description: Push live events to browsers over server-sent events: channels per user, public or per tenant, shared through the cache, testable. -->

Push an event to a signed-in user's browser when something happens.

Osfx uses [Server-Sent Events](https://developer.mozilla.org/docs/Web/API/Server-sent_events), not SignalR. Events flow one way, server to client, over plain HTTP, and the browser's `EventSource` reconnects by itself. If clients must also send over the same connection, use SignalR yourself.

**You need:** an app from `osfx new Shop`.

## 1. Add the battery

```bash
osfx add broadcasting
```

`Program.cs` gets:

```csharp
builder.AddOsfxBroadcasting();
```

## 2. An endpoint to listen on

`src/Shop/Features/Notes/NoteEvents.cs`:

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

It is an ordinary endpoint, so `[Access]`, rate limits and the OpenAPI contract apply.

## 3. Publish after the save

In `CreateNote.cs`, take `IBroadcaster live` as a parameter of `Handle`, and after `SaveChangesAsync`:

```csharp
await live.PublishAsync(BroadcastChannel.ForUser(user), new NoteEvents.Added(note.Id, note.Title), ct: ct);
```

The event name is the type's name (`Added`) unless you pass `eventType`. `PublishAsync` does not throw when the server is unreachable (it logs): the request has already succeeded.

## 4. Listen in the browser

```js
const events = new EventSource("/notes/events");          // sends the session cookie
events.addEventListener("Added", e => console.log(JSON.parse(e.data)));
```

## 5. Check it

`tests/Shop.Tests/Features/Notes/NoteEventsTests.cs`:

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

```bash
osfx check
```

`OpenEventsAsync` returns once the stream is live, so nothing you publish next is missed.

## Channels decide who hears what

A channel can't be built from a string a caller sent:

| Channel | Who hears it |
|---|---|
| `BroadcastChannel.ForUser(user)` | One signed-in user, on all their tabs and devices. Use `ForUser(userId)` where you only have the id, such as a message handler |
| `BroadcastChannel.Public("posts")` | Everyone who can reach the endpoint. The name must be a constant (OSFX023) |
| `BroadcastChannel.ForTenant("projects")` | Everyone in the current [tenant](tenancy.md#live-events) |
| `BroadcastChannel.Of("order", id)` | Listeners of one resource. **You** check the caller may read it before returning the stream |

For one resource, check first:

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

With `ConnectionStrings:cache` (the Valkey that [caching](caching.md) uses; `osfx add cache` sets it up) an event published on any instance reaches listeners on all of them. Without it, only listeners on the same instance hear it.

## Common errors

| You see | Cause |
|---|---|
| `ArgumentException`: `... is not a channel name part` | A name or id has another character than letters, digits, `-`, `_`, `.` and `@`, or is over 200 long. This includes user ids from an identity provider |
| Nothing arrives behind nginx or another proxy | Turn response buffering off for the route |
| Nothing arrives with several instances | No `cache` connection |

## Limits

- **Best effort.** A listener hears events published while it is connected, once or not at all: not those before it connected, and not those during a reconnect.
- A connection that falls behind (256 events queued) drops its oldest.
- Order across instances isn't guaranteed.
- So an event is a nudge to fetch the current state. Put the record in the database.

A stream sends a `heartbeat` event as soon as it is live, and another after every 20 quiet seconds (`Osfx:Broadcasting:HeartbeatSeconds`), so proxies keep the connection open. `EventSource` sees them only if it listens for that name.
