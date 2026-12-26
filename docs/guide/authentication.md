# Authentication

<!-- description: Sign users in by cookie with accounts your app keeps, add email, two-factor, passkeys or other providers, and accept tokens from an identity provider. -->

Sign users in by cookie with accounts your app keeps, or accept tokens from an identity provider, a separate service that signs users in. Either way, your endpoints know who’s calling.

Pick a method by who’s calling:

| Caller | Signs in with | Do this |
|---|---|---|
| Your web front end | A cookie | [Your own users](#your-own-users) |
| Mobile apps, services, third parties | A bearer token | [Tokens from an identity provider](#tokens-from-an-identity-provider) |

Both work together. In an app with [tenancy](tenancy.md), a tenant’s own servers and scripts can use [API keys](api-keys.md) instead, with no identity provider.

## Your own users

Your app keeps the accounts and signs users in with a cookie. **You need:** an app from `osfx new Shop` (see [Getting started](../getting-started.md)). It has sign-in already, unless you passed `--without identity` (see [batteries](modules.md)).

1. Run the app.

   ```bash
   dotnet run --project src/Shop      # https://localhost:7080
   ```

2. Register, which also signs you in. `-c` and `-b` keep the cookie, as a browser would.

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

This test registers, logs in and calls a protected endpoint. Save it as `tests/Shop.Tests/Features/Auth/SignInTests.cs` (for an app without tenancy):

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

Run it with the check:

```bash
osfx check
```

In other tests, skip passwords with [`ClientAs`](authorization.md#test-it).

### Common errors

These are the sign-in errors and their causes:

| You see | Cause |
|---|---|
| `401` `invalid_credentials` | Wrong email or password, or the account is locked. The answer is the same on purpose |
| `401` `two_factor_required` | Send `twoFactorCode` or `recoveryCode` with the password |
| `401` `email_not_confirmed` | The user hasn’t opened the confirmation link |
| `400` `invalid`, `errors.password` or `errors.email` | Password shorter than 12 characters, or the email is taken |
| `401` `unauthenticated` on `/auth/forgot-password` | The route doesn’t exist because password reset is off (an unmapped route answers like a protected one). A new app has no mail yet: see [password reset](#password-reset-and-mail) |
| The app won’t start: “…need mail: register an IEmailSender…” | Outside Development and Testing, reset, confirmation and change email need a sender |

### Add it by hand

To add sign-in to an app that doesn’t have it, wire `Osfx.Identity` yourself:

1. Reference the `Osfx.Identity` package.
2. Add your user in `src/Shop/Data/AppUser.cs` and your context in `src/Shop/Data/AppDb.cs`. If you override `OnModelCreating`, call `base.OnModelCreating`.

   ```csharp
   public sealed class AppUser : OsfxUser;   // IdentityUser with a UUIDv7 id
   // OsfxIdentityDbContext sits on OsfxDbContext (Identity tables without IdentityDbContext).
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

All endpoints are under `/auth`; the [identity endpoints reference](../reference/identity-api.md) lists them.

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

Osfx builds on ASP.NET Core Identity, with these choices:

| | |
|---|---|
| Passwords | At least 12 characters, at most 128; no composition rules |
| Lockout | After repeated failures (Identity’s default: 5, for 5 minutes) |
| Failed login | Always the same answer, whether the account is missing, locked or the password wrong |
| Other sessions | End within a minute of a password change or reset |
| Cookie | `HttpOnly`, `SameSite=Lax`; writes are protected from [cross-site requests](security.md#cross-site-requests) |

Osfx never turns a username and password into a token. Issuing tokens is the identity provider’s job, and Microsoft [advises against password-based token endpoints](https://learn.microsoft.com/aspnet/core/security/authentication/configure-jwt-bearer-authentication).

### Change the rules

Pass a callback to `AddOsfxIdentity` to change the defaults:

```csharp
builder.AddOsfxIdentity<AppUser, AppDb>(identity =>
{
    identity.Registration = false;                          // invite only
    identity.Identity = o => o.Password.RequiredLength = 16; // any IdentityOptions
});
```

### Password reset and mail

Password reset needs a way to send mail. `forgot-password` passes a code to your `IEmailSender<AppUser>`, and your front end sends it back to `reset-password` with the new password.

To turn it on in a new app, add the mail battery:

```bash
osfx add mail
```

This adds the [mail battery](mail.md) and removes `identity.PasswordReset = false` from `Program.cs`. Whether a sender is required depends on the environment:

- In Development and Testing without a sender, Osfx writes the code to the log, so you can try it without mail.
- Elsewhere the app **won’t start** until you register a sender, or set `identity.PasswordReset = false`.

If you have a separate notification service, register your own `IEmailSender<AppUser>`. You don’t need `Osfx.Mail` for it:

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

Then register the sender:

```csharp
builder.Services.AddSingleton<IEmailSender<AppUser>, Mail>();
```

Queue the mail inside your sender rather than sending it while the request waits. Otherwise response time can hint at which emails have accounts.

### Email confirmation

Email confirmation makes users prove their address before they sign in.

1. Set your page’s address, in `src/Shop/appsettings.json`:

   ```json
   { "Osfx": { "Identity": { "ConfirmEmailUrl": "https://app.example.com/confirm-email" } } }
   ```

2. Make that page. The link adds `?email=...&code=...`; the page posts both to `/auth/confirm-email`. The [React app](frontend.md) has no page for it, so add one.

Registering now sends the link instead of signing in, and nobody signs in before confirming. `/auth/resend-confirmation` sends another link. Login answers `email_not_confirmed` only to someone who gave the right password. Resetting a password also confirms the address.

**Turning this on for an app with users locks out those who never confirmed, until they do.**

### Change email

Users can move their account to a new address after they confirm it.

1. Set your page’s address:

   ```json
   { "Osfx": { "Identity": { "ChangeEmailUrl": "https://app.example.com/new-email" } } }
   ```

2. A signed-in user posts `newEmail` and their `password` to `/auth/change-email`.
3. Osfx sends a link to the **new** address: your page with `?newEmail=...&code=...`. The page posts both to `/auth/confirm-email-change` while the user is signed in. The React app has no page for it.

Until step 3 nothing changes; afterwards the old address stops signing in. The answer to step 2 is `202` whether or not the new address is free, so nobody can use it to find accounts. Like password reset, this needs mail.

### Delete account

`POST /auth/delete-account` with the `password` deletes the user and signs them out. An account that signs in with a provider only needs no password. The address can register again. Wrong passwords count toward lockout.

Removing what the user owns is your job. Write an `IAccountDeletionHandler` for each kind of data:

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

Write your handler with these rules in mind:

- `CheckAsync` returns a reason to refuse (`409 account_not_deletable`), or `null`. It changes nothing.
- `DeleteAsync` removes the data before Osfx deletes the user. It must be repeatable, because the user tries again if a later step fails.
- `IgnoreQueryFilters()` also reaches soft-deleted rows.

With [tenancy](tenancy.md#when-a-user-deletes-their-account) on, Osfx handles memberships for you.

### Two-factor

A signed-in user turns on two-factor sign-in with an authenticator app:

1. `POST /auth/two-factor/setup` returns `authenticatorUri`. Show it as a QR code.
2. `POST /auth/two-factor/enable` with the `code` from the authenticator returns ten `recoveryCodes`. Show them once.

From then on, login answers `401 two_factor_required` until you send it again with `twoFactorCode` (or `recoveryCode`):

```json
{ "email": "ana@example.com", "password": "...", "twoFactorCode": "123456" }
```

Wrong codes lock the account like wrong passwords do. A password reset doesn’t turn two-factor off. Signing in with a passkey or another provider doesn’t ask for the code.

### Passkeys

Passkeys let users sign in with their device instead of a password.

1. Set the domain your front end and API share (`localhost` in development):

   ```json
   { "Osfx": { "Identity": { "PasskeyDomain": "example.com" } } }
   ```

   You must set it because Osfx won’t guess it from the request, which a caller controls. Osfx accepts a browser origin on that domain **only** if it’s the API itself or listed in `Osfx:Cors:Origins`.

2. In the browser, add a passkey or sign in with one:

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

The device must verify its holder (fingerprint, face or PIN). Changing the password doesn’t remove passkeys, so show users their list (`GET /auth/passkeys`) to review.

### Sign in with another provider

You can add any OpenID Connect provider by configuration.

1. Add it. Keep the secret out of the repository (user secrets, environment variables):

   ```json
   { "Osfx": { "Identity": { "Providers": {
     "google": { "Authority": "https://accounts.google.com", "ClientId": "...", "ClientSecret": "..." }
   } } } }
   ```

2. At the provider, register the redirect URI `https://<your API>/auth/signin/google` (the last part is the name you chose).
3. From your front end, **navigate** to:

   ```
   /auth/external/google?returnUrl=https://app.example.com/welcome
   ```

The browser comes back to `returnUrl` signed in, or with `?error=<code>` (see the [provider sign-in error codes](../reference/error-codes.md#after-signing-in-with-a-provider)). `returnUrl` must be a path or an origin in `Osfx:Cors:Origins`.

Who gets which account:

- Someone who used this provider before: their account.
- Someone new with a **verified** email: a new account. Osfx refuses a provider that doesn’t send `email_verified` here (Microsoft Entra ID is one).
- An email that already has an account: refused (`account_exists`). Matching by email alone would let one party take another’s account. The owner signs in, then visits the same address with `&link=true`.

`GET /auth/external` lists the providers, and `DELETE /auth/external/{provider}` unlinks one. Users created this way have no password until they use “forgot password”.

For a provider without OpenID Connect (GitHub), register the ASP.NET Core handler yourself with `SignInScheme = IdentityConstants.ExternalScheme`. Make it supply `email` and `email_verified` claims, and call `identity.AddExternalProvider("github")`.

Behind a reverse proxy, configure forwarded headers, or the redirect URI will have the wrong host. Osfx’s tests run this flow against Keycloak; other providers are untested.

### Do something when a user registers

Use the registration hooks to run your own code: `OnRegistering` runs before the save and `OnRegistered` after. Both run for provider sign-ups too.

With [messaging](messaging.md), publish in the first and flush in the second. The user and the message then save together or not at all.

Add this to `Program.cs`, with `using Wolverine.EntityFrameworkCore;`, where `UserRegistered` is your own message:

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

To store more about a user, add properties to `AppUser` and a migration. The register endpoint takes only email and password, so collect the rest in your own endpoint afterwards. Never return `AppUser` from an endpoint (`OSFX004`).

## Tokens from an identity provider

Your API can accept bearer tokens that an identity provider issues. **You need:** a provider (Keycloak, Entra ID, Auth0…) and the audience it puts in tokens for your API.

1. Configure, in `src/Shop/appsettings.json`:

   ```json
   { "Osfx": { "Auth": { "Authority": "https://id.example.com/realms/shop", "Audience": "shop-api" } } }
   ```

   `Audience` is required, or your API would accept a token meant for another API.

2. To use the provider’s roles, say where they are:

   | Provider | `Osfx:Auth:RoleClaim` |
   |---|---|
   | Keycloak (realm roles) | `realm_access.roles` |
   | Others | The claim’s name, such as `roles` or `groups` |

3. Check it: call a signed-in endpoint with a token.

   ```bash
   curl -H "Authorization: Bearer $TOKEN" https://localhost:7080/notes
   ```

Osfx checks a request with `Authorization: Bearer` as a token, and anything else as a cookie. For tokens only, use `AddOsfx(osfx => osfx.CookieAuth = false)` and leave out identity.

If tokens don’t work, check these causes:

| You see | Cause |
|---|---|
| The app won’t start: “`Osfx:Auth:Authority` is set, so `Osfx:Auth:Audience` must be set too.” | Add the audience |
| `401` with a token | Wrong issuer or audience, or the token expired |
| `403` with the right role | `RoleClaim` doesn’t point at the roles |

### Keycloak with Aspire

To run Keycloak locally, add `Aspire.Hosting.Keycloak` to the AppHost. Put this **above `AddEFMigrations`** (see [ordering around migrations](aspire.md#order-around-migrations)):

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

To read the caller, take `ClaimsPrincipal user` in `Handle`. This complete endpoint returns the caller’s ID:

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

`UserId()` works for cookies and tokens alike. Store it as text, without a foreign key to your users table: a token’s user may exist only at the provider.

## Before production

Check these points before you go live:

- **Several instances** must share ASP.NET Core [data protection keys](https://learn.microsoft.com/aspnet/core/security/data-protection/configuration/overview), or a cookie from one is rejected by another.
- **Passkeys**: set the real domain; `localhost` is only for development.
- **Mail**: register a sender, or turn password reset off.
- **Not included**: two-factor by SMS or mail.
- Registration says when an email is already taken. If that matters, turn registration off and invite users.

Next: [Authorization](authorization.md).
