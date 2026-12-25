# frozen_string_literal: true

require_relative "../dpd_forms"
require_relative "../normalize"

module Nabu
  module Store
    # The second Pāli lemma layer (Store::LemmaLayers): the Digital Pāḷi
    # Dictionary's form lookup (Nabu::DpdForms) laid on the held tipitaka-lk
    # Pāli — the Buddha Jayanti Tipiṭaka, its aṭṭhakathā and the
    # Visuddhimagga in Sinhala script, which no other lemma source covers.
    #
    # Every word of a live tipitaka-lk Pāli passage is matched exactly
    # against DPD's form table; every candidate lemma of an ambiguous form
    # is kept, and a form DPD lists only as a compound lays the headwords
    # of every part of every split. One row per (passage, folded lemma),
    # tier silver (automatic, no context read), the surface forms the HELD
    # words, and layer_source_id = dpd: a row's licence is the stricter of
    # the passage's and DPD's (CC BY-NC-SA 4.0, "nc"), so the lookup never
    # publishes as the passage's own (Query::LemmaLayers). The rows carry
    # no ambiguity mark — the lemma table has no column for one; the
    # projection's census counts the ambiguous words.
    #
    # Derived: a pure function of the held passages and the form table the
    # dpd fetch cuts from its pinned release (canonical/dpd/forms/), laid
    # by the full index rebuild and again on a tipitaka-lk slice refresh.
    # The whole held Pāli (232,051 passages, 6,093,789 words) is one table
    # load (≈9 s, 1,183,996 forms; the process peaked at 1.7 GB resident)
    # and ≈95 s of lookup, laying ≈6.7 million rows — measured 2026-12-25.
    # Without the table (dpd synced before the form table existed) the
    # layer lays nothing.
    module DpdFormLayer
      PAGE = 2_000

      module_function

      # LemmaLayers' projection contract: lay +layer+ (dir = canonical/dpd)
      # on the target's live passages in the layer's language (only +ids+
      # when given); returns a LemmaLayers::Result.
      def apply!(catalog:, fulltext:, layer:, source_id:, target_id:, ids: nil, progress: nil)
        path = DpdForms.table_path(layer.dir)
        return LemmaLayers::Result.new(passages: 0, rows: 0, mismatched: 0, gold_items: 0) unless File.file?(path)

        progress&.stage("lemma layer: loading the DPD form table")
        table = DpdForms::Table.load(path)
        fold = Hash.new { |memo, lemma| memo[lemma] = Normalize.search_form(lemma, language: layer.language) }
        counts = Hash.new(0)
        each_passage_page(catalog, layer, target_id, ids) do |page|
          rows = page.flat_map do |passage|
            passage_rows(table.resolve(passage.fetch(:text)), passage, layer.language, source_id, fold, counts)
          end
          counts[:rows] += LemmaLayers.insert_rows!(fulltext, rows)
        end
        LemmaLayers::Result.new(passages: counts[:passages], rows: counts[:rows], mismatched: 0, gold_items: 0)
      end

      # Pages of { id:, text: } for the target's live passages in the
      # layer's language, by id.
      def each_passage_page(catalog, layer, target_id, ids, &)
        wanted = ids&.to_set
        catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel[:documents][:source_id] => target_id, Sequel[:passages][:language] => layer.language,
                 Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
          .select(Sequel[:passages][:id], Sequel[:passages][:text])
          .order(Sequel[:passages][:id])
          .paged_each(rows_per_fetch: PAGE)
          .lazy
          .select { |row| wanted.nil? || wanted.include?(row.fetch(:id)) }
          .each_slice(PAGE, &)
      end

      # One passage's rows: its words' candidate lemmas grouped by fold.
      def passage_rows(resolved, passage, language, source_id, fold, counts)
        grouped = {}
        resolved.each do |word, resolution|
          counts[:ambiguous] += 1 if resolution.lemmas.size > 1
          resolution.lemmas.uniq { |lemma| fold[lemma] }.each do |lemma|
            folded = fold[lemma]
            next if folded.empty?

            entry = grouped[folded] ||= { raw: lemma, forms: [], tokens: 0 }
            entry[:forms] << word unless entry[:forms].include?(word)
            entry[:tokens] += 1
          end
        end
        counts[:passages] += 1 unless grouped.empty?
        grouped.map do |folded, entry|
          { lemma_folded: folded, lemma_raw: entry[:raw], passage_id: passage.fetch(:id), language: language,
            surface_forms: entry[:forms].join(", "), tier: SilverLemmaIndexer::TIER, tokens: entry[:tokens],
            LemmaLayers::COLUMN => source_id }
        end
      end

      private_class_method :each_passage_page, :passage_rows
    end
  end
end
