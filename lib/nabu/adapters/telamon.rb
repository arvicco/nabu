# frozen_string_literal: true

require_relative "source_read"
require_relative "telamon_epidoc_parser"
require_relative "epidoc_inscription_adapter"

module Nabu
  module Adapters
    # Telamon — the ancient Greek inscriptions of Bulgaria as the Telamon
    # project of Sofia University ("Св. Климент Охридски") re-encoded them
    # in EpiDoc from Georgi Mihailov's Inscriptiones Graecae in Bulgaria
    # repertae (IGBulg II, III and V), with editorial revisions by Nikolay
    # Sharankov and others, lemmatized inline, a Bulgarian/English header
    # and Bulgarian and English translations on a third of the records
    # (github.com/DHLabUniSofia/Telamon-EFES; site telamon.uni-sofia.bg).
    # The TelamonEpidocParser dialect over a SPARSE GitFetch: the repository
    # is a 290 MB EFES application; the cone takes the EpiDoc records (2.2
    # MB) and the two place lists they point into.
    #
    # == Census (2027-01-01, commit 98580d9cde20, the repository's last
    # commit, 2020-08-06)
    #
    # Delivery grains upstream serves, and which the adapter takes:
    # - webapps/ROOT/content/xml/epidoc/<vol>_<number>[bis][_new].xml —
    #   174 files; every one carries a Greek edition div. 172 distinct
    #   IGBulg numbers: TAKEN, one document each (II 1, III 169, V 2).
    # - A file whose number has a _new twin (III_1090.xml beside
    #   III_1090_new.xml — the 2018 draft the 2019 revision replaced):
    #   REJECTED by rule, the _new file is the record.
    # - A _test file (II_727_test.xml, an encoder's trial copy of
    #   II_0727.xml): REJECTED by rule.
    # - content/xml/authority/ (21 lists — only findsp.xml and origloc.xml
    #   are fetched, for the place ids), indices/, the EFES application,
    #   the site templates: outside the cone.
    # Reconciliation: 174 files = 172 taken + 2 skipped by rule.
    #
    # Dry parse of the pin (2027-01-01, 0.4 s): 172 records + 121
    # translation siblings (61 Bulgarian, 60 English) = 293 documents; 909
    # edition lines and 121 translation paragraphs (1,030 passages), 1,197
    # lemmatized words, 0 parse errors; dated 50 (99–400 CE), findspot named
    # on every record (GeoNames on 164, Pleiades on 79).
    #
    # The live site has grown past this repository (it now serves IGBulg
    # I and IV numbers and Telamon's own new finds, "Tlmn3_…", from its own
    # database); the repository is the deposited route and the one taken.
    #
    # == Licence
    #
    # The records carry no availability or licence statement of their
    # own. The repository's LICENSE is the Apache License 2.0 — the licence
    # of the EFES/Kiln platform the repository forks (its README describes
    # the platform, not the data). The publication's own statement, in the
    # site templates inside the same repository
    # (assets/translations/messages_en.xml, key footer-license) and in the
    # live site's footer (read 2027-01-01): "Licensed under Creative
    # Commons Attribution-NonCommercial 4.0 International" — the statement
    # about the inscriptions, taken at face value → nc.
    class Telamon < Nabu::Adapter
      include EpidocInscriptionAdapter

      SLUG = "telamon"
      REPO_URL = "https://github.com/DHLabUniSofia/Telamon-EFES"
      XML_DIR = File.join("webapps", "ROOT", "content", "xml")
      RECORDS_DIR = File.join(XML_DIR, "epidoc")
      AUTHORITY_FILES = %w[findsp.xml origloc.xml].freeze
      SPARSE_PATHS = (["/#{RECORDS_DIR}/"] + AUTHORITY_FILES.map { |name| "/#{XML_DIR}/authority/#{name}" }).freeze
      RECORD_FILENAME = TelamonEpidocParser::FILE_NUMBER
      # word-list: the translation languages' titles beyond the family's list
      TITLES = EpidocInscriptionAdapter::TRANSLATION_TITLES.merge("bul" => "Bulgarian").freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Telamon — the ancient Greek inscriptions of Bulgaria (IGBulg, ed. G. Mihailov; re-encoded by " \
              "the Telamon project, Sofia University)",
        license: "The records state no licence of their own. The publication's statement (the site footer, " \
                 "also in the repository's site templates): \"Licensed under Creative Commons " \
                 "Attribution-NonCommercial 4.0 International\" (https://creativecommons.org/licenses/by-nc/4.0/). " \
                 "The repository's LICENSE file is the Apache License 2.0 of the EFES/Kiln platform it forks. " \
                 "Cite: Telamon Project, Sofia University \"St. Kliment Ohridski\"",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "epidoc-inscription"
      )

      def self.manifest = MANIFEST

      # One shallow sparse clone; no paced requests.
      def self.fetch_declaration = { requests: 1, delay: 0.0 }

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      # The superseded drafts and the test copy, counted with their names.
      def discovery_skips(workdir)
        rejected = (record_files(workdir) - record_paths(workdir)).map { |path| File.basename(path) }.sort
        strays = Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml")).map { |path| File.basename(path) }
                                                                   .grep_v(RECORD_FILENAME).sort
        notes = rejected.map do |name|
          reason = name.include?("_test") ? "an encoder's test copy" : "superseded by its _new revision"
          "#{name}: #{reason} — skipped by rule"
        end
        notes += strays.map { |name| "#{name}: not an inscription file name" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: rejected.size, unrecognized: strays.size, notes: notes)
      end

      private

      def parser
        @parser ||= TelamonEpidocParser.new(urn_prefix: "urn:nabu:#{SLUG}:")
      end

      def record_files(workdir)
        Dir.glob(File.join(workdir, RECORDS_DIR, "*.xml")).select { |path| RECORD_FILENAME.match?(File.basename(path)) }
      end

      # One file per IGBulg number: never a _test copy; the _new revision
      # over its plain twin.
      def record_paths(workdir)
        record_files(workdir).reject { |path| File.basename(path).include?("_test") }
                             .group_by { |path| TelamonEpidocParser.record_id(path) }
                             .map { |_id, paths| paths.find { |path| path.end_with?("_new.xml") } || paths.first }
      end

      # The family's record refs with Bulgarian among the sibling languages.
      def record_refs(path)
        base = base_urn(path)
        refs = [Nabu::DocumentRef.new(source_id: manifest.id, id: base, path: path)]
        return refs unless @translations

        languages = begin
          parser.siblings(path).translations
        rescue ParseError
          []
        end
        refs + languages.map do |language|
          Nabu::DocumentRef.new(source_id: manifest.id, id: "#{base}-#{TelamonEpidocParser::SUFFIXES.fetch(language)}",
                                path: path, metadata: { "kind" => "translation", "language" => language })
        end
      end

      def parse_translation(document_ref, language)
        base = base_urn(document_ref.path)
        original = parser.parse(document_ref.path, urn: base)
        anchor = original.first&.urn&.delete_prefix("#{base}:")
        label = "#{TITLES.fetch(language)} translation"
        document = Nabu::Document.new(
          urn: document_ref.id, language: language,
          title: original.title ? "#{original.title} — #{label}" : label,
          canonical_path: document_ref.path, metadata: { "kind" => "translation" },
          license_override: original.license_override
        )
        parser.translations(document_ref.path, anchor_suffix: anchor).fetch(language, [])
              .each_with_index do |(cite, text, corresp), sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{cite}", language: language, text: text,
                                        sequence: sequence, annotations: corresp ? { "corresp" => corresp } : {})
        end
        if document.empty?
          raise ParseError,
                "#{document_ref.path}: no #{language} translation prose for #{document_ref.id}"
        end

        document
      rescue ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end
    end
  end
end
