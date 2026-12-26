# Users, access and secrets

Docs: https://osfx.dev/docs/guide/authentication, https://osfx.dev/docs/guide/authorization, https://osfx.dev/docs/guide/security

## Roles

```csharp
// Program.cs
builder.Services.AddAuthorizationBuilder()
    .AddPolicy("Editor", p => p.RequireRole("editor"));
```

Then `[Access("Editor")]` on the endpoint.

## Who is calling

- `user.UserId()` (cookie or token) is a string; store it as one, with no foreign key to the users table. Own data: [data](data.md).
- Built-in accounts (`/auth/*`, passkeys, providers, account deletion): the `osfx-identity` skill. Don't write your own.
- Tokens for mobile apps or services come from an identity provider (`Osfx:Auth:Authority`, `Audience`, `RoleClaim`). Never mint tokens from a password.

## Secrets and hardening

- Take passwords and tokens as `Secret<string>` in `Input`; `.Reveal()` only where needed.
- Without Identity: `PasswordHash.Create(secret)` and `PasswordHash.Matches(stored, secret)`.
- A response that can reach a `Secret<T>`, `PasswordHash` or Identity user is OSFX004. Return a DTO.
- Your own endpoint that checks a password or sends mail: `[EnableRateLimiting(OsfxRateLimits.SignIn)]`.
- Other origins: `Osfx:Cors:Origins`.
- Local URLs are `https://localhost:7080`. Don't disable `RequireHttps` or set `AllowHttpAuthority` outside tests and a local provider.
