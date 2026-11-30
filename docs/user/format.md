# OKF Bundle Format

An OKF bundle is a directory tree of concepts, ordinary Markdown and assets.
A concept is a non-reserved `.md` file with a nonempty string `type` in its YAML
frontmatter. Untyped Markdown stays outside the concept list. Dot-paths and
descendant symlinks stay outside the bundle inventory.

okf supports OKF 0.3 and reads older bundles. See the
[v0.3 migration guide](okf-v0-3.md) and the [v0.2 adoption guide](okf-v0-2.md).

## Reserved Files

These Markdown filenames are reserved and are not treated as concept documents:

```text
index.md
log.md
```

`index.md` files are generated or maintained as progressive-disclosure indexes
for each directory. `log.md` files record chronological changes for the
directory scope.

The bundle-root `index.md` may have YAML frontmatter with `okf_version`,
`title`, `description`, `license`, and extension fields. Nested indexes
and logs have no frontmatter.

```markdown
---
okf_version: "0.3"
title: Retail operations
license: CC0-1.0
---

## Concepts
```

`okf index BUNDLE --write --okf-version 0.3` explicitly sets the version.
Generation preserves the rest of the root header, including its formatting.
Without the version flag, generation preserves the complete existing header.

`okf validate` shows the declaration in its success line. Future 0.x minors
are interpreted using the supported 0.3 rules. Unknown majors and unparseable
values receive best-effort reading and a diagnostic under `--strict`.

A `log.md` uses a level-1 title, level-2 date groups, and bullet entries:

```markdown
# Directory Update Log

## 2026-06-23
* **Update**: Refreshed schema notes.
* **Creation**: Added customers.
```

Date headings must be real `YYYY-MM-DD` calendar dates, and each date group
must have at least one bullet. `okf validate` treats malformed `log.md` files as
hard errors. `okf log --check-stale` and `okf validate --log-enforce` can compare
each concept's date against the nearest enclosing log entry. That date is
`generated.at` when the concept has one, falling back to the v0.1 `timestamp`
otherwise.


## Concept IDs

A concept ID is the bundle-relative path of a concept without the `.md` suffix.

```text
tables/orders.md -> tables/orders
datasets/sales.md -> datasets/sales
```

Each path segment must start with an ASCII letter, digit, or underscore. The
remaining characters may include ASCII letters, digits, underscore, dot, and
hyphen.

Valid examples:

```text
tables/orders
datasets/sales_2026
refs/source-system.v1
```

Invalid examples:

```text
tables/-orders
/tables/orders
tables/
```


## Concept Documents

A concept document may start with YAML frontmatter:

```markdown
---
type: BigQuery Table
title: Orders
description: Order fact table.
generated:
  by: human:nadeem
  at: 2026-06-16T00:00:00Z
resource: bigquery://analytics.tables.orders
tags: [orders, sales]
---

# Orders

Orders join to [Customers](/tables/customers.md).
```

**`type` is the only key a concept must have.** Every other field on this page,
including each metadata family, is optional, and okf will never refuse a bundle for
omitting one. Strict authoring validation (`okf validate --strict`) additionally
asks for `title`, `description`, and `generated` — or a legacy `timestamp` in
`generated`'s place — but strict mode is an authoring aid you opt into, not a
conformance bar. A team that wants to *require* a family on every concept
gets that from a [profile](profiles.md), not from the format.

Unknown keys and nested values survive edits. Use `x-<producer>-<name>`
for extensions. The specification reserves the `x-` namespace for producers.
A null, empty string, or empty list is read as absent for optional families.
A single scalar tag stays one tag, including any comma in its text.


### Identity fields

```text
type          Required. The kind of thing this concept describes.
title         Human-readable concept label.
description   Short summary used in indexes and graph nodes.
resource      Optional external resource URI.
tags          Optional list of tags.
```


### Trust: `generated` and `verified`

Once most concepts are written by agents, a reader needs to know who wrote one
and whether anyone independently confirmed it. Those are two different
questions with separate keys.

`generated` records who or what produced the concept's current content, and
when. Its `by` is an [actor](#the-actor-convention); `at` is optional.

```yaml
generated:
  by: okf-authoring-agent/1.4
  at: 2026-06-18T00:00:00Z
```

`verified` records independent confirmation. Who *wrote* a concept need not be
who *confirmed* it, and the two move separately: content can change without
re-confirmation, and a fact can be re-confirmed without being rewritten. It is
a list, newest last by convention:

```yaml
verified:
  - by: process:ddd-schema-check
    at: 2026-06-20T00:00:00Z
  - by: human:nadeem
    at: 2026-06-21T00:00:00Z
```

A **bare mapping is also legal** and means a one-element list. okf reads these
two documents identically, so do not be surprised by either shape in the wild:

```yaml
verified:
  by: human:nadeem
  at: 2026-06-21T00:00:00Z
```

Current usable `verified` entries determine the trust tier.

```text
unverified         no usable verified entry
machine-confirmed  verified only by non-human actors
human-reviewed     verified by at least one human: actor
```

When generation has a comparable instant, only verification at or after it
counts. An undated or unparseable review cannot establish currency against that
instant. With an actor but no usable generation time, okf reports uncertainty
and assigns `unverified`. With no generation record, usable events can count. Older reviews remain visible as history in `okf trust`.
Record a new `generated.at` after changing claims a review covered. Cosmetic
edits can keep the existing generation instant. See
[ADR 8](../adr/8-derived-not-stored-trust-and-credibility.md).

### Lifecycle: `status` and `stale_after`

```yaml
status: draft
stale_after: 2026-12-31
```

`status` is one of `draft`, `stable`, or `deprecated`. **An absent `status`
means `stable`**, so most concepts never write it. A value outside the three is
preserved as written rather than rejected.

`stale_after` accepts an RFC 3339 instant or a calendar date at midnight UTC.
The concept becomes stale at the deadline. An unparseable deadline stays visible
as unknown in `okf trust`.

A deprecated concept can declare `superseded_by: /new.md`. Readers can still
open the old path. `okf concepts BUNDLE --current` follows in-bundle
replacement chains and reports a missing target or cycle.

### Provenance: `sources` and `usage_window`

`sources` records the material a concept was derived from, with optional
signals a reader uses to judge it:

```yaml
usage_window:
  from: 2026-01-01
  to: 2026-06-18
sources:
  - id: ddd-schema
    resource: mori://shinzui/mori
    title: The Mori DDD schema at mori/ddd.dhall
    author: human:nadeem
    usage_count: 40
    last_modified: 2026-05-02
  - id: ubiquitous-language
    resource: all order-domain terms agreed in the ordering team's glossary reviews
    usage_count: 6
    usage_window:
      from: 2026-03-01
      to: 2026-06-10
```

A single mapping also counts as one source. Each source requires `resource`.
It can name a followable artifact or describe a scope, such as
`all queries in BigQuery project X`. A source path that resolves to a concept
contributes a graph edge. Unresolved source descriptions stay as written.

**The credibility signals are signals, not a score.** `author` says who produced
the source (authority), `usage_count` how often it was exercised (adoption and
liveness), `last_modified` when the source itself last changed (recency, which is
a different question from when the *concept* was written). v0.2 deliberately
records these rather than a number, because a score is subjective, unportable
between consumers, and goes stale. Read `usage_count` as alive-versus-dead and
order-of-magnitude, never as a ranking.

**`usage_count` must be a YAML integer.** A quoted `"5000"` is not read, because
coercing it would hide a producer mistake and make the field's type
unpredictable.

**`usage_window` is a sibling of `sources`, not a member of it.** Written once at
document scope it frames every entry's count; a single entry may carry its own to
override the shared one, as `ubiquitous-language` does above. `okf sources`
prints the effective window per entry.


### The actor convention

Every field that names an identity — `generated.by`, `verified[].by`, and
`sources[].author` — carries a producer/version or scheme-qualified actor.

```text
<producer>/<version>   an agent or tool, e.g. okf-authoring-agent/1.4
human:<id>             a person, e.g. human:nadeem
process:<id>           an automated process, e.g. process:ddd-schema-check
team:<id>              a team, e.g. team:operations
<scheme>:<id>          other schemes, e.g. service:registry/retail
```

The `human:` prefix is load-bearing rather than decorative: it is the single
test that separates the `machine-confirmed` trust tier from `human-reviewed`.
Matching is case-sensitive, so `Human:nadeem` is not a person as far as okf is
concerned. Unclassified text is preserved verbatim. Date-time fields in these families
accept an explicit numeric offset or Z, and date-only values mean midnight UTC.


### Per-claim attribution with footnotes

A concept usually draws on more than one source, and `sources` alone says only
that the document as a whole used all of them. To attribute one specific claim,
footnote it with a label that is a `sources[].id`:

```markdown
The `commands`, `events`, and `invariants` frontmatter mirror the Mori
`ddd.dhall` aggregate record verbatim[^ddd-schema].

[^ddd-schema]: The aggregate record in Mori's DDD schema.
```

The footnote *label* is the join key. A consumer resolves attribution through
the matching `sources` entry, not by parsing the footnote's prose, so the prose
is free to say whatever is useful to a human reader. Labels are used rather than
positions because agents rewrite these documents constantly, and a positional
index misattributes silently the moment the list is reordered.

`okf validate --strict` checks the join in both directions: a footnote label
that names no `sources` entry is reported, and a `sources` id that no footnote
cites is reported as a lint. Each direction is checked only when the other side
has opted in — a document with no `sources` may use footnotes as ordinary prose,
and a document whose body cites nothing is not making per-claim claims.


### Migrating from v0.1

One rename matters, and okf makes it optional.

```text
v0.1                              v0.2
timestamp: 2026-06-16T00:00:00Z   generated:
                                    by: human:nadeem
                                    at: 2026-06-16T00:00:00Z
```

okf reads `timestamp` whenever `generated` is absent, silently and with no
removal horizon. Nothing that validated before this rename stops validating
after it. If both keys are present, `generated.at` wins and `timestamp` is
preserved rather than dropped. The full policy is
[ADR 7](../adr/7-okf-v0-1-legacy-fallback-policy.md), and
`okf-core/test/fixtures/v01-legacy-bundle` is a working v0.1 bundle kept in the
repository on purpose.

The way to *finish* a migration is to declare the version. A bundle whose root
`index.md` says `okf_version: "0.2"` gets one strict-mode diagnostic per concept
that still carries `timestamp`, naming the file to fix. An undeclared bundle
never gets those, which is why declaring is a deliberate act.

v0.2 also supersedes a body `# Citations` list with the `sources` family. okf
never implemented `# Citations`, so for users of this tool there is nothing to
migrate there.

The remaining v0.2 addition is the `Attested Computation` concept type, covered
next.


### Attested computations

An `Attested Computation` is a concept that carries not just what a value
*means* but a sanctioned way to *compute* it, so a consumer can confirm a number
was produced by running the blessed computation rather than by an agent
improvising its own SQL. Provenance answers "where did this claim come from";
attestation answers "was this number produced the way we said it must be".

It is a standalone concept. A concept that *needs* the value — a `Metric`, a
`BigQuery Table` — links to it with an ordinary Markdown link. That is what lets
revenue be fresh while profit is past its `stale_after`, each attesting on its
own run.

Five frontmatter keys make up the contract:

```yaml
type: Attested Computation
title: Revenue for fiscal year
description: Recognized revenue for a fiscal year, per Finance's definition.
status: stable
runtime: bigquery
parameters:
  - name: year
    type: integer
    required: true
executor:
  resource: /references/skills/run-on-bq.md
  receipt: [job_id, executed_sql, result]
attester:
  resource: /references/attesters/revenue.py
generated:
  by: reference_agent/gemini-2.5-pro
  at: 2026-06-20T22:53:05Z
```

`runtime` says how to run the computation, and therefore what a parameter
*means*: the same entry is a SQL bind variable under `bigquery`, a var under
`dbt`, and a function argument under `python`. It is the one key OKF marks
REQUIRED for this type. `parameters` lists the typed, named holes an agent may
fill — and only fill; an agent may not author or edit the computation itself.
`computation` optionally names a file holding the computation, used instead of an
inline fenced block in the body. `executor` names run instructions plus the
`receipt` fields a run must return. `attester` names deterministic code, with no
language model in it, that inspects a receipt and returns a verdict.

`okf show` renders the contract:

```text
$ okf show examples/ddd-ordering computations/order-total
id: computations/order-total
type: Attested Computation
title: Order total for a placed order
description: Sanctioned computation of an order's total from its lines.
tags: ddd, ordering, attested-computation
runtime: postgres
parameters: order_id (uuid, required)
computation: inline (3 lines)
executor: /references/skills/run-on-postgres.md, receipt: statement_id, executed_sql, result
attester: /references/attesters/order-total.py
generated: human:nadeem at 2026-08-01T00:00:00Z
trust: unverified
status: stable
```

The `computation:` line names where the computation lives: a path when the
concept names a file, and `inline (N lines)` when it carries one in its body.

`okf validate --strict` reports a concept of this type that declares no
`runtime`:

```text
$ okf validate ./bundle --strict
computations/margin: Attested Computation concepts must declare runtime
```

That check is strict-only. §11 lists three conformance requirements and none is
a computation field, and it separately forbids rejecting a bundle over an
unknown `type` value — so "REQUIRED for this type" binds the producer rather
than licensing a consumer to refuse. It matches the exact string
`Attested Computation`, case-sensitively, and no other type is affected. A team
that wants more — that every parameter carry a `type`, that every executor name
a resource — writes a house profile, where a `TypeRule` scopes rules to one
type; see the [Profile Guide](profiles.md).

The three path-valued contract fields are resolved against the bundle under
`--strict`, described under [path-valued frontmatter
fields](#path-valued-frontmatter-fields) below.

`examples/ddd-ordering` ships a worked example: `computations/order-total.md` is
the computation, `metrics/order-total-value.md` is a `Metric` that links to it,
and `references/skills/run-on-postgres.md` and
`references/attesters/order-total.py` are what its `executor` and `attester`
name.

**okf never executes a computation and never attests anything.** That is not a
limitation of the tool but OKF's own position: the format "records the
computation and the means to check it; it does not execute anything itself", and
the execute-and-attest workflow is marked informative with its runtime artifacts
explicitly not stored in the bundle. A receipt is something okf will never see; a
verdict is something consumer-side code produces. okf is a static, offline tool
with no network access and no language model in it, and reading this concept type
does not change that. Printing a computation, below, is not running one.


#### The computation itself

OKF provides the computation in exactly one of two ways.

**Inline**, as a single code block in the body under a `# Computation` heading:

````markdown
# Computation

```sql
SELECT SUM(amount) AS revenue
FROM finance.recognized_revenue
WHERE fiscal_year = @year
```
````

**By file**, by setting `computation` to a [path](#path-valued-frontmatter-fields)
and omitting the body block:

```yaml
computation: /references/queries/revenue.sql
```

Both spellings of a code block count as inline: the fenced form above, and the
four-space-indented form OKF's own worked example writes. The specification's
prose says "fenced" and its example is indented, so okf accepts either rather
than reporting the specification's own example as carrying no computation.

The `# Computation` section ends at the next heading of the same or a shallower
level. A code block under a later heading is not a second computation. The
shipped `examples/ddd-ordering/computations/order-total.md` is the illustration:
it has an indented block under `# Computation` and a fenced region under a later
`# Notes` heading, and only the first is its computation. A block under a nested
`## Subsection` inside the computation section still belongs to it.

`okf show --computation` prints the computation and nothing else, in whichever
form the producer chose — so a caller does not have to know which one that was:

```text
$ okf show examples/ddd-ordering computations/order-total --computation
SELECT SUM(quantity * unit_amount_minor) AS total_minor
FROM order_lines
WHERE order_id = :order_id
```

When the concept names a file, okf resolves the path against the bundle and
prints the file's contents. A concept offering no computation, or more than one,
exits non-zero with a message rather than guessing which one to print.

`okf validate --strict` reports all three ways of getting the exactly-one rule
wrong:

```text
$ okf validate ./bundle --strict
computations/both: Attested Computation declares a computation both inline and by path; exactly one is permitted
computations/neither: Attested Computation declares no computation: add a code block under a # Computation heading, or a computation path
computations/twoblocks: Attested Computation has 2 code blocks under # Computation; exactly one is permitted
```

At most one of the three is reported per concept, ambiguity first: a concept
with a `computation` path and two body blocks has one thing to fix, not two.

Like every other check on this contract, all three are strict-only and fire only
on the exact type string `Attested Computation`, for the same reason the
`runtime` check does. A `# Computation` section on a `Metric` is read but never
reported.


## Links

OKF graph extraction reads Markdown links from concept bodies and resolves links
to `.md` files inside the same bundle.

Absolute bundle-relative links start at the bundle root:

```markdown
[Customers](/tables/customers.md)
```

Relative links resolve from the source concept directory:

```markdown
[Sales Dataset](../datasets/sales.md)
```

External URLs are allowed in prose but do not become OKF graph edges:

```markdown
[Vendor docs](https://example.com/vendor/orders.md)
```

`okf graph` includes supported frontmatter paths as well as body links. It
emits one directed edge per pair of concepts. `okf validate --strict` diagnoses
dangling body links and unresolved authoring paths.

### Path-valued frontmatter fields

The path fields are `resource`, `sources[].resource`, `superseded_by`,
`computation`, `executor.resource`, and `attester.resource`. Use a leading
slash for a path starting at the bundle root. A path without a leading slash
starts at the directory of its concept. Spaces and other special characters
use URL percent encoding, such as `/references/sales%20data.csv`.

For undeclared bundles and versions through 0.2, a bare path field that fails
the file-relative lookup can retry from the root. Body links always use their
written anchoring. In 0.3 use an explicit leading slash when migrating a field
that depended on the retry. External URLs stay external, and local targets
must remain inside the bundle.

### The `references/` convention

§6.3 says a `references/` subdirectory "conventionally mirrors external material,
run instructions, or code as first-class concepts within the bundle", and that it
is "a naming convention, not a requirement". okf treats it as exactly that — a
directory name with no special meaning — and the rules that apply to it are the
rules that apply everywhere:

- **A `.md` file under `references/` is an ordinary concept and needs a `type`.**
  §11's conformance list requires a non-empty `type` on every non-reserved `.md`
  file "in the tree", with no exemption for a directory name. It appears in
  `okf graph`, in `okf show`, and in the concept count like any other concept.
- **Anything else is a file, not a concept.** `references/attesters/revenue.py`
  has no frontmatter and so has no `type`. okf never parses it, never graphs it,
  and never counts it. What it can do is *find* it, which is what a path-valued
  field needs.
- **A generated `index.md` lists those files.** A directory holding only an
  attester used to generate an empty index; it now enumerates its contents under
  a `# Files` heading, per §8's progressive disclosure.
- **Write the leading slash** when the directory sits at the bundle root, as
  above.

You are free not to use the convention at all. Nothing in okf looks for the name
`references`.

The reasoning, including the alternatives that were rejected, is in
[ADR 13](../adr/13-the-references-convention-and-non-markdown-files.md).


## Authoring

To produce bundles in code — build frontmatter, render links that are guaranteed
to become edges, construct concepts, and write a bundle to disk — see the
[Authoring Guide](authoring.md).
