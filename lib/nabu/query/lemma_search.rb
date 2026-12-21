# frozen_string_literal: true

require "json"

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "../store/indexer"
require_relative "catalog_join"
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
      # — upstream's own word meaning in context, beside the dictionary gloss.
      Result = Data.define(:urn, :language, :lemma, :surface_forms, :text,
                           :document_title, :license_class, :gloss, :morph, :tier, :token_gloss) do
        def initialize(gloss: nil, morph: nil, tier: Store::Indexer::GOLD_TIER, token_gloss: nil, **rest) = super
      end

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
      # a small slice).
      def initialize(catalog:, fulltext:, token_slice: TOKEN_SLICE)
        @catalog = catalog
        @fulltext = fulltext
        @token_slice = token_slice
      end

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
      # +walk_ceiling+ bounds the filtered walk (WALK_CEILING note); nil
      # walks every attestation (`search --lemma … --scan`).
      def run(lemma, lang: nil, license: nil, limit: 20, urn: nil, morph: nil, source: nil,
              sources: nil, gold_only: false, loans: nil, gloss: nil, walk_ceiling: WALK_CEILING)
        @incomplete_hint = nil
        @crosswalk = nil # per-run lexeme memo — never stale across a rebuild
        variants = Nabu::Normalize.query_forms(lemma.to_s)
        return [] if variants.first.strip.empty? # generic form first; extras never add characters

        facets = morph.to_s.strip.empty? ? nil : MorphFacets.parse(morph)
        gloss_matcher = gloss.to_s.strip.empty? ? nil : TokenGlosses.matcher(gloss)
        if facets || gloss_matcher
          # The token path pulls the WHOLE candidate set (no inner window —
          # see #run_with_morph), so its pages are always complete.
          return run_with_morph(variants, TokenFilter.new(facets: facets, gloss: gloss_matcher),
                                lang: lang, license: license, limit: limit, urn: urn, source: source,
                                sources: sources, gold_only: gold_only, loans: loans)
        end

        inner_limit = limit * INNER_LIMIT_FACTOR
        hits = lemma_hits(variants, inner_limit: inner_limit, urn: urn, gold_only: gold_only,
                                    lang: lang)
        return [] if hits.empty?

        filters = { lang: lang, license: license, source: source, sources: sources, loans: loans }
        ordered_ids = hits.map { |row| row.fetch(:passage_id) }
        rows = catalog_rows(ordered_ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
        by_id = hits.to_h { |row| [row.fetch(:passage_id), row] }

        page = ordered_ids.filter_map { |id| rows[id] }.first(limit)
        window_exhausted = hits.size >= inner_limit
        if urn.nil? && window_exhausted && page.size < limit && catalog_filters?(filters)
          page, by_id = walked_page(variants, filters, limit: limit, gold_only: gold_only, ceiling: walk_ceiling)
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
                morph: nil, gloss: nil)
        @incomplete_hint = nil
        variants = Nabu::Normalize.query_forms(lemma.to_s)
        return 0 if variants.first.strip.empty?

        filters = { lang: lang, license: license, source: source, sources: sources, loans: loans }
        facets = morph.to_s.strip.empty? ? nil : MorphFacets.parse(morph)
        gloss_matcher = gloss.to_s.strip.empty? ? nil : TokenGlosses.matcher(gloss)
        if facets || gloss_matcher
          return morph_results(variants, TokenFilter.new(facets: facets, gloss: gloss_matcher),
                               urn: nil, gold_only: gold_only, **filters).size
        end

        attesting_ids(variants, gold_only: gold_only, lang: lang, ceiling: nil).each_slice(WALK_SLICE).sum do |slice|
          visible_passages(**filters).where(Sequel[:passages][:id] => slice).count
        end
      end

      private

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
        page = []
        ids.each_slice(WALK_SLICE) do |slice|
          rows = catalog_rows(slice, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          page.concat(slice.filter_map { |id| rows[id] }.first(limit - page.size))
          break if page.size >= limit
        end
        if cut && page.size < limit
          @incomplete_hint = "the filtered walk read the first #{ceiling} attestations in passage order and " \
                             "stopped — later attestations were not checked; --scan walks them all"
        end
        [page, page_hits(variants, page.map { |row| row.fetch(:passage_id) }, gold_only: gold_only)]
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
      def page_hits(variants, ids, gold_only:)
        return {} if ids.empty?

        columns = %i[passage_id lemma_raw surface_forms]
        columns << :tier if tier_column?
        lemma_dataset(variants, gold_only: gold_only, lang: nil)
          .where(passage_id: ids).order(order_key).select(*columns).all
          .uniq { |row| row.fetch(:passage_id) }
          .to_h { |row| [row.fetch(:passage_id), row] }
      end

      def lemma_dataset(variants, gold_only:, lang:)
        dataset = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants)
        dataset = dataset.where(language: Nabu::Languages.code_variants(lang)) if lang
        dataset = dataset.where(tier: Store::Indexer::GOLD_TIER) if gold_only && tier_column?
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
      def run_with_morph(variants, filter, lang:, license:, limit:, urn:, source: nil, sources: nil,
                         gold_only: false, loans: nil)
        results = morph_results(variants, filter, lang: lang, license: license, urn: urn, source: source,
                                                  sources: sources, gold_only: gold_only, loans: loans, limit: limit)
        attach_glosses(results)
      end

      # The token-pass hits in hit order, unglossed: the first +limit+ of
      # them (#run_with_morph's page — the walk stops there), or every one
      # when +limit+ is nil (#count's total).
      def morph_results(variants, filter, lang:, license:, urn:, source: nil, sources: nil, gold_only: false,
                        loans: nil, limit: nil)
        return [] if limit && limit <= 0

        passage_ids, tiers = candidate_passages(variants, urn: urn, gold_only: gold_only)
        variant_set = variants.to_set
        hits = []
        passage_ids.each_slice(@token_slice) do |slice|
          rows = annotated_catalog_rows(slice, lang: lang, license: license, source: source,
                                               sources: sources, loans: loans)
                 .to_h { |row| [row.fetch(:passage_id), row] }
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
          result.with(token_gloss: token_gloss(tokens, row[:source_slug], language: row.fetch(:language)))
        end
      end

      # The distinct glosses of +tokens+, "; "-joined; nil when none carries
      # one. A crosswalk source's tokens resolve through the crosswalk
      # (+language+ = the passage language, its fold key).
      def token_gloss(tokens, slug, language:)
        glosses = tokens.filter_map do |token|
          TokenGlosses.gloss(token, source: slug) || crosswalk.gloss(token, source: slug, language: language)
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
      def annotated_catalog_rows(passage_ids, lang:, license:, source: nil, sources: nil, loans: nil)
        visible_passages(lang: lang, license: license, source: source, sources: sources, loans: loans)
          .where(Sequel[:passages][:id] => passage_ids)
          .select(*catalog_columns, Sequel[:passages][:annotations_json].as(:annotations_json),
                  Sequel[:sources][:slug].as(:source_slug))
          .all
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
          token_passes?(token, filter, slug) && lemma_in?(token, variant_set, language, spec)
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

      def token_passes?(token, filter, slug)
        (filter.facets.nil? || MorphFacets.match?(token, filter.facets, source: slug)) &&
          (filter.gloss.nil? || TokenGlosses.match?(token, filter.gloss, source: slug))
      end

      def passage_tokens(json, spec)
        return [] if json.nil? || !LemmaKeys.probe?(json, spec)

        tokens = JSON.parse(json)["tokens"]
        tokens.is_a?(Array) ? tokens.grep(Hash) : []
      end

      def lemma_in?(token, variant_set, language, spec)
        LemmaKeys.lemmas(token, spec).any? do |lemma|
          variant_set.include?(Nabu::Normalize.search_form(lemma, language: language))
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
          token_gloss: token_gloss(matches, slug, language: row.fetch(:language))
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

      def build_result(row, hit)
        Result.new(
          urn: row.fetch(:urn),
          language: row.fetch(:language),
          lemma: hit.fetch(:lemma_raw),
          surface_forms: hit.fetch(:surface_forms),
          text: row.fetch(:text),
          document_title: row.fetch(:document_title),
          license_class: row.fetch(:license_class),
          tier: hit[:tier] || Store::Indexer::GOLD_TIER
        )
      end
    end
  end
end
