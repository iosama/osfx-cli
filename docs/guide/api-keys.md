# API keys

A tenant's own server, script or CI job calls your app with a key its managers make. A key reaches only what you open to keys.

```sh
osfx add api-keys        # adds tenancy too, if missing
```

That adds the package, the migration and these lines:

```csharp
builder.AddOsfxApiKeys<AppDb>();
// ...
app.MapOsfxApiKeys<AppDb>();
// and in AppDb.OnModelCreating
model.MapOsfxApiKeys();
```

## Open an endpoint to keys

```csharp
[Endpoint("POST", "/orders")]
[Access("tenant")]
[ApiKey("orders:write")]
public static class CreateOrder
```

**Without `[ApiKey]` no key can call an endpoint**, whatever its `[Access]` says: sign-in and account routes, `/tenants`, hubs and `/mcp` included. The scope is a name you choose. A key holds some scopes, and needs the endpoint's one. `[ApiKey]` on `[Access(Access.Anyone)]` is a build error (OSFX034).

The OpenAPI document shows which operations take a key, and with which scope.

## What a key is

- **It belongs to the tenant**, not to who made it, and keeps working when they leave. Every query is kept to that tenant, and `X-Tenant` is not needed. A suspended or deleted tenant's keys are refused.
- **It has a role there**, the lowest unless asked for more, and never more than its maker's. `[Access("tenant:admin")]` applies to it as to a member.
- **It is not a user.** `user.IsApiKey()` is true, and `user.UserId()` is the key's id (`key_...`): don't look it up as a person. Rate limits and [idempotency keys](endpoints.md) count per key. So **rows owned by a person are not a key's**: `OwnedBy(user)` matches only what the key itself made. For an endpoint keys use, decide by tenant and role instead.
- **Only its hash is stored.** The key is sent once, when it is made.

## Manage keys

Managers use these, or the **API keys** page that a multi-tenant [web app](frontend.md) shows once the app has keys. A key, an agent or an operator on a support visit may not.

| Request | Does |
|---|---|
| `GET /tenant/api-keys` | The tenant's keys: name, role, scopes, who made it, expiry, last use |
| `GET /tenant/api-keys/scopes` | The scopes your endpoints name |
| `POST /tenant/api-keys` | `{ "name", "scopes", "role"?, "expiresInDays"? }`; answers with the key |
| `DELETE /tenant/api-keys/{id}` | Revokes it at once; not a key with a role above yours |

The caller sends it as `Authorization: Bearer key_...`. A wrong, revoked or expired key is `401`; an endpoint that doesn't take keys, `403 api_key_not_allowed`; a missing scope, `403 api_key_scope`.

## Not here

Personal access tokens, keys in apps without tenants, keys over MCP, per-key rate limits.
