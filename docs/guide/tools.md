# Tools for AI agents

<!-- description: Mark an endpoint with [Tool] so AI agents can call it under your access rules, test it, and serve it over MCP with an identity provider. -->

Mark an endpoint with `[Tool]` and an AI agent can call it. A tool call is a request: it passes authorization, tenancy, validation and the endpoint's filters, and fails with the same [error codes](../reference/error-codes.md).

**You need** an app made with `osfx new Shop`. All commands run in its folder.

**Read this before choosing MCP.** MCP cannot sign in users of your app's own accounts. `/mcp` refuses cookies and your app issues no tokens, so MCP needs an [external identity provider](authentication.md). The provider's users are **not** your app's users, even with the same email: the user id is the provider's, so notes made in the browser are not the MCP user's notes. If your app has its own accounts, use [Agent Auth](agent-auth.md).

## 1. Add MCP

```bash
osfx add mcp
```

It adds the `Osfx.Mcp` package and these lines to `Program.cs`:

```csharp
builder.AddOsfxMcp();   // before builder.Build()
// ...
app.MapFeatures();
app.MapOsfxMcp();       // /mcp
```

Only want tools for [agents in your app](agents-in-app.md) or [Agent Auth](agent-auth.md)? You don't need this step.

## 2. Mark endpoints

In `src/Shop/Features/Notes/ListNotes.cs` and `CreateNote.cs`, add one attribute to each. The rest of the file stays.

```csharp
[Endpoint("GET", "/notes")]
[Access(Access.Authenticated)]
[Tool("List the signed-in user's notes, newest first.")]
public static class ListNotes
```

```csharp
[Endpoint("POST", "/notes")]
[Access(Access.Authenticated)]
[Tool("Create a note for the signed-in user.", Approval = ToolApproval.Client)]
public static class CreateNote
```

The tool is named after the class (`list_notes`, `create_note`). Its input is the route values, query values and body properties, as one object. The agent reads the description to decide when to call it.

A tool that writes (any method but GET) must say who confirms the call:

| `Approval` | Meaning |
|---|---|
| `ToolApproval.Client` | Offered over MCP and marked destructive. The client asks its user. **Osfx can't enforce that it does**, so offer only what you accept being called. Also offered over [Agent Auth](agent-auth.md), where your user approves it first |
| `ToolApproval.User` | Your own app's user confirms. Not offered over MCP or Agent Auth |

## 3. Add a tool only your own app may confirm

```bash
osfx make:feature Notes/DeleteNote --tool --project src/Shop
```

A tool that writes starts as `ToolApproval.User`, so nothing outside can call it until you change that. Replace `src/Shop/Features/Notes/DeleteNote.cs`:

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

[Endpoint("DELETE", "/notes/{id:guid}")]
[Access(Access.Authenticated)]
[Tool("Delete one of the signed-in user's notes by id.", Approval = ToolApproval.User)]
public static class DeleteNote
{
    public static async Task<Results<NoContent, NotFound>> Handle(Guid id, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        await db.Notes.OwnedBy(user).Where(n => n.Id == id).ExecuteDeleteAsync(ct) == 0
            ? TypedResults.NotFound()
            : TypedResults.NoContent();
}
```

Replace the failing test it made, `tests/Shop.Tests/Features/Notes/DeleteNoteTests.cs`:

```csharp
using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace Shop.Tests.Features.Notes;

public class DeleteNoteTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Note(Guid Id);

    [Fact]
    public async Task Only_the_owner_can_delete_a_note()
    {
        var ana = app.ClientAs((ClaimTypes.NameIdentifier, "ana"));
        var bob = app.ClientAs((ClaimTypes.NameIdentifier, "bob"));
        var created = await ana.PostAsJsonAsync(Routes.CreateNote(), new { title = "Keep" });
        var note = (await created.Content.ReadFromJsonAsync<Note>())!;

        Assert.Equal(HttpStatusCode.NotFound, (await bob.DeleteAsync(Routes.DeleteNote(note.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NoContent, (await ana.DeleteAsync(Routes.DeleteNote(note.Id))).StatusCode);
        Assert.Equal(HttpStatusCode.NotFound, (await ana.GetAsync(Routes.ShowNote(note.Id))).StatusCode);
    }
}
```

## 4. Test a tool

`CallTool` calls a tool as an agent acting for a user would, with no MCP client. The result has the endpoint's status and body. Add `tests/Shop.Tests/Features/Agents/ToolTests.cs`:

```csharp
using System.Security.Claims;

namespace Shop.Tests.Features.Agents;

public class ToolTests(TestApp app) : IClassFixture<TestApp>
{
    private static (string, string) User(string id) => (ClaimTypes.NameIdentifier, id);

    [Fact]
    public async Task A_tool_runs_as_the_caller_and_sees_only_their_notes()
    {
        var created = await app.CallTool("create_note", new { title = "From a tool" }, tenant: null, User("tool-ana"));
        Assert.Equal(201, created.Status);

        Assert.Contains("From a tool", (await app.CallTool("list_notes", new { }, tenant: null, User("tool-ana"))).Body);
        Assert.DoesNotContain("From a tool", (await app.CallTool("list_notes", new { }, tenant: null, User("tool-bob"))).Body);
    }

    [Fact]
    public async Task A_tool_call_is_validated_like_a_request()
    {
        var result = await app.CallTool("create_note", new { title = "" }, tenant: null, User("tool-ana"));

        Assert.Equal(400, result.Status);
        Assert.Contains("\"title\"", result.Body);
    }
}
```

Then run `osfx check`. `osfx map` marks every tool.

Always pass a user claim. `CallTool` with no claims is not anonymous: the caller counts as signed in with no id, and `list_notes` answers 500, not 401.

## Serve them over MCP

`/mcp` speaks Streamable HTTP. A client sends `Authorization: Bearer <token>`, issued by the provider in `Osfx:Auth:Authority` for the audience in `Osfx:Auth:Audience`. With no provider configured, an app with cookie sign-in only has nothing a client can send.

The provider needs:

- a public client for the MCP client, with its redirect address,
- your audience in the access token,
- users who may get offline tokens (MCP clients can ask for `offline_access`).

### Try it with a local Keycloak

Needs Docker. Save as `keycloak/shop-realm.json`. These passwords are for your machine only.

```json
{
  "realm": "shop",
  "enabled": true,
  "clients": [
    {
      "clientId": "shop-mcp",
      "enabled": true,
      "publicClient": true,
      "standardFlowEnabled": true,
      "redirectUris": ["http://localhost:8765/callback"],
      "attributes": { "pkce.code.challenge.method": "S256" },
      "protocolMappers": [
        {
          "name": "shop-api audience",
          "protocol": "openid-connect",
          "protocolMapper": "oidc-audience-mapper",
          "config": { "included.custom.audience": "shop-api", "access.token.claim": "true" }
        }
      ]
    }
  ],
  "users": [
    {
      "username": "ana",
      "enabled": true,
      "email": "ana@example.com",
      "emailVerified": true,
      "firstName": "Ana",
      "lastName": "Example",
      "realmRoles": ["default-roles-shop"],
      "credentials": [{ "type": "password", "value": "ana-local-password", "temporary": false }]
    }
  ]
}
```

```bash
docker run -d --name shop-keycloak -p 8180:8080 \
  -e KC_BOOTSTRAP_ADMIN_USERNAME=admin -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin \
  -v "$PWD/keycloak:/opt/keycloak/data/import:ro" quay.io/keycloak/keycloak:26.8 start-dev --import-realm

Osfx__Auth__Authority=http://localhost:8180/realms/shop \
Osfx__Auth__Audience=shop-api \
Osfx__Auth__AllowHttpAuthority=true \
dotnet run --project src/Shop
```

`AllowHttpAuthority` is for this local Keycloak only.

Check it, in another terminal:

```bash
curl -i -X POST https://localhost:7080/mcp -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
# 401

curl https://localhost:7080/.well-known/oauth-protected-resource/mcp
# {"resource":"https://localhost:7080/mcp","authorization_servers":["http://localhost:8180/realms/shop"],"bearer_methods_supported":["header"]}
```

The 401 carries a `WWW-Authenticate` header that points to that metadata ([RFC 9728](https://www.rfc-editor.org/rfc/rfc9728)), which names your provider. Registering the client with the provider is the provider's job.

This sign-in (401, metadata, authorization code with PKCE, `tools/list`, `tools/call`) was run with the official C# MCP client 2.4.1 against this Keycloak. Desktop and editor MCP clients, and other providers, have not been tried. Give yours the URL `https://localhost:7080/mcp`, the client id `shop-mcp` and the redirect address, as its own documentation describes.

### Test MCP without a provider

A key held by the test stands in for the provider. Your app still checks signature, issuer, audience and lifetime. First let `TestApp` be extended, in `tests/Shop.Tests/TestApp.cs`:

```csharp
using Microsoft.Data.Sqlite;
using Osfx.Testing;

namespace Shop.Tests;

public sealed class TestApp : TestAppBase;

public abstract class TestAppBase : OsfxTestApp<Program>
{
    private readonly string _database = Path.Combine(Path.GetTempPath(), $"shop-tests-{Guid.NewGuid():N}.db");

    protected override void ConfigureSettings(IDictionary<string, string?> settings) =>
        settings["ConnectionStrings:Default"] = $"Data Source={_database}";

    protected override void Dispose(bool disposing)
    {
        base.Dispose(disposing);
        if (!disposing)
            return;
        SqliteConnection.ClearAllPools();
        File.Delete(_database);
    }
}
```

If your `TestApp` has other settings, keep them in `TestAppBase`. Then add `tests/Shop.Tests/Features/Agents/McpTests.cs`:

```csharp
using System.Net.Http.Json;
using Microsoft.AspNetCore.Authentication.JwtBearer;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.IdentityModel.JsonWebTokens;
using Microsoft.IdentityModel.Protocols.OpenIdConnect;
using Microsoft.IdentityModel.Tokens;
using ModelContextProtocol.Client;
using ModelContextProtocol.Protocol;

namespace Shop.Tests.Features.Agents;

public sealed class McpApp : TestAppBase
{
    public const string Issuer = "https://idp.example.com/realms/shop";
    public const string Audience = "shop-api";

    private readonly SymmetricSecurityKey _key = new(System.Security.Cryptography.RandomNumberGenerator.GetBytes(32));

    protected override void ConfigureSettings(IDictionary<string, string?> settings)
    {
        base.ConfigureSettings(settings);
        settings["Osfx:Auth:Authority"] = Issuer;
        settings["Osfx:Auth:Audience"] = Audience;
    }

    protected override void ConfigureServices(IServiceCollection services) =>
        services.PostConfigure<JwtBearerOptions>(JwtBearerDefaults.AuthenticationScheme, options =>
        {
            var provider = new OpenIdConnectConfiguration { Issuer = Issuer };
            provider.SigningKeys.Add(_key);
            options.Configuration = provider;
            options.ConfigurationManager = null;
            options.TokenValidationParameters.IssuerSigningKey = _key;
            options.TokenValidationParameters.ValidIssuer = Issuer;
        });

    public string Token(string user)
    {
        var now = DateTime.UtcNow; // token lifetimes are checked against the real clock, not app.Clock
        return new JsonWebTokenHandler().CreateToken(new SecurityTokenDescriptor
        {
            Issuer = Issuer,
            Audience = Audience,
            Claims = new Dictionary<string, object> { ["sub"] = user },
            IssuedAt = now.AddMinutes(-5),
            NotBefore = now.AddMinutes(-5),
            Expires = now.AddMinutes(5),
            SigningCredentials = new SigningCredentials(_key, SecurityAlgorithms.HmacSha256),
        });
    }

    public async Task<McpClient> Connect(string user)
    {
        var http = CreateClient();
        var transport = new HttpClientTransport(new HttpClientTransportOptions
        {
            Endpoint = new Uri(http.BaseAddress!, "/mcp"),
            TransportMode = HttpTransportMode.StreamableHttp,
            AdditionalHeaders = new Dictionary<string, string> { ["Authorization"] = "Bearer " + Token(user) },
        }, http, loggerFactory: null, ownsHttpClient: true);
        return await McpClient.CreateAsync(transport);
    }
}

public class McpTests(McpApp app) : IClassFixture<McpApp>
{
    private static string Text(CallToolResult result) => Assert.IsType<TextContentBlock>(Assert.Single(result.Content)).Text;

    [Fact]
    public async Task A_client_is_not_offered_what_waits_for_the_apps_user()
    {
        await using var client = await app.Connect("mcp-ana");

        var tools = (await client.ListToolsAsync()).Select(t => t.ProtocolTool.Name).ToList();

        Assert.Contains("create_note", tools);
        Assert.Contains("list_notes", tools);
        Assert.DoesNotContain("delete_note", tools);
    }

    [Fact]
    public async Task A_call_acts_as_the_tokens_user()
    {
        await using var ana = await app.Connect("mcp-ana");
        await using var bob = await app.Connect("mcp-bob");

        var created = await ana.CallToolAsync("create_note", new Dictionary<string, object?> { ["title"] = "Over MCP" });

        Assert.NotEqual(true, created.IsError);
        Assert.Contains("Over MCP", Text(await ana.CallToolAsync("list_notes")));
        Assert.DoesNotContain("Over MCP", Text(await bob.CallToolAsync("list_notes")));
    }
}
```

## Common errors

| You see | Cause |
|---|---|
| `401` from `/mcp` | No token, or one with the wrong audience, issuer, key or lifetime |
| `401` `cookie_not_accepted` | A browser cookie with no `Bearer` token |
| `Unknown tool 'delete_note'.` | The tool isn't offered to outside clients: its approval is `User` |
| Keycloak: `Offline tokens not allowed for the user or client` | The user lacks the `default-roles-shop` role |
| `result_too_large` | The answer is over `Osfx:Tools:MaxResultBytes`. Return a [page](domain-and-data.md) |

## A tool with no endpoint

When an agent needs something your API doesn't offer, leave out `[Endpoint]`:

```bash
osfx make:feature Notes/CountNotes --tool-only --project src/Shop
```

```csharp
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using Shop.Data;

namespace Shop.Features.Notes;

[Access(Access.Authenticated)]
[Tool("Count the signed-in user's notes whose title contains a text.", ReadOnly = true)]
public static class CountNotes
{
    public sealed record Input(string? Contains);
    public sealed record Response(int Count);

    public static async Task<Ok<Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(new Response(await db.Notes.OwnedBy(user)
            .CountAsync(n => input.Contains == null || n.Title.Contains(input.Contains), ct)));
}
```

`make:feature` also wrote a test, `tests/Shop.Tests/Features/Notes/CountNotesTests.cs`, which fails on purpose with "Write this test." Delete that file and add this test to `ToolTests` (step 4):

```csharp
    [Fact]
    public async Task A_tool_with_no_endpoint_counts_the_callers_notes()
    {
        await app.CallTool("create_note", new { title = "Standup" }, tenant: null, User("count-ana"));

        var result = await app.CallTool("count_notes", new { contains = "Stand" }, tenant: null, User("count-ana"));

        Assert.Equal(200, result.Status);
        Assert.Contains("\"count\":1", result.Body);
    }
```

It is written and checked like an endpoint: `[Access]` is required, and every [build rule](../reference/analyzers.md) applies. HTTP requests can't reach it, and it isn't in the OpenAPI document or `Routes`. Without `ReadOnly = true` it counts as writing, so it states an `Approval`. A read-only tool like this one is also offered over MCP and Agent Auth.

## Who may call what

A caller is listed only the tools its `[Access]` allows, and calling one checks again. `[Access(Access.Anyone)]` tools can only read, and `/mcp` still asks for a sign-in.

To have each agent register its own key and be approved by your user, with limits and its own off switch, use [Agent Auth](agent-auth.md). It offers the same tools.

## Retries

An [`[Idempotent]`](results-and-errors.md#safe-retries-idempotency-keys) endpoint gets an `idempotency_key` input. The agent sends a new value for each intended change and the same value to retry, and a repeat is answered from the first call. With `Required = true` the input is required.

## Limits

- Query inputs keep their C# spelling in the tool schema (`Page`, `PageSize`). Body inputs are camelCase (`title`).
- Middleware you add with `app.Use(...)` doesn't run for a tool call. Put a rule that must apply in an [endpoint filter](endpoints.md#minimal-api-features).
- A tool can't have a rate limit policy, a request timeout or `RequireHost`, because a call would skip it: the app says so when tools are first listed. Write a separate tool-only class for that operation.
- A tool-only class has no route, so it can't use `[TenantFromRoute]`. An endpoint's tool can: the tenant is then one of its inputs, and its `tenant` policy is checked at the call, so the tool is listed to every signed-in caller. The general per-caller rate limit counts each call.
- A tool takes no file, form, header or `Secret<T>` (OSFX033).
- The whole answer goes to the model, so one over 100,000 bytes (`Osfx:Tools:MaxResultBytes`) is refused as `result_too_large`. A change that succeeded still answers with its status, saying the answer was left out, so the agent doesn't make it again.

Next: [Agent Auth](agent-auth.md) or [agents in your app](agents-in-app.md).
