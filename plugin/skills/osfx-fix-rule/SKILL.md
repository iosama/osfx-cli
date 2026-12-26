---
name: osfx-fix-rule
description: Fix an OSFX build error (OSFX001 to OSFX039) in an Osfx app. Use when a build or osfx check reports an OSFX code, or before suppressing or lowering a rule.
license: Apache-2.0
compatibility: Needs the .NET 11 SDK and the osfx CLI.
metadata:
  version: "0.7-preview"
---

# Fixing an OSFX error

1. Read the whole message: it is one line and names the fix. `osfx explain OSFXnnn` says why the rule exists.
2. Find the code in [references/rules.md](references/rules.md): the message, the fix, and the code fix an editor offers.
3. Fix the code, then `osfx check`.

## Skipping a rule

Don't, unless the user says so. The rules guard data other people own.

- Never use `[AllOwners]`, `#pragma`, `NoWarn` or a lower severity to get a build passing: ask first.
- An `OSFX` `#pragma` or `[SuppressMessage]` needs their reason (`// reason: ...`, `Justification = "..."`; OSFX039). Never invent one.
- When a severity must change, use `osfx.json` `"rules": { "OSFX007": "warning" }` or `.editorconfig` `dotnet_diagnostic.OSFX007.severity = …` (`error` \| `warning` \| `suggestion` \| `none`) instead of a pragma. A rule pack's ids (`ACME001`) are set the same way.
- A rule that is wrong for a real case is a bug: tell the user to report it.

Docs: https://osfx.dev/docs/reference/analyzers
