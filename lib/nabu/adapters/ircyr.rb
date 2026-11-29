# frozen_string_literal: true

require_relative "efes_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # Inscriptions of Roman Cyrenaica (IRCyr2020) — the Greek and Latin
    # inscriptions of Roman Cyrenaica (eastern Libya: Cyrene, Apollonia,
    # Ptolemais, Teucheira, Berenice and their territories), edited by
    # Joyce Reynolds, Charlotte Roueché, Gabriel Bodard et al. and
    # published through EFES by King's Digital Lab (github.com/
    # kingsdigitallab/ircyr-efes; site ircyr2020.inslib.kcl.ac.uk). A thin
    # composition of the EfesEpidocParser dialect with a SPARSE GitFetch:
    # the repo is a whole EFES/Kiln web application (182 MB — Jetty, Solr,
    # Sesame, XSLT), and the cone takes only the EpiDoc records.
    #
    # == Census (2026-11-29, commit 52f22b8e7e35, full shallow clone)
    #
    # Delivery grains upstream serves, and which the adapter takes:
    # - webapps/ROOT/content/xml/epidoc/<series>.<n>.xml — 2,360 inscription
    #   records, one EpiDoc TEI file each (series A Apollonia 84, B
    #   Berenice 78, C Cyrene 767, M 292, P Ptolemais 413, T Teucheira
    #   726): TAKEN, one document per record.
    # - webapps/ROOT/content/DeletedDuplicates/ (28 superseded duplicate
    #   records), content/xml/authority/ (16 authority lists: places,
    #   institutions, bibliography, emperors…), content/xml/indices,
    #   content/xml/tei (site prose), content/lists, content/images, and
    #   the EFES application tree: REJECTED at the fetch (outside the
    #   sparse cone) — never inscriptions, or superseded ones.
    #
    # Every record carries exactly one edition div: grc 2,119 · la 205 ·
    # 36 language-less bilingual editions whose ab/textpart carry the
    # tags (2 stay und). 6 editions hold no text (metadata-only documents,
    # text_layer none); 5 lb-less editions fall back to one :text passage;
    # 3 records carry an unnumbered lb (document-order numbering, marked).
    # Translations (sibling documents through the adapter): English 2,355
    # (the corpus's point — Reynolds' translations), Italian 418, German
    # 145, Arabic 33, French 31; two records spell English "e" (not mapped
    # — never repaired) and one carries a Latin rendering (not a modern
    # translation; not served).
    #
    # Dry parse of the pin (2026-11-29, 3.5 s): 5,342 documents (2,360
    # records + 2,982 translation siblings) / 15,209 passages (11,476
    # edition lines + 3,733 translation paragraphs), 13,128 lemmatized
    # words, 0 parse errors, 0 skips. Reconciliation: the site's
    # inscription index (ircyr2020.inslib.kcl.ac.uk/en/inscriptions/, read
    # 2026-11-29) links 2,360 records — every one taken.
    #
    # == License
    #
    # Each record's <availability>: "Creative Commons licence Attribution
    # UK 2.0 (http://creativecommons.org/licenses/by/2.0/uk/) All reuse or
    # distribution of this work must contain somewhere a link back to the
    # URL http://inslib.kcl.ac.uk/" (2,111 records) → attribution. The
    # repo LICENSE is the Apache 2.0 licence of the EFES software, not the
    # data. 249 records carry an EMPTY <availability>; for them the site
    # footer's CC BY-NC-SA 4.0 governs → license_override "nc" (the
    # parser's class note).
    class Ircyr < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "ircyr"
      REPO_URL = "https://github.com/kingsdigitallab/ircyr-efes"
      RECORDS_DIR = File.join("webapps", "ROOT", "content", "xml", "epidoc")
      SPARSE_PATHS = [RECORDS_DIR].freeze
      RECORD_FILENAME = /\A[ABCMPT]\.\d+[a-z]*\.xml\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "IRCyr2020 — Inscriptions of Roman Cyrenaica (Reynolds, Roueché, Bodard et al.; King's College London)",
        license: "CC BY 2.0 UK in each record's <availability> (\"Creative Commons licence Attribution UK 2.0 " \
                 "(http://creativecommons.org/licenses/by/2.0/uk/) All reuse or distribution of this work must " \
                 "contain somewhere a link back to the URL http://inslib.kcl.ac.uk/\", 2,111 of 2,360 records); " \
                 "the 249 records with an empty <availability> fall under the site's CC BY-NC-SA 4.0 " \
                 "(ircyr2020.inslib.kcl.ac.uk, read 2026-11-29) as per-document overrides",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "epidoc-inscription"
      )

      def self.manifest = MANIFEST

      # TM/EDH/EDCS/PHI concordances → reference edges (producer ircyr).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: SLUG)
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      def parser
        @parser ||= EfesEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_paths(workdir)
        Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml")).select { |path| RECORD_FILENAME.match?(File.basename(path)) }
      end
    end
  end
end
