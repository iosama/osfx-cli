# Getting started

From nothing to a signed-in, tested feature. About ten minutes.

**You need:** the .NET 11 SDK. For step 6 only: the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.

## 1. Install

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash      # macOS, Linux
irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex             # Windows PowerShell
```

Or, if you prefer a .NET tool:

```bash
dotnet tool install -g Osfx.Cli --prerelease
```

Check it:

```bash
osfx --version
```

## 2. Create an app

```bash
osfx new Shop                       # add --apphost file for a single apphost.cs
cd Shop && git init
osfx check
```

`osfx check` builds, runs the analyzers and the tests, and ends with `osfx check: ok`.

## 3. Look around

```
src/Shop/
  Program.cs                 six lines of wiring
  Data/                      AppDb, AppUser, Note, migrations
  Features/Notes/            CreateNote, ShowNote, ListNotes: one file per endpoint
src/Shop.AppHost/            Postgres, migrations and the API, for `aspire run`
tests/Shop.Tests/            the whole app in memory
```

`osfx map` prints the endpoints and models in a few lines.

## 4. Run it

Local development uses HTTPS too. Once per machine, trust .NET's development certificate:

```bash
dotnet dev-certs https --trust
```

```bash
dotnet run --project src/Shop      # https://localhost:7080, uses SQLite
```

Plain `http://localhost:5080` redirects to HTTPS.

## 5. Call it

In another terminal. `-c` and `-b` keep the sign-in cookie, as a browser would.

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

Stop the previous run, then from the repository root:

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

Try removing `.OwnedBy(user)`: the build fails with `OSFX017`, because that would let anyone delete anyone's note.

Now the test, `tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs`:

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

`ClientAs` signs a test in as anyone without passwords. `Routes.DeleteNote(id)` was generated from the endpoint's route.

## Next

- [How Osfx works](concepts.md)
- [Authentication](guide/authentication.md): password reset, your own mail, Keycloak.
- [Domain and data](guide/domain-and-data.md): change the model and add a migration.
