# TodoList

A small API: each person adds todos, lists them and completes them. About 100 lines of your own code, with sign-in included.

You need the [.NET 11 SDK](https://dotnet.microsoft.com/download) and [`osfx`](../../README.md#get-started).

## How it was made

```bash
osfx new TodoList --apphost file
cd TodoList
osfx make:feature Todos/AddTodo --project src/TodoList
osfx make:feature Todos/ListTodos --project src/TodoList
osfx make:feature Todos/CompleteTodo --method POST --route '/todos/{id:guid}/complete' --project src/TodoList
osfx make:migration Initial --project src/TodoList    # after replacing the starter Note with Todo
```

Then the scaffolded endpoints and tests were filled in.

## Run it

```bash
osfx check                           # build, rules and tests: ends with "osfx check: ok"
dotnet dev-certs https --trust       # once per machine
aspire run                           # Postgres, migrations, the API and Scalar (needs Docker)
```

The dashboard shows the API's address, and the `scalar` resource is a request client for it. No Docker? `dotnet run --project src/TodoList` uses SQLite at https://localhost:7080, which the commands below assume.

In another terminal:

```bash
curl -c jar -H 'Content-Type: application/json' https://localhost:7080/auth/register \
  -d '{"email":"ana@example.com","password":"a long enough password"}'
curl -b jar -H 'Content-Type: application/json' https://localhost:7080/todos -d '{"title":"Buy milk"}'
curl -b jar https://localhost:7080/todos
curl -b jar -X POST https://localhost:7080/todos/<id>/complete    # again: 409 "already_done"
```

## Read it

| File | Shows |
|---|---|
| [apphost.cs](apphost.cs) | Aspire in one file: Postgres, migrations, the API |
| [Domain/Todo.cs](src/TodoList/Domain/Todo.cs) | The one rule, with its outcomes as a C# union |
| [CompleteTodo.cs](src/TodoList/Features/Todos/CompleteTodo.cs) | Ownership, and each outcome turned into a response |
| [AddTodo.cs](src/TodoList/Features/Todos/AddTodo.cs) | Input validation |
| [ListTodos.cs](src/TodoList/Features/Todos/ListTodos.cs) | Pagination |
| [CompleteTodoTests.cs](tests/TodoList.Tests/Features/Todos/CompleteTodoTests.cs) | The whole app in memory, signed in as anyone |

## Break it

Delete `.OwnedBy(user)` in `CompleteTodo.cs` and run `osfx check`. The build fails with **OSFX017**, because one person could complete another's todo.

## Change it with a coding agent

Open `TodoList.slnx` in your IDE, or open this folder in your agent; `AGENTS.md` points it to the Osfx skill. Try: *"Add an endpoint to delete a todo, with tests."*
