# frozen_string_literal: true

require "json"
require_relative "source_read"
require_relative "field_hexapla_readings"
require_relative "../normalize"

module Nabu
  module Adapters
    # field-hexapla — Frederick Field, Origenis Hexaplorum quae supersunt;
    # sive veterum interpretum Graecorum in totum Vetus Testamentum
    # fragmenta (Oxford 1875, 2 vols.): what survives of Origen's Hexapla
    # for all 39 books of the Hebrew Bible — the readings of Aquila,
    # Symmachus, Theodotion, the Quinta and Sexta, "the Syrian", "the
    # Hebrew" and the others beside the Septuagint (Ο΄) with Origen's signs
    # ※ ÷ ↙, under the Hebrew lemma and Field's Latin. Transcribed page by
    # page from the Toronto scans by I. M. Itkin (github.com/mitkin89/
    # field-hexapla, tag 1.1.0 = Zenodo doi:10.5281/zenodo.24519472).
    #
    # == Text quality (stated on every document)
    #
    # MACHINE TRANSCRIPTION: read from the archive.org scans by a language
    # model (2026), page by page; upstream calls it "a working transcription,
    # not a critical edition" and "It has not been proofread completely
    # against the print"
    # (the record and README, read 2026-12-28). Every unit keeps its scan
    # leaf and printed page for checking.
    #
    # == A sibling of `hexapla`, not a widening of it
    #
    # The held `hexapla` is the Göttingen Hexapla Database (NAWG, Text-
    # Fabric by R. Taylor; CC BY-NC-SA): 2 Samuel and the Psalms, column by
    # column, every reading with its manuscript witnesses (1098, 264, 1173 …
    # and Field among them). This deposit is another maker's transcription
    # of ONE of those witnesses — Field's print — for the whole Bible, under
    # another licence (CC BY). Not the same text, so neither supersedes the
    # other: both stay, and the two books they share are counted once in
    # each source by their own grain (column × book there, book here).
    #
    # == Delivery grains (tag 1.1.0, enumerated 2026-12-28)
    #
    # data/<Book>.json — per book, the verse units keyed by MT chapter:verse
    # (TAKEN: one document per book). Outside the sparse cone and counted
    # as skipped by rule when a tree holds them: transcription/<book>/
    # NNNN.txt (the same text page by page, the form data/ was split from),
    # footnotes-en/<book>/NNNN.txt (the English notes, carried in data/),
    # assessments/ (model-written explanations and classifications — modern
    # commentary, not Field) and morphology/ (a derived parsing of the
    # Greek forms, CC BY-SA). scripts/ and docs/ are tooling.
    #
    # == Documents and passages
    #
    # urn:nabu:field-hexapla:<usfm token, lower case> (gen, 1sa, psa …);
    # one passage per MT verse (…:<chapter>.<verse>, Field's own number
    # kept as "field_verse" where it differs), in numeric order. Passage
    # text = the verse's units' readings as printed, joined with a space,
    # footnote markers (^n) taken out; NFC. A verse whose units carry a
    # lemma but no reading (49 in the release) is omitted and named in
    # "omitted_verses". Annotations: per unit the Hebrew lemma (byte-
    # verbatim: pointed Hebrew is NFC-unstable, the hbo exemption), the
    # Latin, the MT word span, scan leaf and printed page, the text as
    # printed, the readings told apart by siglum (FieldHexaplaReadings),
    # and the footnotes in Latin and English; per verse the translators
    # (the passage facet "translator").
    #
    # == Census (the 1.1.0 release, 2026-12-28)
    #
    # 39 books / 15,840 verses / 26,963 units / 33,456 footnotes — the
    # README's own figures, recounted. Expected sync: 39 documents / 15,791
    # passages (15,840 less the 49 lemma-only verses), 0 skipped (the cone
    # fetches no rejected grain).
    #
    # == License
    #
    # LICENSE.md (verbatim, in part): "Frederick Field, Origenis Hexaplorum
    # quae supersunt (Oxford 1875) is in the public domain. Unless stated
    # otherwise, the files in this repository – the page transcriptions
    # (transcription/), the English footnote translations (footnotes-en/),
    # the structured data (data/) and the assessments (assessments/) – are
    # licensed under the Creative Commons Attribution 4.0 International
    # License (CC BY 4.0)"; the Zenodo record's licence field cc-by-4.0 →
    # attribution.
    class FieldHexapla < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "field-hexapla",
        name: "Field's Hexapla (Oxford 1875), all 39 books — a machine transcription (I. M. Itkin, 1.1.0)",
        license: "CC BY 4.0 (LICENSE.md, verbatim: \"Frederick Field, Origenis Hexaplorum quae supersunt " \
                 "(Oxford 1875) is in the public domain.\" … the structured data (data/) \"are licensed under " \
                 "the Creative Commons Attribution 4.0 International License (CC BY 4.0)\"; Zenodo record " \
                 "24519472 licence cc-by-4.0)",
        license_class: "attribution",
        upstream_url: "https://github.com/mitkin89/field-hexapla",
        parser_family: "field-hexapla-json",
        credit: "Igor Mendel Itkin (ed.), Field's Hexapla – a digital transcription, version 1.1.0 " \
                "(doi:10.5281/zenodo.24519472), CC BY 4.0"
      )

      RELEASE_TAG = "1.1.0" # = Zenodo 24519472 (the zip's data/ byte-identical, checked 2026-12-28)
      SPARSE_PATHS = ["/data/", "/README.md", "/LICENSE.md", "/CITATION.cff"].freeze
      DATA_DIR = "data"
      URN_PREFIX = "urn:nabu:field-hexapla:"
      LANGUAGE = "grc"
      MARKER = /\^\d+[a-z]?/

      # Rejected grains: directory => [file glob, reason].
      REJECTED = {
        "transcription" => ["*/*.txt", "the page transcriptions — the same text the data/ units were split from"],
        "footnotes-en" => ["*/*.txt", "the English footnote pages — carried per unit from data/"],
        "assessments" => ["*.json", "model-written explanations and classifications — modern commentary"],
        "morphology" => ["*.json", "a derived parsing of the Greek forms (CC BY-SA), not Field's text"]
      }.freeze

      # upstream "book" => the USFM token (the house Bible vocabulary).
      BOOKS = {
        "Genesis" => "GEN", "Exodus" => "EXO", "Leviticus" => "LEV", "Numbers" => "NUM",
        "Deuteronomy" => "DEU", "Joshua" => "JOS", "Judges" => "JDG", "Ruth" => "RUT",
        "I Samuel" => "1SA", "II Samuel" => "2SA", "I Kings" => "1KI", "II Kings" => "2KI",
        "I Chronicles" => "1CH", "II Chronicles" => "2CH", "Ezra" => "EZR", "Nehemiah" => "NEH",
        "Esther" => "EST", "Job" => "JOB", "Psalms" => "PSA", "Proverbs" => "PRO",
        "Ecclesiastes" => "ECC", "Song of Songs" => "SNG", "Isaiah" => "ISA", "Jeremiah" => "JER",
        "Lamentations" => "LAM", "Ezekiel" => "EZK", "Daniel" => "DAN", "Hosea" => "HOS",
        "Joel" => "JOL", "Amos" => "AMO", "Obadiah" => "OBA", "Jonah" => "JON", "Micah" => "MIC",
        "Nahum" => "NAM", "Habakkuk" => "HAB", "Zephaniah" => "ZEP", "Haggai" => "HAG",
        "Zechariah" => "ZEC", "Malachi" => "MAL"
      }.freeze # const: the 39 books of the Hebrew Bible, the release's own data/ census

      TEXT_QUALITY = "machine transcription: read from the Toronto scans of the 1875 print by a language " \
                     "model (2026) — \"a working transcription, not a critical edition\", \"not " \
                     "proofread completely against the print\" (upstream's words); every unit keeps its scan " \
                     "leaf and printed page for checking"

      DATE = { "not_before" => -280, "not_after" => 400, "class" => "composition",
               "raw" => "the readings Field gathers, attributed: the Septuagint (from c. 280 BCE, the " \
                        "Pentateuch), Aquila (c. 130 CE), Symmachus (late 2nd c.), Theodotion (2nd c.), the " \
                        "Quinta and Sexta (before Origen), Origen's Hexapla (c. 230–245) and the notes of " \
                        "\"the Syrian\" and \"the Hebrew\" cited by 4th-century fathers; Field's 1875 print " \
                        "is the edition, never the date" }.freeze

      # The translators' attributed eras, named on every document.
      TRANSLATOR_ERAS = {
        "LXX" => "3rd–1st c. BCE (the Pentateuch c. 280 BCE)", "Aquila" => "c. 130 CE",
        "Symmachus" => "late 2nd c. CE", "Theodotion" => "2nd c. CE (on a 1st-c. BCE kaige base)",
        "Quinta" => "before c. 245 CE (found by Origen)", "Sexta" => "before c. 245 CE (found by Origen)",
        "Origen's Hexapla" => "c. 230–245 CE (Caesarea)"
      }.freeze

      BASE = "Frederick Field, Origenis Hexaplorum quae supersunt (Oxford: Clarendon, 1875), 2 vols., the " \
             "University of Toronto scans (archive.org origenhexapla01unknuoft, origenhexapla02unknuoft)"

      def self.manifest = MANIFEST

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: manifest.upstream_url, workdir: workdir, progress: progress, force: force,
                   ref: RELEASE_TAG, sparse: SPARSE_PATHS)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        Dir.glob(File.join(workdir, DATA_DIR, "*.json")).each do |path|
          book = File.basename(path, ".json").tr("_", " ")
          token = BOOKS[book]
          next unless token

          yield Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{token.downcase}",
                                      path: File.expand_path(path), metadata: { "book" => book, "token" => token })
        end
      end

      def discovery_skips(workdir)
        counts = REJECTED.to_h do |dir, (glob, _)|
          [dir, Dir.glob(File.join(workdir, dir, glob)).count { |f| File.file?(f) }]
        end
        unknown = Dir.glob(File.join(workdir, DATA_DIR, "*.json")).reject do |path|
          BOOKS.key?(File.basename(path, ".json").tr("_", " "))
        end
        notes = counts.select { |_, n| n.positive? }.map { |dir, n| "#{n} file(s) under #{dir}/: #{REJECTED[dir][1]}" }
        notes += unknown.map { |path| "#{File.basename(path)}: no book of the Hebrew Bible by that name" }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: counts.values.sum, unrecognized: unknown.size, notes: notes)
      end

      def parse(document_ref)
        data = read(document_ref.path)
        book = data["book"]
        token = BOOKS[book] or raise Nabu::ParseError, "#{document_ref.path}: unknown book #{book.inspect}"
        notes = data.fetch("notes", {})
        kept = []
        omitted = []
        verses(data).each do |ref, units|
          passage = passage(document_ref.id, ref, units, notes, kept.size + 1)
          passage ? kept << passage : omitted << ref.join(".")
        end
        raise Nabu::ParseError, "#{document_ref.path}: no verse carries a reading" if kept.empty?

        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE, title: "Field, Hexapla — #{book}",
                                      canonical_path: document_ref.path, metadata: metadata(data, token, omitted))
        kept.each { |passage| document << passage }
        document
      end

      private

      def read(path)
        JSON.parse(SourceRead.utf8_file(path, label: "field-hexapla"))
      rescue JSON::ParserError => e
        raise Nabu::ParseError, "#{path}: #{e.message}"
      end

      # [[chapter, verse], units] in numeric order.
      def verses(data)
        data.fetch("verses").map do |key, units|
          match = key.match(/\A(\d+):(\d+)\z/) or raise Nabu::ParseError, "field-hexapla: verse key #{key.inspect}"
          [[match[1].to_i, match[2].to_i], units]
        end.sort_by(&:first)
      end

      def passage(doc_urn, ref, units, notes, sequence)
        built = units.map { |unit| unit(unit, notes, ref) }
        text = built.map { |unit| unit.delete(:clean) }.reject(&:empty?).join(" ")
        return nil if text.empty?

        translators = built.flat_map { |unit| unit.delete(:translators) }.uniq.sort
        Nabu::Passage.new(urn: "#{doc_urn}:#{ref.join('.')}", language: LANGUAGE, text: text, sequence: sequence,
                          annotations: { "units" => built, "translators" => translators })
      end

      def unit(unit, notes, ref)
        printed = Nabu::Normalize.nfc(unit.fetch("t", ""))
        clean = printed.gsub(MARKER, "").gsub(/\s+/, " ").strip
        readings = FieldHexaplaReadings.new(clean)
        out = {
          "hebrew" => presence(unit["h"]), "latin" => presence(unit["l"] && Nabu::Normalize.nfc(unit["l"])),
          "mt_words" => unit["s"] && unit["e"] ? [unit["s"], unit["e"]] : nil,
          "field_verse" => unit["field"] == ref.join(":") ? nil : unit["field"],
          "leaf" => unit["leaf"], "page" => unit["pg"], "printed" => presence(printed),
          "readings" => readings.readings, "notes" => unit_notes(unit, notes),
          "continued" => unit["cont"] || nil, "gap" => unit["gap"] || nil, "signs" => unit["signs"] || nil
        }.compact
        out.delete("readings") if out["readings"].empty?
        out.delete("notes") if out["notes"].empty?
        out.merge(clean: clean, translators: readings.translators)
      end

      def unit_notes(unit, notes)
        Array(unit["fn"]).filter_map do |id|
          note = notes[id] or next
          { "id" => id, "la" => Nabu::Normalize.nfc(note["la"].to_s),
            "en" => Nabu::Normalize.nfc(note["en"].to_s) }
        end
      end

      def presence(value) = value.nil? || value.strip.empty? ? nil : value

      def metadata(data, token, omitted)
        source = data.fetch("source", {})
        {
          "book" => data["book"], "book_token" => token, "volume" => data["vol"],
          "volume_title" => source["title"], "scan" => source["url"], "base_edition" => BASE,
          "text_quality" => TEXT_QUALITY, "date" => DATE, "translator_eras" => TRANSLATOR_ERAS,
          "numbering" => "Masoretic (WLC)", "omitted_verses" => omitted.empty? ? nil : omitted
        }.compact
      end
    end
  end
end
