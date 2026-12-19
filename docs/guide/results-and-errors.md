# Results and errors

<!-- description: Return 404, 409, 422 and other failures from an endpoint, with stable error codes that clients and OpenAPI can rely on. -->

Return failures as values, each with a stable `code`. Exceptions are for bugs and outages.

**You need** an app made by `osfx new Shop` and an [endpoint](endpoints.md).

## Return an error

1. Declare each outcome in the return type. `src/Shop/Features/Notes/ShowNote.cs` in your app:

   ```csharp
   using System.Security.Claims;
   using Microsoft.AspNetCore.Http.HttpResults;
   using Microsoft.EntityFrameworkCore;
   using Shop.Data;

   namespace Shop.Features.Notes;

   [Endpoint("GET", "/notes/{id:guid}")]
   [Access(Access.Authenticated)]
   public static class ShowNote
   {
       public sealed record Response(Guid Id, string Title, DateTime CreatedAt);

       // OwnedBy: someone else's note is simply not found.
       public static async Task<Results<Ok<Response>, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
           await db.Notes.OwnedBy(user).Where(n => n.Id == id)
               .Select(n => new Response(n.Id, n.Title, n.CreatedAt)).FirstOrDefaultAsync(ct) is { } note
               ? TypedResults.Ok(note)
               : TypedResults.NotFound();
   }
   ```

2. For an error with a code of your own, add `ProblemHttpResult` to the return type and return `Problem.Rule("code", "detail")` or `Problem.Conflict("code", "detail")`.

3. Check it. With the app running and a signed-in cookie jar ([how](endpoints.md#call-it)):

   ```bash
   curl -i -b jar https://localhost:7080/notes/00000000-0000-0000-0000-000000000000
   ```

   You get `404` as `application/problem+json`, with `"code":"not_found"`.

## Standard errors

`Error` is a closed set Osfx maps to ProblemDetails. `Problem.*` builds the response.

| Helper | Status | `code` |
|---|---|---|
| `Problem.NotFound("note")` | 404 | `not_found` |
| `Problem.Conflict(code, detail)` | 409 | your code |
| `Problem.Rule(code, detail)` | 422 | your code |
| `Problem.Forbidden()` or `Forbidden(detail)` | 403 | `forbidden` |
| `Problem.Forbidden(code, detail)` | 403 | your code |
| `Problem.Unavailable("ledger")` | 503 | `unavailable` |
| `Problem.From(new Error.Invalid(fields))` | 400 | `invalid` |

These come for free:

| When | Answer |
|---|---|
| Validation fails | 400 `invalid` |
| An EF concurrency conflict | 409 `concurrency_conflict` |
| A unique index is violated on save (PostgreSQL or SQLite) | 409 `unique_conflict` |

The last one covers two requests that both pass an "is it taken?" check, so back each such check with a unique index.

**Codes are part of your API.** Use snake_case, and never rename or reuse one. Clients and agents branch on `code`, never on the message.

## Operation outcomes: unions

Give an operation with several outcomes a C# 15 union of case records:

```csharp
public sealed record Captured(HoldCapture Capture, long Remaining);
public sealed record ExceedsRemaining(long Remaining);
public sealed record HoldExpired(DateTime ExpiredAt);
public union CaptureResult(Captured, ExceedsRemaining, HoldExpired);
```

Map it once, at the HTTP edge, with one arm per case. This upload (needs `osfx add files`, see [Files](files.md)) switches over the union `SaveAsync` returns:

```csharp
var saved = await files.SaveAsync("receipts", content, file.ContentType, FileRules.Pdf(maxBytes: 1024 * 1024), ct);
return saved switch
{
    StoredFile stored => TypedResults.Ok(await ReplaceAsync(order, stored, db, files, ct)),
    FileRefused refused => Problem.Rule(refused.Code, refused.Detail),
};
```

- No `_` or `default` arm (OSFX012). A case you add later then breaks the build where it must be handled.
- Use a switch **expression**. A `switch` statement that returns from each case does not compile (`CS0161`).

The codes here come from a variable, so declare them on `Handle`:

```csharp
[Fails(422, "file_too_large", "file_type_not_allowed", "file_empty", "file_infected")]
```

## Load-or-404: `Result<T>`

`Result<T>` is a value or a standard `Error`:

```csharp
Result<NoteResponse> result = note is null ? (Error)new Error.NotFound("note") : NoteResponse.From(note);
return result.ToHttp();   // 200 with the value, or ProblemDetails
```

## Exceptions

Only for bugs and outages, and only BCL types (`InvalidOperationException`, `UnreachableException`). Throwing an exception type you defined is OSFX011. Unhandled exceptions become a 500 ProblemDetails with `code` `server_error` and a `traceId`.

## Where checks belong

| Check | Where |
|---|---|
| Shape and ranges | Validation attributes |
| A fact that can't change before the save | Async validation |
| Uniqueness, balance, availability, state transitions | An aggregate method or `Handle`, returning a union case |

## Safe retries (idempotency keys)

A client that loses the answer to a `POST` can't tell whether it happened. With an idempotency key, it can simply ask again.

1. Register the store in `AddAppDb` in `src/Shop/Data/Database.cs`, just before `return builder;`:

   ```csharp
   builder.AddOsfxIdempotency<AppDb>();
   return builder;
   ```

2. Add its table in `AppDb.OnModelCreating`:

   ```csharp
   model.MapOsfxIdempotency();
   ```

3. Add a migration:

   ```bash
   osfx make:migration Idempotency --project src/Shop
   ```

   A local SQLite file doesn't get the table from a migration. See [Migrations](domain-and-data.md#migrations).

4. Mark the endpoint's `Handle`:

   ```csharp
   [Idempotent]                    // [Idempotent(Required = true)] refuses requests without a key
   public static async Task<...> Handle(...)
   ```

5. The client sends a new random key (a UUID) per action, and the same one on a retry:

   ```http
   POST /notes
   Idempotency-Key: 4f0c2b7e-9d1a-4c53-a2a4-8b6b2f1e7c10
   ```

| The repeat | Answer |
|---|---|
| After a success | The first status, body and `Location`, with `Idempotency-Replayed: true`. Nothing runs |
| While the first still runs | `409 idempotency_in_progress` |
| After the first saved its work but the process died before the answer was kept | `409 idempotency_applied`: nothing runs, and there is no answer to replay, so look up the result |
| With a different body or query | `422 idempotency_key_reused` |
| After a `4xx` or `5xx` | Runs again |
| With a key over 255 characters | `400 idempotency_key_invalid` |
| Without a key, when `Required` | `400 idempotency_key_required` |

Limits:

- A key belongs to one caller, one route and, with [tenancy](tenancy.md), one tenant, and is kept for 24 hours. Anonymous callers share one namespace, so there a key must be unguessable.
- To keep answers longer: `builder.AddOsfxIdempotency<AppDb>(o => o.Retention = TimeSpan.FromDays(30))`. It applies to keys used from then on, and every kept answer is a row until it expires.
- Only the status, `Content-Type`, `Location` and body are replayed. Don't use it on endpoints whose answer sets a cookie.
- The answer is saved after your work, but a marker for the key is saved **with** your changes, in the same transaction. If the process dies in between, the key is busy for 5 minutes, then the retry gets `idempotency_applied` instead of doing the work twice.
- The marker is written by the first `SaveChanges` of the request that has something to save. A request that changes data another way (`ExecuteUpdate`, another system) has no marker. For money, also pass the key to the system that moves it.
- An exception after you saved counts as a failure, so the retry runs again. Make `SaveChanges` the last step (with the [outbox](messaging.md), messages already go out with it).
- Without the store, the first request to an `[Idempotent]` endpoint fails with "An endpoint is [Idempotent] but there is no store".
- For a custom store, implement `IIdempotencyStore`.

## The OpenAPI contract

The document (`/openapi/v1.json` in Development) lists, for each operation:

- how to sign in (cookie, and your identity provider when configured), if it needs it;
- every error status as `application/problem+json`, always the one `Problem` schema;
- the `code` values each of those responses can carry, in `x-error-codes` and the description.

Added for you:

| Status and code | On which operations |
|---|---|
| `400 invalid` | With a body, a form, a query or a typed id |
| `401 unauthenticated` | Protected ones |
| `403 forbidden` | With a policy or a role |
| `403 cross_site_request` | Writes, when cookie sign-in is on |
| `409 concurrency_conflict`, `unique_conflict` | Writes |
| `429 rate_limited`, `500 server_error` | All |

The list errs on the side of including: not every write can really conflict.

Your own codes are read from `Problem.Conflict("code", ...)` and friends written in `Handle`. Declare the rest:

```csharp
[Fails(409, "hold_expired", "already_captured")]
public static Results<Ok<Response>, ProblemHttpResult> Handle(...) => result.ToHttp();
```

**The build does not catch every missing code.** OSFX016 fires when `Handle` returns `ProblemHttpResult` and has no `[Fails]`, and either has no `Problem.*` call or has one whose code isn't a string literal. A `Handle` with one literal call and also a helper or `ToHttp()` builds clean, and the other codes are missing from the document. Add `[Fails]` yourself there.

### Generated clients

Every error is the same type with a readable `code`, so a client catches one thing:

```csharp
try { var post = await client.Posts[id].GetAsync(); }
catch (Problem problem) when (problem.Code == "not_found") { ... }
```

A C# client generated with [Kiota](https://learn.microsoft.com/openapi/kiota/overview) reads every documented status of every operation. Other generators haven't been tried, except for TypeScript below.

**TypeScript.** The [web app](frontend.md) (`osfx new --frontend react`) generates types from the document with [Hey API](https://heyapi.dev), plus `error-codes.ts`, which turns each response's `x-error-codes` into types:

```ts
function message(problem: ProblemFor<"AuthLogin">) {
  switch (problem.code) {            // every documented code, narrowed by status
    case "invalid_credentials": ...
    default: const unhandled: never = problem;   // a code you forgot is a compile error
  }
}
```

A code an operation doesn't document, or a misspelling, doesn't compile.

Why codes aren't an `enum` in the schema: generators then make a separate error type per response, and Kiota drops the code altogether.

### What the caller may do

`GET /auth/capabilities` answers, for the signed-in caller, whether they pass each policy an endpoint names (`[Access("tenant:admin")]`), in the tenant the request names:

```json
{ "userId": "...", "roles": [], "policies": { "tenant": true, "tenant:admin": false } }
```

A user interface uses it to hide what would be refused. The server still checks every call. The policy names are properties of the schema, so a generated client can't misspell one. A policy that needs a resource (a handler's own check) isn't listed.

Numbers must be sent as numbers: `{"count": "2"}` is refused, so the document can say `integer` rather than "integer or string".

## Next

[Testing](testing.md) · [Error codes](../reference/error-codes.md)
