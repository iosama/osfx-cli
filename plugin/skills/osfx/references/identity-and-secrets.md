# Users, access and secrets

- Everything requires sign-in unless `[Access(Access.Anyone)]`. Roles: define a policy, then `[Access("Editor")]`.
- Who is calling: `user.UserId()` (cookie or token). Store it as a string (providers don't all use Guids), no foreign key to the users table.
- A user's own data: the entity is `IOwned` (`OwnerId`). Set `OwnerId = user.UserId()` on create; read and change through `db.Notes.OwnedBy(user)` (OSFX017); remove or update only the row you loaded that way. Someone else's row is a 404; test that with a second user. `[AllOwners]` on `Handle` only for public or admin reads.
- Register, login, logout, password change and reset, two-factor already exist under `/auth/*` when `Program.cs` has `MapOsfxIdentity` (`Osfx.Identity`). Don't write your own. Email confirmation, email change, passkeys and sign-in providers are switched on by configuration (`Osfx:Identity:ConfirmEmailUrl`, `ChangeEmailUrl`, `PasskeyDomain`, `Providers`). `POST /auth/delete-account` exists too: register an `IAccountDeletionHandler` to remove what the user owns.
- The DbContext derives from `OsfxIdentityDbContext<AppUser>` and calls `UseUtcDateTimes().UseGuidKeys()` in `ConfigureConventions`; `AppUser` derives from `OsfxUser`. Mail goes through `IEmailSender<AppUser>`. After-registration work: `OnRegistering` / `OnRegistered` in `AddOsfxIdentity`.
- Tokens for mobile or services come from an identity provider (`Osfx:Auth:Authority`, `Audience`, `RoleClaim`). Never mint tokens from a password.
- Your own endpoint that checks a password or sends mail: `[EnableRateLimiting(OsfxRateLimits.SignIn)]`.
- Other origins go in `Osfx:Cors:Origins`.
- HTTPS everywhere: local URLs are `https://localhost:7080`; don't disable `RequireHttps` or add `AllowHttpAuthority` outside tests.

- Take passwords and tokens as `Secret<string>` in `Input`; call `.Reveal()` only where needed.
- Without Identity, store passwords as `PasswordHash` (`PasswordHash.Create(secret)`, `PasswordHash.Matches(stored, secret)`).
- A response type that can reach a `Secret<T>`, `PasswordHash` or Identity user is OSFX004. Return a DTO without it.
