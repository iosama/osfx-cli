---
name: osfx-customize
description: Customize Osfx in one project without forking it (osfx.json, .osfx/templates, .osfx/skills, rule packs, osfx command plugins). Use when the team wants different scaffolds, rule severities, agent instructions, house rules or its own osfx command.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI.
metadata:
  version: "0.7-preview"
---

# Customizing Osfx

All of it lives in the app's repository. `osfx check` lists the severities, override files and rule packs in effect.

## osfx.json (repo root)

```json
{
  "rules": { "OSFX007": "warning" },
  "client": { "outDir": "client" }
}
```

- `rules`: an `OSFX` or rule pack id → `error`, `warning`, `suggestion` or `none`. `dotnet build` applies them too. `.editorconfig` works as well. Lower a rule only when the user asks.
- `client.outDir`: where the typed client is written.
- `skills`: companion skills the tool recorded. Don't edit it.

## Scaffolds: .osfx/templates/

A file at `.osfx/templates/<path>.tpl` replaces the built-in one for `make:*` and `osfx new`. `<path>` is the path inside the tool, e.g. `make/feature.cs`, `make/feature-test.cs`, `make/entity.cs`, `make/handler.cs`, `make/job.cs`. Keep the double-underscore placeholders.

## Skills: .osfx/skills/

`.osfx/skills/<skill>/<file>` (e.g. `.osfx/skills/osfx-feature/SKILL.md`) replaces that file when `osfx skills install` writes the skills. Run it after adding one. It replaces whole files, so keep the frontmatter. Don't edit the copies under `.agents/skills` or `.claude/skills`: an install overwrites them.

## Rule packs

House rules are a Roslyn analyzer with its own id prefix (`ACME001`: 2-12 letters, 3-4 digits; not `OSFX`):

```xml
<ProjectReference Include="../Acme.Rules/Acme.Rules.csproj" OutputItemType="Analyzer" ReferenceOutputAssembly="false" />
```

Its errors fail the build and `osfx check`.

## Commands

`osfx <name>` runs an executable called `osfx-<name>` on `PATH`, with its arguments. Built-in commands win.

Docs: https://osfx.dev/docs/reference/cli
