# frozen_string_literal: true

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "catalog_join"
require_relative "document_filters"
require_relative "search"
require_relative "stored_snippet"

module Nabu
  module Query
    # Proximity search (P14-8): "term A within N words of term B", the
    # TLG-style daily-use collocation probe — `search λόγος --near θεός
    # --window 5`. Built on FTS5's NEAR operator over the SAME index Search
    # uses (Store::Indexer::TABLE, the boundary-folded search forms), so it
    # needs no new schema; the catalog join, snippet, and license semantics are
    # shared with Search verbatim (CatalogJoin + Search's constants/Result).
    #
    # == The FTS5 NEAR mechanics (measured, not assumed)
    #
    # `NEAR("a" "b", N)` matches a passage when at least one instance of each
    # phrase occurs with AT MOST N tokens between them — order-independent, so
    # "a … b" and "b … a" both count. N is FTS5's second argument verbatim:
    # N=0 means the terms are immediately adjacent, N=5 allows up to five words
    # between them. (Boundary probed on SQLite 3.53 and 3.54: N=0 matches only "a b";
    # gap-k passages need N≥k.) That is exactly what `--window N` exposes — no
    # hidden ±1. Default window is 10, FTS5's own default.
    #
    # == NEAR counts FOLDED tokens (conventions §9)
    #
    # The index tokenizes text_normalized — the per-language SEARCH form, marks
    # stripped and downcased (grc ς→σ, lat v→u/j→i). NEAR windows are therefore
    # measured over folded tokens, and both query terms are folded the same way
    # before they reach the MATCH. For most languages folding is per-word
    # (token count preserved), so "N words apart" is honest. The one caveat is
    # the cuneiform fold (akk/sux): sign-joining `-`/`.` and determinative
    # braces open to SPACES, so a single transliterated word (`du-un-nu-um`,
    # `{d}EN.ZU`) becomes several folded tokens and inflates the window count —
    # the snippet still shows what matched, but a window tuned for Greek reads
    # tighter in Akkadian. Said honestly rather than hidden.
    #
    # == Two anchors, one NEAR builder
    #
    # The query carries no language, so each side folds to the Normalize
    # .query_forms UNION (the P6-4 argument: the union always contains the
    # variant the document was folded on). A NEAR clause needs ONE phrase per
    # side, so the match is the OR of NEAR clauses over the cartesian product of
    # the two sides' variants — `NEAR("av" "bv", N) OR …`. Whichever variant
    # pair the document folded on is present, so it cannot miss; the others just
    # never match.
    #
    #   - text anchor (`--near` with a positional query): anchor variants =
    #     query_forms(query).
    #   - lemma anchor (`--lemma X --near`): the lemma side expands to its
    #     attested FOLDED surface forms via the passage_lemmas index
    #     (#lemma_surface_forms) — λέγω becomes {λεγει, ειπε, εἰπειν, …} — and
    #     each folded form is a NEAR phrase. This is what makes proximity
    #     lemma-aware: εἶπε near κύριος counts as λέγω near κύριος. Homograph
    #     honesty: a folded surface form attested for this lemma may, in some
    #     passage, spell a DIFFERENT lemma's token; surface-expansion cannot
    #     tell them apart (true lemma-position search would need token offsets
    #     the FTS index does not carry). Documented, not silently precise.
    #
    # == Deliberately out of scope (said honestly)
    #
    #   - Cross-passage adjacency: the passage is the unit. Two terms in
    #     adjacent passages are NOT a proximity hit — NEAR lives inside one
    #     indexed document (one passage row), and that boundary is the honest
    #     unit of "nearness" here.
    #   - `--morph` with `--near`: morphology-narrowed proximity would need
    #     per-token offset+facet intersection the surface-expansion path cannot
    #     give; rejected at the surface with a clear message, a clean follow-up.
    #   - Collocation STATISTICS (frequency/association scores): a Phase 15
    #     concern, not painted out — this packet returns the hit passages, the
    #     raw material such a count would aggregate.
    #   - Prefix/boolean operators inside a proximity term: each side is folded
    #     and phrase-quoted, so `*`/AND/OR are taken literally. Operator-rich
    #     queries stay with plain `search`; proximity terms are words/phrases.
    class Proximity
      include CatalogJoin
      include CatalogJoin::IdListProbes
      include DocumentFilters

      # FTS5 NEAR's own default window (max tokens between the terms).
      DEFAULT_WINDOW = 10

      # Safety valve on the lemma expansion: a paradigm is finite and folding
      # collapses accent variants (measured live: ὁ→25, εἰμί→99, λέγω→140
      # distinct folded forms), so this cap is never reached in practice for the
      # attested languages — it only guards FTS5's expression-tree limits
      # against a pathological lemma. Deterministic slice (surface_forms come
      # back index-ordered), so results stay stable — and the clip is
      # ANNOUNCED (P35-6): reaching the cap sets incomplete_hint so a clipped
      # expansion never poses as the whole paradigm.
      # P96 audit re-stamp (mechanisms verified scale-safe at 106.9M).
      # census: 106877441, 2026-09-04, live fulltext (P57 full rebuild). The
      # P42-era CAUTION came true: at the old cap of 400, five of the seven
      # heaviest Greek paradigms clipped — λέγω→605, γίγνομαι→588, ποιέω→563,
      # εἰμί→476, ἔχω→408 (φέρω→389, τίθημι→378 under). Raised to 1000 (P58-0
      # recalibration): clears today's heaviest by ~65% headroom, matching the
      # growth ratio observed 24.4M→68.4M (λέγω 354→605, ×1.7). The clip
      # remains ANNOUNCED via incomplete_hint, so the next crossing degrades
      # visibly, never silently.
      MAX_LEMMA_FORMS = 1000

      # The note a lemma expansion read off a surface-form table flagged
      # stale carries (#lemma_surface_forms).
      STALE_FORMS_NOTE = "the surface-form table is out of date, so a form added by the latest " \
                         "syncs may be missed — nabu index maintain refreshes it"

      # The filtered walk's bound (#walked_assembly): FTS matches read in
      # corpus order when the catalog filters thin a full window short.
      # const: engine knob — each match read costs one catalog probe (about
      # 70 µs a passage on the live catalog, 2026-12-23), so 20,000 bound
      # the walk near 1.5 s
      WALK_CEILING = 20_000
      # const: matches per walk step (one FTS keyset read + one catalog probe)
      WALK_PAGE = 2_000

      # +lects+ / +places+: the --lect and --place resolution seams
      # (Search#initialize's contract; DocumentFilters). +walk_page+ /
      # +walk_ceiling+ override WALK_PAGE / WALK_CEILING (tests pin the
      # walk with small values).
      # The index tier this lane reads (Query::TierScope::Scope, bounded by
      # TierScope.bounded; nil = the whole library): a ranked anchor is
      # ranked in ONE read whose rows are kept to the tier's stretches (an
      # OR of rowid ranges — bm25 is then computed for the kept rows only);
      # a lemma anchor walks the stretches in corpus order, one bounded
      # read each; the passages filed since the tier table was built pass
      # the catalogue's tier filter. Measured 2026-12-28 on the live index,
      # "love" near "god": one read per stretch cost 0.23 s each (bm25
      # reads each phrase's whole posting list once per statement, so 18
      # stretches paid it 18 times: 2.9 s), the one read 0.37 s against
      # 0.50 s over both tiers. Unbounded (no usable table), the lane
      # reads the whole library and #tier_note says so.
      attr_accessor :tier_scope

      # nil, or the line the last #run leaves when its tier could not be
      # bounded.
      attr_reader :tier_note

      def initialize(catalog:, fulltext:, lects: :auto, places: nil, walk_page: WALK_PAGE,
                     walk_ceiling: WALK_CEILING)
        @catalog = catalog
        @fulltext = fulltext
        @lects = lects
        @places = places
        @walk_page = walk_page
        @walk_ceiling = walk_ceiling
      end

      # Proximity search. The anchor is EITHER +query+ (text) XOR +lemma+
      # (expanded to attested surface forms); +near+ is the second term. Returns
      # up to +limit+ Search::Result values — in bm25 rank order for a text
      # anchor, in corpus order for a lemma anchor (#fts_hits) — the snippet
      # brackets BOTH matched terms because both are NEAR phrases. +window+ is
      # the max folded tokens between the two terms (see class note). +lang+ /
      # +license+ / +source+ filter catalog-side exactly as in Search, and so
      # do the document filters (+from+/+to+, +place+, +facets+, +lect+,
      # +script+, +within+, +date_basis+ — DocumentFilters). When the
      # catalog filters thin a full window of a LEMMA anchor's corpus-order
      # matches below the page, the matches are walked on in corpus order
      # (WALK_CEILING note); a ranked text anchor keeps the announced
      # incomplete-page hint.
      def run(near:, query: nil, lemma: nil, window: DEFAULT_WINDOW, lang: nil, license: nil, limit: 20,
              source: nil, sources: nil, loans: nil, from: nil, to: nil, place: nil, facets: nil, lect: nil,
              script: nil, within: nil, date_basis: nil)
        unless [query, lemma].compact.one?
          raise ArgumentError, "give exactly one of query or lemma as the proximity anchor"
        end

        @incomplete_hint = nil
        @place_note = nil
        @tier_note = nil
        @expansion_clipped = false
        @forms_stale = false
        lang, lect = stage_language(lang, lect)
        filters = resolved_filters(lang: lang, license: license, source: source, sources: sources, loans: loans,
                                   from: from, to: to, place: place, facets: facets, lect: lect, script: script,
                                   within: within, date_basis: date_basis)
                  .merge(tier_filters, @tier_scope&.quality_filters || {})
        near_variants = folded_variants(near)
        anchor = lemma ? lemma_surface_forms(lemma) : folded_variants(query)
        return [] if near_variants.empty? || anchor.empty?

        match = near_match(anchor, near_variants, window.to_i)
        inner_limit = limit * Search::INNER_LIMIT_FACTOR
        # The two locator sides for the STORED two-term snippet (P40-w): the near
        # term, and the anchor as the reader spelled it — its pristine query for a
        # text anchor, its attested folded surface forms for a lemma anchor.
        anchor_terms = lemma ? anchor : [query]
        page = if lemma
                 lemma_page(match, filters, limit: limit, inner_limit: inner_limit)
               else
                 # the completed walk (CatalogJoin#walked_page): a ranked
                 # window the filters thin is read on until the page fills
                 # or the matches run out, and a short page says which
                 walked_page(limit: limit, window: inner_limit, filtered: catalog_filtered?(filters),
                             read: ->(size) { fts_hits(match, inner_limit: size, ranked: true) },
                             keep: ->(hits) { assemble(hits, filters, limit: hits.size, inner_limit: Float::INFINITY) })
               end
        announce_expansion_clip
        page.map { |row| build_result(row, anchor_terms: anchor_terms, near_terms: [near]) }
      end

      private

      # query_forms minus the empty generic (a query of only marks folds away) —
      # the same guard Search uses, applied to a proximity term.
      def folded_variants(term)
        variants = Nabu::Normalize.query_forms(term.to_s)
        variants.first.strip.empty? ? [] : variants
      end

      # The lemma's attested distinct FOLDED surface forms, via the
      # passage_lemmas index. surface_forms is the pristine ", "-joined list per
      # passage; each form folds by ITS passage language (search_form), matching
      # how the FTS index folded it. Capped (see MAX_LEMMA_FORMS).
      #
      # BOTH TIERS, deliberately (P26-4, the P26-0 journaled decision): the
      # lemma here is a RETRIEVAL EXPANSION — the hits are real text matched
      # by the FTS NEAR, judged by the reader from their snippets, and no
      # per-hit annotation claim is rendered that a tier label could attach
      # to. Scoping to gold would gut the surface for Greek literature
      # (Diorisis is the only lemma layer most of it has); mirroring search
      # --lemma's inclusive stance, silver-attested inflections expand the
      # anchor too (test-pinned). The precision cost — a silver row can hang
      # a form on the wrong lemma — is bounded by the visible snippet.
      #
      # The precompiled path (Store::LemmaForms): the lemma's folded forms
      # are one primary-key range of the surface-form table, most-attested
      # first — the clip, when it bites, keeps the commonest forms. A
      # fulltext file without the table takes the live read below (every
      # row of the lemma), exactly as before. A table flagged stale is
      # still read: the live read of a common lemma is seconds, and a form
      # added since the flag is the most it can miss — the answer says the
      # table lags (STALE_FORMS_NOTE) instead of scanning.
      def lemma_surface_forms(lemma)
        variants = Nabu::LemmaKeys.query_variants(lemma)
        return [] if variants.first.strip.empty?

        distinct = if Store::LemmaForms.available?(@fulltext)
                     @forms_stale = !Store::LemmaForms.usable?(@fulltext)
                     Store::LemmaForms.forms(@fulltext, variants).reject(&:empty?)
                   else
                     live_surface_forms(variants)
                   end
        @expansion_clipped = distinct.size > MAX_LEMMA_FORMS
        distinct.first(MAX_LEMMA_FORMS)
      end

      # The pre-table read: every lemma row's surface_forms, folded per row.
      def live_surface_forms(variants)
        rows = @fulltext[Store::Indexer::LEMMA_TABLE]
               .where(lemma_folded: variants)
               .select(:surface_forms, :language)
               .distinct
               .all
        forms = rows.flat_map do |row|
          language = row.fetch(:language)
          row.fetch(:surface_forms).split(", ").map { |form| Nabu::Normalize.search_form(form, language: language) }
        end
        forms.reject(&:empty?).uniq
      end

      # L5 (P35-6): a clipped lemma expansion must never pose as the whole
      # paradigm — the clip rides the same announcement channel the
      # inner-window hint uses (CLI 'note:' line, MCP note field).
      def announce_expansion_clip
        @incomplete_hint = [@incomplete_hint, STALE_FORMS_NOTE].compact.join("; ") if @forms_stale
        return unless @expansion_clipped

        clip = "lemma expansion clipped at #{MAX_LEMMA_FORMS} surface forms — " \
               "rare inflections may be missed"
        @incomplete_hint = [@incomplete_hint, clip].compact.join("; ")
      end

      # OR of NEAR clauses over the cartesian product of the two sides' folded
      # variants (class note). Each side is phrase-quoted (folded forms can be
      # multi-token — the cuneiform fold — so a phrase, not a bare token) with
      # any embedded quote doubled per FTS5 phrase syntax.
      def near_match(anchor_variants, near_variants, window)
        anchor_variants.product(near_variants).map do |a, b|
          %(NEAR(#{phrase(a)} #{phrase(b)}, #{window}))
        end.join(" OR ")
      end

      def phrase(text)
        %("#{text.gsub('"', '""')}")
      end

      # The FTS MATCH — identical machinery to Search#fts_hits (same bm25
      # fragment, same bound-parameter discipline: the built match is the one
      # raw-SQL fragment, carrying no user text except folded variants). Only
      # passage_ids are pulled; the snippet is rebuilt from STORED text
      # (StoredSnippet, P40-w), never from the folded index column.
      #
      # +ranked+ false (the lemma anchor) serves the matches in corpus order
      # instead — the FTS rowid, which IS the passage id on the contentless
      # index (load order on a legacy one): the order FTS5 yields matches in,
      # so the read stops at the window. A lemma anchor is an exact-lemma
      # retrieval like `search --lemma`, which has no relevance rank either;
      # and bm25 over its expansion (an OR of one NEAR clause per attested
      # form, each scored over its whole doclist) cost 15 s of the 19 s of
      # `--lemma λόγος --near θεός` live (177 forms; 2026-12-21).
      def fts_hits(match, inner_limit:, ranked: true, after: nil)
        segments = tier_segments
        return segment_hits(match, inner_limit: inner_limit, ranked: ranked, after: after) unless segments

        return segment_hits(match, inner_limit: inner_limit, ranked: true, within: segments) if ranked

        hits = []
        segments.each do |low, high|
          break if hits.size >= inner_limit
          next if after && high && high <= after

          hits.concat(segment_hits(match, inner_limit: inner_limit - hits.size, ranked: false, after: after,
                                          low: low, high: high))
        end
        hits
      end

      # One MATCH read bounded to rowids low..high (nil = open), above
      # +after+ — or, with +within+ ([[low, high]]), kept to those ranges
      # by one OR of rowid ranges (the ranked read: one statement).
      def segment_hits(match, inner_limit:, ranked:, after: nil, low: nil, high: nil, within: nil)
        dataset = @fulltext[Store::Indexer::TABLE]
                  .where(Sequel.lit("passages_fts MATCH ?", match))
        floor = [after, low && (low - 1)].compact.max
        dataset = dataset.where(Sequel.lit("rowid > ?", floor)) if floor
        dataset = dataset.where(Sequel.lit("rowid <= ?", high)) if high
        dataset = dataset.where(rowid_ranges(within)) if within
        columns = [Store::Indexer.fts_passage_id_expression(@fulltext), Sequel.lit("rowid").as(:fts_rowid)]
        dataset.select(*columns)
               .order(Sequel.lit(ranked ? Search::RANK_SQL : "rowid"))
               .limit(inner_limit)
               .all
      end

      # rowid inside one of +segments+ ([[low, high]], high nil = open).
      def rowid_ranges(segments)
        Sequel.|(*segments.map do |low, high|
          high ? Sequel.lit("rowid BETWEEN ? AND ?", low, high) : Sequel.lit("rowid >= ?", low)
        end)
      end

      # The tier's rowid stretches, [[low, high]] (the live tail's high
      # nil) — nil when the scope narrows nothing or cannot be bounded.
      def tier_segments
        scope = @tier_scope
        return nil unless scope&.narrowing? && scope.segments && Store::Indexer.fts_contentless?(@fulltext)

        scope.segments.map { |low, high, _live| [low, high] }
      end

      # The tier's catalogue filter — on every row (a no-op on the
      # stretches, the filter on the live tail) when the scope is bounded;
      # none when it cannot be, #tier_note saying so.
      def tier_filters
        scope = @tier_scope
        return {} unless scope&.narrowing?
        return scope.filters if tier_segments || (scope.segments.nil? && scope.unbounded.nil?)

        @tier_note = scope.unbounded_note ||
                     scope.with(unbounded: "the search index does not key its rows by passage").unbounded_note
        {}
      end

      # Reassemble in FTS rank order after the catalog join drops filtered rows,
      # then trim to the page — the Search#run tail verbatim (including the
      # exhausted-inner-window completeness note). Returns catalog rows.
      def assemble(hits, filters, limit:, inner_limit:)
        return [] if hits.empty?

        ordered_ids = hits.map { |row| row.fetch(:passage_id) }
        rows = catalog_rows(ordered_ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
        page = ordered_ids.filter_map { |id| rows[id] }.first(limit)
        note_page_completeness(window_exhausted: hits.size >= inner_limit, filters_active: catalog_filtered?(filters),
                               page_size: page.size, limit: limit)
        page
      end

      # A lemma anchor's page: its first window in corpus order, walked on
      # (#walked_assembly) when the filters thinned it; a short filtered
      # page that read every match says so (CatalogJoin::WALK_COMPLETE_NOTE).
      def lemma_page(match, filters, limit:, inner_limit:)
        hits = fts_hits(match, inner_limit: inner_limit, ranked: false)
        page = assemble(hits, filters, limit: limit, inner_limit: inner_limit)
        filtered = catalog_filtered?(filters)
        thinned = page.size < limit && hits.size >= inner_limit && filtered
        page = walked_assembly(match, filters, limit: limit) if thinned
        @incomplete_hint ||= WALK_COMPLETE_NOTE if page.size < limit && filtered
        page
      end

      # Any catalog-side filter active (lang included: it is checked on the
      # passage row here).
      def catalog_filtered?(filters)
        filters.any? { |key, value| !%i[sources exclude_sources only_sources].include?(key) && value } ||
          Array(filters[:sources]).any?
      end

      # The filtered walk of a lemma anchor: its NEAR matches in corpus
      # (rowid) order, WALK_PAGE at a time, through the catalog filters
      # until the page fills, the matches end, or WALK_CEILING matches were
      # read — a cut walk says so.
      def walked_assembly(match, filters, limit:)
        @incomplete_hint = nil
        page = []
        after = nil
        read = 0
        loop do
          hits = fts_hits(match, inner_limit: @walk_page, ranked: false, after: after)
          break if hits.empty?

          ids = hits.map { |row| row.fetch(:passage_id) }
          rows = catalog_rows(ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          page.concat(ids.filter_map { |id| rows[id] }.first(limit - page.size))
          read += ids.size
          after = hits.last.fetch(:fts_rowid)
          break if page.size >= limit || hits.size < @walk_page
          next unless read >= @walk_ceiling

          @incomplete_hint = "the filtered walk read the first #{read} matches in corpus order and stopped — " \
                             "later matches were not checked; narrow the filters or the terms"
          break
        end
        page
      end

      # Both matched terms bracketed in a window of the STORED text (P40-w): the
      # two-term contract carried off the folded FTS snippet onto the pristine
      # glyphs. StoredSnippet locates each side by folding it the way the passage
      # was folded, then maps the span back — so an unaccented query still marks
      # the polytonic spelling, and CJK/kana show the stored glyphs.
      def build_result(row, anchor_terms:, near_terms:)
        Search::Result.new(
          urn: row.fetch(:urn),
          language: row.fetch(:language),
          text: row.fetch(:text),
          snippet: Nabu::Query::StoredSnippet.build_proximity(
            text: row.fetch(:text), language: row.fetch(:language),
            anchor_terms: anchor_terms, near_terms: near_terms
          ),
          document_title: row.fetch(:document_title),
          license_class: row.fetch(:license_class)
        )
      end
    end
  end
end
