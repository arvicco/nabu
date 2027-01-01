# frozen_string_literal: true

require "json"

module Nabu
  module Query
    # The parallel corpus's titles with the held editions' own. MITRA-parallel
    # (Adapters::MitraParallel) carries no title: its work pairs are titled
    # by DharmaNexus file ids — "SA_K05_bsu049_u ∥ Tōhoku 12 — Sanskrit".
    # Where the library holds a side's own text — the CBETA work of a
    # Taishō file, the Derge Kangyur or Tengyur text of a Tōhoku number,
    # the ids the document's metadata already carries — the reader sees
    # that edition's title after the id: "Tōhoku 12: The Perfection of
    # Wisdom in Eight Thousand Lines (sher phyin brgyad stong pa)". A
    # Sanskrit (GRETIL-derived) or BDRC file id has no held counterpart
    # the record names and stays as it is. Two reads per page: the pairs'
    # metadata by urn, the held editions' titles by urn.
    module HeldTitles
      # const: the parallel corpus's document urns.
      PREFIX = "urn:nabu:mitra-parallel:"

      # { document urn => title } with each parallel-corpus title naming
      # the held editions of its sides; every other entry as given.
      def self.titles(catalog, titles)
        pairs = titles.select { |urn, title| urn.to_s.start_with?(PREFIX) && title }
        return titles if pairs.empty?

        sides = pair_sides(catalog, pairs.keys)
        held = held_titles(catalog, sides.values.flat_map { |own, other| candidates(own) + candidates(other) })
        titles.to_h do |urn, title|
          [urn, sides.key?(urn) ? retitled(title, *sides[urn], held) : title]
        end
      end

      # One document's title (#titles).
      def self.title(catalog, document_urn, title)
        titles(catalog, { document_urn => title }).fetch(document_urn)
      end

      # +results+ (each with #urn, a passage urn, and #document_title) with
      # the parallel corpus's document titles retitled; a result whose
      # title does not change is returned as it was.
      def self.retitle(catalog, results)
        titled = ->(result) { result.respond_to?(:document_title) && result.respond_to?(:with) }
        docs = results.select(&titled).to_h { |result| [document_urn(result.urn), result.document_title] }
        return results unless docs.keys.any? { |urn| urn.to_s.start_with?(PREFIX) }

        found = titles(catalog, docs)
        results.map do |result|
          title = titled.call(result) ? found[document_urn(result.urn)] : nil
          title.nil? || title == result.document_title ? result : result.with(document_title: title)
        end
      end

      # A `show` card with its titles retitled: a passage's document title,
      # a document's title, both sides of a parallel view (a value object
      # with #with); any other card as given.
      def self.card(catalog, result)
        case result
        when Show::PassageResult
          result.with(document_title: title(catalog, result.document_urn, result.document_title))
        when Show::DocumentResult then result.with(title: title(catalog, result.urn, result.title))
        when Parallel::Result
          left, right = [result.left, result.right].map do |side|
            side&.with(title: title(catalog, side.urn, side.title))
          end
          result.with(left: left, right: right)
        else result
        end
      end

      # A parallel-corpus passage urn's document (the passage is the
      # document urn and the bead number); any other urn as given.
      def self.document_urn(urn)
        urn.to_s.start_with?(PREFIX) ? urn.to_s.sub(/:\d+\z/, "") : urn
      end

      # document urn => [the ids of its own side, the ids of the other].
      def self.pair_sides(catalog, urns)
        catalog[:documents].where(urn: urns).select_map(%i[urn metadata_json]).to_h do |urn, json|
          meta = parse(json)
          own, other = meta["side"] == "parallel" ? %w[parallel root] : %w[root parallel]
          [urn, [meta[own] || {}, meta[other] || {}]]
        end
      end

      # The held documents a side's ids can name: the CBETA work of a
      # Taishō file; the Derge text of a Tōhoku number (Kangyur or
      # Tengyur, whichever the library holds).
      def self.candidates(ids)
        if (taisho = ids["taisho"]) && taisho["cbeta"]
          ["urn:nabu:cbeta:#{taisho['cbeta']}"]
        elsif (tohoku = ids["tohoku"]) && tohoku["number"]
          number = tohoku["number"].to_s.downcase
          ["urn:nabu:derge-kangyur:toh#{number}", "urn:nabu:derge-tengyur:toh#{number}"]
        else
          []
        end
      end

      def self.held_titles(catalog, urns)
        return {} if urns.empty?

        catalog[:documents].where(urn: urns.uniq, withdrawn: false).exclude(title: nil).select_hash(:urn, :title)
      end

      # "A ∥ B — Language": A names the document's own side, B the other.
      def self.retitled(title, own, other, held)
        match = /\A(?<own>.+?) ∥ (?<other>.+) — (?<language>[^—]+)\z/.match(title)
        return title unless match

        "#{named(match[:own], own, held)} ∥ #{named(match[:other], other, held)} — #{match[:language]}"
      end

      def self.named(label, ids, held)
        found = candidates(ids).filter_map { |urn| held[urn] }.first
        found && !found.strip.empty? ? "#{label}: #{found.strip}" : label
      end

      def self.parse(json)
        parsed = json ? JSON.parse(json) : {}
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end
      private_class_method :pair_sides, :candidates, :held_titles, :retitled, :named, :parse
    end
  end
end
