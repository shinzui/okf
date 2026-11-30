---
id: 80
slug: locate-and-inspect-okf-v0-3-computation-contracts
title: "Locate and inspect OKF v0.3 computation contracts"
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
      note: "Bound file selection to the resolver milestone and covered empty declarations and directory targets."
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-11-30T22:29:23Z
      mode: "implement"
      note: "Implemented shared file-first computation location and structural contract reporting."
  reviews:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:33:31Z
      verdict: "approved"
      note: "Locator acceptance distinguishes absent, unusable and competing computation sources."
---

# Locate and inspect OKF v0.3 computation contracts

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture


An author can inspect the exact sanctioned computation selected by the format, and see when its definition is incomplete.


## Progress


- [x] (2026-11-30) Select the declared file or first ATX-section fence. Both suites passed with precedence, boundary, unusable path and empty-value fixtures.
- [x] (2026-11-30) Default required to false, skip incomplete parameters, and report structural eligibility independently from run evidence.


## Surprises & Discoveries


## Decision Log


## Outcomes & Retrospective

Acme Retail listed both declared computations, and inspecting revenue-ytd printed its first fenced definition. CLI regressions covered an off-directory concept, missing and directory targets, an escaping path, indented and setext input, and extra fences under strict validation. No runtime operation was needed.


## Context and Orientation


In okf-core/src/Okf/, Document.hs readComputationSources collects candidates and Markdown.hs computationBlocks accepts indented blocks. In okf-cli/src/Okf/Cli.hs computationReport scans by type already, and show --computation rejects ambiguous candidates. ADR 14 places runtime execution outside this tool. The catalog has a domain-specific verification-evidence profile, mori://shinzui/okf-profiles/profiles/verification-evidence.

The source is SPEC.md (§13 inventories the changes) in `mori://open-knowledge-format/open-knowledge-format/packages/open-knowledge-format`, upstream snapshot `527e81a`. Resolve the package with Mori. [ADR 9](../adr/9-one-markdown-parse-configuration-and-source-scanned-authoring-checks.md), [ADR 12](../adr/12-frontmatter-path-resolution.md), [ADR 14](../adr/14-okf-records-computations-and-never-runs-them.md).


## Plan of Work


**Milestone 1. Select the file or first qualifying inline fence.** Separate the consumer locator from authoring lint. Apply the §11.2 empty-value rule first. Null, an empty string and an empty list each leave the inline locator eligible. A nonempty explicit computation path takes precedence, even when an inline fence exists. Check local existence via the shared resolver; absence yields missing with no inline fallback. In its absence select the first fenced block under an ATX Computation heading (levels 1–6) before the next equal or shallower heading. Distinguish indented code and setext headings using source positions if the CommonMark tree erased the distinction. Keep diagnostics for extra fences or both forms. Use the common source parser so field examples inside code are ignored.

**Milestone 2. Report valid parameters and missing contract parts consistently.** Apply singleton normalization to parameters. A usable entry requires name and type; default required to false. Keep runtime-specific types open. In show and computations, distinguish declaration, missing source, structural eligibility and actual attestation. Missing runtime or attester cannot substantiate a verified run. Preserve the existing frontmatter discovery route. Explain the informative verdict shape (boolean ok, optional reason) in computations help; the reader only inspects definitions.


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
cabal run exe:okf -- computations "$sample"
cabal run exe:okf -- show "$sample" computations/revenue-ytd --computation
```

The listing includes computations/revenue-ytd and inspecting that ID prints its sanctioned computation.


## Validation and Acceptance


In a temp bundle place a local file and a different first fenced block under a level-three heading. show --computation selects the file. Remove the file while keeping its declaration and get missing. A directory is also an unusable file target. With an absent, null, empty-string or empty-list declaration, get the first qualifying fence. Test indented-only, setext, fence after boundary, two fences, and references outside the root. Missing-type parameters are skipped and diagnosed, valid singleton appears with required=false. Verify the report against a concept located outside computations/; no command executes its code.


Test incomplete contracts one missing component at a time, including a missing runtime, missing attester and declared file whose target is absent. Inspecting a definition must never present a run as attested. Keep missing parts visible in the report. The help should explain that a consuming runtime surfaces a failed verdict and that the agent may supply declared parameter values only. Check the documented common parameter types alongside a runtime-specific type.

## Idempotence and Recovery


Run writer and migration examples on temporary bundle copies. Compare the second run with the first. On failure retain the input, command, exit status and diagnostic, fix the owning layer and repeat the same case.


## Interfaces and Dependencies


Start after acceptance of the bounded resolver in milestone 1 of [docs/plans/78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md](78-resolve-okf-references-and-build-the-v0-3-bundle-graph.md). Consume typed concept traversal, singleton normalization and the bounded resolver. Keep a multi-candidate accessor if authoring lint needs it; consumer commands must use the single locator. Update the computation fixture and okf-cli/help/computations.md together.
