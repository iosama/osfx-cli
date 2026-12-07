# Broadcasting

Push events to browsers and apps as they happen: a new post, an order that shipped, a job that finished.

```bash
osfx add broadcasting     # or: dotnet add src/Shop package Osfx.Broadcasting
```

```csharp
builder.AddOsfxBroadcasting();
```

Osfx uses [Server-Sent Events](https://developer.mozilla.org/docs/Web/API/Server-sent_events), which ASP.NET Core 11 returns natively, not SignalR. Events flow one way, server to client, over plain HTTP, and the browser's `EventSource` reconnects by itself. If clients must also send over the same connection, use SignalR yourself; Osfx doesn't wrap it.

## Listen

An endpoint returns the stream. It is an ordinary endpoint, so `[Access]`, rate limits and the OpenAPI contract apply (the document describes each event with OpenAPI 3.2's `itemSchema`).

```csharp
[Endpoint("GET", "/posts/events")]
[Access(Access.Authenticated)]
public static class PostEvents
{
    public sealed record Published(PostId Id, string Title);

    public static ServerSentEventsResult<Published> Handle(IBroadcaster live, CancellationToken ct) =>
        TypedResults.ServerSentEvents(live.Subscribe<Published>(BroadcastChannel.Public("posts"), ct));
}
```

```js
const events = new EventSource("/posts/events");          // sends the session cookie
events.addEventListener("Published", e => refresh(JSON.parse(e.data)));
```

## Send

```csharp
await live.PublishAsync(BroadcastChannel.Public("posts"), new PostEvents.Published(post.Id, post.Title), ct: ct);
```

The event name is the type's name unless you pass `eventType`. A listener hears events of the type it asked for; others on the same channel are skipped. Each event has an id, which `EventSource` reports as `lastEventId`.

Publish from the endpoint after `SaveChanges`, or from a [message handler](messaging.md). It never throws when the server is unreachable (it logs): the request that caused the event has already succeeded.

## Channels decide who hears what

A channel can't be built from a string a caller sent:

| Channel | Who hears it |
|---|---|
| `BroadcastChannel.ForUser(user)` | One signed-in user, on any of their tabs and devices. Use `ForUser(userId)` where you only have the id |
| `BroadcastChannel.Public("posts")` | Everyone who can reach the endpoint. The name must be a constant (OSFX023) |
| `BroadcastChannel.ForTenant("projects")` | Everyone in the current [tenant](tenancy.md#live-events). The tenant comes from the request, so a caller can't pick another |
| `BroadcastChannel.Of("order", id)` | Listeners of one resource. **You** check the caller may read that resource before returning the stream |

```csharp
public static async Task<Results<ServerSentEventsResult<Shipped>, NotFound>> Handle(
    OrderId id, AppDb db, IBroadcaster live, ClaimsPrincipal user, CancellationToken ct)
{
    if (!await db.Orders.OwnedBy(user).AnyAsync(o => o.Id == id, ct))
        return TypedResults.NotFound();
    return TypedResults.ServerSentEvents(live.Subscribe<Shipped>(BroadcastChannel.Of("order", id), ct));
}
```

Names may hold letters, digits, `-`, `_`, `.` and `@` only.

## What it promises

Best effort. A listener hears events published while it is connected, once or not at all: not those before it connected, and not those during a reconnect. An instance that falls behind (256 events queued) drops its oldest. Order across instances isn't guaranteed. So an event is a nudge to fetch the current state, not the record of what happened; put the record in the database.

A stream sends a `heartbeat` event after 20 quiet seconds (`Osfx:Broadcasting:HeartbeatSeconds`) so proxies keep the connection open. `EventSource` receives it only if it listens for that name, so it is invisible to normal code. Behind nginx or another proxy, turn response buffering off for the route.

## Several instances

With `ConnectionStrings:cache` (the Valkey [caching](caching.md) uses; `osfx add cache` sets it up) an event published on any instance reaches listeners on all of them. Without it, only listeners on the same instance hear it: fine for one instance and for tests. There is no extra setting.

## Test

```csharp
await using var events = await client.OpenEventsAsync<Published>(Routes.PostEvents());   // Osfx.Testing
await client.PostAsJsonAsync(Routes.CreatePost(), input);
var heard = await events.NextAsync();          // throws after 10 seconds
Assert.Equal("Breaking", heard.Data.Title);
```

`OpenEventsAsync` returns once the stream is live, so nothing you publish next is missed.
