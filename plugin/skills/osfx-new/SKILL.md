---
name: osfx-new
description: Create a new Osfx app (a .NET 11 API with the Osfx layer) or install the osfx CLI. Use when the user wants to start a new Osfx project, pick its structure (single project, modular monolith or multi-service) and batteries, or when `osfx` is not installed. After the app exists, use the osfx-feature skill.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and, only for `aspire run`, Docker.
metadata:
  version: "0.8-preview"
---

# Starting an Osfx app

The `osfx` tool and the Osfx packages are public. No login is needed.

1. Check `dotnet --list-sdks` shows an 11.x SDK; if not, stop and send the user to https://dotnet.microsoft.com/download.
2. Check `osfx --version`. If it is missing, install it:
   ```bash
   curl -fsSL https://raw.githubusercontent.com/iosama/osfx-cli/main/install.sh | bash          # macOS, Linux
   irm https://raw.githubusercontent.com/iosama/osfx-cli/main/install.ps1 | iex                  # Windows PowerShell
   ```
   If the user prefers a .NET tool: `dotnet tool install -g Osfx.Cli --prerelease`.
   On macOS and Linux, if `osfx` still isn't found, run it as `~/.osfx/bin/osfx` and tell the user the PATH line the script printed.
   A version ending `-daily` is a contributor build from a private feed. If its restore fails with `NU1101` or 401, tell the user to run the daily setup in CONTRIBUTING.md of https://github.com/iosama/osfx-cli. Never print, ask for or write their token.
3. Ask the user for the app name, then these (or choose the default), before creating:
   - `--structure single|modular-monolith|multi-service` (default `single`; modular puts each area in its own module with build-enforced boundaries; multi-service writes API and worker hosts that share an AppHost and Contracts).
   - `--with cache,files,mail,broadcasting,messaging,webhooks,jobs,tenancy,ai,search,mcp` and `--without identity` (token-only services). Identity can only be chosen now, not added later.
   - `agents`, `agent-auth`, `api-keys` (needs tenancy), `webhook-inbox` and `operator` add tables: run `osfx add <battery>` after creating, not `--with`.
   - `--frontend react` also makes a React web app in `web/` (needs Node 22.18+ and pnpm) on shadcn/ui with Base UI, and a typed client in `client/`. Or later with `osfx add web`. For organisation pages pass `--with tenancy,mail` (`osfx add tenancy` adds none to an existing web app). Suggest shadcn's skill as an option: `osfx skills install --with shadcn` (`--with dotnet,aspire` adds those teams' skills; only when the user wants them).
   - `--apphost project|file`.
4. Create and check it; pass every option as an argument, not through prompts:
   ```bash
   osfx new Shop
   cd Shop && git init && osfx check     # expect "osfx check: ok"
   # multi-service: osfx make:service Catalog   (or --kind worker)
   ```
5. Tell the user to run `dotnet dev-certs https --trust` once, then `dotnet run --project src/Shop` (https://localhost:7080) or `aspire run` (needs Docker).

The new app already contains `AGENTS.md` and the Osfx skills (`.agents/skills/osfx-*` and `.claude/skills/osfx-*`). Read `osfx-feature`'s `SKILL.md`, then continue: `osfx map`, then `osfx make:feature <Area>/<VerbNoun>`.

Docs: https://osfx.dev/docs/getting-started (all pages: https://osfx.dev/llms.txt).
