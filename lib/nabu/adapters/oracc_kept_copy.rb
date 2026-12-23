# frozen_string_literal: true

require "json"
require_relative "source_read"

module Nabu
  module Adapters
    # The Oracc attic's second kept-copy form: a text kept in the CATALOGUE's
    # terms, not upstream's bytes.
    #
    # The ordinary kept copy is upstream's own corpusjson file, moved into
    # <workdir>/.attic/<slug>/corpusjson/ when a build deletes or empties it
    # (ZipFetch). Five dcclt tablets were emptied by the build of 2026-10-28
    # BEFORE the fetch kept emptied files, so no byte copy of them survives
    # anywhere (upstream's per-text files are empty on both hosts); what
    # survives is the library catalogue's own rows for them, as held on
    # 2026-12-21. Such a copy lives at <workdir>/.attic/<slug>/kept/<id>.json
    # — beside, never inside, corpusjson/, so it never masquerades as an
    # upstream file and never takes the slot a later byte copy would fill —
    # and the adapter's attic rediscovery reads it like any retained text.
    #
    # == The file ("nabu-oracc-kept-copy/1")
    #
    #   {"format": "nabu-oracc-kept-copy/1",
    #    "kept_copy": {"origin": "catalogue of 2026-12-21", "note": "…"},
    #    "project": "dcclt", "textid": "P346017",
    #    "document": {"urn", "title", "language", "license_override", "metadata"},
    #    "passages": [{"urn", "sequence", "language", "text", "annotations"}, …]}
    #
    # project/textid mint the urn exactly as a corpusjson file does (so the
    # English page's identity check passes against it); the document and
    # passages are the catalogue rows verbatim — addresses unchanged, text
    # NFC-validated as at any adapter boundary, the search form re-minted by
    # Passage as for every parse. The origin is recorded on the document's
    # metadata ("kept_copy"), so every reader can tell these rows came from
    # the catalogue and not from upstream's file.
    #
    # A kept copy carries no line refs, so an English page sibling aligns
    # against it by its printed line labels only (the translation parser's
    # existing fallback).
    class OraccKeptCopy
      FORMAT = "nabu-oracc-kept-copy/1"

      # The attic subdirectory holding kept copies of a project's texts.
      DIRNAME = "kept"

      # The document metadata key carrying the copy's origin.
      ORIGIN_KEY = "kept_copy"

      def parse(path, urn:)
        data = read_json(path)
        check_format!(data, path: path)
        check_identity!(data, path: path, urn: urn)
        build_document(data, path: path, urn: urn)
      rescue ValidationError, KeyError, TypeError => e
        raise ParseError, "#{path}: malformed kept copy: #{e.message}"
      end

      private

      def read_json(path)
        data = JSON.parse(SourceRead.utf8_file(path, label: "oracc kept copy"))
        raise ParseError, "#{path}: a kept copy must be a JSON object" unless data.is_a?(Hash)

        data
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: malformed kept copy: #{e.message}"
      end

      def check_format!(data, path:)
        unless data["format"] == FORMAT
          raise ParseError, "#{path}: not a kept copy (format #{data['format'].inspect}, expected #{FORMAT.inspect})"
        end
        return unless data.dig(ORIGIN_KEY, "origin").to_s.strip.empty?

        raise ParseError, "#{path}: a kept copy must say where it came from (kept_copy.origin)"
      end

      # project/textid mint the urn as a corpusjson file does, and the kept
      # document row must carry that same urn.
      def check_identity!(data, path:, urn:)
        minted = "urn:nabu:oracc:#{data['project'].to_s.tr('/', '-')}:#{data['textid']}"
        held = data.dig("document", "urn")
        return if minted == urn && held == urn

        raise ParseError, "#{path}: urn mismatch: caller says #{urn.inspect}, " \
                          "project/textid mint #{minted.inspect}, the kept document is #{held.inspect}"
      end

      def build_document(data, path:, urn:)
        held = data.fetch("document")
        metadata = (held["metadata"] || {}).merge(ORIGIN_KEY => data.dig(ORIGIN_KEY, "origin"))
        document = Document.new(urn: urn, language: held.fetch("language"), title: held["title"],
                                canonical_path: path, metadata: metadata,
                                license_override: held["license_override"])
        rows = data.fetch("passages")
        raise ParseError, "#{path}: a kept copy holds no passages" if rows.empty?

        rows.each { |row| document << passage(row, urn: urn, path: path) }
        document
      end

      def passage(row, urn:, path:)
        passage_urn = row.fetch("urn")
        unless passage_urn.start_with?("#{urn}:")
          raise ParseError, "#{path}: passage #{passage_urn.inspect} lies outside #{urn.inspect}"
        end

        Passage.new(urn: passage_urn, language: row.fetch("language"), text: Normalize.nfc(row.fetch("text")),
                    annotations: row["annotations"] || {}, sequence: row.fetch("sequence"))
      end
    end
  end
end
