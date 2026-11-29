# frozen_string_literal: true

require_relative "usep_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # The U.S. Epigraphy Project (USEP) — Greek, Latin, Etruscan,
    # Phoenician, Aramaic and other ancient inscriptions in collections
    # across the United States, catalogued and transcribed at Brown
    # University (founded by John Bodel at Rutgers in 1995; director John
    # Bodel, project manager Scott DiGiulio; github.com/Brown-University-Library/
    # usep-data; site library.brown.edu/projects/usep). The UsepEpidocParser
    # dialect over a SPARSE GitFetch (the cone is xml_inscriptions/; the
    # Oxygen author framework and XSLT stay upstream).
    #
    # == Census (2026-11-29, commit e2012c21330a, full shallow clone)
    #
    # Delivery grains upstream serves, and which the adapter takes:
    # - xml_inscriptions/transcribed/<id>.xml — 2,432 records with a
    #   Leiden-encoded transcription: TAKEN, one document each (46 of them
    #   metadata-only: 42 editions with no text yet + 4 whose edition is a
    #   placeholder sentence — "No text", "Transcription goes here").
    # - xml_inscriptions/metadata_only/<id>.xml — 445 catalogue records
    #   not yet transcribed (358 with an empty edition, the rest with
    #   "Transcription goes here" placeholders or unencoded drafts) and
    #   xml_inscriptions/bib_only/<id>.xml — 563 bibliography-only stubs:
    #   REJECTED by rule (discovery_skips) — upstream's own workflow
    #   states, not published editions. Three ids sit in both
    #   transcribed/ and bib_only/; the transcribed record is the one taken.
    # - resources/ (taxonomies, bibliography titles.xml, XSLT, schematron),
    #   oxygen-author/: REJECTED at the fetch (outside the sparse cone).
    #
    # Upstream's own count: the about page advertises "a database of about
    # 3,500 inscriptions" (read 2026-11-29); the tree holds 3,440 files
    # (2,432 + 445 + 563, 3 ids doubled → 3,437 distinct records), of which
    # the transcribed set is the citable one.
    #
    # Dry parse of the pin (2026-11-29, 1.6 s): 3,993 documents (2,432
    # records + 1,561 English siblings) / 11,205 passages (9,570 edition
    # lines + 1,635 translation paragraphs), 0 parse errors, 1,008 skipped
    # by rule, 0 unrecognized. 22 lb-less editions fall back to one :text
    # passage; 3 carry an unnumbered lb (document-order numbering, marked).
    #
    # == Licence
    #
    # The project site's footer: "This work is licensed under a Creative
    # Commons Attribution-NonCommercial-ShareAlike 4.0 International
    # License" (read 2026-11-29) → nc. The records carry no statement of
    # their own except 11 Columbia University records under CC BY 3.0
    # Unported (in-file <availability>/<licence>), which take
    # license_override "attribution" — the record's own statement governs.
    class Usep < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "usep"
      REPO_URL = "https://github.com/Brown-University-Library/usep-data"
      ROOT = "xml_inscriptions"
      TRANSCRIBED_DIR = File.join(ROOT, "transcribed")
      REJECTED_DIRS = {
        File.join(ROOT, "metadata_only") => "catalogue record not yet transcribed",
        File.join(ROOT, "bib_only") => "bibliography-only stub"
      }.freeze
      SPARSE_PATHS = [ROOT].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "USEP — the U.S. Epigraphy Project (Brown University Library)",
        license: "CC BY-NC-SA 4.0 — the project site footer (\"This work is licensed under a Creative Commons " \
                 "Attribution-NonCommercial-ShareAlike 4.0 International License\", " \
                 "library.brown.edu/projects/usep, read 2026-11-29); 11 Columbia University records state " \
                 "CC BY 3.0 Unported in-file and carry that as a per-document override",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "epidoc-inscription"
      )

      def self.manifest = MANIFEST

      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: SLUG)
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      def discovery_skips(workdir)
        notes = []
        skipped = REJECTED_DIRS.sum do |dir, why|
          count = Dir.glob(File.join(workdir, dir, "*.xml")).size
          notes << "#{dir}/: #{count} record(s) skipped by rule — #{why}" if count.positive?
          count
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, notes: notes)
      end

      private

      def parser
        @parser ||= UsepEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_paths(workdir)
        Dir.glob(File.join(workdir, TRANSCRIBED_DIR, "*.xml"))
      end
    end
  end
end
