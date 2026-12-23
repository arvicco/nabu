# frozen_string_literal: true

require "digest"
require "nokogiri"
require_relative "../xlsx"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # The Okinawa-go Jiten 沖縄語辞典 as data (NINJAL): the National
    # Institute for Japanese Language and Linguistics' Reference 5, the
    # dictionary of the Shuri dialect of Okinawan (1963; the text of the
    # 9th printing, revised 2001), distributed as three xlsx at
    # https://mmsrv.ninjal.ac.jp/okinawago/ (DOI 10.15084/00002266).
    #
    # == Licence (read first-hand on the distribution page, 2026-12-23)
    #
    # "沖縄語辞典 データ集は クリエイティブ・コモンズ 表示 4.0 国際 ライセンスの
    # 下に提供されています。" (the English page: "A Dictionary of the Ryukyuan
    # Language: Data Collection is licensed under a Creative Commons
    # Attribution 4.0 International License.") → attribution, credited to
    # NINJAL. robots.txt allows /okinawago/ for all agents.
    #
    # == Delivery grains (all three fetched, one taken)
    #
    # - okinawa_01.xlsx 本文篇 — the main text, Okinawan → Japanese: one
    #   row per entry (page, headword, accent type, part of speech,
    #   register, supplement, up to five senses, digitizer's note). TAKEN:
    #   the shelf, language ryu.
    # - okinawa_02.xlsx 索引篇 — the book's Japanese → Okinawan finder
    #   index (10,232 rows). SKIPPED BY RULE: a reverse index of the same
    #   book whose headwords are Japanese; a Japanese-headword shelf of
    #   Okinawan equivalents is a shape the library does not hold yet.
    # - okinawa_03.xlsx 付録篇 — the appendix's two place-name tables (the
    #   Ryukyu Kingdom's administrative districts and the main islands).
    #   SKIPPED BY RULE: a gazetteer appendix, not lexical entries.
    #
    # Reconciliation: upstream advertises no entry count; the main sheet
    # holds 14,549 data rows under one header (14,550 rows), every row
    # with a headword, so 14,549 entries load. The 2017-05-26 files are
    # sha-pinned (PINS); drift is an owner re-pin.
    #
    # == What one row yields
    #
    # - entry_id: the headword verbatim, homographs (13,688 distinct
    #   headwords; up to 10 rows each) suffixed ":<n>" in file order — the
    #   baxter-sagart convention, stable while the pinned file is.
    # - headword: upstream's romanization VERBATIM, with the substitute
    #   characters the page's table declares (? for the glottal stop ʔ;
    #   C, S, Z for Ҫ, Ş, ʐ; ] for the secondary accent fall ¬; О҇ for
    #   the nasalized vowel) — canonical means canonical, never
    #   re-substituted; case is distinctive (S ≠ s) in the display form
    #   and folded only in the lookup key.
    # - gloss: the first sense up to its first 。 (a leading "1." dropped).
    # - body: labelled lines — accent, pos, register, supplement, the
    #   senses each on its own line, the digitizer's note, the page.
    # - annotations: pos (verbatim, conjugation class included) and
    #   register (文 literary, 古 archaic, 新 new; verbatim) — the entry
    #   facets of config/facet_map.yml.
    #
    # Cells carry Japanese furigana runs (<rPh>) on 37 shared strings —
    # phonetic annotations of the kanji, never cell text. Nabu::Xlsx keeps
    # them, so this adapter reads the shared strings itself and drops them.
    class OkinawaGoJiten < Nabu::Adapter
      BASE_URL = "https://mmsrv.ninjal.ac.jp/okinawago/"
      FILES = %w[okinawa_01 okinawa_02 okinawa_03].freeze
      PINS = {
        "okinawa_01" => "38fe3e32486d4698db18f7caa6ef605d474af4eaadfdbf51beb67c0c46387c12",
        "okinawa_02" => "3dfb7c6e93bbb1a2035fdd61c7afece454cd62beef239f2ba40f574b3d96ce3e",
        "okinawa_03" => "d9dfe060250048130af29490ee8096f53ab520d6227b44f24bc6b6c3c4e43d4d"
      }.freeze
      MAIN = "okinawa_01"
      REJECTED = {
        "okinawa_02" => "the book's Japanese → Okinawan finder index (Japanese headwords); " \
                        "a reverse-index shelf shape the library does not hold",
        "okinawa_03" => "the place-name appendix (administrative districts, main islands); " \
                        "a gazetteer, not lexical entries"
      }.freeze

      DICTIONARY_SLUG = "okinawa-go-jiten"
      LANGUAGE = "ryu"
      TITLE = "Okinawa-go Jiten 沖縄語辞典 (NINJAL, 1963; 9th printing 2001)"

      # The main sheet's header as upstream labels it (furigana dropped).
      HEADER = ["辞書\nページ", "見出し語", "アクセント型", "品詞", "文語などの\n種別", "補足",
                "意味 1.", "意味 2.", "意味 3.", "意味 4.", "意味 5.", "備考"].freeze
      SENSE_COLUMNS = (6..10)

      MANIFEST = Nabu::SourceManifest.new(
        id: "okinawa-go-jiten",
        name: "Okinawa-go Jiten 沖縄語辞典 — data edition (NINJAL)",
        license: "CC BY 4.0 — the distribution page, verbatim: \"沖縄語辞典 データ集は クリエイティブ・" \
                 "コモンズ 表示 4.0 国際 ライセンスの下に提供されています。\" Credit: National Institute " \
                 "for Japanese Language and Linguistics, Reference 5 『沖縄語辞典』 (1963; 9th printing " \
                 "2001), doi:10.15084/00002266.",
        license_class: "attribution",
        upstream_url: BASE_URL,
        parser_family: "xlsx"
      )

      def self.manifest = MANIFEST

      def self.content_kind = :dictionary

      def self.file_url(name) = "#{BASE_URL}#{name}.xlsx"

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        FILES.map do |name|
          Nabu::Adapter::HttpProbeTarget.new(
            label: "#{name}.xlsx", zip_url: file_url(name), metadata_url: nil,
            state_subdir: name, state_file: Nabu::FileFetch::STATE_FILE
          )
        end
      end

      # +pins+ exists for the WebMock'd fetch tests — real syncs keep the
      # frozen pins.
      def initialize(pins: PINS)
        super()
        @pins = pins
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, MAIN, "#{MAIN}.xlsx")
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{MAIN}.xlsx",
          path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG }
        )
      end

      def discovery_skips(workdir)
        notes = REJECTED.filter_map do |name, why|
          rel = File.join(name, "#{name}.xlsx")
          "#{rel}: skipped by rule — #{why}" if File.file?(File.join(workdir, rel))
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE, canonical_path: document_ref.path
        )
        header, *rows = sheet_rows(document_ref.path)
        check_header!(header, document_ref.path)
        occurrences = Hash.new(0)
        rows.each { |row| document << build_entry(row, occurrences) }
        document
      rescue Nabu::ValidationError, Nabu::Xlsx::Error => e
        raise Nabu::ParseError, "okinawa-go-jiten: #{document_ref.id}: #{e.message}"
      end

      # One FileFetch per workbook, each in its own subdirectory (a
      # FileFetch treats every other file in its dir as doomed); all pins
      # verify BEFORE any tree mutates.
      def fetch(workdir, progress: nil, force: false)
        fetches = FILES.to_h do |name|
          [name, Nabu::FileFetch.new(url: self.class.file_url(name), dir: File.join(workdir, name),
                                     filename: "#{name}.xlsx",
                                     attic_dir: File.join(workdir, ATTIC_DIRNAME, name), progress: progress)]
        end
        fetches.each_value(&:prepare!)
        verify_pins!(fetches)
        guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
        fetches.each_value(&:complete!)
        combined = Digest::SHA256.hexdigest(fetches.map { |name, fetch| "#{name} #{fetch.sha}\n" }.join)
        FetchReport.new(sha: combined, fetched_at: Time.now,
                        notes: attic_notes(fetches.values.flat_map(&:atticked)))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "okinawa-go-jiten fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pins!(fetches)
        fetches.each do |name, fetch|
          expected = @pins.fetch(name)
          next if fetch.sha == expected

          raise Nabu::FetchError,
                "okinawa-go-jiten: #{name}.xlsx drifted — fetched sha256 #{fetch.sha} != pinned " \
                "#{expected}; review upstream and re-pin (owner decision)"
        end
      end

      # -- the sheet -------------------------------------------------------------

      def sheet_rows(path)
        archive = Nabu::Xlsx.open_archive(path)
        Nabu::Xlsx.parse_rows(Nabu::Xlsx.sheet_xml(archive, path, nil), shared_strings(archive))
      end

      # The shared-string table WITHOUT the furigana runs: only the <t>
      # children of <si> and of its rich-text <r> runs are cell text.
      def shared_strings(archive)
        xml = Nabu::Xlsx.member(archive, Nabu::Xlsx::SHARED_STRINGS) or return []
        Nokogiri::XML(xml).remove_namespaces!.xpath("//si").map do |si|
          si.xpath("./t | ./r/t").map(&:text).join
        end
      end

      def check_header!(header, path)
        return if header.to_a.first(HEADER.size).map { |cell| cell.to_s.strip } == HEADER

        raise Nabu::ParseError,
              "okinawa-go-jiten: #{path}: header drifted — #{header.inspect} (expected #{HEADER.inspect})"
      end

      # -- entry building --------------------------------------------------------

      def build_entry(row, occurrences)
        headword = Normalize.nfc(cell(row, 1).to_s)
        occurrences[headword] += 1
        entry_id = occurrences[headword] > 1 ? "#{headword}:#{occurrences[headword]}" : headword
        Nabu::DictionaryEntry.new(
          entry_id: entry_id, key_raw: headword, language: LANGUAGE,
          headword: headword,
          headword_folded: Normalize.search_form(headword, language: LANGUAGE),
          gloss: gloss(senses(row).first),
          body: body(row),
          annotations: annotations(row)
        )
      end

      def cell(row, index)
        value = row[index].to_s.strip
        value.empty? ? nil : Normalize.nfc(value)
      end

      def senses(row) = SENSE_COLUMNS.filter_map { |index| cell(row, index) }

      def gloss(sense)
        return nil if sense.nil?

        first = sense.sub(/\A\d+\./, "").split("。").first.to_s.strip
        first.empty? ? nil : first
      end

      def body(row)
        lines = []
        { 2 => "accent", 3 => "pos", 4 => "register", 5 => "supplement" }.each do |index, label|
          value = cell(row, index)
          lines << "#{label}: #{value}" if value
        end
        lines.concat(senses(row))
        note = cell(row, 11)
        lines << "data note: #{note}" if note
        lines << "page: #{cell(row, 0)}"
        lines.join("\n")
      end

      def annotations(row)
        { "pos" => cell(row, 3), "register" => cell(row, 4) }.compact
      end
    end
  end
end
