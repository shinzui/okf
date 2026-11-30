---
id: 81
slug: enable-and-demonstrate-okf-v0-3-across-the-toolchain
title: "Enable and demonstrate OKF v0.3 across the toolchain"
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
      note: "Added the catalog missing-type compatibility check, schema handoff and targeted Acme variants."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T22:33:31Z
      mode: "implement"
      note: "Enabled v0.3 with frozen profile compatibility and demonstrated public CLI behavior."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Local integration gates exercise a frozen profile and distinguish sample behavior from constructed cases."
---

# Enable and demonstrate OKF v0.3 across the toolchain

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


Users can declare format 0.3, validate a worked bundle and see exactly what changes when migrating a 0.2 bundle.


## Progress


- [x] (2026-11-30) Recognized 0.3, preserved frozen descriptor shapes, and retained house missing-type checks.
- [x] (2026-11-30) Validated the worked example and Acme integration, including the constructed historical review, malformed deadline and file-first source.


## Surprises & Discoveries

The upstream sample already has a body link to the current gross-margin metric.
The Plan 78 variant removed that link and confirmed the same replacement edge.
The Acme revenue computation has an inline source, so a separate variant added
a different declared file to prove source precedence.


## Decision Log

2026-11-30. Use separate `OkfTimestamp` and `OkfActor` descriptor formats.
Keep narrower house predicates and their old union available through the
frozen decoder. The reference profile leaves its bundle minimum unset.


## Outcomes & Retrospective

- §§2–4, 11.1. Plan 76's inventory and YAML cases passed. Acme counted nine
  concepts with ordinary Markdown present. The catalog Bug Report script
  passed, and plain validation of its missing-type case counted zero concepts.
  Explicit enforcement produced `missing profile-required field: type`.
- §§4–4.2, 11.2, 13.3. Plan 76 passed exact delimiters, scalar types,
  extension round trips, GFM and singleton normalization. The worked v0.3
  profile accepted date-only and offset timestamps, singleton source,
  verification and parameter data, and a nested review extension.
- §§5, 7, 13.1, 13.3. Plan 79 passed the actor, instant and lifecycle cases.
  Acme showed readable UTC deadlines. Moving the only human review before
  generation gave `unverified` and a historical entry. An invalid deadline
  appeared as `unparseable stale_after whenever`.
- §§6, 12.1, 13.1. Plan 78 passed path anchoring and percent-encoding cases.
  Its Acme variant produced the replacement edge from metadata alone.
- §§8–9, 13.3. Plans 76 and 77 passed reserved-file, empty-index and repeat
  writer tests. Both the worked example and Acme preserved their root headers.
  The worked example passed strict validation with log enforcement.
- §§10–10.6, 11.2. Plan 80 covered the contract and runtime boundary.
  `show --computation` printed Acme's declared SQL file even with its original
  inline fence still present. The computation list named the same file.
- §§11–13 and Appendix B. The version-gate tests cover declared 0.1, 0.2,
  0.3, future minor and unknown major, as well as no declaration. The local
  v0.2 profile accepted all 22 DDD concepts. A test profile requiring 0.3
  against a 0.2 copy warned by default and failed when enforced. The legacy
  timestamp fallback remains readable, and Citations stays in the body.

The candidate comes from `cabal build exe:okf` and `cabal list-bin exe:okf`.
The handoff includes the schema in `okf-core/dhall/package.dhall`, the frozen
fixture in `okf-core/test/fixtures/profiles/pre-v0-3-formats.dhall`, and the
worked command sequence in [Using OKF v0.3](../user/okf-v0-3.md).


## Context and Orientation


Okf.Index.supportedOkfVersion in okf-core/src/Okf/Index.hs is 0.2. Validation.versionGate caps same-major future versions and Okf.Profile checks profile okfVersion separately from requireBundleVersion. docs/profiles/okf-v0-2.dhall and docs/user/okf-v0-2.md encode UTC-only and date-only conventions. The catalog’s authoritative predecessor is mori://shinzui/okf-profiles/profiles/okf-v0-2.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 7](../adr/7-okf-v0-1-legacy-fallback-policy.md), [ADR 8](../adr/8-derived-not-stored-trust-and-credibility.md), [ADR 10](../adr/10-okf-version-declaration-and-best-effort-reading.md), [ADR 11](../adr/11-growing-the-profile-descriptor-language.md), [ADR 12](../adr/12-frontmatter-path-resolution.md), [ADR 14](../adr/14-okf-records-computations-and-never-runs-them.md).


## Plan of Work


**Milestone 1. Recognize the new format and expose compatible profile semantics.** Raise the supported format ceiling to 0.3 after behavioral gates pass. Preserve the best-effort rules for future/unparseable versions, the existing legacy timestamp fallback for older and undeclared data, and deliberate strict authoring diagnostics. Recognize superseded_by as a v0.3 core key with version-aware profile collision rules. Keep root metadata out of the concept key set. Extend the descriptor language only where needed to express §5 instant and actor formats alongside existing narrower house rules. Follow ADR 11’s frozen generation decoding and compatibility fixtures for any schema change. Keep the missing-type rejection for identifiable house records. When a selected descriptor requires type and the untyped frontmatter carries its idField, use the path and mapping retained by the reader to report the profile violation. Ordinary Markdown stays outside the concept list. Confirm that an untyped README and a record containing bugId have the same permissive membership result, while only the latter triggers the Bug Report profile’s missing-type rule. Use `okf-core/dhall/package.dhall` and the corresponding Haskell decoder as the schema handoff. Use the shared family readers for reference-profile singleton behavior without relaxing explicit house list/cardinality rules.

**Milestone 2. Demonstrate the whole migration with public commands.** Add a local v0.3 reference descriptor and small example with current verification, replacement, metadata, singleton families, nested extension and computation. Exercise the existing v0.2 descriptor as a compatibility control. Update README, docs/user/format.md, migration guidance, okf-cli/help and capability records with concrete before/after outputs. Describe lower trust after meaningful edits, relative-path precedence, pre-1.0 breaking minor policy and preserving old paths on moves. Keep package release numbering separate. Document any exported Haskell API changes and compatibility adapters in package changelogs.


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
work=$(mktemp -d)
cp -R "$sample" "$work/bundle"
cabal run exe:okf -- validate "$work/bundle"
cabal run exe:okf -- index "$work/bundle" --write
cabal run exe:okf -- graph "$work/bundle"
cabal run exe:okf -- trust "$work/bundle"
cabal run exe:okf -- computations "$work/bundle"
```

Expect nine concepts, preserved Acme Retail metadata, a replacement edge from metrics/gross-margin-legacy, and parseable freshness deadlines. The upstream fixture is input data and the generated indexes belong in the temporary copy.


## Validation and Acceptance


Run both suites plus public validate, index --write, graph, trust, show and computations on a temporary copy of the v0.3 example. On Acme check that root metadata survives, a replacement edge appears, and the UTC deadlines parse. In a temporary variant put the only human review before generation, introduce an invalid deadline, and place a file and a different inline computation on one concept. Check the lower tier, visible malformed deadline and file selection on that variant. Include declared 0.1, 0.2, absent, 0.3, a future minor and an unknown major in regression tests. Exercise a profile with minimum 0.3 against a 0.2 bundle and confirm only profile enforcement fails. Use the Bug Report acceptance bundle and its missing-type rejection in the catalog package `mori://shinzui/okf-profiles/packages/okf-profiles` as the early compatibility test. From that checkout run its scripts/test-bug-reports-profile.sh with OKF_BIN set to the candidate. Confirm the missing-type case exits nonzero with the profile-required type diagnostic. Plain validation must skip the untyped record and succeed.


Check Appendix B against [the existing legacy-format contract](../user/format.md). okf supports the optional timestamp fallback. It has never parsed the optional legacy `# Citations` list. Preserve that body verbatim, keep structured sources authoritative, and document this choice. Use the v0.1 fixture in the legacy tests. In the v0.3 author guide, recommend `x-<producer>-<name>` for extension keys, explain the reserved x- prefix, and show a typed concept and an asset under references/. Cover the §12 versioning distinction before and after 1.0. Treat §12.2’s future runtime protocol, caches, typed links and other deferred items as future work. Record a passing test or a documented compatibility decision for every format row in the coverage table in [MasterPlan 12](../masterplans/12-support-open-knowledge-format-v0-3.md) before handing the candidate CLI to the catalog work. The catalog and consumer migration rows are accepted by their owning children after this handoff.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


Start after completion of [docs/plans/77-preserve-okf-root-index-metadata-during-regeneration.md](77-preserve-okf-root-index-metadata-during-regeneration.md), [docs/plans/78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md](78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md), [docs/plans/79-derive-current-verification-freshness-and-lifecycle-for-okf-v0-3.md](79-derive-current-verification-freshness-and-lifecycle-for-okf-v0-3.md), [docs/plans/80-locate-and-inspect-okf-v0-3-computation-contracts.md](80-locate-and-inspect-okf-v0-3-computation-contracts.md). Own the supported-version ceiling, profile compiler and schema ABI (the public descriptor shape), local reference example, CLI guide and cross-feature regression. Export a runnable candidate binary via cabal list-bin exe:okf for the authoritative catalog. A tagged release or pin refresh is a separate publication action.
