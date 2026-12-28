# Endpoints

<!-- description: Add an API endpoint: one static class with a route, an access rule, a validated input and typed results. -->

Add an endpoint: one static class with a route, an access rule and typed results.

**You need** an app made by `osfx new Shop` ([Quickstart](../getting-started.md)). The commands run in the `Shop` folder.

To build a whole resource (entity, migration, create, read, update, delete and tests), follow [build a whole resource](../getting-started.md#build-a-whole-resource).

## Read one

Your app already has this file, `src/Shop/Features/Notes/CreateNote.cs`:

```csharp
using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("POST", "/notes")]
[Access(Access.Authenticated)]
public static class CreateNote
{
    public sealed record Input([Required, StringLength(200)] string Title);

    public static async Task<Created<ShowNote.Response>> Handle(
        Input input, AppDb db, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    {
        var note = new Note { OwnerId = user.UserId(), Title = input.Title.Trim(), CreatedAt = clock.GetUtcNow().UtcDateTime };
        db.Notes.Add(note);
        await db.SaveChangesAsync(ct);

        return TypedResults.Created(Routes.ShowNote(note.Id), new ShowNote.Response(note.Id, note.Title, note.CreatedAt));
    }
}
```

There is nothing to register. `app.MapFeatures()` in `Program.cs` maps every `[Endpoint]` class. A normal build writes that wiring to `obj/<Configuration>/<TFM>/generated/Osfx.Generators/.../OsfxEndpointMappings.g.cs` so you can open it without setting `EmitCompilerGeneratedFiles` yourself. Built-in modules use the same folder for `OsfxModuleWiring.g.cs` (`AddOsfxModules` / `UseOsfxModules`). A modular API also gets `OsfxAppModuleWiring.g.cs` (`AddAppModules` / `UseAppModules`).

## Add your own

Create an endpoint and its test, then run the check.

1. Create the files:

   ```bash
   osfx make:feature Orders/CreateOrder --project src/Shop
   ```

   This writes the endpoint and a test. `--method`, `--route` and `--access` override what the name implies; `--no-test` skips the test. See the [CLI reference](../reference/cli.md).

2. Replace the placeholders. The scaffold has a sample `Input` and `Response`; write your own, and your `Handle`.

3. Write the test. The generated one fails with “Write this test.” until you do.

4. Check:

   ```bash
   osfx check
   ```

## Call it

Run the app and send a request.

```bash
dotnet run --project src/Shop      # https://localhost:7080
```

In another terminal:

```bash
curl -c jar -H 'Content-Type: application/json' https://localhost:7080/auth/register \
  -d '{"email":"ana@example.com","password":"a long enough password"}'                 # 201
curl -b jar -H 'Content-Type: application/json' https://localhost:7080/notes -d '{"title":"Hello"}'   # 201
curl -b jar https://localhost:7080/notes                                              # 200, one item
```

| You get | Meaning |
|---|---|
| `401` `unauthenticated` | No sign-in cookie. Register or log in first |
| `400` `invalid` | The input failed validation; `errors` names the fields |
| `500` `server_error` after a model change | The local SQLite file has the old schema. See [Migrations](domain-and-data.md#migrations) |

## Common build errors

The analyzers catch these while you build.

| Rule | Cause |
|---|---|
| OSFX001 | No `[Access]` |
| OSFX005 | Not a `static class` with exactly one `public static Handle` |
| OSFX006, OSFX007 | Two endpoints with the same class name, or the same method and route, including across modules of a composing API |
| OSFX008 | `Handle` returns `IResult` or `object`. Declare each outcome |
| OSFX017, OSFX038 | An [owned](authorization.md#users-own-data) row is read without `.OwnedBy(user)`, or written without being loaded that way |

All of them: [analyzer rules](../reference/analyzers.md).

## Shape

Every endpoint follows one shape.

- A `static class` with exactly one `public static Handle`.
- `[Endpoint(method, route)]` uses normal ASP.NET route templates: `/orders/{id:guid}`, `/files/{*path}`. A [typed id](domain-and-data.md#ids) needs no constraint: `/posts/{id}`.
- The class name is the endpoint’s name, OpenAPI operation and `Routes` helper. Names must be unique.
- The namespace’s last segment (the feature folder) becomes the OpenAPI tag.

## Access

Every endpoint states who may call it (see [Authorization](authorization.md)):

| Attribute | Meaning |
|---|---|
| `[Access(Access.Anyone)]` | No sign-in |
| `[Access(Access.Authenticated)]` | Any signed-in caller |
| `[Access("PolicyName")]` | An authorization policy you registered |

## Handle parameters

Bound like Minimal APIs: route values by name, the `Input` record from the JSON body, services by type (`DbContext`, `TimeProvider`, `ClaimsPrincipal`, `HttpContext`, `CancellationToken`). Use `TimeProvider`, never `DateTime.Now`.

## Typed URLs

`Routes.<EndpointName>(args)` is generated from each route template, with escaped values: `Routes.ShowOrder(order.Id)`. The same helper is also grouped by feature folder: `Routes.Orders.ShowOrder(order.Id)`. A flat alias is omitted when two endpoints share a short name or the name matches a feature group. Never hard-code paths.

The route constraint sets the parameter type: `int`, `long`, `bool`, `decimal`, `double`, `float`, `guid`, `datetime`, or a typed id. Without one it is a `string`, even if `Handle` takes an `int`: write `{id:int}`. Optional, default and catch-all parameters are optional arguments.

## Validation

Input is validated before `Handle` runs. Failures return 400 with camelCase field errors and `code: invalid`.

1. DataAnnotations attributes, including on positional record parameters.
2. On .NET 11, `AsyncValidationAttribute`s, only if step 1 passed, one at a time (so they can share the request’s DbContext).
3. `IValidatableObject.Validate`, or `IAsyncValidatableObject.ValidateAsync` on .NET 11.

Nested objects, collection items and dictionary values are validated too, with keys such as `address.city` and `items[0].name`. Injected services and `IQueryable` values are never walked.

Validators reach services with `context.GetRequiredService<T>()`.

In Development, the API description is served at `/openapi/v1.json`; nested records are named after their endpoint (`CreateOrderInput`).

**Use async validation only for facts that can’t change before the save:** a remote format check, “this program exists for this merchant”. Uniqueness, balances and availability belong in `Handle`, backed by a unique index or a concurrency token, because two requests can both pass validation and then both save. See [Results and errors](results-and-errors.md).

```csharp
public sealed class KnownProgramAttribute : AsyncValidationAttribute
{
    protected override ValidationResult? IsValid(object? value, ValidationContext context) =>
        throw new InvalidOperationException("Async only.");

    protected override async Task<ValidationResult?> IsValidAsync(object? value, ValidationContext context, CancellationToken ct)
    {
        var db = context.GetRequiredService<ProgramsDb>();
        return await db.Programs.AnyAsync(p => p.Code == (string?)value, ct)
            ? ValidationResult.Success
            : new ValidationResult("Unknown program.", [context.MemberName!]);
    }
}
```

## Minimal API features

An endpoint is a normal Minimal API endpoint, so ASP.NET Core’s own features work on it. Osfx adds the name, tag, validation and access rule, and leaves the rest to you.

**Attributes on `Handle` become endpoint metadata.** Put them on the method, as with `[EnableRateLimiting]`. We checked `[OutputCache]`, `[EnableCors("name")]` and `[RequestSizeLimit]` (a 413 over the limit, on Kestrel); other attributes that ASP.NET Core turns into endpoint metadata follow the same rule. Attributes on the class are not read.

**Endpoint filters.** Add `IEndpointFilter` classes with `[EndpointFilter<T>]` on the class:

```csharp
[Endpoint("POST", "/posts")]
[Access(Access.Authenticated)]
[EndpointFilter<AuditLog>]
public static class CreatePost { ... }
```

Osfx’s validation runs first, so a filter sees input that passed. A request that fails validation never reaches it. Filters run in the order written. To run a filter before validation, or on every endpoint, use a group:

```csharp
app.MapGroup("").AddEndpointFilter<AuditLog>().MapFeatures();
```

A filter that returns its own result isn’t described in the OpenAPI document. Return what `Handle` declares, or add `[Fails]`.

**Anything else: `Configure`.** Features that exist only as builder methods, go in an optional `Configure` method on the endpoint class. Examples are `Accepts<T>()`, `WithOrder()`, `RequireHost()`, `ShortCircuit()`, `DisableAntiforgery()` and `WithMetadata()`:

```csharp
[Endpoint("POST", "/imports")]
[Access(Access.Authenticated)]
public static class ImportCsv
{
    public static void Configure(RouteHandlerBuilder endpoint) =>
        endpoint.Accepts<string>("text/csv").WithOrder(10);

    public static Task<Results<...>> Handle(...) { ... }
}
```

It must be `public static void Configure(RouteHandlerBuilder endpoint)` (OSFX029). Osfx calls it last, after the name, validation, filters and access rule. It may not call `AllowAnonymous()` or `RequireAuthorization()`: who may call an endpoint is stated once, by `[Access]` (OSFX030). Everything it adds is normal ASP.NET Core, so you are responsible for what it does.

**Output caching and CORS policies** need their services and middleware, which you add yourself: `builder.Services.AddOutputCache()` with `app.UseOutputCache()` after `app.UseOsfx()`, and `builder.Services.AddCors(...)` for named policies. If the app calls `AddCors`, `UseOsfx()` adds the CORS middleware even when `Osfx:Cors:Origins` is empty. An endpoint that needs authentication is not output cached unless the policy says so.

## Secrets

Take passwords and tokens as `Secret<string>` (prints `[redacted]`, refuses to serialize). Store passwords as `PasswordHash`. A response type that can reach either, or an Identity user, is OSFX004.

See [Security defaults](security.md#secrets). A user’s own rows need [`OwnedBy`](authorization.md#users-own-data).

## Prefixes and versions

One prefix for every endpoint of a project (in a modular monolith, each module sets its own), in any file, above its namespace or first statement:

```csharp
[assembly: RoutePrefix("/api")]   // /notes is served at /api/notes
```

`Routes.ShowNote(id)` includes it. Identity’s routes stay under `/auth`.

A version is part of the route. When a change would break callers, add a second endpoint and mark the old one:

```csharp
// ShowPost.cs, kept as it was, now marked
[Endpoint("GET", "/posts/{id}")]
public static class ShowPost
{
    [Deprecated("2026-12-01", Sunset = "2027-06-01")]
    public static Task<...> Handle(...)
}

// ShowPostV2.cs, the new shape
[Endpoint("GET", "/v2/posts/{id}")]
public static class ShowPostV2 { ... }
```

The old one keeps answering. The OpenAPI document marks it deprecated, and its responses carry `Deprecation` and `Sunset` headers. Both versions are in one document; Osfx has no header or query-string versioning (use [Asp.Versioning](https://github.com/dotnet/aspnet-api-versioning) if you need that).

## Next

[Results and errors](results-and-errors.md) · [Testing](testing.md)
