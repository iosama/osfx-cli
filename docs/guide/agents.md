# Coding agents

<!-- description: Set up Claude Code, Codex, Copilot, Cursor or another coding agent to create and change Osfx apps, and check its work. -->

Get a coding agent to create an Osfx app, add features to it, and prove they work. You install the skills, give the agent a job, review the result, and keep the skills current.

This page is about agents that write your code. To let an agent *use* your running app, see [let an agent use your app](#let-an-agent-use-your-app).

**You need:** a coding agent that runs shell commands and reads [Agent Skills](https://agentskills.io) (Claude Code, Codex, OpenCode, GitHub Copilot, Cursor and others), and the [.NET 11 SDK](https://dotnet.microsoft.com/download).

## Start from nothing

Install the skills once, on macOS or Linux:

```bash
curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/scripts/install-skills.sh | bash
```

If `osfx` is already installed (any system), this does the same:

```bash
osfx skills install --global
```

Both write the [skills](#what-is-in-the-skills) to `~/.agents/skills` and `~/.claude/skills`. `osfx-new` installs the tool and creates an app; the others are for working in it. Restart the agent, then paste:

```text
Use the osfx-new skill to set up Osfx and create my first app.

- If `osfx` isn't installed, install it as the skill says.
- Ask me for the app name and which batteries I want, then run `osfx new` with those options as arguments.
- Run `osfx check` until it prints "osfx check: ok".
- Then tell me how to run the app, and use the osfx-feature skill for every change after that.
```

Without installing anything first, this also works if your agent can read a URL:

```text
Create a new .NET app with Osfx. Read https://osfx.dev/new.md and follow it.
```

## Work in an app

A new app already has what the agent needs:

| File | Read by |
|---|---|
| `AGENTS.md` | Any agent; it points at the skills |
| `CLAUDE.md` | Claude Code; it points at `AGENTS.md` |
| `.agents/skills/osfx-*/` | The cross-client convention |
| `.claude/skills/osfx-*/` | Claude Code and clients that also scan it |

Open the app’s root folder in your agent and describe the job. Say who may call it, whose data it touches, and how you’ll know it works:

```text
Add orders. A signed-in user can create, list, show, update and delete their own orders.
An order has a product (up to 200 characters) and a quantity of at least 1.
Test that one user can't see another's order. Run osfx check until it passes.
```

The agent’s loop is:

| Command | What it does |
|---|---|
| `osfx map` | Lists endpoints and models, instead of reading the whole repository |
| `osfx make:feature Orders/CreateOrder` | Writes the endpoint and a failing test |
| `osfx check` | Builds, runs the analyzers and tests; prints only problems |

## Review what it did

Check the work yourself before you accept it.

1. Run `osfx check` yourself. It should end with `osfx check: ok`.
2. Read its list of skipped rules (`[AllOwners]`, `#pragma`, `NoWarn`). The skill tells the agent to ask you first.
3. Read any new migration under `Data/Migrations`. A rename should be `RenameColumn`, not a drop and an add.
4. Read the tests. Is there one where a second user is refused?

## Give it the docs

When the skills aren’t enough, point the agent at these:

| URL | Holds |
|---|---|
| `https://osfx.dev/llms.txt` | Every page, with a one-line description |
| `https://osfx.dev/llms-full.txt` | All pages in one file |
| `https://osfx.dev/docs/getting-started.md` | Any one page as Markdown: add `.md` to its address |

For logs and traces from a running app, set up [Aspire’s agent tools](aspire.md#agents).

An agent that speaks MCP can also run [`osfx mcp`](../reference/cli.md#osfx-mcp) in the app: it lists the app’s batteries, explains rules and runs the check as tools.

## Update or restore the skills

The `osfx` command keeps the skills in step with your version.

```bash
osfx skills check      # exit 1 when a skill is missing or out of date
osfx skills install    # write this tool's skills, replacing older copies
```

After you update the `osfx` tool, [`osfx upgrade`](../reference/cli.md#osfx-upgrade) moves an app to it, skills included; `osfx skills install` refreshes only the skills. A passing `osfx check` prints a reminder when the skills in the app differ from the tool’s. `install` replaces copies you edited: to change a skill, put your version in `.osfx/skills/`, which wins. An app made by an older tool has a single `osfx` skill: `install` removes it, and says which of your guide files still name it.

`--target claude` writes only `.claude/skills/`; `--target codex`, `cursor` or `agents` writes only `.agents/skills/`, which those three read. The default is `all`.

A [module package](../reference/cli.md#a-module-package) added with `osfx add` brings its own skills; `install` and `check` cover them as well.

`osfx agent init`, `update` and `check` still work for one release and print a deprecation note.

## Companion skills

Skills other teams publish. They are optional, Osfx ships no copy of them, and nothing installs them unless you ask:

```bash
osfx skills install --with dotnet,aspire
```

| `--with` | Installs | From, pinned to |
|---|---|---|
| `shadcn` | shadcn/ui’s skill, for an app [with a web app](frontend.md#for-coding-agents) | [shadcn-ui/ui](https://github.com/shadcn-ui/ui), `shadcn@4.24.1` |
| `dotnet` | `csharp-expert`, `csharp-refactoring`, `dotnet-webapi`, `msbuild`, `optimizing-ef-core-queries` | [dotnet/skills](https://github.com/dotnet/skills), commit `33c0c744` |
| `aspire` | `aspire`, `aspire-deployment`, `aspire-monitoring`, `aspire-orchestration`, `aspire-terminals` | [microsoft/aspire-skills](https://github.com/microsoft/aspire-skills), `v0.0.6` |

They need pnpm, git and access to GitHub. The [skills](https://skills.sh) installer writes them into the same folders and records the commit in `skills-lock.json`. Osfx lists each one under `"skills"` in `osfx.json`, so a later `osfx skills install` puts back one that is missing or whose pin moved, and `osfx skills check` reports it.

`osfx.json` holds one pin per companion, so when a pin moves, every folder that has the companion is refreshed, also one `--target` left out. To stop using one, remove its line and its folders. They are not Osfx’s text: read them before you rely on them, and where one differs from the `osfx-*` skills, follow those.

## What is in the skills

Each skill has a `SKILL.md`, and a skill can have `references/` the agent reads only when the task needs them. Every `SKILL.md` carries the version of the tool it came with (`metadata.version`).

| Skill | For |
|---|---|
| `osfx-new` | Install the tool and create an app |
| `osfx-feature` | Endpoints, data, tests, access rules, the web app |
| `osfx-module` | Adding a battery, app modules and built-in modules |
| `osfx-check` | Running `osfx check` and reading what it prints |
| `osfx-fix-rule` | Fixing an `OSFX` error: every rule, its fix and code fix |
| `osfx-agent-tools` | `[Tool]` endpoints for AI agents |
| `osfx-customize` | `osfx.json`, template and skill overrides, rule packs, commands |
| `osfx-<battery>` | One per battery, such as `osfx-tenancy` or `osfx-files` |

The same files form an [Agent Plugins](https://agent-plugins.org) package (`plugin.json` and `skills/`) in the `plugin/` folder of [iosama/osfx-cli](https://github.com/iosama/osfx-cli/tree/main/plugin).

### As a plugin

Claude Code and Codex install it from that repository. It adds hooks to the skills, and in Claude Code two agents and a few recipes:

```bash
claude plugin marketplace add iosama/osfx-cli
claude plugin install osfx@osfx
```

For Codex:

```bash
codex plugin marketplace add iosama/osfx-cli
codex plugin add osfx@osfx
```

Codex asks you to review the hooks in `/hooks` first. It takes the skills and hooks only: its plugins can’t add agents or commands.

| Claude Code | For |
|---|---|
| `osfx-builder` agent | Builds one feature end to end |
| `osfx-reviewer` agent | Checks and reviews a change without editing it |
| `/osfx:add-feature` | Build a feature, then review it |
| `/osfx:fix-rules` | Fix every `OSFX` error without skipping a rule |
| `/osfx:check-app` | Report what is wrong, change nothing |
| `/osfx:upgrade-app` | Move the app to a newer Osfx version |

After an edit, a hook reminds the agent to run `osfx check` (once a session), to add a migration after a change in `Data/`, and not to edit `client/gen/`. It builds nothing.

When the agent is about to finish, a second hook runs `osfx hook stop`. If the change added a [layout warning](../reference/cli.md#osfx-check), the agent is sent back once to fix it, then let go. Warnings cover two types in one file, an entity in the `DbContext` file, a file over 250 lines and an untested endpoint. It does nothing outside an Osfx app, or without the `osfx` CLI.

## Let an agent use your app

An agent outside your app can call your endpoints as one of your users, once you mark them with `[Tool]`. How it signs in depends on where your users’ accounts are:

| Your users are | Use |
|---|---|
| Accounts in your app (what `osfx new` gives you) | [Agent Auth](agent-auth.md): each agent has its own key, and your user approves it |
| In an external identity provider | [MCP](tools.md#serve-them-over-mcp): the client sends the provider’s token |

**MCP can’t sign in your app’s own accounts.** `/mcp` refuses cookies and your app issues no tokens. The provider’s users aren’t your app’s users, even with the same email.

To mark endpoints, choose who confirms a write, and test a tool call, follow [tools](tools.md).
