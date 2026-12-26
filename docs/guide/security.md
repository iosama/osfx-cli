# Security defaults

<!-- description: What an Osfx app protects without extra code: HTTPS, closed endpoints, cross-site checks, CORS, rate limits and secrets. -->

`builder.AddOsfx()` and `app.UseOsfx()` give an API these protections without more code, and a new app calls both. For sign-in, see [Authentication](authentication.md). For permissions, see [Authorization](authorization.md).

## Check the basics

Confirm that an anonymous call is refused. With a new `Shop` app running (`dotnet run --project src/Shop`), run:

```bash
curl -i https://localhost:7080/notes                       # 401 "unauthenticated"
```

## HTTPS

Osfx redirects plain HTTP and hardens responses outside Development:

| | |
|---|---|
| Plain HTTP | Redirected (`307`) wherever the app knows its HTTPS address: locally, and when you set `ASPNETCORE_HTTPS_PORTS` |
| Outside Development | `Strict-Transport-Security` on responses; the sign-in cookie is always `Secure` |
| Health probes | Not redirected |

Behind a proxy that ends TLS, the app can’t redirect. Redirect at the proxy, and configure forwarded headers. To turn all of this off, call `AddOsfx(osfx => osfx.RequireHttps = false)`.

A redirect doesn’t protect what was already sent in clear text, so clients should call `https://` directly.

## Closed unless opened

Every endpoint needs `[Access]`, and endpoints you map yourself also require a signed-in user. So anonymous callers get `401`, not `404`, for routes that don’t exist. Turn that off with `AddOsfx(osfx => osfx.RequireAuthByDefault = false)`.

## Cross-site requests

Osfx refuses cross-site writes with `403 cross_site_request`. .NET 11 judges each request by its `Sec-Fetch-Site` and `Origin` headers but refuses only form posts, so Osfx also refuses other writes. `GET`, `HEAD`, `OPTIONS` and non-browser clients aren’t affected. Opt an endpoint out with `.DisableAntiforgery()` in its [`Configure`](endpoints.md#minimal-api-features) method.

A request with a bearer token (`Authorization: Bearer ...`) skips this check only where [bearer tokens are on](authentication.md) (`Osfx:Auth:Authority` is set). There the token, not the cookie, decides who the caller is, and a browser never adds that header by itself. Anywhere else an `Authorization` header excuses nothing, so Osfx refuses a cross-site `POST` with the session cookie, whatever its headers.

In releases up to 0.6.21-preview, any `Authorization` header skipped the check, valid or not. Keep `Osfx:Cors:Origins` exact either way. A page on another origin has to pass CORS preflight before it can add a header, and only listed origins do. The cookie is also `SameSite=Lax`.

If your own web page gets this error, add its origin to [CORS](#cors).

## CORS

Cross-origin resource sharing (CORS) is closed: Osfx refuses other origins unless you list them (exact origins, no `*`). Development also allows any localhost origin. List yours in `appsettings.json`:

```json
{ "Osfx": { "Cors": { "Origins": ["https://app.example.com"] } } }
```

A page on another origin can read only these response headers: the CORS-safelisted ones, `Location` and `Retry-After`. It can’t read `Idempotency-Replayed`, `Deprecation` or `Sunset`.

## Rate limits

Osfx limits every caller, with a stricter limit for sign-in:

| Limit | Default per minute |
|---|---|
| Every caller (per user, else per address) | 300 |
| Sign-in endpoints (per address, shared among them) | 10 |

Over the limit, callers get `429 rate_limited` with `Retry-After`. Change the limits in [configuration](../reference/configuration.md). [Tests](testing.md) run with limits off.

Put the strict limit on your own endpoints that check a password or send mail:

```csharp
[EnableRateLimiting(OsfxRateLimits.SignIn)]
public static async Task<...> Handle(...)
```

`OsfxRateLimits.Agent` is a per-user limit (20 per minute) for endpoints that run a model.

Each instance counts limits on its own, unless the app has [a shared cache](caching.md): `AddOsfxCache` with a `cache` connection string to Valkey. Then every instance counts in it together, so adding instances doesn’t multiply the limit. If Valkey fails, each instance limits itself until it’s back, so an outage never locks callers out. Set `Osfx:RateLimit:Shared=false` to count per instance anyway.

Behind a reverse proxy, configure forwarded headers **for that proxy only**; trusting them from anyone lets a caller pick their own address.

## Secrets

Osfx keeps passwords and tokens out of logs and responses when you use its types:

- Take passwords and tokens as `Secret<string>`: it prints `[redacted]` and refuses to be serialized. Call `.Reveal()` where you need the value.
- A response that can reach a `Secret<T>`, a `PasswordHash` or an Identity user doesn’t build (`OSFX004`).
- Without Identity, make a hash with `PasswordHash.Create(secret)` and check it with `PasswordHash.Matches(user?.Password, input.Password)`, which takes as long for a missing user.
- To store a hash, save its `Value` string and rebuild it with `PasswordHash.FromStored(value)`, for example in an EF value converter. Osfx ships no converter.

## Other defaults

These are also on:

- Request headers must arrive within 10 seconds, and no `Server` header is sent ([service defaults](aspire.md#service-defaults)).
- Health endpoints and the OpenAPI document are served in Development only.
