# frozen_string_literal: true

require "json"
require_relative "../fetch/file_fetch"
require_relative "source_read"

module Nabu
  module Adapters
    # meroitic-griffith — the Meroitic inscriptions F. Ll. Griffith
    # published between 1911 and 1925, as the Meroitic project
    # (github.com/MikeKovetsky/meroitic, Mike Kovetsky, 2026) transcribed
    # them from page images of the public-domain editions: his Meroitic
    # Inscriptions I–II (1911–12) and the inscriptions of Meroë (1911) in
    # Meroitic type, the 151 hand copies of Karanòg and Shablûl (1911), the
    # 46 Faras funerary texts of the Recueil Champollion (1922), the Great
    # Stela of Amanirenas and Akinidad (JEA 4, 1917) and the 46 ostraca of
    # Faras, Buhen and Dakka (JEA 11, 1925) in his transliteration. The
    # library's first Meroitic text.
    #
    # == Text quality: a machine reading (declared on every document)
    #
    # Every sign was read from page images by a language model and never
    # proofread by a person. Upstream measures its own method: 95.6% sign
    # accuracy on the printed type against the modern edition, 97.7% on the
    # Karanòg hand copies after a check against the words Griffith prints
    # in type, 373 of 382 signs (97.6%) agreeing between two blind readings
    # of five Faras texts, all 56 signs of five ostraca agreeing with a
    # blind second typing. These are upstream's figures, untested here.
    # Each document carries text_nature (uncorrected-ocr for the printed
    # type and the printed transliterations, machine-htr for the hand
    # copies — both dropped by `export passages --exclude-ocr`) and a
    # text_note with its set's figure; the source credit, printed on every
    # document and passage card, says the same. The reading is Griffith's:
    # cite him for it, and this source for the transcription.
    #
    # == Licence (LICENSE-DATA.md, read 2026-12-24 at the pinned commit)
    #
    # "Everything in this repository that is not code is licensed under
    # Creative Commons Attribution 4.0 International (CC BY 4.0), except
    # the third-party material listed below." It names the Griffith
    # transcriptions (data/expansion/griffith_*.jsonl), the Karanòg
    # transcriptions, the Akinidad stela, and requests the citation "Mike
    # Kovetsky, Meroitic with Opus 5.5 (2026)". The code is MIT. →
    # attribution. The carve-outs ("Third-party material keeps its own
    # terms") include "Readings quoted from Fontes Historiae Nubiorum II–III
    # (… all rights reserved) as ground truth for the reading tests: … in
    # data/expansion/pilot.jsonl (four)" — that file is SKIPPED BY RULE.
    # The rows' free "notes" field quotes the same closed editions in
    # places (40 of the 152 printed-type rows quote or cite them; every
    # Karanòg row names them as the yardstick of its accuracy figure), so
    # the field is left out whole; Griffith's English rendering (Faras),
    # the doubts, the counts and the rest of each row ride.
    #
    # == Stability (checked 2026-12-24)
    #
    # Created 2026-11-09; 299 commits, the last pushed 2026-11-18 and none
    # since; GitHub's activity log shows 46 pushes and no force-push (no
    # history rewritten). The fetch pins commit 145af08 and the sha256 of
    # every file it takes, read from raw.githubusercontent.com at that
    # commit, so a later rewrite or change upstream is a loud pin failure,
    # never a silent drift → sync_policy frozen.
    #
    # == Delivery grains
    #
    # TAKEN (one document per inscription): data/expansion/griffith_mi1a,
    # mi1b, mi2a, mi2b and meroe .jsonl (31 + 28 + 30 + 31 + 32 = 152 rows),
    # karanog/griffith_karanog.jsonl (151), jea/griffith_jea4.jsonl (1),
    # jea/griffith_jea11.jsonl (46), faras/griffith_faras.jsonl (46) = 396.
    # FETCHED, NOT DOCUMENTS (skipped by rule): data/inscriptions.jsonl —
    # the project's catalogue of 652 inscriptions; its open readings are
    # exactly these 396 rows ("the text of the readings that are open
    # (396)", data/INDEX.md), and it is joined for each inscription's id
    # and kind; LICENSE-DATA.md. NOT FETCHED: pilot.jsonl (the carve-out,
    # above); the readers' working files (karanog/refs, readings,
    # second_reading; faras/settled, verdicts, readings); Sayce's reading
    # of REM 1003 (a word table, sayce_rem1003.json); the write-ups.
    # Reconciliation: 396 documents = upstream's 396 open readings; 467
    # passages (349 whole texts + the stela's 42 lines + 76 ostracon lines).
    #
    # == Shape
    #
    # urn:nabu:meroitic-griffith:<id> — mi-<n> (Meroitic Inscriptions I–II
    # share one numbering; REM 0091's three graffiti are mi-91a/b/c),
    # meroe-<n>, karanog-<n>, shablul-<n>, faras-<n>, jea4-1003, jea11-<fo1|
    # bo1|do1>. Text = upstream's corpus spelling (text_corpus: one
    # transliteration across every set, data/transliteration_map.md;
    # Griffith's restorations blanked, his lost signs as dots); Griffith's
    # own letters and marks ride as metadata griffith_text. A text with
    # numbered lines (the stela, the ostraca) is one passage per line
    # (:<n>); every other text one passage (:text). The site is Griffith's
    # findspot, verbatim ("Not stated" names none). No date: upstream
    # carries none.
    class MeroiticGriffith < Nabu::Adapter
      SLUG = "meroitic-griffith"
      REPO_URL = "https://github.com/MikeKovetsky/meroitic"
      COMMIT = "145af0836c071e7c9796d37d4b36add00d347c8a" # main @ 2026-11-18, the last push
      RAW = "https://raw.githubusercontent.com/MikeKovetsky/meroitic/#{COMMIT}".freeze
      URN_PREFIX = "urn:nabu:meroitic-griffith:"
      LANGUAGE = "xmr"

      def self.pinned(path, sha256)
        { path: path, filename: File.basename(path), url: "#{RAW}/#{path}", sha256: sha256 }.freeze
      end

      # subdir => the pinned file (sha256 of the bytes at COMMIT).
      FILES = {
        "mi1a" => pinned("data/expansion/griffith_mi1a.jsonl",
                         "9e6640dd6d4d555669524e483f2a9464663514af263ab695f67aefbc9b80f191"),
        "mi1b" => pinned("data/expansion/griffith_mi1b.jsonl",
                         "e4232f2374c1115d747b39db7ed94e0e27c8ed9aeebb4c383ee788702b31b5fd"),
        "mi2a" => pinned("data/expansion/griffith_mi2a.jsonl",
                         "7f31a52d0d157950f9c2695b8da89167d7a61303bb16dec87b76b7d6f8d5e649"),
        "mi2b" => pinned("data/expansion/griffith_mi2b.jsonl",
                         "69f3a73bf51dea3fd75f687b212dc257b887e1f382cecf7643d66bf5060f7d00"),
        "meroe" => pinned("data/expansion/griffith_meroe.jsonl",
                          "b5450b39672fcb1c8a4e68f4755f2c2786c9d1e15106f1b82b5b8711cc7ea0a8"),
        "karanog" => pinned("data/expansion/karanog/griffith_karanog.jsonl",
                            "4e93e733587d108132530b75893f494857c67cc48b035f90bf7ec83637af7bdb"),
        "jea4" => pinned("data/expansion/jea/griffith_jea4.jsonl",
                         "da998b5333bf9381b264e20b799336b8cc94322b4f938fb2182067bd1e7e4bef"),
        "jea11" => pinned("data/expansion/jea/griffith_jea11.jsonl",
                          "612d4bef8f11c4c62f1a91fd5e9c563203db0b163c1d5afd6c421f4251bf8b91"),
        "faras" => pinned("data/expansion/faras/griffith_faras.jsonl",
                          "9ee5633f0fd9116350eaded2a47079081662721dc1825a7f9a42ed8f04d8f209"),
        "index" => pinned("data/inscriptions.jsonl",
                          "1e91e3a0c52626482bc4015b597df862e7818602dab48a7e870240ab2e567bc4"),
        "licence" => pinned("LICENSE-DATA.md",
                            "0cf0a3c0e0063eccaccd5a844222f04b9cc371207f06175eb3680753f1e637bf")
      }.freeze

      PRINTED_NOTE = "A machine reading: Griffith's Meroitic type read from page images by a language model, " \
                     "never proofread; upstream measures 95.6% sign accuracy against the modern edition " \
                     "(data/expansion/printed_type_test.md). Cite Griffith for the reading."
      KARANOG_NOTE = "A machine reading: Griffith's hand copies read from page images by a language model and " \
                     "checked against the words he prints in type, never proofread; upstream measures 97.7% sign " \
                     "accuracy on the four texts a modern edition prints. Cite Griffith for the reading."
      FARAS_NOTE = "A machine reading: Griffith's hand copies read from page images by a language model and " \
                   "checked against the names and formula words of his English rendering, never proofread; two " \
                   "blind readings of five texts drawn by lot agree on 373 of 382 signs (97.6%). Cite Griffith " \
                   "for the reading."
      OSTRACA_NOTE = "A machine reading: Griffith's printed transliteration typed from page images by a language " \
                     "model, never proofread; a blind second typing of five texts drawn by lot agrees on all 56 " \
                     "signs. Cite Griffith for the reading."
      STELA_NOTE = "A machine reading: Griffith's printed transliteration of 1917 typed from page images by a " \
                   "language model and checked again on high-resolution renders, never proofread. Cite Griffith " \
                   "for the reading."

      # set => [title stem, id stem, the id fields tried in turn, text_nature, text_note]
      SETS = {
        "mi1a" => ["Griffith, Meroitic Inscriptions I, no.", "mi", :griffith, "uncorrected-ocr", PRINTED_NOTE],
        "mi1b" => ["Griffith, Meroitic Inscriptions I, no.", "mi", :griffith, "uncorrected-ocr", PRINTED_NOTE],
        "mi2a" => ["Griffith, Meroitic Inscriptions II, no.", "mi", :griffith, "uncorrected-ocr", PRINTED_NOTE],
        "mi2b" => ["Griffith, Meroitic Inscriptions II, no.", "mi", :griffith, "uncorrected-ocr", PRINTED_NOTE],
        "meroe" => ["Griffith, Meroë (1911), inscription", "meroe", :griffith, "uncorrected-ocr", PRINTED_NOTE],
        "karanog" => ["Griffith, Karanòg (1911), no.", "karanog", :griffith, "machine-htr", KARANOG_NOTE],
        "faras" => [nil, "faras", :label, "machine-htr", FARAS_NOTE],
        "jea4" => [nil, "jea4", :rem, "uncorrected-ocr", STELA_NOTE],
        "jea11" => [nil, "jea11", :number, "uncorrected-ocr", OSTRACA_NOTE]
      }.freeze

      SKIPPED = {
        "index/inscriptions.jsonl" => "the project's catalogue of 652 inscriptions — its 396 open readings are " \
                                      "the documents; joined for each inscription's id and kind",
        "licence/LICENSE-DATA.md" => "the licence text, pinned for provenance",
        "pilot/pilot.jsonl" => "the licence carve-out: readings quoted from Fontes Historiae Nubiorum " \
                               "(all rights reserved) as ground truth for the reading tests"
      }.freeze
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::FileFetch::STATE_FILE].freeze
      NO_PLACE = "Not stated"
      SHABLUL = /\ASh(\d+)\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Meroitic inscriptions in Griffith's editions (1911–1925), machine-transcribed",
        license: "CC BY 4.0 (LICENSE-DATA.md: everything not code, third-party material excepted). Mike " \
                 "Kovetsky, Meroitic with Opus 5.5 (2026), https://github.com/MikeKovetsky/meroitic — the " \
                 "transcriptions; the readings are F. Ll. Griffith's (1911–1925, public domain)",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "meroitic-griffith-jsonl",
        credit: "F. Ll. Griffith's Meroitic readings (1911–1925, public domain), transcribed from page images by " \
                "a language model in Mike Kovetsky's Meroitic project (github.com/MikeKovetsky/meroitic, CC BY " \
                "4.0) — a machine reading, never proofread (upstream measures 95.6–97.7% sign accuracy); cite " \
                "Griffith for the reading."
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "griffith_karanog.jsonl", zip_url: FILES.fetch("karanog").fetch(:url), metadata_url: nil,
          state_subdir: "karanog", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +pins+ overrides the per-file sha256 pins (tests; a re-pin drill).
      def initialize(pins: FILES.transform_values { |file| file.fetch(:sha256) })
        super()
        @pins = pins
        @rows = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        SETS.each_key do |set|
          path = file_path(workdir, set)
          next unless File.file?(path)

          rows(path).each_with_index do |row, index|
            block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{document_id(set, row)}",
                                             path: File.expand_path(path),
                                             metadata: { "set" => set, "row" => index }))
          end
        end
      end

      def discovery_skips(workdir)
        notes = []
        unrecognized = 0
        files(workdir).each do |rel|
          next if SETS.any? { |set, _| rel == File.join(set, FILES.fetch(set).fetch(:filename)) }

          if (why = SKIPPED[rel])
            notes << "#{rel}: skipped by rule (#{why})"
          else
            unrecognized += 1
            notes << "#{rel}: unrecognized — not a pinned Griffith file, review"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size - unrecognized, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        set = document_ref.metadata.fetch("set")
        row = rows(document_ref.path).fetch(document_ref.metadata.fetch("row"))
        workdir = File.dirname(document_ref.path, 2)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: title(set, row),
                                      canonical_path: document_ref.path,
                                      metadata: metadata(set, row, catalogue(workdir)))
        passages(row).each_with_index do |(tail, text), sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{tail}", language: LANGUAGE, text: text,
                                        sequence: sequence)
        end
        raise ParseError, "#{document_ref.id}: the row carries no text" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Every file downloads two-phase: each prepares and is pin-checked
      # with the live tree untouched, the breaker sees the combined doomed
      # set, then all complete.
      def fetch(workdir, progress: nil, force: false)
        fetches = FILES.to_h do |subdir, file|
          [subdir, Nabu::FileFetch.new(url: file.fetch(:url), dir: File.join(workdir, subdir),
                                       filename: file.fetch(:filename),
                                       attic_dir: File.join(workdir, ATTIC_DIRNAME, subdir), progress: progress)]
        end
        begin
          fetches.each_value(&:prepare!)
          fetches.each { |subdir, fetch| verify_pin!(subdir, fetch) }
          guard_mass_deletion!(workdir, fetches.values.flat_map(&:doomed_paths), force: force)
          fetches.each_value(&:complete!)
        ensure
          fetches.each_value(&:cleanup!)
        end
        Nabu::FetchReport.new(sha: COMMIT, fetched_at: Time.now, notes: fetch_notes(fetches))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      def file_path(workdir, subdir)
        File.join(workdir, subdir, FILES.fetch(subdir).fetch(:filename))
      end

      def rows(path)
        @rows[path] ||= SourceRead.utf8_lines(path, label: SLUG).each_with_index.filter_map do |line, index|
          next if line.strip.empty?

          JSON.parse(line)
        rescue JSON::ParserError => e
          raise ParseError, "#{path}:#{index + 1}: #{e.message}"
        end
      end

      # { open-reading key => catalogue row } from the project's catalogue,
      # empty when the file is absent.
      def catalogue(workdir)
        path = file_path(workdir, "index")
        @catalogue ||= {}
        @catalogue[path] ||= if File.file?(path)
                               rows(path).each_with_object({}) do |entry, keys|
                                 Array(entry["readings"]).each do |reading|
                                   keys[reading["key"]] = entry if reading["open"]
                                 end
                               end
                             else
                               {}
                             end
      end

      # The row's own number for its set: Griffith's (with REM 0091's part
      # letter), the Faras label's, the REM number, or the ostracon siglum.
      def number(set, row)
        case SETS.fetch(set)[2]
        when :griffith then "#{row['griffith_no']}#{row['rem'].to_s[/[a-z]\z/]}"
        when :label then row["label"].to_s[/\d+\z/]
        when :rem then row["rem"].to_s
        when :number then row["number"].to_s.downcase.delete("^a-z0-9")
        end
      end

      def document_id(set, row)
        id = number(set, row)
        raise ParseError, "#{SLUG}: a #{set} row carries no number" if id.nil? || id.empty?

        stem = SETS.fetch(set)[1]
        return "shablul-#{Regexp.last_match(1)}" if set == "karanog" && id.match(SHABLUL)

        "#{stem}-#{id}"
      end

      def title(set, row)
        stem = SETS.fetch(set)[0]
        rem = value(row["rem"])
        base = if set == "karanog" && (shablul = row["griffith_no"].to_s[SHABLUL, 1])
                 "Griffith, Karanòg (1911), Shablûl no. #{shablul}"
               elsif stem
                 "#{stem} #{number(set, row)}"
               elsif set == "jea4"
                 "The Great Stela of Amanirenas and Akinidad (Griffith, JEA 4, 1917)"
               else
                 row["label"].to_s
               end
        rem && set != "jea4" ? "#{base} (REM #{rem})" : base
      end

      def metadata(set, row, catalogue)
        entry = catalogue[catalogue_key(set, row, catalogue)]
        _stem, _id, _field, nature, note = SETS.fetch(set)
        {
          "set" => set,
          "edition" => value(row["source"]),
          "archive_item" => value(row["item"]),
          "page" => value(row["page"]),
          "griffith_no" => value(row["griffith_no"]),
          "rem" => value(row["rem"]),
          "number" => value(row["number"]),
          "label" => value(row["label"]),
          "inscription_id" => entry && value(entry["id"]),
          "object" => value(row["object"]),
          "site" => value(row["site"]),
          "place" => place(row["site"]),
          "genre" => entry && value(entry["kind"]),
          "griffith_text" => value(row["text_std"]),
          "rendering" => value(row["rendering"]),
          "doubts" => (row["doubts"] unless Array(row["doubts"]).empty?),
          "uncertain" => row["uncertain"],
          "signs" => row["signs"],
          "words" => row["words"],
          "numerals" => row["numerals"],
          "symbols" => row["symbols"],
          "text_nature" => nature,
          "text_note" => note
        }.compact
      end

      # The catalogue's key for this row: the set's prefix and the first
      # of the row's numbers the catalogue knows (class note).
      def catalogue_key(set, row, catalogue)
        prefix = set == "karanog" ? "karanog:G-karanog" : "griffith:G-#{set}"
        candidates = ["#{row['griffith_no']}#{row['rem'].to_s[/[a-z]\z/]}", row["rem"], row["number"]]
        candidates.map { |candidate| "#{prefix}-#{candidate}" }.find { |key| catalogue.key?(key) }
      end

      def place(site)
        name = value(site)
        name.nil? || name == NO_PLACE ? nil : { "ancient" => name }
      end

      # [[tail, text]]: one per numbered line, else the whole text.
      def passages(row)
        lines = row["lines"]
        if lines.is_a?(Hash) && !lines.empty?
          lines.filter_map { |n, text| (clean = nfc(text)) && [n.to_s, clean] }
        else
          (clean = nfc(row["text_corpus"])) ? [["text", clean]] : []
        end
      end

      def nfc(text)
        cleaned = text.to_s.strip
        cleaned.empty? ? nil : SourceRead.nfc(cleaned, language: LANGUAGE, source: SLUG)
      end

      def value(raw)
        return nil if raw.nil?

        text = raw.to_s.strip
        text.empty? ? nil : Normalize.nfc(text)
      end

      def files(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          File.file?(File.join(workdir, rel)) &&
            HOUSEKEEPING.none? { |h| rel == h || rel.start_with?("#{h}/") || File.basename(rel) == h }
        end
      end

      def verify_pin!(subdir, fetch)
        return if fetch.not_modified? || fetch.sha == @pins.fetch(subdir)

        raise Nabu::FetchError,
              "#{SLUG}: #{FILES.fetch(subdir).fetch(:path)} misses its sha256 pin (expected " \
              "#{@pins.fetch(subdir)}, got #{fetch.sha}) — the file at commit #{COMMIT} changed; review the " \
              "repository and re-pin only after reading it (owner decision)"
      end

      def fetch_notes(fetches)
        modified = fetches.count { |_subdir, fetch| !fetch.not_modified? }
        ["commit #{COMMIT[0, 7]}: #{modified} of #{fetches.size} files fetched, pins verified",
         attic_notes(fetches.values.flat_map(&:atticked))].compact.join("; ")
      end
    end
  end
end
