# frozen_string_literal: true

require_relative "ginza_tei_parser"

module Nabu
  module Adapters
    # The Left Ginza (ginza smala), books 1–3 of the Ginzā Rabbā, the holy
    # book of the Mandaeans, in the critical edition of Bogdan Burtea made at
    # the Berlin-Brandenburg Academy of Sciences and Humanities (DFG project
    # 459623564, 2021–2025; digital edition by TELOTA, ginza.bbaw.de). The
    # text is that of the lead manuscript A (Paris, BnF, Code Sabéen 1,
    # written 1560 by Ram Bahtiar), in the scholarly Latin transliteration
    # after Macuch (ʿayin as e), with a better reading of another witness
    # taken where A fails; the apparatus collates eleven more manuscripts
    # (B–L, 1615–1876) and the Sydney print of 1998 (S). Parser family
    # ginza-tei.
    #
    # == Upstream (read 2026-12-27, release 1.0.0, commit 5d18715d4f46, 2025-09-09)
    #
    # github.com/telota/ginza_digitale_edition — the edition's static site
    # (593 KB packed). Its public/data/ serves eight files: the critical text
    # (ginza_smala_manuscripts.xml, 2,694,184 bytes: 110 pages, 2,670 lb
    # marks, 8,687 apparatus entries), the German translation
    # (ginza_smala_translation_de.xml, 382,397 bytes: 137 pages, 3,320
    # lines, 3 parts and 94 chapters), three glossaries keyed from the text
    # (terms 90, persons 34, places 8 entries), the introduction
    # (about_de), the bibliography (literature.bib, 108 entries) and a notes
    # file holding two test entries. The fetch is a sparse clone of
    # public/data with LICENSE, README.md and CITATION.cff.
    #
    # == Grains and the reconciliation
    #
    # Taken: the critical text as document urn:nabu:ginza:smala (myz),
    # passage = line of Petermann's edition, …:smala:34.17; the translation
    # as its sibling urn:nabu:ginza:smala-de (deu), keyed by the same
    # page.line. Read but not documents: the three glossaries (their labels
    # name each tagged term, person and place in the "entities" annotation).
    # Rule skips with a note: the glossaries, about_de, notes_de,
    # literature.bib. Any other file in public/data is unrecognized.
    #
    # Upstream's own count: the introduction gives the Left Ginza as 137
    # pages of Petermann's edition (parts S. 1–38,4; 38,5–74,2; 74,3–137,12).
    # Release 1.0.0's critical text reaches p. 110 (2,669 lines with text —
    # the 2,670 lb marks less one doubled on p. 34; about 18,300 words); the
    # translation all 137 (3,320 lines). Pages 1–110 pair line for line except
    # pp. 61 and 108, where the text has one line more than the translation
    # (its last line stands one-sided); pp. 111–137 are translation only.
    #
    # == Parts and chapters
    #
    # Only the translation divides the text into chapters; its book divs set
    # part two at 38.18 and part three at 74.3 (the introduction counts the
    # scribe's colophon 38.5–38.17 into part two; the critical text's own
    # book divs sit at the page ends 36/37 and 73/74). The "part" and
    # "chapter" of every line, on both sides, are the translation's, read
    # by page.line.
    #
    # == Licence
    #
    # The edition site's footer: "Alle Seiteninhalte unterliegen der Creative
    # Commons Lizenz CC-BY 4.0"; the repository's LICENSE: MIT, "Copyright
    # (c) 2025 / Berlin-Brandenburgische Akademie der Wissenschaften / TELOTA
    # - The electronic Life of the Academy"; the site's citation: "Ginzā
    # Rabbā [Digitale Edition]. Bearbeitet von
    # Bogdan Burtea. Herausgegeben von der Berlin-Brandenburgische Akademie
    # der Wissenschaften, Berlin 2025." → attribution.
    class Ginza < Nabu::Adapter
      SLUG = "ginza"
      REPO_URL = "https://github.com/telota/ginza_digitale_edition.git"
      DATA_DIR = "public/data"
      SPARSE_PATHS = [DATA_DIR, "LICENSE", "README.md", "CITATION.cff"].freeze
      URN = "urn:nabu:ginza:smala"
      GERMAN_URN = "#{URN}-de".freeze
      TEXT_FILE = "ginza_smala_manuscripts.xml"
      TRANSLATION_FILE = "ginza_smala_translation_de.xml"
      GLOSSARY_FILES = %w[ginza_smala_glossary_terms_de.xml ginza_smala_glossary_persons_de.xml
                          ginza_smala_glossary_places_de.xml].freeze
      SKIPPED = {
        "ginza_smala_glossary_terms_de.xml" => "the glossary of terms — its labels name the tagged terms",
        "ginza_smala_glossary_persons_de.xml" => "the glossary of persons — its labels name the tagged persons",
        "ginza_smala_glossary_places_de.xml" => "the glossary of places — its labels name the tagged places",
        "ginza_smala_about_de.xml" => "the edition's introduction, not text of the Ginza",
        "ginza_smala_notes_de.xml" => "the commentary notes file (two test entries in release 1.0.0)",
        "ginza_smala_literature.bib" => "the edition's bibliography"
      }.freeze
      TRANSLATOR = "Bogdan Burtea"

      CREDIT = "Ginzā Rabbā [Digitale Edition]. Bearbeitet von Bogdan Burtea. Herausgegeben von der " \
               "Berlin-Brandenburgische Akademie der Wissenschaften, Berlin 2025 (ginza.bbaw.de)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Ginzā Rabbā — the Left Ginza in Mandaic, critical edition and German translation (B. Burtea, BBAW)",
        license: "CC BY 4.0 (the edition site's footer, verbatim: \"Alle Seiteninhalte unterliegen der " \
                 "Creative Commons Lizenz CC-BY 4.0\"); the repository's LICENSE is MIT (\"Copyright (c) " \
                 "2025 Berlin-Brandenburgische Akademie der Wissenschaften / TELOTA - The electronic " \
                 "Life of the Academy\") with the notice kept",
        license_class: "attribution",
        upstream_url: "https://github.com/telota/ginza_digitale_edition",
        parser_family: "ginza-tei",
        credit: CREDIT
      )

      # The critical text is the text of manuscript A with better readings
      # taken from the others; it is dated by A, the witness it reproduces
      # (class artifact). The introduction dates no composition.
      TEXT_DATE = {
        "not_before" => 1560, "not_after" => 1560, "class" => "artifact",
        "raw" => "manuscript A, Paris BnF Code Sabéen 1, the lead manuscript of the edition, written 1560 " \
                 "(968 A.H.) by Ram Bahtiar son of Bihram Šadan; the other witnesses 1615–1876. The " \
                 "introduction: the tracts were probably collected into a codex only after contact with Islam"
      }.freeze

      DOCUMENTS = {
        URN => { file: TEXT_FILE, language: "myz",
                 title: "Ginzā Rabbā — the Left Ginza, books 1–3 (critical text, ed. Burtea)" },
        GERMAN_URN => { file: TRANSLATION_FILE, language: "deu",
                        title: "Ginzā Rabbā — the Left Ginza, books 1–3 (German translation, Burtea)" }
      }.freeze

      def self.manifest = MANIFEST

      # +translations+: the registry posture — discover also yields the
      # German sibling.
      def initialize(translations: false)
        super()
        @translations = translations
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        DOCUMENTS.each do |urn, spec|
          next if urn == GERMAN_URN && !@translations

          path = File.join(workdir, DATA_DIR, spec[:file])
          next unless File.file?(path)

          metadata = urn == GERMAN_URN ? { "kind" => "translation" } : {}
          yield Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: File.expand_path(path), metadata: metadata)
        end
      end

      def discovery_skips(workdir)
        dir = File.join(workdir, DATA_DIR)
        files = Dir.exist?(dir) ? Dir.children(dir).select { |name| File.file?(File.join(dir, name)) }.sort : []
        others = files - DOCUMENTS.values.map { |spec| spec[:file] }
        known, unknown = others.partition { |name| SKIPPED.key?(name) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: known.size, unrecognized: unknown.size,
          notes: known.map { |name| "#{DATA_DIR}/#{name}: skipped by rule — #{SKIPPED.fetch(name)}" } +
                 unknown.map { |name| "#{DATA_DIR}/#{name}: unrecognized — not a release 1.0.0 file, review" }
        )
      end

      def parse(document_ref)
        spec = DOCUMENTS.fetch(document_ref.id)
        dir = File.dirname(document_ref.path)
        lines = parser(dir).lines(document_ref.path)
        divisions = division_map(dir, document_ref, lines)
        document = Nabu::Document.new(urn: document_ref.id, language: spec[:language], title: spec[:title],
                                      canonical_path: document_ref.path, metadata: metadata(document_ref))
        lines.each_with_index do |line, sequence|
          suffix = "#{line.page}.#{line.line}"
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{suffix}", language: spec[:language],
                                        text: line.text, sequence: sequence,
                                        annotations: annotations(line, divisions[suffix]))
        end
        raise ParseError, "#{document_ref.path}: no lines" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      def parser(dir)
        glossary = GinzaTeiParser.glossary(GLOSSARY_FILES.map { |name| File.join(dir, name) })
        GinzaTeiParser.new(glossary: glossary)
      end

      # page.line => [part, chapter], from the translation file's divisions;
      # the translation document reads its own lines.
      def division_map(dir, document_ref, lines)
        unless document_ref.id == GERMAN_URN
          path = File.join(dir, TRANSLATION_FILE)
          lines = File.file?(path) ? GinzaTeiParser.new.lines(path) : []
        end
        lines.to_h { |line| ["#{line.page}.#{line.line}", [line.part, line.chapter]] }
      end

      def metadata(document_ref)
        if document_ref.id == GERMAN_URN
          { "kind" => "translation", "translator" => TRANSLATOR }
        else
          { "date" => TEXT_DATE.dup, "lead_manuscript" => "Paris, Bibliothèque nationale de France, Code Sabéen 1 (A)",
            "editor" => TRANSLATOR }
        end
      end

      def annotations(line, division)
        part, chapter = division
        {
          "page" => line.page, "line" => line.line, "part" => part, "chapter" => chapter,
          "apparatus" => (line.apparatus unless line.apparatus.empty?),
          "entities" => (line.entities unless line.entities.empty?)
        }.compact
      end
    end
  end
end
