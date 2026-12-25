# frozen_string_literal: true

require "erb"
require_relative "flat_csv_parser"
require_relative "../normalize"

module Nabu
  module Adapters
    # Julien Baley's "Chinese Transcription of Buddhist Terms in the Late
    # Hàn Dynasty — Dataset" (Zenodo 10.5281/zenodo.14885154, v1.7,
    # 2025-02-17; CC BY 4.0): the Chinese transcriptions of Indic Buddhist
    # words made by the first translators — Ān Shìgāo (75 rows), Kāng
    # Mèngxiáng (54) and Lokakṣema (280) — compiled from Coblin 1983,
    # Karashima 2010, Vetter 2012 and Hill, Nattier, Granger and Kollmeier
    # 2020, each with the Indic word it renders (Sanskrit, Pāli and, from
    # Baums and Glass's dictionary, Gāndhārī where attested), a tentative
    # IPA of the Gāndhārī form, and the Chinese reconstructed for Late Han
    # (Schuessler; Coblin), Old Chinese and Middle Chinese (Baxter–Sagart),
    # with pinyin, the passages and the glossary references.
    #
    # == What an entry is
    #
    # The attested thing is the Chinese word "as found in the corpus" (the
    # dataset description, column F): the headword. Every other column is
    # apparatus on it. One entry per row — a translator's transcription with
    # its locations — so 佛 stands twice, once for Ān Shìgāo and once for
    # Lokakṣema, each with its own passages. Language zho, refined to the
    # Late Han stage zho:lhan by config/lect_overrides.yml (the registry
    # names these transcriptions as that stage's evidence).
    #
    # - entry_id: "<translator>:<Chinese>" (translator as an ASCII slug), a
    #   positional ":<n>" on the one repeated pair (般若波羅蜜, Lokakṣema,
    #   T224.425c8, two readings of the same passage).
    # - headword: the Chinese cell as printed, emendation brackets kept
    #   ((屈/屋)[尼]然: the text's reading, the editor's in square brackets;
    #   8 rows), never resolved by the reader.
    # - gloss: the Indic word — "Skt. samādhi", or Pāli/Gāndhārī where no
    #   Sanskrit is given.
    # - body: every non-empty column, labelled with upstream's own header.
    #
    # The Gāndhārī source words (235 rows carry one, 389 an IPA form) are
    # ALSO a shelf of their own, late-han-gandhari, language pgd (the
    # registry's Gāndhārī node, minted 2026-12-25 naming this dataset):
    # one entry per row that names a Gāndhārī word, headword the word as
    # printed (upstream's "+" compound mark kept), gloss the Chinese
    # transcription and the Sanskrit (else Pāli), entry_id
    # "<translator>:<Gāndhārī>" with the same positional suffix on a repeat,
    # body the same labelled row. The zho shelf keeps the word in its body.
    #
    # == Shape (census 2026-12-24)
    #
    # One tab-separated file despite its .csv name, 18 columns (the last,
    # "Spalte1", empty in every row), 409 rows, Excel-style quoting on the
    # English and notes cells; read by the flat-csv family with col_sep tab.
    class LateHanTranscriptions < Nabu::Adapter
      RECORD = "14885154"
      FILENAME = "chinese_transcription_of_buddhist_terms_late_han + gandhari IPA + OC.csv"
      FILE_URL = "https://zenodo.org/api/records/#{RECORD}/files/#{ERB::Util.url_encode(FILENAME)}/content".freeze
      DICTIONARY_SLUG = "late-han-transcriptions"
      LANGUAGE = "zho"
      TITLE = "Baley, Chinese Transcription of Buddhist Terms in the Late Hàn Dynasty (v1.7, 2025)"
      GANDHARI_SLUG = "late-han-gandhari"
      GANDHARI_LANGUAGE = "pgd"
      GANDHARI_TITLE = "Baley, Chinese Transcription of Buddhist Terms in the Late Hàn Dynasty — " \
                       "the Gāndhārī source words (v1.7, 2025)"
      GANDHARI = "Gāndhārī"
      CHINESE = "Chinese"
      TRANSLATOR = "Translator"
      INDIC = [%w[Sanskrit Skt.], %w[Pāli Pāli], %w[Gāndhārī Gāndhārī]].freeze
      REQUIRED = [TRANSLATOR, "Location", "Sanskrit", "Pāli", "Gāndhārī", CHINESE].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "late-han-transcriptions",
        name: "Baley, Chinese Transcription of Buddhist Terms in the Late Hàn Dynasty (dataset)",
        license: "CC BY 4.0 (the Zenodo record's licence field cc-by-4.0, read 2026-12-24). Credit " \
                 "Julien Baley, doi:10.5281/zenodo.14885154, and the works it compiles (Coblin 1983, " \
                 "Karashima 2010, Vetter 2012, Hill, Nattier, Granger and Kollmeier 2020, Schuessler " \
                 "2009, Baxter and Sagart 2014, Baums and Glass 2002)",
        license_class: "attribution",
        upstream_url: "https://doi.org/10.5281/zenodo.#{RECORD}",
        parser_family: "flat-csv"
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "transcriptions tsv", zip_url: FILE_URL, metadata_url: nil,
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
        raise Nabu::FetchError, "late-han-transcriptions fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        [DICTIONARY_SLUG, GANDHARI_SLUG].each do |slug|
          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{slug}:#{RECORD}",
                                      path: File.expand_path(path), metadata: { "dictionary" => slug })
        end
      end

      def parse(document_ref)
        gandhari = document_ref.metadata["dictionary"] == GANDHARI_SLUG
        document = if gandhari
                     Nabu::DictionaryDocument.new(slug: GANDHARI_SLUG, language: GANDHARI_LANGUAGE,
                                                  title: GANDHARI_TITLE, canonical_path: document_ref.path)
                   else
                     Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                  canonical_path: document_ref.path)
                   end
        occurrences = Hash.new(0)
        FlatCsvParser.new(required_headers: REQUIRED, col_sep: "\t").each_row(document_ref.path) do |row|
          next if row[CHINESE].to_s.strip.empty?
          next if gandhari && row[GANDHARI].to_s.strip.empty?

          document << (gandhari ? gandhari_entry(row, occurrences) : entry(row, occurrences))
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "late-han-transcriptions: #{document_ref.id}: #{e.message}"
      end

      private

      def entry(row, occurrences)
        chinese = Normalize.nfc(row[CHINESE].strip)
        base = "#{slug(row[TRANSLATOR])}:#{chinese}"
        occurrences[base] += 1
        entry_id = occurrences[base] > 1 ? "#{base}:#{occurrences[base]}" : base

        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: chinese, language: LANGUAGE, headword: chinese,
          headword_folded: Normalize.search_form(chinese, language: LANGUAGE),
          gloss: gloss(row), body: body(row)
        )
      end

      def gandhari_entry(row, occurrences)
        word = Normalize.nfc(row[GANDHARI].strip)
        base = "#{slug(row[TRANSLATOR])}:#{word}"
        occurrences[base] += 1
        entry_id = occurrences[base] > 1 ? "#{base}:#{occurrences[base]}" : base
        indic = gloss(row.to_h.merge(GANDHARI => nil))
        gloss = ["Chinese #{Normalize.nfc(row[CHINESE].strip)}", indic].compact.join(" · ")

        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: word, language: GANDHARI_LANGUAGE, headword: word,
          headword_folded: Normalize.search_form(word, language: GANDHARI_LANGUAGE),
          gloss: gloss, body: body(row)
        )
      end

      def gloss(row)
        column, label = INDIC.find { |name, _| !row[name].to_s.strip.empty? }
        column && Normalize.nfc("#{label} #{row[column].strip}")
      end

      def body(row)
        lines = row.filter_map do |header, value|
          text = value.to_s.gsub(/\s+/, " ").strip
          "#{header}: #{text}" unless text.empty? || header.to_s.strip.empty?
        end
        Normalize.nfc(lines.join("\n"))
      end

      def slug(translator)
        Normalize.nfc(translator.to_s).unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
                 .downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
      end
    end
  end
end
