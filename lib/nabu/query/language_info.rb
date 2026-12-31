# frozen_string_literal: true

require "json"
require_relative "../store/indexer"
require_relative "lect_filter"
require_relative "language_aliases"
require_relative "dictionary_pointers"
require_relative "lect_holdings"

module Nabu
  module Query
    # Live relevance for `nabu language` (P18-4): what this library actually
    # HOLDS in a language. Every count is over the code as stored: corpus
    # documents/passages (documents.language, passages.language), gold lemma
    # rows (passage_lemmas.language), dictionary shelves
    # (dictionaries.language), and reconstruction-crosswalk edges — where a
    # code appears verbatim as the upstream lang_code AND where it appears
    # as the catalog-side mapped tag (chu collects the cu-coded edges; both
    # reported, never double-counted).
    #
    # P42-0: the corpus grain (documents/passages/per-source split) reads
    # the source_stats derived table when it exists — the measured 131s
    # language card was this class scanning 60M+ passages per code. Lemma
    # rows, shelves, and reflex edges stay live: each is an indexed count
    # over a table orders of magnitude smaller (passage_lemmas rides its
    # language index; shelves/reflexes are reference-shelf-sized). A
    # catalog predating migration 019 falls back to the live aggregates.
    # One deliberate alignment: stats count LIVE passages (neither the
    # passage nor its document withdrawn — the census rule), where the old
    # inline count included withdrawn passages under live documents.
    class LanguageInfo
      include LectFilter

      Shelf = Data.define(:slug, :title, :entries)
      SILVER_TIER = "silver"
      # P106-3 (the multi-shelf dictionary ruling, generalization 2): the dictionary GROUP — every shelf
      # whose resolved lect node is +node+ or under it, from the
      # dictionary_stats census. +node+ nil = the code resolves to no
      # registry node (or no registry): the group is the code's own shelves.
      Group = Data.define(:node, :rows, :total)
      # +silver_lemma_rows+: the automatic (silver-tier) lemma rows, counted
      # beside the gold +lemma_rows+ and never into them.
      Relevance = Data.define(:documents, :passages, :lemma_rows, :shelves,
                              :reflex_edges, :edge_codes, :sources, :silver_lemma_rows) do
        def initialize(silver_lemma_rows: 0, **rest) = super

        def empty?
          documents.zero? && lemma_rows.zero? && silver_lemma_rows.zero? && shelves.empty? && reflex_edges.zero?
        end
      end
      # +stored+: the stored codes the row sums (#held folds them), largest
      # first.
      # +passages_inside+: live passages in the code held inside documents
      # of another language (#passage_only_pairs), for a language the
      # library holds only that way (the hyangga: Old Korean songs inside
      # Literary Chinese books).
      Held = Data.define(:code, :documents, :lemma_rows, :shelves, :stored, :silver_lemma_rows,
                         :passages_inside) do
        def initialize(stored: nil, silver_lemma_rows: 0, passages_inside: 0, **rest)
          super(**rest, stored: stored || [rest.fetch(:code)], silver_lemma_rows: silver_lemma_rows,
                        passages_inside: passages_inside)
        end
      end
      # One document holding passages in a language other than its own:
      # +passages+ how many, +parts+ the named parts the reader recorded
      # for that language (document metadata "inner_parts", e.g. the songs
      # of a book) with their +part_kind+ ("song").
      Inside = Data.define(:source, :urn, :title, :language, :passages, :part_kind, :parts)
      # Documents listed per source on the card, those holding most first.
      # const: a render ceiling of the card — a UX bound, not a corpus claim
      INSIDE_PER_SOURCE = 20
      # A language with more live passages than this lists no documents
      # inside others on its card (the walk is bounded by the language).
      # const: a statement-size bound on the walk, not a census
      INSIDE_SCAN_CEILING = 200_000

      def initialize(catalog:, fulltext: nil)
        @catalog = catalog
        @fulltext = fulltext
      end

      # +lects+ (the registry, optional): the corpus also counts what the
      # registry node the code names holds by RESOLUTION — documents a date
      # band, a rule, an override or a ruling placed on it under another
      # stored code (LectHoldings.node_for: hu:old's dated codices, filed
      # under hu; Calfa's dated xcl notices on axm). Those documents join
      # the documents, passages and per-source counts.
      def relevance(code, lects: nil)
        code = code.to_s
        held = node_holding(code, lects: lects)
        sources = sources_breakdown(code)
        if held
          sources = sources.merge(held.sources) { |_slug, mine, staged| mine + staged }
                           .sort_by { |slug, docs| [-docs, slug] }.to_h
        end
        Relevance.new(
          documents: documents_count(code) + (held&.documents || 0),
          passages: passages_count(code) + (held&.passages || 0),
          lemma_rows: lemma_rows(code), silver_lemma_rows: silver_lemma_rows(code), shelves: shelves(code),
          reflex_edges: reflex_edges(code), edge_codes: edge_codes(code),
          sources: sources
        )
      end

      # The documents resolved onto the node +code+ names beyond its own
      # stored codes (LectHoldings), or nil when it names none.
      def node_holding(code, lects:)
        node, exclude = LectHoldings.node_for(@catalog, code, lects: lects)
        return nil unless node

        held = LectHoldings.count(@catalog, node, exclude_codes: exclude)
        held.documents.positive? ? held : nil
      end

      # The --list scope: every code with live corpus documents, gold lemma
      # rows, or a dictionary shelf — the held languages, NOT the 800-code
      # etymology tail (that is what `language CODE` is for). One language,
      # one code: the stored spellings of a language (en/eng, fr/fra) fold
      # under the registry's code (LanguageAliases#canonical — the table
      # every --lang filter expands through), summed, +stored+ naming them.
      def held
        stored_held.group_by { |entry| LanguageAliases.canonical(entry.code) }.sort.map do |code, group|
          group = group.sort_by { |entry| [-entry.documents, -entry.lemma_rows, entry.code] }
          Held.new(code: code, documents: group.sum(&:documents), lemma_rows: group.sum(&:lemma_rows),
                   silver_lemma_rows: group.sum(&:silver_lemma_rows),
                   passages_inside: group.sum(&:passages_inside),
                   shelves: group.flat_map(&:shelves), stored: group.map(&:code))
        end
      end

      # #held per STORED code, unfolded.
      def stored_held
        codes = Hash.new do |hash, key|
          hash[key] = { documents: 0, lemma_rows: 0, silver_lemma_rows: 0, shelves: [], passages_inside: 0 }
        end
        held_document_counts.each do |language, count|
          codes[language][:documents] = count
        end
        passage_only_pairs.each { |(language, _slug), passages| codes[language][:passages_inside] += passages }
        if lemma_index?
          # P45-r3: the write-time freq shelf when it exists (the P42
          # doctrine — probes at read time), the live aggregate only on a
          # pre-P42-1 fulltext.
          if Store::LemmaFrequencies.available?(@fulltext)
            # One grouped pass over the shelf for both tiers shown.
            tier_totals.each do |(language, tier), count|
              codes[language][:lemma_rows] = count if tier == Store::Indexer::GOLD_TIER
              codes[language][:silver_lemma_rows] = count if tier == SILVER_TIER
            end
          else
            gold_lemma_rows.group_and_count(:language).each do |row|
              codes[row.fetch(:language)][:lemma_rows] = row.fetch(:count)
            end
            silver_language_totals.each { |language, count| codes[language][:silver_lemma_rows] = count }
          end
        end
        shelf_rows.each { |shelf| codes[shelf[:language]][:shelves] << shelf[:title] }
        codes.sort.map do |code, held|
          Held.new(code: code, documents: held[:documents], lemma_rows: held[:lemma_rows],
                   silver_lemma_rows: held[:silver_lemma_rows], shelves: held[:shelves],
                   passages_inside: held[:passages_inside])
        end
      end

      # The pointer line for a language with no dictionary of its own that a
      # dictionary filed under another code answers for
      # (config/dictionary_pointers.yml), or nil.
      def dictionary_pointer(code)
        DictionaryPointers.default.line(@catalog, code)
      end

      # The dictionary group (P106-3 — the multi-shelf dictionary ruling, generalization 2): every
      # dictionary-shaped request answers from the GROUP, read off the
      # dictionary_stats census (the desk-commands law — never an entries
      # scan). The code resolves through the registry (codemap tier —
      # card grain carries no source); a resolution the registry defines
      # collects every shelf AT or UNDER that node (prefix semantics, the
      # lect-filter contract), so `lat` groups la-med's lat:med shelf.
      # A code without a node — or no registry at all — groups by the
      # code string itself (the censused-unresolved posture). nil when
      # the stats table is absent OR never derived: feature-off, callers
      # keep their live-shelf rendering rather than showing a false
      # empty group.
      def dictionary_group(code, lects: nil)
        return nil unless @catalog.table_exists?(:dictionary_stats)
        return nil if @catalog[:dictionary_stats].empty?

        node = lects&.resolve(code.to_s)
        node = nil unless node && lects.lect(node)
        rows = if node
                 @catalog[:dictionary_stats].exclude(lect: nil).all
                                            .select { |row| lect_matches_target?(row[:lect], node) }
               else
                 @catalog[:dictionary_stats].where(language: code.to_s).all
               end
        rows = rows.sort_by { |row| [-row[:entries], row[:slug]] }
        Group.new(node: node, rows: rows, total: rows.sum { |row| row[:entries] })
      end

      private

      # The source_stats feature gate (P42-0, migration 019).
      def stats?
        return @stats if defined?(@stats)

        @stats = @catalog.table_exists?(:source_stats)
      end

      def documents_count(code)
        return live_documents.where(language: code).count unless stats?

        @catalog[:source_stats_languages].where(language: code).sum(:documents).to_i
      end

      def passages_count(code)
        return @catalog[:source_stats_languages].where(language: code).sum(:passages).to_i if stats?
        return 0 unless @catalog.table_exists?(:passages)

        @catalog[:passages]
          .join(:documents, id: :document_id)
          .where(Sequel[:passages][:language] => code, Sequel[:documents][:withdrawn] => false)
          .count
      end

      public

      # The axis card's one-number probe (P45-r3): summed gold rows over a
      # language set in ONE grouped query — never a per-code Relevance
      # build (relevance also computes shelves/edges/breakdowns the card
      # discards).
      def gold_rows_for(codes)
        return 0 unless lemma_index?

        if Store::LemmaFrequencies.available?(@fulltext)
          totals = Store::LemmaFrequencies.gold_language_totals(@fulltext)
          return codes.sum { |code| totals[code.to_s].to_i }
        end
        gold_lemma_rows.where(language: codes.map(&:to_s)).count
      end

      # The axis card's languages line (P48-r3): [[code, count], …] over a
      # member slug set — live document counts per language (stats-backed,
      # the P42 doctrine: probes at read time, never a documents scan at
      # card time) plus dictionary entry counts for shelf languages, one
      # merged doc-or-entry count per code, holdings descending (ties by
      # code). The counts are the honesty mechanism: a multilingual pack's
      # three-document spillover reads as 3 beside a 40K holding.
      def language_holdings_for(slugs)
        slugs = slugs.map(&:to_s)
        counts = Hash.new(0)
        document_counts_for(slugs).each { |code, count| counts[code] += count }
        entry_counts_for(slugs).each { |code, count| counts[code] += count }
        counts.sort_by { |code, count| [-count, code] }
      end

      # The language card's axes seam (P48-r3): every source slug holding
      # +code+ — ≥1 live document (stats-backed) or a dictionary shelf in
      # it. The CLI maps these onto the research desks they serve.
      def holding_slugs(code)
        code = code.to_s
        (sources_breakdown(code).keys + shelf_source_slugs(code)).uniq
      end

      # P57-4: {[language, source slug] => live document count} across the
      # WHOLE catalog — every (language, source) pair actually held, for the
      # language card's stage ladder to resolve through Nabu::Lects#resolve
      # (a code's lect reading can be source-specific, class doc) and group
      # by resolved stage. Stats-backed when the source_stats shelf exists
      # (P42-0), the live aggregate on a pre-019 catalog — the same feature
      # gate every other corpus-grain count in this class already reads.
      def language_source_pairs
        if stats?
          @catalog[:source_stats_languages]
            .join(:sources, id: Sequel[:source_stats_languages][:source_id])
            .where { documents >= 1 }
            .group(Sequel[:source_stats_languages][:language], Sequel[:sources][:slug])
            .select(Sequel[:source_stats_languages][:language].as(:language), Sequel[:sources][:slug].as(:slug),
                    Sequel.function(:sum, Sequel[:source_stats_languages][:documents]).as(:count))
            .to_h { |row| [[row.fetch(:language), row.fetch(:slug)], row.fetch(:count).to_i] }
        else
          live_documents
            .join(:sources, id: Sequel[:documents][:source_id])
            .exclude(Sequel[:documents][:language] => nil)
            .group(Sequel[:documents][:language], Sequel[:sources][:slug])
            .select(Sequel[:documents][:language].as(:language), Sequel[:sources][:slug].as(:slug),
                    Sequel.function(:count).*.as(:count))
            .to_h { |row| [[row.fetch(:language), row.fetch(:slug)], row.fetch(:count)] }
        end
      end

      # {[language, source slug] => live passage count} for every pair held
      # ONLY at the passage grain — a source storing passages under a code
      # no document of that source carries (the CAB corpus's Pazand blocks,
      # paz inside Avestan documents). The document-grain ladder cannot see
      # them; the card names them beside its document count. Stats-backed;
      # a pre-019 catalog answers empty (the line then reads as before).
      def passage_only_pairs
        return {} unless stats?

        @catalog[:source_stats_languages]
          .join(:sources, id: Sequel[:source_stats_languages][:source_id])
          .where(Sequel[:source_stats_languages][:documents] => 0)
          .exclude(Sequel[:source_stats_languages][:passages] => 0)
          .select(Sequel[:source_stats_languages][:language].as(:language), Sequel[:sources][:slug].as(:slug),
                  Sequel[:source_stats_languages][:passages].as(:passages))
          .to_h { |row| [[row.fetch(:language), row.fetch(:slug)], row.fetch(:passages).to_i] }
      end

      # The documents holding passages in +code+ while written in another
      # language — the listing behind the card's "inside documents of another
      # language" line. Read only for the (language, source) pairs the stats
      # say are held at the passage grain alone (#passage_only_pairs); per
      # source the INSIDE_PER_SOURCE documents with most such passages, by
      # the passages' language index. The walk costs the language's live
      # passages, so a language holding more than INSIDE_SCAN_CEILING of
      # them (stats) answers [] — its card keeps its counts. [] on a
      # pre-019 catalog.
      def passages_inside(code)
        variants = LanguageAliases.variants(code.to_s)
        pairs = passage_only_pairs.keys.select { |pair| variants.include?(pair.first) }
        return [] if pairs.empty? || language_passages(variants) > INSIDE_SCAN_CEILING

        counts = inside_counts(variants)
        return [] if counts.empty?

        slugs = pairs.map(&:last).uniq
        documents = inside_documents(counts.keys, slugs, variants).group_by { |row| row.fetch(:slug) }
        slugs.flat_map do |slug|
          Array(documents[slug]).map { |row| inside_row(slug, row.merge(counts.fetch(row.fetch(:id)))) }
                                .sort_by { |row| [-row.passages, row.urn] }
                                .first(INSIDE_PER_SOURCE)
        end
      end

      def language_passages(codes)
        @catalog[:source_stats_languages].where(language: codes).sum(:passages).to_i
      end

      # { document id => { passages:, inner: } } of the live passages in
      # +languages+ — one read driven by the passages' language index
      # (joined to documents and sources the planner would walk every
      # passage of the source instead: 0.5 s warm on CBETA, seconds cold).
      def inside_counts(languages)
        @catalog[:passages]
          .where(language: languages, withdrawn: false)
          .group(:document_id)
          .select(:document_id, Sequel.function(:min, :language).as(:inner), Sequel.function(:count).*.as(:passages))
          .to_h { |row| [row.fetch(:document_id), { passages: row.fetch(:passages).to_i, inner: row.fetch(:inner) }] }
      end

      # The live documents among +ids+ of the sources +slugs+ whose own
      # language is not one of +languages+, by primary key.
      def inside_documents(ids, slugs, languages)
        documents = Sequel[:documents]
        @catalog[:documents]
          .join(:sources, id: documents[:source_id])
          .where(documents[:id] => ids, documents[:withdrawn] => false, Sequel[:sources][:slug] => slugs)
          .exclude(documents[:language] => languages)
          .select(documents[:id], documents[:urn], documents[:title], documents[:language], documents[:metadata_json],
                  Sequel[:sources][:slug].as(:slug))
          .all
      end

      def inside_row(slug, row)
        parts = begin
          JSON.parse(row.fetch(:metadata_json) || "{}").dig("inner_parts", row.fetch(:inner))
        rescue JSON::ParserError
          nil
        end
        parts = nil unless parts.is_a?(Hash)
        Inside.new(source: slug, urn: row.fetch(:urn), title: row.fetch(:title), language: row.fetch(:language),
                   passages: row.fetch(:passages).to_i, part_kind: parts&.fetch("kind", nil),
                   parts: Array(parts&.fetch("names", nil)))
      end

      # P58-6: has a lect-facet materialization ever run on this catalog?
      # (The same feature detect Query::Search uses — Store::LectFacets'
      # "no rows at all" posture.)
      def lect_materialized?
        @catalog.table_exists?(:document_facets) &&
          !@catalog[:document_facets].where(facet: "lect").first.nil?
      end

      # P58-6: the materialized ladder source — [{resolved lect id => live
      # document count} over every lect facet row, bare-identity count for
      # +code+ (documents stored under exactly this code with NO facet row,
      # which by the LectFacets invariant resolve to themselves)]. Unlike
      # #language_source_pairs this sees per-DOCUMENT journal rulings; the
      # caller filters values to its anchor and groups stages.
      #
      # Owner ruling (P58 rider): PRECOMPILED — reads the lect_stats census
      # (migration 023, derived by Store::LectFacets in the same breath as
      # every facet write), never the half-million-row aggregate. The live
      # aggregation survives only as the fallback for a catalog whose facet
      # was materialized by a pre-023 binary (stats table empty).
      def lect_facet_totals(code)
        if lect_stats?
          counts = @catalog[:lect_stats].where(kind: "lect").select_hash(:key, :documents)
          identity = @catalog[:lect_stats].where(kind: "bare", key: code.to_s).get(:documents).to_i
          [counts, identity]
        else
          [live_lect_counts, live_identity_count(code)]
        end
      end

      def lect_stats?
        @catalog.table_exists?(:lect_stats) && !@catalog[:lect_stats].first.nil?
      end

      def live_lect_counts
        live_documents
          .join(:document_facets, document_id: :id)
          .where(Sequel[:document_facets][:facet] => "lect")
          .group(Sequel[:document_facets][:value])
          .select(Sequel[:document_facets][:value].as(:value),
                  Sequel.function(:count).*.as(:count))
          .to_h { |row| [row.fetch(:value), row.fetch(:count)] }
      end

      def live_identity_count(code)
        live_documents
          .where(language: code.to_s)
          .exclude(id: @catalog[:document_facets].where(facet: "lect").select(:document_id))
          .count
      end

      private

      def lemma_rows(code)
        return 0 unless lemma_index?
        # P45-r3 (the owner's 30 s `axis romance`: 18 member languages ×
        # a live COUNT over the 16M-row lemma index): probe the write-time
        # freq shelf; the live count survives only for a pre-P42-1 fulltext.
        return code_tiers(code).fetch(Store::Indexer::GOLD_TIER, 0) if Store::LemmaFrequencies.available?(@fulltext)

        gold_lemma_rows.where(language: code).count
      end

      # { tier => rows } of one code off the totals of the freq shelf (one
      # row per language and tier; the frequency table itself summed only
      # where the totals are not built), one grouped read for the card's
      # gold and automatic lines.
      def code_tiers(code)
        (@code_tiers ||= {})[code] ||=
          lemma_totals.where(language: code).group(:tier)
                      .select(:tier, Sequel.function(:sum, :passage_count).as(:n))
                      .to_h { |row| [row[:tier], row[:n].to_i] }
      end

      def lemma_totals
        Store::LemmaFrequencies.totals_or_table(@fulltext)
      end

      # { [language, tier] => rows } over the freq shelf's totals, one grouped pass.
      # (One key to group on, the tiers summed by condition: grouping on
      # language and tier both sorts twice the rows.)
      def tier_totals
        tiers = [Store::Indexer::GOLD_TIER, SILVER_TIER]
        sums = tiers.map do |tier|
          Sequel.function(:sum, Sequel.case({ { tier: tier } => :passage_count }, nil)).as(:"n_#{tier}")
        end
        rows = lemma_totals.group(:language).select(:language, *sums).all
        rows.each_with_object({}) do |row, out|
          tiers.each { |tier| out[[row[:language], tier]] = row[:"n_#{tier}"].to_i if row[:"n_#{tier}"] }
        end
      end

      # The automatic rows of one code (the silver tier), off the write-time
      # freq shelf; a pre-tier index has none.
      def silver_lemma_rows(code)
        return 0 unless lemma_index?
        return code_tiers(code).fetch(SILVER_TIER, 0) if Store::LemmaFrequencies.available?(@fulltext)
        return 0 unless @fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(:tier)

        @fulltext[Store::Indexer::LEMMA_TABLE].where(tier: SILVER_TIER, language: code).count
      end

      # The live-index fallback of a fulltext predating the freq shelf.
      def silver_language_totals
        return {} unless @fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(:tier)

        @fulltext[Store::Indexer::LEMMA_TABLE].where(tier: SILVER_TIER).group_and_count(:language)
                                              .to_h { |row| [row.fetch(:language), row.fetch(:count)] }
      end

      # The card's lemma line SAYS gold (P26-0): silver (automatic) rows are
      # excluded so the label stays honest. A pre-tier index has no tier
      # column — and no silver rows — so the unfiltered dataset is the same
      # gold-only count.
      def gold_lemma_rows
        dataset = @fulltext[Store::Indexer::LEMMA_TABLE]
        return dataset unless dataset.columns.include?(:tier)

        dataset.where(tier: Store::Indexer::GOLD_TIER)
      end

      def shelves(code)
        return [] unless @catalog.table_exists?(:dictionaries)

        rows = @catalog[:dictionaries].where(language: code).order(:slug).all
        census = census_entries(rows.map { |row| row.fetch(:id) })
        rows.map do |row|
          entries = census.fetch(row.fetch(:id)) do
            @catalog[:dictionary_entries].where(dictionary_id: row.fetch(:id), withdrawn: false).count
          end
          Shelf.new(slug: row.fetch(:slug), title: row.fetch(:title), entries: entries)
        end
      end

      # { dictionary id => live entries } off the dictionary census
      # (Store::DictionaryStats) — a shelf it lacks is counted live by the
      # caller. Counting Lewis & Short's entries live took a quarter of
      # the Latin card (2026-12-28).
      def census_entries(ids)
        return {} if ids.empty? || !@catalog.table_exists?(:dictionary_stats)

        @catalog[:dictionary_stats].where(dictionary_id: ids).select_hash(:dictionary_id, :entries)
      end

      # Verbatim upstream code OR catalog-side mapped tag, one count (never
      # doubled: the OR is over rows).
      def reflex_edges(code)
        return 0 unless reflexes?

        @catalog[:dictionary_reflexes]
          .where(Sequel.|({ lang_code: code }, { language: code }))
          .count
      end

      # The per-upstream-code breakdown of the mapped side: `language chu`
      # reports its edges arrive as "cu" (LANG_CODE_MAP) — shown under
      # --long so the join is honest.
      def edge_codes(code)
        return {} unless reflexes?

        @catalog[:dictionary_reflexes]
          .where(Sequel.|({ lang_code: code }, { language: code }))
          .group_and_count(:lang_code)
          .to_h { |row| [row.fetch(:lang_code), row.fetch(:count)] }
      end

      def sources_breakdown(code)
        unless stats?
          return live_documents
                 .join(:sources, id: :source_id)
                 .where(Sequel[:documents][:language] => code)
                 .group_and_count(Sequel[:sources][:slug])
                 .order(Sequel.desc(:count))
                 .to_h { |row| [row.fetch(:slug), row.fetch(:count)] }
        end

        @catalog[:source_stats_languages]
          .join(:sources, id: Sequel[:source_stats_languages][:source_id])
          .where(Sequel[:source_stats_languages][:language] => code)
          .where { documents >= 1 }
          .order(Sequel.desc(:documents))
          .select_hash(Sequel[:sources][:slug], Sequel[:source_stats_languages][:documents])
      end

      # {code => live document count} restricted to +slugs+ — the stats
      # shelf when it exists (P42-0), the live aggregate on a pre-019
      # catalog.
      def document_counts_for(slugs)
        if stats?
          @catalog[:source_stats_languages]
            .join(:sources, id: Sequel[:source_stats_languages][:source_id])
            .where(Sequel[:sources][:slug] => slugs)
            .where { documents >= 1 }
            .group(Sequel[:source_stats_languages][:language])
            .select(Sequel[:source_stats_languages][:language].as(:language),
                    Sequel.function(:sum, Sequel[:source_stats_languages][:documents]).as(:count))
            .to_h { |row| [row.fetch(:language), row.fetch(:count).to_i] }
        else
          live_documents
            .join(:sources, id: Sequel[:documents][:source_id])
            .where(Sequel[:sources][:slug] => slugs)
            .exclude(Sequel[:documents][:language] => nil)
            .group(Sequel[:documents][:language])
            .select(Sequel[:documents][:language].as(:language),
                    Sequel.function(:count).*.as(:count))
            .to_h { |row| [row.fetch(:language), row.fetch(:count)] }
        end
      end

      # {code => live dictionary entry count} restricted to +slugs+ — the
      # entry tables are shelf-bounded, so a live count is the P42-r2
      # posture, same as #shelves.
      def entry_counts_for(slugs)
        return {} unless @catalog.table_exists?(:dictionaries)

        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .join(:sources, id: Sequel[:dictionaries][:source_id])
          .where(Sequel[:sources][:slug] => slugs, Sequel[:dictionary_entries][:withdrawn] => false)
          .group(Sequel[:dictionaries][:language])
          .select(Sequel[:dictionaries][:language].as(:language),
                  Sequel.function(:count).*.as(:count))
          .to_h { |row| [row.fetch(:language), row.fetch(:count)] }
      end

      # Source slugs with a dictionary shelf in +code+.
      def shelf_source_slugs(code)
        return [] unless @catalog.table_exists?(:dictionaries)

        @catalog[:dictionaries]
          .join(:sources, id: Sequel[:dictionaries][:source_id])
          .where(Sequel[:dictionaries][:language] => code)
          .distinct
          .select_map(Sequel[:sources][:slug])
      end

      def live_documents
        @catalog[:documents].where(withdrawn: false)
      end

      # {code => live document count} across the corpus, for #held.
      def held_document_counts
        if stats?
          @catalog[:source_stats_languages]
            .where { documents >= 1 }
            .group(:language)
            .select(:language, Sequel.function(:sum, :documents).as(:count))
            .to_h { |row| [row.fetch(:language), row.fetch(:count).to_i] }
        else
          live_documents.exclude(language: nil).group_and_count(:language)
                        .to_h { |row| [row.fetch(:language), row.fetch(:count)] }
        end
      end

      def shelf_rows
        return [] unless @catalog.table_exists?(:dictionaries)

        @catalog[:dictionaries].order(:slug).map { |row| { language: row.fetch(:language), title: row.fetch(:title) } }
      end

      def lemma_index?
        !@fulltext.nil? && @fulltext.table_exists?(Store::Indexer::LEMMA_TABLE)
      end

      def reflexes?
        @catalog.table_exists?(:dictionary_reflexes)
      end
    end
  end
end
