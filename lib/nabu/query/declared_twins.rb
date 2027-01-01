# frozen_string_literal: true

require "json"

module Nabu
  module Query
    # Documents whose own record says they are the same text as another
    # held document — a second holding of one edition at another grain —
    # give way on a page of hits where that document answers too, so a
    # text held twice answers a search once.
    #
    # == Which documents are twins (the rule)
    #
    # Only a declaration in the document's own metadata, never a match of
    # words, and only one that names the same edition:
    # - "same_text": the held document's urn (classical-tibetan re-holds
    #   four SOAS texts at sentence grain with lemmas: the same
    #   tokenization of the same edition);
    # - mcvf-ppchf's sources-page record: a "notes" line "The print
    #   edition is also the basis for BFM's online edition, <id>" whose id
    #   is among the record's own BFM catalogue links ("bfm_catalog") —
    #   the held BFM text urn:nabu:bfm:<id>. A record that says "uses a
    #   different edition than BFM's online edition" names a second
    #   witness of the work and declares nothing.
    # Witness links of other kinds ("witness_of": a print edition of a
    # play another source holds in its own edition) are second witnesses
    # and never fold here.
    #
    # == When a twin gives way
    #
    # Only on a page where the document it names has hits of its own: the
    # twin's hits leave the page and a note names them and the command
    # that lists them. A twin alone on its page (`--source`, a lemma the
    # other holding lacks, a phrase only its segmentation keeps whole)
    # keeps every hit. The count stays a count of passages.
    module DeclaredTwins
      # const: the urn of the BFM text a mcvf-ppchf record names by its
      # catalogue id (the bfm reader's document urn).
      BFM_URN = "urn:nabu:bfm:"

      # The sources-page sentence that names the BFM text as built on the
      # same print edition (mcvf-ppchf, doc/sources).
      SAME_PRINT_EDITION = /The print edition is also the basis for BFM's online edition,\s*([A-Za-z0-9_]+)/

      Fold = Data.define(:document, :same_as, :hits)
      Page = Data.define(:results, :folds)

      # +results+ (anything with #urn, in page order) less the hits of
      # documents declared the same text as a document with hits on the
      # page, and one Fold per such document. One read by passage urn.
      def self.fold(catalog, results)
        return Page.new(results: results, folds: []) if results.empty?

        facts = page_facts(catalog, results.map(&:urn))
        answering = facts.values.to_set(&:first)
        gives_way = facts.values.uniq.filter_map do |document, target|
          [document, target] if target && target != document && answering.include?(target)
        end.to_h
        return Page.new(results: results, folds: []) if gives_way.empty?

        kept, dropped = results.partition { |result| !gives_way.key?(facts.dig(result.urn, 0)) }
        counts = dropped.map { |result| facts.dig(result.urn, 0) }.tally
        folds = counts.map { |document, hits| Fold.new(document: document, same_as: gives_way[document], hits: hits) }
        Page.new(results: kept, folds: folds)
      end

      # The note under a page that left twins out, or nil.
      def self.note(folds)
        return nil if folds.empty?

        folds.map do |fold|
          slug = fold.document.delete_prefix("urn:nabu:").split(":").first
          "#{fold.hits} #{fold.hits == 1 ? 'hit' : 'hits'} of #{fold.document} left out: the same text as " \
            "#{fold.same_as}, whose hits are shown (--source #{slug} lists them)"
        end.join("; ")
      end

      # passage urn => [document urn, the document it declares itself the
      # same text as, or nil].
      def self.page_facts(catalog, urns)
        metadata = Sequel[:documents][:metadata_json]
        extract = ->(path) { Sequel.function(:json_extract, metadata, path) }
        urns.uniq.each_slice(500).with_object({}) do |slice, out|
          catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                            .where(Sequel[:passages][:urn] => slice)
                            .select(Sequel[:passages][:urn].as(:passage), Sequel[:documents][:urn].as(:document),
                                    extract.call("$.same_text").as(:same_text), extract.call("$.notes").as(:notes),
                                    Sequel.function(:json, extract.call("$.bfm_catalog")).as(:bfm_catalog))
                            .each { |row| out[row[:passage]] = [row[:document], declared(row)] }
        end
      end

      def self.declared(row)
        same = row[:same_text]
        return same if same.is_a?(String) && !same.empty?

        id = row[:notes].to_s[SAME_PRINT_EDITION, 1]
        return nil unless id && linked_ids(row[:bfm_catalog]).include?(id)

        "#{BFM_URN}#{id}"
      end

      def self.linked_ids(json)
        parsed = json ? JSON.parse(json) : []
        parsed.is_a?(Array) ? parsed : [parsed]
      rescue JSON::ParserError
        []
      end
      private_class_method :page_facts, :declared, :linked_ids
    end
  end
end
