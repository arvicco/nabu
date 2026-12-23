# frozen_string_literal: true

require_relative "catalog_join"
require_relative "language_aliases"
require_relative "../store/indexer"
require_relative "../store/lemma_rollup"
require_relative "date_basis"
require_relative "../timeline"

module Nabu
  module Query
    # The document-first read behind a lemma search under document filters
    # (a date window, --date-basis, --place, --kind, a document facet,
    # --lect, --script, --within) and behind the date order (`search
    # --lemma … --sort date`, `lemma FORM --earliest N`).
    #
    # == Why document-first (measured on the live library, 2026-12-23)
    #
    # The lemma index (fulltext.sqlite3) holds passage ids and no
    # document; dates, places and kinds hang off documents in the catalog.
    # Mapping a lemma's attestations to their documents one passage at a
    # time is a primary-key read of the passages table, whose rows carry
    # the text and the annotations: 0.7–1.0 s warm (up to 2.8 s cold) for
    # the 53,000–70,000 Greek attestations of ἀνήρ, θεός, λόγος, πόλις on
    # the 181 GB catalog. The other way round costs 0.15–0.3 s for the same
    # lemmas under a date window, the count included: the lemma rollup
    # (Store::LemmaRollup) names the few sources holding the lemma, the
    # documents of those sources are filtered at document grain (the
    # source-id index, then one correlated read of each document's axis
    # rows), and the surviving documents' passage ids come off the covering
    # (document_id, sequence) index — never the passage rows. Intersected
    # with the lemma's attestation ids (one read of the lemma postings
    # index), that is the candidate set; only the page's passages are then
    # read for their text, through the full catalog filter. (Measured
    # 2026-12-23; the passage-language trap CatalogJoin::IdListProbes
    # notes cost far more than either order — 3.5 s for λόγος, 8 s for
    # λέγω — before it was closed.)
    #
    # The rollup is trusted only when it covers the lemma: the sum of its
    # attestations for the folded forms must equal the lemma index's row
    # count for the same forms, languages and tiers (both are one indexed
    # read). Otherwise — no rollup, an unbuilt one, or one a sync has not
    # yet refreshed — #sources answers nil and the caller takes the
    # passage-by-passage walk, which is slower and always right.
    #
    # == The date order
    #
    # A document's century is the lemma card's: Store::LemmaRollup's
    # envelope midpoint, read through the rollup's own SQL for the
    # documents at hand, so `lemma --earliest` begins in the century the
    # card names first. Within a century, documents order by their
    # primary dated row (DateBasis's rule — the row `nabu show` renders,
    # whose bounds and class each hit prints), then by id; passages by id.
    # A document the timeline does not date sorts after every dated one.
    class LemmaDocuments
      include CatalogJoin

      # One document's place in the date order: the rollup century (nil =
      # undated), and the primary dated row's bounds and class for display.
      DocumentDate = Data.define(:document_id, :century, :not_before, :not_after, :date_class) do
        def dated? = !century.nil?

        def span = Nabu::Timeline.format_span(not_before, not_after)
      end

      # The tiers the rollup counts (the equivalence tier is not an
      # attestation and stays out of it).
      ROLLUP_TIERS = Store::LemmaRollup::GRADES

      # const: engine knob — document ids per catalog read (well under
      # SQLite's bound-variable limit)
      DOCUMENT_SLICE = 2_000

      def initialize(catalog:, fulltext:)
        @catalog = catalog
        @fulltext = fulltext
      end

      # The source ids holding +variants+ (folded lemma keys) in
      # +languages+ (stored codes, nil = every language) under the rollup
      # tiers — gold only when +gold_only+ — or nil when the rollup does not
      # cover the lemma (class note).
      def sources(variants, languages:, gold_only:)
        return nil unless @catalog.table_exists?(Store::LemmaRollup::LEMMA_TABLE)

        tiers = gold_only ? [Store::Indexer::GOLD_TIER] : ROLLUP_TIERS
        rollup = @catalog[Store::LemmaRollup::LEMMA_TABLE].where(lemma: variants, grade: tiers)
        rollup = rollup.where(language: languages) if languages
        index = @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants, tier: tiers)
        index = index.where(language: languages) if languages
        return nil unless rollup.sum(:occurrences).to_i == index.count

        rollup.distinct.select_map(:source_id)
      end

      # The ids of the live documents of +source_ids+ passing the
      # document-grain conjuncts of +filters+ (CatalogJoin#visible_documents).
      def documents(source_ids, filters)
        return [] if source_ids.empty?

        visible_documents(**filters).where(Sequel[:documents][:source_id] => source_ids)
                                    .select_map(Sequel[:documents][:id])
      end

      # The documents of +passage_ids+ that pass the document-grain
      # conjuncts — a primary-key read per passage, for the few
      # attestations the rollup does not count (the equivalence tier).
      def documents_of(passage_ids, filters)
        return [] if passage_ids.empty?

        passage_ids.each_slice(DOCUMENT_SLICE).flat_map do |slice|
          visible_documents(**filters)
            .where(Sequel[:documents][:id] => @catalog[:passages].where(id: slice).select(:document_id))
            .select_map(Sequel[:documents][:id])
        end.uniq
      end

      # { passage_id => document_id } for the passages of +document_ids+
      # that are in +wanted+ (a Set of passage ids) — read off the covering
      # (document_id, sequence) index, never the passage rows.
      # One row per document with its ids comma-joined (group_concat over
      # the same index range): a row per passage would allocate a Ruby hash
      # for each of hundreds of thousands of passages, which measured slower
      # than the index read itself.
      def passages_in(document_ids, wanted)
        document_ids.each_slice(DOCUMENT_SLICE).with_object({}) do |slice, found|
          @catalog[:passages].where(document_id: slice).group(:document_id)
                             .select(:document_id, Sequel.function(:group_concat, :id).as(:ids))
                             .each do |row|
            row[:ids].to_s.split(",").each do |text|
              id = text.to_i
              found[id] = row[:document_id] if wanted.include?(id)
            end
          end
        end
      end

      # +document_ids+ as DocumentDate values in the date order (class
      # note): the dated ones first, oldest first, then the undated ones.
      def in_date_order(document_ids)
        centuries = {}
        document_ids.each_slice(DOCUMENT_SLICE) do |slice|
          Store::LemmaRollup.document_dates(@catalog).where(document_id: slice).each do |row|
            centuries[row[:document_id]] = row[:century]
          end
        end
        primary = document_ids.each_slice(DOCUMENT_SLICE).with_object({}) do |slice, rows|
          rows.merge!(primary_rows(slice))
        end
        dates = document_ids.map { |id| document_date(id, centuries[id], primary[id]) }
        dated, undated = dates.partition(&:dated?)
        dated.sort_by { |date| [date.century, date.not_before || date.not_after || 0, date.document_id] } +
          undated.sort_by(&:document_id)
      end

      private

      # { document_id => its primary dated row } — document grain, at least
      # one bound, the least (DateBasis.rank, coalesce(not_before,
      # not_after), id): the DateBasis class note's rule.
      def primary_rows(document_ids)
        @catalog[:document_axes].where(document_id: document_ids, passage_seq_from: nil)
                                .where(Sequel.|(Sequel.~(not_before: nil), Sequel.~(not_after: nil)))
                                .select(:document_id, :id, :not_before, :not_after, :date_class, :axis_source)
                                .all.group_by { |row| row[:document_id] }
                                    .transform_values do |rows|
                                      rows.min_by do |row|
                                        [DateBasis.rank(row), row[:not_before] || row[:not_after], row[:id]]
                                      end
                                    end
      end

      def document_date(id, century, row)
        DocumentDate.new(document_id: id, century: century, not_before: row&.dig(:not_before),
                         not_after: row&.dig(:not_after), date_class: row && (row[:date_class] || DateBasis::ARTIFACT))
      end
    end
  end
end
