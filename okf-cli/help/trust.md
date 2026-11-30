TRUST, STALENESS, AND PROVENANCE

REPORTING TRUST TIERS

  okf trust BUNDLE

  The report shows each concept's ID, current trust tier, lifecycle status and
  freshness.

  unverified         No current verification covers this content.
  machine-confirmed  Current verification comes from non-human actors.
  human-reviewed     A current verification comes from a human: actor.

  A verification covers content when its at is at or after generated.at. With
  no generation record, every usable event can qualify. If a known generator
  lacks a usable change time, okf reports the uncertainty and assigns
  unverified. Earlier events remain visible through okf show.

STATUS AND STALENESS

  An empty or absent status means stable. The standard values are stable,
  draft and deprecated. Other values are displayed as written. Use
  okf concepts BUNDLE --current for a stable view with replacement links.

  A deadline is stale at the specified instant or later. A date alone means
  midnight UTC. The report shows "no review deadline" when stale_after is
  absent or empty, and names malformed values when it cannot parse them.
  Staleness signals that content needs another check.

  Log staleness compares the UTC calendar day of the content change with the
  nearest log.md. The trust report uses the concept's stale_after deadline.

LISTING RECORDED PROVENANCE

  okf sources BUNDLE

  The provenance each concept records, with the credibility signals that frame
  it:

    aggregates/order
      ddd-schema           mori://shinzui/mori
                           author human:nadeem, used 40 times in 2026-01-01..2026-06-18, modified 2026-05-02
      ubiquitous-language  all order-domain terms agreed in the ordering team's glossary reviews
                           author human:nadeem, used 6 times in 2026-03-01..2026-06-10, modified 2026-06-10

  Concepts with no sources are skipped entirely, so the report shows only what
  has provenance. Concepts are ordered by ID, so the output is stable and
  diffable in a pipeline.

  Entries print in the order the document declares them and are never sorted or
  ranked by usage_count. A count is a coarse signal -- read it as liveness and
  trend, not as a score -- and a ranked listing would imply a precision it does
  not carry.

  The window shown after a count is the EFFECTIVE one: an entry's own
  usage_window where it has one, the document-scope usage_window otherwise,
  which is why two entries on one concept can show different ranges.

  A second line is printed only for the signals an entry actually has. An entry
  with no id prints "(no id)" in the label column, because an id is optional and
  matters only when the body cites the entry with a footnote.

  A source resource can name a followable artifact or a scope descriptor such
  as "all queries in project X". A resolvable reference can contribute a graph
  relationship.

SEE ALSO

  okf help format       The generated, verified, status, and sources families.
  okf help validation   Which provenance problems --strict reports.
  okf help log          Log staleness, which is a different check.
  okf help concepts     Listing concepts by what their frontmatter says,
                        without the derived status default this report applies.
