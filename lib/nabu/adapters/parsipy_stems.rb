# frozen_string_literal: true

require_relative "flat_csv_parser"
require_relative "../normalize"

module Nabu
  module Adapters
    # ParsiPy's Middle Persian stem table (OpenSciLab, github.com/openscilab/
    # parsipy, `parsipy/files/stems.csv`; MIT): 6,924 rows pairing a stem in
    # the usual Middle Persian transcription with a Pahlavi-script spelling
    # in transliteration — heterograms in capitals (nām,ŠM; āmad,YATWNtn),
    # phonetic spellings lower-case (nām,nʾm). ParsiPy's paper (arXiv
    # 2503.17810) derives its tables from the Pārsīg Database (120
    # documents, 93,518 words, 4,641 lemmas — itself behind a login, not
    # taken); the stem table is the toolkit's machine-made extraction from
    # that curated database, not a hand-edited lexicon, and is stated so.
    #
    # Two shelves from the one file, language pal — the bridge between the
    # two notations the held Middle Persian uses:
    #
    #   parsipy-stems      keyed by the transcription; body: its spellings
    #   parsipy-spellings  keyed by the transliteration; body: the stems
    #
    # == Census (stems.csv at v0.1 = commit 3e388d86, 2026-12-24)
    #
    # 6,924 rows; 13 carry no spelling (`xrad,`) and are skipped — each of
    # those stems has spellings on other rows. Strings are not NFC upstream;
    # normalized at the boundary, 6,909 distinct pairs remain (two rows
    # repeat a pair once normalized) → 3,515 stems, 6,202 spellings. Some
    # "stems" are Avestan formulae quoted in the Pahlavi books (aṣ̌əm vohū);
    # they ride as upstream has them. Glosses: none upstream — nil.
    #
    # Not taken from the same directory: emission.csv and transition.csv
    # (the part-of-speech tagger's probability tables — model parameters,
    # not lexical data) and roots.json (a bare list of transcribed roots
    # with no spellings).
    class ParsipyStems < Nabu::Adapter
      COMMIT = "3e388d8681004835dbda343653d4959bb9288371"
      FILENAME = "stems.csv"
      FILE_URL = "https://raw.githubusercontent.com/openscilab/parsipy/#{COMMIT}/parsipy/files/#{FILENAME}".freeze
      LANGUAGE = "pal"

      Shelf = Data.define(:slug, :key, :other, :label, :title)
      SHELVES = [
        Shelf.new(slug: "parsipy-stems", key: "stem", other: "stem_translit", label: "Pahlavi spellings",
                  title: "ParsiPy: Middle Persian stems with their Pahlavi spellings (machine-derived)"),
        Shelf.new(slug: "parsipy-spellings", key: "stem_translit", other: "stem", label: "Stems",
                  title: "ParsiPy: Pahlavi spellings with their Middle Persian stems (machine-derived)")
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "parsipy-stems",
        name: "ParsiPy Middle Persian stem table (OpenSciLab) — stems and Pahlavi spellings",
        license: "MIT (repository LICENSE: \"MIT License … Copyright (c) 2025 OpenSciLab\"; read " \
                 "2026-12-24). Machine-derived by the ParsiPy toolkit from the Pārsīg Database; " \
                 "credit OpenSciLab and the Pārsīg Database",
        license_class: "open",
        upstream_url: "https://github.com/openscilab/parsipy",
        parser_family: "flat-csv"
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      def fetch(workdir, progress: nil, force: false)
        result = Nabu::FileFetch.sync!(
          url: FILE_URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress,
          guard: ->(doomed) { guard_mass_deletion!(workdir, doomed, force: force) }
        )
        FetchReport.new(sha: result.sha, fetched_at: Time.now, notes: attic_notes(result.atticked))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "parsipy-stems fetch failed into #{workdir}: #{e.message}"
      end

      # One ref per shelf, both on the one file.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        SHELVES.each do |shelf|
          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{shelf.slug}:#{FILENAME}",
                                      path: File.expand_path(path), metadata: { "dictionary" => shelf.slug })
        end
      end

      def parse(document_ref)
        shelf = SHELVES.find { |s| s.slug == document_ref.metadata.fetch("dictionary") }
        document = Nabu::DictionaryDocument.new(slug: shelf.slug, language: LANGUAGE, title: shelf.title,
                                                canonical_path: document_ref.path)
        grouped(document_ref.path, shelf).each { |key, others| document << entry(shelf, key, others) }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "parsipy-stems: #{document_ref.id}: #{e.message}"
      end

      # Rows read and rows skipped for want of a spelling or a stem.
      def census(workdir)
        rows = pairs(File.join(workdir, FILENAME))
        { rows: rows.size, skipped: rows.count(&:nil?), pairs: rows.compact.uniq.size }
      end

      private

      # key => [other, …] in file order, distinct pairs only.
      def grouped(path, shelf)
        index = shelf.key == "stem" ? 0 : 1
        pairs(path).compact.uniq.each_with_object({}) do |pair, out|
          (out[pair[index]] ||= []) << pair[1 - index]
        end
      end

      # [stem, spelling] per row, NFC; nil for a row missing either cell.
      def pairs(path)
        FlatCsvParser.new(required_headers: %w[stem stem_translit]).each_row(path).map do |row|
          stem = Normalize.nfc(row["stem"].to_s.strip)
          spelling = Normalize.nfc(row["stem_translit"].to_s.strip)
          [stem, spelling] unless stem.empty? || spelling.empty?
        end
      end

      def entry(shelf, key, others)
        Nabu::DictionaryEntry.new(
          entry_id: key, key_raw: key, language: LANGUAGE, headword: key,
          headword_folded: Normalize.search_form(key, language: LANGUAGE),
          body: "#{shelf.label}: #{others.join(' · ')}"
        )
      end
    end
  end
end
