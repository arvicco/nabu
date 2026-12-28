# frozen_string_literal: true

module Nabu
  module Store
    # P84-1 — the silver-lemma projection: streams the local-lemmas shelf
    # (Nabu::LemmaShelf — the enricher's non-derivable model output) into
    # passage_lemmas as tier-"silver" rows, riding the P26-0 tier machinery
    # unchanged (search --lemma labels silver hits and gold-scoped
    # consumers exclude them already).
    #
    # The pass is INSERT-IF-ABSENT at passage grain: a passage with ANY
    # existing lemma rows — gold annotation rows, an upstream-silver
    # source's rows, the equivalence tier, or an earlier run of this very
    # pass — is skipped whole. That one rule is simultaneously the
    # never-overwrite-gold guarantee, the idempotency proof, and the
    # ordering contract with the annotation pass (which always runs
    # first). Derived-of-derived like everything fulltext-side: a pure
    # function of shelf + catalog, so it survives `nabu rebuild` by
    # construction and re-applies after a source's incremental refresh
    # strips its slice.
    #
    # == The epigraphy mitigation (the P79-4 trial's 75% band)
    #
    # Stanza's worst error class on EDR/EDH is invented proper-name
    # nominatives. For sources declared `lemma_dictionary_filter: true`
    # in sources.yml, a silver lemma is kept only when the language's
    # reference dictionary attests it (folded headword match — Lewis-Short
    # for Latin) OR it folds identically to one of its own surface forms
    # (identity is harmless: surface search already reaches it). No
    # dictionary rows loaded = no filtering — dropping everything
    # unconfirmed would be dishonest, so the filter degrades to a no-op.
    # The filter is index-time POLICY over raw shelf tokens: re-indexing
    # with a different rule never costs model compute again.
    #
    # == Licensed lanes (the asserting source)
    #
    # A lane whose lemmas come from a licensed resource stamps its records
    # with that resource's class (the Classical Syriac lane: SEDRA, CC
    # BY-NC 4.0, "nc"). Such a record's rows name the resource as the
    # source that asserted them — passage_lemmas.layer_source_id, the
    # column of the lemma layers (Store::LemmaLayers) — and the resource is
    # recorded among the index's layers, so every licence-aware reader
    # (Query::LemmaLayers) reads them by the stricter of the passage's and
    # the resource's class: one mechanism for every row asserted by a
    # source other than the passage's. The worker a record names maps to
    # its resource in ASSERTING_SOURCES. A licensed record is NOT projected
    # (counted skipped_licence) when nothing can carry its class: the
    # worker maps to no source, the source has no catalog row, its catalog
    # class is looser than the record's, or the lemma table predates the
    # column (a file built before the layers, until the full rebuild) —
    # an unnamed row would read as the open passage's own.
    module SilverLemmaIndexer
      TIER = "silver"
      BATCH = 1_000

      # Licensed workers → the catalog source whose release they read
      # (script/sedra_lemma_worker.rb announces worker "sedra", SEDRA's nc;
      # script/actib_lemma_worker.rb worker "actib", ACTib's attribution —
      # its tags are what the Classical Tibetan lane lays on the open Derge
      # Kangyur).
      ASSERTING_SOURCES = { "sedra" => "sedra", "actib" => "actib" }.freeze

      # The confirmation dictionary per language lane (see class note).
      DICTIONARY_SLUGS = { "lat" => %w[lewis-short] }.freeze

      # What one apply did. passages_indexed counts passages that gained
      # rows; skipped_covered = already lemma-covered (any tier);
      # skipped_missing = urn absent or withdrawn (either level);
      # skipped_mismatch = passage language drifted from the shelf claim;
      # filtered_lemmas = distinct lemmas the dictionary filter dropped;
      # skipped_licence = licensed records nothing could name (class note).
      Result = Data.define(:passages_indexed, :rows_inserted, :skipped_covered,
                           :skipped_missing, :skipped_mismatch, :filtered_lemmas, :skipped_licence)

      module_function

      # Apply the shelf to passage_lemmas. +urns+ (a Set, optional) scopes
      # the pass to one source's slice (the refresh_source! path);
      # +dictionary_filter_slugs+ names the sources under the epigraphy
      # filter; +update_frequencies+ folds the inserted rows into
      # lemma_frequencies (callers that rebuild or delta the table
      # themselves pass false).
      def apply!(catalog:, fulltext:, shelf:, urns: nil, dictionary_filter_slugs: [],
                 update_frequencies: false, progress: nil)
        counts = Hash.new(0)
        frequencies = Hash.new(0)
        forms = forms_tally(fulltext, update_frequencies)
        asserting = asserting_resolver(catalog, fulltext)
        shelf.languages.each do |language|
          dictionary = dictionary_folded(catalog, language, dictionary_filter_slugs)
          each_batch(shelf, language, urns) do |batch|
            apply_batch(catalog, fulltext, batch, asserting: asserting,
                                                  counts: counts, frequencies: frequencies, forms: forms,
                                                  dictionary: dictionary, filter_slugs: dictionary_filter_slugs)
            LemmaForms.flush!(fulltext, forms) if forms
            progress&.load_tick(counts[:passages_indexed], 0)
          end
        end
        upsert_frequencies(fulltext, frequencies) if update_frequencies
        LemmaForms.flush!(fulltext, forms, at: 0) if forms
        result(counts)
      end

      # P87-2: apply from the PROJECTION CACHE — the fold/group work was
      # done once at cache build; this pass only resolves urns, checks
      # coverage, applies the dictionary filter (a set lookup over the
      # cached folded values + the precomputed identity bit) and inserts.
      # Row-identical to apply! by test pin.
      def apply_cached!(catalog:, fulltext:, cache:, dictionary_filter_slugs: [],
                        update_frequencies: false, progress: nil)
        counts = Hash.new(0)
        frequencies = Hash.new(0)
        forms = forms_tally(fulltext, update_frequencies)
        dictionaries = {}
        asserting = asserting_resolver(catalog, fulltext)
        cache.each_urn_batch do |rows|
          apply_cached_batch(catalog, fulltext, rows, asserting: asserting,
                                                      counts: counts, frequencies: frequencies, forms: forms,
                                                      dictionaries: dictionaries, filter_slugs: dictionary_filter_slugs)
          LemmaForms.flush!(fulltext, forms) if forms
          progress&.load_tick(counts[:passages_indexed], 0)
        end
        upsert_frequencies(fulltext, frequencies) if update_frequencies
        LemmaForms.flush!(fulltext, forms, at: 0) if forms
        result(counts)
      end

      def result(counts)
        Result.new(passages_indexed: counts[:passages_indexed], rows_inserted: counts[:rows_inserted],
                   skipped_covered: counts[:skipped_covered], skipped_missing: counts[:skipped_missing],
                   skipped_mismatch: counts[:skipped_mismatch], filtered_lemmas: counts[:filtered_lemmas],
                   skipped_licence: counts[:skipped_licence])
      end

      # { [worker, licence class] => the asserting source's catalog id, or
      # nil when nothing can carry the class } (class note), memoized.
      def asserting_resolver(catalog, fulltext)
        column = LemmaLayers.column?(fulltext)
        Hash.new do |memo, (worker, klass)|
          slug = ASSERTING_SOURCES[worker]
          row = (catalog[:sources].where(slug: slug).select(:id, :license_class).first if column && slug)
          memo[[worker, klass]] = (row[:id] if row && licence_rank(row[:license_class]) >= licence_rank(klass))
        end
      end

      # Restriction rank of a licence class (Validation's list runs least
      # to most restricted; an unknown class ranks most restricted).
      def licence_rank(klass)
        Model::Validation::LICENSE_CLASSES.index(klass) || Model::Validation::LICENSE_CLASSES.size
      end

      # A record's asserting source: [:own, nil] for an unlicensed record
      # (the passage's own row), [:named, id] for a licensed one that can
      # be named, [:refused, nil] for one that cannot.
      def assert_by(asserting, worker, klass)
        return [:own, nil] if klass.nil?

        id = asserting[[worker, klass]]
        id ? [:named, id] : [:refused, nil]
      end

      def apply_cached_batch(catalog, fulltext, rows, asserting:, counts:, frequencies:, forms:, dictionaries:,
                             filter_slugs:)
        by_urn = rows.group_by { |row| row[:urn] }
        urns = by_urn.keys
        covered = covered_urns(catalog, fulltext, urns)
        live = live_passages_for_urns(catalog, urns)
        insert_rows = []
        by_urn.each do |urn, cache_rows|
          next counts[:skipped_covered] += 1 if covered.include?(urn)

          passage = live[urn]
          next counts[:skipped_missing] += 1 if passage.nil?

          language = cache_rows.first[:language]
          next counts[:skipped_mismatch] += 1 if passage[:language] != language

          verdict, layer_id = assert_by(asserting, cache_rows.first[:worker], cache_rows.first[:license_class])
          next counts[:skipped_licence] += 1 if verdict == :refused

          filter = if filter_slugs.include?(passage[:slug])
                     dictionaries.fetch(language) do
                       dictionaries[language] = dictionary_folded(catalog, language, filter_slugs)
                     end
                   end
          kept = cache_rows.filter_map do |row|
            if filter && !filter.include?(row[:lemma_folded]) && row[:identity].zero?
              counts[:filtered_lemmas] += 1
              next
            end
            { lemma_folded: row[:lemma_folded], lemma_raw: row[:lemma_raw],
              passage_id: passage[:passage_id], language: row[:language],
              surface_forms: row[:surface_forms], tier: TIER, tokens: row[:tokens],
              LemmaLayers::COLUMN => layer_id }
          end
          next if kept.empty?

          counts[:passages_indexed] += 1
          counts[:rows_inserted] += kept.size
          kept.each { |row| tally_row(frequencies, forms, row) }
          insert_rows.concat(kept)
        end
        insert!(fulltext, insert_rows)
      end

      # { urn => { passage_id:, language:, slug: } } for LIVE passages, by
      # bare urn list (the cache path's twin of live_passages_by_urn).
      def live_passages_for_urns(catalog, urns)
        catalog[:passages]
          .join(:documents, id: :document_id)
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:passages][:urn] => urns,
                 Sequel[:passages][:withdrawn] => false,
                 Sequel[:documents][:withdrawn] => false)
          .select(Sequel[:passages][:id].as(:passage_id), Sequel[:passages][:urn],
                  Sequel[:passages][:language], Sequel[:sources][:slug].as(:slug))
          .to_hash(:urn)
      end

      def each_batch(shelf, language, urns)
        batch = []
        shelf.each_record(language: language) do |record|
          next if urns && !urns.include?(record.urn)

          batch << record
          if batch.size >= BATCH
            yield batch
            batch = []
          end
        end
        yield batch unless batch.empty?
      end

      def apply_batch(catalog, fulltext, batch, asserting:, counts:, frequencies:, forms:, dictionary:,
                      filter_slugs:)
        covered = covered_urns(catalog, fulltext, batch.map(&:urn))
        live = live_passages_by_urn(catalog, batch)
        rows = []
        batch.each do |record|
          next counts[:skipped_covered] += 1 if covered.include?(record.urn)

          passage = live[record.urn]
          next counts[:skipped_missing] += 1 if passage.nil?
          next counts[:skipped_mismatch] += 1 if passage[:language] != record.language

          verdict, layer_id = assert_by(asserting, record.model, record.license_class)
          next counts[:skipped_licence] += 1 if verdict == :refused

          filter = dictionary if filter_slugs.include?(passage[:slug])
          record_rows = silver_rows(record, passage, dictionary: filter, counts: counts, layer_id: layer_id)
          next if record_rows.empty?

          counts[:passages_indexed] += 1
          counts[:rows_inserted] += record_rows.size
          record_rows.each { |row| tally_row(frequencies, forms, row) }
          rows.concat(record_rows)
        end
        insert!(fulltext, rows)
      end

      # The rows into passage_lemmas, in one transaction; a table built
      # before the tokens column takes them without it, one built before
      # the asserting-source column without that (it then holds no named
      # row: assert_by refuses them) — the Indexer's feature detects. The
      # asserting sources named are recorded among the index's layers.
      def insert!(fulltext, rows)
        rows.each { |row| row.delete(:tokens) } unless Indexer.lemma_tokens_column?(fulltext)
        column = LemmaLayers.column?(fulltext)
        rows.each { |row| row.delete(LemmaLayers::COLUMN) } unless column
        named = column ? rows.filter_map { |row| row[LemmaLayers::COLUMN] }.uniq : []
        fulltext.transaction do
          rows.each_slice(BATCH) { |slice| fulltext[Indexer::LEMMA_TABLE].multi_insert(slice) }
          unless named.empty?
            LemmaLayers.create_table(fulltext)
            named.each { |id| fulltext[LemmaLayers::LAYERS_TABLE].insert_conflict(:ignore).insert(source_id: id) }
          end
        end
      end

      # The +urns+ that already hold ANY lemma rows (the insert-if-absent
      # guard), through the passage_id B-tree. The table keys by passage
      # id, so the urns resolve through the catalog first — EVERY passage,
      # withdrawn included, so a lingering row of a since-withdrawn passage
      # reads covered. A retired v1 table refuses (Indexer.require_v2_lemmas!).
      def covered_urns(catalog, fulltext, urns)
        Indexer.require_v2_lemmas!(fulltext)
        lemmas = fulltext[Indexer::LEMMA_TABLE]
        by_id = catalog[:passages].where(urn: urns).select_hash(:id, :urn)
        lemmas.where(passage_id: by_id.keys).distinct.select_map(:passage_id).to_set { |id| by_id.fetch(id) }
      end

      # { urn => { passage_id:, language:, slug: } } for the LIVE passages
      # of +batch+ (the two-level visibility rule: passage AND document).
      def live_passages_by_urn(catalog, batch)
        catalog[:passages]
          .join(:documents, id: :document_id)
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:passages][:urn] => batch.map(&:urn),
                 Sequel[:passages][:withdrawn] => false,
                 Sequel[:documents][:withdrawn] => false)
          .select(Sequel[:passages][:id].as(:passage_id), Sequel[:passages][:urn],
                  Sequel[:passages][:language], Sequel[:sources][:slug].as(:slug))
          .to_hash(:urn)
      end

      # One record's tier-silver rows: group tokens by FOLDED lemma
      # (LemmaKeys.fold — the same fold-both-sides contract as the
      # annotation pass), one row per (passage, folded lemma), distinct
      # surface forms in first-seen order. Lemma-less tokens contribute
      # nothing; the dictionary filter (when armed) drops unattested
      # non-identity lemmas.
      def silver_rows(record, passage, dictionary:, counts:, layer_id: nil)
        grouped = group_tokens(record)
        grouped.filter_map do |folded, entry|
          if dictionary && !dictionary.include?(folded) && !identity_lemma?(folded, entry, record.language)
            counts[:filtered_lemmas] += 1
            next
          end
          { lemma_folded: folded, lemma_raw: entry[:raw], passage_id: passage[:passage_id],
            language: record.language, surface_forms: entry[:forms].join(", "), tier: TIER,
            tokens: entry[:tokens], LemmaLayers::COLUMN => layer_id }
        end
      end

      def group_tokens(record)
        record.tokens.each_with_object({}) do |(form, lemma, _upos), grouped|
          next if lemma.nil? || lemma.empty?

          folded = LemmaKeys.fold(lemma, language: record.language)
          entry = grouped[folded] ||= { raw: lemma, forms: [], tokens: 0 }
          entry[:tokens] += 1 if Indexer.word_token?(lemma)
          entry[:forms] << form if form && !form.empty? && !entry[:forms].include?(form)
        end
      end

      # A lemma that folds identically to one of its own surface forms:
      # surface search already reaches it, so keeping it risks nothing.
      def identity_lemma?(folded, entry, language)
        entry[:forms].any? { |form| LemmaKeys.fold(form, language: language) == folded }
      end

      # The folded headword set confirming lemmas for +language+, or nil
      # when the filter is unarmed (no flagged sources) or unconfirmable
      # (no dictionary rows — the honest no-op).
      def dictionary_folded(catalog, language, filter_slugs)
        return nil if filter_slugs.empty?

        slugs = DICTIONARY_SLUGS[language]
        return nil if slugs.nil? || !catalog.table_exists?(:dictionary_entries)

        set = catalog[:dictionary_entries]
              .join(:dictionaries, id: :dictionary_id)
              .where(Sequel[:dictionaries][:slug] => slugs,
                     Sequel[:dictionary_entries][:withdrawn] => false)
              .select_map(:headword_folded).to_set
        set.empty? ? nil : set
      end

      # The surface-form increments (Store::LemmaForms) ride the frequency
      # switch: a caller that deltas the census itself (the sync slice)
      # deltas the forms too. nil when off or the table is absent.
      def forms_tally(fulltext, update_frequencies)
        Hash.new(0) if update_frequencies && LemmaForms.available?(fulltext)
      end

      def tally_row(frequencies, forms, row)
        frequencies[[row[:lemma_folded], row[:language]]] += 1
        LemmaForms.add_row!(forms, row) if forms
      end

      def upsert_frequencies(fulltext, frequencies)
        return if frequencies.empty?

        LemmaFrequencies.create_table!(fulltext) unless fulltext.table_exists?(LemmaFrequencies::TABLE)
        fulltext.transaction do
          counts = frequencies.to_h { |(folded, language), count| [[folded, language, TIER], count] }
          LemmaFrequencies.add_counts!(fulltext, counts)
        end
      end
    end
  end
end
