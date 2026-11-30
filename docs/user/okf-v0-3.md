# Using OKF v0.3

Try the [worked retail bundle](../../examples/okf-v0-3) with the local reference
profile. Run writers on a copy when exploring the example.

```sh
work=$(mktemp -d)
cp -R examples/okf-v0-3 "$work/bundle"
okf validate "$work/bundle" --strict --profile docs/profiles/okf-v0-3.dhall --profile-enforce
okf index "$work/bundle" --write
okf graph "$work/bundle"
okf trust "$work/bundle"
okf concepts "$work/bundle" --current
okf show "$work/bundle" orders-v1
okf computations "$work/bundle"
okf show "$work/bundle" daily-orders --computation
```

Validation counts three concepts. The graph connects `orders-v1` to
`daily-orders` through the replacement field. Current selection includes
`daily-orders`, whose human review is dated after generation and yields
`human-reviewed`. The computation inspection prints the SQL with its named
parameter. The `references/` directory holds a typed `refresh.md` contract
and an `orders.csv` asset. The root index retains its title, license and
extension when regenerated.

## Move an existing bundle forward

1. Run the candidate reader on the original bundle. Record concept IDs,
   resolved targets, trust tiers, local profile pins and the repository's
   validation commands.
2. Review path fields in nested concepts. A field such as
   `references/refresh.md` in `metrics/orders.md` first looks under
   `metrics/references/`. Older bundles can fall back to the root. When the
   fallback provided the intended target, change the value to
   `/references/refresh.md`. Preserve file-relative paths, external URLs and
   descriptive source scopes. Resolve ambiguous targets before migrating.
3. Compare the old reader's trust report with the candidate's report on the
   original content. A formerly `human-reviewed` concept whose only human
   review precedes generation can now be `unverified`. Keep the review in the
   history. Record a new generation instant when editing claims substantially.
4. Check the existing profile against a trial copy. Older profiles retain
   their own vocabulary, cardinality, timestamps and handle references.
   For example, an architecture decision's `supersededBy` remains a house
   handle. A deprecated concept's `superseded_by` is a bundle path.
5. Set the new declaration with
   `okf index BUNDLE --write --okf-version 0.3` on the trial copy. Run the
   established validation commands and compare targets, trust, root metadata
   and profile pins before applying the migration. Keep old paths when moving
   concepts by leaving typed deprecated stubs with `superseded_by`.

Use `x-<producer>-<name>` for producer extensions. The specification reserves
the `x-` prefix for these extensions. Nested extension values can travel with
the concept.

## Compatibility and versioning

OKF format versions use major and minor components. Before 1.0, a minor can
include a breaking change and its change notes identify available fallbacks.
From 1.0, minor versions introduce backward-compatible additions and major
versions can break compatibility. The bundle declaration, CLI package version
and profile pin are independent.

Generation can fall back to the legacy `timestamp` field. Strict validation
flags that spelling in bundles declaring 0.2 or later. Existing `# Citations` sections are preserved
as body Markdown. Use structured `sources` and footnotes for source attribution.

okf inspects computation definitions and their declared resources. The runtime
binds parameters to the sanctioned source and obtains its own attestation
verdict. The format defers the runtime protocol, attester ABI and sandboxes,
caches, semantic-layer templates, typed links, validity windows and refutation.
