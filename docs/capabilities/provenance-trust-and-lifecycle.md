---
title: "OKF v0.3 provenance, trust, and lifecycle readings"
type: Capability
description: "Read and write generated, verified, sources, usage-window, status, and stale-after facts, then derive trust tiers and staleness without storing inferred values."
generated:
  by: codex-cli/gpt-6.2-sol
  at: "2026-11-30T22:39:33Z"
capabilityId: CAP-13
provider: mori://shinzui/okf
status: shipped
stability: stable
since: 0.5.0.0
packages:
  - okf-core
  - okf-cli
interface:
  - Okf.Actor
  - Okf.Document
  - Okf.Trust
  - okf trust
  - okf sources
evidence:
  - kind: test
    resource: okf-core/test/Main.hs
    proves: Actor classification, trust tiers, latest verification, inclusive staleness, source parsing, usage-window overrides, round trips, and strict source diagnostics are tested.
  - kind: example
    resource: examples/okf-v0-3
    proves: The worked bundle demonstrates current human review, freshness, singleton sources and a deprecated replacement stub.
  - kind: guide
    resource: docs/user/okf-v0-3.md
    proves: Adoption, interpretation, migration, and pipeline-gating guidance covers the v0.3 trust transition and migration.
---

# OKF v0.3 provenance, trust, and lifecycle readings

The document API preserves who generated content, who independently verified
it, what source material informed it, how often and when sources were used, the
content lifecycle status, and any explicit staleness deadline. Typed setters let
producers write those shapes without assembling raw YAML.

`Okf.Trust` derives `unverified`, `machine-confirmed`, or `human-reviewed` from
the current verification events on every read. It also evaluates `stale_after`
against an instant supplied by the caller. The CLI reports both readings and lists recorded source
credibility signals without ranking them.

## Limits

- Trust is an evidence signal, not authorization or proof that a claim is true.
- Staleness depends only on the declared deadline and caller-supplied current
  instant; absence means no deadline was declared, not that content is fresh.
- Source resources are intentionally not fetched or globally path-checked.
