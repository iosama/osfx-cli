---
description: Upgrade an Osfx app to a newer Osfx version and verify it.
argument-hint: "version (optional)"
---

Version: $ARGUMENTS (empty means the newest)

1. Commit or ask the user to commit first. `osfx check` must pass before you start; report it if it doesn't.
2. `osfx update self --check`, then `osfx update self` (`--version <v>` for a given one) after the user agrees.
3. Set every `Osfx` and `Osfx.*` package version in the app to the same version as `osfx --version`.
4. Read the release notes for each version in between: https://osfx.dev/docs/changelog. Apply every `upgrade` entry.
5. `osfx skills install`, so the app's skills match the tool.
6. `osfx check` until it prints `osfx check: ok` (the `osfx-fix-rule` skill for new rules). A model change the upgrade brought needs `osfx make:migration <Name>`.
