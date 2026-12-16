# Endpoints

<!-- description: One static class per endpoint: route, access rule, typed results and validation. Built on Minimal APIs, with filters and a Configure hook. -->

```csharp
[Endpoint("POST", "/posts")]
[Access(Access.Authenticated)]
public static class CreatePost
{
    public sealed record Input([Required, StringLength(200)] string Title, [Required] string Body);

    public static async Task<Results<Created<PostResponse>, ProblemHttpResult>> Handle(
        Input input, AppDb db, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    {
        ...
        return TypedResults.Created(Routes.ShowPost(post.Id), PostResponse.From(post));
    }
}
```

## Shape

- A `static class` with exactly one `public static Handle` (OSFX005).
- `[Endpoint(method, route)]` uses normal ASP.NET route templates: `/posts/{id:guid}`, `/files/{*path}`. A [typed id](domain-and-data.md#ids) needs no constraint: `/posts/{id}`.
- The class name is the endpoint's name, OpenAPI operation and `Routes` helper. Names must be unique (OSFX006).
- The namespace's last segment (the feature folder) becomes the OpenAPI tag.

## Access

Every endpoint states who may call it (OSFX001; see [Authorization](authorization.md)):

| Attribute | Meaning |
|---|---|
| `[Access(Access.Anyone)]` | No sign-in |
| `[Access(Access.Authenticated)]` | Any signed-in caller |
| `[Access("PolicyName")]` | An authorization policy you registered |

## Handle parameters

Bound like Minimal APIs: route values by name, the `Input` record from the JSON body, services by type (`DbContext`, `TimeProvider`, `ClaimsPrincipal`, `HttpContext`, `CancellationToken`). Use `TimeProvider`, never `DateTime.Now`.

## Typed URLs

`Routes.<EndpointName>(args)` is generated from each route template, with typed and escaped parameters: `Routes.ShowPost(42)` gives `/posts/42`. Never hard-code paths.

## Validation

Input is validated before `Handle` runs. Failures return 400 with camelCase field errors and `code: invalid`.

1. DataAnnotations attributes, including on positional record parameters.
2. On .NET 11, `AsyncValidationAttribute`s, only if step 1 passed, one at a time (so they can share the request's DbContext).
3. `IValidatableObject.Validate`, or `IAsyncValidatableObject.ValidateAsync` on .NET 11.

Nested objects, collection items and dictionary values are validated too, with keys such as `address.city` and `items[0].name`. Injected services and `IQueryable` values are never walked.

Validators reach services with `context.GetRequiredService<T>()`.

`Handle` must declare typed outcomes (OSFX008). In Development, the API description is served at `/openapi/v1.json`; nested records are named after their endpoint (`CreatePostInput`).

**Use async validation only for facts that can't change before the save:** a remote format check, "this program exists for this merchant". Uniqueness, balances and availability belong in `Handle`, backed by a unique index, the ledger or a concurrency token, because two requests can both pass validation and then both save. See [Results and errors](results-and-errors.md).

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

An endpoint is a normal Minimal API endpoint, so ASP.NET Core's own features work on it. Osfx adds the name, tag, validation and access rule, and leaves the rest to you.

**Attributes on `Handle` become endpoint metadata.** Put them on the method, as with `[EnableRateLimiting]`. We checked `[OutputCache]`, `[EnableCors("name")]` and `[RequestSizeLimit]` (a 413 over the limit, on Kestrel); other attributes that ASP.NET Core turns into endpoint metadata follow the same rule. Attributes on the class are not read.

**Endpoint filters.** Add `IEndpointFilter` classes with `[EndpointFilter<T>]` on the class:

```csharp
[Endpoint("POST", "/posts")]
[Access(Access.Authenticated)]
[EndpointFilter<AuditLog>]
public static class CreatePost { ... }
```

Osfx's validation runs first, so a filter sees input that passed. A request that fails validation never reaches it. Several filters run in the order written. To run a filter before validation, or on every endpoint, use a group:

```csharp
app.MapGroup("").AddEndpointFilter<AuditLog>().MapFeatures();
```

A filter that returns its own result isn't described in the OpenAPI document. Return what `Handle` declares, or add `[Fails]`.

**Anything else: `Configure`.** Features that exist only as builder methods, such as `Accepts<T>()`, `WithOrder()`, `RequireHost()`, `ShortCircuit()`, `DisableAntiforgery()` and `WithMetadata()`, go in an optional `Configure` method on the endpoint class:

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

Take passwords and tokens as `Secret<string>` (prints `[redacted]`, refuses to serialize). Store passwords as `PasswordHash`. A response type that can reach either, or an Identity user, is OSFX004. A user's own rows need [`OwnedBy`](authorization.md#users-own-data).

## Prefixes and versions

One prefix for every endpoint of a project (in a modular monolith, each module sets its own), in any file, above its namespace or first statement:

```csharp
[assembly: RoutePrefix("/api")]   // /posts is served at /api/posts
```

`Routes.ShowPost(id)` includes it. Identity's routes stay under `/auth`.

A version is part of the route. When a change would break callers, add a second endpoint and mark the first:

```csharp
[Endpoint("GET", "/v2/posts/{id}")]            // class ShowPostV2
[Endpoint("GET", "/posts/{id}")]               // class ShowPost, kept as it was

[Deprecated("2026-12-01", Sunset = "2027-06-01")]
public static Task<...> Handle(...)            // on ShowPost
```

The old one keeps answering. The OpenAPI document marks it deprecated, and its responses carry `Deprecation` and `Sunset` headers. Both versions are in one document; Osfx has no header or query-string versioning (use [Asp.Versioning](https://github.com/dotnet/aspnet-api-versioning) if you need that).
