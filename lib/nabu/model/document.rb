# frozen_string_literal: true

module Nabu
  # What Adapter#parse returns: one work/edition plus its ordered passages.
  # Unlike the Data values it has identity and a mutable (append-only)
  # collection, so it is a plain class — but it stays pure domain: no Sequel,
  # no persistence knowledge. The loader reads urn/language/title/
  # canonical_path/metadata and the passages; everything else about storage
  # (ids, hashing, revisions) happens on the loader's side.
  #
  # Ordering: passages enumerate in +sequence+ order, not append order, since
  # sequence is the domain's explicit ordering. Appending a passage whose urn
  # or sequence duplicates an existing one raises — both are parse bugs the
  # conformance suite would otherwise catch much later.
  #
  # The numbering rule (+number_duplicate_passages: true+, a reader's
  # opt-in where UPSTREAM repeats a citation id inside one edition): one
  # repeated id no longer costs the whole document. The first passage keeps
  # the id; each repeat keeps its text and takes the id with ".2" appended
  # (".3" for the next, the first number the document does not already
  # hold) — the convention the Welsh prose reader set for upstream's
  # repeated line ids. Every renumbering is stated on the document, in
  # +metadata[RENUMBERED_KEY]+ (pairs of the upstream id and the id kept),
  # and the loader names each in the run's findings. A repeated SEQUENCE
  # still raises: that is always a reader's own bug.
  class Document
    include Enumerable

    # The metadata key that states the numbering rule's renumberings.
    RENUMBERED_KEY = "renumbered_passages"

    attr_reader :urn, :language, :title, :canonical_path, :metadata, :license_override

    # +license_override+ (P10-4): an optional per-document license class that
    # supersedes the source's class downstream (documents.license_override,
    # honored by the whole query layer). nil — the common case — means "inherit
    # the source class". It is METADATA, never content: it is deliberately kept
    # out of Store::ContentHash so a relabel never fakes a content revision.
    def initialize(urn:, language:, canonical_path:, title: nil, metadata: {}, license_override: nil,
                   number_duplicate_passages: false)
      @urn = Model::Validation.urn!(urn)
      @language = Model::Validation.language!(language)
      @title = title.nil? ? nil : Model::Validation.present_string!(title, field: "title")
      @canonical_path = Model::Validation.present_string!(canonical_path, field: "canonical_path")
      @metadata = Model::Validation.json_hash!(metadata, field: "metadata")
      @license_override = Model::Validation.license_class_or_nil!(license_override)
      @passages_by_urn = {}
      @passages_by_sequence = {}
      @number_duplicates = number_duplicate_passages
    end

    # Append a passage; returns self so appends chain. Rejects non-Passage
    # values and duplicate passage urns/sequences within this document.
    def <<(passage)
      unless passage.is_a?(Passage)
        raise ValidationError, "expected a Nabu::Passage, got #{passage.inspect} (#{passage.class})"
      end

      passage = renumbered(passage) if @number_duplicates && @passages_by_urn.key?(passage.urn)
      if @passages_by_urn.key?(passage.urn)
        raise ValidationError, "duplicate passage urn #{passage.urn.inspect} in document #{urn.inspect}"
      end
      if @passages_by_sequence.key?(passage.sequence)
        raise ValidationError, "duplicate passage sequence #{passage.sequence} in document #{urn.inspect}"
      end

      @passages_by_urn[passage.urn] = passage
      @passages_by_sequence[passage.sequence] = passage
      self
    end
    alias append <<

    # The numbering rule's renumberings ({"id", "kept_as"} pairs, in
    # append order); empty for a document without any.
    def renumbered_passages
      @metadata.fetch(RENUMBERED_KEY, [])
    end

    # Passages in sequence order, as a defensive copy.
    def passages
      @passages_by_sequence.keys.sort.map { |sequence| @passages_by_sequence[sequence] }
    end

    def each(&)
      return enum_for(:each) { size } unless block_given?

      passages.each(&)
      self
    end

    def size
      @passages_by_sequence.size
    end
    alias length size

    def empty?
      @passages_by_sequence.empty?
    end

    private

    # +passage+ under the first free "<id>.<n>" (n from 2), the pair
    # recorded on the document's metadata.
    def renumbered(passage)
      number = 2
      number += 1 while @passages_by_urn.key?("#{passage.urn}.#{number}")
      kept_as = "#{passage.urn}.#{number}"
      pair = { "id" => passage.urn, "kept_as" => kept_as }
      @metadata = @metadata.merge(RENUMBERED_KEY => renumbered_passages + [pair])
      passage.with(urn: kept_as)
    end
  end
end
