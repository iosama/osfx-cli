using System.Net;
using System.Net.Http.Json;

namespace TodoList.Tests.Features.Auth;

public class SignInTests(TestApp app) : IClassFixture<TestApp>
{
    [Fact]
    public async Task Register_then_log_in_and_call_the_API()
    {
        var account = new { email = "ana@example.com", password = "a long enough password" };
        (await app.CreateClient().PostAsJsonAsync(OsfxIdentityRoutes.Register, account)).EnsureSuccessStatusCode();

        // A new client has no cookie until it logs in.
        var client = app.CreateClient();
        Assert.Equal(HttpStatusCode.Unauthorized, (await client.GetAsync(Routes.ListTodos())).StatusCode);
        (await client.PostAsJsonAsync(OsfxIdentityRoutes.Login, account)).EnsureSuccessStatusCode();

        Assert.Equal(HttpStatusCode.OK, (await client.GetAsync(Routes.ListTodos())).StatusCode);
    }
}
