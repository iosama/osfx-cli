# Tests

Docs: https://osfx.dev/docs/guide/testing

The app's tests project has `TestApp : OsfxTestApp<Program>` (package `Osfx.Testing`): the whole app in memory, environment "Testing", its own SQLite file, jobs and rate limits off, a hand-moved `app.Clock`.

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Orders;

public class OrdersTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Order(Guid Id, string Product);

    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    [Fact]
    public async Task Another_user_cannot_see_an_order()
    {
        var response = await As("ana").PostAsJsonAsync(Routes.CreateOrder(), new { product = "Tea", quantity = 2 });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        var order = (await response.Content.ReadFromJsonAsync<Order>())!;

        Assert.Equal(HttpStatusCode.NotFound, (await As("bob").GetAsync(Routes.ShowOrder(order.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.Unauthorized, (await app.CreateClient().GetAsync(Routes.ShowOrder(order.Id))).StatusCode);
    }
}
```

- Assert the status, the error `code` and the side effect. Call through `Routes.*`. Give each test its own user ids.
- The clock starts at 2026-01-01 09:00 UTC and moves only with `app.Clock.Advance(...)`. Rows made without it have the same `CreatedAt`, so ordering tests need it.
- Settings: override `ConfigureSettings`. Fakes for external systems: `ConfigureServices`.
- A job: `await app.RunJob<TJob>()` (tenant job: `RunJob<TenantJobRunner<TJob>>()`).
- A message: `await app.Services.WaitForMessages(() => client.PostAsJsonAsync(...))`, then assert. It can't be used for a handler that fails.
- A tool: `await app.CallTool("create_note", new { title = "x" }, tenant: null, (ClaimTypes.NameIdentifier, "ana"))`. Always pass claims; test anonymous over HTTP.
- Live events: `client.OpenEventsAsync<T>(url)`, then `NextAsync()`.
