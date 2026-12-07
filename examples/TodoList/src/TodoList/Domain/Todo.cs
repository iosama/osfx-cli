namespace TodoList.Domain;

/// <summary>IOwned: an endpoint that forgets to filter by owner doesn't build (OSFX017).</summary>
[Aggregate]
public sealed class Todo : IOwned
{
    public Guid Id { get; private set; } = Guid.CreateVersion7();
    public string OwnerId { get; private set; }
    public string Title { get; private set; }
    public DateTime? DoneAt { get; private set; }

    public Todo(string ownerId, string title)
    {
        OwnerId = ownerId;
        Title = title;
    }

    public CompleteResult Complete(DateTime now)
    {
        if (DoneAt is { } doneAt)
            return new AlreadyDone(doneAt);

        DoneAt = now;
        return new Completed();
    }
}

public sealed record Completed;
public sealed record AlreadyDone(DateTime DoneAt);

public union CompleteResult(Completed, AlreadyDone);
