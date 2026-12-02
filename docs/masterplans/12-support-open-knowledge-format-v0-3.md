---
id: 12
slug: support-open-knowledge-format-v0-3
title: "Support Open Knowledge Format v0.3"
kind: master-plan
created_at: 2026-11-21T19:41:52Z
intention: "intention_01m7zt22mkewhvtr947rn29ezp"
provenance:
  created_by:
    model: "gpt-6.2-astra"
    harness: "codex-cli"
    at: 2026-11-21T19:41:52Z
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
      note: "Aligned resolver milestones, house-profile validation and the migration trust baseline."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T21:44:29Z
      mode: "implement"
      note: "Coordinated implementation and acceptance of the v0.3 milestones."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-02T20:20:31Z
      mode: "update"
      note: "Restored the standard registry columns so Mina can count the eight completed plans."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Revised eight-child sequence agrees with the specification, repository contracts and catalog handoffs."
---

# Support Open Knowledge Format v0.3

This MasterPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.


## Vision & Scope

Adopt the Open Knowledge Format v0.3 reading and writing rules in okf-core and okf-cli and make them usable from the authoritative Dhall profile catalog. A maintainer can migrate existing bundles through a catalog-provided Seihou blueprint. A reader should be able to graph a mixed Markdown bundle, identify which reviews still cover its content, locate a sanctioned computation, and regenerate indexes without erasing metadata. Package versions and format versions have independent meanings. At okf revision e0dd9e3 both packages are 0.13.0.0 and Okf.Index.supportedOkfVersion is 0.2.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. The evidence bundle is bundles/acme_retail within that same package. The run protocol in §10.5 is informative. Executing code, recording run receipts and defining an attester ABI remain outside this initiative. Publication of packages, tags and changes to consuming repositories has a separate release lifecycle.

## Decomposition Strategy

Section 13.1 lists two breaking reader changes. Plan 78 owns directory-relative field resolution and the optional root retry for older bundles. Plan 79 owns the time boundary that can lower a concept’s tier after a meaningful edit. A bundle declaration controls path compatibility. Trust calculations use current evidence even on old bundles.

Section 13.3 adds three capabilities. Plan 76 owns the extension-key contract throughout the document. Plan 77 owns root title, description, license and preservation on rewrite. Plan 79 owns lifecycle use of superseded_by, while 78 owns the graph edge. Of the §13.2 clarifications, 76 owns file membership, YAML, Markdown dialect, optional-family shapes and reserved-file conformance; 78 owns reference syntax, containment during resolution and directed relationships; 79 owns timestamps, actors, status and freshness; 80 owns parameter requirements and computation location. Plan 81 integrates the version policy, author guidance and CLI behavior. Plan 82 exercises the distinct descriptor contract in the authoritative catalog. Plan 83 delivers the Seihou migration workflow for existing consumer bundles.

The implementation already preserves arbitrary keys in its raw mapping, accepts singleton verified and scalar tags, scans computations by type, and reports unknown status strings. Each child extends these behaviors through the writers, validation and CLI callers that can otherwise disagree with the reader. Local decisions guiding the work are [ADR 7](../adr/7-okf-v0-1-legacy-fallback-policy.md), [ADR 8](../adr/8-derived-not-stored-trust-and-credibility.md), [ADR 9](../adr/9-one-markdown-parse-configuration-and-source-scanned-authoring-checks.md), [ADR 10](../adr/10-okf-version-declaration-and-best-effort-reading.md), [ADR 11](../adr/11-growing-the-profile-descriptor-language.md), [ADR 12](../adr/12-frontmatter-path-resolution.md), [ADR 13](../adr/13-the-references-convention-and-non-markdown-files.md), [ADR 14](../adr/14-okf-records-computations-and-never-runs-them.md), [ADR 15](../adr/15-querying-a-bundle-and-where-filter-semantics-live.md). They cover historical compatibility, derived facts, Markdown inspection, version gating, descriptor evolution, paths, assets, offline computation inspection and query ownership.

### Coverage against the supplied v0.3 specification

Use these cases to check the scope of implementation. Child plans own the detailed assertions. The real Acme Retail example exercises integration, while focused fixtures distinguish behavior that happens to produce the same output in that example.

| Spec | Owning plan | Observable evidence |
|---|---|---|
| §§2–4, 11.1 | 76 | Unknown typed concept loads, ordinary Markdown is skipped, invalid YAML is diagnosed, dot-paths and outside symlinks stay outside the inventory. |
| §§4–4.2, 11.2, 13.3 | 76, 81 | Nested extensions survive edits, scalar types and exact delimiters are respected, tables and footnotes are read, empty and singleton values normalize correctly. |
| §§5.1–5.3, 7, 13.1 | 79 | A source author keeps its scheme, offset-equivalent instants compare equal, and an earlier human review cannot raise the tier. |
| §§5.4–5.5, 13.3 | 79 | Unknown status survives raw queries, deprecated stubs resolve through replacements, and malformed deadlines remain visible. |
| §§6–6.4, 12.1, 13.1 | 78 | Root-relative and file-relative links resolve to the same in-bundle target. Only eligible older path fields retry at the root. Each supported field can contribute a directed edge. |
| §§8–8.1, 13.3 | 76, 77 | Missing indexes are accepted, nested indexes have no frontmatter, and regenerating an empty v0.3 bundle preserves its root header and emits a section. |
| §9 | 76, 79 | Reserved logs accept plain prose and date groups, reject frontmatter, and keep log-date checks separate from content freshness. |
| §§10–10.6, 11.2 | 80 | Type-based discovery, required contract members and file-first selection work through the CLI. Runtime verdicts and parameter-only execution are documented for consumers. |
| §§11–13, Appendix B | 81 | Permissive conformance, strict authoring and explicit profile enforcement have distinct acceptance cases. Test old, current and future declarations and document optional fallback choices. |
| Catalog integration | 82 | Candidate CLI passes old pinned profiles and v0.3 fixtures, including distinct house and format replacement fields. |
| Consumer migration | 83 | A receipt-free consumer and a consumer with an applicable blueprint upgrade edge can migrate a v0.2 bundle and repeat the migration without file drift. |

## Exec-Plan Registry

| # | Title | Path | Hard Deps | Soft Deps | Status |
|---|---|---|---|---|---|
| 76 | Read and edit mixed OKF v0.3 bundles safely | [docs/plans/76-read-and-edit-mixed-okf-v0-3-bundles-safely.md](../plans/76-read-and-edit-mixed-okf-v0-3-bundles-safely.md) | None | None | Complete |
| 77 | Preserve OKF root index metadata during regeneration | [docs/plans/77-preserve-okf-root-index-metadata-during-regeneration.md](../plans/77-preserve-okf-root-index-metadata-during-regeneration.md) | 76 | None | Complete |
| 78 | Resolve OKF references and build the v0.3 bundle graph | [docs/plans/78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md](../plans/78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md) | 76 | None | Complete |
| 79 | Derive current verification, freshness and lifecycle for OKF v0.3 | [docs/plans/79-derive-current-verification-freshness-and-lifecycle-for-okf-v0-3.md](../plans/79-derive-current-verification-freshness-and-lifecycle-for-okf-v0-3.md) | 76 to start, 78 milestone 1 for milestone 2 | None | Complete |
| 80 | Locate and inspect OKF v0.3 computation contracts | [docs/plans/80-locate-and-inspect-okf-v0-3-computation-contracts.md](../plans/80-locate-and-inspect-okf-v0-3-computation-contracts.md) | 78 milestone 1 | None | Complete |
| 81 | Enable and demonstrate OKF v0.3 across the toolchain | [docs/plans/81-enable-and-demonstrate-okf-v0-3-across-the-toolchain.md](../plans/81-enable-and-demonstrate-okf-v0-3-across-the-toolchain.md) | 77, 78, 79, 80 | None | Complete |
| 82 | Support OKF v0.3 in the authoritative profile catalog | [docs/plans/82-support-okf-v0-3-in-the-authoritative-profile-catalog.md](../plans/82-support-okf-v0-3-in-the-authoritative-profile-catalog.md) | 81 | None | Complete |
| 83 | Migrate existing bundles to OKF v0.3 with Seihou blueprints | [docs/plans/83-migrate-existing-bundles-to-okf-v0-3-with-seihou-blueprints.md](../plans/83-migrate-existing-bundles-to-okf-v0-3-with-seihou-blueprints.md) | 82 | None | Complete |

## Dependency Graph

Start with 76. Its bounded traversal and source-preserving frontmatter support are shared by 77 and 78. The timestamp and actor work in 79 can proceed alongside both. Milestone 1 of 78 is accepted when a nested reference resolves against the bounded inventory under the correct version policy, including the legacy root retry. That milestone unlocks replacement traversal in 79 milestone 2 and file selection in 80. The graph edges and generated links in 78 milestone 2 can proceed alongside them. After 77–80 pass, 81 can enable the format ceiling and produce a candidate CLI. Plan 82 consumes that binary to test the catalog with its existing pinned descriptors and its new exports. Plan 83 consumes the tested v0.3 catalog exports and profile migration decisions from 82 to package and exercise the migration instructions. These are hard prerequisites. Other ordering is discretionary.

## Integration Points

Plan 76 owns document classification, retained source and inventory membership in Okf.Document and Okf.Bundle. In Plan 77, exercise one real root header through index preview and write before generalizing override handling. Plan 78 owns URI decoding and encoding, target selection and graph membership. It wires URI emission into index links after coordinating with 77. Plan 79 owns the derived lifecycle view and its replacement policy. Plan 78 milestone 1 supplies the raw replacement path accessor and resolver to both consumers. Plan 78 milestone 2 emits the graph edge and Plan 79 decides when to follow it in a current-knowledge view. Plan 80 uses that resolver in show --computation. Test a nested file target through the CLI before expanding the locator cases.

Plan 76 retains paths and parsed frontmatter for untyped Markdown separately from the concept list. Plan 81 uses those diagnostics when an explicitly selected house profile identifies an untyped record by its document ID field and requires a type. Plan 82 checks the existing missing-type rejections against the same CLI.

Plan 81 owns shared profile interpreter behavior, backwards decoding, local guidance and the binary handoff. Plan 82 owns the catalog descriptor exports and corpus validation. Compare the local reference descriptor and catalog v0.3 descriptor on the same set of valid and invalid inputs. mori://shinzui/okf-profiles/profiles/okf-v0-2 is already published. The catalog places shared families in one module, preserves house status vocabularies, and distinguishes independent reviews from format verification. Carry those constraints into the migration (mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-1, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-2, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-3, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-4, mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-5). Explicit closed-field policies are house rules. Preserve their existing enforcement while the generic consumer accepts extensions at every depth. No bulk relabeling of catalog profiles follows from raising the core ceiling.

Plan 82 supplies profile pins, compatible house vocabularies and fixture contracts. Plan 83 owns the standalone Seihou blueprint, applicable adoption-blueprint edges and consumer migration tests. Both entry points use the same bundle migration guidance. For the trust comparison, capture the old reader’s tier on the original content, then run the candidate on that same input and on the migrated copy. Changing the declaration alone cannot change the candidate’s tier. Blueprint release windows follow [catalog ADR 7](mori://shinzui/okf-profiles/okf/adrs/concepts/ADR-7).

As implementation changes the decisions, revise the local ADRs about legacy fallback, trust, versioning, paths and assets. Record the treatment of unknown generation times, root-header preservation and profile compatibility where those decisions will govern future changes. The catalog records its own durable migration choices.

## Progress

Implementation and integration are complete. All eight ExecPlans passed their acceptance checks on 2026-11-30.

Validated against upstream snapshot `527e81a` and the catalog fixtures on 2026-11-30. Plan 76 passed both Cabal suites and the nine-concept Acme Retail validation with an added README. Plan 77 preserved the Acme Retail root header byte-for-byte and passed repeat-write and empty v0.3 index checks. Plan 78 passed both suites and the metadata-only replacement check on Acme Retail. Plan 79 passed both suites and verified instant-based freshness and replacement selection on Acme Retail. Plan 80 passed both suites and inspected the sanctioned Acme computation. Plan 81 verified the format ceiling, frozen schema compatibility, local reference bundle and Acme variants. Plan 82 preserved the existing descriptors and added a verified local catalog export. Plan 83 completed receipt-free plain and ADR migrations, confirmed the ambiguous and already-migrated bundles were unchanged, and verified a clean repeat.

## Surprises & Discoveries

On 2026-12-02, `mina master-plan list` showed `0/0 (0%)` because Mina expects six registry cells per row and skipped the five-column rows. Adding the `Soft Deps` column exposes the completed child plans to the rollup.

On the supplied Acme Retail bundle, okf v0.13.0.0 (e0dd9e3) prints `OK: 9 concepts (okf_version 0.3)`, while trust reports `unparseable stale_after 2026-12-31T00:00:00Z` for metrics/gross-margin. The existing graph already shows its legacy replacement relationship through a body link. Remove the duplicate body link in a temporary copy when testing the metadata-only edge.

On 2026-11-30 the current CLI rejected a plain README added to a disposable Acme copy and index regeneration removed the root title and description. The catalog’s v0.2 Bug Report rejection fixture also failed, correctly, with a profile-required type diagnostic. Plans 76, 77 and 81 use these distinct outcomes as controls.

## Decision Log

2026-11-21. Advertise v0.3 after the reader, writer and CLI behaviors pass. Keep the authoritative catalog a separate deliverable because its frozen imports and domain-specific vocabularies have downstream consumers and a separate release process.

2026-11-21. Coverage audit added explicit cases for reserved files, optional legacy behavior, timestamp boundaries and house replacement handles. The seven work streams and their dependencies still apply.

2026-11-21. Added Plan 83 as an independently testable consumer migration deliverable. A catalog profile can describe a valid v0.3 bundle while an existing v0.2 bundle still needs path repairs and an explicit version transition.

2026-11-30. Validated the eight-plan sequence. Made the bounded resolver a milestone handoff, carried untyped house records through explicit profile validation, and separated reader upgrades from bundle edits in the migration evidence.

## Outcomes & Retrospective

All eight ExecPlans are complete. The optimized core and CLI suites passed.
The reader reported nine concepts in Acme Retail from snapshot `527e81a`,
kept the root metadata on index regeneration, and produced the metadata-only
replacement edge. Its constructed variant confirmed the historical review
downgrade, visible malformed deadline and file-first computation source.

The authoritative catalog added `okfV03` alongside its 30 existing exports.
Candidate checks covered their type diagnostics, the ADR handle distinction,
the v0.3 reference fixtures, byte-identical regenerated documentation and all
14 applicable profile sweeps. The catalog `just check` passed. The default
offline registry continued to load from its current published pin.

The standalone Seihou blueprint migrated two disposable v0.2 bundles and
preserved concept IDs, resolved targets, root metadata, events, pins and
logs. Its redo preserved every checked bundle file byte for byte. Preview
selected the fixture-only upgrade edge for the matching catalog version
window. The existing adoption contracts use the same profiles, so no
production upgrade edges were needed.

The format work is committed in the toolchain and catalog repositories.
The new catalog export uses the tested local candidate schema. Publication
will replace that local schema snapshot with a verified frozen release import
and refresh the shipped registry snapshot. Consumer rollout is a separate
operation.
