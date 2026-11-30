---
id: 79
slug: derive-current-verification-freshness-and-lifecycle-for-okf-v0-3
title: "Derive current verification, freshness and lifecycle for OKF v0.3"
kind: exec-plan
created_at: 2026-11-21T19:41:59Z
intention: "intention_01m7zt22mkewhvtr947rn29ezp"
master_plan: "docs/masterplans/12-support-open-knowledge-format-v0-3.md"
provenance:
  created_by:
    model: "gpt-6.2-astra"
    harness: "codex-cli"
    at: 2026-11-21T19:41:59Z
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-21T20:08:21Z
      mode: "update"
      note: "Reconciled v0.3 scope and acceptance cases against the specification and existing compatibility contracts."
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      mode: "update"
      note: "Separated empty or ignored generation from an unknown comparison time and clarified the resolver dependency."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T22:24:13Z
      mode: "implement"
      note: "Implemented instant-based trust and freshness with opt-in replacement traversal."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Trust and lifecycle cases distinguish legacy log dating, empty values and time boundaries."
---

# Derive current verification, freshness and lifecycle for OKF v0.3

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


A reviewer sees whether anyone verified the current text, when it needs checking again, and where a deprecated concept moved.


## Progress


- [x] (2026-11-30) Compare offset and date-only timestamps as instants. Both suites passed with fixed verification and freshness boundaries, actor round trips and UTC log dating.
- [x] (2026-11-30) Add the opt-in current view with stable results, legacy path policy, cycle diagnostics and continued raw house-status queries.


## Surprises & Discoveries


## Decision Log

2026-11-30. Unknown change time for a recognized generator suppresses current verification and produces an advisory when usable checks are recorded. The raw historical checks and the legacy log-date fallback remain available.


## Outcomes & Retrospective

The Acme gross-margin deadline parsed as an instant in both trust and show. Its current view followed the deprecated metric to the stable replacement. Focused CLI cases kept a historical human review visible while reporting unverified, and detected a replacement cycle without losing the ordinary concept view.


## Context and Orientation


In okf-core/src/Okf/Trust.hs, trustTier sees only events, latestVerification compares raw text and staleness takes a Day. In Document.hs a Verification can omit its time. Actor.hs recognizes human, process and producer forms. The CLI trust and show paths both derive these values. House status vocabularies must remain queryable, as recorded in mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-1.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 7](../adr/7-okf-v0-1-legacy-fallback-policy.md), [ADR 8](../adr/8-derived-not-stored-trust-and-credibility.md), [ADR 15](../adr/15-querying-a-bundle-and-where-filter-semantics-live.md).


## Plan of Work


**Milestone 1. Compare timestamps as instants and report current verification.** Implement one pure §5 parser for RFC 3339 timestamps with offset and date-only UTC midnight, quoted or native. Cover generated.at, verified[].at, stale_after, sources[].last_modified and usage_window endpoints (including per-source overrides). Use actual instants for ordering and equality, including fractions and offsets. Apply valid events with both by and at, at or after generated.at, to every version. An absent or §11.2-empty generated value means all valid events qualify. Ignore a generated entry missing its required by member under §11.2 and retain its raw value for diagnostics. For a valid generated actor with a missing/unreadable comparison time, document conservative unverified behavior and warn when comparison is impossible. Read the clock once per report. Support team and arbitrary scheme:id actors with opaque IDs, including slash, as non-human. Preserve exact raw values.

**Milestone 2. Expose lifecycle state and follow explicit replacement links in a current-knowledge view.** Share the derivations between trust, show and any derived query/filter fields. Treat absent/null/empty status as stable, preserve unknown status for display, and exclude it from a current-only selection. Keep malformed nonempty stale_after visibly malformed, and empty equivalent to absent. Read superseded_by on deprecated concepts, preserve original IDs, and offer an opt-in current view that can follow replacements, with missing, cyclic and external targets handled without recursion or external IO. Use the shared resolver from the graph work when integrating that view. Preserve ordinary raw queries on house statuses. Document the old-path stub for moves.


## Concrete Steps


From the okf repository root, enter the project shell. Capture the current behavior in the named test suites, implement the milestones, and rerun the tests.

```bash
nix develop --no-write-lock-file
cabal test okf-core-test okf-cli-test
```


Exercise the public command against the worked example from the specification package.

```bash
spec_dir=$(mori path mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format | tail -1)
sample="$spec_dir/bundles/acme_retail"
cabal run exe:okf -- trust "$sample"
cabal run exe:okf -- show "$sample" metrics/gross-margin
```

The gross-margin row accepts its UTC deadline and reports freshness relative to the supplied clock. Use the fixed instants below for assertions independent of the run date.


## Validation and Acceptance


At generated 12:00Z, a human check at 12:30+01:00 is historical, a team check at 12:00Z gives machine-confirmed, and a human check exactly at generation gives human-reviewed. Missing by/at and timezone-free datetimes confer no trust. Check absent, null, empty-string and empty-list generated values with a valid human event, and a mapping missing by. A by-only generation with a valid human event stays unverified and reports the unknown comparison time. The legacy timestamp used for log dating under ADR 7 must never stand in for generated.at in the trust calculation. Keep historical events inspectable. Assert freshness just before, exactly at and after a sub-day deadline. Query an Accepted house ADR by raw value but omit it from the current view. A deprecated A→B resolves to B, and a cycle terminates with a diagnostic. Trust and show agree.


Use the same actor reader for generated.by, verified[].by and sources[].author. Round-trip a team identity and a custom scheme with an opaque identifier in each position. Only a current individual human verifier grants human-reviewed. Exercise a malformed nonempty non-string stale_after separately from the §11.2 empty values. Present the malformed value in trust and show. Verify that an author changing only formatting leaves generated.at intact. A stable concept carrying superseded_by stays the selected concept. A deprecated stub with no usable replacement remains inspectable at its old ID. Exercise the offset boundary in Okf.Validation.conceptGeneratedDate, which currently takes the first ten characters. When deriving a UTC log day, equivalent generated.at instants must yield the same day. Keep that log advisory independent of content freshness.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


Start after completion of [docs/plans/76-read-and-edit-mixed-okf-v0-3-bundles-safely.md](76-read-and-edit-mixed-okf-v0-3-bundles-safely.md). Own §5 typed readers, instant arithmetic, actors and the lifecycle view. Expose the same pure operations to CLI and profile integration. Replacement traversal requires milestone 1 of [docs/plans/78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md](78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md); chronological work can start independently.
