# Results and errors

Expected failures are values, not exceptions. The compiler then shows every place that must handle a new case.

## Operation outcomes: unions

Give an operation with several outcomes a C# 15 union of case records:

```csharp
public sealed record Captured(HoldCapture Capture, long Remaining);
public sealed record ExceedsRemaining(long Remaining);
public sealed record HoldExpired(DateTime ExpiredAt);
public union CaptureResult(Captured, ExceedsRemaining, HoldExpired);
```

Map it once, at the HTTP edge, with one arm per case:

```csharp
return hold.Capture(input.Reference, input.Amount, clock) switch
{
    Captured c          => TypedResults.Ok(HoldResponse.From(hold)),
    ExceedsRemaining e  => Problem.Rule("exceeds_remaining", $"Only {e.Remaining} left."),
    HoldExpired x       => Problem.Rule("hold_expired", $"Expired at {x.ExpiredAt:O}."),
};
```

No `_` or `default` arm (OSFX012). A missing case is a build error.

## Standard errors

`Error` is a closed set Osfx maps to ProblemDetails. `Problem.*` builds the response.

| Helper | Status | `code` |
|---|---|---|
| `Problem.NotFound("hold")` | 404 | `not_found` |
| `Problem.Conflict(code, detail)` | 409 | your code |
| `Problem.Rule(code, detail)` | 422 | your code |
| `Problem.Forbidden()` or `Forbidden(detail)` | 403 | `forbidden` |
| `Problem.Forbidden(code, detail)` | 403 | your code |
| `Problem.Unavailable("ledger")` | 503 | `unavailable` |
| `Problem.From(new Error.Invalid(fields))` | 400 | `invalid` |

Three more come for free: failed validation is 400 `invalid`, an EF concurrency conflict is 409 `concurrency_conflict`, and a unique-index violation on save (PostgreSQL or SQLite) is 409 `unique_conflict`. The last one covers two requests that both pass an "is it taken?" check, so back each such check with a unique index.

**Codes are part of your API.** Use snake_case, and never rename or reuse one. Clients and agents branch on `code`, never on the message.

## Load-or-404: `Result<T>`

```csharp
Result<HoldResponse> result = hold is null ? (Error)new Error.NotFound("hold") : HoldResponse.From(hold);
return result.ToHttp();   // 200 with the value, or ProblemDetails
```

## Exceptions

Only for bugs and outages, and only BCL types (`InvalidOperationException`, `UnreachableException`). Defining and throwing your own exception type is OSFX011. Unhandled exceptions become a 500 ProblemDetails with a `traceId`.

## Where checks belong

| Check | Where |
|---|---|
| Shape and ranges | Validation attributes |
| A fact that can't change before the save | Async validation |
| Uniqueness, balance, availability, state transitions | An aggregate method or `Handle`, returning a union case |

## Safe retries (idempotency keys)

A client that loses the answer to a `POST` can't tell whether it happened. Mark the endpoint and it can simply ask again:

```csharp
[Idempotent]                    // [Idempotent(Required = true)] refuses requests without a key
public static async Task<...> Handle(...)
```

```http
POST /posts
Idempotency-Key: 4f0c2b7e-9d1a-4c53-a2a4-8b6b2f1e7c10
```

Turn it on once, then add a migration (`osfx make:migration Idempotency`):

```csharp
builder.AddOsfxIdempotency<AppDb>();   // next to the context
model.MapOsfxIdempotency();            // in OnModelCreating
```

| The repeat | Answer |
|---|---|
| After a success | The first status, body and `Location`, with `Idempotency-Replayed: true`. Nothing runs |
| While the first still runs | `409 idempotency_in_progress` |
| After the first saved its work but the process died before the answer was kept | `409 idempotency_applied`: nothing runs, and there is no answer to replay, so look up the result |
| With a different body or query | `422 idempotency_key_reused` |
| After a `4xx` or `5xx` | Runs again |

- A key belongs to one caller, one route and, with [tenancy](tenancy.md), one tenant, and is kept for 24 hours (see below). Clients make a new random one (a UUID) per action. Anonymous callers share one namespace, so there a key must be unguessable.
- The answer is saved after your work, but a marker for the key is saved **with** your changes, in the same transaction. If the process dies in between, the key is busy for 5 minutes, and then the retry is refused with `idempotency_applied` instead of doing the work twice. What is lost is only the answer to replay. The marker is written by the first `SaveChanges` of the request that has something to save; a request that changes data some other way (a raw `ExecuteUpdate`, another system) has no marker, so for money also pass the key to the system that moves it.
- An exception after you saved counts as a failure, so the retry runs again. Make `SaveChanges` the last step (with the [outbox](messaging.md), messages already go out with it).
- To keep answers longer, `builder.AddOsfxIdempotency<AppDb>(o => o.Retention = TimeSpan.FromDays(30))`. It applies to keys used from then on, and every kept answer is a row until it expires.
- Don't use it on endpoints whose answer sets a cookie: the cookie isn't replayed.

## The OpenAPI contract

The document (`/openapi/v1.json` in Development) lists, for each operation:

- how to sign in (cookie, and your identity provider when configured), if it needs it;
- every error status as `application/problem+json`, always the one `Problem` schema;
- the `code` values each of those responses can carry, in `x-error-codes` and the description.

Added for you: `400 invalid` (anything with a body or query), `401`/`403` (protected operations), `409` (writes), `429`, `500`. The list errs on the side of including: not every write can really conflict.

Your own codes are read from `Problem.Conflict("code", ...)` and friends written in `Handle`. Declare the rest (OSFX016):

```csharp
[Fails(409, "hold_expired", "already_captured")]
public static Results<Ok<Response>, ProblemHttpResult> Handle(...) => result.ToHttp();
```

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
