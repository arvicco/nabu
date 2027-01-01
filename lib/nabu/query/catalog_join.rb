# frozen_string_literal: true

require_relative "place_filter"
require_relative "place_prefix"
require_relative "date_basis"
require_relative "../store/silver_dates"
require_relative "language_aliases"

module Nabu
  module Query
    # The catalog half every index-backed query shares (P4-2's Search, P7-5's
    # LemmaSearch): index hits carry passage_ids; the display text, language,
    # title, and effective license live in the catalog, in a SEPARATE SQLite
    # file. One module so the two-level visibility rule and the license
    # semantics can never drift apart between query classes.
    #
    # == Two-step id join, not ATTACH
    #
    # A cross-database JOIN would need ATTACH. Instead the caller takes its
    # index hits' passage_ids and looks them up here with an ordinary Sequel
    # dataset — no raw SQL, no ATTACH, and the catalog join is needed anyway
    # for language/license/withdrawn filtering and the pristine text.
    #
    # == License filter semantics (v1)
    #
    # `license: "open"` means EXACTLY the open class — not "at least as open
    # as". A permissiveness ordering ("open ⊇ attribution ⊇ …") is
    # deliberately out of scope for v1; exact-match is predictable and easy to
    # reason about. The effective class is the document's license_override
    # when present, else the source's license_class (the P1-3 override column).
    #
    # Expects the including class to hold the catalog handle in @catalog.
    module CatalogJoin
      # The exhausted-inner-window honesty hint (P35-6, dev-loop §6b — this
      # lie bit twice at the P34 gate): every index-backed page is filled
      # from a bounded inner window (limit × INNER_LIMIT_FACTOR index hits)
      # that the catalog join then thins. When the window came back FULL and
      # a catalog-side filter was active and the page still came back short,
      # matches may exist beyond the window — the surface must say so
      # instead of serving a clean-looking short (or empty) page. One house
      # line, shared verbatim by every surface, CLI and MCP alike.
      INCOMPLETE_PAGE_HINT = "page may be incomplete under these filters — raise --limit to search deeper"

      # == The date-window rule (one place; every reader command reads it)
      #
      # A row dated [not_before, not_after] with BOTH bounds matches a
      # window [from, to] by interval overlap: not_before <= to AND
      # not_after >= from (never containment — a century-range document
      # answers a window inside its century). A row with ONE bound (an
      # open-ended date: "not after 325 CE", "not before 1500") is read AT
      # its known bound: it matches only when the window reaches that
      # bound, from <= bound <= to. The missing bound is unknown, not −∞ /
      # +∞ — read as infinite, "not after 325 CE" overlapped every earlier
      # window and second-century texts answered a 500–300 BCE window. So
      # a window never returns a row whose one known bound lies outside
      # it. Either window side may be open (no --from / no --to): an open
      # side constrains nothing. As SQL: the window's +from+ is compared
      # with the row's upper end, falling back to its lower bound, and its
      # +to+ with the row's lower end, falling back to its upper bound —
      # coalesce(not_after, not_before) >= from AND coalesce(not_before,
      # not_after) <= to. A row with neither bound passes the expression
      # (callers that need a date require one, CatalogJoin#dated_row).
      # TRUE with no window.
      def self.window_match(axes, from:, to:)
        clauses = []
        clauses << (Sequel.function(:coalesce, axes[:not_after], axes[:not_before], from) >= from) if from
        clauses << (Sequel.function(:coalesce, axes[:not_before], axes[:not_after], to) <= to) if to
        clauses.empty? ? Sequel.expr(true) : Sequel.&(*clauses)
      end

      # The rows the window rule turns away BY THEIR ONE KNOWN BOUND: a
      # lower-open row whose upper bound lies after the window's end, an
      # upper-open row whose lower bound lies before its start (the rows an
      # infinite reading of the missing bound would have let in). The
      # footer count of OpenBounds reads it.
      def self.open_bound_outside(axes, from:, to:)
        clauses = []
        if to
          clauses << Sequel.&({ axes[:not_before] => nil }, Sequel.~(axes[:not_after] => nil),
                              axes[:not_after] > to)
        end
        if from
          clauses << Sequel.&({ axes[:not_after] => nil }, Sequel.~(axes[:not_before] => nil),
                              axes[:not_before] < from)
        end
        clauses.empty? ? Sequel.expr(false) : Sequel.|(*clauses)
      end

      # == The completed walk (#walked_page) — one rule for every filtered lane
      #
      # A lane's ranked window that the catalogue filters thin below the
      # page is widened (WALK_GROWTH times, up to WALK_READ_CEILING index
      # hits) until the page fills or the lane's matches run out, so a short
      # page is never a silent maybe: it says WALK_COMPLETE_NOTE (every
      # match was read) or #walk_cut_note (where the read stopped). The line
      # rides #incomplete_hint, which the command line prints as its note
      # and the assistant tool's record carries in its note — one code path.
      WALK_COMPLETE_NOTE = "these are all: every match was read under the filters"
      # const: index hits a lane's filtered walk reads before it stops and
      # says so — a speed choice (each step re-reads the ranked window)
      WALK_READ_CEILING = 20_000
      # const: how many times wider each step of the walk reads — a speed
      # choice (three reads reach the ceiling from a page of 20)
      WALK_GROWTH = 10

      # The line a walk cut at +read+ hits leaves.
      def self.walk_cut_note(read)
        "stopped at the limit of #{read.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} matches scanned — " \
          "more may exist"
      end

      # nil, or INCOMPLETE_PAGE_HINT after a #run whose page may be missing
      # matches beyond the inner window. Reset on every run.
      attr_reader :incomplete_hint

      private

      # Record the completeness verdict for the page a run just filled (the
      # class-note condition: full inner window AND active catalog filters
      # AND a short page).
      def note_page_completeness(window_exhausted:, filters_active:, page_size:, limit:)
        @incomplete_hint = window_exhausted && filters_active && page_size < limit ? INCOMPLETE_PAGE_HINT : nil
      end

      # The page of a lane read through the completed walk: +read+ (size →
      # the lane's first +size+ hits in rank order) and +keep+ (hits → the
      # page rows the filters keep, in order); +filtered+ whether any
      # catalogue filter can thin the window (without one the first window
      # is the page). Sets #incomplete_hint to the walk's line.
      def walked_page(limit:, window:, filtered:, read:, keep:)
        size = window
        page = []
        taken = 0
        loop do
          hits = read.call(size)
          hits.drop(taken).each_slice(window) do |slice|
            page.concat(keep.call(slice))
            break if page.size >= limit
          end
          taken = hits.size
          exhausted = hits.size < size
          if page.size >= limit || exhausted || !filtered || size >= WALK_READ_CEILING
            note_walk(shown: page.size, limit: limit, filtered: filtered, cut: (taken unless exhausted))
            return page.first(limit)
          end
          size = [size * WALK_GROWTH, WALK_READ_CEILING].min
        end
      end

      # The walk's line for a page of +shown+ rows: nil when the page is
      # full or nothing filtered it; otherwise "these are all", or where
      # the read was +cut+ (nil: the matches ran out).
      def note_walk(shown:, limit:, filtered:, cut:)
        @incomplete_hint = if shown >= limit || !filtered then nil
                           elsif cut then CatalogJoin.walk_cut_note(cut)
                           else WALK_COMPLETE_NOTE
                           end
      end

      # Look the index hits' passage_ids up in the catalog, applying the
      # two-level visibility rule (neither passage nor its document withdrawn)
      # plus the optional language and license filters. No ordering: the
      # caller restores its own index order. +from+/+to+/+place+ (P15-2) add the
      # document-grained timeline filter; +facets+ (P17-2) the
      # document-grained facet filter ({facet name => pattern}); +source+
      # (P22-1) scopes to one source slug.
      def catalog_rows(passage_ids, lang:, license:, from: nil, to: nil, place: nil, facets: nil, source: nil,
                       sources: nil, loans: nil, meter: nil, meter_pattern: nil, lect_pairs: nil,
                       lect_target: nil, script: nil, within: nil, date_basis: nil, exclude_sources: nil,
                       only_sources: nil, exclude_quality: nil, exclude_licenses: nil)
        visible_passages(lang: lang, license: license, from: from, to: to, place: place,
                         facets: facets, source: source, sources: sources, loans: loans,
                         meter: meter, meter_pattern: meter_pattern, lect_pairs: lect_pairs,
                         lect_target: lect_target, script: script, within: within,
                         date_basis: date_basis, exclude_sources: exclude_sources, only_sources: only_sources,
                         exclude_quality: exclude_quality, exclude_licenses: exclude_licenses)
          .where(Sequel[:passages][:id] => passage_ids)
          .select(*catalog_columns).all
      end

      # The passages/documents/sources join with the two-level visibility rule
      # (neither passage nor its document withdrawn) and the optional
      # language/license filters — unordered, unselected, so callers add their
      # own scoping (Random's source filter + ORDER BY RANDOM(), a caller's
      # id join). One place for the visibility rule so it can never drift.
      #
      # +from+/+to+/+place+ (P15-2, the timeline) filter on the
      # document's document_axes rows — a single correlated EXISTS, so a
      # document with several timeline rows (a chronicle's annals, Part 2) never
      # multiplies passage rows. A document with NO timeline row is undated and
      # falls out under any active date/place filter (an absence, never an
      # error). +source+ (P22-1, `--source SLUG`) filters on the already-joined
      # sources row — validated CLI-side, so an unknown slug never reaches here
      # as a silent empty result. +sources+ (P37-8, `--axis`) is the multi-source
      # generalization of +source+: a research axis expands to its member slugs
      # and filters on `slug IN (...)` — an ordinary catalog-side conjunct, so it
      # composes with every search path exactly as the single-slug filter does
      # (and, being catalog-side, arms the inner-window honesty hint). An empty
      # list is treated as no filter (never a silent `IN ()`); it AND-composes
      # with +source+ when both are given. +lect_pairs+ (P57-4, Query::Search's
      # `--lect` filter) is a precomputed array of [language, source slug]
      # pairs ALREADY resolved through Nabu::Lects — this module stays
      # DB-only and never touches the resolver itself; an empty array is a
      # legal "matches nothing" (never a silent no-op — unlike +sources+,
      # which treats [] as "no filter").
      # +lect_target+ (P58-4) is the materialized-facet successor to
      # +lect_pairs+: the raw --lect id, filtered as (a lect facet row under
      # the target) OR (the bare stored code matches AND no facet row) — the
      # LectFacets invariant "no row means identity" makes the two branches
      # exhaustive, and per-DOCUMENT journal rulings ride branch one, which
      # (language, source) pairs cannot express. Search picks the path:
      # facet rows present -> lect_target, none -> the legacy pairs.
      # +date_basis+ (P122-1, `--date-basis`) is a parsed class list
      # (Nabu::Query::DateBasis): the document's PRIMARY dated row must carry one
      # of the classes, and an active +from+/+to+ window then reads THAT row
      # (#primary_date_exists) — the holdout question "documents dated by
      # composition era in this window" — while +place+ keeps its any-row
      # lane.
      def visible_passages(lang:, license:, from: nil, to: nil, place: nil, facets: nil, source: nil,
                           sources: nil, loans: nil, meter: nil, meter_pattern: nil, lect_pairs: nil,
                           lect_target: nil, script: nil, within: nil, date_basis: nil,
                           exclude_sources: nil, only_sources: nil, exclude_quality: nil, exclude_licenses: nil)
        dataset = @catalog[:passages]
                  .join(:documents, id: Sequel[:passages][:document_id])
                  .join(:sources, id: Sequel[:documents][:source_id])
                  .where(Sequel[:passages][:withdrawn] => false,
                         Sequel[:documents][:withdrawn] => false)
                  .exclude(succeeded_retired_passage)
                  .exclude(superseded_live_passage)
        dataset = dataset.where(Sequel[:sources][:slug] => source) if source
        dataset = dataset.where(Sequel[:sources][:slug] => sources) if sources && !sources.empty?
        # The index tier (Query::TierScope): catalog-side only — a keyed
        # lookup of each hit's source, never a MATCH conjunct (a negative
        # `source :` conjunct reads the print tier's whole posting lists).
        dataset = dataset.exclude(Sequel[:sources][:slug] => exclude_sources) if exclude_sources&.any?
        dataset = dataset.where(Sequel[:sources][:slug] => only_sources) if only_sources
        # The reader's text-quality restriction (Nabu::TextQuality): the
        # labelled sources whose label was not asked for, left out the same
        # keyed way.
        dataset = dataset.exclude(Sequel[:sources][:slug] => exclude_quality) if exclude_quality&.any?
        dataset = dataset.where(Sequel[:passages][:language] => Nabu::Query::LanguageAliases.variants(lang)) if lang
        dataset = dataset.where(license_expr => license) if license
        # The licence classes a surface leaves out unless asked (the
        # assistant tools), left out as the page is read so it fills.
        dataset = dataset.exclude(license_expr => exclude_licenses) if exclude_licenses&.any?
        dataset = timeline_conjuncts(dataset, from: from, to: to, place: place, date_basis: date_basis)
        dataset = dataset.where(script_exists(script)) if script
        dataset = dataset.where(within_exists(*within)) if within
        (facets || {}).each do |facet, pattern|
          dataset = dataset.where(facet == "kind" ? kind_exists(pattern) : facet_exists(facet, pattern))
        end
        dataset = dataset.where(loans_exists(loans)) if loans
        dataset = dataset.where(lect_pairs_expr(lect_pairs)) if lect_pairs
        dataset = dataset.where(lect_target_expr(lect_target)) if lect_target
        if meter || meter_pattern
          dataset = dataset.where(Sequel[:passages][:id] => meter_enrichments(meter, meter_pattern)
                                                            .select(:passage_id))
        end
        dataset
      end

      # == A retired edition answers through its successor
      #
      # When upstream renames an edition (Cicero's speeches: perseus-lat1
      # retired for perseus-lat2) or merges per-book works into one (Livy:
      # phi0914.phi00131 into phi0914.phi001), the attic keeps the old file
      # and the library loads it beside its successor, so one sentence
      # answered twice. A passage of a retired CTS edition leaves the
      # visible set when a live passage of the same source and language
      # stands at the same citation in a live, unretired edition of the
      # same work — the retired urn's work id equal to the successor's, or
      # the successor's followed by the citation's own first unit (the
      # merged book: phi001 + 31 at 31.1.1). The retired passage stays
      # readable by its urn (show reads the catalog directly), and a
      # citation no successor holds stays in search. Read from the catalog
      # at query time: no index rebuild. Urns outside urn:cts: carry no
      # work.edition shape and are never hidden by this rule.
      #
      # The successor's work id opens the retired urn, so the two share its
      # textgroup ("urn:cts:latinLit:phi0914", the urn up to its first dot)
      # and the successors are read by a range on the urn index — never
      # every document of the source for every passage (a retired Tacitus
      # edition of 721 passages cost four seconds that way).
      def succeeded_retired_passage
        retired = Sequel[:documents]
        later = Sequel[:successor]
        held = Sequel[:successor_passage]
        suffix = Sequel.function(:substr, Sequel[:passages][:urn], Sequel.function(:length, retired[:urn]) + 1)
        textgroup = Sequel.function(:substr, retired[:urn], 1, Sequel.function(:instr, retired[:urn], ".") - 1)
        successors = @catalog.from(Sequel[:documents].as(:successor))
                             .join(Sequel[:passages].as(:successor_passage),
                                   # unindexable on purpose, as the language below: the
                                   # successor's passage is found by its urn
                                   Sequel.function(:coalesce, held[:document_id], 0) => later[:id])
                             .where(later[:urn] > Sequel.join([textgroup, "."]))
                             .where(later[:urn] < Sequel.join([textgroup, "/"]))
                             # unindexable on purpose: the successors are found by the urn range
                             .where(Sequel.function(:coalesce, later[:source_id], 0) => retired[:source_id],
                                    later[:withdrawn] => false,
                                    later[:retired_upstream] => false, held[:withdrawn] => false,
                                    # unindexable on purpose: the successor's passage is
                                    # found by its urn, never by the language index
                                    Sequel.function(:coalesce, held[:language], "") =>
                                      Sequel[:passages][:language])
                             .exclude(later[:id] => retired[:id])
                             .where(held[:urn] => Sequel.join([later[:urn], suffix]))
                             .where(same_work(retired[:urn], later[:urn], suffix))
        Sequel.&({ retired[:retired_upstream] => true }, Sequel.like(retired[:urn], "urn:cts:%"),
                 successors.select(1).exists)
      end

      # == A lower live edition yields to a higher one
      #
      # The Perseus reader family loads a lower edition beside the highest
      # when it holds books the highest lacks (Perseus#kept_editions) —
      # Livy's lat2 for books 1-30 beside lat5 — but such an edition may
      # also hold the higher one's books. A CTS passage of a live edition
      # leaves the visible set when a live, unretired edition of the same
      # source, language and work with a higher version holds a passage at
      # the same citation; it stays readable by its urn. Only the readers
      # that apply that rule (EDITION_COVERAGE_ADAPTERS). Versions compare
      # by the number of the slug's last token, then its letter (grc10
      # above grc9, 1st1K-grc2a above opp-grc2); on an exact tie the later
      # urn wins. The candidates are read by a range on the urn index (the
      # work's own editions), the passage by its urn.
      def superseded_live_passage
        lower = Sequel[:documents]
        higher = Sequel[:higher]
        held = Sequel[:higher_passage]
        suffix = Sequel.function(:substr, Sequel[:passages][:urn], Sequel.function(:length, lower[:urn]) + 1)
        editions = higher_editions(lower)
                   .join(Sequel[:passages].as(:higher_passage),
                         Sequel.function(:coalesce, held[:document_id], 0) => higher[:id])
                   .where(held[:withdrawn] => false,
                          Sequel.function(:coalesce, held[:language], "") => Sequel[:passages][:language])
                   .where(held[:urn] => Sequel.join([higher[:urn], suffix]))
        Sequel.&({ Sequel[:sources][:adapter_class] => EDITION_COVERAGE_ADAPTERS },
                 Sequel.like(lower[:urn], "urn:cts:%"), editions.select(1).exists)
      end

      # The live, unretired editions (aliased +higher+) of +lower+'s work in
      # its source with a higher version and the same translator — the
      # documents the rule above looks in for a passage at the citation.
      def higher_editions(lower)
        higher = Sequel[:higher]
        work = edition_work(lower[:urn])
        @catalog.from(Sequel[:documents].as(:higher))
                .where(higher[:urn] > Sequel.join([work, "."]))
                .where(higher[:urn] < Sequel.join([work, "/"]))
                .where(Sequel.function(:coalesce, higher[:source_id], 0) => lower[:source_id],
                       higher[:withdrawn] => false, higher[:retired_upstream] => false)
                .where(edition_work(higher[:urn]) => work)
                .where(version_above(higher[:urn], lower[:urn]))
                .where(same_translator(lower, higher))
      end

      # Whether either rule above can leave a passage of the document
      # (+documents+, joined to its sources row) out of the visible set: a
      # retired CTS edition, or a CTS edition of a reader that applies the
      # coverage rule with a higher edition of its work to yield to. A
      # document of which this is false keeps every live passage visible,
      # so a caller may count its passages without reading them by urn.
      def edition_rule_may_apply(documents = Sequel[:documents])
        Sequel.&(Sequel.like(documents[:urn], "urn:cts:%"),
                 Sequel.|({ documents[:retired_upstream] => true },
                          Sequel.&({ Sequel[:sources][:adapter_class] => EDITION_COVERAGE_ADAPTERS },
                                   higher_editions(documents).select(1).exists)))
      end

      # A translation by another translator is another text, not a copy:
      # the higher edition hides the lower only when the two state the
      # same "translator" (the reader's own comparison,
      # Perseus#translator_of) or either states none — originals carry
      # none, so their rule is unchanged. Murray's Iliad (eng3) keeps
      # every card beside Butler's (eng4).
      def same_translator(lower, higher)
        lower_translator = Sequel.function(:json_extract, lower[:metadata_json], "$.translator")
        higher_translator = Sequel.function(:json_extract, higher[:metadata_json], "$.translator")
        Sequel.|({ lower_translator => nil }, { higher_translator => nil }, { lower_translator => higher_translator })
      end

      # The readers that load a lower edition only for the books the
      # highest lacks (Perseus#kept_editions). Other CTS sources load
      # several editions of one work by their own rule — witnesses of one
      # charter (formulae-open), PTA's and CSEL's editions — and keep them.
      # const: the adapters of the Perseus reader family that use the
      # edition-coverage rule, named one by one. First1KGreek is left out:
      # where it holds two editions of one work the higher is a set of
      # fragments or excerpts numbered on its own scheme, so an equal
      # citation label there names different text.
      EDITION_COVERAGE_ADAPTERS = %w[
        Nabu::Adapters::Perseus Nabu::Adapters::PerseusLatin
        Nabu::Adapters::PerseusAnglit Nabu::Adapters::PerseusFarsilit
      ].freeze
      private_constant :EDITION_COVERAGE_ADAPTERS

      # The slugs of the sources where the two rules above can leave a
      # passage out of the visible set: a source holding a retired CTS
      # edition (read by a range on the urn index), or one of the
      # EDITION_COVERAGE_ADAPTERS. A count read from the index alone
      # counts such copies; outside these sources it is already exact.
      def edition_copy_sources
        retired = @catalog[:documents].where(retired_upstream: true)
                                      .where { (urn >= "urn:cts:") & (urn < "urn:cts;") }
                                      .distinct.select(:source_id)
        @catalog[:sources].where(Sequel.|({ id: retired }, { adapter_class: EDITION_COVERAGE_ADAPTERS }))
                          .order(:slug).select_map(:slug)
      end

      # "urn:cts:ns:tg.work.edition" → "urn:cts:ns:tg.work".
      def edition_work(urn)
        Sequel.function(:rtrim, Sequel.function(:rtrim, urn, Sequel.function(:replace, urn, ".", "")), ".")
      end

      LETTERS = [*"a".."z", *"A".."Z"].join
      private_constant :LETTERS

      # [number, letter] of an edition urn's version: the slug's last
      # "-" token without its language letters ("perseus-grc10" → 10, "";
      # "1st1K-grc2a" → 2, "a").
      def edition_version(urn)
        token = Sequel.function(:substr, urn,
                                Sequel.function(:length, Sequel.function(:rtrim, urn,
                                                                         Sequel.function(:replace, urn, "-", ""))) + 1)
        version = Sequel.function(:ltrim, token, LETTERS)
        [Sequel.cast(version, Integer), Sequel.function(:ltrim, version, "0123456789")]
      end

      def version_above(urn, other)
        number, letter = edition_version(urn)
        other_number, other_letter = edition_version(other)
        Sequel.|(number > other_number,
                 Sequel.&({ number => other_number }, letter > other_letter),
                 Sequel.&({ number => other_number }, { letter => other_letter }, urn > other))
      end

      # +old+ (an edition urn) belongs to the work of +urn+ (an edition
      # urn): its work id is that work's, or that work's followed by the
      # first unit of +suffix+ (":31.1.1" → "31").
      def same_work(old, urn, suffix)
        work = Sequel.function(:rtrim, Sequel.function(:rtrim, urn, Sequel.function(:replace, urn, ".", "")), ".")
        rest = Sequel.function(:substr, old, Sequel.function(:length, work) + 1)
        citation = Sequel.function(:substr, suffix, 2)
        unit = Sequel.function(:substr, citation, 1,
                               Sequel.function(:instr, Sequel.join([citation, "."]), ".") - 1)
        Sequel.&({ Sequel.function(:substr, old, 1, Sequel.function(:length, work)) => work },
                 Sequel.|(Sequel.like(rest, ".%"),
                          Sequel.like(rest, Sequel.join([unit, ".%"]))))
      end

      # The documents ⋈ sources half of #visible_passages: the document
      # visibility rule and every DOCUMENT-grain conjunct the passage
      # dataset would apply (source/sources, license, the date window,
      # --date-basis, place, script, radius, the kind facet, a facet carried
      # at document grain only, and the materialized lect target), each
      # built by the same helper. The passage-grain conjuncts (passage
      # withdrawal and language, loans, meter, a facet the passage surface
      # also carries, the legacy (language, source) lect pairs) are
      # accepted and ignored: a caller narrows a candidate set with this
      # dataset and then runs #catalog_rows over the survivors, which
      # applies every conjunct. So this read only ever prunes documents the
      # full filter would drop too.
      def visible_documents(license: nil, from: nil, to: nil, place: nil, facets: nil, source: nil, sources: nil,
                            lect_target: nil, script: nil, within: nil, date_basis: nil, exclude_sources: nil,
                            only_sources: nil, exclude_quality: nil, exclude_licenses: nil, **_passage_grain)
        dataset = @catalog[:documents]
                  .join(:sources, id: Sequel[:documents][:source_id])
                  .where(Sequel[:documents][:withdrawn] => false)
        dataset = dataset.where(Sequel[:sources][:slug] => source) if source
        dataset = dataset.where(Sequel[:sources][:slug] => sources) if sources && !sources.empty?
        # The index tier is a document's (its source's): the same filter as
        # visible_passages applies.
        dataset = dataset.exclude(Sequel[:sources][:slug] => exclude_sources) if exclude_sources&.any?
        dataset = dataset.where(Sequel[:sources][:slug] => only_sources) if only_sources
        dataset = dataset.exclude(Sequel[:sources][:slug] => exclude_quality) if exclude_quality&.any?
        dataset = dataset.where(license_expr => license) if license
        dataset = dataset.exclude(license_expr => exclude_licenses) if exclude_licenses&.any?
        dataset = timeline_conjuncts(dataset, from: from, to: to, place: place, date_basis: date_basis)
        dataset = dataset.where(script_exists(script)) if script
        dataset = dataset.where(within_exists(*within)) if within
        (facets || {}).each do |facet, pattern|
          next unless facet == "kind" || !passage_facet_name?(facet)

          dataset = dataset.where(facet == "kind" ? kind_exists(pattern) : document_facet_exists(facet, pattern))
        end
        dataset = dataset.where(lect_target_expr(lect_target)) if lect_target
        dataset
      end

      # The date window, --date-basis and --place conjuncts on a dataset
      # carrying documents (#visible_passages' rule, shared by
      # #visible_documents).
      def timeline_conjuncts(dataset, from:, to:, place:, date_basis:)
        if date_basis
          dataset = dataset.where(primary_date_exists(date_basis, from: from, to: to))
          dataset = dataset.where(timeline_exists(from: nil, to: nil, place: place)) if place
        elsif from || to || place
          dataset = dataset.where(timeline_exists(from: from, to: to, place: place))
        end
        dataset
      end

      # The meter facet (P45-5, `search --meter`): passages carrying a P44-6/7
      # meter enrichment (kind="meter" — pedecerto's Latin scansions,
      # hypotactic's Greek ones) whose payload meter code / foot pattern
      # matches case-insensitively (pedecerto codes are "H"/"P", hypotactic
      # names are lowercase — one filter must reach both).
      #
      # COST, measured on the live catalog 2026-07-25 (P42 rule — justify
      # read-time work from reality): the meter layer is 65,185 rows, and a
      # full kind-scan with json_extract costs ~40ms; as an IN-subquery it is
      # computed once per page and semi-joined, so both the windowed search
      # path (≤ limit×10 candidate ids) and a term-less browse stay well
      # under the probe budget. That is why there is NO derived column and NO
      # new index: the layer is bounded by scanned verse (10⁵ rows), not by
      # the corpus (10⁷ passages) — a write-time projection would buy nothing
      # measurable and cost a migration + rebuild bookkeeping. Revisit only
      # if the meter layer ever grows corpus-shaped.
      def meter_enrichments(meter, pattern)
        dataset = @catalog[:enrichments].where(kind: "meter")
        dataset = dataset.where(payload_field("meter") => meter.to_s.downcase) if meter
        dataset = dataset.where(payload_field("pattern") => pattern.to_s.downcase) if pattern
        dataset
      end

      # lower(json_extract(payload_json, '$.<key>')) — the case-insensitive
      # probe into the enrichment payload.
      def payload_field(key)
        Sequel.function(:lower, Sequel.function(:json_extract, :payload_json, "$.#{key}"))
      end

      # A correlated EXISTS over document_axes for the current document. The
      # window reads CatalogJoin.window_match (the module note): a
      # closed-interval overlap for a row with both bounds (NOT naive
      # containment, which would drop every precision="low" century-range
      # doc), and an open-ended row read at its one known bound — it never
      # vanishes from a window that reaches that bound, and never answers
      # one that does not.
      # +place+ is a PlaceFilter::Resolution (a raw string coerces to the
      # name-LIKE lane, byte-identical pre-P75 behavior): the conjunct is
      # name-ILIKE OR identity-claims — a resolved name keeps its name
      # recall, a mint is identity-only (PlaceFilter class note).
      # P122-1: the any-row filter promises UPSTREAM dates, so the silver
      # estimate lane (Store::SilverDates) never answers it — estimates are
      # reached only by naming them (`--date-basis silver`).
      #
      # The window at the document grain: under an active window (with or
      # without a place), a DATELESS row (a place-only row — a letter's
      # received place, a sender place, an HGV place-only row; an
      # artifact-script row) no longer answers the window by its NULL
      # bounds alone; it answers only when the document's own upstream
      # date evidence overlaps the window, or when the document carries no
      # upstream date evidence at all (the honest-undated stance). A dated
      # row keeps its own window∧place agreement. The place-only lane is
      # untouched. The window reads the TEXT's dates (#text_date): an
      # edition-class row (a print year) answers only for a document with
      # no other upstream dated row.
      def timeline_exists(from:, to:, place:)
        axes = Sequel[:document_axes]
        sub = upstream_axes(axes)
        resolution = PlaceFilter.coerce(place)
        sub = sub.where(place_match(axes, resolution)) if resolution
        if from || to
          sub.where(Sequel.|(Sequel.&(dated_row(axes), text_date(axes), window_overlap(axes, from: from, to: to)),
                             Sequel.&(~dated_row(axes), document_dates_fit(from: from, to: to))))
             .exists
        else
          sub.exists
        end
      end

      # The document's upstream axis rows (silver estimates never answer
      # the any-row filter — P122-1), correlated on documents.id.
      def upstream_axes(axes)
        Store::SilverDates.upstream(@catalog[:document_axes], axes: axes)
                          .where(axes[:document_id] => Sequel[:documents][:id])
      end

      # The documents whose upstream date-and-place rows match +place+ (a
      # PlaceFilter::Resolution or a raw pattern): an UNCORRELATED set, so a
      # term-less browse is walked from the place's documents rather than
      # from every passage with a per-passage check (a browse by
      # `oxyrhynch%` read the whole core, over 300 s). A pure name pattern
      # with a literal head walks the place-name index (PlacePrefix); the
      # place condition itself still decides. A necessary condition of
      # #timeline_exists' place conjunct, which stays.
      def place_documents(place)
        axes = Sequel[:document_axes]
        resolution = PlaceFilter.coerce(place)
        rows = Store::SilverDates.upstream(@catalog[:document_axes], axes: axes)
        if resolution.pattern && !resolution.identity? &&
           (head = PlacePrefix.ranges(axes[:place_name], resolution.pattern))
          rows = rows.where(head)
        end
        # A pure identity reads the claims off the partial place-ref index.
        rows = rows.exclude(axes[:place_ref] => nil) if resolution.pattern.nil?
        rows.where(place_match(axes, resolution)).select(axes[:document_id])
      end

      # name-ILIKE OR identity-claims for a PlaceFilter::Resolution.
      def place_match(axes, resolution)
        clauses = []
        clauses << Sequel.ilike(axes[:place_name], resolution.pattern) if resolution.pattern
        clauses << place_ref_claims(axes, resolution.identities) if resolution.identity?
        Sequel.|(*clauses)
      end

      def dated_row(axes) = Sequel.|(Sequel.~(axes[:not_before] => nil), Sequel.~(axes[:not_after] => nil))

      # The window rule as one boolean expression (TRUE with no window).
      def window_overlap(axes, from:, to:) = CatalogJoin.window_match(axes, from: from, to: to)

      # TRUE when the current document has no upstream dated row, or one
      # overlapping the window — the date evidence a dateless place row
      # borrows (#timeline_exists).
      def document_dates_fit(from:, to:)
        dates = Sequel[:date_axes]
        evidence = Store::SilverDates.upstream(@catalog.from(Sequel.as(:document_axes, :date_axes)), axes: dates)
                                     .where(dates[:document_id] => Sequel[:documents][:id])
                                     .where(dated_row(dates))
        Sequel.|(~evidence.exists,
                 evidence.where(text_date(dates)).where(window_overlap(dates, from: from, to: to)).exists)
      end

      # TRUE when a dated row may answer the window as the TEXT's date: any
      # row but an edition-class one, and an edition row (a print year)
      # only when its document has no other upstream dated row. The Aeneid
      # dated 1881 by Greenough's edition and 70–19 BCE by its composition
      # answers `--to 100`, never `--from 1800`; a print with nothing else
      # still answers by its year. A NULL class (a pre-058 catalog) reads
      # as artifact.
      def text_date(axes)
        other = Sequel[:text_axes]
        texts = Store::SilverDates.upstream(@catalog.from(Sequel.as(:document_axes, :text_axes)), axes: other)
                                  .where(other[:document_id] => axes[:document_id])
                                  .where(dated_row(other))
                                  .exclude(date_class_expr(other) => Nabu::Query::DateBasis::EDITION)
        Sequel.|(Sequel.~(date_class_expr(axes) => Nabu::Query::DateBasis::EDITION), ~texts.exists)
      end

      # The --date-basis filter (P122-1): a correlated EXISTS over the
      # document's PRIMARY dated row — document grain (passage_seq_from
      # NULL), at least one bound, and no other such row of the document
      # preceding it in the (silver rank, coalesce(not_before, not_after),
      # id) order, so any upstream date outranks every silver estimate —
      # whose class (NULL reads "artifact", Nabu::Query::DateBasis) is one of
      # +bases+. The rule is the documents export's and `nabu show`'s, so a filtered
      # page never disagrees with the card. +from+/+to+ apply the
      # window rule (#timeline_exists) to that same row. Cost: the
      # inner NOT EXISTS rides the document_id index over a document's
      # handful of axis rows, per candidate — the timeline filter's class.
      def primary_date_exists(bases, from: nil, to: nil)
        primary = Sequel[:primary_axes]
        @catalog.from(Sequel.as(:document_axes, :primary_axes))
                .where(primary[:document_id] => Sequel[:documents][:id])
                .where(dated_document_grain(primary))
                .where(date_class_expr(primary) => bases)
                .then { |dataset| overlapping(dataset, primary, from: from, to: to) }
                .exclude(earlier_dated_row(primary).exists)
                .exists
      end

      # Any other document-grain dated row of the same document that sorts
      # before +primary+ in the primary-row order.
      def earlier_dated_row(primary)
        rival = Sequel[:rival_axes]
        @catalog.from(Sequel.as(:document_axes, :rival_axes))
                .where(rival[:document_id] => primary[:document_id])
                .where(dated_document_grain(rival))
                .where(sorts_before([[Nabu::Query::DateBasis.rank_expr(rival), Nabu::Query::DateBasis.rank_expr(primary)],
                                     [date_key(rival), date_key(primary)], [rival[:id], primary[:id]]]))
      end

      def dated_document_grain(axes)
        Sequel.&({ axes[:passage_seq_from] => nil },
                 Sequel.|(Sequel.~(axes[:not_before] => nil), Sequel.~(axes[:not_after] => nil)))
      end

      def date_key(axes) = Sequel.function(:coalesce, axes[:not_before], axes[:not_after])

      def date_class_expr(axes)
        Sequel.function(:coalesce, axes[:date_class], Nabu::Query::DateBasis::ARTIFACT)
      end

      # Lexicographic (a1, a2, …) < (b1, b2, …) over [a, b] pairs.
      def sorts_before(pairs)
        (left, right), *rest = pairs
        less = Sequel.expr(left) < right
        return less if rest.empty?

        Sequel.|(less, Sequel.&({ left => right }, sorts_before(rest)))
      end

      # +dataset+ narrowed by the window rule (CatalogJoin.window_match,
      # #timeline_exists' rule) on +axes+; unchanged when no window is active.
      def overlapping(dataset, axes, from:, to:)
        return dataset unless from || to

        dataset.where(window_overlap(axes, from: from, to: to))
      end

      # TRUE when the row's place_ref claims ANY of +identities+ in any
      # spelling — Nabu::PlaceRefs.ref_globs owns the spellings; the field
      # is space-padded per that contract. Same correlated, per-candidate
      # cost class as the name-ILIKE lane (no place_ref index by design —
      # the axes row fetch rides the document_id index either way).
      def place_ref_claims(axes, identities)
        padded = Sequel.join([" ", axes[:place_ref], " "])
        Sequel.|(*identities.flat_map do |namespace, id|
          Nabu::PlaceRefs.ref_globs(namespace, id).map do |glob|
            Sequel.expr(Sequel.function(:glob, glob, padded) => 1)
          end
        end)
      end

      # The geo-radius filter (P75 C-9): a correlated EXISTS over the
      # COORDINATES lane (document_axes.place_lat/lon — source-asserted
      # find-locations, P69-1). Distance is equirectangular in pure SQL
      # arithmetic — per-degree km scales with the longitude scale computed
      # ONCE in Ruby at the query's own latitude — so no SQLite math
      # functions are needed; the approximation error is <1% at the
      # provenance radii this serves (≤ a few hundred km). A gazetteer-wide
      # radius (place_ref → place_index coords) would need a write-time
      # doc-coordinates projection — deliberately out of C-9 (plan note).
      def within_exists(lat, lon, radius_km)
        axes = Sequel[:document_axes]
        lat_scale = 110.574
        lon_scale = 111.320 * Math.cos(lat * Math::PI / 180)
        dlat = (axes[:place_lat] - lat) * lat_scale
        dlon = (axes[:place_lon] - lon) * lon_scale
        @catalog[:document_axes]
          .where(axes[:document_id] => Sequel[:documents][:id])
          .exclude(axes[:place_lat] => nil).exclude(axes[:place_lon] => nil)
          .where(((dlat * dlat) + (dlon * dlon)) <= radius_km * radius_km)
          .exists
      end

      # The script filter (P75 C-2): a document matches +code+ when its
      # resolved lect id claims the held surface's script — a ~code segment,
      # last-but-@ in the canonical order, so it ends the value or an @ortho
      # follows — OR its artifact-script axis row claims the artifact's
      # original system (the D60-b differs-only lane). Either lane answers
      # "Latin-script Gaulish"; absence from both is honest absence. +code+
      # is validated upstream (Search#script_code): bare [a-z]{4}, so the
      # LIKE interpolation carries no metacharacters.
      def script_exists(code)
        facets = Sequel[:document_facets]
        held = @catalog[:document_facets]
               .where(facets[:document_id] => Sequel[:documents][:id],
                      facets[:facet] => Store::LectFacets::FACET)
               .where(Sequel.like(facets[:value], "%~#{code}") |
                      Sequel.like(facets[:value], "%~#{code}@%"))
               .exists
        axes = Sequel[:document_axes]
        artifact = @catalog[:document_axes]
                   .where(axes[:document_id] => Sequel[:documents][:id],
                          axes[:artifact_script] => code)
                   .exists
        Sequel.|(held, artifact)
      end

      # A correlated EXISTS over document_facets for the current document
      # (P17-2, the genre facet — one EXISTS per active facet, so a document
      # carrying several facet rows never multiplies passage rows). The
      # pattern matches the normalized value OR the upstream raw code
      # case-insensitively (`--type epitaph` and `--type titsep?` both work;
      # LIKE patterns pass through, the --place semantics). A document with
      # no facet row falls out under an active filter — honest absence.
      #
      # A facet NAME is one axis across both grains: when the passage facet
      # surface carries the name too, the filter also admits the passages
      # tagged with it (#passage_facet_in) — OR'd with the document lane
      # when both grains carry the name, alone when only passages do. The
      # grain probes are two index-backed LIMIT 1 reads per active facet,
      # re-read every call (a long-lived searcher sees a builder refresh).
      def facet_exists(facet, pattern)
        return document_facet_exists(facet, pattern) unless passage_facet_name?(facet)

        passage = passage_facet_in(facet, pattern)
        return passage if @catalog[:document_facets].where(facet: facet.to_s).empty?

        Sequel.|(document_facet_exists(facet, pattern), passage)
      end

      # The passage grain: passages.id IN the pairs of every dictionary
      # value under +facet+ whose value OR authority ref matches +pattern+
      # (the value/raw semantics of the document lane). The pattern scans
      # only the distinct-value dictionary; the pairs answer by their
      # (value_id, passage_id) primary key — never a scan of the tag rows.
      def passage_facet_in(facet, pattern)
        value_ids = @catalog[:passage_facet_values]
                    .where(facet: facet.to_s)
                    .where(Sequel.ilike(:value, pattern) | Sequel.ilike(:ref, pattern))
                    .select(:id)
        Sequel.expr(Sequel[:passages][:id] => @catalog[:passage_facets].where(value_id: value_ids)
                                                                       .select(:passage_id))
      end

      # Does the passage facet surface carry +facet+? False on a catalog
      # predating it (the lane simply stays document-grain).
      def passage_facet_name?(facet)
        @catalog.table_exists?(:passage_facet_values) &&
          !@catalog[:passage_facet_values].where(facet: facet.to_s).empty?
      end

      def document_facet_exists(facet, pattern)
        facets = Sequel[:document_facets]
        @catalog[:document_facets]
          .where(facets[:document_id] => Sequel[:documents][:id], facets[:facet] => facet.to_s)
          .where(Sequel.ilike(facets[:value], pattern) | Sequel.ilike(facets[:raw], pattern))
          .exists
      end

      # The kind facet's family semantics (P99-3, owner-ruled 2026-09-13; deepened P101
      # under the 2026-09-18 literary-family tree): any path PREFIX matches itself AND every
      # sub under it (`--kind literary` ⊇ literary/poetry;
      # `--kind literary/narrative` ⊇ literary/narrative/epic); an
      # explicit % or _ pattern matches as given. Identity semantics:
      # value only, never raw (--type keeps the raw-vocabulary lane;
      # kind values are OUR ruled paths, so raw-matching would blur the
      # two vocabularies).
      def kind_exists(pattern)
        facets = Sequel[:document_facets]
        match = if pattern.to_s.match?(/[%_]/)
                  Sequel.ilike(facets[:value], pattern)
                else
                  Sequel.ilike(facets[:value], pattern) |
                    Sequel.ilike(facets[:value], "#{pattern}/%")
                end
        @catalog[:document_facets]
          .where(facets[:document_id] => Sequel[:documents][:id], facets[:facet] => "kind")
          .where(match)
          .exists
      end

      # The loans facet (P34-2, honoring P17-1's "a future --loans facet reads
      # them without reparse"): a correlated EXISTS over the passage's OWN
      # stored annotations — json_each unpacks the "loans" object ({code =>
      # token count}, the language-contact layer the Coptic Scriptorium
      # parser tallies per passage) and the code matches case-insensitively
      # (the facet house rule; verbatim upstream names like "Akkadian" stay
      # queryable as typed or folded). PASSAGE-grain, unlike the document
      # facets above, and pure query-time: no projection table, so `nabu
      # rebuild` has nothing extra to maintain — the loader's annotations_json
      # IS the facet store. The code rides as a bound value (never a JSON
      # path), so any string is safe and an unattested one is an honest empty.
      # The LIKE probe cheaply skips the JSON walk for the loan-free majority;
      # json_each on a missing/NULL path yields zero rows, never an error.
      def loans_exists(code)
        loan = Sequel[:loan]
        exists = @catalog
                 .from(Sequel.function(:json_each, Sequel[:passages][:annotations_json], "$.loans").as(:loan))
                 .where(Sequel.function(:lower, loan[:key]) => code.to_s.downcase)
                 .exists
        Sequel.like(Sequel[:passages][:annotations_json], '%"loans"%') & exists
      end

      # The OR-of-(language AND source slug) filter over +pairs+ (P57-4). An
      # empty +pairs+ is a legal, honest "matches nothing" — `id IS NULL`
      # against the passages primary key (NOT NULL), never a raised error or
      # a silently-dropped filter.
      def lect_pairs_expr(pairs)
        return { Sequel[:passages][:id] => nil } if pairs.empty?

        Sequel.|(*pairs.map do |language, slug|
          Sequel.&({ Sequel[:passages][:language] => language }, { Sequel[:sources][:slug] => slug })
        end)
      end

      # The two-branch facet filter (P58-4, class note at visible_passages).
      # Prefix semantics ride SQL: value = target, or value beginning
      # target + one axis separator (":"/"/"/"@"). Branch two applies the
      # same rule to the bare stored code — but codes never contain
      # separators, so it reduces to equality; a staged/varietied target can
      # only ever match branch one.
      def lect_target_expr(target)
        facet_rows = @catalog[:document_facets]
                     .where(document_id: Sequel[:documents][:id], facet: Store::LectFacets::FACET)
        under = Sequel.|({ value: target },
                         *%w[: / @].map { |sep| Sequel.like(:value, "#{target}#{sep}%") })
        identity = { Sequel[:documents][:language] => target }
        facet_rows.where(under).exists |
          Sequel.&(identity, ~facet_rows.exists)
      end

      # For a class whose every catalog read probes a list of passage ids
      # an index already narrowed to the language (the lemma and proximity
      # lanes): the passage-language conjunct stays, as an expression the
      # planner cannot read an index from. On the live catalog the
      # language index's statistics (334 rows per value) made
      # `language IN (grc, grc-Latn)` look cheaper than a few hundred
      # primary-key probes, so a 5,000-id probe walked the language index
      # instead — 3.5 s for λόγος's 73,825 ids, 8 s for λέγω's 174,976,
      # against 0.2 s and 0.3 s by primary key (measured 2026-12-23).
      # Included after CatalogJoin, so #visible_passages here wraps it.
      # Query::Search, whose browse reads the catalog with no id list,
      # applies #probed_language on its id probes only (Search#id_probe).
      module IdListProbes
        private

        def visible_passages(lang:, **rest)
          dataset = super(lang: nil, **rest)
          lang ? dataset.where(probed_language(lang)) : dataset
        end
      end

      # The passage-language conjunct for +lang+ as an expression no index
      # answers (coalesce over the column): same rows as the plain
      # `language IN (…)`, but the planner must reach the passages some
      # other way — by primary key, on an id-list probe.
      def probed_language(lang)
        { Sequel.function(:coalesce, Sequel[:passages][:language], "") =>
            Nabu::Query::LanguageAliases.variants(lang) }
      end

      # Effective license class: document override wins over source class (P1-3).
      def license_expr
        Sequel.function(:coalesce,
                        Sequel[:documents][:license_override],
                        Sequel[:sources][:license_class])
      end

      def catalog_columns
        [
          Sequel[:passages][:id].as(:passage_id),
          Sequel[:passages][:urn],
          Sequel[:passages][:language],
          Sequel[:passages][:text],
          Sequel[:documents][:title].as(:document_title),
          license_expr.as(:license_class),
          # P43-2: the source's optional credit line rides beside license_class
          # (sources is already joined) so every index-backed hit can render it.
          Sequel[:sources][:credit].as(:credit)
        ]
      end
    end
  end
end
