# frozen_string_literal: true

require_relative "flat_csv_parser"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # dongguk-jeongun — the Dongguk jeongun 東國正韻 ("Correct Rhymes of the
    # Eastern Country"), the rhyme book compiled at King Sejong's order by
    # Sin Sukju and his colleagues (finished 1447, printed 1448): the
    # prescribed Sino-Korean reading of every character it lists, spelled in
    # the new Korean alphabet with its tone points. Six volumes, 91 rhymes in
    # 26 rhyme groups, 23 initials. Language okm (Middle Korean); the readings
    # are the court's reformed norm, not the readings in common use — a
    # dictionary of what the readings were PRESCRIBED to be.
    #
    # == Upstream and grains
    #
    # github.com/kabbala/rimedict ("Old Chinese and Middle Korean rime
    # dictionary"), pinned commit e71c333e (2018-07-21, the last push). The
    # repository serves three files: README.md (read for the column key and
    # the provenance), 東國正韻-1448.csv — THE GRAIN — and
    # 洪武正韻-四庫全書-1781.csv, the Hongwu zhengyun (a Ming rhyme book of
    # Chinese, out of this source's scope: not fetched, a candidate of its
    # own). The CSV has one row per homophone group: 2,205 rows (volume,
    # the page in memorykorea.go.kr's pagination, rhyme group number, the
    # rhyme's head character for its tone, initial number and its head
    # character, the reading without and with tone points, tone 1–4 =
    # 平上去入, and the group's characters in one cell).
    #
    # == The entry grain: one entry per character slot
    #
    # A reader looks a CHARACTER up ("how did 1448 prescribe 東?"), and one
    # character can sit in several groups with different readings (絚 under
    # 그ᇰ level and 그ᇰ〮 departing): one entry per character slot answers
    # `define 東` with every reading the book gives it. The group stays
    # whole on each entry (homophones, rhyme, initial, tone).
    #
    # - entry_id: "<rhyme group>-<tone>-<section>.<position>" ("4-1-5.1" =
    #   東; the section is upstream's number of the group inside its rhyme
    #   group); the one key upstream repeats (11-4-16, 튜ᇙ〮 and 뜌ᇙ〮 — the
    #   second is the 覃 initial filed under 呑) takes "b" in file order.
    # - headword: the character; 42 slots name a character outside Unicode
    #   by its components in brackets ("[糹縢-月]"), kept as upstream writes
    #   them (one stray space inside a bracket dropped; key_raw verbatim).
    # - gloss: the reading with its tone points.
    # - annotations: reading, reading_plain, tone (平聲 …), tone_class,
    #   rhyme, rhyme_group, initial, group, position, homophones, volume,
    #   page, year (1448), unencoded, cell_note.
    #
    # One cell carries a hangul reading beside its character ("難난〯",
    # vol. 2 p. 76): the stray is no character, so it mints no entry and
    # rides the group's entries as cell_note.
    #
    # == Normalization
    #
    # Text is NFC at this boundary like every other Korean source. The old
    # letters (ᅌ U+114C, ᅙ U+1159, the finals ᇰ U+11F0 and ᇙ U+11D9) and the
    # tone points (〮 U+302E, 〯 U+302F) have no composition and pass NFC
    # unchanged. One reading is stored decomposed upstream (노ᇰ〯 =
    # U+1102 U+1169 U+11F0 U+302F, row 170); NFC composes the modern
    # initial and vowel into 노 and keeps ᇰ and 〯 — the precomposed-syllable
    # + old-final shape all 2,204 other rows already have.
    #
    # == Reconciliation
    #
    # 2,205 rows = 2,205 groups, the README's file. The character cells
    # hold 16,527 code points; without the 84 bracket marks, 16,443 — the
    # count the acquisition row quoted. As slots (a bracketed description
    # = one character, a character with its marks = one): 16,387; less the
    # one hangul stray, 16,386 ENTRIES, 11,239 distinct headwords, 42 of
    # them outside Unicode (census of the pinned file, 2026-12-26).
    #
    # == License
    #
    # The repository states no licence (no LICENSE file; GitHub's licence
    # field null, read 2026-12-26). Its README for this file: "based on
    # http://ko.wikisource.org" — Korean Wikisource's 동국정운 page, whose
    # text layer the site licenses "Creative Commons Attribution-Share Alike
    # 4.0" (api.php rightsinfo, read 2026-12-26). The book is of 1448 and
    # public domain; acquired and credited → attribution.
    #
    # == Fetch
    #
    # One FileFetch of the pinned commit's raw file, sha256-verified before
    # the tree changes (the larth-etp choreography). The repository has not
    # moved since 2018 → sync_policy manual; a re-pin is an owner decision.
    class DonggukJeongun < Nabu::Adapter
      REPO_URL = "https://github.com/kabbala/rimedict"
      COMMIT = "e71c333eba88a415f1acb5d9f951a889f1d9a7d1" # master @ 2018-07-21
      FILENAME = "東國正韻-1448.csv"
      CSV_URL = "https://raw.githubusercontent.com/kabbala/rimedict/#{COMMIT}/" \
                "%E6%9D%B1%E5%9C%8B%E6%AD%A3%E9%9F%BB-1448.csv".freeze
      CSV_SHA256 = "8947a65d08d2a2954ebba615d5a92778482d9e19ed7ba34043c627d4a54213bb"

      SLUG = "dongguk-jeongun"
      LANGUAGE = "okm"
      YEAR = "1448"
      TITLE = "東國正韻 Dongguk jeongun (1448) — the prescribed Sino-Korean readings"

      REQUIRED_HEADERS = %w[volume page_at_memorykoreagokr chapter_no chapter_name section_no section_name
                            korean_without_points tone korean_with_points letter].freeze

      TONES = {
        "1" => %w[平聲 level], "2" => %w[上聲 rising], "3" => %w[去聲 departing], "4" => %w[入聲 entering]
      }.freeze

      # A character slot: a bracketed description of a character outside
      # Unicode, or one grapheme.
      SLOT = /\[[^\]]*\]|\X/
      CHARACTER = /\A(?:\[[^\]]*\]|\p{Han})\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Dongguk jeongun 東國正韻 (1448) — the prescribed Sino-Korean readings (kabbala/rimedict)",
        license: "The repository states no licence (no LICENSE file; GitHub licence field null, read " \
                 "2026-12-26); its README: \"based on http://ko.wikisource.org\" — Korean Wikisource's " \
                 "text layer: \"Creative Commons Attribution-Share Alike 4.0\" (api.php rightsinfo, read " \
                 "2026-12-26). The book of 1448 is public domain → attribution; credit kabbala/rimedict " \
                 "and the Korean Wikisource contributors",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "flat-csv",
        credit: "kabbala/rimedict (GitHub) and the Korean Wikisource contributors, CC BY-SA 4.0"
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      # One HEAD against the pinned raw URL (the commit-pinned body never drifts).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: CSV_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +csv_sha256+ exists for the WebMock'd fetch tests.
      def initialize(csv_sha256: CSV_SHA256)
        super()
        @csv_sha256 = csv_sha256
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{SLUG}:#{FILENAME}", path: File.expand_path(path),
                                    metadata: { "dictionary" => SLUG })
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(slug: SLUG, language: LANGUAGE, title: TITLE,
                                                canonical_path: document_ref.path)
        seen = Hash.new(0)
        FlatCsvParser.new(required_headers: REQUIRED_HEADERS).each_row(document_ref.path) do |row|
          group_entries(row, seen).each { |entry| document << entry }
        end
        document
      rescue Nabu::ValidationError, Normalize::EncodingError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: CSV_URL, dir: workdir, filename: FILENAME,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.sha == @csv_sha256

        raise Nabu::FetchError,
              "#{SLUG}: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@csv_sha256} " \
              "(commit #{COMMIT[0, 12]}); review upstream and re-pin (owner decision)"
      end

      # -- entry building ------------------------------------------------------

      def group_entries(row, seen)
        cell = Normalize.nfc(row.fetch("letter").to_s)
        group = group_id(row, seen)
        slots = cell.scan(SLOT)
        strays = slots.grep_v(CHARACTER)
        context = group_context(row, cell, group, strays)
        slots.grep(CHARACTER).each_with_index.map do |slot, index|
          build_entry(slot, index + 1, context)
        end
      end

      def group_id(row, seen)
        key = %w[chapter_no tone section_no].map { |column| row.fetch(column).to_s.strip }.join("-")
        seen[key] += 1
        seen[key] == 1 ? key : "#{key}#{('a'.ord + seen[key] - 1).chr}"
      end

      def group_context(row, cell, group, strays)
        tone, tone_class = TONES.fetch(row.fetch("tone").to_s.strip) do
          raise Nabu::ParseError, "#{SLUG}: group #{group}: unknown tone #{row['tone'].inspect}"
        end
        {
          "reading" => Normalize.nfc(row.fetch("korean_with_points").to_s.strip),
          "reading_plain" => Normalize.nfc(row.fetch("korean_without_points").to_s.strip),
          "tone" => tone, "tone_class" => tone_class,
          "rhyme" => Normalize.nfc(row.fetch("chapter_name").to_s.strip),
          "rhyme_group" => Integer(row.fetch("chapter_no"), 10),
          "initial" => Normalize.nfc(row.fetch("section_name").to_s.strip),
          "group" => group, "homophones" => cell.gsub(/[^\[\]\p{Han}+-]/, ""),
          "volume" => Integer(row.fetch("volume"), 10), "page" => Integer(row.fetch("page_at_memorykoreagokr"), 10),
          "year" => YEAR, "cell_note" => strays.empty? ? nil : strays.join(" ")
        }
      rescue ArgumentError, TypeError => e
        raise Nabu::ParseError, "#{SLUG}: group #{group}: #{e.message}"
      end

      def build_entry(slot, position, context)
        unencoded = slot.start_with?("[")
        headword = unencoded ? slot.gsub(/\s+/, "") : slot
        Nabu::DictionaryEntry.new(
          entry_id: "#{context['group']}.#{position}", key_raw: slot, language: LANGUAGE,
          headword: headword, headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: context["reading"].empty? ? nil : context["reading"],
          body: body(headword, context, unencoded),
          annotations: annotations(context, position, unencoded)
        )
      end

      def annotations(context, position, unencoded)
        ordered = context.slice("reading", "reading_plain", "tone", "tone_class", "rhyme", "rhyme_group",
                                "initial", "group")
        ordered.merge("position" => position).merge(context.slice("homophones", "volume", "page", "year"))
               .merge("unencoded" => unencoded || nil, "cell_note" => context["cell_note"]).compact
      end

      def body(headword, context, unencoded)
        [
          "#{headword} #{context['reading']} — #{context['tone']} (#{context['tone_class']} tone)",
          "rhyme #{context['rhyme']} (rhyme group #{context['rhyme_group']}), initial #{context['initial']}",
          "reading without tone points: #{context['reading_plain']}",
          "homophones: #{context['homophones']}",
          unencoded ? "a character not in Unicode, described by its components as upstream writes it" : nil,
          context["cell_note"] && "the group's cell also carries #{context['cell_note']} (a reading, not a character)",
          "Dongguk jeongun (1448), vol. #{context['volume']}, p. #{context['page']} (memorykorea.go.kr pagination)"
        ].compact.join("\n")
      end
    end
  end
end
