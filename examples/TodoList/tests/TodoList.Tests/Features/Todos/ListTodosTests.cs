using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace TodoList.Tests.Features.Todos;

public class ListTodosTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Todo(Guid Id, string Title, DateTime? DoneAt);
    private sealed record Page(List<Todo> Items);

    /// <summary>A signed-in caller without registering: test auth, no passwords.</summary>
    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    [Fact]
    public async Task I_see_only_my_todos()
    {
        (await As("ana").PostAsJsonAsync(Routes.AddTodo(), new { title = "Buy milk" })).EnsureSuccessStatusCode();

        var mine = await As("ana").GetFromJsonAsync<Page>(Routes.ListTodos());
        var theirs = await As("ben").GetFromJsonAsync<Page>(Routes.ListTodos());

        Assert.Equal("Buy milk", Assert.Single(mine!.Items).Title);
        Assert.Empty(theirs!.Items);
    }
}
