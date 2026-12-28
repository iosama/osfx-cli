# MCP server and client

<!-- description: Serve your tools to external agents over MCP with OAuth sign-in, and call another server's tools with approval. -->

The [Model Context Protocol](https://modelcontextprotocol.io) (MCP) connects AI agents to tools. Osfx serves your [`[Tool]` endpoints](tools.md) as an MCP server, and connects your app to other servers as a client.

## Get started

You need an app made with `osfx new Shop` with [at least one tool](tools.md#get-started). Run every command in its folder.

To serve your tools, add the module:

```bash
osfx add mcp
```

Run the app with your identity provider’s address and audience:

```bash
Osfx__Auth__Authority=https://idp.example.com/realms/shop \
Osfx__Auth__Audience=shop-api \
dotnet run --project src/Shop
```

Point your MCP client at `https://localhost:7080/mcp`.

To call another server’s tools instead, register it in `Program.cs` before `builder.Build()`:

```csharp
builder.AddOsfxMcpClient("stripe"); // once for each server
```

Then store its address and credential:

```bash
dotnet user-secrets init --project src/Shop
dotnet user-secrets set "Osfx:Mcp:Clients:stripe:Endpoint" "https://mcp.stripe.com" --project src/Shop
dotnet user-secrets set "Osfx:Mcp:Clients:stripe:BearerToken" "<token>" --project src/Shop
```

## Serve your tools

`osfx add mcp` adds the `Osfx.Mcp` package. The generated `AddOsfxModules()` and `UseOsfxModules()` register and map `/mcp`:

```csharp
builder.AddOsfxModules(); // includes MCP when the package is referenced
// ...
app.UseOsfxModules();     // /mcp
app.MapFeatures();
```

In an app without the module calls, register and map it yourself:

```csharp
builder.AddOsfxMcp();
// ...
app.UseOsfx();
app.MapOsfxMcp();         // /mcp, or pass another pattern
app.MapFeatures();
```

A client sees the tools the signed-in user may call. It is offered reads and `ToolApproval.Client` writes. `ToolApproval.User` tools stay inside your app.

### Sign-in

`/mcp` needs a bearer token from an [external identity provider](authentication.md). Your app issues no tokens, and `/mcp` refuses cookies. The provider in `Osfx:Auth:Authority` issues tokens for the audience in `Osfx:Auth:Audience`.

The provider’s users are **not** your app’s own accounts, even with the same email. Notes made in the browser aren’t the MCP user’s notes. If your app has its own accounts, use [Agent Auth](agent-auth.md).

The provider needs:

- a public client for the MCP client, with its redirect address,
- your audience in the access token,
- users who may get offline tokens (MCP clients can ask for `offline_access`).

With `Osfx:Auth:Authority` set, your app publishes OAuth protected resource metadata ([RFC 9728](https://www.rfc-editor.org/rfc/rfc9728)). A request without a token gets 401, and its `WWW-Authenticate` header points to that metadata. The metadata names your provider. Registering the client with the provider is the provider’s job.

### Try it with a local Keycloak

This setup needs Docker. Save the following realm as `keycloak/shop-realm.json`. These passwords are for your machine only.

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

Start Keycloak with that realm, then run your app against it:

```bash
docker run -d --name shop-keycloak -p 8180:8080 \
  -e KC_BOOTSTRAP_ADMIN_USERNAME=admin -e KC_BOOTSTRAP_ADMIN_PASSWORD=admin \
  -v "$PWD/keycloak:/opt/keycloak/data/import:ro" quay.io/keycloak/keycloak:26.8 start-dev --import-realm

Osfx__Auth__Authority=http://localhost:8180/realms/shop \
Osfx__Auth__Audience=shop-api \
Osfx__Auth__AllowHttpAuthority=true \
dotnet run --project src/Shop
```

`AllowHttpAuthority` is for this local Keycloak only. Check the endpoint in another terminal:

```bash
curl -i -X POST https://localhost:7080/mcp -H 'Content-Type: application/json' \
  -H 'Accept: application/json, text/event-stream' -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
# 401

curl https://localhost:7080/.well-known/oauth-protected-resource/mcp
# {"resource":"https://localhost:7080/mcp","authorization_servers":["http://localhost:8180/realms/shop"],"bearer_methods_supported":["header"]}
```

We ran this sign-in with the official C# MCP client 2.4.1 against this Keycloak. The run covered:

- the 401 and the metadata
- authorization code with Proof Key for Code Exchange (PKCE)
- `tools/list` and `tools/call`

We haven’t tried desktop or editor MCP clients, or other providers. Give your client the URL `https://localhost:7080/mcp`, the client id `shop-mcp` and the redirect address.

### Test without a provider

A key held by the test stands in for the provider. Your app still checks signature, issuer, audience and lifetime. First, make `TestApp` extensible in `tests/Shop.Tests/TestApp.cs`:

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

## Connect to another server

`AddOsfxMcpClient` registers a keyed `OsfxMcpConnection`. It is in the `Osfx.Mcp` package, so an app that calls `AddOsfxModules()` also serves its own `/mcp`. Ask the connection for tools, and get `AIFunction` objects:

```csharp
public static async Task<Ok<string>> Handle(Input input, [FromKeyedServices("stripe")] OsfxMcpConnection stripe,
    IChatClient chat, CancellationToken ct)
{
    var tools = await stripe.GetToolsAsync(allow: ["list_invoices"], cancellationToken: ct);
    var answer = await chat.AsBuilder().UseFunctionInvocation().Build()
        .GetResponseAsync(input.Question, new ChatOptions { Tools = [.. tools] }, ct);
    return TypedResults.Ok(answer.Text);
}
```

The names are examples: use the ones your server lists. In [an agent](../reference/agents.md), `UseOsfxMcpClient("stripe", allow: [...])` adds the tools for you.

### Approval

A tool the server doesn’t mark read-only comes wrapped in `ApprovalRequiredAIFunction`. Function invocation then answers with a `ToolApprovalRequestContent`. It doesn’t call the tool until you [send the user’s answer](tools.md#customize-with-native-meai). The wrapper only asks: code that calls `InvokeAsync` on the function is not stopped.

The read-only mark is the server’s own claim. For a server you don’t trust, require approval for every tool:

```csharp
builder.AddOsfxMcpClient("vendor", o => o.RequireApproval = _ => true);
```

A tool you take gets the credential’s full rights at that server, whoever in your app asked. Allow only the tools you need, and check your own user’s access before you offer them.

### Settings

Settings live under `Osfx:Mcp:Clients:<name>`. Keep credentials in your secret store.

| Setting | What it does |
|---|---|
| `Endpoint` | The server’s Streamable HTTP address |
| `BearerToken` | Sent as `Authorization: Bearer` |
| `ApiKey`, `ApiKeyHeader` | A key and the header that carries it (`X-API-Key`) |
| `Headers` | More headers by name. These win over the two above |
| `Allow`, `Deny` | Tool names. An empty `Allow` takes all, and `Deny` wins |
| `Command`, `Arguments`, `WorkingDirectory`, `EnvironmentVariables` | A local server over stdio, instead of `Endpoint` |
| `AllowStdioOutsideDevelopment` | Lets `Command` run outside Development. Without it the app doesn’t start |

The `allow` and `deny` arguments of `GetToolsAsync` only narrow what the settings give. An empty `allow` argument takes nothing.

Stdio is for local development. A `Command` server is a process with your app’s environment variables, secrets included. Run only programs you trust.

### Connection options

The second argument of `AddOsfxMcpClient` runs after the settings. It also takes what settings can’t hold:

| Option | Use it for |
|---|---|
| `HttpClient`, `HttpMessageHandler` | Your own proxy, certificates or request signing |
| `ConfigureHttp`, `ConfigureStdio` | The MCP SDK’s transport options, such as `OAuth` |
| `ClientOptions` | The SDK’s `McpClientOptions` |
| `Transport` | A transport of your own |

The app connects on first use, shares the connection and closes it when it stops. A failed connection is tried again on the next call. The default HTTP client doesn’t use `IHttpClientFactory`, so your app’s retry policy can’t send a tool call twice.

## Customize with native MCP

Osfx uses the [MCP C# SDK](https://github.com/modelcontextprotocol/csharp-sdk). You can use its types next to Osfx.

On the server, call `AddMcpServer()` to add prompts, resources or SDK tools to the same `/mcp` endpoint:

```csharp
builder.Services.AddMcpServer()
    .WithPrompts<ShopPrompts>()
    .WithTools<ShopServerTools>();
```

```csharp
using System.ComponentModel;
using ModelContextProtocol.Server;

[McpServerPromptType]
public sealed class ShopPrompts
{
    [McpServerPrompt(Name = "standup"), Description("Asks for a standup summary.")]
    public static string Standup() => "Summarize my newest notes as a standup update.";
}

[McpServerToolType]
public sealed class ShopServerTools
{
    [McpServerTool(Name = "server_time", ReadOnly = true), Description("The current UTC time.")]
    public static string ServerTime() => DateTimeOffset.UtcNow.ToString("O");
}
```

`/mcp` still requires a signed-in caller. Inside an SDK tool, prompt or resource, your endpoint rules don’t run. Check the caller yourself.

On the client, `GetClientAsync()` returns the SDK’s `McpClient` for prompts and resources. Don’t dispose it: the connection does.

```csharp
var client = await stripe.GetClientAsync(ct);
var prompts = await client.ListPromptsAsync(cancellationToken: ct);
```

You can also create an `McpClient` with `McpClient.CreateAsync` and skip Osfx. You then own its credentials, tool filters and approval.

## Protocol, limits, security and errors

| Topic | Behavior |
|---|---|
| Transport | Streamable HTTP. The server has no stdio transport |
| Sessions | Stateless: any instance answers any request. The server can’t send requests to the client, such as sampling or elicitation |
| Authentication | A bearer token on every request. A cookie without one is refused |
| Metadata | `/.well-known/oauth-protected-resource/mcp`, when `Osfx:Auth:Authority` is set |
| Annotations | Each tool carries `readOnlyHint` and `destructiveHint` |
| Result size | `Osfx:Tools:MaxResultBytes`, 100,000 bytes by default |

A tool call passes your [access, tenant, ownership and validation rules](tools.md#who-may-call-a-tool). The general per-caller rate limit counts each call. See [tool limits](tools.md#limits-security-and-errors).

### Errors

Match what you see to its cause:

| You see | Cause |
|---|---|
| `401` from `/mcp` | No token, or one with the wrong audience, issuer, key or lifetime |
| `401` `cookie_not_accepted` | A browser cookie with no `Bearer` token |
| `Unknown tool 'delete_note'.` | The tool isn’t offered to outside clients: its approval is `User` |
| A tool result with `isError` and `result_too_large` | The answer is over the size limit. Return a [page](domain-and-data.md) |
| Keycloak: `Offline tokens not allowed for the user or client` | The user lacks the `default-roles-shop` role |
| `MCP client '<name>' has no server` | Neither `Endpoint`, `Command` nor `Transport` is set |
| `MCP client '<name>' has both an Endpoint and a Command` | The app doesn’t start. Set one |
| `MCP client '<name>' starts a local process (stdio)` | `Command` outside Development without `AllowStdioOutsideDevelopment` |
| `HttpRequestException` | The other server can’t be reached or refused the credential |
| `OSFX042` | Code turns approval off for another server’s tools. See [analyzer rules](../reference/analyzers.md) |
