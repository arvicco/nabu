# frozen_string_literal: true

require_relative "ashli_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # Ashmolean Latin Inscriptions (AshLI) — the Latin inscriptions of the
    # Ashmolean Museum, Oxford: funerary and dedicatory stones (133 filed by
    # their number in Chandler's catalogue), brick- and tile-stamps, samian
    # and lamp stamps, sling bullets, instrumentum — edited with English
    # translations and commentary by Alison E. Cooley (University of
    # Warwick), the AshLI project's EpiDoc files deposited on Zenodo
    # (10.5281/zenodo.3634973, AshLI.zip, 2019-12-13). The
    # AshliEpidocParser dialect over a pinned ZipFetch (the EDR shape: a
    # Zenodo record is immutable, so the sha256 is a hard pin).
    #
    # == Census (2026-11-29, AshLI.zip sha256 993982df…fe2a, md5
    # bc35384b1667f9dd43a28887824fa539 — Zenodo's published checksum)
    #
    # Delivery grains in the zip (943 members), and which the adapter takes:
    # - AshLI/<accession>.xml — 470 inscription records (AN_1836_9 …
    #   AN_TN_1864; 133 filed by Chandler catalogue number): TAKEN, one document
    #   each. Every record carries an edition (lat, two Greek textparts)
    #   and 461 an English translation with prose.
    # - __MACOSX/AshLI/._<name> — 471 macOS AppleDouble resource forks, and
    #   AshLI/.DS_Store — packaging artefacts of the zip, REJECTED by rule
    #   (discovery_skips).
    #
    # Dry parse of the pin (2026-11-29, 0.4 s): 931 documents (470 records
    # + 461 English siblings) / 2,042 passages (1,565 edition lines + 477
    # translation paragraphs), 276 lemmatized words, 0 parse errors, 472
    # skipped by rule. Reconciliation: neither the Zenodo record nor the
    # project site (latininscriptions.ashmus.ox.ac.uk) advertises a count;
    # the deposit's own member list is the census — 943 members = 470
    # records + 472 packaging files + the AshLI/ directory entry.
    #
    # == License
    #
    # The Zenodo record's license: cc-by-4.0 (Creative Commons Attribution
    # 4.0 International, API-read 2026-11-29). The records themselves carry
    # no <availability> statement → attribution.
    class Ashli < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "ashli"
      RECORD_URL = "https://zenodo.org/records/3634973"
      ZIP_URL = "https://zenodo.org/api/records/3634973/files/AshLI.zip/content"
      RELEASE_SHA256 = "993982df1dcea784b1a6179f0faecd41a0a8e61925d9899cea30ebd0fff8fe2a"
      RECORDS_DIR = "AshLI"
      PACKAGING = ["__MACOSX", File.join(RECORDS_DIR, ".DS_Store")].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "AshLI — Ashmolean Latin Inscriptions (Alison E. Cooley, University of Warwick)",
        license: "CC BY 4.0 — the Zenodo record's license (cc-by-4.0, record 3634973, " \
                 "DOI 10.5281/zenodo.3634973); the records carry no licence statement of their own",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "epidoc-inscription"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "AshLI.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: SLUG)
      end

      # +pin+ overrides the release sha (tests). +translations+ per the
      # registry row.
      def initialize(translations: false, pin: RELEASE_SHA256)
        super(translations: translations)
        @pin = pin
      end

      # Download + verify the hard sha pin + unpack (prepare → pin →
      # mass-deletion breaker → complete); a 304 replays the stored pin.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, attic_dir: File.join(workdir, ATTIC_DIRNAME),
                                   progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: [fetch.not_modified? ? "not modified (304)" : "zenodo sha pin verified",
                                      attic_notes(fetch.atticked)].compact.join("; "))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "ashli fetch failed into #{workdir}: #{e.message}"
      end

      def discovery_skips(workdir)
        packaging = PACKAGING.sum do |rel|
          path = File.join(workdir, rel)
          if File.directory?(path)
            Dir.glob(File.join(path, "**", "*"), File::FNM_DOTMATCH).count { |file| File.file?(file) }
          else
            File.file?(path) ? 1 : 0
          end
        end
        return Nabu::Adapter::DiscoverySkips.new if packaging.zero?

        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: packaging,
          notes: ["#{packaging} zip packaging file(s) skipped by rule — __MACOSX AppleDouble forks, .DS_Store"]
        )
      end

      private

      def parser
        @parser ||= AshliEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_paths(workdir)
        Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml"))
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "ashli: downloaded artifact misses the release sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "Zenodo records are immutable; verify #{RECORD_URL} before re-pinning"
      end
    end
  end
end
