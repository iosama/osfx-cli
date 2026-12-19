# Getting started

<!-- description: Create a .NET app with Osfx, run it, sign in with curl, and add a tested delete endpoint. -->

From nothing to a signed-in, tested feature. About ten minutes.

**You need:** the [.NET 11 SDK](https://dotnet.microsoft.com/download). For step 6 only: the [Aspire CLI](https://aspire.dev) and Docker or OrbStack.

## 1. Install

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

```bash
osfx new Shop                       # add --apphost file for a single apphost.cs
cd Shop && git init
osfx check
```

`osfx check` builds, runs the analyzers and the tests, and ends with `osfx check: ok`.

## 3. Look around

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

Local development uses HTTPS too. Once per machine, trust .NET's development certificate:

```bash
dotnet dev-certs https --trust
```

```bash
dotnet run --project src/Shop      # https://localhost:7080, uses SQLite
```

Plain `http://localhost:5080` redirects to HTTPS. On Linux, certificate trust is partial; see [Troubleshooting](troubleshooting.md#aspire).

`dotnet run` keeps its data in `src/Shop/shop.db`. It creates that file from your model once and never migrates it. After you change the model, see [Change the model](use-cases/change-the-model.md).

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

It ends with `osfx check: ok`. `ClientAs` signs a test in as anyone without passwords. `Routes.DeleteNote(id)` was generated from the endpoint's route.

To try it by hand, start the app again (step 4) and use an `id` from your list:

```bash
curl -i -b jar -X DELETE https://localhost:7080/notes/<id>      # 204; again: 404
```

## If you see

| You see | Do |
|---|---|
| `osfx: command not found` | Add it to your PATH (step 1) |
| `curl` rejects the certificate | `dotnet dev-certs https --trust` |
| `401` `unauthenticated` | Pass `-b jar`. If you deleted `shop.db`, register again |
| Register answers `400`, "Email is already registered." | You have an account. Sign in: the same call to `/auth/login` with `-c jar` |
| `500` `server_error`, and the log says `no such table` or `no such column` | The model changed. Stop the app, delete `src/Shop/shop.db` and `src/Shop/shop.db-*` (local data is lost), start again |
| `'Routes' does not contain a definition for ...` | Fix the `OSFX` error on that endpoint first |
| `Container runtime 'docker' could not be found` | Start Docker or OrbStack |
| The app logs `The encryption operation failed` after a macOS `curl` call that worked | Add `--http1.1` to `curl` |

More in [Troubleshooting](troubleshooting.md).

## Next

- [Build your first feature](use-cases/first-feature.md): your own entity, with create, read, update, delete and tests.
- [Change the model](use-cases/change-the-model.md): add or rename a column without losing data.
- [Coding agents](guide/agents.md): let an agent do the next one.
- [How Osfx works](concepts.md)
