# Osfx agent plugin

Skills for building Osfx apps (ASP.NET Core 11 and EF Core 11), and a stop hook that checks where the code went.

- `osfx`: build or change features in an Osfx app.
- `osfx-new`: start a new app, or install the CLI.
- Stop hook: when the agent is about to finish and its change added a layout warning (several types in a file, an entity in the DbContext file, a file over 250 lines, an untested endpoint), it is sent back once to fix it. It runs `osfx hook stop` and does nothing if the `osfx` CLI isn't installed or the folder isn't an Osfx app.

## Install

Claude Code:

```
claude plugin marketplace add iosama/osfx-cli
claude plugin install osfx@osfx
```

Codex:

```
codex plugin marketplace add iosama/osfx-cli
```

Then start `codex`, open `/plugins` and install `osfx`. Codex asks you to review the hook in `/hooks` before it runs.

The CLI installs separately: `dotnet tool install -g Osfx.Cli --prerelease`.

Raise `version` in `plugin.json` and `.claude-plugin/plugin.json` together whenever a skill or the hook changes: an installed plugin only updates when it does.
