---
id: 76
slug: read-and-edit-mixed-okf-v0-3-bundles-safely
title: "Read and edit mixed OKF v0.3 bundles safely"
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
      note: "Retained untyped validation inputs and added reserved-index, writer and legacy fixture checks."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T21:56:01Z
      mode: "implement"
      note: "Implemented bounded mixed-bundle loading and source-aware frontmatter edits."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Classification and filesystem acceptance cover mixed bundles and downstream validation inputs."
---

# Read and edit mixed OKF v0.3 bundles safely

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


Readers can open a repository-shaped bundle that contains concepts alongside a README, agent instructions and images. Editing one known field keeps producer-owned metadata intact.


## Progress


- [x] (2026-11-30) Classify bundle members and bound filesystem access. The mixed-bundle CLI case and sibling sentinel test passed.
- [x] (2026-11-30) Preserve extension data and normalize conformant inputs. Both Cabal suites passed, including YAML, source edits, table links and footnote attribution.


## Surprises & Discoveries

The scalar emitter needs a non-null buffer for a zero-length YAML string. The regression fixture now covers preservation of an empty string alongside the YAML 1.2 numeric and boolean cases. See FRIC-7 in `docs/friction-log/`.


## Decision Log

2026-11-30. Use libyaml events for syntax and character spans, then apply YAML 1.2 core scalar rules before projecting to Aeson. Keep source attached to parsed frontmatter so the editor can reuse unchanged text. Bundle walks skip descendant symlinks, and direct targets use the same visible-file policy.


## Outcomes & Retrospective

The candidate CLI read nine Acme Retail concepts from snapshot `527e81a`. A disposable copy with a plain README still validated and returned nine concepts with a path-specific advisory. The ADR and friction bundles also passed strict profile and log enforcement.

Existing house data may assign scalar list members to `sources`. The strict core check still applies the resource requirement to source mappings, while permissive diagnostics report values omitted by the generic projection. The Product Discovery CLI fixture passed with its frozen rules.

FRIC-7 in `docs/friction-log/` was accepted with a regression-tested workaround for encoding empty strings.


## Context and Orientation


In okf-core/src/Okf/, Bundle.hs constructs a Concept for each non-reserved Markdown candidate, Discovery.hs already tests for a non-empty text type, and Document.hs parses to an Aeson mapping and serializes the entire mapping. Index.hs and Log.hs also have filesystem entry points. ADR 9 centralizes Markdown parsing. ADR 13 predates the new treatment of untyped Markdown.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 9](../adr/9-one-markdown-parse-configuration-and-source-scanned-authoring-checks.md), [ADR 13](../adr/13-the-references-convention-and-non-markdown-files.md).


## Plan of Work


**Milestone 1. Classify bundle members consistently and contain filesystem access.** Share the §3.2 predicate across discovery, walkers, index input, profile and CLI loading. Skip untyped Markdown in result sets and surface a path-specific advisory in validation. Keep malformed or unterminated YAML, non-mappings and invalid reserved files distinguishable from ordinary prose. Inspect every reserved index and log during conformance validation, including nested ones. A log has no frontmatter. Exclude dot components from inventory, log, concept and directory walks. Give all readers and index/log writers a common containment policy for direct paths and symlinks, including dangling links and directory cycles. Keep the paths and parsed mappings of untyped candidates available to validation separately from the concept list. A later explicit profile check needs to distinguish a house record carrying its document ID from an ordinary README. Exercise discovery, index generation and the public writeBundle path used by profile document against a temporary sibling sentinel.

**Milestone 2. Preserve extension data and normalize conformant inputs.** In Document.hs test exact delimiter lines with LF/CRLF, UTF-8, YAML 1.2 core scalar meanings, duplicate keys at both levels, and custom tags. Use Mori to inspect the pinned YAML/frontmatter parser before choosing a parser adjustment. Produce unambiguous string scalars, no duplicate keys or custom tags. Keep arbitrary mapping keys at every depth, including x- keys. Distinguish new deterministic serialization from edits to a loaded document. Preserve original untouched values where practical, and merge nested edits without losing unknown members. Supply a shared empty/null and singleton-list projection for tags, sources, verified and parameters, retaining raw mappings for warnings and explicit house rules. Exercise optionalListOfText and checkSources in Okf.Validation alongside the typed readers. Unknown vocabulary or malformed optional-family members can produce advisories while permissive conformance succeeds. Coordinate Markdown parsing for CommonMark, GFM tables and footnotes across all inspectors.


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
cabal run exe:okf -- concepts "$sample"
cabal run exe:okf -- validate "$sample"
```

The supplied corpus lists nine concepts. After adding an untyped README to a temporary copy, the count must still be nine.


## Validation and Acceptance


Create a fixture with one typed document, untyped README and SKILL, an image, hidden typed files and reserved files. concepts and graph list exactly one node, validation warns about prose and succeeds. Update the legacy invalid-missing-type bundle test to assert a skipped file and a validation advisory. Retain the direct document validator’s missing-type check for callers that explicitly validate a concept. Invalid YAML in an otherwise untyped candidate and frontmatter on log.md produce validation errors. Put an external file and directory behind symlinks and check no contents enter any report or change on regeneration. A scalar tag containing a comma is one tag. Change a known member of a record with nested unknown keys, reload it and compare the unaffected values and source spelling. Exercise duplicate, numeric-looking and boolean-looking strings in parser/producer tests.


Exercise the §11.2 consumer rules with a concept whose only field is an unfamiliar nonempty type and a bundle with no index. Both must load. Run null, empty string and empty list through each optional family. In a mixed list, keep valid entries when a sibling lacks its required member. Check generated.by, verified.by and verified.at, sources.resource, and parameters.name and parameters.type through their owning readers. Keep original values available to the writer and report malformed members without failing permissive conformance. Confirm index.md and log.md remain reserved even when they carry a type. For a declared v0.3 bundle, diagnose an existing root or nested index whose body has no heading, including a metadata-only index. The later index-writer plan repairs a structurally valid header with an empty body. Keep the earlier empty-index fixtures usable under their legacy declarations. Validate a log with real calendar dates in descending order and plain prose bullets. Verify an impossible date and a frontmatter-bearing log have path-specific diagnostics. Check a footnote joined to a source by ID after sources are reordered, and a Markdown table containing a concept link.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


This plan can start immediately. Own shared source-preserving document edits, normalized read projections and bounded inventory. Keep exported in-memory construction and ordinary pure serialization usable. Pass source spans or original slices to editing callers when required. Add fixtures in okf-core/test and command coverage in okf-cli/test/Main.hs.
