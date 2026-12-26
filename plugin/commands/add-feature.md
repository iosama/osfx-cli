---
description: Add a feature to an Osfx app end to end, then have it reviewed.
argument-hint: "what the feature should do"
---

Feature: $ARGUMENTS

1. Say in a few lines which endpoints, entities and access rules it needs. Ask only if ownership or access is unclear.
2. Build it with the `osfx-feature` skill (the `osfx-builder` agent for a large one): `osfx map`, `osfx make:entity`, `osfx make:feature`, the test, `osfx make:migration <Name>` when the model changed. With `web/`, the screen too.
3. `osfx check --filter "Category!=Aspire"` until it prints `osfx check: ok`.
4. Give the change to the `osfx-reviewer` agent and fix what it fails.
