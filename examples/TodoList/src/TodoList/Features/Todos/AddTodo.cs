using System.ComponentModel.DataAnnotations;
using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using TodoList.Data;
using TodoList.Domain;

namespace TodoList.Features.Todos;

[Endpoint("POST", "/todos")]
[Access(Access.Authenticated)]
public static class AddTodo
{
    // Checked before Handle runs; a bad request gets 400 with the field's name.
    public sealed record Input([Required, StringLength(200)] string Title);

    public static async Task<Ok<ListTodos.Response>> Handle(Input input, AppDb db, ClaimsPrincipal user, CancellationToken ct)
    {
        var todo = new Todo(user.UserId(), input.Title.Trim());
        db.Todos.Add(todo);
        await db.SaveChangesAsync(ct);

        return TypedResults.Ok(new ListTodos.Response(todo.Id, todo.Title, todo.DoneAt));
    }
}
