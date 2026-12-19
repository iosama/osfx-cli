# Security defaults

`builder.AddOsfx()` and `app.UseOsfx()` give an API these without more code. Signing in is covered in [Authentication](authentication.md), permissions in [Authorization](authorization.md).

## HTTPS

| | |
|---|---|
| Plain HTTP | Redirected (`307`) wherever the app knows its HTTPS address: locally, and when you set `ASPNETCORE_HTTPS_PORTS` |
| Outside Development | `Strict-Transport-Security` on responses; the sign-in cookie is always `Secure` |
| Health probes | Not redirected |

Behind a proxy that ends TLS, the app can't redirect: do it at the proxy, and configure forwarded headers. To turn all of this off, `AddOsfx(osfx => osfx.RequireHttps = false)`.

A redirect doesn't protect what was already sent in clear text, so clients should call `https://` directly.

## Closed unless opened

Every endpoint needs `[Access]`. Endpoints you map yourself also require a signed-in user. So anonymous callers get `401`, not `404`, for routes that don't exist. Turn that off with `AddOsfx(osfx => osfx.RequireAuthByDefault = false)`.

## Cross-site requests

.NET 11 judges each request by its `Sec-Fetch-Site` and `Origin` headers but refuses only form posts. Osfx also refuses other writes it judges cross-site (`403 cross_site_request`). A request with a bearer token (`Authorization: Bearer ...`) is let through only when [bearer tokens are on](authentication.md); there the token, not the cookie, decides who the caller is. Anywhere else an `Authorization` header excuses nothing. Non-browser clients aren't affected. Opt an endpoint out with `.DisableAntiforgery()`.

## CORS

Other origins are refused unless listed (exact origins, no `*`). Development also allows any localhost origin.

```json
{ "Osfx": { "Cors": { "Origins": ["https://app.example.com"] } } }
```

## Rate limits

| Limit | Default per minute |
|---|---|
| Every caller (per user, else per address) | 300 |
| Sign-in endpoints (per address, shared among them) | 10 |

Over the limit: `429 rate_limited` with `Retry-After`. Change them in [configuration](../reference/configuration.md). Put the strict limit on your own endpoints that check a password or send mail:

```csharp
[EnableRateLimiting(OsfxRateLimits.SignIn)]
public static async Task<...> Handle(...)
```

Limits are counted per instance, unless the app has [a shared cache](caching.md) (`AddOsfxCache` with a `cache` connection string, i.e. Valkey): then every instance counts in it together, so adding instances doesn't multiply the limit. If Valkey fails, each instance limits itself until it is back, so an outage never locks callers out. Set `Osfx:RateLimit:Shared=false` to count per instance anyway. Behind a reverse proxy, configure forwarded headers **for that proxy only**; trusting them from anyone lets a caller pick their own address.

## Secrets

- Take passwords and tokens as `Secret<string>`: it prints `[redacted]` and refuses to be serialized. Call `.Reveal()` where you need the value.
- A response that can reach a `Secret<T>`, a `PasswordHash` or an Identity user doesn't build (`OSFX004`).
- Without Identity, store passwords with `PasswordHash.Create(secret)` and check with `PasswordHash.Matches(user?.Password, input.Password)`, which takes as long for a missing user.

## Also on

- Request headers must arrive within 10 seconds, and no `Server` header is sent ([service defaults](aspire.md#service-defaults)).
- Health endpoints and the OpenAPI document are served in Development only.
