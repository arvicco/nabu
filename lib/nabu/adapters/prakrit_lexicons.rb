# frozen_string_literal: true

require_relative "bollee_glossary_parser"
require_relative "trivikrama_desya_parser"

module Nabu
  module Adapters
    # Andrew Ollett's Prakrit Lexicons repository (github.com/aso2101/
    # prakrit_lexicons; "The texts are made available under a CC 4.0 BY-SA
    # license unless stated otherwise") — the library's first Prakrit
    # dictionary entries, read as two shelves, language pra:
    #
    #   bollee-bkbh       Willem Bollée's glossary of selected words of the
    #                     Bṛhatkalpabhāṣya (Stuttgart 1998), each Prakrit
    #                     lemma with its Sanskrit equivalent, the
    #                     dictionaries that lack it, and the verses citing
    #                     it — through BolleeGlossaryParser, the tolerant
    #                     reader of the half-converted file
    #   trivikrama-desya  the 846 dēśya words (+ Vaidya's 462A) of
    #                     Trivikrama's Prākṛtānuśāsana 3.4.72 (13th c.),
    #                     with Sanskrit glosses, the Dēśīnāmamālā
    #                     cross-references and the manuscript variants
    #
    # Language pra, the collective: upstream tags no finer Prakrit, and
    # the same author's TEI of the sister Vyavahārabhāṣya and of the
    # Ācāranirukti (held prakrit-texts) is coded pra-Latn.
    #
    # == Delivery grains (census at HEAD 625630477, 2026-05-25)
    #
    # Taken: EditedGlossary-Brhatkalpabhasya.txt (6,423 lines: 1 header,
    # 89 blank, 5,085 read rows, 1,248 left unread — the conversion stops
    # being row-shaped part-way through; see the parser) and
    # trivikrama-words.txt + trivikrama-dēśyā-ISO.csv (847 serials each).
    # Skipped by rule (counted in discovery_skips, never parsed):
    #
    # - Brhatkalpabhasya_Glossary_a.csv — the letter a only, the same rows
    #   the EditedGlossary file already carries;
    # - Glossary-Brhatkalpabhasya.txt — Bollée's LaTeX source before any
    #   conversion; Abbreviations-, Bibliography-, Prefatory- and
    #   SanskritWords-Brhatkalpabhasya.txt — the book's apparatus;
    # - dēśīnāmamālā.xml and pāiyalacchī.txt — Hēmacandra's and Dhanapāla's
    #   lexica as running TEI/plain text with no entry markup; both are
    #   already held as documents of prakrit-texts (DēNāMā, PāiLaNā), and
    #   their tabular forms live only in Google Sheets outside the repo;
    # - trivikrama-dēśyāḥ.txt (Ollett's first, unfinished keying),
    #   trivikrama-overflow.txt (the tatsama/tadbhava words Vaidya prints
    #   apart) and trivikrama-dēśyāḥ.pdf (the scan).
    #
    # Expected first sync: bollee-bkbh 5,085 entries, trivikrama-desya 847.
    class PrakritLexicons < Nabu::Adapter
      REPO_URL = "https://github.com/aso2101/prakrit_lexicons"
      LANGUAGE = "pra"

      Part = Data.define(:slug, :filename, :sidecar_glob, :title)
      PARTS = [
        Part.new(slug: "bollee-bkbh", filename: "EditedGlossary-Brhatkalpabhasya.txt", sidecar_glob: nil,
                 title: "Bollée, Bṛhat-kalpa-bhāṣya: Glossary of Selected Words (1998)"),
        Part.new(slug: "trivikrama-desya", filename: "trivikrama-words.txt", sidecar_glob: "trivikrama-d*-ISO.csv",
                 title: "Trivikrama, Prākṛtānuśāsana 3.4.72: the dēśya words (ed. Vaidya 1954)")
      ].freeze

      # The lexical-content file types the skip census accounts for (the
      # README is documentation, not a grain).
      CONTENT_EXTENSIONS = %w[.txt .csv .xml .pdf].freeze

      # Every other upstream file, by what it is (the skip rule's notes).
      SKIPPED = {
        "Brhatkalpabhasya_Glossary_a.csv" => "letter a only — its rows are in the EditedGlossary file",
        "Glossary-Brhatkalpabhasya.txt" => "Bollée's LaTeX source before conversion",
        "Abbreviations-Brhatkalpabhasya.txt" => "the glossary's apparatus (abbreviations)",
        "Bibliography-Brhatkalpabhasya.txt" => "the glossary's apparatus (bibliography)",
        "Prefatory-Brhatkalpabhasya.txt" => "the glossary's apparatus (preface)",
        "SanskritWords-Brhatkalpabhasya.txt" => "the glossary's apparatus (Sanskrit word index)",
        "trivikrama-overflow.txt" => "the tatsama/tadbhava words Vaidya prints apart, unkeyed prose",
        "trivikrama-dēśyāḥ.txt" => "the first, unfinished keying of the list",
        "trivikrama-dēśyāḥ.pdf" => "the scan of Vaidya's pages",
        "dēśīnāmamālā.xml" => "running TEI without entry markup; held as prakrit-texts DēNāMā",
        "pāiyalacchī.txt" => "running verse text without entry markup; held as prakrit-texts PāiLaNā"
      }.transform_keys { |name| Normalize.nfc(name) }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "prakrit-lexicons",
        name: "Prakrit Lexicons (A. Ollett) — Bollée's Bṛhatkalpabhāṣya glossary and Trivikrama's dēśya words",
        license: "CC BY-SA 4.0 (repository README: \"The texts are made available under a CC 4.0 BY-SA " \
                 "license unless stated otherwise.\"; read 2026-12-24). Credit Andrew Ollett; Bollée's " \
                 "glossary files came to him from Thomas Oberlies",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "bollee-glossary"
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        PARTS.each do |part|
          path = find(workdir, part.filename) or next
          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{part.slug}:#{part.filename}",
                                      path: File.expand_path(path), metadata: { "dictionary" => part.slug })
        end
      end

      def discovery_skips(workdir)
        taken = PARTS.flat_map { |part| [part.filename, part.sidecar_glob] }.compact
        others = upstream_files(workdir).reject do |path|
          name = File.basename(path)
          taken.any? { |pattern| File.fnmatch(pattern, name) } || !CONTENT_EXTENSIONS.include?(File.extname(name))
        end
        notes = others.map do |path|
          name = Normalize.nfc(File.basename(path))
          "#{name}: #{SKIPPED.fetch(name, 'unrecognized upstream file')}"
        end
        unknown = others.count { |path| !SKIPPED.key?(Normalize.nfc(File.basename(path))) }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: others.size - unknown, unrecognized: unknown,
                                          notes: notes)
      end

      def parse(document_ref)
        part = PARTS.find { |p| p.slug == document_ref.metadata.fetch("dictionary") }
        document = Nabu::DictionaryDocument.new(slug: part.slug, language: LANGUAGE, title: part.title,
                                                canonical_path: document_ref.path)
        read(part, document_ref.path).entries.each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "prakrit-lexicons: #{document_ref.id}: #{e.message}"
      end

      # Per shelf: entries read and the line numbers the tolerant readers
      # left unread — the honest residue, reported, never guessed.
      def census(workdir)
        discover(workdir).to_h do |ref|
          part = PARTS.find { |p| p.slug == ref.metadata.fetch("dictionary") }
          result = read(part, ref.path)
          [part.slug, { entries: result.entries.size, unread_lines: result.unread_lines }]
        end
      end

      private

      def read(part, path)
        if part.sidecar_glob
          sidecar = Dir.glob(File.join(File.dirname(path), part.sidecar_glob)).min
          TrivikramaDesyaParser.new(language: LANGUAGE).read(path, sidecar)
        else
          BolleeGlossaryParser.new(language: LANGUAGE).read(path)
        end
      end

      def find(workdir, filename)
        upstream_files(workdir).select { |path| File.basename(path) == filename }.min
      end

      def upstream_files(workdir)
        Dir.glob(File.join(workdir, "**", "*")).select do |path|
          File.file?(path) && !path.include?("/#{ATTIC_DIRNAME}/") && !path.include?("/.git/") &&
            !File.basename(path).start_with?(".")
        end.sort
      end
    end
  end
end
