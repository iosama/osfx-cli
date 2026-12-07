# Authorization

## Every endpoint says who may call it

| Attribute | Who |
|---|---|
| `[Access(Access.Anyone)]` | Anyone |
| `[Access(Access.Authenticated)]` | Any signed-in caller |
| `[Access("PolicyName")]` | Callers who pass that policy |

Leaving it out is a build error (`OSFX001`).

## Roles and policies

Policies are plain ASP.NET Core:

```csharp
builder.Services.AddAuthorizationBuilder()
    .AddPolicy("Editor", p => p.RequireRole("editor"));
```

```csharp
[Access("Editor")]
```

With your own users, assign roles through Identity (they apply from the next sign-in):

```csharp
await roles.CreateAsync(new IdentityRole("editor"));   // RoleManager<IdentityRole>
await users.AddToRoleAsync(user, "editor");            // UserManager<AppUser>
```

With an identity provider, set [`Osfx:Auth:RoleClaim`](authentication.md#tokens-from-an-identity-provider).

## Users' own data

The most common API hole: `GET /notes/42` returns note 42 to whoever asks. Mark rows that belong to someone:

```csharp
public sealed class Note : IOwned
{
    public Guid Id { get; init; } = Guid.CreateVersion7();
    public required string OwnerId { get; set; }
    ...
}
```

Set the owner when you create, and narrow when you read or change:

```csharp
db.Notes.Add(new Note { OwnerId = user.UserId(), ... });

var note = await db.Notes.OwnedBy(user).FirstOrDefaultAsync(n => n.Id == id, ct);
```

Someone else's note is then **not found** (`404`), which doesn't reveal that it exists.

An endpoint that touches `db.Notes` without `.OwnedBy(user)` doesn't build (`OSFX017`). When reading everyone's rows is the point, say so:

```csharp
[AllOwners]   // public posts, admin screens
public static async Task<Ok<...>> Handle(AppDb db, ...) { ... }
```

`[AllOwners]` is about reading. If an endpoint with it also changes rows, check the caller yourself.

### What the rule doesn't see

- Navigation properties (`db.Folders.Include(f => f.Notes)`).
- Code outside endpoint classes: helpers, message handlers, jobs.
- Raw SQL.

For sharing and teams, where "owner" isn't enough, write the condition in your query or use ASP.NET Core's [resource-based authorization](https://learn.microsoft.com/aspnet/core/security/authorization/resourcebased).

## Test it

```csharp
var alice = app.ClientAs((ClaimTypes.NameIdentifier, "alice"));
var editor = app.ClientAs((ClaimTypes.NameIdentifier, "bo"), (ClaimTypes.Role, "editor"));
```

Always test that a second user gets `404`.
