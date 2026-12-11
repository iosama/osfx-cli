# Authentication

Two ways in, usable together:

| Caller | Signs in with | Comes from |
|---|---|---|
| Your web front end | A cookie | `Osfx.Identity`: your app keeps the users |
| Mobile apps, services, third parties | A bearer token | An identity provider (Keycloak, Entra ID, Auth0...) |

In an app with [tenancy](tenancy.md), a tenant's own servers and scripts can use [API keys](api-keys.md) instead, with no identity provider.

Osfx never turns a username and password into a token. Microsoft [advises against it](https://learn.microsoft.com/aspnet/core/security/authentication/configure-jwt-bearer-authentication); that is the identity provider's job.

## Your own users

A new app has this already (`osfx new --without identity` leaves it out; see [batteries](modules.md)). To add it by hand: reference `Osfx.Identity`, then

```csharp
builder.AddOsfx();
builder.AddOsfxIdentity<AppUser, AppDb>();
var app = builder.Build();
app.UseOsfx();
app.MapOsfxIdentity<AppUser>();
```

```csharp
public sealed class AppUser : OsfxUser;   // IdentityUser with a UUIDv7 id
public sealed class AppDb(DbContextOptions<AppDb> o) : OsfxIdentityDbContext<AppUser>(o);  // call base.OnModelCreating
```

Add a migration afterwards. All endpoints are under `/auth`; [the reference](../reference/identity-api.md) lists them.

| You get | When |
|---|---|
| Register, log in, log out, who am I, change and reset password | Always |
| [Two-factor](#two-factor) with an authenticator app | Always |
| [Email confirmation](#email-confirmation) | `Osfx:Identity:ConfirmEmailUrl` is set |
| [Change email](#change-email) | `Osfx:Identity:ChangeEmailUrl` is set |
| [Delete account](#delete-account) | Always (`AccountDeletion = false` turns it off) |
| [Passkeys](#passkeys) | `Osfx:Identity:PasskeyDomain` is set |
| [Sign in with another provider](#sign-in-with-another-provider) | `Osfx:Identity:Providers` lists one |

Built on ASP.NET Core Identity, with these choices:

| | |
|---|---|
| Passwords | At least 12 characters, at most 128; no composition rules |
| Lockout | After repeated failures (Identity's default: 5, for 5 minutes) |
| Failed login | Always the same answer, whether the account is missing, locked or the password wrong |
| Other sessions | End within a minute of a password change or reset |
| Cookie | `HttpOnly`, `SameSite=Lax`; writes are protected from [cross-site requests](security.md#cross-site-requests) |

### Change the rules

```csharp
builder.AddOsfxIdentity<AppUser, AppDb>(identity =>
{
    identity.Registration = false;                          // invite only
    identity.Identity = o => o.Password.RequiredLength = 16; // any IdentityOptions
});
```

### Password reset and mail

`forgot-password` hands a code to your `IEmailSender<AppUser>`. Your front end sends it back to `reset-password` with the new password.

- In Development and Testing, the code is written to the log, so you can try it without mail.
- Elsewhere the app **won't start** until you register a sender, or set `identity.PasswordReset = false`. A new app made without the mail battery has already set that; `osfx add mail` turns reset back on.
- No mail at all, or a separate notification service: set `PasswordReset = false`, or register your own `IEmailSender<AppUser>` that publishes a message or calls that service. You don't need `Osfx.Mail` for either.

```csharp
public sealed class Mail(IMyMailClient client) : IEmailSender<AppUser>
{
    public Task SendPasswordResetCodeAsync(AppUser user, string email, string resetCode) =>
        client.Send(email, "Reset your password", $"https://app.example.com/reset?email={Uri.EscapeDataString(email)}&code={resetCode}");

    public Task SendConfirmationLinkAsync(AppUser user, string email, string confirmationLink) =>   // with email confirmation
        client.Send(email, "Confirm your email", confirmationLink);

    public Task SendPasswordResetLinkAsync(AppUser user, string email, string resetLink) => Task.CompletedTask;     // not used by Osfx
}

builder.Services.AddSingleton<IEmailSender<AppUser>, Mail>();
```

Queue the mail inside your sender rather than sending it while the request waits; otherwise response time can hint at which emails have accounts.

### Email confirmation

```json
{ "Osfx": { "Identity": { "ConfirmEmailUrl": "https://app.example.com/confirm-email" } } }
```

Now registering sends a link instead of signing in, and nobody signs in before confirming. The link is your page with `?email=...&code=...`; the page posts both to `/auth/confirm-email`. `/auth/resend-confirmation` sends another. Login answers `email_not_confirmed` only to someone who gave the right password. Resetting a password also confirms the address.

Turning this on for an app with users locks out those who never confirmed, until they do.

### Change email

```json
{ "Osfx": { "Identity": { "ChangeEmailUrl": "https://app.example.com/new-email" } } }
```

A signed-in user posts `newEmail` and their `password` to `/auth/change-email`. A link goes to the **new** address: your page with `?newEmail=...&code=...`, which posts both to `/auth/confirm-email-change` while the user is signed in. Until then nothing changes; afterwards the old address stops signing in. The answer is `202` whether or not the new address is free, so it can't be used to find accounts. Needs mail, like password reset.

### Delete account

`POST /auth/delete-account` with the `password` (not needed by an account that signs in with a provider only) deletes the user and signs them out. The address can register again. Wrong passwords count toward lockout.

What the user owns is yours to remove. Register an `IAccountDeletionHandler` for each kind of data: `CheckAsync` may refuse (`409 account_not_deletable`, with the reason), then `DeleteAsync` removes the data before the user goes. Handlers must be repeatable, because a later step failing means the user tries again.

```csharp
builder.Services.AddSingleton<IAccountDeletionHandler, DeletePostsOnAccountDeletion>();
```

With [tenancy](tenancy.md#when-a-user-deletes-their-account) on, memberships are handled for you.

### Two-factor

A signed-in user turns it on themselves:

1. `POST /auth/two-factor/setup` returns `authenticatorUri`. Show it as a QR code.
2. `POST /auth/two-factor/enable` with the `code` from the authenticator returns ten `recoveryCodes`. Show them once.

From then on, login answers `401 two_factor_required` until you send it again with `twoFactorCode` (or `recoveryCode`):

```json
{ "email": "ana@example.com", "password": "...", "twoFactorCode": "123456" }
```

Wrong codes lock the account like wrong passwords do. A password reset doesn't turn two-factor off. Signing in with a passkey or another provider doesn't ask for the code.

### Passkeys

```json
{ "Osfx": { "Identity": { "PasskeyDomain": "example.com" } } }
```

The domain your front end and API share (`localhost` in development). It is required rather than guessed from the request, which a caller controls. A browser origin is accepted if it is on that domain **and** is the API itself or listed in `Osfx:Cors:Origins`.

In the browser:

```js
const post = (url, body) => fetch(url, { method: "POST", credentials: "include",
  headers: { "Content-Type": "application/json" }, body: body && JSON.stringify(body) });

// Add a passkey (signed in)
const creation = await (await post("/auth/passkeys/options")).json();
const created = await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(creation) });
await post("/auth/passkeys", { credential: created.toJSON(), name: "My laptop" });

// Sign in with one (no email needed)
const request = await (await post("/auth/passkeys/login/options")).json();
const used = await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(request) });
await post("/auth/passkeys/login", { credential: used.toJSON() });
```

The device must verify its holder (fingerprint, face or PIN). Changing the password doesn't remove passkeys; offer users the list (`GET /auth/passkeys`) so they can.

### Sign in with another provider

Any OpenID Connect provider, by configuration. Keep the secret out of the repository (user secrets, environment variables):

```json
{ "Osfx": { "Identity": { "Providers": {
  "google": { "Authority": "https://accounts.google.com", "ClientId": "...", "ClientSecret": "..." }
} } } }
```

At the provider, register the redirect URI `https://<your API>/auth/signin/google` (the last part is the name you chose). Your front end then **navigates** to:

```
/auth/external/google?returnUrl=https://app.example.com/welcome
```

The browser comes back to `returnUrl` signed in, or with `?error=<code>` ([codes](../reference/error-codes.md#after-signing-in-with-a-provider)). `returnUrl` must be a path or an origin in `Osfx:Cors:Origins`.

Who gets which account:

- Someone who used this provider before: their account.
- Someone new with a **verified** email: a new account. A provider that doesn't send `email_verified` is refused here (Microsoft Entra ID is one).
- An email that already has an account: refused (`account_exists`). Matching by email alone would let one party take another's account. The owner signs in, then visits the same address with `&link=true`.

`GET /auth/external` lists the providers; `DELETE /auth/external/{provider}` unlinks one. Users created this way have no password until they use "forgot password".

For a provider without OpenID Connect (GitHub), register the ASP.NET Core handler yourself with `SignInScheme = IdentityConstants.ExternalScheme`, make it supply `email` and `email_verified` claims, and call `identity.AddExternalProvider("github")`.

Behind a reverse proxy, configure forwarded headers, or the redirect URI will have the wrong host. Osfx's tests run this flow against Keycloak; other providers are untried.

### Do something when a user registers

`OnRegistering` runs before the save and `OnRegistered` after. With [messaging](messaging.md), publish in the first and flush in the second; the user and the message are then saved together or not at all:

```csharp
identity.OnRegistering = async (user, services, ct) =>
    await services.GetRequiredService<IDbContextOutbox<AppDb>>().PublishAsync(new UserRegistered(user.Email!));
identity.OnRegistered = (user, services, ct) =>
    services.GetRequiredService<IDbContextOutbox<AppDb>>().FlushOutgoingMessagesAsync();
```

### More user fields

Add properties to `AppUser` and a migration. The register endpoint takes only email and password; collect the rest in your own endpoint afterwards. Never return `AppUser` from an endpoint (`OSFX004`).

## Tokens from an identity provider

Configuration only:

```json
{ "Osfx": { "Auth": { "Authority": "https://id.example.com/realms/shop", "Audience": "shop-api" } } }
```

`Audience` is required, or a token meant for another API would be accepted. A request with `Authorization: Bearer` is checked as a token; anything else as a cookie. For tokens only, use `AddOsfx(osfx => osfx.CookieAuth = false)` and leave out identity.

To use the provider's roles, say where they are:

| Provider | `Osfx:Auth:RoleClaim` |
|---|---|
| Keycloak (realm roles) | `realm_access.roles` |
| Others | The claim's name, such as `roles` or `groups` |

### Keycloak with Aspire

Add `Aspire.Hosting.Keycloak` to the AppHost. Put this **above `AddEFMigrations`** ([why](aspire.md#order-around-migrations)):

```csharp
var keycloak = builder.AddKeycloak("keycloak").WithRealmImport("./realms");

api.WaitFor(keycloak)
    .WithEnvironment("Osfx__Auth__Authority", ReferenceExpression.Create($"{keycloak.GetEndpoint("http")}/realms/blog"))
    .WithEnvironment("Osfx__Auth__Audience", "blog-api")
    .WithEnvironment("Osfx__Auth__RoleClaim", "realm_access.roles");
```

`aspire run` serves Keycloak over HTTPS with the development certificate. (`Osfx:Auth:AllowHttpAuthority` is only for a provider without HTTPS, as in tests.)

To try it locally, give your Keycloak realm a test user. Keycloak tokens need an **audience mapper** naming your API.

## Who is calling

```csharp
public static Ok<string> Handle(ClaimsPrincipal user) => TypedResults.Ok(user.UserId());
```

`UserId()` works for cookies and tokens alike. Store it as text, without a foreign key to your users table: a token's user may exist only at the provider.

## Before production

- **Several instances** must share ASP.NET Core [data protection keys](https://learn.microsoft.com/aspnet/core/security/data-protection/configuration/overview), or a cookie from one is rejected by another.
- **Passkeys:** set the real domain; `localhost` is only for development.
- **Not included:** account deletion, changing the email address, two-factor by SMS or mail.
- Registration says when an email is already taken. If that matters, turn registration off and invite users.

Next: [Authorization](authorization.md).
