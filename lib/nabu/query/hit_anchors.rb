# frozen_string_literal: true

require "json"

module Nabu
  module Query
    # The passage a hit stands BESIDE: a note written in a manuscript's
    # margin is filed on its page, but it speaks of the verse it stands
    # next to. Sources whose passages name that verse in an annotation
    # (SOURCES: slug => annotation key holding [{ref, urn}, …]) have it
    # shown under the hit — the reference and the held verse's opening
    # words — on the command line and in the assistants' hit records.
    #
    # The Corpus Masoreticum's notes carry "on": the Leningrad verses the
    # note is written beside (the deposit's word-links audit, else the
    # transcribers' own label; 91,390 note-to-verse links in the live
    # catalogue, 2026-12-28). Two index-backed reads per page: the hits'
    # annotations by urn, the target verses' text by urn.
    module HitAnchors
      # const: the sources whose passages name the passage they stand beside.
      SOURCES = { "corpus-masoreticum" => "on" }.freeze

      # const: anchors shown per hit (a note on a list of verses names the first few).
      PER_HIT = 3

      # const: characters of the target verse shown.
      TEXT_CHARS = 120

      Anchor = Data.define(:ref, :urn, :text) do
        def line = text ? "#{ref} — #{text}" : ref
      end

      module_function

      # {hit urn => [Anchor, …]} for the hits of an anchoring source.
      def for(catalog, urns)
        return {} if urns.empty?

        claims = anchor_claims(catalog, urns)
        return {} if claims.empty?

        texts = verse_texts(catalog, claims.values.flatten.filter_map { |entry| entry["urn"] }.uniq)
        claims.transform_values do |entries|
          entries.map { |entry| Anchor.new(ref: entry["ref"], urn: entry["urn"], text: texts[entry["urn"]]) }
        end
      end

      def anchor_claims(catalog, urns)
        source_ids = catalog[:sources].where(slug: SOURCES.keys).select_hash(:id, :slug)
        return {} if source_ids.empty?

        catalog[:passages].join(:documents, id: :document_id)
                          .where(Sequel[:passages][:urn] => urns, Sequel[:documents][:source_id] => source_ids.keys)
                          .select_map([Sequel[:passages][:urn], Sequel[:documents][:source_id],
                                       Sequel[:passages][:annotations_json]])
                          .each_with_object({}) do |(urn, source_id, json), claims|
          entries = Array(parse(json)[SOURCES.fetch(source_ids.fetch(source_id))]).select do |entry|
            entry.is_a?(Hash) && !entry["ref"].to_s.strip.empty?
          end
          claims[urn] = entries.first(PER_HIT) unless entries.empty?
        end
      end

      def verse_texts(catalog, urns)
        return {} if urns.empty?

        catalog[:passages].where(urn: urns, withdrawn: false).select_map(%i[urn text]).to_h do |urn, text|
          flat = text.to_s.gsub(/\s+/, " ").strip
          [urn, flat.length > TEXT_CHARS ? "#{flat[0, TEXT_CHARS]}…" : flat]
        end
      end

      def parse(json)
        value = json && JSON.parse(json)
        value.is_a?(Hash) ? value : {}
      rescue JSON::ParserError
        {}
      end
    end
  end
end
