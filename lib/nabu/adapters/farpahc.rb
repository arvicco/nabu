# frozen_string_literal: true

require "stringio"
require_relative "penn_psd_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # FarPaHC — the Faroese Parsed Historical Corpus, version 0.1 (Anton
    # Karl Ingason, Eiríkur Rögnvaldsson, Einar Freyr Sigurðsson, Joel C.
    # Wallenberg; University of Iceland, released 2012, deposited at
    # CLARIN-IS in 2020 as hdl 20.500.12537/92): about 53,000 words of
    # Faroese in three Bible translations, every sentence hand-parsed in
    # the Penn / IcePaHC scheme — Johan Hendrik Schröter's Gospel of
    # Matthew (1823, chapters 1–13, the first Faroese book in print), and
    # Jákup Dahl's Acts of the Apostles (1928, chapters 1–17) and Gospel of
    # John (1936, whole), both translated from the Greek. The first Faroese
    # text in the library.
    #
    # == Upstream's delivery grains (census of the deposit zip, 2026-12-08)
    #
    # ONE zip (farpahc-v0.1.zip, 519,318 bytes) with TWO top-level entries
    # — the release directory farpahc-v0.1/ and the archiver's __MACOSX/ —
    # so ZipFetch unpacks the zip root as the tree (the edb shape):
    # - farpahc-v0.1/psd/*.psd (3) — the parsed text, named
    #   "<year>.<text id>.<genre code>.psd" (1823.ntmatt.rel-bib.psd) → THE
    #   DOCUMENT GRAIN, urn:nabu:farpahc:<file stem>. The stem is the
    #   corpus's own text identifier — every tree's ID opens with it.
    # - farpahc-v0.1/info/*.info (3) — the per-text record (Author /
    #   Birthdate / TextId / Textname / Edition / Reprinted / Spelling /
    #   Text online / Translation / Date / Genre / Wordcount / Sample):
    #   MINED onto its psd's document, never a document itself.
    # - farpahc-v0.1/tagged/*.tagged (3) — the leaves as form / tag
    #   columns: SKIPPED BY RULE (a derived view of the psd).
    # - farpahc-v0.1/txt/*.txt (3) — one sentence per line with its ID:
    #   SKIPPED BY RULE (a derived view of the psd surface).
    # - farpahc-v0.1/README~ — an editor backup, byte-identical to README:
    #   SKIPPED BY RULE.
    # - farpahc-v0.1/.DS_Store and __MACOSX/** (19 AppleDouble members) —
    #   macOS archiver litter: SKIPPED BY RULE.
    # - farpahc-v0.1/README, cc-by-4.0.txt, gpl.txt, lgpl.txt — the release
    #   notes and licence texts: read for these notes, not grains.
    # Anything else inside a top-level directory counts UNRECOGNIZED.
    #
    # == Text: the penn-psd family's :farpahc profile
    #
    # The files are the IcePaHC scheme (the /* … */ header comment, case-
    # suffixed tags, "$" split words, <dash/> markup, "FILE,.N" IDs) but
    # differ in real bytes, so the family parser gained a :farpahc profile
    # rather than a new parser: no word atom carries a lemma (FarPaHC 0.1
    # is unlemmatized — only punctuation keeps the fused ".-." atom), and
    # LB is the verb blíva "become", which the :icepahc profile would read
    # as a verse-line break and drop from the surface (two leaves, Matthew).
    # Spelling: Matthew is printed in the corpus's MODERNIZED spelling (its
    # info record: "Spelling: Modernized in FarPaHC"; the metadata carries
    # it as "spelling"); canonical means this edition's text, verbatim.
    #
    # == Grain: one passage per tree; verses ride the annotations
    #
    # The tree is the corpus's citation unit (the ID); passage urn tails
    # are the ID after the comma (",.59" → 59). Trees and verses do not
    # align (a tree may span three verses, a verse several trees), so the
    # biblical reference is not the urn: the corpus marks each verse start
    # with a (CODE VS:<roman chapter>_<verse><book letter>) leaf (M
    # Matthew, P Acts, J John — 1,966 markers), and each passage carries
    # "verses" — the "chapter:verse" references it touches: the verse in
    # force when the tree opens (carried from earlier trees) plus every
    # verse beginning inside it. Heading trees (<heading> … </heading>)
    # claim no verse; Matthew 1:1 carries no marker upstream and none is
    # invented. A marker naming another book is a ParseError.
    #
    # == Annotation: carried exactly as icepahc
    #
    # The family's tokens lane (form, pos, case as morph; empty categories;
    # the CODE lane), the verbatim ID, and the one-line tree. No lemma
    # lane: there is no gold lemma to register (icepahc registers none
    # beyond the tokens either).
    #
    # == Reconciliation (whole-zip dry parse through this adapter, 2026-12-08)
    #
    # Upstream advertises three texts and 53,000 words (the record; the
    # info Wordcounts sum to 53,261): 3 psd files → 3 documents (852 +
    # 1,179 + 1,682 trees, every one with an ID → 3,713 passages, 0
    # errors), 0 unrecognized; 27 skipped by rule (3 tagged + 3 txt +
    # README~ + .DS_Store + 19 __MACOSX members). The passages carry
    # 54,323 surface tokens — 45,486 word tokens (a "$"-split word counts
    # as its two halves) and 8,837 punctuation and quote marks — beside
    # 5,353 empty categories and 2,223 code-lane markers; 3,698 passages
    # carry verses (the other 15: Matthew's 14 heading trees — the book
    # title and 13 chapter headings — and the unmarked 1:1), 1,966 distinct references
    # (Matthew 452 — 1:2–13:58, Acts 634 — 1:1–17:34, John 880).
    #
    # == Mined axes
    #
    # - Date: the file-name year (= the info Date) — the year of each
    #   translation: Matthew's 1823 print, and the first printings of Acts
    #   (Varðin 8, 1928) and John (Varðin 16, 1936). The text the corpus
    #   parsed for Acts and John is the 1937 New Testament (the info
    #   Edition, verbatim in "edition"), but the corpus dates them 1928 and
    #   1936, and the date stays the corpus's one uniform claim (the
    #   icepahc rule), as the :structured one-year envelope, class-less —
    #   it dates the Faroese text itself. All three load, the two
    #   twentieth-century ones included: the library dates, never excludes.
    # - Kind: the file-name genre code (rel-bib, all three) → "genre_code",
    #   folded in config/kind_map.yml (the icepahc rel-bib fold).
    # - Book: from the text id (ntmatt / ntacts / ntjohn).
    # - Author, title, edition, reprint, spelling, translation source,
    #   word count, sample: the info record verbatim, whitespace-folded,
    #   NFC; the Textname's continuation line (the first-publication note)
    #   rides "title_note".
    # - Lect: fao — the record's own language code; the registry holds no
    #   Faroese node yet (postures: pending, naming the candidate).
    # - Place: the release carries no place of writing.
    #
    # == License
    #
    # The CLARIN-IS record (hdl 20.500.12537/92), verbatim: "This item is
    # Publicly Available and licensed under: Creative Commons - Attribution
    # 4.0 International (CC BY 4.0)". The fetch and the licence claim rest
    # on that record and its bitstream: the zip's README offers the
    # contents dual-licensed, LGPL 3+ or CC BY 4.0+ (the psd headers name
    # the LGPL alone), and the source takes the CC BY option the record
    # states → attribution. (A GitHub mirror ships GPL files and no licence
    # field; it is not used.)
    #
    # == fetch / sync policy
    #
    # ONE zip, sha256-pinned and checked BETWEEN download and any tree
    # mutation (the saga-corpus ZipFetch mold); the unpacked zip root IS
    # the tree, nothing materialized beside it. A frozen 2012 release,
    # deposited 2020 → frozen.
    class Farpahc < Nabu::Adapter
      SLUG = "farpahc"
      ZIP_URL = "https://repository.clarin.is/repository/xmlui/bitstream/handle/20.500.12537/92/" \
                "farpahc-v0.1.zip?sequence=5&isAllowed=y"
      # sha256 of the 519,318-byte farpahc-v0.1.zip (MD5
      # 5dc722bdf60c20b997df9035846ffabb, as the record states), downloaded
      # 2026-12-08.
      RELEASE_SHA256 = "573b471dc5d809a6844a73a2369b131ce90df143e13722ae20486e61a209fcf8"
      LANGUAGE = "fao"
      URN_PREFIX = "urn:nabu:farpahc:"
      RELEASE_DIR = "farpahc-v0.1"
      APPLEDOUBLE_DIR = "__MACOSX"
      STEM = /\A(\d{4})\.([A-Za-z0-9]+)\.([a-z]+-[a-z]+)\z/

      # The rejected text grains, by directory and extension.
      REJECTED = {
        "tagged" => [".tagged", "the psd's leaves re-serialized as form/tag columns — a derived view, the psd is read"],
        "txt" => [".txt", "the psd surface as plain sentence lines — a derived view, the psd is read"]
      }.freeze
      # Loose files of the release directory skipped by rule.
      LITTER = {
        "README~" => "an editor backup of README, byte-identical — not a grain",
        ".DS_Store" => "Finder metadata the archiver added — not a grain"
      }.freeze
      # The release notes and licence texts: read for the class notes.
      RELEASE_NOTES = %w[README cc-by-4.0.txt gpl.txt lgpl.txt].freeze

      # The text id → the biblical book and its verse-marker letter.
      BOOKS = { "ntmatt" => %w[Matthew M], "ntacts" => %w[Acts P], "ntjohn" => %w[John J] }.freeze
      VERSE_MARKER = /\AVS:([IVXLC]+)_(\d+)([A-Z])\z/
      ROMAN = { "I" => 1, "V" => 5, "X" => 10, "L" => 50, "C" => 100 }.freeze

      # The info record's labels → metadata keys (Textname is the title).
      INFO_FIELDS = { "Author" => "author", "Birthdate" => "author_birthdate", "TextId" => "text_id",
                      "Edition" => "edition", "Reprinted" => "reprinted", "Spelling" => "spelling",
                      "Text online" => "text_online", "Translation" => "translation", "Date" => "date_record",
                      "Genre" => "genre", "Sample" => "sample" }.freeze
      INFO_LABEL = /\A([A-Za-z][A-Za-z ]*):[ \t]*(.*)\z/

      LICENSE_STATEMENT = "This item is Publicly Available and licensed under: Creative Commons - Attribution 4.0 " \
                          "International (CC BY 4.0)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "FarPaHC — Faroese Parsed Historical Corpus 0.1",
        license: "CC BY 4.0. The CLARIN-IS record (hdl 20.500.12537/92), verbatim: \"#{LICENSE_STATEMENT}\". " \
                 "The zip's README offers the contents dual-licensed (GNU LGPL 3 or later, or CC BY 4.0 or " \
                 "later); this source takes the CC BY option the record states. Copyright 2012 Anton Karl " \
                 "Ingason, Eiríkur Rögnvaldsson, Einar Freyr Sigurðsson, Joel C. Wallenberg; publisher the " \
                 "University of Iceland",
        license_class: "attribution",
        upstream_url: "http://hdl.handle.net/20.500.12537/92",
        parser_family: "penn-psd",
        credit: "Ingason, Rögnvaldsson, Sigurðsson & Wallenberg, Faroese Parsed Historical Corpus (FarPaHC) 0.1, " \
                "CLARIN-IS (hdl 20.500.12537/92)"
      )

      def self.manifest = MANIFEST

      # HEAD the bitstream: reachability + Last-Modified drift against the
      # .zip-fetch.json pin. The licence travels on the record.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "farpahc-v0.1.zip", zip_url: ZIP_URL, metadata_url: nil, state_subdir: ""
        )]
      end

      # The unpacked zip is upstream's own tree (class notes).
      def self.materialized_paths = []

      # An info file's text → { upstream label => value }: a line opening
      # "Label:" (labels may hold spaces — "Text online") starts a field,
      # an indented line continues it; values whitespace-folded, NFC.
      # Textname's continuation is kept apart as "Textname note".
      def self.info_record(text)
        fields = {}
        current = nil
        text.each_line do |line|
          line = line.chomp.delete_suffix("\r")
          if (match = INFO_LABEL.match(line)) && !line.match?(/\A\s/)
            current = match[1]
            fields[current] = [fields[current], match[2]].compact.join(" ")
          elsif current && !line.strip.empty?
            key = current == "Textname" ? "Textname note" : current
            fields[key] = [fields[key], line].compact.join(" ")
          end
        end
        fields.transform_values { |value| Nabu::Normalize.nfc(value.gsub(/\s+/, " ").strip) }
              .reject { |_, value| value.empty? }
      end

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        texts(workdir).each do |stem, (year, text_id, genre_code)|
          block.call(Nabu::DocumentRef.new(
                       source_id: SLUG, id: "#{URN_PREFIX}#{stem}",
                       path: File.expand_path(File.join(workdir, RELEASE_DIR, "psd", "#{stem}.psd")),
                       metadata: { "stem" => stem, "year" => year.to_i, "text" => text_id, "genre_code" => genre_code }
                     ))
        end
      end

      def discovery_skips(workdir)
        stems = texts(workdir).keys
        skipped = []
        unknown = []
        tree_files(workdir).each do |rel|
          verdict = classify(rel, stems)
          next if verdict.nil?

          verdict.first == :skip ? skipped << "#{rel}: #{verdict.last}" : unknown << "#{rel}: #{verdict.last}"
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        text = SourceRead.utf8_file(document_ref.path, label: SLUG)
        metadata = document_metadata(document_ref)
        parsed = PennPsdParser.new.parse(
          StringIO.new(text), urn: document_ref.id, language: LANGUAGE, title: metadata["title"] || metadata["stem"],
                              canonical_path: document_ref.path, conventions: :farpahc,
                              metadata: metadata.except("stem")
        )
        with_verses(parsed, letter: BOOKS.dig(document_ref.metadata.fetch("text"), 1))
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Download + verify the hard sha pin + unpack; the pin check runs
      # BETWEEN download and any tree mutation (prepare → pin → breaker →
      # complete); a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "farpahc fetch failed into #{workdir}: #{e.message}"
      end

      private

      # stem => [year, text id, genre code], sorted by stem.
      def texts(workdir)
        dir = File.join(workdir, RELEASE_DIR, "psd")
        return {} unless File.directory?(dir)

        names = Dir.children(dir).select { |name| File.file?(File.join(dir, name)) }
        names.filter_map { |name| (stem = text_stem(name)) && [stem, STEM.match(stem).captures] }.sort.to_h
      end

      def text_stem(name)
        stem = name.delete_suffix(".psd")
        name.end_with?(".psd") && STEM.match?(stem) ? stem : nil
      end

      # One workdir-relative file → nil (a document, a paired info record,
      # release notes), [:skip, note] or [:unknown, note].
      def classify(rel, stems)
        return [:skip, "AppleDouble Finder metadata the archiver added — not a grain"] if
          rel.start_with?("#{APPLEDOUBLE_DIR}/")
        return [:unknown, "not a release grain — unrecognized, review"] unless rel.start_with?("#{RELEASE_DIR}/")

        inner = rel.delete_prefix("#{RELEASE_DIR}/")
        dir, name = inner.include?("/") ? inner.split("/", 2) : [nil, inner]
        classify_release(dir, name, stems)
      end

      def classify_release(dir, name, stems)
        case dir
        when nil
          return nil if RELEASE_NOTES.include?(name)
          return [:skip, LITTER.fetch(name)] if LITTER.key?(name)
        when "psd"
          return nil if text_stem(name)

          return [:unknown, "not a <year>.<text>.<genre>.psd file — unrecognized, review"]
        when "info"
          return nil if name.end_with?(".info") && stems.include?(name.delete_suffix(".info"))

          return [:unknown, "an info record without its psd text — unrecognized, review"]
        else
          ext, why = REJECTED[dir]
          return [:skip, why] if ext && name.end_with?(ext) && !name.include?("/")
        end
        [:unknown, "not a release grain — unrecognized, review"]
      end

      # Workdir-relative paths of every regular file INSIDE a top-level
      # directory, dotfiles included (.DS_Store, ._*). Dot-dirs (the attic)
      # and loose top-level files (the fetch state file, the fixture
      # README/manifest) are workdir furniture, never zip members.
      def tree_files(workdir)
        return [] unless Dir.exist?(workdir)

        Dir.children(workdir).sort.flat_map do |top|
          dir = File.join(workdir, top)
          next [] if top.start_with?(".") || !File.directory?(dir)

          Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort
             .select { |rel| File.file?(File.join(dir, rel)) }
             .map { |rel| File.join(top, rel) }
        end
      end

      def document_metadata(document_ref)
        meta = document_ref.metadata
        year = meta.fetch("year")
        record = info_for(document_ref)
        metadata = { "stem" => meta.fetch("stem"), "file" => "#{RELEASE_DIR}/psd/#{meta.fetch('stem')}.psd",
                     "year" => year, "genre_code" => meta.fetch("genre_code"),
                     "date" => { "not_before" => year, "not_after" => year, "raw" => "#{year} (file name)" } }
        book = BOOKS.dig(meta.fetch("text"), 0)
        metadata["book"] = book if book
        metadata["title"] = record["Textname"] if record["Textname"]
        metadata["title_note"] = record["Textname note"] if record["Textname note"]
        INFO_FIELDS.each { |label, key| metadata[key] = record[label] if record[label] }
        metadata["words"] = Integer(record["Wordcount"], 10) if record["Wordcount"]&.match?(/\A\d+\z/)
        metadata["words_raw"] = record["Wordcount"] if record["Wordcount"] && !metadata.key?("words")
        metadata
      end

      # The text's info record (beside the psd/ directory), {} when absent.
      def info_for(document_ref)
        path = File.join(File.dirname(document_ref.path, 2), "info", "#{document_ref.metadata.fetch('stem')}.info")
        return {} unless File.file?(path)

        self.class.info_record(SourceRead.utf8_file(path, label: "#{SLUG} info"))
      end

      # The parsed document again, each passage carrying "verses" (class
      # notes). +letter+ is the document's book letter (nil: unchecked).
      def with_verses(parsed, letter:)
        document = Nabu::Document.new(urn: parsed.urn, language: parsed.language, title: parsed.title,
                                      canonical_path: parsed.canonical_path, metadata: parsed.metadata)
        state = { verse: nil, heading: false }
        parsed.each do |passage|
          verses = passage_verses(passage, state, letter)
          annotations = verses.empty? ? passage.annotations : passage.annotations.merge("verses" => verses)
          document << passage.with(annotations: annotations)
        end
        document
      end

      def passage_verses(passage, state, letter)
        verses = []
        passage.annotations.fetch("tokens").each do |token|
          if (code = token["code"])
            state[:heading] = true if code == "heading"
            state[:heading] = false if code == "/heading"
            next unless (marker = VERSE_MARKER.match(code))

            check_letter!(code, marker[3], letter, passage)
            state[:verse] = "#{roman(marker[1])}:#{marker[2].to_i}"
            verses << state[:verse]
          elsif token["form"] && state[:verse] && !state[:heading] && verses.empty?
            verses << state[:verse]
          end
        end
        verses.uniq
      end

      def check_letter!(code, found, letter, passage)
        return if letter.nil? || found == letter

        raise ParseError, "#{passage.urn}: verse marker #{code} names another book (this text's letter is #{letter})"
      end

      def roman(numeral)
        values = numeral.chars.map { |char| ROMAN.fetch(char) }
        values.each_with_index.sum { |value, index| values[index + 1].to_i > value ? -value : value }
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "farpahc: downloaded zip misses its sha256 pin (expected #{@pin}, got #{fetch.sha}) — the " \
              "bitstream at #{ZIP_URL} changed; review the CLARIN-IS record and re-pin RELEASE_SHA256 only " \
              "after reading it (owner decision)"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "farpahc-v0.1.zip sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
