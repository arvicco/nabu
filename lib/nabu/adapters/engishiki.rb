# frozen_string_literal: true

require "digest"
require_relative "../fetch/file_fetch"
require_relative "engishiki_tei_parser"

module Nabu
  module Adapters
    # engishiki — the Engishiki (延喜式), the Heian court's code of
    # procedures for the offices of state (ordered in Engi 5, 905;
    # presented by Fujiwara no Tadahira in Enchō 5, 927; promulgated 967):
    # the National Museum of Japanese History's new critical text
    # (延喜式校訂テキストデータセット, TEI/XML, release r02 of 2026-11-27),
    # built on the stemma of the manuscripts with the 土御門本 (the
    # museum's own manuscript, its facsimile 国立歴史民俗博物館貴重典籍叢書
    # 歴史篇 12–18) as base text and a critical apparatus of witnesses, with
    # the museum's modern-Japanese translation of 8 books and English
    # translation of 2, aligned article by article. The library's first
    # Japanese legal-administrative code.
    #
    # == Licence (read first-hand 2026-12-24)
    #
    # The three Zenodo records (24578235 the critical text, 24618702 the
    # modern-Japanese translation, 24618735 the English) carry the licence
    # field cc-by-4.0; every file's own header reads, in
    # publicationStmt/availability: "本データは国立歴史民俗博物館の利用規定に
    # 基づき公開されています。" and <licence target="https://creativecommons.org/
    # licenses/by/4.0/">"この作品はクリエイティブ・コモンズ 表示 4.0 国際
    # ライセンス（CC BY 4.0）の下に提供されています。" → attribution, crediting
    # the National Museum of Japanese History.
    #
    # == Delivery grains (the three records, every file listed)
    #
    # Each record serves one TEI file per book and nothing else: the
    # critical text 20 files (books 5, 8–11, 14, 17, 21–25, 27, 29, 32,
    # 36, 37, 39, 41, 42; 48.6 MB), the Japanese translation 8 (books 9–11,
    # 17, 22, 24, 32, 39), the English 2 (books 37, 39). All 30 are TAKEN:
    # a book of the critical text is a document (urn:nabu:engishiki:v<n>,
    # language lzh), a translated book its -ja (jpn) or -en (eng) sibling.
    # Inside a file the passage is the unit (EngishikiTeiParser): the
    # article (条) and the titles, section headings and colophons around
    # them, keyed by upstream's xml:id, which every translation shares —
    # so `show --parallel` pairs v39:article391001 with v39-ja:article391001.
    # A unit with no text (an empty colophon paragraph) is skipped and
    # counted in the document's "empty_units". The web viewer
    # (khirin-t.rekihaku.ac.jp/engishiki/) serves the same data; the IIIF
    # page images are referenced from <pb>, never fetched.
    # Reconciliation: 20 + 8 + 2 = 30 documents = the 30 files the records
    # list; the passage count is the article count the first sync reports.
    #
    # == Axes
    #
    # Each book of the critical text dates by the compilation (905–927,
    # class composition — the code was drafted under Daigo and presented
    # in 927; its articles are older law re-cut, and the promulgation of
    # 967 is not its composition). The code names provinces, districts and
    # stations: the <placeName> tags ride as passage place mentions,
    # never a findspot. Kanbun written in Japan: the registry offers the
    # Literary Chinese register (lzh → zho/lit) and no node for its
    # Japanese use; the translations are Modern Japanese and English.
    #
    # == Fetch
    #
    # One FileFetch per file into its own subdir, each checked against the
    # md5 the Zenodo record publishes BETWEEN download and any tree
    # mutation (the cometa mold). The project publishes book by book: a
    # later release is a new record version, a re-pin → sync_policy manual.
    class Engishiki < Nabu::Adapter
      SLUG = "engishiki"
      URN_PREFIX = "urn:nabu:engishiki:"
      RELEASE = "r02"
      TEXT_RECORD = "24578235"
      JA_RECORD = "24618702"
      EN_RECORD = "24618735"
      VIEWER = "https://khirin-t.rekihaku.ac.jp/engishiki/"
      COMPOSITION = {
        "not_before" => 905, "not_after" => 927, "class" => "composition",
        "raw" => "ATTRIBUTED: compiled from Engi 5 (905), when Emperor Daigo ordered it, to Enchō 5 (927), when " \
                 "Fujiwara no Tadahira presented it (the colophon of presentation); promulgated in 967"
      }.freeze

      # layer => [record, file infix, language, title suffix]
      LAYERS = {
        "text" => [TEXT_RECORD, "", "lzh", nil],
        "ja" => [JA_RECORD, "_ja", "jpn", "現代語訳 (modern Japanese translation)"],
        "en" => [EN_RECORD, "_en", "eng", "English translation"]
      }.freeze

      # layer => { book => md5 the Zenodo record publishes for the r02 file }
      MD5 = {
        "text" => {
          5 => "314d8ea15c217d0eff531d031670a15a", 8 => "7b83a993de512fa2859bb7525ef22904",
          9 => "57ffce4b80b0cc0589bf7c1605bd02c2", 10 => "63874005626141daf42b7720998d379f",
          11 => "ed21b79da09ee70117159b0562abf9d4", 14 => "67cd0ada7f2125dfd886e7b38dfa8c20",
          17 => "1b0d4537297aadfec8c8062d5a70b655", 21 => "51aca2770d0d2925133f00a14a127be6",
          22 => "f788f545462b9559d6d9de1006350cea", 23 => "d975da5ffdd817db941fe30676a19fd1",
          24 => "7932882eebaed7295816598ddc091ddb", 25 => "4254a9425f3cfbb3c05f3379960585e9",
          27 => "fa3688e13827e9da0b2d89c7fb8d0728", 29 => "517b07d05c3c223ff4b157e755845555",
          32 => "1803fc90abea14fb902dfefd4e0a32ea", 36 => "28ff646245d542b8d254a18b4ed4d999",
          37 => "fb744235e14008dbb53b3281aeec39ff", 39 => "c0bdd151393dfa1aeda2225f62621e25",
          41 => "48ece1b743ae6a4fac5ee05c48f7ad56", 42 => "06ec21de731c892398ff4dd3c7d8c741"
        },
        "ja" => {
          9 => "6a6c9b3ec9ad610555f420f1e0ce7b96", 10 => "7b82a0073f86c474977b67ba33fff8c1",
          11 => "a8baccfcfc63faefe2086165c0422ab9", 17 => "66ca3b2b08132a20fe123d3cf3064fa1",
          22 => "01b8b2a68f6ee7685987e13241389d66", 24 => "92ab1b16671199e0454c756669490b29",
          32 => "05163d7659ae39526e0d1015aef974ce", 39 => "340efb5663f215f52bcf99da8d5c9ce9"
        },
        "en" => {
          37 => "6e076d017734c83727eeca7608dbc7bb", 39 => "deb52914b7c60dddbe5cd80dc4e7bd17"
        }
      }.freeze

      def self.file_entry(layer, book)
        record, infix, = LAYERS.fetch(layer)
        filename = "engishiki_v#{book}#{infix}_#{RELEASE}_public.xml"
        { layer: layer, book: book, subdir: "v#{book}#{infix}", filename: filename,
          url: "https://zenodo.org/api/records/#{record}/files/#{filename}/content",
          md5: MD5.fetch(layer).fetch(book) }.freeze
      end

      FILES = MD5.flat_map { |layer, books| books.keys.map { |book| file_entry(layer, book) } }.freeze
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::FileFetch::STATE_FILE].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Engishiki (延喜式) — the critical text of the National Museum of Japanese History, with translations",
        license: "CC BY 4.0 (each file's TEI header and the Zenodo licence field). National Museum of Japanese " \
                 "History (国立歴史民俗博物館), 延喜式校訂テキストデータセット (TEI/XML) r02, " \
                 "doi:10.5281/zenodo.#{TEXT_RECORD}; the modern Japanese translation " \
                 "doi:10.5281/zenodo.#{JA_RECORD}; the English translation doi:10.5281/zenodo.#{EN_RECORD}",
        license_class: "attribution",
        upstream_url: "https://doi.org/10.5281/zenodo.#{TEXT_RECORD}",
        parser_family: "engishiki-tei"
      )

      def self.manifest = MANIFEST

      def self.parallel_parse? = true

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        file = FILES.find { |entry| entry[:layer] == "text" && entry[:book] == 39 }
        [Nabu::Adapter::HttpProbeTarget.new(
          label: file.fetch(:filename), zip_url: file.fetch(:url), metadata_url: nil,
          state_subdir: file.fetch(:subdir), state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +translations+: the registry posture — discover also yields the -ja
      # and -en siblings. +md5+ overrides the per-file md5 pins (tests).
      def initialize(translations: false, md5: FILES.to_h { |file| [file[:subdir], file[:md5]] })
        super()
        @translations = translations
        @md5 = md5
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        FILES.each do |file|
          next if file[:layer] != "text" && !@translations

          path = File.join(workdir, file[:subdir], file[:filename])
          next unless File.file?(path)

          suffix = file[:layer] == "text" ? "" : "-#{file[:layer]}"
          metadata = { "layer" => file[:layer], "book" => file[:book] }
          metadata["kind"] = "translation" unless file[:layer] == "text"
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}v#{file[:book]}#{suffix}",
                                           path: File.expand_path(path), metadata: metadata))
        end
      end

      def discovery_skips(workdir)
        notes = files(workdir).reject { |rel| FILES.any? { |file| rel == File.join(file[:subdir], file[:filename]) } }
                              .map { |rel| "#{rel}: unrecognized — not an r02 Engishiki file, review" }
        DiscoverySkips.new(skipped_by_rule: 0, unrecognized: notes.size, notes: notes)
      end

      def parse(document_ref)
        layer = document_ref.metadata.fetch("layer")
        book_no = document_ref.metadata.fetch("book")
        _record, _infix, language, suffix = LAYERS.fetch(layer)
        mode = layer == "en" ? :english : :cjk
        book = EngishikiTeiParser.new(mode: mode).parse(document_ref.path, label: SLUG)
        unless book.number == book_no.to_s
          raise ParseError, "#{document_ref.path}: the book div says #{book.number}, the file name #{book_no}"
        end

        units = book.units.reject { |unit| unit.text.empty? }
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, canonical_path: document_ref.path,
          title: title(book_no, book.offices, suffix),
          metadata: metadata(layer, book_no, book, book.units.size - units.size)
        )
        units.each_with_index do |unit, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{unit.id}", language: language,
                                        text: unit.text, sequence: sequence,
                                        annotations: unit.annotations.merge("unit" => unit.type))
        end
        raise ParseError, "#{document_ref.id}: the book holds no text" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Every file downloads two-phase: each prepares and is md5-checked
      # against its record with the live tree untouched, the breaker sees
      # the combined doomed set, then all complete.
      def fetch(workdir, progress: nil, force: false)
        fetches = FILES.to_h do |file|
          [file[:subdir], Nabu::FileFetch.new(url: file[:url], dir: File.join(workdir, file[:subdir]),
                                              filename: file[:filename],
                                              attic_dir: File.join(workdir, ATTIC_DIRNAME, file[:subdir]),
                                              progress: progress)]
        end
        begin
          fetches.each_value(&:prepare!)
          fetches.each { |subdir, fetch| verify_pin!(subdir, fetch) }
          guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
          fetches.each_value(&:complete!)
        ensure
          fetches.each_value(&:cleanup!)
        end
        Nabu::FetchReport.new(sha: Digest::SHA256.hexdigest(@md5.sort.flatten.join("\n")), fetched_at: Time.now,
                              notes: fetch_notes(fetches))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def title(book_no, offices, suffix)
        base = "延喜式 巻#{book_no}#{"（#{offices}）" unless offices.empty?} — Engishiki, book #{book_no}"
        suffix ? "#{base} — #{suffix}" : base
      end

      def metadata(layer, book_no, book, empty_units)
        metadata = { "book" => book_no, "offices" => (book.offices unless book.offices.empty?),
                     "release" => RELEASE, "record" => LAYERS.fetch(layer).first, "viewer" => VIEWER }
        metadata["empty_units"] = empty_units if empty_units.positive?
        if layer == "text"
          metadata["date"] = COMPOSITION
        else
          metadata["kind"] = "translation"
          metadata["translation_of"] = "#{URN_PREFIX}v#{book_no}"
        end
        metadata.compact
      end

      def files(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          File.file?(File.join(workdir, rel)) &&
            HOUSEKEEPING.none? { |h| rel == h || rel.start_with?("#{h}/") || File.basename(rel) == h }
        end
      end

      def verify_pin!(subdir, fetch)
        return if fetch.not_modified? || fetch.md5 == @md5.fetch(subdir)

        raise Nabu::FetchError,
              "#{SLUG}: #{subdir} misses the md5 its Zenodo record publishes (expected #{@md5.fetch(subdir)}, " \
              "got #{fetch.md5}) — the record changed; review it and re-pin only after reading it (owner decision)"
      end

      def fetch_notes(fetches)
        modified = fetches.count { |_subdir, fetch| !fetch.not_modified? }
        ["release #{RELEASE}: #{modified} of #{fetches.size} files fetched, md5 verified against the records",
         attic_notes(fetches.values.flat_map(&:atticked))].compact.join("; ")
      end
    end
  end
end
