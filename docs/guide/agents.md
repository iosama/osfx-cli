# Coding agents

<!-- description: Set up Claude Code, Codex, Copilot, Cursor or another coding agent to create and change Osfx apps, and check its work. -->

Get a coding agent to create an Osfx app, add features to it, and prove they work.

This page is about agents that write your code. To let an agent *use* your running app, see [Agent access](../use-cases/agent-access.md).

**You need:** a coding agent that runs shell commands and reads [Agent Skills](https://agentskills.io) (Claude Code, Codex, OpenCode, GitHub Copilot, Cursor and others), and the [.NET 11 SDK](https://dotnet.microsoft.com/download).

## Start from nothing

Install the skills once, on macOS or Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/install-skills.sh | bash
```

If `osfx` is already installed (any system), this does the same:

```bash
osfx agent init --global
```

Both write two skills to `~/.agents/skills` and `~/.claude/skills`: `osfx-new` (install the tool, create an app) and `osfx` (work in it). Restart the agent, then paste:

```text
Use the osfx-new skill to set up Osfx and create my first app.

- If `osfx` isn't installed, install it as the skill says.
- Ask me for the app name and which batteries I want, then run `osfx new` with those options as arguments.
- Run `osfx check` until it prints "osfx check: ok".
- Then tell me how to run the app, and use the osfx skill for every change after that.
```

Without installing anything first, this also works if your agent can read a URL:

```text
Create a new .NET app with Osfx. Read https://osfx.dev/new.md and follow it.
```

## Work in an app

A new app already has what the agent needs:

| File | Read by |
|---|---|
| `AGENTS.md` | Any agent; it points at the skill |
| `CLAUDE.md` | Claude Code; it points at `AGENTS.md` |
| `.agents/skills/osfx/` | The cross-client convention |
| `.claude/skills/osfx/` | Claude Code and clients that also scan it |

Open the app's root folder in your agent and describe the job. Say who may call it, whose data it touches, and how you'll know it works:

```text
Add orders. A signed-in user can create, list, show, update and delete their own orders.
An order has a product (up to 200 characters) and a quantity of at least 1.
Test that one user can't see another's order. Run osfx check until it passes.
```

The agent's loop is:

| Command | What it does |
|---|---|
| `osfx map` | Lists endpoints and models, instead of reading the whole repository |
| `osfx make:feature Orders/CreateOrder` | Writes the endpoint and a failing test |
| `osfx check` | Builds, runs the analyzers and tests; prints only problems |

## Review what it did

1. Run `osfx check` yourself. It should end with `osfx check: ok`.
2. Read its list of skipped rules (`[AllOwners]`, `#pragma`, `NoWarn`). The skill tells the agent to ask you first.
3. Read any new migration under `Data/Migrations`. A rename should be `RenameColumn`, not a drop and an add.
4. Read the tests. Is there one where a second user is refused?

## Give it the docs

When the skill isn't enough, point the agent at these:

| URL | Holds |
|---|---|
| `https://osfx.dev/llms.txt` | Every page, with a one-line description |
| `https://osfx.dev/llms-full.txt` | All pages in one file |
| `https://osfx.dev/docs/getting-started.md` | Any one page as Markdown: add `.md` to its address |

For logs and traces from a running app, set up [Aspire's agent tools](aspire.md#agents).

## Update or restore the skill

```bash
osfx agent init       # write the skill; files you changed are kept
osfx agent update     # replace them with this tool's version
```

Run `osfx agent update` after you upgrade the `osfx` tool. A passing `osfx check` prints a reminder when the skill in the app differs from the tool's.

## What is in the skill

- `osfx/SKILL.md`: the loop, the shape of an endpoint, the rules the build enforces, and what to read next.
- `osfx/references/`: detail the agent reads only when the task needs it.

An app with a [web app](frontend.md#for-coding-agents) also gets skills for its components.

The same files form an [Agent Plugins](https://agent-plugins.org) package (`plugin.json` and `skills/`) in the `plugin/` folder of [iosama/osfx-cli](https://github.com/iosama/osfx-cli/tree/main/plugin).

### As a plugin

Claude Code and Codex install it from that repository, and it adds a stop hook to the skills:

```bash
claude plugin marketplace add iosama/osfx-cli
claude plugin install osfx@osfx
```

For Codex, run `codex plugin marketplace add iosama/osfx-cli`, then install `osfx` from `/plugins`. Codex asks you to review the hook in `/hooks` first.

When the agent is about to finish, the hook runs `osfx hook stop`. If the change added a [layout warning](../reference/cli.md#osfx-check) (several types in one file, an entity in the DbContext file, a file over 250 lines, an endpoint no test calls), the agent is sent back once to fix it, then let go. It does nothing outside an Osfx app, or without the `osfx` CLI.
