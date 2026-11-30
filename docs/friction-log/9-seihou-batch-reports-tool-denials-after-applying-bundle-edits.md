---
type: Friction Entry
title: "Seihou batch reports tool denials after applying bundle edits"
description: "An unattended Claude Seihou run changed the intended consumer bundle files before Seihou reported rejected shell calls."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-11-30T22:55:48Z"
frictionId: FRIC-9
status: "accepted"
impact: detour
kind: interface
origin: "mori://shinzui/okf"
affects: "mori://shinzui/seihou/packages/seihou-cli"
affectedVersion: "v0.16.0.2"
plan: "docs/plans/83-migrate-existing-bundles-to-okf-v0-3-with-seihou-blueprints.md"
workaround: "Keep the first disposable checkout for evidence, grant routine read and staging patterns in the blueprint, and rerun the packaged candidate from a fresh checkout with the supported workspace-write Codex provider."
resolution: "The workspace-write Codex batch path completed migration and the independent fixture check passed. The blueprint allows the routine read and scratch staging commands used by Claude."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-11-30T23:08:45Z"
    change: "Status set to accepted."
---
# Seihou batch reports tool denials after applying bundle edits

## Attempted

Run seihou agent run migrate-okf-bundles-to-v0-3 --batch on a receipt-free disposable checkout.

## Encountered

The run exited nonzero reporting 11 refused Claude tool calls. The independently checked migration diff already had all three intended file changes.

```text
Claude refused 11 tool calls during this unattended run. An unattended run cannot approve tools. Inspect the working diff.
```

## Workaround

Keep the first disposable checkout for evidence, grant routine read and staging patterns in the blueprint, and rerun the packaged candidate from a fresh checkout with the supported workspace-write Codex provider.
