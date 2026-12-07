using System.Net;
using System.Net.Http.Json;
using System.Security.Claims;

namespace TodoList.Tests.Features.Todos;

public class CompleteTodoTests(TestApp app) : IClassFixture<TestApp>
{
    private sealed record Todo(Guid Id, string Title, DateTime? DoneAt);

    /// <summary>A signed-in caller without registering: test auth, no passwords.</summary>
    private HttpClient As(string userId) => app.ClientAs((ClaimTypes.NameIdentifier, userId));

    private async Task<Todo> Add(string userId)
    {
        var response = await As(userId).PostAsJsonAsync(Routes.AddTodo(), new { title = "Buy milk" });
        response.EnsureSuccessStatusCode();
        return (await response.Content.ReadFromJsonAsync<Todo>())!;
    }

    [Fact]
    public async Task A_todo_can_be_completed_once()
    {
        var todo = await Add("ana");

        var first = await As("ana").PostAsync(Routes.CompleteTodo(todo.Id), null);
        var second = await As("ana").PostAsync(Routes.CompleteTodo(todo.Id), null);

        Assert.Equal(HttpStatusCode.NoContent, first.StatusCode);
        Assert.Equal(HttpStatusCode.Conflict, second.StatusCode);
        Assert.Contains("already_done", await second.Content.ReadAsStringAsync());
    }

    [Fact]
    public async Task Nobody_else_can_complete_my_todo()
    {
        var todo = await Add("carla");

        var response = await As("ben").PostAsync(Routes.CompleteTodo(todo.Id), null);

        Assert.Equal(HttpStatusCode.NotFound, response.StatusCode);
    }
}
