using System.Security.Claims;
using Microsoft.AspNetCore.Http.HttpResults;
using Microsoft.EntityFrameworkCore;
using TodoList.Data;
using TodoList.Domain;

namespace TodoList.Features.Todos;

[Endpoint("POST", "/todos/{id:guid}/complete")]
[Access(Access.Authenticated)]
public static class CompleteTodo
{
    public static async Task<Results<NoContent, NotFound, ProblemHttpResult>> Handle(
        Guid id, AppDb db, ClaimsPrincipal user, TimeProvider clock, CancellationToken ct)
    {
        // Someone else's todo is simply not found. Try removing .OwnedBy(user) and build.
        var todo = await db.Todos.OwnedBy(user).FirstOrDefaultAsync(t => t.Id == id, ct);
        if (todo is null)
            return TypedResults.NotFound();

        var result = todo.Complete(clock.GetUtcNow().UtcDateTime);
        await db.SaveChangesAsync(ct);

        // One arm per outcome: add a case to CompleteResult and this stops building.
        return result switch
        {
            Completed => TypedResults.NoContent(),
            AlreadyDone done => Problem.Conflict("already_done", $"Completed at {done.DoneAt:O}."),
        };
    }
}
