# frozen_string_literal: true

require_relative "../alignment_registry"

module Nabu
  module Query
    # The canonical book order of an edition minted one document per book,
    # read from the verse hub (config/alignments.yml). Such an edition's
    # documents are addressed by the books' sigla (urn:nabu:peshitta:gn,
    # …:am), and they load — and so number their passages — in the order of
    # those sigla: a walk in passage order reads Amos before Genesis. The
    # hub already registers each witness's books in that witness's own
    # tradition's order (the Peshitta's Hebrew order, the Septuagint's with
    # the Twelve before Isaiah), so that order is what a filter-first walk
    # follows (LemmaSearch, the --scan walk).
    #
    # Works are walked Old Testament, then the hub's psalms work, then the
    # New Testament, then any other work in registry order — a whole Bible
    # reads Genesis before Matthew whatever order the registry file lists
    # its works in. A document the hub does not name (a book held out of
    # the alignment, a deuterocanonical book no work token covers) has no
    # rank; the walk reads it after the ranked books, in passage order.
    # Ranks compare only within one source.
    class BookOrder
      # const: the hub's work ids in canon order (config/alignments.yml) — a
      # reading-order rule, not a corpus claim
      WORK_SEQUENCE = %w[ot psalms nt].freeze

      # The book order of the registry at +path+ (a missing file orders
      # nothing).
      def self.load(path)
        from_registry(AlignmentRegistry.load(path))
      end

      # The book order of +registry+ (nil orders nothing).
      def self.from_registry(registry)
        return new({}) if registry.nil?

        works = registry.works.each_with_index.sort_by do |work, index|
          [WORK_SEQUENCE.index(work.id) || WORK_SEQUENCE.size, index]
        end.map(&:first)
        ranks = {}
        works.each do |work|
          work.witnesses.each do |witness|
            # The single-document form orders nothing (its refs carry the books).
            next if witness.documents.values.all?(&:nil?)

            witness.document_urns.each { |urn| ranks[urn] ||= ranks.size }
          end
        end
        new(ranks)
      end

      def initialize(ranks)
        @ranks = ranks.freeze
        @sources = ranks.keys.filter_map { |urn| Normalize.urn_source(urn) }.to_set.freeze
      end

      # The source slugs whose documents carry a book order.
      attr_reader :sources

      # The rank of the document +urn+ (lower walks first), or nil when the
      # hub does not name it.
      def rank(urn) = @ranks[urn]

      def empty? = @ranks.empty?
    end
  end
end
