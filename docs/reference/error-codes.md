# Error codes

<!-- description: Every error code an Osfx app answers, with its HTTP status and when you get it. -->

Every error an Osfx app answers is [`application/problem+json`](https://www.rfc-editor.org/rfc/rfc9457) with a `code`, except on the [Agent Auth protocol endpoints](#agent-auth-errors). Branch on the code, never on the message. Osfx never renames a code.

## Built-in codes

Here’s the shape of an error response, followed by every code:

```json
{ "status": 404, "title": "Not found", "detail": "The resource was not found.", "code": "not_found" }
```

| `code` | Status | When |
|---|---|---|
| `invalid` | 400 | Input failed validation; see `errors` by field |
| `unauthenticated` | 401 | Sign in first |
| `invalid_credentials` | 401 | Wrong email or password (or passkey) |
| `email_not_confirmed` | 401 | Right password, but confirm the email first |
| `two_factor_required` | 401 | Right password; send the two-factor code too |
| `invalid_two_factor_code` | 401 | Wrong two-factor or recovery code |
| `two_factor_already_enabled` | 409 | Turn two-factor off before setting it up again |
| `passkey_limit_reached` | 409 | Remove a passkey first |
| `last_sign_in_method` | 409 | Unlinking would leave no way to sign in |
| `forbidden` | 403 | Signed in, but not allowed |
| `cross_site_request` | 403 | A browser on another site tried to write |
| `not_found` | 404 | No such thing, or not yours |
| `tenant_not_found` | 404 | The route names a tenant that doesn’t exist, is deleted or is suspended ([`[TenantFromRoute]`](../guide/tenancy.md#pages-for-people-who-arent-members)) |
| `tenant_forbidden` | 403 | Not a member of the [tenant](../guide/tenancy.md), or the role is too low |
| `tenant_suspended` | 403 | The tenant is suspended |
| `slug_taken` | 409 | Another tenant has that slug |
| `last_owner` | 409 | A tenant must keep an owner |
| `already_member` | 409 | The invited person is already a member |
| `already_invited` | 409 | That address already has an open invitation |
| `invitation_invalid` | 404 | The invitation is wrong, used, expired or for another email |
| `tenant_limit` | 422 | The person is in as many tenants as they may be |
| `member_limit` | 422 | The tenant has as many members as it may |
| `invitation_limit` | 422 | The tenant has as many open invitations as it may |
| `account_not_deletable` | 409 | Something must be settled before the account can be deleted |
| `method_not_allowed` | 405 | Wrong HTTP method |
| `conflict` | 409 | A conflict without a more specific code |
| `concurrency_conflict` | 409 | Someone else changed it first; reload and retry |
| `unique_conflict` | 409 | Already exists |
| `unsupported_media_type` | 415 | Send JSON |
| `rate_limited` | 429 | Wait for `Retry-After` seconds |
| `api_key_not_allowed` | 403 | This endpoint takes no [API key](../guide/api-keys.md) |
| `api_key_scope` | 403 | The [API key](../guide/api-keys.md) lacks the endpoint’s scope |
| `api_key_limit` | 422 | The tenant has as many [API keys](../guide/api-keys.md) as it may |
| `unknown_scope` | 422 | No endpoint takes a key with that scope |
| `unknown_role` | 422 | Not one of the tenancy roles |
| `agent_passkey_required` | 403 | Approving an [agent](../guide/agent-auth.md) that changes data takes a passkey |
| `agent_proof_failed` | 403 | The passkey or password given to approve an [agent](../guide/agent-auth.md) wasn’t accepted |
| `approval_not_pending` | 409 | The approvals sent to an [agent](../guide/agents-in-app.md) aren’t the ones it is waiting for |
| `thread_too_long` | 409 | An agent conversation reached its size limit: start a new one |
| `agent_busy` | 409 | The agent is still answering in this conversation: send it again after |
| `message_invalid` | 400 | A message to an agent is empty or over 10,000 characters |
| `ai_budget_spent` | 429 | The user or tenant has used the day’s [model tokens](../guide/ai.md#token-budgets) |
| `search_unavailable` | 503 | [Search](../guide/search.md) has no Qdrant configured |
| `ai_unavailable` | 503 | The feature needs a [model](../guide/ai.md) and none is configured |
| `result_too_large` | 422 | A [tool](../guide/tools.md) answered more than a model should read: ask for less |
| `server_error` | 500 | A bug or outage; quote the `traceId` |
| `unavailable` | 503 | A dependency is down |
| `cannot_lock_yourself` | 409 | An [operator](../guide/operator.md) tried to lock their own account |
| `cookie_not_accepted` | 401 | [MCP](../guide/tools.md) takes a token in the `Authorization` header, not a cookie |
| `http_<status>` | that status | A status with no code of its own, such as `http_413` |

## Refused files

A refused upload has its own codes. `IFileStore` returns a `FileRefused` with one of these codes. Your endpoint picks the status. The [file guide](../guide/files.md) uses `422`.

| `code` | When |
|---|---|
| `file_type_not_allowed` | The type isn’t accepted, or the bytes don’t match it |
| `file_too_large` | Over the rules’ size limit |
| `file_empty` | The file has no bytes |
| `file_not_uploaded` | Nothing arrived for a direct upload |
| `file_infected` | The virus scanner found something |

## After signing in with a provider

A failed provider sign-in adds `?error=` to your `returnUrl`, with one of these values:

| `error` | Meaning |
|---|---|
| `account_exists` | That email has an account. Sign in to it, then link the provider |
| `email_not_verified` | The provider didn’t vouch for the email |
| `registration_closed` | Registration is off |
| `already_linked` | That provider account belongs to another user |
| `external_login_failed` | Cancelled, expired, or the account can’t sign in |

## Idempotency codes

Endpoints marked `[Idempotent]` add `idempotency_key_required` and `idempotency_key_invalid` (400), `idempotency_in_progress` and `idempotency_applied` (409) and `idempotency_key_reused` (422). See [safe retries](../guide/results-and-errors.md#safe-retries-idempotency-keys).

## Your own codes

Your own codes (from `Problem.Conflict("hold_expired", ...)` and so on) appear in the OpenAPI document per operation. See [Results and errors](../guide/results-and-errors.md).

## Agent Auth errors

The protocol endpoints under `/agent-auth/` answer `{"error": "...", "message": "..."}` with the codes of the [Agent Auth specification](https://agentauthprotocol.com), not Problem Details.
