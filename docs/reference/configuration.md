# Configuration

<!-- description: Every Osfx setting and connection string with its default, and the options you set in code. -->

Set Osfx options with ordinary ASP.NET Core configuration: `appsettings.json`, or environment variables with `__` for `:` (`Osfx__Cors__Origins__0`). This page lists each setting and connection string, and the options you set in code.

Project-level settings for the CLI and analyzers live in `osfx.json` at the app root: rule severities, `"client".outDir` and companion skills. See [`osfx check`](cli.md#osfx-check) and [analyzer rules](analyzers.md).

In `appsettings.json`, nest your settings under `Osfx`:

```json
{
  "Osfx": {
    "Cors": { "Origins": ["https://app.example.com"] },
    "Mail": { "From": "Shop <no-reply@example.com>" }
  }
}
```

## Settings

Each key has a default, and `none` means you set it to turn the feature on or to meet a requirement:

| Key | Default | What |
|---|---|---|
| `Osfx:AgentAuth:ApprovalUrl` | none | Your page where users approve [agents](../guide/agent-auth.md). Without it no agent can register |
| `Osfx:AgentAuth:Issuer` | none | The app’s public address, for [Agent Auth](../guide/agent-auth.md). Required outside Development |
| `Osfx:AgentAuth:ListCapabilitiesPublicly` | `false` | Lists every capability’s name and description to anyone |
| `Osfx:AgentAuth:SessionMinutes` | `60` | Idle time before an agent expires |
| `Osfx:AgentAuth:MaxHours` | `24` | Longest an agent stays active before it has to come back |
| `Osfx:AgentAuth:AbsoluteDays` | `30` | When an agent is revoked for good |
| `Osfx:Auth:Authority` | none | An OpenID Connect issuer URL. Setting it accepts bearer tokens |
| `Osfx:Auth:Audience` | none | This API’s name in those tokens. Required with `Authority` |
| `Osfx:Auth:RoleClaim` | none | Where the provider puts roles, e.g. `realm_access.roles` |
| `Osfx:Auth:AllowHttpAuthority` | `false` | Allows a provider without HTTPS. Local development only |
| `Osfx:Tools:MaxResultBytes` | `100000` | The most a [tool](../guide/tools.md) may answer. A larger answer is refused as `result_too_large`, or left out when it answers a change that succeeded |
| `Osfx:Identity:ChangeEmailUrl` | none | Your front end’s page that finishes an [email change](../guide/authentication.md#change-email). Setting it adds the change-email endpoints |
| `Osfx:Identity:ConfirmEmailUrl` | none | Your front end’s confirmation page. Setting it requires [confirmed emails](../guide/authentication.md#email-confirmation) |
| `Osfx:Identity:PasskeyDomain` | none | Turns on [passkeys](../guide/authentication.md#passkeys) for this domain |
| `Osfx:Identity:CookieDomain` | none (the exact host) | The domain the sign-in cookie is sent to, so one sign-in covers `acme.example.com` and `www.example.com`. [Tenant subdomains](../guide/frontend.md#tenant-in-the-path-or-the-subdomain) |
| `Osfx:Identity:Providers` | none | [Sign-in providers](../guide/authentication.md#sign-in-with-another-provider) by name, each with `Authority`, `ClientId`, `ClientSecret`, and `AllowHttpAuthority` for local development |
| `Osfx:Cors:Origins` | empty | Exact origins allowed to call from a browser |
| `Osfx:RateLimit:Enabled` | `true` | `OsfxTestApp` sets `false` |
| `Osfx:RateLimit:PerMinute` | `300` | Per user, else per address |
| `Osfx:RateLimit:SignInPerMinute` | `10` | Per address, for sign-in endpoints |
| `Osfx:Ai:Budget:TokensPerUserPerDay` | `200000` | With [token budgets](../guide/ai.md#token-budgets); `0` is no limit |
| `Osfx:Ai:Budget:TokensPerTenantPerDay` | `2000000` | The same, for each tenant; `0` is no limit |
| `Osfx:RateLimit:AgentPerMinute` | `20` | Per user, for exposed [agents](agents.md) and endpoints with `RequireRateLimiting(OsfxRateLimits.Agent)` |
| `Osfx:RateLimit:Shared` | `true` | Count across instances in Valkey when the app has a `cache` connection |
| `Osfx:Jobs:Enabled` | `true` | Scheduled and recurring [jobs](../guide/jobs.md). `OsfxTestApp` sets `false` |
| `Osfx:Seeding:Enabled` | `true` | [Seeders](../guide/testing.md#fake-data-and-seeders), which only ever run in Development |
| `Osfx:Broadcasting:HeartbeatSeconds` | `20` | Quiet seconds before a [stream](../guide/broadcasting.md) sends a heartbeat |
| `Osfx:Operator:SupportCookieDomain` | none | The domain the support-session cookie is sent to, so the tenants’ app sees a session started in the [operator app](../guide/operator.md) |
| `Osfx:Operator:Emails` | none | Who is an [operator](../guide/operator.md): a list of email addresses (or a comma-separated string) |
| `Osfx:Tenancy:AcceptUrl` | none | Where an invited person accepts, with `{token}` in it. See [tenancy](../guide/tenancy.md) |
| `Osfx:Webhooks:DisableAfterDays` | `5` | Days an endpoint may fail every delivery before [webhooks](../guide/webhooks.md#the-delivery-log-and-switching-off) switches it off |
| `Osfx:Webhooks:AllowPrivateNetworks` | `true` in Development and Testing, else `false` | Lets [webhooks](../guide/webhooks.md) go to `http://` and private addresses |
| `Osfx:Mail:From` | `no-reply@localhost` in development | The sender of [mail](../guide/mail.md). Required elsewhere |

## Connection strings

Under `aspire run`, the AppHost sets the ones its resources provide. Set them yourself elsewhere, for example as `ConnectionStrings__mail`.

| Key | Format | Without it |
|---|---|---|
| `ConnectionStrings:<app>db` (`shopdb` for `Shop`) | A Postgres connection string | SQLite |
| `ConnectionStrings:Default` | A SQLite connection string | `Data Source=shop.db` |
| `ConnectionStrings:cache` | A Valkey or Redis address | [Caching](../guide/caching.md) and [broadcasting](../guide/broadcasting.md) stay inside one instance |
| `ConnectionStrings:files` | `Bucket=shop` for Amazon S3, or `Endpoint=...;AccessKey=...;SecretKey=...;Bucket=shop` | Required for [files](../guide/files.md); the app does not start without it |
| `ConnectionStrings:clamav` | A ClamAV daemon, `host:3310` | Files are not [scanned](../guide/files.md#scan-for-viruses) |
| `ConnectionStrings:mail` | `Endpoint=smtp://host:587;Username=...;Password=...` or `smtps://host:465` | Mail is logged in Development and Testing; elsewhere the app does not start |
| `ConnectionStrings:chat` | `Endpoint=...;Deployment=...;Key=...` | [Model calls](../guide/ai.md) answer `ai_unavailable` |
| `ConnectionStrings:embedding` | The same format | [Search](../guide/search.md) has no embedding model |
| `ConnectionStrings:search` | `Endpoint=http://host:6334;Key=...` (Qdrant) | Search answers `search_unavailable` |

`OTEL_EXPORTER_OTLP_ENDPOINT`, the standard OpenTelemetry variable, turns on trace and metric export.

## In code

Set options in `Program.cs` when you want them fixed in code:

```csharp
builder.AddOsfx(osfx =>
{
    osfx.CookieAuth = true;            // false for an API that only takes tokens
    osfx.RequireAuthByDefault = true;  // endpoints without a rule require sign-in
    osfx.RequireHttps = true;          // redirect, HSTS and Secure cookies
});

builder.AddOsfxIdentity<AppUser, AppDb>(identity =>
{
    identity.Registration = true;
    identity.PasswordReset = true;
    identity.AccountDeletion = true;
    identity.Identity = o => o.Password.RequiredLength = 14; // ASP.NET Core's IdentityOptions
});
```

`identity.ConfirmEmailUrl`, `ChangeEmailUrl`, `PasskeyDomain` and `CookieDomain` can be set here too. A value set in code replaces the setting.

Cookie, token and CORS options can be changed with ASP.NET Core’s usual `Configure<TOptions>`.
