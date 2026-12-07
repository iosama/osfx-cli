# TodoList

An Osfx app (API only, .NET 11). Follow `.agents/skills/osfx/SKILL.md`.

- `src/TodoList`: the API. One endpoint per class in `Features/<Area>/`.
- `apphost.cs`: Aspire AppHost (Postgres, migrations, the API).
- `tests/TodoList.Tests`: whole app in memory, no Docker.

Run `osfx check` until it prints `osfx check: ok`.
