# frozen_string_literal: true

require_relative "wiktionary_jsonl_parser"
require_relative "wiktextract_shelf"

module Nabu
  module Adapters
    # The Wiktionary-OCS adapter (P13-10): English Wiktionary's Old Church
    # Slavonic entries via the kaikki.org wiktextract extraction — the
    # FOURTH dictionary-shelf occupant (architecture §11) and the first
    # JSONL dictionary (parser family wiktionary-jsonl; the lexica are TEI,
    # Bosworth-Toller CSV). Same content_kind :dictionary routing, same
    # DictionaryDocument/Entry model, dictionary slug wiktionary-cu,
    # language chu, no betacode; citations start empty (Wiktionary's
    # quotations are unanchored). Etymology text is KEPT in entry bodies —
    # it carries the Proto-Slavic/PIE reconstruction chains the
    # reconstruction shelf joins on (improvements register, P13-10 (b)).
    #
    # P16-5 (a): the OCS records' `descendants` trees are crosswalked too
    # (`reflexes: true`, the P14-1 deferred rider) — attested-OCS entries
    # mint dictionary_reflexes edges exactly like the recon shelves, so
    # etym/cognates see OCS-mediated descent (orv/sl/lat gold lemmas reach
    # their OCS ancestor entries). Reflexes ride the entry content sha, so
    # the flip re-mints revisions at the next owner-fired parse-only resync
    # (`bin/nabu sync wiktionary-cu --parse-only`) — the recovery path.
    #
    # == Upstream (verified page-level + ranged reads, the early backlog's P13-10 Phase A record)
    #
    # https://kaikki.org/dictionary/Old%20Church%20Slavonic/ — "4548
    # distinct words", built from the enwiktionary dump dated 2026-07-06
    # (wiktextract, Tatu Ylönen). The ingested artifact is the postprocessed
    # per-language JSONL below (46,091,411 bytes at fixture time, 4,615
    # lines, one JSON object per line).
    #
    # THE ROUTE: the per-language JSONL is labelled "DEPRECATED, will be
    # removed in the near future" (wiktextract issue #1178). The fetch
    # places the lang_code "cu" split of the raw wiktextract dump under the
    # same file name (WiktextractShelf; the Wiktextract class note) — the
    # same records in the same order, so entry URNs do not move.
    #
    # == License
    #
    # Verbatim, https://kaikki.org/dictionary/ "Copyright and license":
    # "This data is made available under the same licenses as Wiktionary -
    # both CC-BY-SA and GFDL." Dual license, the SA arm governs →
    # license_class "attribution", MCP-surface-safe. Wiktextract asks for an
    # academic citation (Ylönen, LREC 2022) — carried in 02-sources.
    #
    # == fetch / sync policy
    #
    # No network of its own: the wiktextract module (requires:) downloads
    # and splits; this fetch links the split into place with a pin.
    # kaikki re-extracts regularly, but re-syncs are an owner call (each
    # one re-mints revisions across the shelf) → sync_policy: manual. The
    # remote-health probe HEADs the shared dump (:http_zip strategy);
    # kaikki has no probe-shaped license endpoint, so the license row
    # honestly reads unchecked — drift is caught by re-reading the
    # dictionary index page at any real refetch.
    class WiktionaryCu < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-cu",
        name: "Wiktionary OCS — kaikki.org machine-readable extract",
        license: "CC-BY-SA + GFDL (verbatim kaikki.org/dictionary/: \"This data is made available " \
                 "under the same licenses as Wiktionary - both CC-BY-SA and GFDL.\")",
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Old%20Church%20Slavonic/" \
                      "kaikki.org-dictionary-OldChurchSlavonic.jsonl",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-OldChurchSlavonic.jsonl"
      LANG_CODE = "cu"
      DICTIONARY_SLUG = "wiktionary-cu"
      LANGUAGE = "chu"
      TITLE = "Wiktionary — Old Church Slavonic (kaikki.org extract)"

      def self.manifest
        MANIFEST
      end

      # The routing declaration (architecture §11): entries, not passages —
      # SyncRunner/Rebuild load through Store::DictionaryLoader.
      def self.content_kind = :dictionary

      # The parser runs with `reflexes: true` (P14-1): descendants become
      # dictionary_reflexes rows. Health checks this promise (P18-7).
      def self.reflex_bearing? = true

      # The probe HEADs the shared wiktextract dump: reachability +
      # Last-Modified drift vs the placement pin (WiktextractShelf).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [WiktextractShelf.probe_target(label: FILENAME)]
      end

      # The Wiktionary lang_code this shelf reads from the split.
      def self.wiktextract_codes = [LANG_CODE]

      # One DocumentRef for the one JSONL. A workdir without the file yields
      # nothing (the day-one pre-fetch state); the same walk works under the
      # attic (same relative shape), so retention costs nothing here.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, "**", FILENAME)).first(1).each do |path|
          yield Nabu::DocumentRef.new(
            source_id: manifest.id,
            id: "#{DICTIONARY_SLUG}:#{FILENAME}",
            path: File.expand_path(path),
            metadata: { "dictionary" => DICTIONARY_SLUG }
          )
        end
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE,
          title: TITLE, canonical_path: document_ref.path
        )
        WiktionaryJsonlParser.new(language: LANGUAGE, reflexes: true, etymons: true)
                             .entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "wiktionary-cu: #{document_ref.id}: #{e.message}"
      end

      # No network: the language's split of the wiktextract dump, placed
      # under FILENAME (WiktextractShelf; nothing is deleted, no breaker).
      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        WiktextractShelf.fetch!(
          source_id: manifest.id, workdir: workdir, progress: progress,
          placements: [WiktextractShelf::Placement.new(code: LANG_CODE, subdir: "", filename: FILENAME)]
        )
      end
    end
  end
end
