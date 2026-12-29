# frozen_string_literal: true

require "json"

require_relative "../errors"
require_relative "../config"
require_relative "../store"
require_relative "../store/same_sentence_links"
require_relative "../store/sentence_identity"
require_relative "../store/lemma_rollup"
require_relative "../store/indexer"
require_relative "../store/lemma_layers"
require_relative "../query/lemma_layers"
require_relative "rollup_slice"

module Nabu
  module DataBuild
    # The counted copy of a shared sentence, chosen among the copies a
    # published table may carry.
    #
    # The library counts a gold sentence held in several sources once,
    # under the copy of the highest-ranked source in the declared
    # precedence (Store::SameSentenceLinks; lemma_rollup's *_once
    # columns). The published tables screen out non-commercial and
    # restricted sources, so where that primary copy sits in a screened
    # source the sentence vanished from the table altogether, although a
    # freely licensed copy is held: almost the whole Open Scriptures Hebrew
    # Bible, a quarter of a million GLAUx words, most of the DCS Sanskrit.
    # The library's own counting stays as it is; for the published slice
    # the precedence is re-read with every publishable source ranked above
    # every screened one (the declared order kept inside each part), and
    # the copies that rule counts where the library's does not are
    # RESTORED — their attestations come from their own source's
    # annotation only, so nothing from a screened source enters a
    # published number.
    #
    # The re-decision runs over the stored link rows themselves (every
    # member of a cross-source group is stored), with the same identity
    # components (Store::SentenceIdentity) and the same max-copies-per-
    # source rule; only the ranking differs. Ranking publishable sources
    # first can only lower what a publishable copy's predecessors held, so
    # it restores copies and never discounts one the library counts.
    #
    # The restored attestations are read at the lemma_rollup grain from the
    # fulltext index (passage_lemmas, gold tier): per (passage language,
    # folded lemma, century, basis, credited source, licence class) the
    # passage attestations restored, and the documents the cell gains — a
    # document already counted in the cell through another passage gains
    # nothing. Century and basis come from LemmaRollup.document_dates, the
    # rollup's own dating, silver estimates folded undated as the
    # published tables fold them.
    #
    # Lives under data_build/ on purpose: the store's link and identity
    # files are in the derivation core, and this reading changes nothing
    # the library derives.
    module PublishedCopies
      # +cells+: [stored language, lemma, century, basis, slug, licence
      # class] => [occurrences, documents] restored. +passages+: how many
      # copies the published ranking restores.
      Restoration = Data.define(:cells, :passages) do
        def empty? = cells.empty?

        # Occurrences restored per stored language, publishable cells only.
        def occurrences_by_language
          cells.each_with_object(Hash.new(0)) do |(key, (occurrences, _)), out|
            out[key[0]] += occurrences if RollupSlice.publishable?(key[5])
          end
        end
      end

      EMPTY = Restoration.new(cells: {}, passages: 0)
      PAGE = 5_000

      module_function

      # +fulltext+ is a callable returning the fulltext connection, asked
      # only when a copy is restored.
      def restoration(catalog:, fulltext:, precedence: nil, identity: nil)
        return EMPTY unless Store::SameSentenceLinks.available?(catalog)

        restored = restored_passages(catalog, precedence || Store::SameSentenceLinks.load_precedence,
                                     identity || Store::SentenceIdentity.load_table)
        return EMPTY if restored.empty?

        Restoration.new(cells: cells(catalog, fulltext.call, restored), passages: restored.size)
      end

      # The configured fulltext index, read-only.
      def configured_fulltext
        path = Nabu::Config.load.fulltext_path
        raise Error, "no fulltext index at #{path} — run `nabu rebuild` (the index stage) first" unless File.file?(path)

        Nabu::Store.connect_fulltext(path, readonly: true)
      end

      # -- which copies the published ranking counts --------------------------

      def restored_passages(catalog, precedence, identity)
        classes = catalog[:sources].select_hash(:id, :license_class)
        ranks = published_ranks(catalog, precedence, classes)
        table = Store::SameSentenceLinks::TABLE
        groups = catalog[table].where(counted: false, linked: true).distinct.select(:language, :group_key)
        members = catalog[table].join(groups.as(:g), language: :language, group_key: :group_key)
                                .select(Sequel[table].*)
                                .order(Sequel[table][:language], Sequel[table][:group_key], Sequel[table][:passage_id])
                                .all
        return [] if members.empty?

        tokens = identity_tokens(catalog, members.map { |row| row[:passage_id] }, identity)
        members.chunk_while { |a, b| a.values_at(:language, :group_key) == b.values_at(:language, :group_key) }
               .flat_map { |group| restored_in(group, ranks, tokens) }
               .select { |row| RollupSlice.publishable?(classes[row[:source_id]]) }
               .map { |row| row[:passage_id] }
      end

      # Publishable sources first, the declared precedence inside each part,
      # unlisted sources after the listed ones in slug order.
      def published_ranks(catalog, precedence, classes)
        listed = precedence.each_with_index.to_h
        slugs = catalog[:sources].select_hash(:id, :slug)
        ordered = slugs.sort_by do |id, slug|
          [RollupSlice.publishable?(classes[id]) ? 0 : 1, listed.fetch(slug, listed.size), slug]
        end
        ordered.each_with_index.to_h { |(id, _slug), rank| [id, rank] }
      end

      # One key group's discounted copies the published ranking counts.
      def restored_in(group, ranks, tokens)
        lists = group.map { |row| tokens.fetch(row[:passage_id], []) }
        roots = Store::SentenceIdentity.components(lists)
        group.each_index.group_by { |index| roots[index] }.values.flat_map do |indexes|
          component = indexes.map { |index| group[index] }
          component.first[:linked] ? recounted(component, ranks) : []
        end
      end

      # The link's rule (SameSentenceLinks.decide_component) under the
      # published ranking: the discounted rows it counts.
      def recounted(component, ranks)
        by_source = component.group_by { |row| row[:source_id] }.sort_by { |source_id, _| ranks.fetch(source_id) }
        counted_so_far = 0
        by_source.flat_map do |_source_id, copies|
          discount = [copies.size, counted_so_far].min
          counted_so_far = [counted_so_far, copies.size].max
          copies.each_with_index.filter_map { |row, index| row if index >= discount && !row[:counted] }
        end
      end

      # passage id => identity tokens, read as the link build reads them
      # (SameSentenceLinks.identity_facts).
      def identity_tokens(catalog, ids, identity)
        metadata = {}
        ids.each_slice(PAGE).with_object({}) do |slice, out|
          identity_facts(catalog, slice).each do |row|
            parsed = metadata[row[:document_id]] ||= parse_metadata(row[:metadata_json])
            copy = Store::SentenceIdentity::Copy.new(source: row[:source], document: row[:document],
                                                     title: row[:title], metadata: parsed, passage: row[:passage],
                                                     div_title: row[:div_title], newdoc_id: row[:newdoc_id])
            out[row[:id]] = Store::SentenceIdentity.tokens(copy, identity)
          end
        end
      end

      def identity_facts(catalog, ids)
        slug = Sequel[:sources][:slug]
        annotation = lambda do |field|
          Sequel.case([[{ slug => Store::SentenceIdentity::ANNOTATION_SOURCES },
                        Sequel.function(:json_extract, Sequel[:passages][:annotations_json], "$.#{field}")]], nil)
        end
        metadata = Sequel.case([[{ slug => Store::SentenceIdentity::METADATA_SOURCES },
                                 Sequel[:documents][:metadata_json]]], nil)
        catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                          .join(:sources, id: Sequel[:documents][:source_id])
                          .where(Sequel[:passages][:id] => ids)
                          .select(Sequel[:passages][:id], Sequel[:passages][:urn].as(:passage),
                                  Sequel[:documents][:id].as(:document_id), Sequel[:documents][:urn].as(:document),
                                  Sequel[:documents][:title], slug.as(:source), metadata.as(:metadata_json),
                                  annotation.call("div_title").as(:div_title),
                                  annotation.call("newdoc_id").as(:newdoc_id))
                          .all
      end

      def parse_metadata(json)
        parsed = json.nil? ? {} : JSON.parse(json)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end

      # -- what the restored copies attest ---------------------------------------

      # Per touched document: its live passages, which of them the library
      # discounts, and their gold lemma rows; a (lemma, language, layer)
      # gains the document only when no passage already counted it.
      def cells(catalog, fulltext, restored)
        restored = restored.to_h { |id| [id, true] }
        documents = live_passages(catalog, restored.keys).map { |row| row[:document_id] }.uniq
        facts = document_facts(catalog, documents)
        layers = catalog[:sources].select_hash(:id, %i[slug license_class])
        layered = fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(Store::LemmaLayers::COLUMN)
        out = Hash.new { |hash, key| hash[key] = [0, 0] }
        documents.each do |document_id|
          passages = live_passages(catalog, nil, document_id: document_id).map { |row| row[:id] }
          discounted = discounted_among(catalog, passages)
          lemma_rows(fulltext, passages, layered).group_by { |row| row.values_at(:lemma, :language, :layer) }
                                                 .each do |(lemma, language, layer), rows|
            gained = rows.count { |row| restored[row[:passage_id]] }
            next if gained.zero?

            counted_before = rows.any? { |row| !discounted[row[:passage_id]] }
            key = cell_key(facts.fetch(document_id), lemma, language, layers[layer])
            out[key][0] += gained
            out[key][1] += 1 unless counted_before
          end
        end
        out.to_h
      end

      def live_passages(catalog, ids, document_id: nil)
        dataset = catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                    .where(Sequel[:passages][:withdrawn] => false,
                                           Sequel[:documents][:withdrawn] => false)
        dataset = if ids
                    dataset.where(Sequel[:passages][:id] => ids)
                  else
                    dataset.where(Sequel[:documents][:id] => document_id)
                  end
        dataset.select(Sequel[:passages][:id], Sequel[:passages][:document_id]).order(Sequel[:passages][:id]).all
      end

      # document id => [century, basis, slug, licence class] — the rollup's
      # own dating (silver estimates folded undated) and the source.
      def document_facts(catalog, documents)
        dates = documents.each_slice(PAGE).with_object({}) do |slice, out|
          Store::LemmaRollup.document_dates(catalog, documents: slice).each do |row|
            silver = row[:basis] == RollupSlice::SILVER_BASIS
            out[row[:document_id]] = silver ? [nil, nil] : [row[:century], row[:basis]]
          end
        end
        documents.each_slice(PAGE).with_object({}) do |slice, out|
          catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                             .where(Sequel[:documents][:id] => slice)
                             .select(Sequel[:documents][:id], Sequel[:sources][:slug], Sequel[:sources][:license_class])
                             .each do |row|
            out[row[:id]] = dates.fetch(row[:id], [nil, nil]) + [row[:slug], row[:license_class]]
          end
        end
      end

      def discounted_among(catalog, passages)
        passages.each_slice(PAGE).with_object({}) do |slice, out|
          catalog[Store::SameSentenceLinks::TABLE].where(passage_id: slice, counted: false)
                                                  .select_map(:passage_id).each { |id| out[id] = true }
        end
      end

      def lemma_rows(fulltext, passages, layered)
        layer = layered ? Store::LemmaLayers::COLUMN : Sequel.cast(nil, Integer)
        passages.each_slice(PAGE).flat_map do |slice|
          fulltext[Store::Indexer::LEMMA_TABLE].where(passage_id: slice, tier: Store::Indexer::GOLD_TIER)
                                               .select(:passage_id, Sequel.as(:lemma_folded, :lemma), :language,
                                                       Sequel.as(layer, :layer))
                                               .all
        end
      end

      # A layer's cell is credited to the layer and carries the stricter
      # licence (RollupSlice.with_layer).
      def cell_key(facts, lemma, language, layer)
        century, basis, slug, license_class = facts
        if layer
          layer_slug, layer_class = layer
          slug = layer_slug
          license_class = Query::LemmaLayers.stricter(license_class, layer_class)
        end
        [language, lemma, century, basis, slug, license_class]
      end

      private_class_method :restored_passages, :published_ranks, :restored_in, :recounted, :identity_tokens,
                           :identity_facts, :parse_metadata, :cells, :live_passages, :document_facts,
                           :discounted_among, :lemma_rows, :cell_key
    end
  end
end
