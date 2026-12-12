# frozen_string_literal: true

require "json"
require_relative "../fetch/file_fetch"
require_relative "source_read"

module Nabu
  module Adapters
    # The birchbark letters of Novgorod and the other old Russian towns, as
    # published by gramoty.ru ("Древнерусские берестяные грамоты", НИУ ВШЭ
    # and Институт славяноведения РАН — the Zaliznyak school's edition) and
    # gathered from the site into one JSON Lines file by the
    # birchbark-restoration repository (github.com/Maximkou1/
    # birchbark-restoration, data/birchbark_classes.jsonl, 1,214,698 B,
    # 1,259 records). gramoty.ru itself offers no export; this file is the
    # only bulk form of its catalogue.
    #
    # == What one record yields
    #
    # One document per letter record (urn:nabu:birchbark:<town>-<number>,
    # e.g. novgorod-9, staraya-russa-13, novgorod-1029-980 for a letter the
    # editors joined from two finds, novgorod-915i, novgorod-lead-1 for the
    # lead letters), one passage: the `original` field verbatim — the
    # edition's text with its editorial brackets kept ([е]же restored
    # letters, (…) letters read with doubt). The gatherer flattened the
    # edition's line breaks to spaces and wrote BOTH the edition's lacuna
    # dash and its line-break hyphen as "[GAP]" (gramoty letter 9 reads
    # "даѧ‐ / лъ" where the file has "даѧ[GAP]лъ"); the two cannot be told
    # apart in the file, so "[GAP]" stays as written.
    #
    # Rejected, never stored: `target` (the same text with the brackets
    # stripped), `masked` (a training input with spans cut out),
    # `date_target` (a probability vector over the gatherer's date bins) and
    # `category_mapped` (the gatherer's five-class fold) — derived layers of
    # the gatherer's experiments, not the edition. A record with no legible
    # letter at all (the pseudo-inscriptions and pen trials that are only
    # "[GAP]": 5 of 1,259) is skipped by rule, counted in discovery_skips.
    # gramoty.ru's Russian and English translations are not in the file
    # and are not fetched.
    #
    # == The axes
    #
    # - date: `date_interval` (the edition's conventional date, a twenty- or
    #   twenty-five-year band, e.g. [1160, 1180]) → the :structured envelope;
    #   the `date` label rides raw with its qualifier ("с вероятным смещением
    #   назад"). Every record is dated.
    # - place: `region` — the town where the letter was found (Новгород,
    #   Старая Русса, Торжок, Смоленск, Псков, Тверь, Москва, Звенигород
    #   Галицкий, Витебск, Вологда, Мстиславль, Переяславль Рязанский,
    #   Старая Рязань), verbatim. The excavation (раскоп) and manor that
    #   gramoty.ru shows on each letter page are NOT in the file —
    #   deliberately coarse at the town grain.
    # - kind: gramoty.ru's own `genre` labels ("частное письмо",
    #   "челобитная" …; several joined by " // ") as the "genre" facet,
    #   pipe-joined, folded by config/kind_map.yml; a record whose genre is
    #   "-" offers its `category` label instead. Both labels ride verbatim
    #   in metadata.
    # - language: orv. Four records are not East Slavic and carry their own
    #   code (LANGUAGES below, from gramoty.ru's content lines). The town
    #   projects as the findspot facet (config/facet_map.yml), and the
    #   orv-birchbark-novgorod lect rule stages the letters of the Novgorod
    #   land (Novgorod, Staraya Russa, Torzhok) onto Old Novgorodian.
    #
    # == Relation to the held birchbark material
    #
    # The ud source's UD_Old_East_Slavic-Birchbark treebank (v2.19) holds
    # the same edition's text for 1,249 of these 1,259 letters, plus 59 it
    # alone has (the 2020s finds, Novgorod 1173–1231 and Ст. Р. 59), with
    # line breaks kept and the morphology annotated; proiel's "Birch bark
    # letters" document holds 261 sentences of it. This source adds the
    # town, gramoty.ru's category and genre labels and the date qualifier
    # per letter, and ten letters UD leaves out: the Karelian charm (292),
    # the German charm (753), the Latin psalm (488), the Greek votive (552),
    # the letter-row 1119 and the five textless records skipped here.
    #
    # == Licence / fetch
    #
    # The gatherer's repository is licensed Apache License 2.0 and its
    # README names gramoty.ru as the source of the birchbark records;
    # gramoty.ru's footer reads "© 2023 – Национальный исследовательский
    # университет «Высшая школа экономики»; Институт славяноведения
    # Российской академии наук" and states no terms. The letters are
    # medieval texts (11th–15th c.) → attribution, both credited. One
    # FileFetch from the pinned commit's raw URL, sha256-verified before the
    # tree moves; drift is a re-pin decision.
    class Birchbark < Nabu::Adapter
      REPO_URL = "https://github.com/Maximkou1/birchbark-restoration"
      COMMIT = "678b1e927544f1d12807c6ee41e0d12cb21038ef" # main @ 2026-09-09
      DATA_URL = "https://raw.githubusercontent.com/Maximkou1/birchbark-restoration/" \
                 "#{COMMIT}/data/birchbark_classes.jsonl".freeze
      DATA_SHA256 = "99a4528fff996c8b144f1405357e0811f0a50e698ac9e85719a1067b85a6afb6"

      FILENAME = "birchbark_classes.jsonl"
      URN_PREFIX = "urn:nabu:birchbark:"
      LANGUAGE = "orv"
      GAP = "[GAP]"

      # gramoty.ru's number prefixes → the urn's town slug. A bare number
      # is a Novgorod letter; "Свинц." numbers the lead letters found in
      # Novgorod. An unknown prefix counts unrecognized.
      TOWNS = {
        "" => "novgorod",
        "Свинц." => "novgorod-lead",
        "Ст. Р." => "staraya-russa",
        "Ст. Ряз." => "staraya-ryazan",
        "Торж." => "torzhok",
        "Смол." => "smolensk",
        "Пск." => "pskov",
        "Твер." => "tver",
        "Мос." => "moscow",
        "Звен." => "zvenigorod-galitsky",
        "Вит." => "vitebsk",
        "Вол." => "vologda",
        "Мст." => "mstislavl",
        "Переясл. Ряз." => "pereyaslavl-ryazansky"
      }.freeze

      NUMBER = %r{\A(?<prefix>\D*?)\s*(?<num>\d+(?:/\d+)*(?:-И)?)\z}

      # The records that are not East Slavic, by gramoty.ru's content line
      # and the text itself: 292 "Заговор на карельском языке" (Karelian,
      # ISO krl), 753 "Заговор на немецком языке"
      # (mid-11th c. by the stratigraphy — Old High German at its upper
      # band), 488 the Latin Venite exultemus, 552 a Greek votive to St
      # Mercurius the stratelates.
      LANGUAGES = { "292" => "krl", "488" => "lat", "552" => "grc", "753" => "goh" }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "birchbark",
        name: "Birchbark letters — the gramoty.ru edition (birchbark-restoration dataset)",
        license: "Apache License 2.0 (the gathering repository's LICENSE, " \
                 "github.com/Maximkou1/birchbark-restoration); the records come from gramoty.ru, " \
                 "whose footer reads \"© 2023 – Национальный исследовательский университет «Высшая " \
                 "школа экономики»; Институт славяноведения Российской академии наук\" and states no " \
                 "terms; the letters themselves are medieval texts (11th–15th c.)",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "birchbark-jsonl",
        credit: "Древнерусские берестяные грамоты, gramoty.ru (НИУ ВШЭ; Институт славяноведения РАН); " \
                "gathered by the birchbark-restoration repository, github.com/Maximkou1/birchbark-restoration"
      )

      def self.manifest
        MANIFEST
      end

      # One HEAD against the pinned raw URL (reachability only — the
      # commit-pinned body never drifts).
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: DATA_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +data_sha256+ exists for the WebMock'd fetch tests — real syncs keep
      # the frozen pin.
      def initialize(data_sha256: DATA_SHA256)
        super()
        @data_sha256 = data_sha256
        @rows_cache = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        each_record(workdir) do |row, path, slug|
          next if slug.nil? || textless?(row)

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{slug}", path: path,
                                      metadata: { "number" => row.fetch("number") })
        end
      end

      def discovery_skips(workdir)
        skipped = 0
        unrecognized = 0
        notes = []
        each_record(workdir) do |row, _path, slug|
          number = display_number(row["number"])
          if slug.nil?
            unrecognized += 1
            notes << "#{number}: unrecognized — no town is known for this number prefix"
          elsif textless?(row)
            skipped += 1
            notes << "#{number}: skipped by rule — no legible text (#{row['genre']})"
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        row = rows(document_ref.path)[document_ref.metadata.fetch("number")]
        raise ParseError, "#{document_ref.path}: no record for #{document_ref.id}" if row.nil?

        build_document(row, document_ref)
      rescue ValidationError, Normalize::EncodingError => e
        raise ParseError, "#{document_ref.path}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(
          url: DATA_URL, dir: workdir, filename: FILENAME,
          attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress
        )
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "birchbark fetch failed into #{workdir}: #{e.message}"
      end

      # The urn slug for a gramoty.ru number ("9" → novgorod-9, "Ст. Р. 13"
      # → staraya-russa-13, "1029/980" → novgorod-1029-980, "915-И" →
      # novgorod-915i); nil for an unknown prefix or shape.
      def self.slug_for(number)
        match = NUMBER.match(display_number(number))
        return nil if match.nil?

        town = TOWNS[match[:prefix].strip]
        return nil if town.nil?

        "#{town}-#{match[:num].tr('/', '-').sub(/-И\z/, 'i')}"
      end

      # gramoty.ru writes its numbers with no-break spaces ("Ст. Р. 13");
      # titles and urns read them as plain spaces.
      def self.display_number(number)
        number.to_s.tr(" ", " ").strip
      end

      private

      def display_number(number) = self.class.display_number(number)

      def each_record(workdir)
        Dir.glob(File.join(workdir, "**", FILENAME)).first(1).each do |path|
          expanded = File.expand_path(path)
          rows(expanded).each_value { |row| yield row, expanded, self.class.slug_for(row["number"]) }
        end
      end

      # number → record for one file, memoized per path (parse is called
      # once per ref; the file holds every ref).
      def rows(path)
        @rows_cache[path] ||= read_rows(path)
      end

      def read_rows(path)
        SourceRead.utf8_lines(path, label: "birchbark").each_with_index.with_object({}) do |(line, index), rows|
          next if line.strip.empty?

          row = JSON.parse(line)
          rows[row.fetch("number")] = row
        rescue JSON::ParserError => e
          raise ParseError, "#{path}: line #{index + 1}: #{e.message}"
        end
      end

      def textless?(row)
        !row["original"].to_s.gsub(GAP, "").match?(/\p{L}/)
      end

      def build_document(row, document_ref)
        number = row.fetch("number")
        language = LANGUAGES.fetch(number, LANGUAGE)
        document = Nabu::Document.new(
          urn: document_ref.id, language: language, title: title(number),
          canonical_path: document_ref.path, metadata: metadata(row)
        )
        document << Nabu::Passage.new(
          urn: "#{document_ref.id}:1", language: language,
          text: Normalize.nfc(row.fetch("original").strip), sequence: 0
        )
        document
      end

      # "Грамота 9", "Грамота Ст. Р. 13" — the site's numbering, a bare
      # number being Novgorod's.
      def title(number)
        "Грамота #{display_number(number)}"
      end

      def metadata(row)
        low, high = row["date_interval"]
        metadata = {
          "number" => display_number(row["number"]),
          "place" => row.fetch("region"),
          "category" => row["category"],
          "genre" => row["genre"]
        }.compact
        if low.is_a?(Integer) && high.is_a?(Integer)
          metadata["date"] = { "not_before" => low, "not_after" => high, "raw" => row["date"] }
        end
        genres = genre_labels(row)
        metadata["facets"] = { "genre" => { "value" => genres.join(" | ") } } unless genres.empty?
        metadata
      end

      # gramoty.ru's genre labels (" // "-joined), else its category when
      # the genre is "-".
      def genre_labels(row)
        labels = row["genre"].to_s.split("//").map(&:strip).reject { |label| label.empty? || label == "-" }
        return labels unless labels.empty?

        row["category"].to_s.split("//").map(&:strip).reject(&:empty?)
      end

      def verify_pin!(fetch)
        return if fetch.sha == @data_sha256

        raise Nabu::FetchError,
              "birchbark: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@data_sha256} " \
              "(commit #{COMMIT[0, 12]}); review upstream and re-pin (owner decision)"
      end
    end
  end
end
