using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using TodoList.Data;

namespace TodoList.Features.Todos;

[Endpoint("GET", "/todos")]
[Access(Access.Authenticated)]
public static class ListTodos
{
    public sealed record Response(Guid Id, string Title, DateTime? DoneAt);

    public static async Task<Ok<Paged<Response>>> Handle(
        [AsParameters] PageQuery page, AppDb db, ClaimsPrincipal user, CancellationToken ct) =>
        TypedResults.Ok(await db.Todos.OwnedBy(user)
            .OrderBy(t => t.Id)
            .ToPageAsync(page, t => new Response(t.Id, t.Title, t.DoneAt), ct));
}
