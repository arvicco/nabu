# frozen_string_literal: true

require_relative "../store/indexer"

module Nabu
  module Query
    # Another edition of the same text that carries lemmas, for a document
    # that carries none — so a lemma count of the SBL Greek New Testament's
    # John (an edition with no lemma layer) can be read in a lemmatized
    # edition of John the library holds.
    #
    # The same text is what the alignment registry (config/alignments.yml,
    # AlignmentRegistry) says it is: the witnesses of one work, an edition
    # minted one document per book naming its book with the work's book
    # token. The candidates are the other witnesses' documents for the same
    # book, in the same language, whose passages carry lemmas in the lemma
    # index; the first in the registry's order is taken (the order the
    # registry declares its witnesses in, which is also the order `nabu
    # align` shows them). A witness that is one document for the whole work
    # is not a candidate: its book is not a document of its own.
    class LemmaWitness
      # The edition chosen: its document +urn+, the witness +label+.
      Choice = Data.define(:urn, :label)

      # const: the grades a lemma count reads — equivalence keys are never attestation
      GRADES = %w[gold silver].freeze

      def initialize(catalog:, fulltext:, registry:)
        @catalog = catalog
        @fulltext = fulltext
        @registry = registry
      end

      # The Choice for document +urn+, or nil (no work holds it, no other
      # edition of its book carries lemmas).
      def find(urn)
        return nil if @registry.nil?

        language = @catalog[:documents].where(urn: urn).get(:language)
        @registry.works.each do |work|
          witness = work.witness_for(urn) or next
          book = witness.book_for(urn) or next

          choice = candidates(work, witness, book).find { |other, _| lemmatized?(other, language) }
          return Choice.new(urn: choice[0], label: choice[1]) if choice
        end
        nil
      end

      # Whether document +urn+ has a passage carrying lemmas.
      def lemmatized?(urn, language = nil)
        row = @catalog[:documents].where(urn: urn).select(:id, :language).first or return false
        return false if language && row[:language] != language

        ids = @catalog[:passages].where(document_id: row[:id], withdrawn: false).select_map(:id)
        ids.each_slice(2_000).any? do |slice|
          !@fulltext[Store::Indexer::LEMMA_TABLE].where(passage_id: slice, tier: GRADES).empty?
        end
      end

      private

      # [[document urn, label]] of the other per-book witnesses' documents
      # for +book+, in registry order.
      def candidates(work, witness, book)
        work.witnesses.filter_map do |other|
          next if other.equal?(witness) || other.documents.size < 2

          urn = other.documents.key(book) or next
          [urn, other.label]
        end
      end
    end
  end
end
