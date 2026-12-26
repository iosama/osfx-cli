# Osfx agent plugin

Skills, agents, hooks and recipes for building Osfx apps (ASP.NET Core 11 and EF Core 11). Claude Code and Codex install the same folder.

| Part | Claude Code | Codex |
|---|---|---|
| Skills (`skills/`) | yes | yes |
| Hooks (`hooks/`) | yes | yes, after you review them in `/hooks` |
| Agents (`agents/`) | yes | no: plugins can't add agents |
| Recipes (`commands/`) | yes | no: plugins can't add commands |

## Skills

- `osfx-new`: start a new app, or install the CLI.
- `osfx-feature`: add or change an endpoint, the data model or a test.
- `osfx-module`: add a battery, or work with modules.
- `osfx-check`: verify a change with `osfx check`.
- `osfx-fix-rule`: fix an `OSFX` build error.
- `osfx-agent-tools`: let AI agents call endpoints as tools.
- `osfx-customize`: change scaffolds, rules and skills in one project.
- One `osfx-<battery>` skill per module (`osfx-tenancy`, `osfx-files`, …).

## Agents

- `osfx-builder`: builds one feature end to end and leaves `osfx check` passing.
- `osfx-reviewer`: checks and reviews a change without editing it.

## Recipes

- `/osfx:add-feature <what>`: build a feature, then review it.
- `/osfx:fix-rules`: fix every `OSFX` error without skipping a rule.
- `/osfx:check-app`: report what is wrong, change nothing.
- `/osfx:upgrade-app`: move the app to a newer Osfx version.

## Hooks

Both need the `osfx` CLI and do nothing outside an Osfx app.

- After an edit (`hooks/post-edit.sh`): reminds the agent to run `osfx check` (once a session), to add a migration after an edit in `Data/`, and not to edit `client/gen/`. It runs no build.
- Before the agent finishes (`osfx hook stop`): when the change added a layout warning (several types in a file, an entity in the DbContext file, a file over 250 lines, an untested endpoint), it is sent back once to fix it.

## Install

Claude Code:

```
claude plugin marketplace add iosama/osfx-cli
claude plugin install osfx@osfx
```

Codex:

```
codex plugin marketplace add iosama/osfx-cli
codex plugin add osfx@osfx
```

Codex asks you to review the hooks in `/hooks` before they run.

The CLI installs separately: `dotnet tool install -g Osfx.Cli --prerelease`.

Raise `version` in `plugin.json` and `.claude-plugin/plugin.json` together whenever a skill, agent, recipe or hook changes: an installed plugin only updates when it does.
