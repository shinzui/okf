---
id: 77
slug: preserve-okf-root-index-metadata-during-regeneration
title: "Preserve OKF root index metadata during regeneration"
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
      note: "Specified the index writer callers and distinguished repairable declarations from invalid YAML."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T22:04:28Z
      mode: "implement"
      note: "Implemented source-preserving root metadata rendering and malformed-header protection."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Header preservation and repair are verifiable through the existing write paths."
---

# Preserve OKF root index metadata during regeneration

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


Regenerating an index keeps the bundle’s name, description, license, extensions and version. An explicit version override changes just its declaration.


## Progress


- [x] (2026-11-30) Expose bundle-scoped metadata and distinguish absent headers from malformed YAML. The writer refused an override on malformed and non-mapping roots.
- [x] (2026-11-30) Preserve source through preview, write and override. Both Cabal suites passed, including profile initialization and generated profile documentation.


## Surprises & Discoveries


## Decision Log

2026-11-30. Keep best-effort version reading available through the existing API. Use the complete parsed header for regeneration so invalid YAML stops the writer before it changes any index.


## Outcomes & Retrospective

The Acme Retail root header was identical before and after generation. Repeating the write kept every generated index byte-identical, and the bundle still validated with nine concepts. An empty v0.3 bundle generated a Files section and validated with zero concepts. The tests retained the v0.2 spacing fixtures and exercised license metadata as both a path and an SPDX expression.


## Context and Orientation


okf-core/src/Okf/Index.hs currently reads only okf_version through readBundleVersion. renderBundleIndexesWith reconstructs a header from this single value. okf-cli/src/Okf/Cli.hs uses the renderer and writer for index and profile bootstrap. ADR 10 defines permissive declaration reading and explicit overrides.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 10](../adr/10-okf-version-declaration-and-best-effort-reading.md), [ADR 13](../adr/13-the-references-convention-and-non-markdown-files.md).


## Plan of Work


**Milestone 1. Read root metadata and distinguish malformed input from an absent header.** Expose a root-only metadata view over the original header. Read optional title, description, license and okf_version, plus arbitrary extension values. License accepts an SPDX expression or in-bundle file path. Keep metadata scoped to the bundle. Preserve readBundleVersion for old callers. Feed malformed-present header diagnostics to validation and refuse unsafe regeneration before writing indexes.

**Milestone 2. Regenerate the root index without losing metadata.** Use the original header in renderBundleIndexesWith and writeBundleIndexesWith. Without an override copy the full header, including comments and unusual quoting. With --okf-version replace or insert only that mapping member, including when it was previously unparseable. For a headerless or absent root keep existing generation behavior. Use the same root-header policy in index preview and write, profile init, and the index regeneration performed by profile document --write. Compare the preview with the written file in a temporary bundle to check for drift. Nested listings get no root metadata. Exercise links generated for filenames needing URI encoding with the reference resolver when integrated.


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
cabal run exe:okf -- index "$work/bundle" --write
head -5 "$work/bundle/index.md"
```

The root header retains the declaration, title and description for Acme Retail. Compare the complete header in the byte-preservation test below.


## Validation and Acceptance


Use a temporary nested bundle whose root has a license path, a quoted numeric-looking title, a nested extension, comment, and no version. Compare the frontmatter bytes before and after index --write. Repeat with --okf-version 0.3 and compare everything except the declaration. Second identical run produces the same files. Invalid YAML or a non-mapping root header yields nonzero and leaves existing indexes intact, even with an override. In a valid mapping an unreadable okf_version value survives an ordinary write and can be repaired by an explicit override. A headingless body can be regenerated independently of this guard. Also exercise a root with only metadata and a missing root index.


Close the empty-directory case explicitly. Section 8 says that an index body has at least one heading section. The existing [empty-index contract](75-generate-bundle-artifacts-without-whitespace-cleanup.md) emits zero bytes or only a version header. When generating v0.3 indexes for a declared or explicitly targeted v0.3 bundle, give an empty listing a section heading (for example `# Files`), including when the root carries only metadata. Exercise the normal write, validate and second-write cycle. Keep legacy byte-level fixtures under their old declaration. Assert that a nested index with frontmatter receives a reserved-file diagnostic and that missing optional indexes are accepted. Cover both an SPDX expression and a relative license filename. Neither produces a concept graph edge.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


Start after completion of [docs/plans/76-read-and-edit-mixed-okf-v0-3-bundles-safely.md](76-read-and-edit-mixed-okf-v0-3-bundles-safely.md). Consume the bounded walk and preserved-source parser. Own public bundle metadata reading, rendering and override semantics. Keep best-effort version reporting independent of the write guard.
