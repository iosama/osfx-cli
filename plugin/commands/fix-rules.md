---
description: Fix every OSFX build error in an Osfx app without skipping a rule.
argument-hint: "rule id or project (optional)"
---

Scope: $ARGUMENTS

1. `osfx check --no-tests` and list the `OSFX` errors.
2. Fix them with the `osfx-fix-rule` skill, one rule at a time. Fix the code: no `[AllOwners]`, `#pragma`, `NoWarn` or lower severity unless the user says so.
3. `osfx check --filter "Category!=Aspire"` until it prints `osfx check: ok`.
4. Report what each fix changed, and anything that needs the user's decision.
