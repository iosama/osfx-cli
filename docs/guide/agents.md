# Coding agents

Osfx ships an agent skill that works with any coding agent that supports [Agent Skills](https://agentskills.io): Claude Code, Codex, OpenCode, GitHub Copilot, Cursor and others. It tells the agent the loop (`osfx map`, `osfx make:feature`, `osfx check`), the shape of an endpoint, and the rules the build enforces. Detail is in files the agent reads only when the task needs it. An app with a [web app](frontend.md#for-coding-agents) also gets skills for its components.

## In an app

`osfx new` writes the skill twice, as plain copies, so every client finds it:

| Folder | Read by |
|---|---|
| `.agents/skills/osfx/` | The cross-client convention |
| `.claude/skills/osfx/` | Claude Code and clients that also scan it |

`AGENTS.md` (the cross-agent file) points at the skill, and `CLAUDE.md` points at `AGENTS.md`.

An app made before this, or one where the files were deleted:

```bash
osfx agent init       # write the skill; files you changed are kept
osfx agent update     # replace them with this tool's version
```

Run `osfx agent update` after you upgrade the `osfx` tool, so the skill matches the version of the packages. A passing `osfx check` prints one line when the skill in the app differs from the tool's, as a reminder.

## Before an app exists

`osfx agent init --global` writes the skill to `~/.agents/skills` and `~/.claude/skills`, with a second skill, `osfx-new`, that installs the tool and creates an app. Use it so an agent can start a project from nothing.

The files also form an [Agent Plugins](https://agent-plugins.org) package in the repository's `plugin/` folder (`plugin.json` and `skills/`). It is private with the repository.

## What is in the skill

- `osfx/SKILL.md`: the loop, structure, endpoint shape, errors, data, tests, and a table of what to read next.
- `osfx/references/`: files, mail, cache and live events; messages; sagas and jobs; webhooks; tenancy; sign-in and secrets; Aspire; every `OSFX` code.
