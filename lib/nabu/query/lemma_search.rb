# frozen_string_literal: true

require_relative "../store/fold_version"

require "json"

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "../store/indexer"
require_relative "book_order"
require_relative "catalog_join"
require_relative "document_filters"
require_relative "lemma_documents"
require_relative "lemma_key_scope"
require_relative "license_mix"
require_relative "lemma_layers"
require_relative "define"
require_relative "morph_facets"
require_relative "token_glosses"
require_relative "token_gloss_crosswalk"
require_relative "language_aliases"

module Nabu
  module Query
    # Lemma search (P7-5): exact-lemma lookup over the gold-treebank lemma
    # index (Store::Indexer::LEMMA_TABLE in fulltext.sqlite3), then the shared
    # catalog join for the pristine text, language, and license filtering.
    # `bin/nabu search --lemma λέγω` finds every inflected attestation —
    # λέγουσι, εἶπας, εἰπεῖν — because the match is on the annotation's
    # dictionary form, not the surface text.
    #
    # == Folding: the same both-sides contract as full-text search
    #
    # The index carries lemma_folded = Normalize.search_form(lemma, language)
    # — a lemma is a dictionary form in its passage's language, so it folds
    # exactly like text (grc final-sigma λόγος → λογοσ, lat v→u/j→i). The
    # query carries NO language, so it matches the Normalize.query_forms
    # UNION, the P6-4 argument verbatim: the variant set always contains
    # extra_L(generic(query)), so a lemma spelled the way the treebank spells
    # it folds, on that variant, exactly the way the index folded it; and the
    # variants are a plain IN-list, so the generic variant still matches
    # languages with no extra rule.
    #
    # == Ranking
    #
    # There is none: an exact-lemma hit has no bm25-style relevance. Hits come
    # back by TIER — verified (gold) annotation, then automatic (silver), then
    # cross-language equivalence — and in PASSAGE order within a tier (catalog
    # passage id — load order, which keeps a loaded document's passages
    # together) — deterministic, and answerable from the lemma table alone,
    # which stores no urn (Store::Indexer class note).
    # A retired v1 table (which still stores the urn) refuses with the
    # rebuild hint (Store::Indexer.require_v2_lemmas!).
    class LemmaSearch
      include CatalogJoin
      include CatalogJoin::IdListProbes
      include DocumentFilters

      # One hit. `lemma` is the index's raw upstream spelling (the dictionary
      # form as the treebank wrote it); `surface_forms` the distinct pristine
      # inflected forms attesting it in this passage (", "-joined); `text` the
      # pristine passage text for display; `gloss` (P11-4) the short dictionary
      # shelf gloss for the lemma in this passage's language, nil when no
      # dictionary of that language holds it — honest absence; `morph` (P13-6)
      # the decoded morphology evidence of the matching token(s) when a
      # `--morph` filter narrowed the hit, nil otherwise — so every morph hit
      # SHOWS why it matched; `tier` (P26-0) the hit's lemma tier ("gold" |
      # "silver") — renderers label silver hits so an automatic lemmatization
      # is never mistakable for a verified one; `token_gloss` the upstream
      # token-level gloss(es) of the attesting token(s) ("; "-joined) for a
      # source carrying a registered gloss layer (TokenGlosses), nil otherwise
      # — upstream's own word meaning in context, beside the dictionary gloss;
      # `date` the hit's document date (LemmaDocuments::DocumentDate) on a
      # date-ordered page (`sort: :date`), nil otherwise.
      # `license_class` is the lemma ROW's class (a layer's lemma is the
      # stricter of its layer's and its passage's); `passage_license_class`
      # the passage's own class, set only where the two differ, so a
      # renderer names the passage's class beside the row's.
      Result = Data.define(:urn, :language, :lemma, :surface_forms, :text,
                           :document_title, :license_class, :gloss, :morph, :tier, :token_gloss, :date,
                           :passage_license_class) do
        def initialize(gloss: nil, morph: nil, tier: Store::Indexer::GOLD_TIER, token_gloss: nil, date: nil,
                       passage_license_class: nil, **rest)
          super
        end
      end

      # The orders #run serves: the default (tier, then passage order) and
      # the date order (LemmaDocuments class note).
      SORTS = %i[date].freeze

      # Documents read per step of the date-ordered walk.
      # const: engine knob — one covering-index read of these documents' passage ids
      DATE_SLICE = 200

      # Pull more index hits than the caller's limit so that catalog-side
      # filtering (language/license/withdrawn) can drop rows and still fill
      # the page (same factor as Search). Exhaustion is ANNOUNCED (P35-6)
      # via incomplete_hint, as in Search.
      # P96 audit re-stamp (mechanisms verified scale-safe at 106.9M).
      # census: 106877441, 2026-09-04, live passages (P57 full rebuild; 3.76M at tuning,
      # re-affirmed at 24.4M and 68.4M — exhaustion stays ANNOUNCED, class note)
      INNER_LIMIT_FACTOR = 10

      # The filtered walk (search must never answer a false "no matches"):
      # when catalog-side filters (source, axis, license, loans) thin the
      # window of a common lemma below the page, the lemma's attestations
      # are walked in passage order through the same filters until the page
      # fills or the list ends. The walk reads at most +walk_ceiling+
      # attestation ids (one indexed read of the lemma's rows) — a cut walk
      # says so and names --scan, which passes no ceiling.
      # const: engine knob — the id read is the lemma's postings-index
      # ranges; the catalog probes stop as soon as the page fills
      WALK_CEILING = 200_000
      # const: passage ids per catalog probe (well under SQLite's bound-variable limit)
      WALK_SLICE = 5_000

      # The hit page's tier order (#hit_order): verified, automatic,
      # cross-language equivalence; an unknown tier after all three.
      TIER_RANK = { Store::Indexer::GOLD_TIER => 0, "silver" => 1, Store::Indexer::EQUIVALENCE_TIER => 2 }.freeze

      # The token pass's read grain (#morph_results): candidate passages
      # whose stored annotations are read and decoded per catalog probe,
      # in hit order, until the page fills. Sized so a page of a common
      # lemma costs one probe of a few MB of annotations (measured live
      # 2026-12-21: λέγω's first 500 grc candidates carry ~1.4 MB), while a
      # selective facet still walks on in few round trips.
      # const: engine knob — the read grain of the token pass, not a census
      TOKEN_SLICE = 500

      # +token_slice+ overrides TOKEN_SLICE (tests pin the early stop with
      # a small slice). +lects+ is the `lect:` filter's resolution seam and
      # +places+ the `place:` name-resolution seam — Search's contract
      # (Search#initialize), so a lemma filter reads them exactly as text
      # search does. +book_order+ (a BookOrder, or nil) orders the scan
      # (#book_ordered_page): an edition minted one document per book is
      # walked in the verse hub's book order, not its sigla's.
      # The index tier this lane reads (Query::TierScope::Scope, bounded by
      # TierScope.bounded; nil = the whole library). Every read of the
      # lemma postings carries the tier's passage-id stretches (the screen
      # #arm_layer_screen arms), and the catalogue judges the passages
      # filed since the tier table was built by the tier's source filter.
      # Unbounded (no usable table), the lane reads the whole library and
      # #tier_note says so. (Not the gold/silver tier of a lemma row.)
      attr_accessor :tier_scope

      # nil, or the line the last read leaves when its index tier could
      # not be bounded.
      attr_reader :tier_note

      def initialize(catalog:, fulltext:, token_slice: TOKEN_SLICE, lects: :auto, places: nil, book_order: nil)
        @catalog = catalog
        @fulltext = fulltext
        @token_slice = token_slice
        @lects = lects
        @places = places
        @book_order = book_order
        @layers = LemmaLayers.new(catalog: catalog, fulltext: fulltext)
      end

      # After a date-ordered run: how many attesting passages sit in
      # documents the timeline does not date (they sort after every dated
      # one, counted under the same filters — never dropped silently).
      attr_reader :undated_count

      # Search +lemma+ and return up to +limit+ Result values in passage order.
      # +lang+ / +license+ filter catalog-side exactly as in Search. +urn+
      # restricts the match to one passage — the ranking-independent golden
      # replay probe (health), not a pagination knob. +morph+ (P13-6), when
      # present, is a `case=dat,number=pl` facet string that further restricts
      # each hit to passages attesting the lemma with a token bearing that
      # morphology (see #run_with_morph); it REQUIRES the lemma anchor — bare
      # morph search is deliberately out of scope (it would scan every
      # annotated passage, not a lemma-narrowed handful). +gold_only+ (P26-0)
      # drops the silver (automatic-lemmatization) rows at the index — the
      # pre-tier gold-treebanks-only scope; on a pre-tier index it is a no-op
      # (every row IS gold there). +loans+ (P34-2) narrows to passages whose
      # stored annotations carry that loan-origin code — the loans corpus is
      # gold-lemmatized (cop, P17-1), so unlike the document facets this
      # filter deliberately composes with the lemma anchor. +gloss+, when
      # present, keeps only attestations whose upstream token gloss contains
      # that word (TokenGlosses — whole-word, case-insensitive); it rides the
      # same lemma-anchored token pass as +morph+ and composes with it.
      # +exclude+ (licence classes held out — the assistant's default view)
      # screens the layer rows of those classes out at the index, so a
      # passage is shown by a row it may show; the caller still drops the
      # hits whose class is held out. +walk_ceiling+ bounds the filtered
      # walk (WALK_CEILING note); nil walks every attestation (`search --lemma … --scan`); scoped to a
      # source the verse hub orders by book, that walk reads its books in
      # the hub's order (#book_ordered_page).
      #
      # The document filters compose with the lemma exactly as with text
      # search (CatalogJoin#visible_passages, one semantics): +from+/+to+
      # (signed historical years), +place+ (a name, ref or LIKE pattern,
      # resolved like Search's), +facets+ ({name => pattern}; "kind" is the
      # kind family), +lect+, +script+, +within+ ([lat, lon, km]) and
      # +date_basis+. Under any of them the candidates are read
      # document-first (LemmaDocuments class note) and the page is filled
      # from them in hit order. +sort+ :date serves the page oldest first
      # instead, each hit carrying its document's date (#dated_page).
      def run(lemma, lang: nil, license: nil, limit: 20, urn: nil, morph: nil, source: nil,
              sources: nil, gold_only: false, loans: nil, gloss: nil, walk_ceiling: WALK_CEILING,
              from: nil, to: nil, place: nil, facets: nil, lect: nil, script: nil, within: nil,
              date_basis: nil, sort: nil, exclude: [])
        reset_run
        lang, lect = stage_language(lang, lect)
        raise Nabu::Error, "sort: the lemma order is #{SORTS.join(' or ')} — got #{sort.inspect}" if
          sort && !SORTS.include?(sort)

        variants = Nabu::LemmaKeys.query_variants(lemma)
        @key_screen = key_screen(lemma)
        return [] if variants.first.strip.empty? # generic form first; extras never add characters

        filters = resolved_filters(lang: lang, license: license, source: source, sources: sources, loans: loans,
                                   from: from, to: to, place: place, facets: facets, lect: lect, script: script,
                                   within: within, date_basis: date_basis)
        arm_layer_screen(filters, variants, gold_only: gold_only, exclude: exclude)
        token_filter = token_filter(morph, gloss)
        if sort == :date
          return dated_page(variants, filters, limit: limit, gold_only: gold_only, token_filter: token_filter,
                                               ceiling: walk_ceiling)
        end

        if token_filter
          # The token path pulls the WHOLE candidate set (no inner window —
          # see #run_with_morph), so its pages are always complete.
          return run_with_morph(variants, token_filter, filters: filters, limit: limit, urn: urn,
                                                        gold_only: gold_only)
        end
        if walk_ceiling.nil? && urn.nil? && (ordered = book_ordered_sources(filters))
          page, by_id = book_ordered_page(variants, filters, ordered, limit: limit, gold_only: gold_only)
          results = page.map { |row| build_result(row, by_id.fetch(row.fetch(:passage_id))) }
          return attach_glosses(attach_token_glosses(results, page, variants.to_set))
        end
        if urn.nil? && (document_filters?(filters) || license_document_first?(variants, filters, gold_only))
          page, by_id = scoped_page(variants, filters, limit: limit, gold_only: gold_only, ceiling: walk_ceiling)
          results = page.map { |row| build_result(row, by_id.fetch(row.fetch(:passage_id))) }
          return attach_glosses(attach_token_glosses(results, page, variants.to_set))
        end

        inner_limit = limit * INNER_LIMIT_FACTOR
        hits = lemma_hits(variants, inner_limit: inner_limit, urn: urn, gold_only: gold_only,
                                    lang: lang)
        return [] if hits.empty?

        ordered_ids = hits.map { |row| row.fetch(:passage_id) }
        rows = catalog_rows(ordered_ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
        by_id = hits.to_h { |row| [row.fetch(:passage_id), row] }

        page = ordered_ids.filter_map { |id| rows[id] }.first(limit)
        window_exhausted = hits.size >= inner_limit
        if urn.nil? && window_exhausted && page.size < limit && catalog_filters?(filters)
          # Past the window a licence reads document-first (#scoped_page,
          # itself the walk where no rollup covers the lemma).
          reader = filters[:license] ? :scoped_page : :walked_page
          page, by_id = send(reader, variants, filters, limit: limit, gold_only: gold_only, ceiling: walk_ceiling)
        else
          note_page_completeness(
            window_exhausted: window_exhausted,
            filters_active: [lang, license, source, loans].compact.any? || Array(sources).any?,
            page_size: page.size, limit: limit
          )
        end
        results = page.map { |row| build_result(row, by_id.fetch(row.fetch(:passage_id))) }
        attach_glosses(attach_token_glosses(results, page, variants.to_set))
      end

      # The total of +lemma+'s attesting passages under the filters
      # (`search --lemma … --count`): every distinct attesting passage id
      # (one indexed read), counted through the catalog visibility and
      # filters in slices; with --morph/--gloss, the token pass's hit count.
      # Unbounded by design — the reader asked for the total.
      def count(lemma, lang: nil, license: nil, source: nil, sources: nil, gold_only: false, loans: nil,
                morph: nil, gloss: nil, from: nil, to: nil, place: nil, facets: nil, lect: nil, script: nil,
                within: nil, date_basis: nil, exclude: [])
        reset_run
        lang, lect = stage_language(lang, lect)
        variants = Nabu::LemmaKeys.query_variants(lemma)
        @key_screen = key_screen(lemma)
        return 0 if variants.first.strip.empty?

        filters = resolved_filters(lang: lang, license: license, source: source, sources: sources, loans: loans,
                                   from: from, to: to, place: place, facets: facets, lect: lect, script: script,
                                   within: within, date_basis: date_basis)
        arm_layer_screen(filters, variants, gold_only: gold_only, exclude: exclude)
        token_filter = token_filter(morph, gloss)
        if token_filter
          return morph_results(variants, token_filter, urn: nil, gold_only: gold_only, filters: filters)
                 .count { |hit| !exclude.include?(hit.license_class) }
        end

        ids = (scoped_ids(variants, filters, gold_only: gold_only) if document_filters?(filters) || license)
        ids ||= attesting_ids(variants, gold_only: gold_only, lang: lang, ceiling: nil)
        held_out = license ? 0 : exclude.sum { |klass| visible_count(ids, filters.merge(license: klass)) }
        visible_count(ids, filters) - held_out
      end

      # const: annotated passages a bare morphology walk reads before it
      # stops and says so (Gothic holds about 9,800; Ancient Greek's
      # treebanks several hundred thousand). nil walks every one.
      MORPH_SCAN_CEILING = 200_000

      # Morphology WITHOUT a lemma (`search --morph case=dat,number=pl --lang
      # got`): every passage of one language — or one source — holding a
      # token whose morphology satisfies +morph+, whatever its lemma. The
      # morphology is not indexed, so this walks the scope's passages in
      # passage order, TOKEN_SLICE at a time, decoding their stored
      # annotations with the same façade as the lemma-anchored pass (the
      # matching tokens' forms and evidence only), and stops once the page
      # is full — so the cost follows the page; a rare feature walks further.
      # The scope is required: a language or a source bounds the walk, and
      # +ceiling+ passages bound it again, announced through #incomplete_hint
      # when it cuts. +exclude+ drops held-out licence classes (the
      # assistant's default view).
      def morph_scan(morph, lang: nil, source: nil, license: nil, limit: 20, ceiling: MORPH_SCAN_CEILING,
                     exclude: [])
        reset_run
        filter, filters = morph_scan_setup(morph, lang: lang, source: source, license: license)
        morph_walk(filter, filters, lang: lang, source: source, limit: limit, ceiling: ceiling, exclude: exclude)
      end

      # The total for #morph_scan (`--count`): the whole scope walked, with
      # no ceiling — the reader asked for the number.
      def morph_scan_count(morph, lang: nil, source: nil, license: nil, exclude: [])
        reset_run
        filter, filters = morph_scan_setup(morph, lang: lang, source: source, license: license)
        morph_walk(filter, filters, lang: lang, source: source, limit: nil, ceiling: nil, exclude: exclude).size
      end

      # #count's total, priced before it is paid: nil when the count would
      # judge more than +ceiling+ candidate passages through the catalog
      # (the caller keeps its floor). With no catalog-side filter (--lang
      # rides the index) the total is the lemma's distinct attesting
      # passages read off the postings index alone — the index holds live
      # passages only, so that count is exact and touches no catalog row
      # (λέγω, 174,976 passages: 0.2 s on the live library, against 3.7 s
      # judged one by one). Under a document-grain filter or a licence the
      # candidates are read document-first (#scoped_ids — a licence is a
      # document's), else off the index; either way the catalog judges them
      # only when they number +ceiling+ or fewer. When every filter is
      # answered at document grain (#document_grain_only?) the rollup-tier
      # attestations in the documents that pass are the count as read —
      # the documents decided them, so none is judged (λέγω under
      # --license attribution: 155,584, exact, where it was a floor); only
      # the attestations of other tiers are, under the same ceiling.
      def bounded_count(lemma, ceiling:, lang: nil, license: nil, source: nil, sources: nil, loans: nil,
                        from: nil, to: nil, place: nil, facets: nil, lect: nil, script: nil, within: nil,
                        date_basis: nil)
        reset_run
        lang, lect = stage_language(lang, lect)
        variants = Nabu::LemmaKeys.query_variants(lemma)
        @key_screen = key_screen(lemma)
        return 0 if variants.first.strip.empty?

        filters = resolved_filters(lang: lang, license: license, source: source, sources: sources, loans: loans,
                                   from: from, to: to, place: place, facets: facets, lect: lect, script: script,
                                   within: within, date_basis: date_basis)
        arm_layer_screen(filters, variants, gold_only: false)
        documentary = document_filters?(filters)
        return index_count(variants, lang) unless documentary || catalog_filters?(filters)

        if (documentary || license) && document_grain_only?(filters)
          partition = scoped_partition(variants, filters, gold_only: false)
          if partition
            kept, others, = partition
            return nil if others.size > ceiling

            return kept.size + visible_count(others.to_a, filters)
          end
        end
        ids = (scoped_ids(variants, filters, gold_only: false) if documentary || license)
        ids ||= attesting_ids(variants, gold_only: false, lang: lang, ceiling: ceiling)
        return nil if ids.size > ceiling

        visible_count(ids, filters)
      end

      private

      # The lemma card's key scope (Query::LemmaKeyScope) as an index
      # condition: a key only a script's transcode produced — ཆོས → "chos",
      # ཆོས་ → "chos " — answers only in that transcode's languages, so a
      # lemma typed in Tibetan script never reaches a Latin "Chos". nil
      # when the lemma makes no such key (every key answers everywhere).
      def key_screen(lemma)
        scoped = LemmaKeyScope.keys(lemma).select { |_, scope| scope }
        return nil if scoped.empty?

        screens = scoped.group_by { |_, scope| scope }.map do |scope, pairs|
          Sequel.~(Sequel.&({ lemma_folded: pairs.map(&:first) }, Sequel.~(language: scope)))
        end
        screens.reduce { |left, right| Sequel.&(left, right) }
      end

      # The distinct passages attesting +variants+ (in +lang+'s stored
      # codes, the alias set #lemma_hits reads) — one read of the postings
      # index.
      def index_count(variants, lang)
        dataset = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants)
        dataset = dataset.where(language: Nabu::Query::LanguageAliases.variants(lang)) if lang
        dataset = dataset.where(@layer_screen) if @layer_screen
        dataset.select(:passage_id).distinct.count
      end

      # The licence screen of the lemma layers (LemmaLayers): under a
      # licence filter, the layer rows stricter than the class asked never
      # become candidates — every index read below carries it. nil (no
      # layers, or no licence) screens nothing. And the lifted view
      # (LemmaLayers#lift): the passages of a less restricted class that a
      # layer of the asked class lemmatizes with this lemma are hits of that
      # class — their ids, and the classes the catalog admits them under,
      # ride every catalog judgment (#catalog_rows, #visible_count).
      #
      # The key screen (#key_screen) rides the same condition, so every
      # index read that carries the layer screen carries it too.
      def arm_layer_screen(filters, variants, gold_only:, exclude: [])
        layer = @layers.condition(license: filters[:license], exclude: Array(exclude))
        @layer_screen = [layer, @key_screen, index_tier_screen].compact.reduce { |left, right| Sequel.&(left, right) }
        layer_ids, lesser = @layers.lift(filters[:license])
        @lift = nil
        return unless layer_ids && layer_column?

        dataset = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants,
                                                               Store::LemmaLayers::COLUMN => layer_ids)
        dataset = dataset.where(@key_screen) if @key_screen
        dataset = dataset.where(tier: Store::Indexer::GOLD_TIER) if gold_only && tier_column?
        ids = dataset.distinct.select_map(:passage_id).to_set
        @lift = { license: filters[:license], lesser: lesser, ids: ids } unless ids.empty?
      end

      # The lifted passages among +ids+ (#arm_layer_screen), [] when the
      # run lifts none or +filters+ is not the licence view it armed.
      def lifted(ids, filters)
        return [] unless @lift && filters[:license] == @lift[:license]

        ids.select { |id| @lift[:ids].include?(id) }
      end

      # The visible lifted passages among +ids+, under their own classes.
      def lifted_count(ids, filters)
        extra = lifted(ids, filters)
        return 0 if extra.empty?

        visible_passages(**filters, license: @lift[:lesser]).where(Sequel[:passages][:id] => extra).count
      end

      # CatalogJoin#catalog_rows plus the lifted passages admitted under
      # their own, less restricted class.
      def catalog_rows(passage_ids, **filters)
        rows = super
        extra = lifted(passage_ids, filters)
        extra.empty? ? rows : rows + super(extra, **filters, license: @lift[:lesser])
      end

      # Whether the lemma table carries the layer column (a file built
      # before it lacks it until the next full rebuild).
      def layer_column?
        return @layer_column unless @layer_column.nil?

        @layer_column = Store::LemmaLayers.column?(@fulltext)
      end

      # Every per-run note starts nil.
      def reset_run
        @incomplete_hint = nil
        @place_note = nil
        @undated_count = nil
        @crosswalk = nil # per-run lexeme memo — never stale across a rebuild
        @layer_screen = nil
        @lift = nil
        @tier_note = nil
      end

      # DocumentFilters#resolved_filters plus the index tier's source
      # filter (#tier_scope note).
      def resolved_filters(**)
        super.merge(index_tier_filters, @tier_scope&.quality_filters || {})
      end

      # The bounded index tier's segments, or nil (the scope narrows
      # nothing, or cannot be bounded).
      def index_tier_segments
        scope = @tier_scope
        scope&.narrowing? ? scope.segments : nil
      end

      # The catalogue half of the index tier: its source filter while the
      # scope is bounded (a no-op on the stretches, the filter on the
      # live tail); none when it cannot be, #tier_note saying so.
      def index_tier_filters
        scope = @tier_scope
        return {} unless scope&.narrowing?
        return scope.filters if index_tier_segments || scope.unbounded.nil?

        @tier_note = scope.unbounded_note
        {}
      end

      # The index half: the postings' passage ids inside the tier's
      # stretches or past the build (the live tail), nil when unbounded.
      def index_tier_screen
        segments = index_tier_segments or return nil
        Sequel.|(*segments.map do |low, high, _live|
          high ? Sequel[:passage_id] =~ (low..high) : Sequel[:passage_id] >= low
        end)
      end

      # The token-pass filter for +morph+ / +gloss+, or nil when neither is given.
      def token_filter(morph, gloss)
        facets = morph.to_s.strip.empty? ? nil : MorphFacets.parse(morph)
        gloss_matcher = gloss.to_s.strip.empty? ? nil : TokenGlosses.matcher(gloss)
        TokenFilter.new(facets: facets, gloss: gloss_matcher) if facets || gloss_matcher
      end

      # The visible passages among +ids+ under +filters+, counted a slice
      # at a time.
      def visible_count(ids, filters)
        ids.each_slice(WALK_SLICE).sum do |slice|
          visible_passages(**filters).where(Sequel[:passages][:id] => slice).count + lifted_count(slice, filters)
        end
      end

      def documents_scope
        @documents_scope ||= LemmaDocuments.new(catalog: @catalog, fulltext: @fulltext)
      end

      # The lemma's attestation ids under the document filters, in hit
      # order, read document-first (LemmaDocuments class note) — or nil
      # when the rollup does not cover the lemma (the caller walks
      # passage by passage instead). Attestations of a tier the rollup does
      # not count (the equivalence tier) are kept as candidates: the full
      # catalog filter judges them.
      def scoped_ids(variants, filters, gold_only:)
        partition = scoped_partition(variants, filters, gold_only: gold_only) or return nil
        kept, others, postings = partition
        postings.filter_map do |row|
          id = row.fetch(:passage_id)
          id if kept.key?(id) || others.include?(id)
        end.uniq
      end

      # #scoped_ids in two parts, or nil: [the rollup-tier attestations in
      # documents passing the document filters ({id => document id}), the
      # attestations of other tiers (a Set — not judged yet), the postings
      # read].
      def scoped_partition(variants, filters, gold_only:)
        return nil unless tier_column?

        languages = filters[:lang] && Nabu::Query::LanguageAliases.variants(filters[:lang])
        sources = documents_scope.sources(variants, languages: languages, gold_only: gold_only)
        return nil unless sources

        postings = ordered_postings(variants, columns: %i[passage_id tier], limit: nil, gold_only: gold_only,
                                              languages: languages, distinct: true)
        counted, others = postings.partition { |row| LemmaDocuments::ROLLUP_TIERS.include?(row[:tier]) }
        kept = documents_scope.passages_in(documents_scope.documents(sources, filters),
                                           counted.to_set { |row| row[:passage_id] })
        others = others.to_set { |row| row[:passage_id] }
        # The lifted passages sit in documents of another class: the
        # catalog judges them (#catalog_rows, #visible_count).
        others |= @lift[:ids].reject { |id| kept.key?(id) } if @lift
        [kept, others, postings]
      end

      # Whether every conjunct of +filters+ is answered at document grain
      # or index-side (CatalogJoin#visible_documents' set, the language on
      # the postings): no loans, no (language, source) lect pairs, no facet
      # carried at passage grain. Then a rollup-tier attestation in a
      # document that passes needs no catalog judging.
      def document_grain_only?(filters)
        return false if filters[:loans] || filters[:lect_pairs]

        (filters[:facets] || {}).keys.all? { |facet| facet == "kind" || !passage_facet_name?(facet) }
      end

      # The page under document filters: the scoped candidates through the
      # full catalog filter, in hit order, until +limit+ survive. Without a
      # covering rollup, the passage-by-passage walk (#walked_page).
      def scoped_page(variants, filters, limit:, gold_only:, ceiling:)
        ids = scoped_ids(variants, filters, gold_only: gold_only)
        return walked_page(variants, filters, limit: limit, gold_only: gold_only, ceiling: ceiling) if ids.nil?

        page = fill_page(ids, filters, limit)
        [page, page_hits(variants, page.map { |row| row.fetch(:passage_id) }, gold_only: gold_only)]
      end

      # The catalog rows of +ids+ passing +filters+, in the order of +ids+,
      # probed a slice at a time until +limit+ survive. The first probe is
      # page-sized and each next one doubles, up to WALK_SLICE: candidates
      # the document filters already narrowed mostly survive, so a page
      # costs about its own passages' reads (each a primary-key read of a
      # passage row — the expensive read, LemmaDocuments class note).
      def fill_page(ids, filters, limit)
        page = []
        offset = 0
        size = [limit * 2, 50].max
        while page.size < limit && offset < ids.size
          slice = ids[offset, size]
          rows = catalog_rows(slice, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          page.concat(slice.filter_map { |id| rows[id] }.first(limit - page.size))
          offset += slice.size
          size = [size * 2, WALK_SLICE].min
        end
        page
      end

      # The date-ordered page (`sort: :date`, LemmaDocuments class note):
      # the documents holding the lemma that pass the document filters, in
      # date order, are read a DATE_SLICE at a time for their attesting
      # passages (oldest document first, passage order within one), each
      # slice's candidates through the full catalog filter (or the token
      # pass) until +limit+ hits stand. Every hit carries its document's
      # date. The attesting passages of undated documents are counted
      # under the filters into #undated_count — they sort last.
      def dated_page(variants, filters, limit:, gold_only:, token_filter:, ceiling:)
        early = early_dated_page(variants, filters, limit: limit, gold_only: gold_only, token_filter: token_filter)
        return early if early

        languages = filters[:lang] && Nabu::Query::LanguageAliases.variants(filters[:lang])
        tiers = posting_tiers(variants, gold_only: gold_only, languages: languages)
        documents = dated_documents(variants, tiers, filters, languages: languages, gold_only: gold_only,
                                                              ceiling: ceiling)
        floors = documents_scope.century_floors(documents)
        wanted = tiers.keys.to_set
        undated = documents.reject { |id| floors.key?(id) }
        @undated_count = count_undated(documents_scope.passages_in(undated, wanted), tiers, filters)

        hits = []
        documents_scope.date_slices(documents, size: DATE_SLICE, floors: floors).each do |chunk|
          break if hits.size >= limit

          dates = chunk.to_h { |date| [date.document_id, date] }
          position = chunk.each_with_index.to_h { |date, index| [date.document_id, index] }
          found = documents_scope.passages_in(dates.keys, wanted)
          ids = found.keys.sort_by { |id| [position.fetch(found[id]), id] }
          dated_hits(variants, ids, filters, limit: limit - hits.size, tiers: tiers,
                                             token_filter: token_filter, gold_only: gold_only).each do |id, hit|
            hits << hit.with(date: dates.fetch(found.fetch(id)))
          end
        end
        attach_glosses(hits)
      end

      # The documents a date-ordered run walks: those of the rollup's
      # sources passing the document filters, plus those of attestations
      # outside the rollup's tiers (a primary-key read each). Without a
      # covering rollup every attestation is mapped that way, at most
      # +ceiling+ of them (a cut is announced).
      def dated_documents(variants, tiers, filters, languages:, gold_only:, ceiling:)
        @decided_documents = nil
        sources = (documents_scope.sources(variants, languages: languages, gold_only: gold_only) if tier_column?)
        if sources
          others = tiers.reject { |_, tier| LemmaDocuments::ROLLUP_TIERS.include?(tier) }.keys
          decided = documents_scope.documents(sources, filters)
          note_decided_documents(decided, sources, filters)
          return decided | documents_scope.documents_of(others, filters) | lifted_documents(filters)
        end

        ids = tiers.keys
        if ceiling && ids.size > ceiling
          ids = ids.first(ceiling)
          @incomplete_hint = "the date order read the documents of the first #{ceiling} attestations in " \
                             "passage order and stopped — later attestations were not dated"
        end
        documents_scope.documents_of(ids, filters) | lifted_documents(filters)
      end

      # { passage id => tier } for every attestation of +variants+, in
      # #ordered_postings' order (tier rank, then passage), a passage under
      # its best tier. On the postings index each tier's ids come back as
      # one comma-joined string (no row hash per posting): καί's 850,000
      # postings took 0.8 s as rows, 0.25 s so (2026-12-28).
      def posting_tiers(variants, gold_only:, languages:)
        unless postings_index?
          columns = tier_column? ? %i[passage_id tier] : %i[passage_id]
          rows = ordered_postings(variants, columns: columns, limit: nil, gold_only: gold_only,
                                            languages: languages, distinct: true)
          return rows.each_with_object({}) do |row, tiers|
            tiers[row.fetch(:passage_id)] ||= row[:tier] || Store::Indexer::GOLD_TIER
          end
        end

        tiers = {}
        (gold_only ? [Store::Indexer::GOLD_TIER] : TIER_RANK.keys).each do |tier|
          tier_ids(variants, tier, languages).each { |id| tiers[id] ||= tier }
        end
        return tiers if gold_only

        others = variants.flat_map do |variant|
          other_tier_ranges.flat_map do |range|
            postings_base([variant], languages, nil).where(range).distinct.select_map(%i[passage_id tier])
          end
        end
        others.sort.each { |id, tier| tiers[id] ||= tier }
        tiers
      end

      # The tiers outside TIER_RANK as ranges of the postings index's
      # second column, one condition each — below the first ranked tier,
      # between two, above the last. A `NOT IN` walked every posting of the
      # lemma (`sum`'s 977,000 in Latin: 0.08 s, to find none); a range is
      # one index seek. NULL is in none of them, as in no `NOT IN`.
      def other_tier_ranges
        known = TIER_RANK.keys.sort
        tier = Sequel[:tier]
        [tier < known.first, *known.each_cons(2).map { |low, high| (tier > low) & (tier < high) }, tier > known.last]
      end

      # One tier's distinct attesting passage ids across +variants+, in
      # passage order.
      def tier_ids(variants, tier, languages)
        variants.flat_map do |variant|
          ids = postings_base([variant], languages, nil).where(tier: tier).distinct.select(:passage_id)
          @fulltext.from(ids).get(Sequel.function(:group_concat, :passage_id)).to_s.split(",").map!(&:to_i)
        end.sort!.uniq
      end

      # The documents whose rollup-tier attestations the date order's
      # undated count takes as read (#undated_count): every filter is
      # answered at document grain (#document_grain_only?) and the source
      # is none where the edition rules can hide a passage of a live
      # document (CatalogJoin#edition_copy_sources). nil when none is.
      def note_decided_documents(decided, sources, filters)
        return unless document_grain_only?(filters)

        copies = @catalog[:sources].where(slug: edition_copy_sources, id: sources).select_map(:id)
        @decided_documents = decided.to_set - documents_scope.documents(copies, filters)
      end

      # The visible attestations among +found+ ({ passage id => document
      # id }, the undated documents' attestations): a rollup-tier one in a
      # decided document (#note_decided_documents) is counted as read, as
      # the priced count counts it (#bounded_count); every other one is
      # judged through the catalog. (The undated passages of `sum`, 209,000,
      # judged one by one: 0.4 s warm, 2.4 s cold.)
      def count_undated(found, tiers, filters)
        decided = @decided_documents || Set.new
        judged = found.reject do |id, document|
          LemmaDocuments::ROLLUP_TIERS.include?(tiers[id]) && decided.include?(document)
        end
        found.size - judged.size + visible_count(judged.keys, filters)
      end

      # The documents of the lifted passages (#arm_layer_screen) under
      # their own classes — [] when the run lifts none.
      def lifted_documents(filters)
        extra = lifted(@lift ? @lift[:ids].to_a : [], filters)
        extra.empty? ? [] : documents_scope.documents_of(extra, filters.merge(license: @lift[:lesser]))
      end

      # One date slice's [passage id, hit] pairs, in the slice's order: the
      # token pass when a morph/gloss filter is active, the plain catalog
      # page otherwise.
      def dated_hits(variants, ids, filters, limit:, tiers:, token_filter:, gold_only:)
        return [] if ids.empty? || limit <= 0

        if token_filter
          variant_set = variants.to_set
          pairs = []
          ids.each_slice(@token_slice) do |slice|
            rows = annotated_catalog_rows(slice, **filters).to_h { |row| [row.fetch(:passage_id), row] }
            slice.each do |id|
              hit = (row = rows[id]) && morph_hit(row, variant_set, token_filter, tier: tiers[id])
              pairs << [id, hit] if hit
              return pairs if pairs.size >= limit
            end
          end
          return pairs
        end

        page = fill_page(ids, filters, limit)
        by_id = page_hits(variants, page.map { |row| row.fetch(:passage_id) }, gold_only: gold_only)
        page.map { |row| [row.fetch(:passage_id), build_result(row, by_id.fetch(row.fetch(:passage_id)))] }
      end

      # Whether a licence (with no document filter) reads the candidates
      # document-first (#scoped_page) instead of the window and the
      # passage-by-passage walk. The walk judged every attestation through
      # the catalog when few or none were of the class (λέγω under
      # --license open: 175,000 passage reads, 7 s cold, measured
      # 2026-12-23); document-first judges the documents of the sources
      # holding the lemma at document grain. Taken where the rollup covers
      # the lemma and the class holds at most half the passages of the
      # sources holding it (LicenseMix); where it holds more, the window
      # fills the page sooner (λέγω under attribution: 0.9 s by the
      # window, 1.3 s document-first).
      def license_document_first?(variants, filters, gold_only)
        license = filters[:license]
        return false unless license && tier_column?

        languages = filters[:lang] && Nabu::Query::LanguageAliases.variants(filters[:lang])
        ids = documents_scope.sources(variants, languages: languages, gold_only: gold_only) or return false
        return true if ids.empty?

        slugs = @catalog[:sources].where(id: ids).select_map(:slug)
        split = LicenseMix.new(catalog: @catalog).split(license, lang: filters[:lang], sources: slugs)
        split.nil? || split.class_passages * 2 <= split.passages
      end

      # The catalog-side filters that can thin a lemma window (lang rides
      # index-side in #lemma_hits and never does).
      def catalog_filters?(filters)
        [filters[:license], filters[:source], filters[:loans]].compact.any? || Array(filters[:sources]).any?
      end

      # The filtered walk (WALK_CEILING note): the lemma's distinct
      # attesting passage ids in passage order, probed through the catalog
      # filters a slice at a time until +limit+ survive, then the survivors'
      # own index rows (surface forms, tier) read back. Returns
      # [page rows, {passage_id => index row}]; a ceiling cut arms the hint.
      def walked_page(variants, filters, limit:, gold_only:, ceiling:)
        ids = attesting_ids(variants, gold_only: gold_only, lang: filters[:lang], ceiling: ceiling)
        cut = ceiling && ids.size > ceiling
        ids = ids.first(ceiling) if cut
        page = fill_page(ids, filters, limit)
        if cut && page.size < limit
          @incomplete_hint = "the filtered walk read the first #{ceiling} attestations in passage order and " \
                             "stopped — later attestations were not checked; --scan walks them all"
        end
        [page, page_hits(variants, page.map { |row| row.fetch(:passage_id) }, gold_only: gold_only)]
      end

      # The scan's scope among the sources the verse hub orders by book
      # (BookOrder) — the --source and axis slugs it names — or nil: no
      # book order, or a scan not scoped to such a source.
      def book_ordered_sources(filters)
        return nil if @book_order.nil? || @book_order.empty?

        scope = [filters[:source], *Array(filters[:sources])].compact.map(&:to_s)
        ordered = scope.select { |slug| @book_order.sources.include?(slug) }.uniq
        ordered.empty? ? nil : ordered
      end

      # The scan's page when it is scoped to a source ordered by book: every
      # attestation, tier first as always; within a tier, each such
      # source's attestations gather where its first one stood and are read
      # book by book in the hub's order (BookOrder#rank), passage order
      # within a book; a book the hub does not name follows the ranked
      # ones in passage order. Attestations in any other source keep hit
      # order. Then the page fills through the catalog filters as the walk
      # does (#fill_page). Returns [page rows, {passage_id => index row}].
      def book_ordered_page(variants, filters, slugs, limit:, gold_only:)
        columns = tier_column? ? %i[passage_id tier] : %i[passage_id]
        languages = Nabu::Languages.code_variants(filters[:lang]) if filters[:lang]
        postings = ordered_postings(variants, columns: columns, limit: nil, gold_only: gold_only,
                                              languages: languages, distinct: true)
                   .uniq { |row| row.fetch(:passage_id) }
        placed = book_placements(postings.map { |row| row.fetch(:passage_id) }, slugs)
        anchors = {}
        keyed = postings.each_with_index.map do |row, index|
          id = row.fetch(:passage_id)
          tier = TIER_RANK.fetch(row[:tier], TIER_RANK.size)
          source_id, rank = placed[id]
          key = if source_id
                  [tier, anchors[[source_id, tier]] ||= index, rank || Float::INFINITY, id]
                else
                  [tier, index, 0, id]
                end
          [key, id]
        end
        ids = keyed.sort_by(&:first).map(&:last)
        page = fill_page(ids, filters, limit)
        [page, page_hits(variants, page.map { |row| row.fetch(:passage_id) }, gold_only: gold_only)]
      end

      # {passage id => [source id, book rank or nil]} for the +ids+ that lie
      # in the sources +slugs+, read a slice at a time.
      def book_placements(ids, slugs)
        source_ids = @catalog[:sources].where(slug: slugs).select_map(:id)
        return {} if source_ids.empty?

        ids.each_slice(WALK_SLICE).with_object({}) do |slice, placed|
          @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                             .where(Sequel[:passages][:id] => slice, Sequel[:documents][:source_id] => source_ids)
                             .select(Sequel[:passages][:id], Sequel[:documents][:source_id], Sequel[:documents][:urn])
                             .each do |row|
            placed[row.fetch(:id)] = [row.fetch(:source_id), @book_order.rank(row.fetch(:urn))]
          end
        end
      end

      # Distinct attesting passage ids in hit order (#hit_order) — an
      # index-only read of the postings index (#ordered_postings; the
      # lang/tier conjuncts ride it), at most +ceiling+ + 1 of them (nil =
      # all). A passage's
      # rows share one tier (the tier is its source's), so the distinct
      # (id, tier) pairs are the distinct ids.
      def attesting_ids(variants, gold_only:, lang:, ceiling:)
        columns = tier_column? ? %i[passage_id tier] : %i[passage_id]
        languages = Nabu::Languages.code_variants(lang) if lang
        ordered_postings(variants, columns: columns, limit: ceiling && (ceiling + 1), gold_only: gold_only,
                                   languages: languages, distinct: true)
          .map { |row| row.fetch(:passage_id) }.uniq
      end

      # The lemma's index rows in hit order (#hit_order), at most +limit+
      # (nil = all), carrying +columns+. +languages+ (codes, or nil) narrows
      # index-side, +urn+ to one passage (#passage_scoped), +distinct+
      # dedups each read.
      #
      # On the postings index (Store::Indexer::LEMMA_POSTINGS_INDEX) the
      # read is one range per (tier, folded variant), each already in
      # passage order, so each stops at the limit; the ranges merge here in
      # tier order. A tier outside TIER_RANK sorts last, read only if the
      # known tiers leave the page short. Without the postings index (a
      # file built before it, or a pre-tier one) the read is the one
      # ordered query over the lemma_folded range it always was — never
      # more reads than before.
      def ordered_postings(variants, columns:, limit:, gold_only:, languages: nil, urn: nil, distinct: false)
        order = hit_order # guards the retired v1 shape first (#order_key)
        unless postings_index?
          dataset = postings_base(variants, languages, urn).select(*columns).order(*order)
          dataset = dataset.where(tier: Store::Indexer::GOLD_TIER) if gold_only && tier_column?
          return bounded(dataset, limit, distinct).all
        end

        rows = []
        tiers = gold_only ? [Store::Indexer::GOLD_TIER] : TIER_RANK.keys
        tiers.each do |tier|
          rows.concat(tier_postings(variants, { tier: tier }, columns, limit && (limit - rows.size),
                                    languages, urn, distinct))
          return rows if limit && rows.size >= limit
        end
        return rows if gold_only

        rows.concat(tier_postings(variants, Sequel.~(tier: TIER_RANK.keys), columns, limit && (limit - rows.size),
                                  languages, urn, distinct))
      end

      # One tier condition's rows across the variants, in passage order.
      def tier_postings(variants, tier_condition, columns, limit, languages, urn, distinct)
        rows = variants.flat_map do |variant|
          dataset = postings_base([variant], languages, urn).where(tier_condition)
                                                            .select(*columns).order(:passage_id)
          bounded(dataset, limit, distinct).all
        end
        rows = rows.sort_by { |row| row.fetch(:passage_id) } if variants.size > 1
        limit ? rows.first(limit) : rows
      end

      def postings_base(variants, languages, urn)
        dataset = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants)
        dataset = dataset.where(language: languages) if languages
        dataset = dataset.where(@layer_screen) if @layer_screen
        passage_scoped(dataset, urn)
      end

      def bounded(dataset, limit, distinct)
        dataset = dataset.distinct if distinct
        limit ? dataset.limit(limit) : dataset
      end

      def postings_index?
        return @postings_index unless @postings_index.nil?

        @postings_index = tier_column? && Store::Indexer.lemma_postings_index?(@fulltext)
      end

      # The index rows (one per passage) for the walked page's ids.
      #
      # On the postings index the page's ids are probed under each tier
      # (each ranked one by itself — a list of tiers drew the planner back
      # onto the walk — then the ranges between them), so every probe is a
      # seek on (lemma, tier, passage). A bare passage-id list beside the
      # lemma let the planner walk the lemma's whole range for them: 30 ms
      # a page for `sum`'s 977,000 Latin postings, thirteen pages for one
      # `lemma sum --earliest 5` (2026-12-30). The rows come back in the
      # order that walk gave them — passage, then lemma key and tier — so a
      # passage holding the lemma under two tiers keeps the row it showed.
      def page_hits(variants, ids, gold_only:)
        return {} if ids.empty?

        columns = %i[passage_id lemma_raw surface_forms]
        columns << :tier if tier_column?
        columns << Store::LemmaLayers::COLUMN if layer_column?
        dataset = lemma_dataset(variants, gold_only: gold_only, lang: nil).where(passage_id: ids)
        rows = if tier_column? && postings_index?
                 page_rows_by_tier(dataset, columns)
               else
                 dataset.order(order_key).select(*columns).all
               end
        rows.uniq { |row| row.fetch(:passage_id) }.to_h { |row| [row.fetch(:passage_id), row] }
      end

      def page_rows_by_tier(dataset, columns)
        selected = dataset.select(*columns, :lemma_folded)
        tiers = TIER_RANK.keys.map { |tier| { tier: tier } } + other_tier_ranges
        rows = tiers.flat_map { |tier| selected.where(tier).all }
        rows.sort_by { |row| [row.fetch(:passage_id), row.fetch(:lemma_folded), row.fetch(:tier)] }
            .each { |row| row.delete(:lemma_folded) }
      end

      def lemma_dataset(variants, gold_only:, lang:)
        dataset = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants)
        dataset = dataset.where(language: Nabu::Languages.code_variants(lang)) if lang
        dataset = dataset.where(tier: Store::Indexer::GOLD_TIER) if gold_only && tier_column?
        dataset = dataset.where(@layer_screen) if @layer_screen
        dataset
      end

      # The token-pass filter: morph facets and/or a gloss matcher (nil =
      # that dimension unfiltered).
      TokenFilter = Data.define(:facets, :gloss)
      private_constant :TokenFilter

      # The `--morph` path (P13-6). The lemma index is a fold-both-sides
      # EQUALITY index; morphology is NOT indexed (measured verdict: a facet
      # index would multiply the 1.9M lemma rows and needs a rebuild, while the
      # lemma anchor already narrows the search to the passages attesting the
      # lemma — even the pathological article ὁ post-filters sub-second, and a
      # real content-word query in tens of ms; conventions §6.1). So:
      #
      #   1. take EVERY candidate passage id attesting the folded lemma (all of
      #      them, in hit order — NOT the inner-limit slice: morph is far more
      #      selective than license, so truncating before filtering would
      #      silently drop pages),
      #   2. walk them TOKEN_SLICE at a time: load the slice's stored
      #      annotations and, per passage, keep the tokens whose morphology
      #      satisfies the facets AND whose folded lemma is in the query
      #      variant set (the same membership the index encodes),
      #   3. a passage with ≥1 such token is a hit — its surface_forms and morph
      #      evidence restricted to the MATCHING tokens (not the whole lemma's
      #      attestations) — and the walk stops as soon as the page is full,
      #      so the decode cost follows the page, not the lemma's attestation
      #      count (λέγω: 175k candidates; --count alone walks them all).
      #
      # The --gloss filter (TokenGlosses) rides the same pass: +filter+ holds
      # the facets and/or the gloss matcher, and a token must satisfy both.
      def run_with_morph(variants, filter, filters:, limit:, urn:, gold_only: false)
        attach_glosses(morph_results(variants, filter, filters: filters, urn: urn, gold_only: gold_only, limit: limit))
      end

      def morph_scan_setup(morph, lang:, source:, license:)
        raise Nabu::Error, "morphology without a lemma needs a language or a source to walk" unless lang || source
        raise Nabu::Error, "morphology without a lemma needs a morphology to look for" if morph.to_s.strip.empty?

        filters = resolved_filters(lang: lang, license: license, source: source, sources: nil, loans: nil,
                                   from: nil, to: nil, place: nil, facets: nil, lect: nil, script: nil,
                                   within: nil, date_basis: nil)
        [token_filter(morph, nil), filters]
      end

      # The walk behind #morph_scan: candidate ids by the passages' language
      # index (or the source's documents) in id order, keyset-paged.
      def morph_walk(filter, filters, lang:, source:, limit:, ceiling:, exclude:)
        return [] if limit && limit <= 0

        hits = []
        walked = 0
        last = 0
        loop do
          ids = morph_scan_ids(lang: lang, source: source, after: last)
          break if ids.empty?

          last = ids.last
          ids = ids.first(ceiling - walked) if ceiling
          rows = annotated_catalog_rows(ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          tiers = passage_tiers(ids)
          ids.each do |id|
            row = rows[id] or next
            next if exclude.include?(row[:license_class])

            hit = morph_only_hit(row, filter, tier: tiers[id]) or next
            hits << hit
            return attach_glosses(hits) if limit && hits.size >= limit
          end
          walked += ids.size
          next unless ceiling && walked >= ceiling

          @incomplete_hint = "the walk read the first #{walked} annotated #{walked == 1 ? 'passage' : 'passages'} " \
                             "in passage order and stopped — later passages were not checked"
          break
        end
        limit ? attach_glosses(hits) : hits
      end

      def morph_scan_ids(lang:, source:, after:)
        dataset = @catalog[:passages].where(Sequel[:passages][:id] > after)
        dataset = dataset.where(Sequel[:passages][:language] => Nabu::Query::LanguageAliases.variants(lang)) if lang
        if source
          documents = @catalog[:documents].join(:sources, id: :source_id).where(Sequel[:sources][:slug] => source)
                                          .select(Sequel[:documents][:id])
          dataset = dataset.where(Sequel[:passages][:document_id] => documents)
        end
        dataset.order(Sequel[:passages][:id]).limit(@token_slice).select_map(Sequel[:passages][:id])
      end

      # { passage_id => tier } from the lemma index; a passage holding rows
      # of several tiers carries its non-gold one (the profile label's rule);
      # absent = gold.
      def passage_tiers(ids)
        return {} unless tier_column?

        rows = Store::Indexer.lemma_rows_of_passages(@fulltext, ids: ids).distinct.select(:passage_id, :tier).all
        rows.group_by { |row| row.fetch(:passage_id) }.transform_values do |group|
          tiers = group.map { |row| row.fetch(:tier) }.uniq
          (tiers - [Store::Indexer::GOLD_TIER]).min || tiers.first
        end
      end

      # #morph_hit without the lemma anchor: every token whose morphology
      # matches, whatever its lemma.
      def morph_only_hit(row, filter, tier: nil)
        slug = row[:source_slug]
        spec, = lemma_reading(slug, tier, row.fetch(:language))
        tokens = passage_tokens(row.fetch(:annotations_json), spec)
        matches = tokens.select do |token|
          token_passes?(token, filter, slug) && borrowed_gloss_passes?(token, filter, row)
        end
        return nil if matches.empty?

        forms = matches.filter_map { |token| token["form"] }.reject(&:empty?).uniq
        build_morph_result(row, matches, forms, tier: tier, spec: spec, facets: filter.facets)
      end

      # The token-pass hits in hit order, unglossed: the first +limit+ of
      # them (#run_with_morph's page — the walk stops there), or every one
      # when +limit+ is nil (#count's total). Under document filters the
      # candidates are first narrowed document-first (#scoped_ids).
      def morph_results(variants, filter, filters:, urn:, gold_only: false, limit: nil)
        return [] if limit && limit <= 0

        passage_ids, tiers = candidate_passages(variants, urn: urn, gold_only: gold_only)
        if urn.nil? && document_filters?(filters) && (scoped = scoped_ids(variants, filters, gold_only: gold_only))
          scoped = scoped.to_set
          passage_ids = passage_ids.select { |id| scoped.include?(id) }
        end
        variant_set = variants.to_set
        hits = []
        passage_ids.each_slice(@token_slice) do |slice|
          rows = annotated_catalog_rows(slice, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          slice.each do |id|
            hit = (row = rows[id]) && morph_hit(row, variant_set, filter, tier: tiers[id])
            next unless hit

            hits << hit
            return hits if limit && hits.size >= limit
          end
        end
        hits
      end

      # The plain path's token glosses (TokenGlosses): one extra catalog read
      # for the PAGE rows of gloss-bearing sources only (≤ limit passages),
      # then the lemma-matching tokens' glosses per hit. Results from other
      # sources pass through untouched (token_gloss stays nil). A crosswalk
      # source (TokenGlossCrosswalk — dss → bhsa) borrows its gloss at read
      # time through its lexeme crosswalk.
      def attach_token_glosses(results, page, variant_set)
        ids = page.map { |row| row.fetch(:passage_id) }
        rows = @catalog[:passages]
               .join(:documents, id: Sequel[:passages][:document_id])
               .join(:sources, id: Sequel[:documents][:source_id])
               .where(Sequel[:passages][:id] => ids,
                      Sequel[:sources][:slug] => TokenGlosses.sources + TokenGlossCrosswalk.sources)
               .select(Sequel[:passages][:urn], Sequel[:passages][:language], Sequel[:passages][:annotations_json],
                       Sequel[:sources][:slug].as(:source_slug))
               .all.to_h { |row| [row.fetch(:urn), row] }
        return results if rows.empty?

        results.map do |result|
          row = rows[result.urn] or next result
          spec, language = lemma_reading(row[:source_slug], result.tier, row.fetch(:language))
          tokens = passage_tokens(row.fetch(:annotations_json), spec)
                   .select { |token| lemma_in?(token, variant_set, language, spec) }
          gloss = token_gloss(tokens, row[:source_slug], language: row.fetch(:language), urn: result.urn)
          result.with(token_gloss: gloss)
        end
      end

      # The distinct glosses of +tokens+, "; "-joined; nil when none carries
      # one. A crosswalk source's tokens resolve through the crosswalk
      # (+language+ = the passage language, its fold key).
      def token_gloss(tokens, slug, language:, urn: nil)
        glosses = tokens.filter_map do |token|
          TokenGlosses.gloss(token, source: slug) ||
            crosswalk.gloss(token, source: slug, language: language, urn: urn)
        end.uniq
        glosses.empty? ? nil : glosses.join("; ")
      end

      # One crosswalk per search (its memo is the page's lexeme cache).
      def crosswalk
        @crosswalk ||= TokenGlossCrosswalk.new(catalog: @catalog, fulltext: @fulltext)
      end

      # [passage ids, { passage_id => tier }] for every distinct passage
      # attesting the folded lemma, in hit order (#hit_order). Unlike #lemma_hits this
      # pulls the WHOLE candidate set (morph filtering happens after) — the
      # lemma anchor bounds it to that lemma's attestations.
      def candidate_passages(variants, urn:, gold_only:)
        columns = tier_column? ? %i[passage_id tier] : %i[passage_id]
        tiers = {}
        ids = ordered_postings(variants, columns: columns, limit: nil, gold_only: gold_only, urn: urn).map do |row|
          id = row.fetch(:passage_id)
          tiers[id] ||= row[:tier] || Store::Indexer::GOLD_TIER
          id
        end
        [ids.uniq, tiers]
      end

      # Narrow +dataset+ to the one passage +urn+ names (nil = no narrowing):
      # the catalog resolves the urn to its passage id (an unknown urn → no
      # rows).
      def passage_scoped(dataset, urn)
        return dataset unless urn

        dataset.where(passage_id: @catalog[:passages].where(urn: urn).select_map(:id))
      end

      # The hit order (class note): passage id. The first read guards the
      # shape — a retired v1 lemma table refuses with the rebuild hint
      # (Store::Indexer.require_v2_lemmas!) instead of scanning by a column
      # it does not index.
      def order_key
        @order_key ||= begin
          Store::Indexer.require_v2_lemmas!(@fulltext)
          :passage_id
        end
      end

      # The hit page's order (class note): the tier first — verified (gold)
      # annotation, then automatic (silver), then cross-language equivalence
      # — passage order within each. A pre-tier index is all gold: passage
      # order alone. The same sort the passage-id order already paid for
      # (the lemma_folded index range is sorted either way).
      def hit_order
        key = order_key
        return [key] unless tier_column?

        [Sequel.case(TIER_RANK, TIER_RANK.size, :tier), key]
      end

      # Pre-tier fulltext tolerance (P26-0): an index built before the tier
      # column serves every row as gold — which is what those rows are.
      def tier_column?
        return @tier_column unless @tier_column.nil?

        @tier_column = @fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(:tier)
      end

      # Catalog rows for the candidate passages, carrying annotations_json for
      # the morph post-filter alongside the usual display/visibility columns,
      # plus the source slug: the façade's scoped decoders and the per-source
      # lemma keys (LemmaKeys — bhsa/dss read their own lexeme fields) both
      # key on it.
      def annotated_catalog_rows(passage_ids, **filters)
        rows = visible_passages(**filters)
               .where(Sequel[:passages][:id] => passage_ids)
               .select(*catalog_columns, Sequel[:passages][:annotations_json].as(:annotations_json),
                       Sequel[:sources][:slug].as(:source_slug))
               .all
        extra = lifted(passage_ids, filters)
        extra.empty? ? rows : rows + annotated_catalog_rows(extra, **filters, license: @lift[:lesser])
      end

      # A morph hit for one candidate passage, or nil. Keeps the tokens whose
      # morphology matches the facets and whose folded lemma is in the variant
      # set; the surface forms and the morph evidence come from THOSE tokens
      # only. The morph filter (cheap string ops) runs before the fold (the
      # per-language Normalize pass) so a selective facet folds only survivors.
      # The passage's source slug scopes the façade's tagset rows and picks
      # the lemma keys (LemmaKeys), so the morph path reads a token's
      # dictionary form exactly as the index did.
      def morph_hit(row, variant_set, filter, tier: nil)
        slug = row[:source_slug]
        spec, language = lemma_reading(slug, tier, row.fetch(:language))
        tokens = passage_tokens(row.fetch(:annotations_json), spec)
        return nil if tokens.empty?

        matches = tokens.select do |token|
          token_passes?(token, filter, slug) && lemma_in?(token, variant_set, language, spec) &&
            borrowed_gloss_passes?(token, filter, row)
        end
        return nil if matches.empty?

        forms = matches.filter_map { |token| token["form"] }.reject(&:empty?).uniq
        build_morph_result(row, matches, forms, tier: tier, spec: spec, facets: filter.facets)
      end

      # How the token pass reads a token's dictionary form: as the index
      # row that surfaced the passage was minted — [LemmaKeys spec, fold
      # language]. An equivalence-tier row (CEIPoM, P34-3) came from the
      # Classical-Latin equivalent folded as Latin, never from "lemma" or
      # the passage language; every other tier from the source's LemmaKeys
      # under the passage language.
      def lemma_reading(slug, tier, language)
        if tier == Store::Indexer::EQUIVALENCE_TIER
          return [Store::Indexer::EQUIVALENCE_SPEC, Store::Indexer::EQUIVALENCE_LANGUAGE]
        end

        [LemmaKeys.spec_for(slug), language]
      end

      # A crosswalk source's tokens carry no gloss of their own: the gloss
      # filter reads their borrowed gloss in #borrowed_gloss_passes?, after
      # the lemma test, so only the anchored lemma's tokens are resolved.
      def token_passes?(token, filter, slug)
        (filter.facets.nil? || MorphFacets.match?(token, filter.facets, source: slug)) &&
          (filter.gloss.nil? || TokenGlossCrosswalk.sources.include?(slug) ||
           TokenGlosses.match?(token, filter.gloss, source: slug))
      end

      # The gloss filter on a crosswalk source (dss, the Iron Age
      # inscriptions): the token's borrowed gloss (TokenGlossCrosswalk),
      # matched like an upstream one. True for every other source (its own
      # gloss was matched in #token_passes?).
      def borrowed_gloss_passes?(token, filter, row)
        slug = row[:source_slug]
        return true if filter.gloss.nil? || !TokenGlossCrosswalk.sources.include?(slug)

        borrowed = crosswalk.gloss(token, source: slug, language: row.fetch(:language), urn: row[:urn])
        !borrowed.nil? && filter.gloss.match?(Normalize.nfc(borrowed).downcase)
      end

      def passage_tokens(json, spec)
        return [] if json.nil? || !LemmaKeys.probe?(json, spec)

        tokens = JSON.parse(json)["tokens"]
        tokens.is_a?(Array) ? tokens.grep(Hash) : []
      end

      def lemma_in?(token, variant_set, language, spec)
        LemmaKeys.lemmas(token, spec).any? do |lemma|
          variant_set.include?(Nabu::LemmaKeys.fold(lemma, language: language))
        end
      end

      def build_morph_result(row, matches, forms, tier:, spec:, facets:)
        slug = row[:source_slug]
        Result.new(
          urn: row.fetch(:urn), language: row.fetch(:language),
          lemma: LemmaKeys.lemmas(matches.first, spec).first, surface_forms: forms.join(", "),
          text: row.fetch(:text), document_title: row.fetch(:document_title),
          license_class: row.fetch(:license_class),
          morph: (if facets
                    matches.map { |token| MorphFacets.describe(token, source: slug, facets: facets) }
                           .uniq.join("; ")
                  end),
          tier: tier || Store::Indexer::GOLD_TIER,
          token_gloss: token_gloss(matches, slug, language: row.fetch(:language), urn: row[:urn])
        )
      end

      # Exact folded-lemma lookup: a plain indexed equality/IN dataset — no
      # FTS, no raw SQL. Distinct on passage_id: a passage row per folded
      # lemma means one passage could match twice only if two distinct folded
      # lemmas both sit in the variant set (contrived, but dedup is one line).
      # +lang+ narrows INDEX-side (P40-r2): the lemma index carries each
      # row's language, and a windowed catalog-side language filter starves
      # on cross-language homographs (the live case: Sanskrit latā's
      # hundreds of rows sort before every Icelandic láta row, so
      # `--lemma láta --lang is` returned an empty page at any realistic
      # --limit). License/withdrawn stay catalog-side visibility checks.
      # On the postings index the page is the first +inner_limit+ entries of
      # the lemma's (tier, passage) ranges, so only those rows are read
      # from the table (#ordered_postings).
      def lemma_hits(variants, inner_limit:, urn: nil, gold_only: false, lang: nil)
        languages = Nabu::Query::LanguageAliases.variants(lang) if lang
        columns = %i[passage_id lemma_raw surface_forms]
        columns << :tier if tier_column?
        columns << Store::LemmaLayers::COLUMN if layer_column?
        ordered_postings(variants, columns: columns, limit: inner_limit, gold_only: gold_only,
                                   languages: languages, urn: urn)
          .uniq { |row| row.fetch(:passage_id) }
      end

      # The dictionary-shelf integration (P11-4): one batched lookup fills
      # each hit's gloss from a dictionary of the hit's language (Define owns
      # the folding and the missing-shelf degradation).
      def attach_glosses(results)
        pairs = results.filter_map { |result| [result.lemma, result.language] if result.language }
        return results if pairs.empty?

        glosses = Define.new(catalog: @catalog).glosses(pairs)
        return results if glosses.empty?

        results.map { |result| result.with(gloss: glosses[[result.lemma, result.language]]) }
      end

      def hit_class(row, hit)
        own = row.fetch(:license_class)
        return @lift[:license] if @lift && @lift[:lesser].include?(own) && @lift[:ids].include?(row[:passage_id])

        @layers.row_class(own, hit[Store::LemmaLayers::COLUMN])
      end

      def build_result(row, hit)
        license_class = hit_class(row, hit)
        own = row.fetch(:license_class)
        Result.new(
          urn: row.fetch(:urn),
          language: row.fetch(:language),
          lemma: hit.fetch(:lemma_raw),
          surface_forms: hit.fetch(:surface_forms),
          text: row.fetch(:text),
          document_title: row.fetch(:document_title),
          # The ROW's licence (LemmaLayers): a layer's lemma on this passage
          # is the stricter of the two classes; a lifted passage is shown for
          # its layer's lemma, so it is a hit of the class asked.
          license_class: license_class,
          passage_license_class: (own unless own == license_class),
          tier: hit[:tier] || Store::Indexer::GOLD_TIER
        )
      end
    end
  end
end

require_relative "lemma_search_early"

# Every public reader method folds as the store it reads was built
# (Store::FoldVersion: the old rules on a library the rebuild has not
# rewritten yet). Prepended last, over the finished class.
Nabu::Query::LemmaSearch.prepend(Nabu::Store::FoldVersion.scope(:@fulltext))
