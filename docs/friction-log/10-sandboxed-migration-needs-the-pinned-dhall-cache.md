---
type: Friction Entry
title: "Sandboxed migration needs the pinned Dhall cache"
description: "The Seihou Codex batch cannot fetch the locked ADR descriptor even when the parent shell validates it."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-11-30T23:00:41Z"
frictionId: FRIC-10
status: "resolved"
impact: detour
kind: environment
origin: "mori://shinzui/okf"
affects: "mori://shinzui/seihou/packages/seihou-cli"
affectedVersion: "v0.16.0.2"
plan: "docs/plans/83-migrate-existing-bundles-to-okf-v0-3-with-seihou-blueprints.md"
workaround: "Prewarm the frozen import with the same validation command and supply its semantic cache through XDG_CACHE_HOME without changing the descriptor."
resolution: "The prepared semantic cache ran from Seihou’s mounted reference directory outside Git metadata. The ADR trial and migrated bundle passed under the original hash-pinned descriptor."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-11-30T23:08:46Z"
    change: "Status set to resolved."
---
# Sandboxed migration needs the pinned Dhall cache

## Attempted

Run the installed v0.3 migration blueprint with the Codex workspace-write provider against a plain and pinned-profile fixture.

## Encountered

The plain bundle migrated. The agent blocked the ADR bundle before edits because the original frozen descriptor could not be fetched inside the sandbox.

```text
It cannot load the pinned remote profile because the host is inaccessible in this environment.
```

## Workaround

Prewarm the frozen import with the same validation command and supply its semantic cache through XDG_CACHE_HOME without changing the descriptor.
