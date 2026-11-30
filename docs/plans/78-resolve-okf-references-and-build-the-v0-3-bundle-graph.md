---
id: 78
slug: resolve-okf-references-and-build-the-v0-3-bundle-graph
title: "Resolve OKF references and build the v0.3 bundle graph"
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
      note: "Defined the resolver milestone handoff and covered both link producers."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T22:10:23Z
      mode: "implement"
      note: "Implemented bounded URI resolution and the metadata graph integration."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Resolver layering, version selection, URI round trips and graph ownership agree."
---

# Resolve OKF references and build the v0.3 bundle graph

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


The graph reports relationships found in metadata as well as Markdown. A path resolves the same way in graph, inspection and validation, including for older bundles.


## Progress


- [x] (2026-11-30) Resolve URI references against a bounded inventory. Both suites passed and computation inspection demonstrated local precedence, the eligible legacy retry and containment.
- [x] (2026-11-30) Emit directed concept relationships from body links and all path fields. Both suites passed with case-sensitive lookup, encoded links and strict-only dangling diagnostics.


## Surprises & Discoveries


## Decision Log

2026-11-30. Resolve decoded URI segments against exact inventory spelling. A relative frontmatter miss may retry only under an absent or declared v0.2-or-earlier version. The actual declaration drives the decision even when best-effort validation uses a different effective version.


## Outcomes & Retrospective

The Acme Retail graph returned nine concepts and 24 directed edges with the duplicate replacement body link removed. The old metric still linked to its replacement through `superseded_by`. Focused cases covered every path field, deduplication, generated links for a filename containing a space and literal hash, and legacy versus current declarations.


## Context and Orientation


okf-core/src/Okf/Path.hs classifies references, Graph.hs builds a sorted graph only from body links, and Validation.hs pathValuedFields lists four fields. bundleRelativeAlternative supplies a hint. Profile.hs has its own callers of the path classifier. ADRs 12 and 13 describe earlier path and asset handling.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 10](../adr/10-okf-version-declaration-and-best-effort-reading.md), [ADR 12](../adr/12-frontmatter-path-resolution.md), [ADR 13](../adr/13-the-references-convention-and-non-markdown-files.md).


## Plan of Work


**Milestone 1. Resolve URI references against a bounded inventory.** Build a resolver taking the originating file, raw URI reference, body/field context, actual VersionDeclaration and bundle inventory. Resolve any scheme externally, / at root and relative paths from the containing file. Handle fragments, case-sensitive lookup, percent-encoded segments, reserved characters and traversal safely after decoding. Probe only the bounded inventory. If a relative field misses locally, try root only for absent or declared <=0.2. Define malformed and future declaration behavior explicitly (no legacy retry). Never retry body links. At the end of this milestone expose the raw superseded_by path and the same target-selection operation to lifecycle and computation callers. Preserve the layering in ADR 12 by passing inventory membership and the compatibility decision into Okf.Path. Compute the decision from the actual declaration in its caller. This keeps Okf.Index free to use URI rendering without introducing an import cycle. Preserve local-first priority even when a conflicting root file exists.

**Milestone 2. Emit concept-to-concept edges and reconcile diagnostics.** Centralize enumeration of resource, sources[].resource, computation, executor.resource, attester.resource and superseded_by. Source prose descriptors are legitimate and generate no missing-path warning. Graph edges are untyped and unique; include body inline/reference links and all field targets that actually resolve to concepts. Keep assets, directories, reserved and untyped Markdown valid targets. Broken links remain consumable and conformant; present them as authoring diagnostics through strict validation. Update ADR 12, CLI graph path, URI emission in Index.hs and Okf.ConceptId.renderConceptLinkTarget (used by profile documentation), and the profile resolver’s applicable context, preserving opt-in house scheme restrictions.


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
cabal run exe:okf -- graph "$sample"
cabal run exe:okf -- sources "$sample"
```

Use a copy with the body link removed from metrics/gross-margin-legacy. Its edge to metrics/gross-margin must still appear through superseded_by.


## Validation and Acceptance


Graph a nested concept that names the same target by body link with fragment and by metadata. Expect one directed edge. Test each field independently including a source mapping and a replacement. An encoded space resolves to a filename with a space; wiki syntax, images, assets, missing targets, URLs and prose add zero edges. Run undeclared, 0.2, 0.3, future and malformed declarations over a root-only bare target. Repeat with a shadowing local file. Check the actual graph and strict diagnostic agree on the selected path. Assert an escaped or encoded outside path triggers no local read.


Include ordinary concepts and assets under references/ as well as in other directories. Confirm that the directory has no special lookup behavior. A typed document linked across sibling directories creates an edge from the referring concept to the target while each retains its own directory parent. Exercise relative and root-relative references on a case-insensitive host using inventory spelling for the comparison. A reference with the wrong case must miss even when the host could open that filename. Round-trip a generated index link and a link from renderConceptLinkTarget for a filename containing a space or literal #. Each must reach the original, unencoded concept ID exactly once.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


Start after completion of [docs/plans/76-read-and-edit-mixed-okf-v0-3-bundles-safely.md](76-read-and-edit-mixed-okf-v0-3-bundles-safely.md). Own the version-aware resolver, path-field inventory, URI emission and graph interface. Offer context-taking graph/validation APIs with documented behavior for existing pure callers. The lifecycle reader consumes the raw replacement value from milestone 1; the resolver owns target lookup, including for computation inspection.
