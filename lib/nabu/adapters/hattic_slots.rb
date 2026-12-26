# frozen_string_literal: true

require_relative "flat_csv_parser"
require_relative "../normalize"

module Nabu
  module Adapters
    # The Hattic slots of hattic-semitic (github.com/drellem2/hattic-semitic,
    # `data/hattic.tsv`): a pre-registered test of Hattic against
    # Proto-Semitic fills the 100 Leipzig–Jakarta basic-vocabulary slots with
    # the Hattic form wherever an openly viewable edition gives one — each
    # form cited to its page in Schuster 1974 (Die hattisch-hethitischen
    # Bilinguen) or Kammenhuber 1969 (Handbuch der Orientalistik, "Hattisch"),
    # with its stem and segmentation, the source's own (German) gloss, the
    # gloss's confidence and whether it counts in the test. A small Hattic
    # glossary for the Hattic lines of the held tablets, beside Wiktionary's
    # six Hattic entries (wiktionary-xht).
    #
    # Stored language xht (the registry's Hattic anchor).
    #
    # == Upstream / grains (read 2026-12-26, main = 341b43a4, 2026-10-03)
    #
    # data/ serves hattic.tsv (ACCEPTED: the Hattic slots), and the same
    # slots for Proto-Semitic, two Proto-Afroasiatic lists and the
    # Proto-Uralic control, plus morphology.md — the reconstructions are
    # quotations of other works' reconstructions, not Hattic, and are never
    # fetched (the file is fetched alone, pinned to the commit). Inside the
    # file one row is one slot: a row with a form is an entry (entry id
    # slot-N); a row without one is an empty slot, skipped by rule and
    # counted (the four morphology-strand slots never carry a form).
    # Reconciliation against upstream's own statement ("One row for each of
    # the 100 Leipzig–Jakarta slots"): 100 rows = 24 entries + 76 empty
    # slots; the README's "17 Hattic basic-vocabulary words … with a secure
    # gloss" are the secure rows among the 24 (7 are doubtful).
    #
    # == License
    #
    # LICENSE-DATA, verbatim: "Creative Commons Attribution 4.0
    # International (CC BY 4.0) … The text and data in this repository --
    # README.md, everything under docs/, and everything under data/ -- are
    # licensed under the Creative Commons Attribution 4.0 International
    # License. … Lexical forms quoted in data/ are cited to their published
    # sources. This licence covers this repository's own selection,
    # arrangement, annotation and commentary; it does not purport to
    # relicense the cited works themselves." → attribution (credit
    # drellem2 and the cited editions, which every entry names).
    class HatticSlots < Nabu::Adapter
      COMMIT = "341b43a4959e58ae1fe2e439cc7adbd07df4e339"
      FILENAME = "hattic.tsv"
      FILE_URL = "https://raw.githubusercontent.com/drellem2/hattic-semitic/#{COMMIT}/data/#{FILENAME}".freeze
      LANGUAGE = "xht"
      DICTIONARY_SLUG = "hattic-slots"
      TITLE = "Hattic basic vocabulary — the Leipzig–Jakarta slots of hattic-semitic"
      HEADERS = %w[slot meaning strand form stem segmentation gloss_as_given gloss_confidence match provenance
                   decision notes].freeze
      EMPTY_NOTE = "empty slots skipped by rule: no viewed source gives a Hattic form"

      MANIFEST = Nabu::SourceManifest.new(
        id: DICTIONARY_SLUG,
        name: "Hattic slots of hattic-semitic (drellem2) — Hattic basic vocabulary cited to Schuster 1974 " \
              "and Kammenhuber 1969",
        license: "CC BY 4.0 (LICENSE-DATA verbatim: \"Creative Commons Attribution 4.0 International (CC BY " \
                 "4.0) … everything under data/ -- are licensed under the Creative Commons Attribution 4.0 " \
                 "International License. … This licence covers this repository's own selection, arrangement, " \
                 "annotation and commentary; it does not purport to relicense the cited works themselves.\"; " \
                 "read 2026-12-26); credit drellem2 and the cited editions",
        license_class: "attribution",
        upstream_url: "https://github.com/drellem2/hattic-semitic",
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
        raise Nabu::FetchError, "hattic-slots fetch failed into #{workdir}: #{e.message}"
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{FILENAME}",
                                    path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG })
      end

      # The empty slots, counted with their note.
      def discovery_skips(workdir)
        path = File.join(workdir, FILENAME)
        return Nabu::Adapter::DiscoverySkips.new unless File.file?(path)

        empty = rows(path).count { |row| cell(row, "form").empty? }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: empty, unrecognized: 0,
                                          notes: empty.zero? ? [] : ["#{empty} #{EMPTY_NOTE}"])
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        rows(document_ref.path).each do |row|
          document << entry(row) unless cell(row, "form").empty?
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "hattic-slots: #{document_ref.id}: #{e.message}"
      end

      private

      def rows(path) = FlatCsvParser.new(required_headers: HEADERS, col_sep: "\t").each_row(path).to_a

      def cell(row, key) = Normalize.nfc(row[key].to_s.strip)

      def entry(row)
        form = cell(row, "form")
        Nabu::DictionaryEntry.new(
          entry_id: "slot-#{cell(row, 'slot')}", key_raw: form, language: LANGUAGE, headword: form,
          headword_folded: Normalize.search_form(form, language: LANGUAGE),
          gloss: cell(row, "meaning"), body: body(row)
        )
      end

      def body(row)
        [
          "Slot #{cell(row, 'slot')} (#{cell(row, 'meaning')}, #{cell(row, 'strand')})",
          labelled("Stem", cell(row, "stem")),
          labelled("Segmentation", cell(row, "segmentation")),
          labelled("Gloss as given", cell(row, "gloss_as_given")),
          "Gloss #{cell(row, 'gloss_confidence')}; match #{cell(row, 'match')}; #{cell(row, 'decision')}",
          labelled("Source", cell(row, "provenance").delete_prefix("cited:")),
          labelled("Notes", cell(row, "notes"))
        ].compact.join("\n")
      end

      def labelled(label, text) = text.empty? ? nil : "#{label}: #{text}"
    end
  end
end
