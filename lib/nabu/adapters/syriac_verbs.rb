# frozen_string_literal: true

require_relative "flat_csv_parser"
require_relative "../normalize"

module Nabu
  module Adapters
    # Classical Syriac Verbal Paradigms (Helen Sims-Williams and Shuan Osman
    # Karim, 2026; Zenodo doi:10.5281/zenodo.25500709, v1.0) — a Paralex
    # dataset of the Syriac verb: 467 verb lexemes from 300 roots in the six
    # common binyanim (peal, pael, afel, ethpeel, ethpaal, ettafal), every
    # lexeme inflected through the 61 cells of the paradigm (participles,
    # infinitive, perfect, imperfect as future and irrealis, present,
    # imperative), each cell at four levels of analysis (abstract,
    # morphological, phonological, phonetic form), in Thackston's Latin
    # transcription and an IPA-like phonemic one. The forms are generated
    # by the authors' scripts from stems and affixes, checked against
    # Thackston (1999), Dukhrana and the CAL; "Not all of the forms
    # included in this dataset are directly attested" (upstream README).
    #
    # Held as a dictionary shelf, one entry per lexeme: the headword is the
    # surface (phonetic-form) 3rd masculine singular perfect, the citation
    # form of the Syriac grammars; the body is the paradigm, one line per
    # cell with its surface form(s) in Thackston's transcription, the
    # morphological segmentation and the phonemic transcription; the root,
    # its inflection class and vowel patterns, and the binyan ride entry
    # annotations. The three deeper levels stay in canonical forms.csv for
    # the form resolver. The forms are Latin transcription, NOT Syriac
    # script: a resolver over Syriac-script text needs a transliteration
    # bridge first (the shelf is not wired into it).
    #
    # == Delivery grains (the repo, read 2026-12-26)
    #
    # paralex_data/forms.csv (the paradigm cells — TAKEN, 125,228 rows:
    # 31,307 per analysis level), lexemes.csv / roots.csv / cells.csv (the
    # lookup tables the entry reads), features-values.csv, tags.csv,
    # sounds.csv, graphemes.csv, sources.bib, the data sheet and the
    # Frictionless package (metadata, read by no entry). REJECTED by rule:
    # the generator inputs stems.csv, verbal_affixes.csv and
    # nominal_affixes.csv (templates and affixes, not forms of any lexeme;
    # counted in discovery_skips) and the two Python generators.
    #
    # == Route and pin
    #
    # The authors' git repository (github.com/helensimsw/syriac-verbs, "Code
    # and data for" the Zenodo record) via the shared git path. On
    # 2026-12-26 its tree equals the Zenodo v1.0 deposit file for file
    # (syriac_verbs.zip, 1,646,140 B, md5 5f46843c…: the same 21 files at
    # the same sizes). Upstream count: "paradigms of 467 verb lexemes,
    # belonging to 300 biconsonantal or triconsonantal roots" — 467
    # entries, residue 0.
    #
    # == License
    #
    # "The dataset is is licensed under CC BY-SA 4.0" (README, verbatim);
    # the Zenodo record's licence field: cc-by-sa-4.0 → attribution.
    class SyriacVerbs < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "syriac-verbs",
        name: "Classical Syriac Verbal Paradigms (Sims-Williams and Karim 2026, Paralex)",
        license: "CC BY-SA 4.0 (README, verbatim: \"The dataset is is licensed under CC BY-SA 4.0\"; Zenodo " \
                 "record 25500709 licence field cc-by-sa-4.0) — cite Sims-Williams, Helen, and Karim, Shuan " \
                 "Osman. 2026. Classical Syriac Verbal Paradigms [Data set]. Zenodo. " \
                 "https://doi.org/10.5281/zenodo.25500709",
        license_class: "attribution",
        upstream_url: "https://github.com/helensimsw/syriac-verbs",
        parser_family: "paralex-csv",
        credit: "Helen Sims-Williams and Shuan Osman Karim, Classical Syriac Verbal Paradigms (2026), CC BY-SA 4.0"
      )

      DICTIONARY_SLUG = "syriac-verbs"
      LANGUAGE = "syc"
      TITLE = "Classical Syriac Verbal Paradigms — 467 verbs through the 61 cells (Thackston's transcription)"
      DATA_DIR = "paralex_data"
      FORMS = "forms.csv"
      CITATION_CELL = "pst.pfv.ind.3.masc.sg"
      SURFACE = "phonetic form"
      GENERATOR_INPUTS = %w[stems.csv verbal_affixes.csv nominal_affixes.csv].freeze
      FORM_HEADERS = %w[lexeme cell orth_form analysed_orth_form phon_form analysis_tag overabundance_tag].freeze

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: manifest.upstream_url, workdir: workdir, progress: progress, force: force)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, DATA_DIR, FORMS)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{FORMS}",
                                    path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG })
      end

      def discovery_skips(workdir)
        held = GENERATOR_INPUTS.select { |name| File.file?(File.join(workdir, name)) }
        notes = []
        unless held.empty?
          notes << "#{held.size} generator input table(s) (#{held.join(', ')}) — stem templates and affixes, " \
                   "not forms of a lexeme"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: held.size, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        dir = File.dirname(document_ref.path)
        roots = table(File.join(dir, "roots.csv"), "root_id")
        labels = table(File.join(dir, "cells.csv"), "cell_id").transform_values { |row| row["traditional_label"] }
        cells = surface_cells(document_ref.path)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        each_row(File.join(dir, "lexemes.csv"), %w[lexeme_id root binyan gloss]) do |lexeme|
          document << build_entry(lexeme, roots[lexeme["root"]], cells.fetch(lexeme["lexeme_id"], {}), labels)
        end
        document
      end

      private

      def each_row(path, headers, &)
        FlatCsvParser.new(required_headers: headers).each_row(path, &)
      end

      def table(path, key)
        each_row(path, [key]).to_h { |row| [row[key], row] }
      end

      # { lexeme => { cell => [row …] } } — the surface (phonetic-form)
      # rows only, in file order (an overabundant cell has several).
      def surface_cells(path)
        cells = Hash.new { |hash, lexeme| hash[lexeme] = Hash.new { |h, cell| h[cell] = [] } }
        each_row(path, FORM_HEADERS) do |row|
          next unless row["analysis_tag"] == SURFACE

          cells[row["lexeme"]][row["cell"]] << row
        end
        cells
      end

      def build_entry(lexeme, root, cells, labels)
        id = lexeme.fetch("lexeme_id")
        citation = cells[CITATION_CELL]&.first
        raise Nabu::ParseError, "syriac-verbs: #{id} has no #{CITATION_CELL} surface form" unless citation

        headword = Nabu::Normalize.nfc(citation.fetch("orth_form"))
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: id, language: LANGUAGE, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: LANGUAGE),
          gloss: blank(lexeme["gloss"]) && Nabu::Normalize.nfc(lexeme["gloss"]),
          body: body(lexeme, root, cells, labels), annotations: annotations(lexeme, root)
        )
      end

      def body(lexeme, root, cells, labels)
        lines = ["#{lexeme['binyan']} of #{lexeme['root']} (#{root_line(root)})"]
        cells.each do |cell, rows|
          label = labels[cell]
          head = label && label != cell ? "#{cell} (#{label})" : cell
          forms = rows.map { |row| "#{row['orth_form']} = #{row['analysed_orth_form']} [#{row['phon_form']}]" }
          lines << "#{head}: #{forms.join(' ~ ')}"
        end
        Nabu::Normalize.nfc(lines.join("\n"))
      end

      def root_line(root)
        return "root not in roots.csv" unless root

        vowels = [root["perfect_vowel_pattern"], root["imperfect_vowel_pattern"]].map { |v| blank(v) || "–" }
        "#{root['inflection_class']}; vowels #{vowels.join('/')}"
      end

      def annotations(lexeme, root)
        {
          "root" => lexeme["root"], "binyan" => lexeme["binyan"],
          "inflection_class" => blank(lexeme["inflection_class"]) || root&.dig("inflection_class"),
          "perfect_vowel" => root && blank(root["perfect_vowel_pattern"]),
          "imperfect_vowel" => root && blank(root["imperfect_vowel_pattern"]),
          "transcription" => "Thackston (1999), spirantisation marked throughout"
        }.compact.transform_values { |value| Nabu::Normalize.nfc(value) }
      end

      def blank(value)
        value.nil? || value.strip.empty? ? nil : value.strip
      end
    end
  end
end
