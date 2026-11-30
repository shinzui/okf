# Bundle Update Log

## 2026-11-30

* **Update**: FRIC-10 resolved: Status set to resolved.


* **Update**: FRIC-9 accepted: Status set to accepted.


* **Addition**: FRIC-10 records detour environment friction with mori://shinzui/seihou/packages/seihou-cli: Sandboxed migration needs the pinned Dhall cache


* **Addition**: FRIC-9 records detour interface friction with mori://shinzui/seihou/packages/seihou-cli: Seihou batch reports tool denials after applying bundle edits


* **Update**: FRIC-8 resolved: Status set to resolved.


* **Addition**: FRIC-8 records detour tooling friction with mori://shinzui/okf-profiles/profiles/verification-evidence: Two pinned profile rejections rely on duplicate YAML keys


* **Update**: FRIC-7 accepted: Keep the workaround local to the scalar emitter and exercise it in the core YAML test.

* **Addition**: FRIC-7 records detour tooling friction with mori://snoyberg/yaml/packages/libyaml: Libyaml aborts when encoding a zero-length scalar

## 2026-10-29
* **Update**: FRIC-6 accepted: Accept the documented Nix environment after both test suites and the public-command smoke check pass; clarify the compiler preflight in plan 75.
* **Addition**: FRIC-6 records detour environment friction with mori://shinzui/okf: Ambient compiler remains below the project minimum

## 2026-10-28
* **Update**: FRIC-5 accepted: Accepted: the ordering cost one detour, the equivalent comparison reached parity, and plan 13 already owns the formal baselines and script.
* **Addition**: FRIC-5 records detour process friction with mori://shinzui/okf-profiles/plans/13-make-profile-policy-sweeps-observable-and-run-them-natively-in-okf: Plan 13 parity prerequisites were not yet recorded
* **Update**: FRIC-4 accepted: Accept the existing shell workflow after verifying core and CLI suites with its compiler.
* **Addition**: FRIC-4 records detour environment friction with mori://shinzui/okf: Ambient Cabal selects a compiler below the project bound
* **Update**: FRIC-3 resolved: Resolve the metadata defect exposed by Plan 70 final validation.
* **Addition**: FRIC-3 records detour process friction with mori://shinzui/okf: Improvement-request validation is blocked by missing IR-10 timestamp
* **Update**: FRIC-2 accepted: Preserve shared build normalization when selecting an application-specific release.
* **Addition**: FRIC-2 records detour tooling friction with mori://shinzui/haskell-nix: Direct Baikai monorepo source needs channel normalization
* **Update**: FRIC-1 accepted: Retain the narrow release overlay while the shared catalog owns older source revisions.
* **Addition**: FRIC-1 records detour interface friction with mori://shinzui/haskell-nix: Baikai input override no longer selects the channel source
* **Adoption**: Adopt the `friction-log` profile (`coordination.frictionLog`) from https://raw.githubusercontent.com/shinzui/okf-profiles/v0.23.0/package.dhall.
