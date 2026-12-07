# How Osfx works

Four parts. Nothing happens by reflection scanning or convention you can't see.

| Part | Does |
|---|---|
| **Runtime** (`Osfx`, `Osfx.Identity`, ...) | `AddOsfx()` and `UseOsfx()` configure ASP.NET Core: auth, errors, OpenAPI, CORS, limits. |
| **Source generator** | At build time, turns each `[Endpoint]` class into a normal Minimal API mapping (`app.MapFeatures()`) and a typed URL (`Routes.X()`). |
| **Analyzers** | Turn known mistakes into build errors (`OSFX...`), each saying the fix. |
| **CLI** | `osfx` creates files and keeps build output short. |

## A request

1. Errors, CORS, authentication, rate limiting, cross-site check, authorization, in that order (`app.UseOsfx()`).
2. The input is validated. Invalid: `400` with field errors; `Handle` never runs.
3. `Handle` runs with its parameters bound as in any Minimal API.
4. What it returns is one of the outcomes declared in its signature.

## An app

```
Features/<Area>/    one file per endpoint or message handler
Domain/             aggregates and outcome unions, only where there are real rules
Data/               DbContext and migrations
```

There are no controllers, services-by-default, repositories or mediator. Shared logic is a normal class you write when two features need it.

## Why unions and `Results<...>`

`Handle`'s signature lists every outcome. The compiler checks that each is handled, and the OpenAPI document is built from the same list, so the contract can't drift from the code.

## Leaving the paved road

Osfx doesn't wrap ASP.NET Core. Map any endpoint with `app.MapGet`, add middleware, or configure options as usual. Endpoints you map yourself still require sign-in unless you call `.AllowAnonymous()`.
