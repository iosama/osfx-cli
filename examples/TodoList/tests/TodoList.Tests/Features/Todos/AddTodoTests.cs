using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace TodoList.Tests.Features.Todos;

public class AddTodoTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Todo(Guid Id, string Title, DateTime? DoneAt);

    /// <summary>A signed-in caller without registering: test auth, no passwords.</summary>
    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    [Fact]
    public async Task A_todo_needs_a_title()
    {
        var response = await As("ana").PostAsJsonAsync(Routes.AddTodo(), new { title = "" });

        Assert.Equal(HttpStatusCode.BadRequest, response.StatusCode);
    }
}
