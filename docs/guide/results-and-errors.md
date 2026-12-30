# Results and errors

<!-- description: Return 404, 409, 422 and other failures from an endpoint, with stable error codes that clients and OpenAPI can rely on. -->

Return failures as values, each with a stable `code`. Exceptions are for bugs and outages.

**You need:** an app made by `osfx new Shop` and an [endpoint](endpoints.md).

## Return an error

Declare the failures an endpoint can return, then check the response:

1. Declare each outcome in the return type. `src/Shop/Features/Notes/ShowNote.cs` in your app shows the pattern:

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

2. For an error with a code of your own, add `ProblemHttpResult` to the return type. Then return `Problem.Rule("code", "detail")` or `Problem.Conflict("code", "detail")`.

3. Check it. With the app running and a [signed-in cookie jar](endpoints.md#call-it), call a missing note:

   ```bash
   curl -i -b jar https://localhost:7080/notes/00000000-0000-0000-0000-000000000000
   ```

   You get `404` as `application/problem+json`, with `"code":"not_found"`.

## Standard errors

Osfx maps `Error`, a closed set of failures, to ProblemDetails. Build the response with `Problem.*`:

| Helper | Status | `code` |
|---|---|---|
| `Problem.NotFound("note")` | 404 | `not_found` |
| `Problem.Conflict(code, detail)` | 409 | your code |
| `Problem.Rule(code, detail)` | 422 | your code |
| `Problem.Forbidden()` or `Forbidden(detail)` | 403 | `forbidden` |
| `Problem.Forbidden(code, detail)` | 403 | your code |
| `Problem.Unavailable("ledger")` | 503 | `unavailable` |
| `Problem.From(new Error.Invalid(fields))` | 400 | `invalid` |

Osfx also returns these without any code from you:

| When | Answer |
|---|---|
| Validation fails | 400 `invalid` |
| An EF concurrency conflict | 409 `concurrency_conflict` |
| A unique index is violated on save (PostgreSQL or SQLite) | 409 `unique_conflict` |

The last one covers two requests that both pass an “is it taken?” check, so back each such check with a unique index.

**Codes are part of your API.** Use snake_case, and never rename or reuse one. Clients and agents branch on `code`, never on the message.

## Operation outcomes: unions

Give an operation with several outcomes a C# 15 union of case records:

```csharp
public sealed record Captured(HoldCapture Capture, long Remaining);
public sealed record ExceedsRemaining(long Remaining);
public sealed record HoldExpired(DateTime ExpiredAt);
public union CaptureResult(Captured, ExceedsRemaining, HoldExpired);
```

Map the union once, at the HTTP edge, with one arm per case. This upload switches over the union `SaveAsync` returns. It needs `osfx add files` (see [Files](files.md)):

```csharp
var saved = await files.SaveAsync("receipts", content, file.ContentType, FileRules.Pdf(maxBytes: 1024 * 1024), ct);
return saved switch
{
    StoredFile stored => TypedResults.Ok(await ReplaceAsync(order, stored, db, files, ct)),
    FileRefused refused => Problem.Rule(refused.Code, refused.Detail),
};
```

- No `_` or `default` arm (OSFX012). A case you add later then breaks the build where you must handle it.
- Use a switch **expression**. A `switch` statement that returns from each case doesn’t compile (`CS0161`).

The codes here come from a variable, so declare them on `Handle`:

```csharp
[Fails(422, "file_too_large", "file_type_not_allowed", "file_empty", "file_infected")]
```

## Load-or-404: `Result<T>`

Use `Result<T>` when the only failures are standard ones. It’s a value or a standard `Error`:

```csharp
Result<NoteResponse> result = note is null ? (Error)new Error.NotFound("note") : NoteResponse.From(note);
return result.ToHttp();   // 200 with the value, or ProblemDetails
```

## Exceptions

Throw only for bugs and outages, and only Base Class Library (BCL) types (`InvalidOperationException`, `UnreachableException`). Throwing an exception type you defined is OSFX011. Unhandled exceptions become a 500 ProblemDetails with `code` `server_error` and a `traceId`.

## Where checks belong

Put each check where its answer can’t go stale:

| Check | Where |
|---|---|
| Shape and ranges | Validation attributes |
| A fact that can’t change before the save | Async validation |
| Uniqueness, balance, availability, state transitions | An aggregate method or `Handle`, returning a union case |

## Safe retries (idempotency keys)

An idempotency key lets a client safely repeat a `POST` when it lost the answer and can’t tell whether it happened. Set it up in your app:

1. Register the store in `AddAppDb` in `src/Shop/Data/Database.cs`, right before `return builder;`:

   ```csharp
   builder.AddOsfxIdempotency<AppDb>();
   return builder;
   ```

2. Add the store’s table in `AppDb.OnModelCreating`:

   ```csharp
   model.MapOsfxIdempotency();
   ```

3. Add a migration:

   ```bash
   osfx make:migration Idempotency --project src/Shop
   ```

   A local SQLite file doesn’t get the table from a migration. See [Migrations](domain-and-data.md#migrations).

4. Mark the endpoint’s `Handle`:

   ```csharp
   [Idempotent]                    // [Idempotent(Required = true)] refuses requests without a key
   public static async Task<...> Handle(...)
   ```

5. In the client, send a new random key (a UUID) per action, and the same key on a retry:

   ```http
   POST /notes
   Idempotency-Key: 4f0c2b7e-9d1a-4c53-a2a4-8b6b2f1e7c10
   ```

The answer to a repeat depends on what happened the first time:

| The repeat | Answer |
|---|---|
| After a success | The first status, body and `Location`, with `Idempotency-Replayed: true`. Nothing runs |
| While the first still runs | `409 idempotency_in_progress` |
| After the first saved its work but the process died before the answer was kept | `409 idempotency_applied`: nothing runs, and there is no answer to replay, so look up the result |
| With a different body or query | `422 idempotency_key_reused` |
| After a `4xx` or `5xx` | Runs again |
| With a key over 255 characters | `400 idempotency_key_invalid` |
| Without a key, when `Required` | `400 idempotency_key_required` |

Keys have these limits:

- A key belongs to one caller, one route and, with [tenancy](tenancy.md), one tenant. Osfx keeps it for 24 hours. Anonymous callers share one namespace, so there a key must be unguessable.
- To keep answers longer: `builder.AddOsfxIdempotency<AppDb>(o => o.Retention = TimeSpan.FromDays(30))`. The setting applies to keys used from then on, and every kept answer is a row until it expires.
- Only the status, `Content-Type`, `Location` and body are replayed. Don’t use it on endpoints whose answer sets a cookie.
- Osfx saves the answer after your work, but saves a marker for the key in the same transaction as your changes. If the process dies in between, the key is busy for 5 minutes. Then the retry gets `idempotency_applied` instead of doing the work twice.
- The request’s first `SaveChanges` that has something to save writes the marker. A request that changes data another way (`ExecuteUpdate`, another system) has no marker. For money, also pass the key to the system that moves it.
- An exception after you saved counts as a failure, so the retry runs again. Make `SaveChanges` the last step (with the [outbox](messaging.md), messages already go out with it).
- Without the store, the first request to an `[Idempotent]` endpoint fails with `An endpoint is [Idempotent] but there is no store`.
- For a custom store, implement `IIdempotencyStore`.

## The OpenAPI contract

`dotnet build` writes the OpenAPI document to the API’s `obj/` tree and copies it to the [typed client](frontend.md#the-typed-client) folder (default `client/openapi.json`). Regenerating TypeScript is `osfx client` or CI (`osfx check` / `OsfxClientRequired`); a plain build does not run Node unless `osfx.json` sets `"client".generateOnBuild` or you pass `OsfxClientGenerate=true`. It uses [Microsoft.Extensions.ApiDescription.Server](https://learn.microsoft.com/aspnet/core/fundamentals/openapi/aspnetcore-openapi#generate-openapi-documents-at-build-time), which runs `Program.cs` in Development with no server and no background services. `osfx.json` `"openApi".documentName` selects among `AddOpenApi` documents (v1, v2, …).

There might be no database or queue during that run, so put startup work that needs one behind `if (!OsfxBuildTime.IsWritingOpenApi)`. To copy the document somewhere else, set `<OsfxOpenApiFile>path</OsfxOpenApiFile>`. To turn it off, set `<OpenApiGenerateDocumentsOnBuild>false</OpenApiGenerateDocumentsOnBuild>`.

The document (`/openapi/v1.json` in Development) lists, for each operation:

- how to sign in (cookie, and your identity provider when configured), if it needs it;
- every error status as `application/problem+json`, always the one `Problem` schema;
- the `code` values each of those responses can carry, in `x-osfx-error-codes` and the description. The document describes cookie sign-in as `x-osfx-auth`, and tenancy adds `x-osfx-tenant` with the header name.

Osfx adds these responses for you:

| Status and code | On which operations |
|---|---|
| `400 invalid` | With a body, a form, a query or a typed id |
| `401 unauthenticated` | Protected ones |
| `403 forbidden` | With a policy or a role |
| `403 cross_site_request` | Writes, when cookie sign-in is on |
| `409 concurrency_conflict`, `unique_conflict` | Writes |
| `429 rate_limited`, `500 server_error` | All |

The list errs on the side of including, because not every write can conflict.

Osfx reads your own codes from `Problem.Conflict("code", ...)` and the other `Problem.*` calls in `Handle`. Declare the rest with `[Fails]`:

```csharp
[Fails(409, "hold_expired", "already_captured")]
public static Results<Ok<Response>, ProblemHttpResult> Handle(...) => result.ToHttp();
```

**The build does not catch every missing code.** OSFX016 fires when `Handle` returns `ProblemHttpResult`, has no `[Fails]`, and either:

- Has no `Problem.*` call
- Has one whose code isn’t a string literal

A `Handle` with one literal call and also a helper or `ToHttp()` builds clean, but the document misses the other codes. Add `[Fails]` yourself there.

### Generated clients

In a generated client, every error is the same type with a readable `code`. You catch one type:

```csharp
try { var post = await client.Posts[id].GetAsync(); }
catch (Problem problem) when (problem.Code == "not_found") { ... }
```

A C# client generated with [Kiota](https://learn.microsoft.com/openapi/kiota/overview) reads every documented status of every operation. Other generators haven’t been tried, except for TypeScript below.

For TypeScript, the [web app](frontend.md) (`osfx new --frontend react`) generates types from the document with [Hey API](https://heyapi.dev), plus `error-codes.ts`, which turns each response’s `x-osfx-error-codes` into types:

```ts
function message(problem: ProblemFor<"AuthLogin">) {
  switch (problem.code) {            // every documented code, narrowed by status
    case "invalid_credentials": ...
    default: const unhandled: never = problem;   // a code you forgot is a compile error
  }
}
```

A code that an operation doesn’t document, or a misspelled code, doesn’t compile.

Codes aren’t an `enum` in the schema because generators would then make a separate error type per response. Kiota would also drop the code altogether.

### What the caller may do

`GET /auth/capabilities` tells the signed-in caller which policies they pass, in the tenant the request names. It covers each policy an endpoint names (`[Access("tenant:admin")]`):

```json
{ "userId": "...", "roles": [], "policies": { "tenant": true, "tenant:admin": false } }
```

Use it in your user interface to hide what the server would refuse. The server still checks every call. The policy names are properties of the schema, so a generated client can’t misspell one, and a policy that needs a resource (a handler’s own check) isn’t listed.

Send numbers as numbers. Osfx refuses `{"count": "2"}`, so the document can say `integer` rather than “integer or string”.

## Next

[Testing](testing.md) · [Error codes](../reference/error-codes.md)
