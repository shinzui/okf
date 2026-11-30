---
id: 83
slug: migrate-existing-bundles-to-okf-v0-3-with-seihou-blueprints
title: "Migrate existing bundles to OKF v0.3 with Seihou blueprints"
kind: exec-plan
created_at: 2026-11-21T20:10:07Z
intention: "intention_01m7zt22mkewhvtr947rn29ezp"
master_plan: "docs/masterplans/12-support-open-knowledge-format-v0-3.md"
provenance:
  created_by:
    model: "gpt-6.2-astra"
    harness: "codex-cli"
    at: 2026-11-21T20:10:07Z
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      mode: "update"
      note: "Separated the reader upgrade from declaration changes and corrected preview and edge checks."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Migration evidence covers old and candidate readers, applicable edges and repeat runs."
---

# Migrate existing bundles to OKF v0.3 with Seihou blueprints

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


A maintainer can run one Seihou blueprint on a checkout containing v0.2 bundles, identify which bundles can move to v0.3, and migrate each eligible bundle with a reproducible validation result. A repository that already adopted a catalog blueprint can reach the same migration instructions through its versioned upgrade path.


## Progress


- [ ] Register and render the v0.3 migration blueprint and applicable adoption-blueprint migration edges.
- [ ] Demonstrate migration, conflict reporting and a clean repeat run on representative consumer checkouts.


## Surprises & Discoveries


## Decision Log


## Outcomes & Retrospective


## Context and Orientation


Implement in `mori://shinzui/okf-profiles`. The catalog-relative filenames below belong to that project. The existing cross-family blueprint detects governing profiles from Mori bundle declarations, local descriptors and validation scripts. Its runbook explains why a receipt-free repository needs a standalone agent run. Use its packaging as a precedent. Its v0.1-to-v0.2 instructions are specific to that transition. [Existing blueprint](mori://shinzui/okf-profiles/templates/migrate-okf-bundles-to-v0-2) · [Runbook](mori://shinzui/okf-profiles/docs/migrate-okf-bundles-to-v0-2-blueprint)

A migration edge is an upgrade prompt selected by the consumer’s catalog-version window. Catalog ADR 7 requires the blueprint version, Seihou registry entry and Mori template metadata to match the catalog tag. An edge starts at the last catalog release before the change. The format declaration in a bundle is a separate version. [Catalog ADR 7](mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-7)

The specification is SPEC.md §§5, 6, 8, 11–13 in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`. Trust is derived from recorded events, the declared version governs compatibility, and the existing bootstrap command installs a frozen descriptor. Migration must inspect and preserve local overrides. [Trust](../adr/8-derived-not-stored-trust-and-credibility.md) · [Version declarations](../adr/10-okf-version-declaration-and-best-effort-reading.md) · [Profile bootstrap](../adr/20-profile-bootstrap-writes-a-frozen-pin-and-never-upgrades.md)


## Plan of Work


**Milestone 1. Package the migration for both entry points.** Add `blueprints/migrate-okf-bundles-to-v0-3/` with blueprint.dhall, prompt.md, README.md and shared migration guidance under files/. Register the blueprint in seihou-registry.dhall and in the template and documentation entries of mori.dhall. The public run command must work for a consumer with no Seihou receipt. Use the profile-by-profile decisions from the catalog plan to identify existing adoption blueprints whose installed bundle contract changes. Add an edge to each affected blueprint and reuse the same migration guidance. Retain the standalone v0.2 recipe for consumers targeting that version. Determine catalog release boundaries from actual tags and consumer pins when implementing. Test a matching and a nonmatching version window.

**Milestone 2. Migrate one bundle at a time.** First inventory roots, their exact declarations, descriptors and pin sources, including overrides and validation commands. Distinguish plain bundles from profiled bundles. Teach the prompt to report each bundle’s proposed changes and ambiguities before editing. For undeclared bundles use the actual content and legacy conventions as evidence. Identify v0.1 prerequisites and route profiled v0.1 bundles through the applicable older recipe. A plain v0.2 bundle can migrate using core validation alone. Report unknown future declarations and unresolved profile identities individually. A repository with no eligible bundle completes with a no-op report.

Compare each path field’s old and proposed targets using the candidate reader. For example, if a nested concept’s bare path reaches a known file only through the legacy root fallback, write an explicit root-relative URI reference that reaches that same file. Retain valid file-relative paths. Preserve external URIs and source scope descriptions. Report ambiguous intent, escaping paths and unresolved required targets with the originating field and path. Keep that bundle at its original declaration until resolved. Record the pre-upgrade tier with the v0.2-era reader (for the fixture, okf 0.13.0.0), or use its captured output with binary revision and original fixture. Run the candidate against both the original and migrated bundle using the same recorded events. Report any tier downgrade, preserving all evidence. Avoid manufacturing verification, resetting deadlines, relabeling house status, or converting the catalog’s supersededBy handle to the format’s superseded_by path.

Preserve concept IDs, root metadata, comments and unknown nested extension data. Make a descriptor change only when supported by the catalog handoff and the bundle’s policy. Preserve a compatible existing pin where possible. Where an upgrade is needed, preserve local rules and use the verified export and hash. Apply the declaration with okf index only after the proposed bundle passes a trial migration on a copy. Run the repository’s established validation and log checks on the result and report the affected files and command outcomes.


## Concrete Steps


Resolve the catalog checkout and use the candidate okf executable from the prerequisite. From the catalog root, extend scripts/test-blueprints.sh or its companion tests to cover registration and prompt selection. Run the catalog checks.

```bash
seihou validate-blueprint blueprints/migrate-okf-bundles-to-v0-3 --lint
bash scripts/test-blueprints.sh
just check
```

Install the candidate catalog revision into a disposable Seihou configuration before previewing it. From disposable consumer checkouts, render the standalone prompt and each applicable edge. Substitute the affected adoption blueprint and real catalog release window in the second command. Seihou 0.16.0.2 previews the installed copy and leaves the manifest untouched in debug mode. Check the manifest before and after preview, then track receipts separately for actual runs. Verify the rendered guidance names v0.3 and the correct profile contract.

```bash
seihou agent --debug run migrate-okf-bundles-to-v0-3
seihou agent --debug migrate "$adoption_blueprint" --from "$prior_catalog_release" --to "$target_catalog_release"
```

Exercise the standalone entry point end to end on a disposable fixture with the configured agent. Use the candidate CLI to independently verify resulting files. Keep deterministic before/after fixture assertions runnable without an agent provider.

```bash
seihou agent run migrate-okf-bundles-to-v0-3 --batch
okf validate "$bundle"
okf graph "$bundle"
okf trust "$bundle"
```


## Validation and Acceptance


Cover a repository with multiple bundles, a plain bundle with no receipt, a profiled ADR bundle with local overrides, a bundle already declaring v0.3, and a repository with no bundles. Include one actionable legacy bare path, one ambiguous target and one historical human review. For an eligible bundle, compare concept IDs, resolved targets, root title/license/extensions and original verification events across migration. Use an earlier human review as the only verification. Expect human-reviewed with the old reader and unverified with the candidate on both sides of the declaration change. Confirm the migrated root declares 0.3. The ADR fixture keeps its house status and replacement handle and passes its actual descriptor under profile enforcement. Verify a blocked bundle has a precise diagnostic and an identical file tree. For each affected adoption blueprint, exercise a matching edge on a disposable consumer and verify the same migrated bundle with the candidate CLI. A nonmatching window skips the edge. If the catalog inventory finds no affected adoption blueprint, record that evidence and exercise matching and nonmatching dispatch with a fixture-only edge to the shared guidance. Repeat the migration and compare bundle files, profile pins and logs byte for byte. Account separately for Seihou receipts. Capture commands and outcomes in this plan.


## Idempotence and Recovery


Keep a before-image of each bundle’s affected files in the disposable fixture. Stage a complete migration per bundle and validate before applying it. If application or final validation fails, identify the affected paths and recover only those migration edits. Preserve unrelated work. Retry the failed bundle from its recorded state. A rerun skips completed bundles and produces no duplicate log entries.


## Interfaces and Dependencies


Start after completion of [Plan 82](82-support-okf-v0-3-in-the-authoritative-profile-catalog.md) and use its candidate CLI, tested catalog exports, per-profile version decisions and fixture contracts. Plan 82 owns the descriptors. This child owns migration prompts, versioned upgrade edges, registry wiring, operator documentation and end-to-end migration evidence. Use local candidate sources for pre-release testing. Actual tag publication and migration of live downstream repositories are separate operations.
