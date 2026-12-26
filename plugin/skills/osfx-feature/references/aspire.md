# Running and debugging with Aspire

Docs: https://osfx.dev/docs/guide/aspire, https://osfx.dev/docs/troubleshooting

```bash
cd src/Shop.AppHost && aspire run     # Postgres, migrations, then the app (needs Docker)
```

- For Aspire itself (CLI commands, hosting integrations, resources) use Aspire's own skills, added by `aspire agent init` or, only if the user asks, `osfx skills install --with aspire`. They don't change where app code goes.
- The AppHost is a project or a single `apphost.cs`; `osfx map` says which and where. Edit that one; never add a second.
- Run the app with `aspire run` in the AppHost folder. Postgres, migrations and the app start in order.
- If Aspire MCP is configured (`aspire agent init`), use it for runtime questions: resource status, console and structured logs, traces. Don't curl the dashboard.
- Every Osfx request span carries `osfx.endpoint=<ClassName>`; failed validation adds an `osfx.validation.failed` event with field names and a log line "Validation failed for <ClassName>". Filter traces and logs by that name.
- Data model change: edit the entity, then `osfx make:migration <Name> --project <App>`. The AppHost's migrations resource applies it before the app starts. Never call `EnsureCreated` or `Migrate` from features.
- Connection strings come from the AppHost (`WithReference(db)`, or `WithOsfxCache` / `WithOsfxFiles` / `WithOsfxMail` / `WithOsfxChat` / `WithOsfxSearch` from `Osfx.*.Hosting`); never hard-code them. The `IDesignTimeDbContextFactory` reads `ConnectionStrings__<name>` too, or migrations hit the wrong server.
