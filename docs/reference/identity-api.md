# Identity endpoints

<!-- description: Every identity route: method, path, body, success status and failure codes. -->

This reference lists each identity route with its method, path, body, success status and failure codes. `app.MapOsfxIdentity<TUser>()` maps the routes, and your OpenAPI document includes them. Their constants are in `OsfxIdentityRoutes`; to set up sign-in, start with [Authentication](../guide/authentication.md).

## Accounts and passwords

These endpoints register users, sign them in and out, and change or reset passwords.

| Method and path | Needs sign-in | Body | Success | Failures |
|---|---|---|---|---|
| `POST /auth/register` | No | `email`, `password` | `201` account; signs in unless confirmation is on | `400 invalid`, `409 unique_conflict` |
| `POST /auth/login` | No | `email`, `password`, `rememberMe`, `twoFactorCode`, `recoveryCode` (last three optional) | `204`, sets the cookie | `400 invalid`; `401` `invalid_credentials`, `email_not_confirmed`, `two_factor_required`, `invalid_two_factor_code` |
| `POST /auth/logout` | Yes | | `204` | |
| `GET /auth/me` | Yes | | `200` account | |
| `POST /auth/change-password` | Yes | `currentPassword`, `newPassword` | `204` | `400 invalid` |
| `POST /auth/forgot-password` | No | `email` | `202`, whether or not the account exists | `400 invalid` |
| `POST /auth/reset-password` | No | `email`, `code`, `newPassword` | `204` | `400 invalid` |

An account is `{ "id": "...", "email": "...", "roles": [] }`.

## Email confirmation

These endpoints confirm a user’s address. They exist only when `Osfx:Identity:ConfirmEmailUrl` is set.

| Method and path | Needs sign-in | Body | Success | Failures |
|---|---|---|---|---|
| `POST /auth/confirm-email` | No | `email`, `code` | `204` | `400 invalid` |
| `POST /auth/resend-confirmation` | No | `email` | `202`, whether or not the account exists | `400 invalid` |

## Change email

These endpoints move an account to a new address. They exist only when `Osfx:Identity:ChangeEmailUrl` is set.

| Method and path | Needs sign-in | Body | Success | Failures |
|---|---|---|---|---|
| `POST /auth/change-email` | Yes | `newEmail`, `password` | `202`, whether or not the address is free | `400 invalid` |
| `POST /auth/confirm-email-change` | Yes | `newEmail`, `code` | `204` | `400 invalid` |

## Delete account

This endpoint deletes the signed-in user’s account.

| Method and path | Needs sign-in | Body | Success | Failures |
|---|---|---|---|---|
| `POST /auth/delete-account` | Yes | `password` (empty for a provider-only account) | `204` | `400 invalid`, `409 account_not_deletable` |

## Two-factor

These endpoints set up and manage two-factor sign-in with an authenticator app.

| Method and path | Needs sign-in | Body | Success | Failures |
|---|---|---|---|---|
| `GET /auth/two-factor` | Yes | | `200` `{ enabled, recoveryCodesLeft }` | |
| `POST /auth/two-factor/setup` | Yes | | `200` `{ sharedKey, authenticatorUri }` | `409 two_factor_already_enabled` |
| `POST /auth/two-factor/enable` | Yes | `code` | `200` `{ recoveryCodes }` | `400 invalid` |
| `POST /auth/two-factor/disable` | Yes | `code` (authenticator or recovery) | `204` | `400 invalid` |
| `POST /auth/two-factor/recovery-codes` | Yes | `code` | `200` new `{ recoveryCodes }` | `400 invalid` |

## Passkeys

These endpoints manage passkeys and sign users in with them. They exist only when `Osfx:Identity:PasskeyDomain` is set; see the [browser code for passkeys](../guide/authentication.md#passkeys).

| Method and path | Needs sign-in | Body | Success | Failures |
|---|---|---|---|---|
| `GET /auth/passkeys` | Yes | | `200` list of `{ id, name, createdAt }` | |
| `POST /auth/passkeys/options` | Yes | | `200` WebAuthn creation options | |
| `POST /auth/passkeys` | Yes | `credential`, `name` (optional) | `201` the passkey | `400 invalid`, `409 passkey_limit_reached` (20) |
| `DELETE /auth/passkeys/{id}` | Yes | | `204` | `404` |
| `POST /auth/passkeys/login/options` | No | | `200` WebAuthn request options | |
| `POST /auth/passkeys/login` | No | `credential` | `204`, sets the cookie | `401 invalid_credentials` |

## Other providers

These endpoints sign users in with another provider and unlink it. They exist only when you configure a provider; see [signing in with another provider](../guide/authentication.md#sign-in-with-another-provider).

| Method and path | Needs sign-in | Query | Success | Failures |
|---|---|---|---|---|
| `GET /auth/external` | No | | `200` `{ providers }` | |
| `GET /auth/external/{provider}` | Only with `link=true` | `returnUrl`, `link` | `302` to the provider | `400 invalid`, `403 forbidden`, `404` |
| `GET /auth/external/callback` | | Used by the flow itself | `302` to `returnUrl` | `?error=<code>` |
| `DELETE /auth/external/{provider}` | Yes | | `204` | `404`, `409 last_sign_in_method` |

## Responses every endpoint shares

Every endpoint can also answer `401 unauthenticated`, `403 cross_site_request`, `429 rate_limited` and `500 server_error` where they apply. Some endpoints manage the account’s own password, two-factor, passkeys or links. They answer `403 forbidden` to callers with a provider’s token, who have no account here.

Field errors use the request’s names, with one exception. Change-email and delete-account report a wrong `password` as `currentPassword`:

```json
{ "status": 400, "code": "invalid", "errors": { "password": ["Passwords must be at least 12 characters."] } }
```

`identity.Registration = false` removes register. `identity.PasswordReset = false` removes the forgot and reset endpoints.
