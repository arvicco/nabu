# frozen_string_literal: true

require "nokogiri"
require_relative "../xlsx"
require_relative "../fetch/file_fetch"
require_relative "bialek_translit"

module Nabu
  module Adapters
    # Joanna Bialek's linguistic annotation of the Old Tibetan Annals I —
    # the year-by-year record of the Tibetan court from 650 to 747, in the
    # two Dunhuang manuscripts Pelliot tibétain 1288 and IOL Tib J 750 —
    # made by hand in the DFG project "Alttibetische Annalen. Eine
    # umfassende Textgrammatik" (Bialek, Tom Heumann; final 2023-11-19) as
    # the data of her text grammar (Brill). Zenodo record 10182428, v1.0,
    # 2023-11-21: one xlsx.
    #
    # == The workbook (census of the whole file, 2026-12-24)
    #
    # 14 sheets. "PT 1288+ITJ 750" is the text: 7,833 token rows under one
    # header row, then two empty styled rows (the record's "7,836 rows"
    # counts all three), one MORPHEME per row
    # (clitics split off and marked "=", punctuation rows of their own),
    # 44 columns — token, edit (her edited text with the apparatus:
    # [restored], [-] illegible slots, {…}), dipl (diplomatic), line
    # ("l.1" on a line's first row only), punct, ink, comm (the manuscript
    # markers "PT 1288" / "ITJ 750" and below/above-line notes), lemma (on
    # the first syllable of a word; 5,789 rows, 4,803 of them words, the
    # rest punctuation), lemma_ABEC, register, source_lang, gloss (English,
    # 3,017 rows), morph_type, pos, pos_spec, the grammatical categories,
    # stem, phrase and clause types, grammatical relations, semantic role,
    # reported speech, sentence breaks, sent_trsl (her English for 108
    # sentences, on each sentence's first row) and the discourse tiers.
    # Lines l.1 to l.307 (one written "(l.60)") are numbered through both
    # manuscripts exactly as OTDO numbers its edition: 307 passages. "metadata" is the text's header
    # (title, date, shelf-marks, edition, annotators, project) and is read
    # into the document's metadata. The other twelve sheets (ann_tiers and
    # the tag inventories CL-ETYM, CLITIC, POS, POS_SPEC, NOUN, VERB,
    # PHRASE, COMP, SEM, CLAUSE, COPULA) define the tags: skipped by rule,
    # counted. The record's three sibling deposits (the interlinear
    # annotation and translation, the diplomatic transliteration, IOL Tib J
    # 370/6) are PDF only and are not fetched.
    #
    # == Its own source, aligned line for line to OTDO
    #
    # The held OTDO edition (`otdo`) has the same manuscripts as
    # urn:nabu:otdo:Pt_1288:<line> (lines 1–52) and
    # urn:nabu:otdo:ITJ_0750:<line> (53–307), read on the live library
    # 2026-12-24. This annotation is NOT written onto those passages: it
    # annotates Bialek's own edited text, whose readings differ from
    # OTDO's in places, cut into morphemes OTDO's syllable text does not
    # have, with her translation — an edition of its own. It is one
    # document, urn:nabu:bialek-annals:annals-i, one passage per manuscript
    # line on the shared line number (…:annals-i:12 ↔ urn:nabu:otdo:Pt_1288:12),
    # and every passage names its OTDO line in annotations["otdo"]. Bialek
    # marks IOL Tib J 750 from line 54, OTDO from 53: annotations
    # ["manuscript"] follows her marker, the OTDO pointer follows OTDO.
    # OTDO holds no passage for line 3 (an illegible line); its pointer is
    # still minted (stable, dangling until OTDO carries the line).
    #
    # == The text in Tibetan script
    #
    # The passage text is the edited line converted to Unicode Tibetan
    # (BialekTranslit): a tsheg after every syllable, also where the
    # manuscript writes none (her punct "Ø", kept on the token, as is the
    # double tsheg ":"), none before a shad; "/" → ། , ":" → ༔ , "§" → ༆
    # (the Old Tibetan Corpus's rendering of the same marks). Brackets are
    # read through; a syllable with an illegible slot stays romanized. Her
    # romanized line (with apparatus) and her diplomatic line ride
    # annotations["transliteration"] / ["diplomatic"]. Census of the whole
    # file: 6,238 written syllables, the 9 with an illegible slot left
    # romanized, none otherwise unconverted; 99.6% of the converted
    # syllables are spelled identically somewhere in the Old Tibetan
    # Corpus's independent conversion of the same Annals (the reversed and
    # plain gi gu counted as one).
    #
    # == Tokens and the gold lemma
    #
    # annotations["tokens"]: one hash per row, every non-empty column under
    # its own header, verbatim, except: "lemma" is the lemma in Tibetan
    # script (what the lemma index reads; her lemma as written rides
    # "lemma_translit"), "form" is the token in script, and line/sent_trsl
    # move to the passage. Punctuation rows carry no "lemma". 4,801 of the
    # 4,803 word lemmas convert (the two that do not: "[–]", an illegible
    # one, and "Čhog-ro Khri-gzigs Gnaṅ-kkoṅ", a doubled k). Hand-made →
    # lemma tier gold (the default). annotations["translation"]: the
    # sentence translations that begin on the line.
    #
    # == Licence (read first-hand 2026-12-24)
    #
    # The Zenodo record's licence field: "cc-by-4.0" — "Creative Commons
    # Attribution 4.0 International" → attribution. Credit: Joanna Bialek
    # (annotation and translation), Tom Heumann (annotation), DFG BI
    # 1953/1-1 & 1-2.
    #
    # == Fetch
    #
    # One FileFetch of the record's file, sha256-pinned (md5
    # 4b54fcbf85e9a0e3a4378e2cc9b9a86b, the record's own checksum, matched
    # at pin time) and verified before the tree changes. A new version is a
    # new record; the owner re-pins. sync_policy manual.
    class BialekAnnals < Nabu::Adapter
      RECORD = "10182428"
      FILENAME = "Bialek Annotation PT 1288 ITJ 750_19-11-2023.xlsx"
      URL = "https://zenodo.org/api/records/#{RECORD}/files/" \
            "Bialek%20Annotation%20PT%201288%20ITJ%20750_19-11-2023.xlsx/content".freeze
      SHA256 = "8de846020cdb39eecf414e72cf4b4316336b1bdf35e1c0dfc0f226ca1aac506a"

      TEXT_SHEET = "PT 1288+ITJ 750"
      METADATA_SHEET = "metadata"
      URN = "urn:nabu:bialek-annals:annals-i"
      LANGUAGE = "otb"

      # OTDO's division of the line numbering between its two documents.
      OTDO_FIRST_ITJ_LINE = 53
      MANUSCRIPTS = ["PT 1288", "ITJ 750"].freeze

      REQUIRED_HEADERS = %w[token edit dipl line punct comm lemma gloss morph_type sent_trsl].freeze
      PASSAGE_COLUMNS = %w[line sent_trsl lemma].freeze
      # "l.12"; one line is labelled "(l.60)".
      LINE_LABEL = /\A\(?l\.(\d+)\)?\z/
      PUNCTUATION = %r{\A[/:§|]+\z}
      VOWEL = /[aeiouī]/
      TSHEG = "་"
      MARKS = { "/" => "།", ":" => "༔", "§" => "༆" }.freeze
      PLACEHOLDERS = %w[NA UNK].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "bialek-annals",
        name: "Old Tibetan Annals I — Bialek's linguistic annotation (Zenodo 10182428)",
        license: "Zenodo record 10182428 licence field cc-by-4.0, \"Creative Commons Attribution 4.0 " \
                 "International\". Credit: Joanna Bialek (annotation, English translation) and Tom " \
                 "Heumann (annotation), Linguistic annotation of the Old Tibetan Annals, v1.0, 2023, " \
                 "doi:10.5281/zenodo.10182428; DFG BI 1953/1-1 & BI 1953/1-2.",
        license_class: "attribution",
        upstream_url: "https://zenodo.org/records/#{RECORD}",
        parser_family: "bialek-xlsx"
      )

      def self.manifest
        MANIFEST
      end

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +sha256+ exists for the WebMock'd fetch tests; real syncs keep the pin.
      def initialize(sha256: SHA256)
        super()
        @sha256 = sha256
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        yield Nabu::DocumentRef.new(source_id: manifest.id, id: URN, path: File.expand_path(path), metadata: {})
      end

      # The tag-definition sheets: counted, never documents.
      def discovery_skips(workdir)
        path = File.join(workdir, FILENAME)
        return DiscoverySkips.new unless File.file?(path)

        skipped = sheet_names(path) - [TEXT_SHEET, METADATA_SHEET]
        DiscoverySkips.new(skipped_by_rule: skipped.size,
                           notes: ["tag-definition sheets (#{skipped.join(', ')}): the annotation's own " \
                                   "tag inventories, not text"])
      rescue Xlsx::Error
        DiscoverySkips.new
      end

      def parse(document_ref)
        rows = Xlsx.rows(document_ref.path, sheet: TEXT_SHEET)
        header = rows.shift or raise Nabu::ParseError, "#{document_ref.path}: empty text sheet"
        missing = REQUIRED_HEADERS - header
        raise Nabu::ParseError, "#{document_ref.path}: text sheet lacks #{missing.join(', ')}" unless missing.empty?

        meta = sheet_metadata(document_ref.path)
        title = meta.delete("english_title") || "Old Tibetan Annals I"
        document = Nabu::Document.new(urn: URN, language: LANGUAGE, canonical_path: document_ref.path,
                                      title: title, metadata: meta)
        each_line(rows, header) do |number, line_rows, manuscript, label|
          document << build_passage(number, line_rows, manuscript, label)
        end
        document
      rescue Xlsx::Error, Nabu::ValidationError, Normalize::EncodingError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: URL, dir: workdir, filename: FILENAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "bialek-annals fetch failed into #{workdir}: #{e.message}"
      end

      private

      def verify_pin!(fetch)
        return if fetch.sha == @sha256

        raise Nabu::FetchError,
              "bialek-annals: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@sha256}; " \
              "review the record and re-pin (owner decision)"
      end

      # -- the metadata sheet --------------------------------------------------

      # The workbook's sheet names in tab order (Nabu::Xlsx reads one named
      # sheet; the census needs the list).
      def sheet_names(path)
        archive = Xlsx.open_archive(path)
        workbook = Xlsx.member(archive, Xlsx::WORKBOOK) or raise Xlsx::Error, "#{path}: no workbook part"
        Nokogiri::XML(workbook).remove_namespaces!.xpath("//sheets/sheet").map { |sheet| sheet["name"] }
      end

      def sheet_metadata(path)
        meta = {}
        Xlsx.rows(path, sheet: METADATA_SHEET).drop(1).each do |name, value, *|
          value = clean(value)
          next if name.nil? || value.nil? || PLACEHOLDERS.include?(value)

          meta[metadata_key(name)] = value
        end
        date = century_date(meta["orig_date"])
        meta["date"] = date if date
        meta["facets"] = { "genre" => { "value" => meta["genre"] } } if meta["genre"]
        meta
      end

      def metadata_key(name)
        clean(name).downcase.gsub("(s)", "s").gsub(/[^a-z0-9]+/, "_").gsub(/\A_|_\z/, "")
      end

      # "7–8th c." → 601–800, "8th c." → 701–800; anything else mints no
      # date (the raw value stays in orig_date).
      def century_date(raw)
        return nil if raw.nil?

        match = raw.match(/\A(\d{1,2})(?:st|nd|rd|th)?\s*(?:[–-]\s*(\d{1,2})(?:st|nd|rd|th))?\s*c\.?\z/) or return nil
        first = match[1].to_i
        last = (match[2] || match[1]).to_i
        { "not_before" => ((first - 1) * 100) + 1, "not_after" => last * 100, "raw" => raw,
          "class" => "composition" }
      end

      # -- lines ---------------------------------------------------------------

      def each_line(rows, header)
        columns = header.each_with_index.to_h { |name, index| [name, index] }
        current = nil
        manuscript = nil
        rows.each do |cells|
          row = columns.to_h { |name, index| [name, clean(cells[index])] }.compact
          next if row.empty?

          manuscript = row["comm"] if MANUSCRIPTS.include?(row["comm"])
          if (label = row["line"])
            number = label[LINE_LABEL, 1] or raise Nabu::ValidationError, "unreadable line label #{label.inspect}"
            yield(*current) if current
            current = [number.to_i, [], manuscript, label]
          end
          raise Nabu::ValidationError, "a token row before the first line marker" unless current

          current[1] << row
        end
        yield(*current) if current
      end

      def build_passage(number, rows, manuscript, label)
        translations = rows.filter_map { |row| row["sent_trsl"] }
        annotations = {
          "transliteration" => rows.filter_map { |row| row["edit"] }.join(" "),
          "diplomatic" => rows.filter_map { |row| row["dipl"] }.join(" "),
          "line_label" => label == "l.#{number}" ? nil : label,
          "manuscript" => manuscript,
          "otdo" => otdo_urn(number),
          "translation" => translations.empty? ? nil : translations,
          "tokens" => rows.map { |row| token(row) }
        }.compact
        text = script_line(rows)
        text = annotations["transliteration"] if text.empty?
        Nabu::Passage.new(urn: "#{URN}:#{number}", language: LANGUAGE, text: text,
                          sequence: number, annotations: annotations)
      end

      def otdo_urn(number)
        document = number < OTDO_FIRST_ITJ_LINE ? "Pt_1288" : "ITJ_0750"
        "urn:nabu:otdo:#{document}:#{number}"
      end

      def token(row)
        token = row.except(*PASSAGE_COLUMNS)
        form = BialekTranslit.syllable(row["token"].to_s.delete_prefix("="))
        token["form"] = form if form
        if (lemma = row["lemma"])
          token["lemma_translit"] = lemma
          script = punctuation?(lemma) ? nil : BialekTranslit.word(lemma)
          token["lemma"] = script if script
        end
        token
      end

      # -- the line in script ----------------------------------------------------

      # Every syllable closes with a tsheg, also where the manuscript writes
      # none (her Ø stays on the token): the line is the edited text, and
      # separated syllables are what the search reads. A shad takes no
      # tsheg before it; runs of marks join, a space follows them.
      def script_line(rows)
        parts = []
        rows.each do |row|
          edit = row["edit"] or next
          edit.split(/\s+/).each do |piece|
            bare = piece.gsub(BialekTranslit::EDITORIAL, "")
            if punctuation?(bare)
              parts << [:mark, bare.each_char.map { |char| MARKS.fetch(char, char) }.join]
            else
              syllables(piece).each { |syllable| parts << [:syllable, BialekTranslit.syllable(syllable) || syllable] }
            end
          end
        end
        Normalize.nfc(join_parts(parts))
      end

      def join_parts(parts)
        out = +""
        parts.each_with_index do |(kind, text), index|
          following = parts[index + 1]&.first
          out << text
          out << if kind == :mark
                   following == :mark ? "" : " "
                 else
                   following == :mark ? "" : TSHEG
                 end
        end
        out.strip
      end

      # A cell's syllables: a dot after a vowel is a tsheg; a dot after a
      # bare prefix letter ("g.yug") is Wylie's prefix mark and stays.
      def syllables(piece)
        parts = []
        current = +""
        piece.each_char do |char|
          if char == "." && current.match?(VOWEL)
            parts << current
            current = +""
          else
            current << char
          end
        end
        parts << current unless current.empty?
        parts
      end

      def punctuation?(value) = value.match?(PUNCTUATION)

      def clean(value)
        return nil if value.nil?

        text = Normalize.nfc(value.to_s).strip
        text.empty? ? nil : text
      end
    end
  end
end
