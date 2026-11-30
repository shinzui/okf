---
okf_version: "0.2"
---

# Files

- [profile.dhall](profile.dhall)

# Friction Entry

- [Baikai input override no longer selects the channel source](1-baikai-input-override-no-longer-selects-the-channel-source.md) - The shared haskell-nix channel ignores the overridden baikai-src input when choosing first-party package sources, requiring an explicit project overlay.
- [Sandboxed migration needs the pinned Dhall cache](10-sandboxed-migration-needs-the-pinned-dhall-cache.md) - The Seihou Codex batch cannot fetch the locked ADR descriptor even when the parent shell validates it.
- [Direct Baikai monorepo source needs channel normalization](2-direct-baikai-monorepo-source-needs-channel-normalization.md) - Building the selected monorepo subdirectories directly loses the parent LICENSE symlink target and bypasses the shared upstream-test policy.
- [Improvement-request validation is blocked by missing IR-10 timestamp](3-improvement-request-validation-is-blocked-by-missing-ir-10-timestamp.md) - The required improvement-request bundle check failed on an existing document whose generated date and review date were present but required timestamp was absent.
- [Ambient Cabal selects a compiler below the project bound](4-ambient-cabal-selects-a-compiler-below-the-project-bound.md) - The ambient cabal command selected base 4.20, forcing the documented Nix development shell for project checks.
- [Plan 13 parity prerequisites were not yet recorded](5-plan-13-parity-prerequisites-were-not-yet-recorded.md) - ExecPlan 71's Milestone 1 parity acceptance names okf-profiles plan 13's legacy baselines and comparison script, which did not exist when implementation began, so parity needed a local harness and hour-long legacy runs.
- [Ambient compiler remains below the project minimum](6-ambient-compiler-remains-below-the-project-minimum.md) - The initial Cabal test run selected base 4.20 and required switching to the documented Nix development shell.
- [Libyaml aborts when encoding a zero-length scalar](7-libyaml-aborts-when-encoding-a-zero-length-scalar.md) - The pinned Haskell binding passes a null empty ByteString pointer to the C scalar initializer, aborting the test process.
- [Two pinned profile rejections rely on duplicate YAML keys](8-two-pinned-profile-rejections-rely-on-duplicate-yaml-keys.md) - The Verification Evidence catalog tests fail at YAML parsing before reaching their intended URI and vocabulary diagnostics.
- [Seihou batch reports tool denials after applying bundle edits](9-seihou-batch-reports-tool-denials-after-applying-bundle-edits.md) - An unattended Claude Seihou run changed the intended consumer bundle files before Seihou reported rejected shell calls.
