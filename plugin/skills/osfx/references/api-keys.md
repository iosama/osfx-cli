# API keys

Docs: https://osfx.dev/docs/guide/api-keys, https://osfx.dev/docs/use-cases/customer-api

A tenant's machines call your app. `osfx add api-keys` (adds tenancy and the migration). Don't write your own.

```csharp
[Endpoint("POST", "/orders")]
[Access("tenant")]
[ApiKey("orders:write")]        // opens this endpoint to keys with that scope
public static class CreateOrder
{
    public sealed record Input([Required, StringLength(200)] string Product);

    public static async Task<Created> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var order = new Order { CreatedBy = user.UserId(), Product = input.Product };
        db.Add(order);
        await db.SaveChangesAsync(ct);
        return TypedResults.Created($"/orders/{order.Id}");
    }
}
```

```csharp
// Test with a real key. acme is a manager's client with the X-Tenant header (see tenancy.md).
var made = await acme.PostAsJsonAsync("/tenant/api-keys", new { name = "ci", scopes = new[] { "orders:write" } });
var key = (await made.Content.ReadFromJsonAsync<JsonElement>()).GetProperty("key").GetString();

var machine = app.CreateClient();
machine.DefaultRequestHeaders.Authorization = new("Bearer", key);
Assert.Equal(HttpStatusCode.Created, (await machine.PostAsJsonAsync("/orders", new { product = "Tea" })).StatusCode);
```

- A key reaches only endpoints marked `[ApiKey]` (never with `Access.Anyone`: OSFX034), in its own tenant, with its own role (lowest by default).
- Managers make, list and revoke at `/tenant/api-keys`; scopes at `/tenant/api-keys/scopes`. The key is shown once. No `expiresInDays` means it never expires.
- `user.IsApiKey()` tells a key from a person. `user.UserId()` is then the key's id: don't look it up as a user; `OwnedBy(user)` gives only what that key made.
- Refusals: not opened 403 `api_key_not_allowed`; wrong scope 403 `api_key_scope`; revoked or expired 401; suspended or other tenant 403 `tenant_forbidden`.
