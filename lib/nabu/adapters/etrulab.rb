# frozen_string_literal: true

require_relative "etrulab_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # EtruLab Pilot Corpus — EpiDoc editions of the first 474 numbers of
    # Carl Pauli's Corpus Inscriptionum Etruscarum, Vol. I (Leipzig,
    # 1893–1902): the Etruscan inscriptions of Fiesole, Volterra, Siena and
    # its territory, Arezzo and Cortona, mostly funerary (ossuaries, urn
    # lids, tiles, cippi), with the Latin and bilingual epitaphs Pauli
    # printed in the same contexts. Read from the printed plates by a
    # model, every transcription then checked by hand against the print
    # (Francesca Ribezzi; EtruLab, Zenodo 10.5281/zenodo.25460388, v0.1.1,
    # 2026-12-20). The EtrulabEpidocParser dialect over a pinned ZipFetch
    # (the AshLI shape: a Zenodo record is immutable, the sha256 a hard pin).
    #
    # == Delivery grains (the Zenodo record, read 2026-12-24)
    #
    # - CIE-I_tit.1_474_epidoc_xml.zip — 425 EpiDoc records, one per
    #   transcribed CIE number (CIE_<n>.xml, sub-numbers like 52a/52b/52c):
    #   TAKEN, one document each. The zip holds nothing else.
    # - CIE-I_tit.1_474.json — the same 444 entries as structured records
    #   (425 transcribed + 19 Pauli printed no reading for, which have no
    #   text: textVerified ""). Not fetched: everything the XML carries is
    #   there, and the 19 text-less entries would be empty documents.
    # - README.md, TECHNICAL_OVERVIEW.md, CITATION.cff and two screenshots
    #   of the project's review tools: documentation, not fetched.
    # Reconciliation: upstream advertises 444 inscriptions = the 425 taken
    # + 19 without a printed reading; residue 0.
    #
    # == Text quality
    #
    # The transcriptions are a model's reading of Pauli's plates, each
    # checked against the print by hand ("verificationTier":
    # "human_verified" on all 444); the descriptive metadata (object,
    # material, find region, holding collection) and the English
    # commentary are model-extracted from Pauli's Latin apparatus and not
    # yet checked — they ride metadata, never the text.
    #
    # == The same inscription in open-etruscan
    #
    # 313 of the 425 CIE numbers are also rows of the held open-etruscan
    # source ("CIE <n>"). They are distinct editions, not twins (274 read
    # differently letter for letter; open-etruscan's CIE rows are machine
    # extraction), so nothing is skipped: each EtruLab record names its
    # counterpart (metadata open_etruscan, a reference edge under producer
    # etrulab). See EtrulabEpidocParser::OPEN_ETRUSCAN_CIE.
    #
    # == License
    #
    # The Zenodo record's license: cc-by-4.0, and each record's
    # availability: "Creative Commons Attribution 4.0 International (CC BY
    # 4.0)" — "Original structured metadata, English summaries, and
    # TEI/EpiDoc XML encodings are licensed under CC BY 4.0; source
    # epigraphic texts and printed facsimiles from C. Pauli, Corpus
    # Inscriptionum Etruscarum, Vol. I (1893–1902), are in the Public
    # Domain." → attribution.
    class Etrulab < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "etrulab"
      RECORD_URL = "https://zenodo.org/records/25460388"
      ZIP_URL = "https://zenodo.org/api/records/25460388/files/CIE-I_tit.1_474_epidoc_xml.zip/content"
      RELEASE_SHA256 = "c0426b44bebc0114ca7aa2c54b84e5a5b6eb60595792a663a1b035608903f83e"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "EtruLab Pilot Corpus — CIE Vol. I nos. 1–474 in EpiDoc (Francesca Ribezzi, EtruLab)",
        license: "CC BY 4.0 — the Zenodo record's license (cc-by-4.0, record 25460388, DOI " \
                 "10.5281/zenodo.25460388) and each record's availability statement; Pauli's printed " \
                 "texts are in the public domain",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "epidoc-inscription"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "CIE-I_tit.1_474_epidoc_xml.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: SLUG)
      end

      # +pin+ overrides the release sha (tests).
      def initialize(pin: RELEASE_SHA256)
        super(translations: false)
        @pin = pin
      end

      # Download + verify the hard sha pin + unpack (prepare → pin →
      # mass-deletion breaker → complete); a 304 replays the stored pin.
      # The zip's single top-level directory (epidoc_xml/) is stripped, so
      # the records land at the workdir root.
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
        raise Nabu::FetchError, "etrulab fetch failed into #{workdir}: #{e.message}"
      end

      # The counterpart census rides the discovery line: how many records
      # name a held open-etruscan edition. Nothing is skipped.
      def discovery_skips(workdir)
        cies = record_paths(workdir).map { |path| File.basename(path, ".xml").delete_prefix("CIE_") }
        shared = cies.count { |cie| EtrulabEpidocParser::OPEN_ETRUSCAN_CIE.include?(cie) }
        return Nabu::Adapter::DiscoverySkips.new if shared.zero?

        Nabu::Adapter::DiscoverySkips.new(
          notes: ["#{shared} of #{cies.size} records also held in open-etruscan under the same CIE number " \
                  "— distinct editions, both kept, each record naming its counterpart"]
        )
      end

      private

      def parser
        @parser ||= EtrulabEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_paths(workdir)
        Dir.glob(File.join(workdir, "CIE_*.xml"))
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "etrulab: downloaded artifact misses the release sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "Zenodo records are immutable; verify #{RECORD_URL} before re-pinning"
      end
    end
  end
end
