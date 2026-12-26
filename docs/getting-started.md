# Getting started

<!-- description: Create a .NET app with Osfx, run it, sign in with curl, and add a tested delete endpoint. -->

Install Osfx, create an app, call it with `curl`, and add a tested endpoint. The first seven steps take about ten minutes. Then build a whole resource: an `Order` entity with create, read, update, delete, paging and tests.

**You need:** the [.NET 11 SDK](https://dotnet.microsoft.com/download). For step 6 only: the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.

## 1. Install

Install the .NET SDK and the `osfx` command.

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash      # macOS, Linux
irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex             # Windows PowerShell
```

Or, if you prefer a .NET tool:

```bash
dotnet tool install -g Osfx.Cli --prerelease
```

On macOS and Linux the script does not change your PATH. It prints the line to add:

```bash
echo 'export PATH="$HOME/.osfx/bin:$PATH"' >> ~/.zshrc    # or ~/.bashrc
```

Open a new terminal, then check it:

```bash
osfx --version
```

More in [Install](install.md).

## 2. Create an app

One command writes the app, its tests and the agent skills.

```bash
osfx new Shop                       # add --apphost file for a single apphost.cs
cd Shop && git init
osfx check
```

`osfx check` builds, runs the analyzers and the tests, and ends with `osfx check: ok`.

## 3. Look around

The app is a web project, a test project and an AppHost.

```
src/Shop/
  Program.cs                 the wiring
  Data/                      AppDb, AppUser, Note, migrations
  Features/Notes/            CreateNote, ShowNote, ListNotes: one file per endpoint
src/Shop.AppHost/            Postgres, migrations and the API, for `aspire run`
tests/Shop.Tests/            the whole app in memory
```

`osfx map` prints the endpoints and models in a few lines.

## 4. Run it

Local development uses HTTPS too. Once per machine, trust .NET’s development certificate:

```bash
dotnet dev-certs https --trust
```

```bash
dotnet run --project src/Shop      # https://localhost:7080, uses SQLite
```

Plain `http://localhost:5080` redirects to HTTPS. On Linux, certificate trust is partial; see [Troubleshooting](troubleshooting.md#aspire).

`dotnet run` keeps its data in `src/Shop/shop.db`. It creates that file from your model once and never migrates it. After you change the model, see [change the model](guide/domain-and-data.md#change-the-model).

## 5. Call it

Run these in another terminal. `-c` and `-b` keep the sign-in cookie, as a browser does.

```bash
# Register (this also signs you in)
curl -c jar -H 'Content-Type: application/json' https://localhost:7080/auth/register \
  -d '{"email":"ana@example.com","password":"a long enough password"}'

# Create a note, then list your notes
curl -b jar -H 'Content-Type: application/json' https://localhost:7080/notes -d '{"title":"Hello"}'
curl -b jar https://localhost:7080/notes
```

The last call answers `{"items":[{"id":"0199a4c2-...","title":"Hello",...}],"page":1,"pageSize":20,"total":1}`. Without `-b jar` it answers `401` with `"code":"unauthenticated"`.

The API description is at <https://localhost:7080/openapi/v1.json>.

## 6. Run it with Postgres

Stop the previous run, then run this from the repository root:

```bash
aspire run
```

Aspire starts Postgres, applies the migrations, then starts the API, and prints a dashboard link with logs and traces. The dashboard also lists:

| Resource | Use it to |
|---|---|
| `scalar` | Read the API reference and try requests |
| `postgres` (pgAdmin link) | Look inside the database |

## 7. Add a feature

Let users delete their notes.

```bash
osfx make:feature Notes/DeleteNote --project src/Shop
```

This writes `src/Shop/Features/Notes/DeleteNote.cs` (`DELETE /notes/{id:guid}`, signed-in callers) and a failing test. Replace the endpoint with:

<!-- tutorial:src/Shop/Features/Notes/DeleteNote.cs -->
```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("DELETE", "/notes/{id:guid}")]
[Access(Access.Authenticated)]
public static class DeleteNote
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Notes.OwnedBy(user).Where(n => n.Id == id).ExecuteDeleteAsync(ct) == 0
            ? TypedResults.NotFound()
            : TypedResults.NoContent();
}
```

Remove `.OwnedBy(user)` to try the rule: the build fails with `OSFX017`, because that would let anyone delete anyone’s note.

Add the test, `tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs`:

<!-- tutorial:tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs -->
```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Notes;

public class DeleteNoteTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Note(Guid Id);

    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    [Fact]
    public async Task Only_the_owner_can_delete_a_note()
    {
        var created = await As("alice").PostAsJsonAsync(Routes.CreateNote(), new { title = "Mine" });
        var note = await created.Content.ReadFromJsonAsync<Note>();

        Assert.Equal(HttpStatusCode.NotFound, (await As("bob").DeleteAsync(Routes.DeleteNote(note!.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await As("alice").DeleteAsync(Routes.DeleteNote(note.Id))).StatusCode);
    }
}
```

```bash
osfx check
```

It ends with `osfx check: ok`. `ClientAs` signs a test in as anyone without passwords. `Routes.DeleteNote(id)` was generated from the endpoint’s route.

To try it by hand, start the app again (step 4) and use an `id` from your list:

```bash
curl -i -b jar -X DELETE https://localhost:7080/notes/<id>      # 204; again: 404
```

## Build a whole resource

Add an `Order` entity that signed-in users can create, list, change and delete, and that nobody else can reach. Run every command in the app’s folder. You can continue with the app above, or start a new one:

```bash
osfx new Shop && cd Shop
git init
osfx check
```

### Scaffold the order endpoints

Each command writes an endpoint in `src/Shop/Features/Orders/` and a test that fails until you write it. You replace all of them below.

```bash
osfx make:feature Orders/CreateOrder --project src/Shop
osfx make:feature Orders/ShowOrder --project src/Shop
osfx make:feature Orders/ListOrders --project src/Shop
osfx make:feature Orders/UpdateOrder --project src/Shop
osfx make:feature Orders/DeleteOrder --project src/Shop
```

### Add the order entity

Create `src/Shop/Data/Order.cs`:

```csharp
namespace Shop.Data;

/// <summary>IOwned: endpoints must filter it by owner (OSFX017). ITimestamped: Osfx sets both times.</summary>
public sealed class Order : IOwned, ITimestamped
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public required string OwnerId { get; set; }
    public required string Product { get; set; }
    public int Quantity { get; set; }
    public DateTime CreatedAt { get; private set; }
    public DateTime UpdatedAt { get; private set; }
}
```

In `src/Shop/Data/AppDb.cs`, add the set next to `Notes`:

```csharp
public DbSet<Order> Orders => Set<Order>();
```

Put the entity’s rules inside the `Order` class, so `AppDb` stays a list of sets. `Order.cs` then needs `using Microsoft.EntityFrameworkCore;` and `using Microsoft.EntityFrameworkCore.Metadata.Builders;`:

```csharp
internal sealed class Configuration : IEntityTypeConfiguration<Order>
{
    public void Configure(EntityTypeBuilder<Order> order)
    {
        order.Property(o => o.Product).HasMaxLength(200);
        order.HasIndex(o => o.OwnerId);
    }
}
```

### Add the order migration

Make the migration, then check that it matches the model:

```bash
osfx make:migration AddOrders --project src/Shop
osfx migrate:status --project src/Shop
```

`migrate:status` ends with exit code 0 when the model and the migrations match. It exits with 1 when you changed the model and made no migration.

### Write the order endpoints

`OwnedBy(user)` keeps a query to the caller’s rows. Without it the build fails with `OSFX017`.

`src/Shop/Features/Orders/CreateOrder.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("POST", "/orders")]
[Access(Access.Authenticated)]
public static class CreateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Created<ShowOrder.Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = new Order { OwnerId = user.UserId(), Product = input.Product.Trim(), Quantity = input.Quantity };
        db.Orders.Add(order);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ShowOrder(order.Id), ShowOrder.Response.From(order));
    }
}
```

`src/Shop/Features/Orders/ShowOrder.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("GET", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class ShowOrder
{
    public sealed record Response(Guid Id, string Product, int Quantity, DateTime CreatedAt, DateTime UpdatedAt)
    {
        public static Response From(Order o) => new(o.Id, o.Product, o.Quantity, o.CreatedAt, o.UpdatedAt);
    }

    public static async Task<Results<Ok<Response>, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Orders.OwnedBy(user).AsNoTracking().FirstOrDefaultAsync(o => o.Id == id, ct) is { } order
            ? TypedResults.Ok(Response.From(order))
            : TypedResults.NotFound();
}
```

`src/Shop/Features/Orders/ListOrders.cs` returns a page:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("GET", "/orders")]
[Access(Access.Authenticated)]
public static class ListOrders
{
    public static async Task<Ok<Paged<ShowOrder.Response>>> Handle(
        [AsParameters] PageQuery page, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(await db.Orders.OwnedBy(user)
            .OrderByDescending(o => o.CreatedAt).ThenByDescending(o => o.Id)
            .ToPageAsync(page, o => new ShowOrder.Response(o.Id, o.Product, o.Quantity, o.CreatedAt, o.UpdatedAt), ct));
}
```

`src/Shop/Features/Orders/UpdateOrder.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("PUT", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class UpdateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product, [Range(1, 1000)] int Quantity);

    public static async Task<Results<Ok<ShowOrder.Response>, NotFound, ValidationProblem>> Handle(
        Guid id, Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
        if (order is null)
            return TypedResults.NotFound();

        order.Product = input.Product.Trim();
        order.Quantity = input.Quantity;
        await db.SaveChangesAsync(ct);

        return TypedResults.Ok(ShowOrder.Response.From(order));
    }
}
```

`src/Shop/Features/Orders/DeleteOrder.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Orders;

[Endpoint("DELETE", "/orders/{id:guid}")]
[Access(Access.Authenticated)]
public static class DeleteOrder
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Orders.OwnedBy(user).Where(o => o.Id == id).ExecuteDeleteAsync(ct) == 0
            ? TypedResults.NotFound()
            : TypedResults.NoContent();
}
```

### Test the orders

Delete the five generated test files in `tests/Shop.Tests/Features/Orders/`. Add `OrdersTests.cs` there:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Orders;

public class OrdersTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Order(Guid Id, string Product, int Quantity, DateTime CreatedAt, DateTime UpdatedAt);

    private sealed record Page(List<Order> Items, int Total);

    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    private async Task<Order> CreateAsync(HttpClient client, string product = "Tea")
    {
        var response = await client.PostAsJsonAsync(Routes.CreateOrder(), new { product, quantity = 2 });
        Assert.Equal(HttpStatusCode.Created, response.StatusCode);
        return (await response.Content.ReadFromJsonAsync<Order>())!;
    }

    [Fact]
    public async Task The_owner_can_create_read_update_and_delete_an_order()
    {
        var ana = As("ana-crud");
        var created = await CreateAsync(ana);

        Assert.Equal("Tea", (await ana.GetFromJsonAsync<Order>(Routes.ShowOrder(created.Id)))!.Product);

        app.Clock.Advance(TimeSpan.FromMinutes(1));
        var updated = await ana.PutAsJsonAsync(Routes.UpdateOrder(created.Id), new { product = "Coffee", quantity = 3 });
        Assert.Equal(HttpStatusCode.OK, updated.StatusCode);
        var order = (await updated.Content.ReadFromJsonAsync<Order>())!;
        Assert.Equal(("Coffee", 3), (order.Product, order.Quantity));
        Assert.Equal(created.CreatedAt, order.CreatedAt);
        Assert.True(order.UpdatedAt > created.UpdatedAt);

        Assert.Equal(HttpStatusCode.NoContent, (await ana.DeleteAsync(Routes.DeleteOrder(created.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await ana.GetAsync(Routes.ShowOrder(created.Id))).StatusCode);
    }

    [Fact]
    public async Task Another_user_can_neither_see_nor_change_an_order()
    {
        var order = await CreateAsync(As("ana-owner"));
        var bob = As("bob-other");

        Assert.Equal(HttpStatusCode.NotFound, (await bob.GetAsync(Routes.ShowOrder(order.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound,
            (await bob.PutAsJsonAsync(Routes.UpdateOrder(order.Id), new { product = "Stolen", quantity = 1 })).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await bob.DeleteAsync(Routes.DeleteOrder(order.Id))).StatusCode);
        Assert.Equal(0, (await bob.GetFromJsonAsync<Page>(Routes.ListOrders()))!.Total);

        Assert.Equal("Tea", (await As("ana-owner").GetFromJsonAsync<Order>(Routes.ShowOrder(order.Id)))!.Product);
    }

    [Fact]
    public async Task The_list_is_paged()
    {
        var ana = As("ana-paging");
        foreach (var product in new[] { "One", "Two", "Three" })
        {
            await CreateAsync(ana, product);
            app.Clock.Advance(TimeSpan.FromSeconds(1)); // the test clock stands still unless moved
        }

        var first = (await ana.GetFromJsonAsync<Page>($"{Routes.ListOrders()}?page=1&pageSize=2"))!;
        var second = (await ana.GetFromJsonAsync<Page>($"{Routes.ListOrders()}?page=2&pageSize=2"))!;

        Assert.Equal(3, first.Total);
        Assert.Equal(["Three", "Two"], first.Items.Select(o => o.Product));
        Assert.Equal(["One"], second.Items.Select(o => o.Product));
    }

    [Fact]
    public async Task Orders_need_a_signed_in_caller() =>
        Assert.Equal(HttpStatusCode.Unauthorized, (await app.CreateClient().GetAsync(Routes.ListOrders())).StatusCode);

    [Fact]
    public async Task A_bad_order_is_rejected()
    {
        var response = await As("ana-invalid").PostAsJsonAsync(Routes.CreateOrder(), new { product = "", quantity = 0 });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
        var body = await response.Content.ReadAsStringAsync();
        Assert.Contains("\"product\"", body);
        Assert.Contains("\"quantity\"", body);
    }
}
```

`ClientAs` signs a test in without a password. `Routes` is generated from your endpoints. Run the check:

```bash
osfx check
```

In a new app with only these tests, it ends with `osfx check: ok (10 passed, 0 failed)`.

### Try the orders by hand

SQLite never migrates an existing database, so delete the old one first. **This deletes your local data.**

```bash
rm -f src/Shop/shop.db src/Shop/shop.db-*
dotnet run --project src/Shop
```

In another terminal:

```bash
B=https://localhost:7080; H='Content-Type: application/json'
curl --http1.1 -c jar -H "$H" $B/auth/register -d '{"email":"ana@example.com","password":"a long enough password"}'
curl --http1.1 -b jar -H "$H" $B/orders -d '{"product":"Tea","quantity":2}'    # 201
curl --http1.1 -b jar "$B/orders?page=1&pageSize=2"                            # {"items":[...],"page":1,"pageSize":2,"total":1}
curl --http1.1 $B/orders                                                       # 401 unauthenticated
```

The scaffolds are a starting point: they have no `OwnedBy`, and their list isn’t paged. `OwnedBy` is for rows that belong to one person. For rows that belong to an organisation, see [tenancy](guide/tenancy.md).

## If you see

These are the errors you may hit on the way.

| You see | Do |
|---|---|
| `osfx: command not found` | Add it to your PATH (step 1) |
| `curl` rejects the certificate | `dotnet dev-certs https --trust` |
| `401` `unauthenticated` | Pass `-b jar`. If you deleted `shop.db`, register again |
| Register answers `400`, “Email is already registered.” | You have an account. Sign in: the same call to `/auth/login` with `-c jar` |
| `500` `server_error`, and the log says `no such table` or `no such column` | The model changed. Stop the app, delete `src/Shop/shop.db` and `src/Shop/shop.db-*` (local data is lost), start again |
| `'Routes' does not contain a definition for ...` | Fix the `OSFX` error on that endpoint first |
| `error OSFX017 ... touches every user's 'Order'` | Chain `.OwnedBy(user)` |
| The order list test gets the wrong order | The test clock stands still. Call `app.Clock.Advance` between creates |
| `osfx check` fails with `Write this test.` | A generated test file is still there. Delete it |
| `Container runtime 'docker' could not be found` | Start Docker or OrbStack |
| The app logs `The encryption operation failed` after a macOS `curl` call that worked | Add `--http1.1` to `curl` |

More in [Troubleshooting](troubleshooting.md).

## Next

Pick your next job:

- [Change the model](guide/domain-and-data.md#change-the-model): add or rename a column without losing data
- [Upload a file](guide/files.md): attach a receipt to an order
- [Keep users’ data apart](guide/authorization.md#users-own-data)
- [Coding agents](guide/agents.md): let an agent do the next one
- [How Osfx works](concepts.md)
