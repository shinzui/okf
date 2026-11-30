---
type: Friction Entry
title: "Two pinned profile rejections rely on duplicate YAML keys"
description: "The Verification Evidence catalog tests fail at YAML parsing before reaching their intended URI and vocabulary diagnostics."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-11-30T22:51:20Z"
frictionId: FRIC-8
status: "resolved"
impact: detour
kind: tooling
origin: "mori://shinzui/okf"
affects: "mori://shinzui/okf-profiles/profiles/verification-evidence"
affectedVersion: "v0.25.0"
plan: "docs/plans/82-support-okf-v0-3-in-the-authoritative-profile-catalog.md"
workaround: "Keep the invalid field as its only declaration and rerun the existing exact diagnostic script."
resolution: "The catalog rejections now keep a single invalid field, and the Verification Evidence test passes with the intended diagnostic."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-11-30T22:53:50Z"
    change: "Status set to resolved."
---
# Two pinned profile rejections rely on duplicate YAML keys

## Attempted

Run scripts/test-verification-evidence-profile.sh with the OKF v0.3 candidate.

## Encountered

The produced and appliesTo rejection fixtures each appended a second declaration of the field they meant to mutate.

```text
invalid YAML frontmatter: duplicate YAML key: produced; invalid YAML frontmatter: duplicate YAML key: appliesTo
```

## Workaround

Keep the invalid field as its only declaration and rerun the existing exact diagnostic script.
