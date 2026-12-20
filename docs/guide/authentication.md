# Authentication

<!-- description: Sign users in by cookie with accounts your app keeps, add email, two-factor, passkeys or other providers, and accept tokens from an identity provider. -->

**Goal:** callers sign in, and your endpoints know who they are.

| Caller | Signs in with | Do this |
|---|---|---|
| Your web front end | A cookie | [Your own users](#your-own-users) |
| Mobile apps, services, third parties | A bearer token | [Tokens from an identity provider](#tokens-from-an-identity-provider) |

Both work together. In an app with [tenancy](tenancy.md), a tenant's own servers and scripts can use [API keys](api-keys.md) instead, with no identity provider.

## Your own users

**You need:** an app from `osfx new Shop` (see [Getting started](../getting-started.md)). It has sign-in already. `osfx new --without identity` leaves it out (see [batteries](modules.md)).

1. Run the app.

   ```bash
   dotnet run --project src/Shop      # https://localhost:7080
   ```

2. Register. This also signs you in. `-c` and `-b` keep the cookie, as a browser would.

   ```bash
   curl -c jar -H 'Content-Type: application/json' https://localhost:7080/auth/register \
     -d '{"email":"ana@example.com","password":"a long enough password"}'
   ```

3. Log in later, and ask who you are.

   ```bash
   curl -c jar -H 'Content-Type: application/json' https://localhost:7080/auth/login \
     -d '{"email":"ana@example.com","password":"a long enough password"}'
   curl -b jar https://localhost:7080/auth/me
   ```

   Login answers `204`. `/auth/me` answers your `id`, `email` and `roles`.

4. Require sign-in on an endpoint with `[Access(Access.Authenticated)]`, and [read who is calling](#who-is-calling).

### Check it with a test

`tests/Shop.Tests/Features/Auth/SignInTests.cs` (an app without tenancy):

```csharp
using System.Net;
using System.Net.Http.Json;

namespace Shop.Tests.Features.Auth;

public class SignInTests(TestApp app) : IClassFixture<TestApp>
{
    [Fact]
    public async Task Register_then_log_in_and_call_the_API()
    {
        var account = new { email = "ana@example.com", password = "a long enough password" };
        (await app.CreateClient().PostAsJsonAsync(OsfxIdentityRoutes.Register, account)).EnsureSuccessStatusCode();

        // A new client has no cookie until it logs in.
        var client = app.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(Routes.ListNotes())).StatusCode);
        (await client.PostAsJsonAsync(OsfxIdentityRoutes.Login, account)).EnsureSuccessStatusCode();
        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync(Routes.ListNotes())).StatusCode);
    }
}
```

```bash
osfx check
```

In other tests, skip passwords with [`ClientAs`](authorization.md#test-it).

### Common errors

| You see | Cause |
|---|---|
| `401` `invalid_credentials` | Wrong email or password, or the account is locked. The answer is the same on purpose |
| `401` `two_factor_required` | Send `twoFactorCode` or `recoveryCode` with the password |
| `401` `email_not_confirmed` | The user has not opened the confirmation link |
| `400` `invalid`, `errors.password` or `errors.email` | Password shorter than 12 characters, or the email is taken |
| `401` `unauthenticated` on `/auth/forgot-password` | The route does not exist because password reset is off (an unmapped route answers like a protected one). A new app has no mail yet: see [password reset](#password-reset-and-mail) |
| The app won't start: "...need mail: register an IEmailSender..." | Outside Development and Testing, reset, confirmation and change email need a sender |

### Add it by hand

1. Reference the `Osfx.Identity` package.
2. Add your user in `src/Shop/Data/AppUser.cs` and your context in `src/Shop/Data/AppDb.cs`. If you override `OnModelCreating`, call `base.OnModelCreating`.

   ```csharp
   public sealed class AppUser : OsfxUser;   // IdentityUser with a UUIDv7 id
   public sealed class AppDb(DbContextOptions<AppDb> options) : OsfxIdentityDbContext<AppUser>(options);
   ```

3. Wire it in `Program.cs`:

   ```csharp
   builder.AddOsfx();
   builder.AddOsfxIdentity<AppUser, AppDb>();   // AppDb itself must be registered too
   var app = builder.Build();
   app.UseOsfx();
   app.MapOsfxIdentity<AppUser>();
   ```

4. Add a migration.

   ```bash
   osfx make:migration AddIdentity --project src/Shop
   ```

### What you get

All endpoints are under `/auth`; [the reference](../reference/identity-api.md) lists them.

| You get | When |
|---|---|
| Register, log in, log out, who am I, change password | Always (`Registration = false` removes register) |
| Forgot and reset password | Unless `PasswordReset = false` |
| [Two-factor](#two-factor) with an authenticator app | Always |
| [Email confirmation](#email-confirmation) | `Osfx:Identity:ConfirmEmailUrl` is set |
| [Change email](#change-email) | `Osfx:Identity:ChangeEmailUrl` is set |
| [Delete account](#delete-account) | Unless `AccountDeletion = false` |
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

Osfx never turns a username and password into a token. Microsoft [advises against it](https://learn.microsoft.com/aspnet/core/security/authentication/configure-jwt-bearer-authentication); that is the identity provider's job.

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

To turn it on in a new app:

```bash
osfx add mail
```

This adds the [mail battery](mail.md) and removes `identity.PasswordReset = false` from `Program.cs`.

- In Development and Testing without a sender, the code is written to the log, so you can try it without mail.
- Elsewhere the app **won't start** until you register a sender, or set `identity.PasswordReset = false`.
- A separate notification service: register your own `IEmailSender<AppUser>`. You don't need `Osfx.Mail` for it.

```csharp
using Microsoft.AspNetCore.Identity;
using Shop.Data;

public sealed class Mail(IMyMailClient client) : IEmailSender<AppUser>   // IMyMailClient: your own
{
    public Task SendPasswordResetCodeAsync(AppUser user, string email, string resetCode) =>
        client.Send(email, "Reset your password", $"https://app.example.com/reset-password?email={Uri.EscapeDataString(email)}&code={resetCode}");

    public Task SendConfirmationLinkAsync(AppUser user, string email, string confirmationLink) =>   // confirm and change email
        client.Send(email, "Confirm your email", confirmationLink);

    public Task SendPasswordResetLinkAsync(AppUser user, string email, string resetLink) => Task.CompletedTask;     // not used by Osfx
}
```

```csharp
builder.Services.AddSingleton<IEmailSender<AppUser>, Mail>();
```

Queue the mail inside your sender rather than sending it while the request waits; otherwise response time can hint at which emails have accounts.

### Email confirmation

1. Set your page's address, in `src/Shop/appsettings.json`:

   ```json
   { "Osfx": { "Identity": { "ConfirmEmailUrl": "https://app.example.com/confirm-email" } } }
   ```

2. Make that page. The link adds `?email=...&code=...`; the page posts both to `/auth/confirm-email`. The [React app](frontend.md) has no page for it: add one.

Registering now sends the link instead of signing in, and nobody signs in before confirming. `/auth/resend-confirmation` sends another. Login answers `email_not_confirmed` only to someone who gave the right password. Resetting a password also confirms the address.

Turning this on for an app with users locks out those who never confirmed, until they do.

### Change email

1. Set your page's address:

   ```json
   { "Osfx": { "Identity": { "ChangeEmailUrl": "https://app.example.com/new-email" } } }
   ```

2. A signed-in user posts `newEmail` and their `password` to `/auth/change-email`.
3. A link goes to the **new** address: your page with `?newEmail=...&code=...`. The page posts both to `/auth/confirm-email-change` while the user is signed in. The React app has no page for it.

Until step 3 nothing changes; afterwards the old address stops signing in. The answer to step 2 is `202` whether or not the new address is free, so it can't be used to find accounts. Needs mail, like password reset.

### Delete account

`POST /auth/delete-account` with the `password` deletes the user and signs them out. An account that signs in with a provider only needs no password. The address can register again. Wrong passwords count toward lockout.

What the user owns is yours to remove. Write an `IAccountDeletionHandler` for each kind of data:

```csharp
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

public sealed class DeleteNotesOnAccountDeletion : IAccountDeletionHandler
{
    public Task<string?> CheckAsync(string userId, IServiceProvider services, CancellationToken ct) => Task.FromResult<string?>(null);

    public async Task DeleteAsync(string userId, IServiceProvider services, CancellationToken ct) =>
        await services.GetRequiredService<AppDb>().Notes.IgnoreQueryFilters().Where(n => n.OwnerId == userId).ExecuteDeleteAsync(ct);
}
```

Register it in `Program.cs`, with `using Shop.Features.Notes;`:

```csharp
builder.Services.AddSingleton<IAccountDeletionHandler, DeleteNotesOnAccountDeletion>();
```

- `CheckAsync` returns a reason to refuse (`409 account_not_deletable`), or `null`. It changes nothing.
- `DeleteAsync` removes the data before the user goes. It must be repeatable, because if a later step fails the user tries again.
- `IgnoreQueryFilters()` also reaches soft-deleted rows.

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

1. Set the domain your front end and API share (`localhost` in development):

   ```json
   { "Osfx": { "Identity": { "PasskeyDomain": "example.com" } } }
   ```

   It is required rather than guessed from the request, which a caller controls. A browser origin is accepted if it is on that domain **and** is the API itself or listed in `Osfx:Cors:Origins`.

2. In the browser:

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

Any OpenID Connect provider, by configuration.

1. Add it. Keep the secret out of the repository (user secrets, environment variables):

   ```json
   { "Osfx": { "Identity": { "Providers": {
     "google": { "Authority": "https://accounts.google.com", "ClientId": "...", "ClientSecret": "..." }
   } } } }
   ```

2. At the provider, register the redirect URI `https://<your API>/auth/signin/google` (the last part is the name you chose).
3. Your front end then **navigates** to:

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

`OnRegistering` runs before the save and `OnRegistered` after, for provider sign-ups too. With [messaging](messaging.md), publish in the first and flush in the second; the user and the message are then saved together or not at all.

In `Program.cs`, with `using Wolverine.EntityFrameworkCore;`, where `UserRegistered` is your own message:

```csharp
builder.AddOsfxIdentity<AppUser, AppDb>(identity =>
{
    identity.OnRegistering = async (user, services, ct) =>
        await services.GetRequiredService<IDbContextOutbox<AppDb>>().PublishAsync(new UserRegistered(user.Email!));
    identity.OnRegistered = (user, services, ct) =>
        services.GetRequiredService<IDbContextOutbox<AppDb>>().FlushOutgoingMessagesAsync();
});
```

### More user fields

Add properties to `AppUser` and a migration. The register endpoint takes only email and password; collect the rest in your own endpoint afterwards. Never return `AppUser` from an endpoint (`OSFX004`).

## Tokens from an identity provider

**You need:** a provider (Keycloak, Entra ID, Auth0...) and the audience it puts in tokens for your API.

1. Configure, in `src/Shop/appsettings.json`:

   ```json
   { "Osfx": { "Auth": { "Authority": "https://id.example.com/realms/shop", "Audience": "shop-api" } } }
   ```

   `Audience` is required, or a token meant for another API would be accepted.

2. To use the provider's roles, say where they are:

   | Provider | `Osfx:Auth:RoleClaim` |
   |---|---|
   | Keycloak (realm roles) | `realm_access.roles` |
   | Others | The claim's name, such as `roles` or `groups` |

3. Check it: call a signed-in endpoint with a token.

   ```bash
   curl -H "Authorization: Bearer $TOKEN" https://localhost:7080/notes
   ```

A request with `Authorization: Bearer` is checked as a token; anything else as a cookie. For tokens only, use `AddOsfx(osfx => osfx.CookieAuth = false)` and leave out identity.

| You see | Cause |
|---|---|
| The app won't start: "`Osfx:Auth:Authority` is set, so `Osfx:Auth:Audience` must be set too." | Add the audience |
| `401` with a token | Wrong issuer or audience, or the token expired |
| `403` with the right role | `RoleClaim` doesn't point at the roles |

### Keycloak with Aspire

Add `Aspire.Hosting.Keycloak` to the AppHost. Put this **above `AddEFMigrations`** ([why](aspire.md#order-around-migrations)):

```csharp
var keycloak = builder.AddKeycloak("keycloak").WithRealmImport("./realms");

api.WaitFor(keycloak)
    .WithEnvironment("Osfx__Auth__Authority", ReferenceExpression.Create($"{keycloak.GetEndpoint("http")}/realms/blog"))
    .WithEnvironment("Osfx__Auth__Audience", "blog-api")
    .WithEnvironment("Osfx__Auth__RoleClaim", "realm_access.roles");
```

`./realms` holds your realm export (here a realm named `blog`). Give the realm a test user, and an **audience mapper** naming your API.

`aspire run` serves Keycloak over HTTPS with the development certificate. (`Osfx:Auth:AllowHttpAuthority` is only for a provider without HTTPS, as in tests.)

## Who is calling

Take `ClaimsPrincipal user` in `Handle`. A complete endpoint:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;

namespace Shop.Features.Account;

[Endpoint("GET", "/my-id")]
[Access(Access.Authenticated)]
public static class ShowMyId
{
    public static Ok<string> Handle(ClaimsPrincipal user) => TypedResults.Ok(user.UserId());
}
```

`UserId()` works for cookies and tokens alike. Store it as text, without a foreign key to your users table: a token's user may exist only at the provider.

## Before production

- **Several instances** must share ASP.NET Core [data protection keys](https://learn.microsoft.com/aspnet/core/security/data-protection/configuration/overview), or a cookie from one is rejected by another.
- **Passkeys:** set the real domain; `localhost` is only for development.
- **Mail:** register a sender, or turn password reset off.
- **Not included:** two-factor by SMS or mail.
- Registration says when an email is already taken. If that matters, turn registration off and invite users.

Next: [Authorization](authorization.md).
