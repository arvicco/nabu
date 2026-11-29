# frozen_string_literal: true

require "csv"

module Nabu
  module Adapters
    # Kyprianos — the Kyprianos Database of Ancient Ritual Texts and Objects
    # (University of Würzburg, the Coptic Magical Papyri project:
    # Korshi Dosoo, Markéta Preininger and team; coptic-magic.phil.uni-
    # wuerzburg.de). Upstream's own scope statement: "a resource for the
    # study of magical, alchemical, astrological and other ritual and
    # related texts from the ancient and medieval Mediterranean world. At
    # present our focus is on magical texts written in Coptic, Greek, and
    # Demotic from Egypt." Of its six tables three are public; two are
    # served as dated CSV exports on the help page (§6 "Downloadable
    # Data"): Manuscripts (the physical objects, KYP M<n>) and Texts (the
    # textual units on them, KYP T<n>, each with a full edition and an
    # English translation).
    #
    # == Upstream's delivery grains (census of the help page, 2026-11-29)
    #
    # The help page links eight CSV files, all comma-separated, every
    # field quoted, records ending in a bare CR (no LF anywhere; CRs inside
    # quoted fields are the fields' own line breaks):
    # - Kyprianos_Manuscripts_24.07.2026.csv (2,307,576 bytes, 1,172
    #   records) — "Manuscripts table (updated 24/7/2026)": TAKEN, read
    #   for the manuscript metadata of every document.
    # - Kyprianos_Texts_exports_24.07.2026.csv (2,390,251 bytes, 355
    #   records) — TAKEN, the document grain. The page links it under the
    #   "Older versions" row labelled 31/3/2025, but it is dated and
    #   uploaded 24 July 2026 (Last-Modified later that day than the file
    #   below): the same 354 records, every field equal, PLUS one (KYP
    #   T361) — the fuller current Texts table.
    # - Kyprianos_Texts_24.07.2026.csv (354 records) — "Text table
    #   (updated 24/7/2026)": REJECTED, a strict subset of the file above;
    #   never fetched, a specimen pinned in the fixtures and SKIPPED BY
    #   RULE should one ever sit in the tree (as should any other dated
    #   Kyprianos_*.csv).
    # - the older versions (Manuscripts 31.3.2025; Manuscripts and Texts of
    #   2.2.2024 and 21.12.2022): REJECTED, superseded; never fetched.
    # Anything else in the tree counts UNRECOGNIZED.
    #
    # == The documents
    #
    #   urn:nabu:kyprianos:t<text_id>     one per Texts record (KYP T<id>)
    #   urn:nabu:kyprianos:t<text_id>-en  its English translation sibling
    #   urn:nabu:kyprianos:m<identifier>  one per TEXT-LESS manuscript
    #
    # The 1,058 manuscripts that no Texts record cites are catalogue
    # records of ritual objects (Greek magical papyri, Aramaic incantation
    # bowls, amulets…) with dates, findspots, Trismegistos numbers and
    # contents summaries but no edition in the export. They are held as
    # METADATA-ONLY documents ("text_layer" => "none", zero passages — the
    # elephantine catalog-only precedent), not skipped: the aggressive-
    # mining law wants their dates and places on the library axes, and
    # they are the larger half of what the database catalogues. The 114
    # manuscripts that carry texts are NOT documents of their own — their
    # metadata rides every text copied on them (one object, no double
    # count on the axes).
    #
    # == Passages: the edition's own numbered lines
    #
    # A text field is CR-separated lines; the edition numbers its lines
    # "<n>. " (some Greek texts write "<n> [<m>] ", the line and the
    # running count). One passage per numbered line,
    # urn tail = the line label; line numbers restart per page in 46 texts,
    # so a repeated label opens the next block, cited "b<k>:<n>" (the
    # house ddbdp disambiguator). Unnumbered lines (page and side headings,
    # arrows, rules, drawn signs) are kept verbatim as the next line's
    # "preceding" annotation (after the last line: the last passage's
    # "trailing") — never dropped, never a passage. A text with no numbered
    # line is one passage, tail "all" (KYP T6970); a text that is only an
    # editorial bracket ("[no linguistic content]", "[Tableau of
    # kharaktēres in three lines]") is metadata-only.
    #
    # The translation (English, `eng`) is cut at the line markers the
    # editors put in it — "[11]", "[14-15]", "[p. 2, 1]", "[597 Ro, 1]" —
    # each segment cited by the marker's line number through the same
    # block rule, so `show --parallel eng` pairs line and rendering where
    # the markers follow the lines (215 of 355 texts exactly; elsewhere the
    # marker labels are the translation's own). Text before the first
    # marker is tail "head"; a translation with no marker is one passage,
    # tail "all"; the same marker twice running continues its line.
    # Brackets that are not markers ("[I adjure]", "[…]") are translation
    # text.
    #
    # == Mined axes (from the text record and its manuscript)
    #
    # - Date: a text's own copy dates (date-copy-earliest/-latest, every
    #   record), a catalogue manuscript's date earliest/latest (1,165 of
    #   1,172; 22 BCE as negative years): typed signed-year bounds, the
    #   :structured envelope, no class (the object's date). Upstream warns
    #   that "the dates of Coptic magical manuscripts should be considered
    #   highly uncertain"; date_notes (the published datings) rides verbatim.
    # - Place: the manuscript's findspot name verbatim (the "?" kept) with
    #   its Trismegistos place id (TM Pl findspot) as tm:<n>; the writing
    #   place rides beside as metadata.
    # - Trismegistos text number(s): "tm_nr" (the first) and "tm_nrs".
    # - Language: the record's first listed language (below); the full
    #   list verbatim. Dialect (Sahidic, Fayumic …, "(non-standard)")
    #   rides as the "dialect" facet for config/lect_facet_rules.yml.
    # - Kind: the manuscript's Category, cut to its heads ("Magical
    #   (applied ?)" → Magical) as the "genre" facet, folded in
    #   config/kind_map.yml. DECLARED coarseness: a text's own
    #   type_of_text ("Love spell (magical, formulary, erotic)", 191
    #   distinct values) rides verbatim as "text_type", never a facet.
    # - Material and form as facets; sigla, contents, present location,
    #   editors, bibliography, apparatus and notes verbatim.
    # - The Coptic Scriptorium link (4 texts upstream links) rides as
    #   metadata "coptic_scriptorium" — the same texts held there, never
    #   deduplicated.
    #
    # == Reconciliation (dry parse of the two pinned files, 2026-11-29)
    #
    # 1,172 manuscripts (upstream's table) = 114 cited by texts + 1,058
    # catalogue documents; 355 texts (the exports table) → 355 documents,
    # 353 with passages + 2 editorial-only; 6,805 numbered lines → 6,805
    # passages (+1 whole-text "all" passage = 6,806); 353 -en siblings /
    # 6,622 segments (of 355 translations one is empty, one editorial-only);
    # 0 errors, 0 skipped, 0 unrecognized.
    #
    # == Licence
    #
    # The help page, §8 Usage Policy, verbatim: "The Kyprianos Database is
    # made available under the Open Database License:
    # http://opendatacommons.org/licenses/odbl/1.0/. Any rights in
    # individual contents of the database are licensed under the Database
    # Contents License: http://opendatacommons.org/licenses/dbcl/1.0/" —
    # attribution with share-alike on the database (an adapted database
    # publicly used must be offered under the ODbL) → attribution.
    #
    # == fetch / sync policy
    #
    # Two FileFetch single-file downloads, each in its own subdir, both
    # sha256-pinned and checked BETWEEN download and any tree mutation (the
    # aranese two-phase choreography with the saga-corpus pin). Upstream
    # publishes a NEW dated filename per update, so a new release is a
    # re-pin (owner decision), never a silent drift → sync_policy manual.
    class Kyprianos < Nabu::Adapter
      SLUG = "kyprianos"
      BASE_URL = "https://www.coptic-magic.phil.uni-wuerzburg.de"
      HELP_URL = "#{BASE_URL}/index.php/kyprianos-help-page/".freeze
      UPLOADS = "#{BASE_URL}/wp-content/uploads/2026/07".freeze

      # subdir => the pinned file (name, url, sha256 of the bytes
      # downloaded 2026-11-29).
      FILES = {
        "manuscripts" => {
          filename: "Kyprianos_Manuscripts_24.07.2026.csv",
          url: "#{UPLOADS}/Kyprianos_Manuscripts_24.07.2026.csv",
          sha256: "5c494654afc3c2900ff37e7bf85570960a0a8a64d02811297c69851b2c8c5996"
        }.freeze,
        "texts" => {
          filename: "Kyprianos_Texts_exports_24.07.2026.csv",
          url: "#{UPLOADS}/Kyprianos_Texts_exports_24.07.2026.csv",
          sha256: "727b7ecefdc90e6d63df73163ffada571992e6c98234b0053e3ddc8a1cafc1c2"
        }.freeze
      }.freeze

      URN_PREFIX = "urn:nabu:kyprianos:"
      TRANSLATION_SUFFIX = "-en"
      TRANSLATION_LANGUAGE = "eng"
      TEXT_PAGE = "#{BASE_URL}/index.php/text/kyp-t-%<id>s/".freeze

      LICENSE = "Open Database License 1.0 (database) with the Database Contents License 1.0 (contents). The " \
                "help page, §8 Usage Policy, verbatim: \"The Kyprianos Database is made available under the " \
                "Open Database License: http://opendatacommons.org/licenses/odbl/1.0/. Any rights in individual " \
                "contents of the database are licensed under the Database Contents License: " \
                "http://opendatacommons.org/licenses/dbcl/1.0/\" (#{HELP_URL}); share-alike on adapted " \
                "databases".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Kyprianos — the Würzburg database of ancient ritual texts and objects (Coptic magical papyri)",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: HELP_URL,
        parser_family: "kyprianos-csv",
        credit: "The Kyprianos Database of Ancient Ritual Texts and Objects, Korshi Dosoo, Markéta Preininger " \
                "et al., Julius-Maximilians-Universität Würzburg (export of 24 July 2026), ODbL 1.0"
      )

      # The columns the parse reads — a renamed or dropped column is schema
      # drift, a ParseError (loud), never a silent nil.
      TEXT_COLUMNS = ["text_id", "manuscripts", "text", "translation", "languages", "dialect",
                      "date-copy-earliest", "date-copy-latest", "conventional title"].freeze
      MANUSCRIPT_COLUMNS = ["identifier", "languages", "dialect", "date earliest", "date latest", "findspot",
                            "TM Pl findspot", "Tm", "Category", "material", "form", "Sigla"].freeze

      # First listed language → code (a trailing "(?)" and spaces shed).
      # Coptic is upstream's "Egyptian (Coptic)"; Demotic takes the
      # elephantine/papyri egy-Egyd script marker; the other Egyptian
      # stages stay egy (the aes precedent). [non-linguistic] → zxx.
      LANGUAGES = {
        "Egyptian (Coptic)" => "cop", "Egyptian Coptic" => "cop", "Greek" => "grc",
        "Egyptian (Demotic)" => "egy-Egyd", "Egyptian (Demotic/Old Coptic)" => "egy-Egyd",
        "Egyptian (Late Egyptian)" => "egy", "Egyptian (Classical)" => "egy", "Egyptian (Middle)" => "egy",
        "Egyptian (Late)" => "egy", "Egyptian (Old)" => "egy",
        "Aramaic (Jewish)" => "arc", "Aramaic" => "arc", "Hebrew" => "hbo", "Arabic" => "ara",
        "Latin" => "lat", "[non-linguistic]" => "zxx", "[Non-linguistic]" => "zxx"
      }.freeze

      # "<n>. text" or the Greek "<n> [<m>] text".
      NUMBERED_LINE = /\A\s*(?<n>\d+[a-z]?)(?:\.|\s+\[(?<running>\d+[a-z]?)\])(?:\s+(?<text>.*))?\z/m
      # A whole text that is one editorial bracket.
      EDITORIAL_ONLY = /\A\s*\[[^\[\]]*\]\s*\z/
      # Translation line markers: a bare number/range, or a locator ending
      # in the line number ("p. 2, 1", "597 Ro, 1", "p. 3 l. 4").
      BRACKET = /\[([^\[\]]*)\]/
      BARE_MARKER = /\A\s*(\d+[a-z]?)(?:\s*[-–]\s*\d+[a-z]?)?\s*\z/
      LOCATOR_MARKER = /\A\s*(?:p\.|pp\.|page|\d+(?:st|nd|rd|th)\b|\d+\s+(?:ro|vo)\b|col\.?|recto|verso|ro\b|vo\.?|
                        tableau|ostracon|convex|concave)[^\[\]]*?(?:,\s*|\bll?\.\s*|\s)(\d+[a-z]?)
                        (?:\s*[-–]\s*\d+[a-z]?)?\s*\z/ix

      LINE_BREAK = /\r\n?|\n/
      HOUSEKEEPING = [ATTIC_DIRNAME, Nabu::FileFetch::STATE_FILE].freeze
      EXPORT_FILE = /\AKyprianos[_-].*\.csv\z/i

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        FILES.map do |subdir, file|
          Nabu::Adapter::HttpProbeTarget.new(
            label: file.fetch(:filename), zip_url: file.fetch(:url), metadata_url: nil,
            state_subdir: subdir, state_file: Nabu::FileFetch::STATE_FILE
          )
        end
      end

      # +translations+: the registry posture — discover also yields the -en
      # sibling of every text with a translation. +pins+ overrides the
      # per-file sha256 pins (tests; a re-pin drill).
      def initialize(translations: false, pins: FILES.transform_values { |file| file.fetch(:sha256) })
        super()
        @translations = translations
        @pins = pins
        @tables = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        texts = table(workdir, "texts")
        return if texts.nil?

        manuscripts = table(workdir, "manuscripts") || {}
        text_path = File.expand_path(file_path(workdir, "texts"))
        texts.keys.sort_by(&:to_i).each do |id|
          row = texts.fetch(id)
          block.call(text_ref(text_path, id))
          block.call(text_ref(text_path, id, translation: true)) if @translations && translated?(row)
        end
        cited = texts.values.map { |row| row["manuscripts"].to_s.strip }
        ms_path = File.expand_path(file_path(workdir, "manuscripts"))
        (manuscripts.keys - cited).sort_by(&:to_i).each do |id|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}m#{id}", path: ms_path,
                                           metadata: { "record" => "manuscript", "manuscript_id" => id }))
        end
      end

      def discovery_skips(workdir)
        skipped = []
        unknown = []
        files(workdir).each do |rel|
          next if FILES.any? { |subdir, file| rel == File.join(subdir, file.fetch(:filename)) }

          if EXPORT_FILE.match?(File.basename(rel))
            skipped << "#{rel}: another dated Kyprianos export (a subset or superseded table) — not a pinned file"
          else
            unknown << "#{rel}: not a Kyprianos export grain — unrecognized, review"
          end
        end
        DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size, notes: skipped + unknown)
      end

      def parse(document_ref)
        workdir = File.dirname(document_ref.path, 2)
        manuscripts = table(workdir, "manuscripts") || {}
        if document_ref.metadata["record"] == "manuscript"
          parse_manuscript(document_ref, manuscripts)
        else
          texts = table(workdir, "texts") || {}
          row = texts[document_ref.metadata.fetch("text_id")] or
            raise ParseError, "#{document_ref.path}: text #{document_ref.metadata['text_id']} not found"
          manuscript = manuscripts[row["manuscripts"].to_s.strip]
          if document_ref.metadata["kind"] == "translation"
            parse_translation(document_ref, row)
          else
            parse_text(document_ref, row, manuscript)
          end
        end
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      # Both files download two-phase: each prepares and is pin-checked
      # with the live tree untouched, the breaker sees the combined doomed
      # set, then both complete.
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
        Nabu::FetchReport.new(sha: fetches.fetch("texts").sha, fetched_at: Time.now, notes: fetch_notes(fetches))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "kyprianos fetch failed into #{workdir}: #{e.message}"
      end

      private

      def text_ref(path, id, translation: false)
        metadata = { "text_id" => id }
        metadata["kind"] = "translation" if translation
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}t#{id}#{TRANSLATION_SUFFIX if translation}",
                              path: path, metadata: metadata)
      end

      def translated?(row)
        value = row["translation"].to_s
        !value.strip.empty? && !EDITORIAL_ONLY.match?(value)
      end

      # -- the tables ----------------------------------------------------------

      def file_path(workdir, subdir)
        File.join(workdir, subdir, FILES.fetch(subdir).fetch(:filename))
      end

      # { id => CSV::Row } for one pinned file, cached per path; nil when
      # the file is absent (the pre-fetch state).
      def table(workdir, subdir)
        path = File.expand_path(file_path(workdir, subdir))
        return @tables[path] if @tables.key?(path)
        return nil unless File.file?(path)

        @tables[path] = read_table(path, subdir)
      end

      def read_table(path, subdir)
        text = SourceRead.utf8_file(path, label: "kyprianos #{subdir}")
        rows = CSV.parse(text, headers: true, row_sep: "\r")
        key, required = subdir == "texts" ? ["text_id", TEXT_COLUMNS] : ["identifier", MANUSCRIPT_COLUMNS]
        missing = required - rows.headers
        raise ParseError, "#{path}: missing column(s) #{missing.join(', ')} — the export's schema drifted" if
          missing.any?

        rows.each_with_object({}) do |row, index|
          id = row[key].to_s.strip
          raise ParseError, "#{path}: a record without #{key}" unless id.match?(/\A\d+\z/)
          raise ParseError, "#{path}: duplicate #{key} #{id}" if index.key?(id)

          index[id] = row
        end
      rescue CSV::MalformedCSVError => e
        raise ParseError, "#{path}: malformed CSV: #{e.message}"
      end

      # -- the text document ---------------------------------------------------

      def parse_text(document_ref, row, manuscript)
        id = document_ref.metadata.fetch("text_id")
        language = language_of(row["languages"])
        metadata = text_metadata(id, row, manuscript)
        text = row["text"].to_s
        lines = EDITORIAL_ONLY.match?(text) ? [] : numbered_lines(text, language)
        if lines.empty? && !EDITORIAL_ONLY.match?(text) && !text.strip.empty?
          lines = [{ tail: "all", text: fold(text), annotations: {} }]
          metadata["unnumbered"] = true
        end
        metadata["text_layer"] = "none" if lines.empty?
        metadata["editorial_note"] = nfc(text.strip, language) if lines.empty? && !text.strip.empty?
        document = Nabu::Document.new(urn: document_ref.id, language: language, title: title(row["conventional title"]),
                                      canonical_path: document_ref.path, metadata: metadata)
        lines.each_with_index do |line, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{line[:tail]}", language: language,
                                        text: nfc(line[:text], language), annotations: line[:annotations],
                                        sequence: sequence)
        end
        document
      end

      # The numbered lines with their tails (block rule) and annotations.
      def numbered_lines(text, language)
        lines = []
        pending = []
        blocks = BlockLabels.new
        text.split(LINE_BREAK).each do |raw|
          match = NUMBERED_LINE.match(raw)
          content = match && match[:text].to_s.strip
          if match.nil? || content.empty?
            pending << raw.strip unless raw.strip.empty?
            next
          end
          annotations = { "line" => match[:n] }
          annotations["running"] = match[:running] if match[:running]
          annotations["preceding"] = pending.map { |line| nfc(line, language) } unless pending.empty?
          pending = []
          lines << { tail: blocks.tail(match[:n]), text: content, annotations: annotations }
        end
        lines.last[:annotations]["trailing"] = pending.map { |line| nfc(line, language) } if lines.any? && pending.any?
        lines
      end

      def text_metadata(id, row, manuscript)
        metadata = {
          "kyp_id" => "KYP T#{id}",
          "text_no" => value(row["text_no"]),
          "manuscript" => (row["manuscripts"].to_s.strip.empty? ? nil : "KYP M#{row['manuscripts'].strip}"),
          "position" => value(row["position"]),
          "text_type" => value(row["type_of_text"]),
          "original_title" => value(row["original_title"]),
          "title_translation" => value(row["title_translation"]),
          "languages" => value(row["languages"]),
          "language_notes" => value(row["language/dialect notes"]),
          "dialect" => value(row["dialect"]),
          "scripts" => value(row["scrips"]),
          "sigla" => value(row["sigla"]),
          "editor" => value(row["editor"]),
          "bibliography" => value(row["bibliography"]),
          "apparatus" => value(row["Apparatus"]),
          "notes" => value(row["notes"]),
          "upstream_page" => format(TEXT_PAGE, id: id),
          "coptic_scriptorium" => value(row["scriptorium_link"])
        }
        date = date_of(row["date-copy-earliest"], row["date-copy-latest"])
        metadata["date"] = date if date
        metadata.merge!(manuscript_metadata(manuscript)) if manuscript
        facets = manuscript ? manuscript_facets(manuscript) : {}
        dialect = value(row["dialect"])
        facets["dialect"] = { "value" => dialect } if dialect
        metadata["facets"] = facets unless facets.empty?
        metadata.compact
      end

      # -- the -en translation sibling -----------------------------------------

      def parse_translation(document_ref, row)
        id = document_ref.metadata.fetch("text_id")
        document = Nabu::Document.new(
          urn: document_ref.id, language: TRANSLATION_LANGUAGE, title: title(row["conventional title"]),
          canonical_path: document_ref.path,
          metadata: { "kind" => "translation", "kyp_id" => "KYP T#{id}", "upstream_page" => format(TEXT_PAGE, id: id) }
        )
        translation_segments(row["translation"].to_s).each_with_index do |segment, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{segment[:tail]}", language: TRANSLATION_LANGUAGE,
                                        text: nfc(segment[:text], TRANSLATION_LANGUAGE),
                                        annotations: segment[:annotations], sequence: sequence)
        end
        raise ParseError, "#{document_ref.id}: the translation carries no text" if document.empty?

        document
      end

      # The translation cut at its line markers (class note).
      def translation_segments(translation)
        segments = []
        blocks = BlockLabels.new
        current = { tail: "head", text: +"", annotations: {} }
        rest = translation
        until rest.empty?
          match = next_marker(rest)
          if match.nil?
            current[:text] << rest
            break
          end
          current[:text] << rest[0, match[:start]]
          if match[:label] == current[:annotations]["line"]
            # The same marker twice running ("[11] writes with his [11]
            # ⟨own⟩ hand", KYP T344) continues its line — never a new block.
            current[:text] = "#{current[:text].rstrip} "
            rest = rest[match[:finish]..].lstrip
            next
          end

          segments << current
          current = { tail: blocks.tail(match[:label]), text: +"", annotations: { "line" => match[:label] } }
          current[:annotations]["marker"] = match[:raw] unless match[:raw].strip == match[:label]
          rest = rest[match[:finish]..]
        end
        segments << current
        segments.each { |segment| segment[:text] = fold(segment[:text]) }
        segments.reject! { |segment| segment[:text].empty? }
        segments.first[:tail] = "all" if segments.size == 1 && segments.first[:tail] == "head"
        segments
      end

      def next_marker(text)
        offset = 0
        while (match = BRACKET.match(text, offset))
          raw = match[1]
          label = (BARE_MARKER.match(raw) || LOCATOR_MARKER.match(raw))&.[](1)
          return { start: match.begin(0), finish: match.end(0), label: label, raw: raw } if label

          offset = match.end(0)
        end
        nil
      end

      # -- the catalogue manuscript document -----------------------------------

      def parse_manuscript(document_ref, manuscripts)
        id = document_ref.metadata.fetch("manuscript_id")
        row = manuscripts[id] or raise ParseError, "#{document_ref.path}: manuscript #{id} not found"
        metadata = { "kyp_id" => "KYP M#{id}", "text_layer" => "none" }.merge(manuscript_metadata(row))
        date = date_of(row["date earliest"], row["date latest"])
        metadata["date"] = date if date
        facets = manuscript_facets(row)
        dialect = value(row["dialect"])
        facets["dialect"] = { "value" => dialect } if dialect
        metadata["facets"] = facets unless facets.empty?
        Nabu::Document.new(urn: document_ref.id, language: language_of(row["languages"]),
                           title: title(row["Sigla"].to_s.split(LINE_BREAK).first),
                           canonical_path: document_ref.path, metadata: metadata.compact)
      end

      # The object's own fields, shared by its texts and its catalogue
      # document (verbatim; the axis-shaped ones parsed).
      def manuscript_metadata(row)
        tm = row["Tm"].to_s.split(/\s+/).grep(/\A\d+\z/)
        {
          "manuscript_sigla" => value(row["Sigla"]),
          "manuscript_languages" => value(row["languages"]),
          "category" => value(row["Category"]),
          "contents" => value(row["contents"]),
          "date_notes" => value(row["date_notes"]),
          "present_location" => value(row["present_location"]),
          "state_of_preservation" => value(row["State of Preservation"]),
          "state_of_edition" => value(row["State of Edition"]),
          "archive" => value(row["Archive Name"]),
          "provenance_notes" => value(row["provenance_notes"]),
          "place" => place_of(row["findspot"], row["TM Pl findspot"]),
          "writing_place" => place_of(row["Writingspot"], row["TM Pl. Writingspot"]),
          "tm_nr" => tm.first,
          "tm_nrs" => (tm if tm.size > 1)
        }.compact
      end

      def manuscript_facets(row)
        facets = {}
        heads = row["Category"].to_s.split(LINE_BREAK).filter_map { |label| category_head(label) }.uniq
        facets["genre"] = { "value" => heads.join(" | ") } unless heads.empty?
        material = value(row["material"])
        facets["material"] = { "value" => material } if material
        form = value(row["form"])
        facets["object_type"] = { "value" => form } if form
        facets
      end

      # "Magical (applied ?)" → "Magical"; "Oracle ticket (?)" → "Oracle ticket".
      def category_head(label)
        head = label.to_s.strip.sub(/\s*\(.*\z/m, "").sub(/\s*\?\z/, "").strip
        head.empty? ? nil : Normalize.nfc(head)
      end

      def place_of(name, tm_place)
        name = value(name)
        return nil if name.nil?

        place = { "ancient" => name }
        ref = tm_place.to_s.strip
        place["ref"] = "tm:#{ref}" if ref.match?(/\A\d+\z/)
        place
      end

      def date_of(earliest, latest)
        not_before = signed_year(earliest)
        not_after = signed_year(latest)
        return nil if not_before.nil? && not_after.nil?

        { "not_before" => not_before, "not_after" => not_after,
          "raw" => [earliest, latest].map { |year| year.to_s.strip }.join(" to ") }.compact
      end

      def signed_year(value)
        text = value.to_s.strip
        text.match?(/\A-?\d+\z/) && text != "0" ? Integer(text, 10) : nil
      end

      def language_of(languages)
        entries = languages.to_s.split(LINE_BREAK).map { |entry| entry.strip.sub(/\s*\(\?\)\z/, "").strip }
        first = entries.find { |entry| !entry.empty? }
        LANGUAGES.fetch(first, "und")
      end

      # -- small helpers ---------------------------------------------------------

      def value(raw)
        text = raw.to_s.strip
        text.empty? ? nil : Normalize.nfc(text.gsub(LINE_BREAK, "\n"))
      end

      def title(raw)
        text = raw.to_s.strip
        text.empty? ? nil : Normalize.nfc(text)
      end

      # Line breaks inside one segment fold to a space (whitespace inside a
      # line stays as upstream wrote it).
      def fold(text)
        text.gsub(/[ \t]*(?:\r\n?|\n)+[ \t]*/, " ").strip
      end

      def nfc(text, language)
        SourceRead.nfc(text, language: language, source: SLUG)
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
              "kyprianos: #{FILES.fetch(subdir).fetch(:filename)} misses its sha256 pin (expected " \
              "#{@pins.fetch(subdir)}, got #{fetch.sha}) — the file at #{FILES.fetch(subdir).fetch(:url)} " \
              "changed; review #{HELP_URL} and re-pin only after reading it (owner decision)"
      end

      def fetch_notes(fetches)
        shas = fetches.map do |subdir, fetch|
          "#{subdir} #{fetch.not_modified? ? 'not modified (304)' : "pin verified #{fetch.sha[0, 8]}"}"
        end
        [shas.join(" · "), attic_notes(fetches.values.flat_map(&:atticked))].compact.join("; ")
      end

      # Tails under the block rule: a label seen before in the current block
      # opens the next one ("b2:<n>").
      class BlockLabels
        def initialize
          @block = 1
          @seen = {}
        end

        def tail(label)
          if @seen.key?(label)
            @block += 1
            @seen = {}
          end
          @seen[label] = true
          @block > 1 ? "b#{@block}:#{label}" : label
        end
      end
    end
  end
end
