# frozen_string_literal: true

# Nabu::Query::LemmaSearch — the date order's early end. A partial of
# lib/nabu/query/lemma_search.rb, which loads it.
module Nabu
  module Query
    class LemmaSearch
      # == The early end: the earliest attestations without the whole lemma
      #
      # The date order (#dated_page) reads every attestation of the lemma
      # and dates every document of every source holding it, to serve five
      # passages and one count: `lemma sum --lang lat --earliest 5` read
      # 977,000 postings and dated 367,000 documents (2.2–2.7 s on the live
      # library, 2026-12-30). The lemma rollup (Store::LemmaRollup) already
      # knows, per source, the centuries the lemma stands in and the
      # attestations of its undated documents. So where the rollup covers
      # the lemma (LemmaDocuments#sources) and every filter is answered at
      # the source's grain, the page is read from the early end:
      #
      # - the centuries holding the lemma come off the rollup, oldest
      #   first, with the sources holding it in each, beside the documents
      #   of the attestations the rollup does not count (the equivalence
      #   tier: few, read whole);
      # - a source's documents are dated when its first century is reached
      #   (a floor each, LemmaDocuments#century_floors, then the exact
      #   century of those that can fall in the century at hand), and a
      #   century's documents are served in the order #dated_page serves
      #   them (LemmaDocuments#date_slices); their attesting passages are
      #   probed on the postings index by each document's run of passage
      #   ids, never the lemma's whole range;
      # - the undated count is the rollup's undated attestations of the
      #   sources whose passages need no judging (#note_decided_documents'
      #   rule), plus the passages that do — those of the edition-copy
      #   sources' undated documents and those of the other tiers — judged
      #   through the catalog as #count_undated judges them.
      #
      # The read then grows with the early sources, not with the lemma.
      # It rests on the rollup being current (as the lemma card does): a
      # sync refreshes its source's rows, and a builder that moves dates
      # re-derives the rollup in the same refresh. Where the walk runs out
      # of dated centuries before the page is full, a filter is not of the
      # source's grain, a licence layer screens the postings, or the lemma
      # folds to more than one key (the rollup counts a row per key, the
      # count a passage once), the whole read (#dated_page) answers.
      # Pinned against it by test; on the live library the two print the
      # same answer for sum, καί, fero and res.

      # The document filters the early end cannot answer per source.
      EARLY_DOCUMENT_FILTERS = %i[from to place facets script within date_basis lect_target loans lect_pairs].freeze

      private

      # The date-ordered page read from the early end, or nil where the
      # whole read must answer (class note).
      def early_dated_page(variants, filters, limit:, gold_only:, token_filter:)
        return nil unless early_end?(variants, filters)

        languages = filters[:lang] && Nabu::Query::LanguageAliases.variants(filters[:lang])
        sources = documents_scope.sources(variants, languages: languages, gold_only: gold_only) or return nil
        early = EarlyEnd.new(search: self, scope: documents_scope, catalog: @catalog, fulltext: @fulltext,
                             variants: variants, languages: languages,
                             filters: filters, gold_only: gold_only,
                             sources: early_sources(sources, filters))
        hits = early.hits(limit) do |ids, tiers, budget|
          dated_hits(variants, ids, filters, limit: budget, tiers: tiers,
                                             token_filter: token_filter,
                                             gold_only: gold_only)
        end
        return nil if hits.nil?

        @undated_count = early.undated_count(edition_copy_sources) { |ids| visible_count(ids, filters) }
        attach_glosses(hits)
      end

      def early_end?(variants, filters)
        variants.size == 1 && tier_column? && postings_index? && @layer_screen.nil? && @lift.nil? &&
          document_grain_only?(filters) && EARLY_DOCUMENT_FILTERS.none? { |key| filters[key] }
      end

      # The rollup's sources whose documents the filters let through (each
      # judged at the source's grain: one document is enough).
      def early_sources(source_ids, filters)
        source_ids.select do |id|
          visible_documents(**filters).where(Sequel[:documents][:source_id] => id).select(1).first
        end
      end

      # A passage's tier among several: the ranked first (#posting_tiers'
      # rule), then the least of the others.
      def best_tier(tiers)
        tiers.min_by { |tier| [TIER_RANK.fetch(tier, TIER_RANK.size), tier] }
      end

      # The walk's state for one run (LemmaSearch class note, "The early end").
      class EarlyEnd
        # const: engine knob — id gap under which two documents' runs are probed as one range
        MERGE_GAP = 2_000

        def initialize(search:, scope:, catalog:, fulltext:, variants:, languages:, filters:, gold_only:, sources:)
          @search = search
          @scope = scope
          @catalog = catalog
          @fulltext = fulltext
          @variants = variants
          @languages = languages
          @filters = filters
          @gold_only = gold_only
          @sources = sources
          @grades = gold_only ? [Store::Indexer::GOLD_TIER] : LemmaDocuments::ROLLUP_TIERS
        end

        # The first +limit+ hits, oldest first, each with its date — the
        # block judges one slice's candidates (ids in order, their tiers,
        # the hits still wanted) as #dated_hits does — or nil when the
        # dated centuries run out first.
        def hits(limit)
          found = []
          cells = century_cells
          others = other_documents
          centuries = (cells.keys + others.values.compact).uniq.sort
          floors = {}
          dated = {}
          loaded = []
          centuries.each do |century|
            (cells.fetch(century, []) - loaded).each do |source|
              loaded << source
              floors.merge!(@scope.century_floors(@scope.documents([source], @filters)))
            end
            date_up_to(century, floors, dated)
            group = dated.select { |_, value| value == century }.keys
            group |= others.select { |_, value| value == century }.keys
            next if group.empty?

            @scope.date_slices(group, size: DATE_SLICE, centuries: group.to_h { |id| [id, century] }).each do |chunk|
              dates = chunk.to_h { |date| [date.document_id, date] }
              ids, tiers, document_of = attestations(chunk.map(&:document_id))
              yield(ids, tiers, limit - found.size).each do |id, hit|
                found << hit.with(date: dates.fetch(document_of.fetch(id)))
              end
              return found if found.size >= limit
            end
          end
          nil
        end

        # The attesting passages of the undated documents under the
        # filters: the rollup's count where no passage needs judging, the
        # block's (the catalog's) count of those that do.
        def undated_count(copy_slugs)
          copies = @catalog[:sources].where(slug: copy_slugs, id: @sources).select_map(:id)
          counted = rollup.where(century: nil, source_id: @sources - copies).sum(:occurrences).to_i
          judged = copies.flat_map { |source| undated_attestations(source) }
          judged |= other_passages.filter_map do |id, document|
            id if @others_undated.include?(document) && !rollup_tier?(id)
          end
          counted + yield(judged.uniq)
        end

        private

        def rollup
          dataset = @catalog[Store::LemmaRollup::LEMMA_TABLE].where(lemma: @variants, grade: @grades,
                                                                    source_id: @sources)
          @languages ? dataset.where(language: @languages) : dataset
        end

        # { century => [source ids] } of the rollup's dated cells.
        def century_cells
          rollup.exclude(century: nil).distinct.select_map(%i[century source_id])
                .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
        end

        # Dates every loaded document whose floor reaches +century+.
        def date_up_to(century, floors, dated)
          due = floors.select { |_, floor| floor <= century }.keys
          return if due.empty?

          due.each { |id| floors.delete(id) }
          centuries = @scope.centuries(due)
          due.each { |id| dated[id] = centuries[id] }
        end

        # The postings of the tiers the rollup does not count, as
        # { passage id => document id } for those in documents the
        # filters let through.
        def other_passages
          @other_passages ||= begin
            ids = other_tier_ids
            visible = @scope.documents_of(ids, @filters).to_set
            ids.each_slice(LemmaDocuments::DOCUMENT_SLICE).with_object({}) do |slice, map|
              @catalog[:passages].where(id: slice).select_map(%i[id document_id]).each do |id, document|
                map[id] = document if visible.include?(document)
              end
            end
          end
        end

        # { document id => century or nil } for the documents of
        # #other_passages; the undated ones are kept for the count.
        def other_documents
          documents = other_passages.values.uniq
          centuries = @scope.centuries(documents)
          @others_undated = documents.reject { |id| centuries.key?(id) }.to_set
          documents.to_h { |id| [id, centuries[id]] }
        end

        def other_tier_ids = other_tiers.keys

        # { passage id => [tiers] } of the postings of the tiers the rollup
        # does not count, in the languages read.
        def other_tiers
          @other_tiers ||= begin
            conditions = [{ tier: Store::Indexer::EQUIVALENCE_TIER }] + @search.send(:other_tier_ranges)
            rows = if @gold_only
                     []
                   else
                     conditions.flat_map do |condition|
                       postings.where(condition).select_map(%i[passage_id language tier])
                     end
                   end
            rows.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |(id, language, tier), map|
              map[id] << tier if language_ok?(language)
            end
          end
        end

        def rollup_tier?(id)
          postings.where(tier: @grades, passage_id: id).select(1).first
        end

        def postings = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: @variants)

        def language_ok?(language) = @languages.nil? || @languages.include?(language)

        # The attesting passages of an edition-copy source's undated
        # documents (every tier: #count_undated judges them all).
        def undated_attestations(source)
          documents = @scope.documents([source], @filters)
          floors = @scope.century_floors(documents)
          ids, = attestations(documents.reject { |id| floors.key?(id) })
          ids
        end

        # [ids in document order then passage order, { id => tier },
        # { id => document }] of the attesting passages of +documents+:
        # the rollup's tiers probed on the postings index over the
        # documents' runs of ids (runs closer than MERGE_GAP read as one
        # range, the ids between them dropped), the other tiers taken from
        # #other_passages, which holds them all.
        def attestations(documents)
          position = documents.each_with_index.to_h
          tiers = Hash.new { |hash, key| hash[key] = [] }
          document_of = {}
          runs = runs(documents).sort_by { |_, low, _| low }
          merged(runs).each do |range|
            probe(range).each do |id, tier|
              document = run_document(runs, id) or next
              tiers[id] << tier
              document_of[id] = document
            end
          end
          other_tiers.each do |id, list|
            document = other_passages[id]
            next unless document && position.key?(document)

            tiers[id].concat(list)
            document_of[id] = document
          end
          best = tiers.transform_values { |list| @search.send(:best_tier, list) }
          [best.keys.sort_by { |id| [position.fetch(document_of.fetch(id)), id] }, best, document_of]
        end

        def merged(runs)
          runs.each_with_object([]) do |(_, low, high), ranges|
            if ranges.any? && low - ranges.last.last <= MERGE_GAP
              ranges[-1] = (ranges.last.first..[high, ranges.last.last].max)
            else
              ranges << (low..high)
            end
          end
        end

        # The document whose run holds +id+, or nil (+runs+ sorted by low).
        def run_document(runs, id)
          index = runs.bsearch_index { |_, _, high| high >= id } or return nil
          document, low, = runs[index]
          document if low <= id
        end

        # [document, lowest id, highest id] per document; a document whose
        # ids interleave with another's is probed id by id.
        def runs(documents)
          documents.each_slice(LemmaDocuments::DOCUMENT_SLICE).flat_map do |slice|
            @catalog[:passages].where(document_id: slice).group(:document_id)
                               .select(:document_id, Sequel.function(:min, :id).as(:low),
                                       Sequel.function(:max, :id).as(:high), Sequel.function(:count, :id).as(:n))
                               .flat_map do |row|
              if row[:high] - row[:low] + 1 == row[:n]
                [[row[:document_id], row[:low], row[:high]]]
              else
                @catalog[:passages].where(document_id: row[:document_id]).select_map(:id)
                                   .map { |id| [row[:document_id], id, id] }
              end
            end
          end
        end

        def probe(range)
          @grades.flat_map do |tier|
            postings.where(tier: tier, passage_id: range).select_map(%i[passage_id language])
                    .filter_map { |id, language| [id, tier] if language_ok?(language) }
          end
        end
      end
    end
  end
end
