# frozen_string_literal: true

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
    # "same_text", the held document's urn, written by the adapter that
    # reads the declaration: classical-tibetan re-holds four SOAS texts at
    # sentence grain with lemmas (the same tokenization of the same
    # edition); mcvf-ppchf declares the BFM text its sources-page record
    # names as built on the same print edition (a record that names a
    # different edition is a second witness and declares nothing).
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
                                    extract.call("$.same_text").as(:same_text))
                            .each { |row| out[row[:passage]] = [row[:document], declared(row[:same_text])] }
        end
      end

      def self.declared(same)
        same if same.is_a?(String) && !same.empty?
      end
      private_class_method :page_facts, :declared
    end
  end
end
