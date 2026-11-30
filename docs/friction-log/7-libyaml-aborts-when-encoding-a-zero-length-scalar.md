---
type: Friction Entry
title: "Libyaml aborts when encoding a zero-length scalar"
description: "The pinned Haskell binding passes a null empty ByteString pointer to the C scalar initializer, aborting the test process."
generated:
  by: "codex-cli/gpt-6.2-sol"
  at: "2026-11-30T21:57:19Z"
frictionId: FRIC-7
status: "accepted"
impact: detour
kind: tooling
origin: "mori://shinzui/okf"
affects: "mori://snoyberg/yaml/packages/libyaml"
affectedVersion: "0.1.4"
plan: "docs/plans/76-read-and-edit-mixed-okf-v0-3-bundles-safely.md"
workaround: "Pass a zero-length slice backed by a nonempty ByteString so the C call gets a non-null pointer."
resolution: "The frontmatter writer supplies a non-null buffer for empty YAML strings and tests that they remain strings after a round trip."
amended:
  - by: "codex-cli/gpt-6.2-sol"
    at: "2026-11-30T22:01:24Z"
    change: "Keep the workaround local to the scalar emitter and exercise it in the core YAML test."
---
# Libyaml aborts when encoding a zero-length scalar

## Attempted

Encode an empty string through Text.Libyaml.encode in the YAML core scalar round-trip test.

## Encountered

The libyaml scalar event initializer asserted that the value pointer was null.

```text
Assertion failed: (value), function yaml_scalar_event_initialize, file api.c, line 840.
```

## Workaround

Pass a zero-length slice backed by a nonempty ByteString so the C call gets a non-null pointer.
