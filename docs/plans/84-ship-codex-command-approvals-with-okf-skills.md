---
id: 84
slug: ship-codex-command-approvals-with-okf-skills
title: "Ship Codex command approvals with OKF skills"
kind: exec-plan
created_at: 2026-11-23T23:26:32Z
provenance:
  created_by:
    model: "gpt-6.2-astra"
    harness: "codex-cli"
    at: 2026-11-23T23:26:32Z
---

# Ship Codex command approvals with OKF skills

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

An OKF user should be able to run `okf kit install author-okf-concept --project --with-codex-rules` once, restart Codex in the trusted project, and use any direct `mori`, `okf`, or `git` subcommand without repeated Codex command approvals. Every independently installable OKF skill should offer this. Omitting `--project` selects user scope.

Codex loads command rules for an entire configuration scope. Activating one skill's rules therefore covers the other skills and ordinary prompts in that scope. The Git grant includes writes, pushes and destructive subcommands. More restrictive Codex policy still wins, and a shell pipeline can contain another executable that needs its own approval. This plan concerns Codex command approvals.


## Progress

- [ ] Cabal and Nix builds of the OKF executable expose the upstream activation flag and can install one representative rule-bearing skill.
- [ ] All six skills in the kit manifest carry independently installable, equivalent rules that pass Codex's policy checker.
- [ ] Executable acceptance covers opt-in, scope and lifecycle, and the OKF help and distribution instructions identify the working CLI and kit revisions.


## Surprises & Discoveries

On 2026-11-23, Hackage listed `0.4.0.4` as the newest release of `mori://shinzui/baikai/packages/baikai-kit`. The upstream tag points to `c033be6`; the rules implementation is a later commit, `be65d4d71285dc855f49628be376efd081d2c56d`, in `mori://shinzui/baikai`. The version printed by the development checkout is also 0.4.0.4. The flag in the built executable distinguishes the two.


## Decision Log

2026-11-23. Use three executable-name prefixes because the requested grant includes every subcommand and argument. Activation remains an explicit install choice. Each skill ships its own regular file so someone who installs only that skill gets the full feature. Baikai handles rule validation, placement, ownership and removal.


## Outcomes & Retrospective

Implementation is pending.


## Context and Orientation

OKF supplies the executable. Its `okf-cli/src/Okf/Cli/Kit.hs` delegates parsing and execution to Baikai. `okf-cli/src/Okf/Cli/Kit/Config.hs` gives the engine the tool name `okf`, enabled providers, kit URL and project-root markers. The upstream contract is documented at `mori://shinzui/baikai/docs/kit`. Upstream validates a declared file named `codex.rules` with the installed Codex CLI, then manages a copy in the active rules directory.

[ADR 22](../adr/22-application-release-overrides-on-the-shared-haskell-channel.md) makes OKF responsible for selecting its four Baikai packages together across Cabal, Nix and Mori metadata. [Plan 70](70-upgrade-the-baikai-release-family-and-verify-launch-compatibility.md) records the previous upgrade and its executable tests. The current Nix pin in `flake.nix` is `cdb79e5805613ab60074bb2c9279d779af610c05`. Both the executable and test suite in `okf-cli/okf-cli.cabal` currently allow Kit from 0.4.0.3.

The separate content repository is `mori://shinzui/okf-kit/repos/okf-kit`. Its root manifest is `kit.json` (artifact-level manifest URI pending). At authoring time the six skills below each declare only `SKILL.md`. The separate `okf-guide` entry is a subagent.

```text
mori://shinzui/okf-kit/skills/author-okf-concept
mori://shinzui/okf-kit/skills/author-okf-computation
mori://shinzui/okf-kit/skills/author-okf-capabilities
mori://shinzui/okf-kit/skills/migrate-okf-bundle-to-v0-2
mori://shinzui/okf-kit/skills/triage-okf-validation
mori://shinzui/okf-kit/skills/reconcile-okf-requests-and-bugs
```


## Plan of Work

**Milestone 1 — consume the installer.** Locate the Baikai checkout with Mori. Recheck Hackage and upstream package tags for a release containing the feature commit. Inspect the selected source and Cabal solver output for the compatible versions of all four packages. Follow ADR 22 in both dependency stanzas of `okf-cli/okf-cli.cabal`, `mori.dhall`, the `haskell-nix` input's `baikai-src` override in `flake.nix`, and its targeted `flake.lock` node. Retain the shared build policies in `flake.module.nix`. Choose a lower bound that excludes published Kit builds without the flag. Build both binaries and check their help. If a feature-bearing release is pending, use a temporary local Cabal project selecting the four Baikai package directories for development, and continue the content and fixture work. Record the release dependency before marking the distributable build accepted.

Prove one representative path early. Extend the local Git kit created by `scripts/test-agent-workflows.py` with a committed `codex.rules` for one skill and include it in that entry's files. Set the test's Codex home to a temporary directory. The harness puts a fake Codex first on PATH for interactive launch tests. Use the real Codex executable for the policy check in the native acceptance run. The installed file must match the source and pass the checker before expanding the test to every shipped skill.

**Milestone 2 — ship the six rule files.** In the kit repository, add `codex.rules` beside each named skill's `SKILL.md`. Append the filename to each corresponding manifest entry, preserving other assets. Use the exact policy below for every skill. Test against the real manifest and real Codex CLI. Update that repository's root README (file-level URI pending under `mori://shinzui/okf-kit/repos/okf-kit`) with the install and restart example.

```python
prefix_rule(pattern=["mori"], decision="allow")
prefix_rule(pattern=["okf"], decision="allow")
prefix_rule(pattern=["git"], decision="allow")
```

**Milestone 3 — verify the user workflow and document delivery.** Add executable regression coverage to `scripts/test-agent-workflows.py` using its temporary HOME, project and local kit origin. Document user and trusted-project scope, default installs, restart, and removal in `okf-cli/help/kit.md` and `docs/user/cli.md`. Update the kit synopsis in `README.md`. Check `okf help kit` as well as parser-generated help. Record the tested OKF executable version, Baikai release and kit revision so a user can identify the combination to install. The kit content can ship ahead of the CLI because activation requires the new switch.


## Concrete Steps

From the OKF root, reproduce the current baseline and locate both source repositories:

```sh
okf kit install --help
mori path mori://shinzui/okf-kit/repos/okf-kit
mori path mori://shinzui/baikai/packages/baikai-kit
```

From the content repository root, verify every skill advertises the file. Run the native checker against each file. The checker evaluates arguments without executing commands, including the push example.

```bash
set -euo pipefail
jq -e 'all(.skills[]; .files | index("codex.rules") != null)' kit.json
while IFS= read -r dir; do
  for argv in 'mori registry list' 'okf validate .' 'git -C . status' 'git push origin main'; do
    read -r -a command <<< "$argv"
    codex execpolicy check --rules "$dir/codex.rules" -- "${command[@]}" |
      jq -e '.decision == "allow"' || exit 1
  done
  codex execpolicy check --rules "$dir/codex.rules" -- git-lfs version |
    jq -e '.matchedRules == []' || exit 1
done < <(jq -r '.skills[].path' kit.json)
```

From the OKF root, after updating the release selection, exercise both delivery paths. Use a temporary Nix output link and keep the actual Codex CLI accessible for the native rule tests.

```sh
nix develop --no-write-lock-file -c cabal build all
nix develop --no-write-lock-file -c cabal test all
okf_bin=$(nix develop --no-write-lock-file -c cabal list-bin exe:okf)
"$okf_bin" kit install --help
python3 scripts/test-agent-workflows.py --okf "$okf_bin"
result_dir=$(mktemp -d)
nix build .#okf-cli --out-link "$result_dir/result" --no-write-lock-file
"$result_dir/result/bin/okf" kit install --help
python3 scripts/test-agent-workflows.py --okf "$result_dir/result/bin/okf"
```


## Validation and Acceptance

Use an isolated test project and a committed local copy of the actual kit as `kit.repoUrl`. Install each named skill individually by project scope with the flag. Each must produce a regular `.codex/rules/okf-<skill>.rules` under the resolved project root. Apply the positive and negative policy checks above to the installed file. Start from a fresh install without the flag and verify the active file is absent. Reinstall with the flag and verify it appears. Repeat at user scope under temporary `CODEX_HOME/rules/`.

Install two skills, uninstall one and verify its file disappears while the other's still allows the three commands. After uninstalling the last activated skill, verify its rule file disappears too. Include a pre-existing unrelated rule and confirm its bytes survive. Exercise a kit update after activation and verify status identifies a local edit to the active rule file. Both built binaries must advertise `--with-codex-rules`. A fresh Codex session in the trusted project should load the installed rules. Use the native checker as the repeatable assertion of an allow decision because harmless commands may also succeed inside the default sandbox without a rule.


## Idempotence and Recovery

Rerun installs and updates in the temporary directories and confirm each skill owns one file per scope. If the installer detects a foreign file at its destination or an edited file during uninstall, preserve that file and follow its diagnostic. Use `okf kit uninstall NAME --project` or `okf kit uninstall NAME` for the matching scope, then restart Codex. A personal rules file is independent of kit ownership. Keep the working dependency experiment local until the release evidence and both executable acceptance runs are available.


## Interfaces and Dependencies

The public switch and installed-file lifecycle belong to `mori://shinzui/baikai/packages/baikai-kit`. The content contract is a regular file listed in each skill's existing manifest entry. Codex CLI 0.171.0 was verified with these three prefixes at planning time. Test the Codex version actually used for delivery with `codex --version` and `codex execpolicy check`. Implementation commits in this repository reference this plan by its OKF-relative path. Commits in the kit repository use `mori://shinzui/okf/plans/84-ship-codex-command-approvals-with-okf-skills` in the ExecPlan trailer.
