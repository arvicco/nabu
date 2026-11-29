# frozen_string_literal: true

require_relative "source_read"
require_relative "efes_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # Inscriptions of Roman Tripolitania (IRT2021) — the Latin, Greek and
    # Punic (Neo-Punic and Latino-Punic) inscriptions of Roman
    # Tripolitania (western Libya: Lepcis Magna, Oea, Sabratha, the
    # pre-desert forts), Joyce Reynolds and J. B. Ward-Perkins' 1952 corpus
    # as republished digitally in 2009 and enlarged in 2021 by Gabriel
    # Bodard, Charlotte Roueché, Caroline Barron and Irene Vagionakis with
    # every inscription published since (github.com/IRT2021/IRT-EFES; site
    # irt2021.inslib.kcl.ac.uk). The EfesEpidocParser dialect over a
    # SPARSE GitFetch: the repo is a 1.8 GB EFES application with its
    # images; the cone takes only the EpiDoc records (16 MB).
    #
    # == Census (2026-11-29, commit 9959aceb3c73, full shallow clone)
    #
    # Delivery grains upstream serves, and which the adapter takes:
    # - webapps/ROOT/content/xml/epidoc/IRT<nnnn><suffix>.xml — 1,618
    #   records. 1,604 carry an edition div: TAKEN, one document each.
    # - The 14 records WITHOUT an edition div (IRT0015, 0016, 0087, 0102,
    #   0261, 0261a, 0262, 0351, 0608, 0627, 0652, 0653, 0855, 1233) are
    #   cross-reference stubs ("See now 1000, of which this is a
    #   fragment") and group introductions (the Ain Zara cemetery):
    #   REJECTED by rule — discovery_skips, never a document.
    # - webapps/ROOT/content/Deleted entries/ (17 withdrawn records),
    #   content/xml/authority (17 lists), the site prose and the EFES
    #   application: REJECTED at the fetch (outside the sparse cone).
    #
    # Documents by language: lat 1,438 · grc 96 · xpu-Latn 69 (Latino-Punic
    # — Punic in the Latin alphabet) · und 1; Neo-Punic textparts tagged
    # xpu (33 lines, transliterated in Latin letters by the editors). 151
    # records are the Bu Njem ostraka merged from papyri.info (HGV/DDbDP
    # ids, Pleiades/GeoNames keyword refs, CC BY 4.0). 15 editions hold no
    # text (metadata-only documents). Translation siblings: English 1,582,
    # Italian 70, French 25, German 3, Arabic 1.
    #
    # Dry parse of the pin (2026-11-29, 2.1 s): 3,285 documents (1,604
    # records + 1,681 translation siblings) / 10,465 passages (8,355
    # edition lines + 2,110 translation paragraphs), 14,481 lemmatized
    # words, 0 parse errors, 14 skipped by rule. Reconciliation: the site's
    # inscription index (irt2021.inslib.kcl.ac.uk/en/inscriptions/, read
    # 2026-11-29) links 1,618 records = 1,604 taken + 14 stubs skipped.
    #
    # == Fetch route and licence (the two-layer story)
    #
    # The same files are deposited on figshare (10.18742/19312202.v1,
    # epidoc.zip, 2022-05-17 — byte-identical to the repo's epidoc/ tree at
    # this census) under CC BY-NC-SA 4.0, and the site footer says CC
    # BY-NC-SA 4.0 too; but every record's own <availability> states its
    # licence — CC BY 2.0 UK (1,467) or CC BY 4.0 (the 151 papyri.info
    # ostraka) — and the record's own statement governs (the house rule for
    # in-file statements). The GitHub repo is the route that delivers the
    # records as their editors published them, live → attribution.
    class Irt < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "irt"
      REPO_URL = "https://github.com/IRT2021/IRT-EFES"
      RECORDS_DIR = File.join("webapps", "ROOT", "content", "xml", "epidoc")
      SPARSE_PATHS = [RECORDS_DIR].freeze
      RECORD_FILENAME = /\AIRT\d+[a-z]*\.xml\z/
      EDITION_MARKER = /<div\b[^>]*\btype="edition"/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IRT2021 — Inscriptions of Roman Tripolitania (Reynolds, Ward-Perkins, Bodard, Roueché et al.; " \
              "King's College London)",
        license: "Each record's own <availability> governs: \"Creative Commons licence Attribution UK 2.0 " \
                 "(http://creativecommons.org/licenses/by/2.0/uk/). All reuse or distribution of this work must " \
                 "contain somewhere a link back to the URL http://inslib.kcl.ac.uk/\" (1,467 records) or " \
                 "\"Creative Commons licence Attribution 4.0 (http://creativecommons.org/licenses/by/4.0/)\" " \
                 "(151 papyri.info ostraka); the figshare deposit 10.18742/19312202 and the site footer state " \
                 "CC BY-NC-SA 4.0",
        license_class: "attribution",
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

      # The edition-less stubs (class note), counted with their names.
      def discovery_skips(workdir)
        stubs = record_files(workdir).reject { |path| edition?(path) }
        return Nabu::Adapter::DiscoverySkips.new if stubs.empty?

        names = stubs.map { |path| File.basename(path, ".xml") }.sort
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: stubs.size,
          notes: ["#{stubs.size} record(s) without an edition div skipped by rule — cross-reference stubs and " \
                  "group introductions: #{names.join(', ')}"]
        )
      end

      private

      def parser
        @parser ||= EfesEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_files(workdir)
        Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml")).select { |path| RECORD_FILENAME.match?(File.basename(path)) }
      end

      def record_paths(workdir)
        record_files(workdir).select { |path| edition?(path) }
      end

      # A raw byte peek (no parse): the edition div's opening tag.
      def edition?(path)
        EDITION_MARKER.match?(SourceRead.utf8_file(path, label: "IRT record"))
      end
    end
  end
end
