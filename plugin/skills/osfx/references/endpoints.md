# Endpoints and errors

Docs: https://osfx.dev/docs/guide/endpoints, https://osfx.dev/docs/guide/results-and-errors

## Change one row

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

## Binding and validation

- Route values bind by name, `Input` from the JSON body, services (DbContext, `TimeProvider`, `ClaimsPrincipal`, `HttpContext`) by type.
- DataAnnotations on positional parameters work; `IValidatableObject` for cross-field rules. Nested objects and list items are validated too (`items[0].name`). Failures are 400 `invalid` with camelCase keys.
- Send numbers as JSON numbers.

## Outcomes and errors

- Failures: `Problem.NotFound(what)`, `Problem.Conflict/Rule/Forbidden(code, detail)`, `Problem.Forbidden()`, `Problem.Unavailable(dependency)`. Return type `ProblemHttpResult`. Codes are snake_case.
- Several outcomes: a union of case records, `public union CaptureResult(Captured, HoldExpired, ExceedsRemaining);`. One `switch` expression, one arm per case, no `_` arm (OSFX012).
- Load-or-404 in a service: `Result<T>` (value or `Error`) and `.ToHttp()`.
- OpenAPI lists codes from `Problem.X("code", ...)` written in `Handle`. For helpers, `Problem.From`, `ToHttp()` or variable codes add `[Fails(409, "code")]` to `Handle` (OSFX016). The build does not catch every case, so add it whenever a code comes from elsewhere.
- Throw only for bugs and outages, with BCL exceptions.
- EF concurrency conflicts become 409 `concurrency_conflict`, unique index violations 409 `unique_conflict`; don't catch them. Back every uniqueness check with a unique index.

## Safe retries

`[Idempotent]` on `Handle` for a POST a client may retry with the same `Idempotency-Key` header. Needs `AddOsfxIdempotency<AppDb>()`, `model.MapOsfxIdempotency()` and a migration. Make `SaveChanges` the last step. Kept 24 hours (`AddOsfxIdempotency<AppDb>(o => o.Retention = ...)`).

## Other ASP.NET features

- Attributes on `Handle` become endpoint metadata (`[OutputCache]`, `[EnableCors("name")]`; register the services and middleware yourself).
- One endpoint's filter: `[EndpointFilter<T>]` on the class, runs after validation, in the order written. All endpoints: `app.MapGroup("").AddEndpointFilter<T>().MapFeatures()`.
- Builder-only features (`Accepts<T>()`, `WithOrder()`, `RequireHost()`, `WithMetadata()`): `public static void Configure(RouteHandlerBuilder endpoint)` (OSFX029). No `AllowAnonymous` or `RequireAuthorization` there (OSFX030).
- A new version is a new class on `/v2/...`; mark the old `Handle` `[Deprecated("yyyy-MM-dd", Sunset = ...)]`. A common prefix is `[assembly: RoutePrefix("/api")]` (one per project), never typed into routes.
