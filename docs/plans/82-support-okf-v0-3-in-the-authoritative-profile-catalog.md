---
id: 82
slug: support-okf-v0-3-in-the-authoritative-profile-catalog
title: "Support OKF v0.3 in the authoritative profile catalog"
kind: exec-plan
created_at: 2026-11-21T19:42:35Z
intention: "intention_01m7zt22mkewhvtr947rn29ezp"
master_plan: "docs/masterplans/12-support-open-knowledge-format-v0-3.md"
provenance:
  created_by:
    model: "gpt-6.2-astra"
    harness: "codex-cli"
    at: 2026-11-21T19:42:35Z
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-21T20:08:21Z
      mode: "update"
      note: "Reconciled v0.3 scope and acceptance cases against the specification and existing compatibility contracts."
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-21T20:11:04Z
      mode: "update"
      note: "Added the Seihou bundle migration deliverable and its catalog handoff."
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      mode: "update"
      note: "Named the three house missing-type controls, catalog documentation inventory and prerelease acceptance."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Catalog compatibility fixtures, generated artifacts and local handoff have verifiable gates."
---

# Support OKF v0.3 in the authoritative profile catalog

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


Profile authors can opt into a v0.3 format profile and keep using existing house profiles against the same okf binary.


## Progress


- [ ] Prove compatibility against the current catalog and assemble the v0.3 profile.
- [ ] Exercise catalog exports, fixtures and generated documentation.


## Surprises & Discoveries


## Decision Log


## Outcomes & Retrospective


## Context and Orientation


The implementation work for this child belongs in mori://shinzui/okf-profiles/packages/okf-profiles (inspected checkout 87c53a7). Relative catalog filenames below are relative to that package. Profile/V02.dhall defines the shared families, profiles/okf-v0-2.dhall assembles them and package.dhall exports v02 and okfV02. The okf repo’s docs/profiles example is a separate consumer. Catalog decisions cover house status, atomic version changes, timestamp, independent review annotations and shared family ownership: mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-1, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-2, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-3, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-4, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-5.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 10](../adr/10-okf-version-declaration-and-best-effort-reading.md), [ADR 11](../adr/11-growing-the-profile-descriptor-language.md).


## Plan of Work


**Milestone 1. Prove compatibility against the current catalog and assemble the v0.3 profile.** First run the existing fixtures with the newly built CLI. Include the published profiles mori://shinzui/okf-profiles/profiles/architecture-decisions, mori://shinzui/okf-profiles/profiles/postgresql and mori://shinzui/okf-profiles/profiles/verification-evidence. House Accepted and the reviews family survive. PostgreSQL uses the format lifecycle. Preserve exact diagnostics in single-failure rejection cases. Run the existing bug-reports, failure-modes and reviews missing-type fixtures under their own enforced profiles. Each untyped record carries its house ID and must still fail its required-type rule. With plain validation the same file yields an advisory and zero concepts. Inventory every descriptor’s okfVersion, requireBundleVersion, timestamp format, closed vocabularies and references. Record which can continue at 0.2 and which opt into 0.3, with the reason. Existing frozen imports stay reproducible.

**Milestone 2. Exercise catalog exports, fixtures and generated documentation.** Add Profile/V03.dhall and an assembled profiles/okf-v0-3.dhall next to the v0.2 exports, wired through package.dhall, catalog metadata in mori.dhall, documentation generation and selection. Add the new export and output directory to scripts/profile-docs-catalog.json before running just docs. Check that publication.json includes the regenerated reference. The generated documentation bundle has its own format declaration, independent of the version described by its pages. Use the candidate schema locally for compatibility testing before selecting any published pin. Permit all §5 timestamp forms and singleton families in the format descriptor. A house profile can impose additional authoring rules. Keep house status, reviews and optional legacy timestamp in their own profiles; separate generic format support from domain-specific computation policy. Migrate a house descriptor only with its version declaration, minimum bundle declaration where intended, valid fixture, isolated rejections, guidance and generated docs in one change. Accept this milestone using a local candidate registry. Record the offline snapshot steps for the subsequent tagged release so the consumer migration can start before publication.


## Concrete Steps


From the okf repository root, enter the project shell. Capture the current behavior in the named test suites, implement the milestones, and rerun the tests.

```bash
nix develop --no-write-lock-file
cabal test okf-core-test okf-cli-test
```

From the okf development shell use the catalog checkout reported by Mori. Run the baseline before editing, then regenerate docs and re-run the checks.

```bash
cabal build exe:okf
export OKF_BIN="$(cabal list-bin exe:okf)"
export PATH="$(dirname "$OKF_BIN"):$PATH"
mori path mori://shinzui/okf-profiles
cd "$(mori path mori://shinzui/okf-profiles | tail -1)"
just test   # baseline against existing profiles, before editing
just docs
just check
just sweep
```


## Validation and Acceptance


Export both v0.2 and v0.3 from one package. Reference-profile fixtures cover missing optional families, offset/date-only timestamps, singleton mapping, unknown extensions and valid actor schemes. A malformed verification event is ignored by the core reader and flagged under explicit validating profile policy. Confirm each invalid catalog fixture fails for its intended rule. Regenerating docs twice gives identical tracked content; just check and the applicable profile sweep pass against the candidate binary. Capture the exact binary and catalog revisions so the gate can be repeated. Release-time snapshot refresh uses scripts/refresh-default-registry.sh in okf against the verified tag, followed by updating defaultRegistryReference in okf-core/src/Okf/Profile/Registry.hs from the script output and running offline selection tests. Prior to release use a local catalog source to exercise list, show and init, then enforce the bootstrapped descriptor on a fixture.


Use the architecture-decisions profile’s scalar `supersededBy` with a local ADR handle as a compatibility fixture. Preserve its exact spelling and reference policy. In a separate v0.3 lifecycle fixture, `status: deprecated` with `superseded_by: /new.md` selects the replacement concept. An ADR handle must never be implicitly converted to a filesystem path. Inspect adoption blueprints and migration guidance when a profile opts in. Run bootstrap or render on a temporary bundle, confirm the declaration and descriptor agree, and validate with the candidate binary. Keep the catalog’s explicitly v0.2 migration recipe usable on v0.2 consumers. Compare the local and authoritative v0.3 descriptors on the same test corpus and record any deliberate authoring-policy differences.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


Start after completion of [docs/plans/81-enable-and-demonstrate-okf-v0-3-across-the-toolchain.md](81-enable-and-demonstrate-okf-v0-3-across-the-toolchain.md). Requires a candidate binary supporting the schema and the v0.3 format. The catalog owns reusable descriptor definitions, exported profile keys, fixture matrix and profile documentation. The okf repo owns interpreter behavior and its generated offline snapshot. Resolve profile and ADR handles with Mori. Hand off the tested catalog exports, compatible pins or local candidate sources, per-profile migration decisions and fixture validation commands to [Plan 83](83-migrate-existing-bundles-to-okf-v0-3-with-seihou-blueprints.md). That plan owns consumer migration prompts and applicable adoption-blueprint upgrade edges.
