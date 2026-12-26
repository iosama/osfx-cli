# Authorization

<!-- description: Say who may call each endpoint, require a role, and keep each user's rows to themselves. The build checks it, and a test proves it. -->

Every endpoint declares who may call it with `[Access]`, and `.OwnedBy(user)` keeps each user’s rows to that user. The build checks both, and a test proves them.

**Goal:** only the right people call an endpoint, and each user sees only their own rows.

**You need:** an app from `osfx new Shop` (see [Getting started](../getting-started.md)). It has the `Note` entity used below.

## Every endpoint says who may call it

Put `[Access]` on each endpoint class to name its callers:

| Attribute | Who |
|---|---|
| `[Access(Access.Anyone)]` | Anyone |
| `[Access(Access.Authenticated)]` | Any signed-in caller |
| `[Access("PolicyName")]` | Callers who pass that policy |

If you leave it out, the build fails with `OSFX001`. With [tenancy](tenancy.md), `[Access("tenant")]` means a member of the tenant, and `[Access("tenant:admin")]` an admin or above.

A caller who isn’t signed in gets `401`. A signed-in caller who fails the policy gets `403`.

## Roles and policies

To limit an endpoint to a role, register a policy, name it on the endpoint and give users the role:

1. Register the policy in `src/Shop/Program.cs`, above `var app = builder.Build();`. Policies are plain ASP.NET Core:

   ```csharp
   builder.Services.AddAuthorizationBuilder()
       .AddPolicy("Editor", p => p.RequireRole("editor"));
   ```

2. Name it on the endpoint class, in place of `[Access(Access.Authenticated)]`:

   ```csharp
   [Access("Editor")]
   ```

3. Give a user the role. With your own users, the role types are `OsfxRole` and your `AppUser`:

   ```csharp
   // using Microsoft.AspNetCore.Identity;
   await using var scope = app.Services.CreateAsyncScope();
   var roles = scope.ServiceProvider.GetRequiredService<RoleManager<OsfxRole>>();
   var users = scope.ServiceProvider.GetRequiredService<UserManager<AppUser>>();

   await roles.CreateAsync(new OsfxRole("editor"));
   var user = await users.FindByEmailAsync("ana@example.com");
   await users.AddToRoleAsync(user!, "editor");
   ```

   In this sample, `app` is the running app, as in a test. In your own code, inject `RoleManager<OsfxRole>` and `UserManager<AppUser>`, for example into a development [seeder](testing.md). The role applies from the user’s next sign-in.

With an identity provider, roles come from the token. Set [`Osfx:Auth:RoleClaim`](authentication.md#tokens-from-an-identity-provider) and skip step 3.

## Users’ own data

Without an ownership check, `DELETE /notes/42` deletes note 42 for whoever asks. Mark owned rows, set the owner and narrow your queries.

1. Mark rows that belong to someone with `IOwned`. The new app’s `Note` already does:

   ```csharp
   public sealed class Note : IOwned
   {
       public Guid Id { get; init; } = Guid.CreateVersion7();
       /// <summary>The owner's user id. Not a foreign key: it may come from an identity provider.</summary>
       public required string OwnerId { get; set; }
       public required string Title { get; set; }
       public DateTime CreatedAt { get; set; }
   }
   ```

2. Set the owner when you create. `CreateNote.cs` has this line:

   ```csharp
   var note = new Note { OwnerId = user.UserId(), Title = input.Title.Trim(), CreatedAt = clock.GetUtcNow().UtcDateTime };
   ```

3. Narrow with `.OwnedBy(user)` when you read or change. A complete endpoint, `src/Shop/Features/Notes/DeleteNote.cs`:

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

Someone else’s note is then not found (`404`), which doesn’t reveal that it exists.

### The build checks it

The analyzer catches owned rows that an endpoint reaches without the owner. If you remove `.OwnedBy(user)`, the build fails:

```text
error OSFX017: Endpoint 'DeleteNote' touches every user's 'Note'. Chain .OwnedBy(user), or put [AllOwners] on Handle if that is meant.
```

`OSFX038` fires when you remove, update or attach a row the endpoint didn’t load through `.OwnedBy(user)`. An example is a row built from the caller’s id. Load the row first:

```csharp
var order = await db.Orders.OwnedBy(user).FirstOrDefaultAsync(o => o.Id == id, ct);
if (order is null)
    return TypedResults.NotFound();

db.Remove(order);
await db.SaveChangesAsync(ct);
```

(`Order` stands for any `IOwned` entity of yours.)

When you mean to reach everyone’s rows, say so on `Handle`:

```csharp
[AllOwners]   // public posts, admin screens
```

`[AllOwners]` turns off the check for reads **and** writes in that endpoint. If it changes rows, check the caller yourself. `osfx check` lists every place that uses it.

### What the rule doesn’t see

The ownership rules don’t check these:

- Navigation properties (`db.Folders.Include(f => f.Notes)`).
- Code outside endpoint and tool classes: helpers, message handlers, jobs.
- Raw SQL.
- The `OwnerId` you set on a new row.

For sharing and teams, where an owner isn’t enough, write the condition in your query or use ASP.NET Core’s [resource-based authorization](https://learn.microsoft.com/aspnet/core/security/authorization/resourcebased).

## Test it

Prove ownership with a second user, who must get `404`. Save this test as `tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs`:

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

Run the check:

```bash
osfx check
```

It ends with `osfx check: ok`.

For a policy, sign the test caller in with the role:

```csharp
var editor = app.ClientAs((ClaimTypes.NameIdentifier, "bo"), (ClaimTypes.Role, "editor"));
```

Test that a caller without the role gets `403`.

## Common errors

Match the status or rule ID you see to its cause:

| You see | Cause |
|---|---|
| `OSFX001` at build | An endpoint has no `[Access]` |
| `OSFX017` at build | Owned rows read without `.OwnedBy(user)` |
| `OSFX038` at build | An owned row written that wasn’t loaded through `.OwnedBy(user)` |
| `401` `unauthenticated` | No sign-in cookie or token |
| `403` | Signed in, but the policy said no. A new role needs a new sign-in |
| `404` for your own row | It was created with a different `OwnerId` |

Next: [Testing](testing.md).
