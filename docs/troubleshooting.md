# Troubleshooting

Build errors starting `OSFX` say their own fix; the [rule list](reference/analyzers.md) has them all.

## Building

| Symptom | Cause and fix |
|---|---|
| `osfx new` app can't restore `Osfx` packages | `NU1101` or 401 on restore | A `-daily` version is on the private feed: run the [daily setup](../CONTRIBUTING.md#daily-builds) again to refresh the login. A released version is on NuGet.org: check that your NuGet sources include it (`dotnet nuget list source`). Installing it as a .NET tool needs `--prerelease` |
| Changed Osfx, but the app still behaves the same | NuGet cached the old package of the same version. Delete `osfx*` from your global packages folder (`dotnet nuget locals global-packages --list`) |
| `'Routes' does not contain a definition for ...` | The endpoint lacks `[Access]` or has the wrong shape, so it isn't mapped; fix the `OSFX` error first |
| `NU1008` in a file-based `apphost.cs` | With central package management, `#:package` lines take no version |

## Starting

| Message | Fix |
|---|---|
| `Password reset and email confirmation need mail: register an IEmailSender<...>` | Register a sender, or turn both off. [How](guide/authentication.md#password-reset-and-mail) |
| `Osfx:Identity:Providers:...:ClientId must be set` | Complete the provider's settings |
| `Osfx:Auth:Authority is set, so Osfx:Auth:Audience must be set too` | Set the audience |
| `... has no outbox tables` | Add `model.MapOsfxMessaging()` in `OnModelCreating` |
| `no such table` / `relation does not exist` | SQLite: delete the `.db` file after changing the model. Postgres: add a migration |

## Requests

| Symptom | Likely cause |
|---|---|
| `401` on a route that should be `404` | Anonymous callers aren't told which routes exist |
| `401` with a token | Wrong audience or issuer; the `WWW-Authenticate` header says which. Keycloak needs an audience mapper |
| Signed in, but `[Access("Policy")]` gives `403` | Roles apply from the next sign-in; with a provider, set `Osfx:Auth:RoleClaim` |
| `403 cross_site_request` from your front end | Add its origin to `Osfx:Cors:Origins` |
| The browser blocks the call | Same: the origin isn't listed |
| `404` for your own row in a test | The test client's user id differs from the row's `OwnerId` |
| Passkey rejected | `PasskeyDomain` doesn't match the page's domain, or its origin isn't in `Osfx:Cors:Origins` |
| The provider rejects the redirect URI | Register `https://<your API>/auth/signin/<name>`; behind a proxy, configure forwarded headers |
| `429` in a load test | [Rate limits](guide/security.md#rate-limits) |
| Everyone shares one rate limit in production | Configure forwarded headers for your proxy |
| Signed out after a deploy, or at random with several instances | Share the data protection keys |
| A webhook endpoint is disabled: "The signing secret can no longer be read" | The data protection keys changed. [Keep the keys](guide/webhooks.md#keep-the-keys); the owner registers the endpoint again |

## Aspire

| Symptom | Fix |
|---|---|
| Under `aspire run` the service lacks its connection string, or behaves as in Production | Configure everything [before `AddEFMigrations`](guide/aspire.md#order-around-migrations); we saw it go missing once when it came after |
| `Container runtime 'docker' could not be found` | Start Docker or OrbStack; check that `docker version` answers |
| Postgres rejects the password after recreating the app | An old data volume holds another password. Remove that volume if its data can go |
| Browser or `curl` rejects the certificate | `dotnet dev-certs https --trust`. On Linux, trust support is partial; see [Microsoft's guide](https://learn.microsoft.com/aspnet/core/security/enforcing-ssl) |
| `Failed to determine the https port for redirect` | The app has no HTTPS address; expected behind a TLS-ending proxy. Run with the `https` launch profile locally |
| Signed in over `http://` outside Development, but the next call is `401` | The cookie is `Secure`; use `https://` |
| Port 5000 in use on macOS | AirPlay holds it. Osfx apps use 7080 and 5080 |
