---
name: osfx-check
description: Verify an Osfx app with osfx check (build, analyzers, tests, migrations, TypeScript) and read what it prints. Use when finishing a change, when a build or test fails, or when asked whether the app is in order.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI; Docker for tests with Category=Aspire.
metadata:
  version: "0.8-preview"
---

# osfx check

```bash
osfx check --filter "Category!=Aspire"   # while working; no Docker
osfx check                               # before finishing a change that touches data or startup (needs Docker)
osfx check --module Billing              # one module and its ProjectReferences
osfx check --service Catalog             # one host and its ProjectReferences
```

It builds with the analyzers, type-checks `client/`, `web/` and `operator/`, runs the tests and prints one line per problem. Done means `osfx check: ok`; don't claim it without seeing it. Unscoped `osfx check` is the full gate; `--module` / `--service` skip other modules, hosts and frontends. A scoped run tests only projects whose app references stay in that slice; shared `<App>.Tests` runs under unscoped `osfx check`.

Options: `--no-tests`, `--warnings`, `--max <n>` (default 30), `--project <path>`, `--module <Name>`, `--service <Name>`, `-p:Name=Value`. Don't combine `--module` or `--service` with each other or with `--project`.

## What it prints

| Output | Do |
|---|---|
| `error OSFXnnn file:line …` | Fix it: the `osfx-fix-rule` skill |
| `FAIL <test> (file:line): …` | Fix the code, not the assertion, unless the behavior was meant to change |
| `… has pending model changes. Run: osfx make:migration …` | Run it, then read the migration |
| `… is a module that … does not reference` | Add the `ProjectReference` to an API or worker host |
| TypeScript errors in `client/` or `web/` | An API change broke the frontend: update the pages; never edit `client/gen` |
| `rules skipped` | Every `[AllOwners]`, `#pragma`, `NoWarn` and lowered severity. Report any new one to the user |
| `layout warnings` | Fix the ones in code you wrote (several types in a file, an entity in the DbContext file, a file over 250 lines, an untested endpoint) |
| `overrides` | `osfx.json` severities and `.osfx/` files in effect (the `osfx-customize` skill) |

The last line says so when the app's skills differ from the tool's: `osfx skills install` refreshes them (`osfx skills check` lists what differs).

`osfx upgrade --dry-run`, then `osfx upgrade`, moves the app to the tool's version. An MCP client can run this check as a tool through `osfx mcp`.

Never make a check pass by skipping a rule, deleting a test or lowering a severity without the user's yes.
