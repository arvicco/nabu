# frozen_string_literal: true

require_relative "helsinki_cocoa_parser"

module Nabu
  module Adapters
    # The Helsinki Corpus of English Texts, diachronic part (compiled at the
    # University of Helsinki under Matti Rissanen with Merja Kytö; released
    # 1991; the Manual by Merja Kytö): about 1.57 million
    # words of English from the eighth century to 1710 in dated, coded
    # samples — Old English from the earliest charters and Cædmon's Hymn to
    # the Peterborough Chronicle, Middle English from the Lambeth homilies
    # and Ancrene Wisse to Malory and Caxton, Early Modern English from More
    # and Tyndale to Pepys, Locke and Vanbrugh. Every text carries the
    # compilers' header: sub-period, dialect, verse or prose, text type,
    # author, audience. The original COCOA-coded plain-text edition, as the
    # Oxford Text Archive deposit serves it; the HelsinkiCocoaParser family
    # holds the format, this class identity and the mined axes.
    #
    # == Upstream's delivery grains (the deposit, census 2026-12-20)
    #
    # The LLDS record (20.500.14106/1477) serves four plain-text files and
    # nothing else — no TEI edition (the 2011 TEI XML edition circulates
    # only through Kielipankki behind an academic login): hki1477.txt, the
    # corpus (9,771,565 B), and hmanual1/2/3-1477.txt, three parts of the
    # Manual (Texts and File Names with the Character Set; Source Texts;
    # Abbreviated Titles). The adapter fetches the corpus file only: the
    # Manual parts are documentation whose per-text facts (title, edition,
    # sub-period, file) the corpus's own headers and source comments carry.
    # Inside the corpus file:
    # - <B …> text files (242, the Manual: "the 242 text files") → not the
    #   document: a file runs several texts together (CODOCU3 holds 19
    #   charters and wills, CEPRIV1 a dozen letter-writers), each with its
    #   own header.
    # - <Q …> text identifiers (432; 467 headers, the repeats being one text
    #   whose header restates a changed parameter) → THE DOCUMENT GRAIN,
    #   urn:nabu:helsinki:<file>.<abbreviated title> (urn:nabu:helsinki:
    #   CODOCU1.HARM3), both verbatim, the "/" of AELFR2/8 written "-".
    #   The abbreviated title is the Manual's own key for a text ("the
    #   'text identifier'", Part Three) and never crosses files.
    # - <S SAMPLE n> samples (692) → passage annotation: a sample can hold
    #   several texts (CODOCU1's sample 2 runs over four charters) and a text
    #   several samples, so the sample is no document.
    # - <P …>/<R …> the source edition's page and line → THE PASSAGE GRAIN:
    #   one passage per reference point, cited page.line as the Manual cites
    #   ("PP. 5.26 - 6.28" → …:5.26; a page with no line yet → …:5), the
    #   page's internal spaces dropped ("II, 67" → "II,67"); a citation that
    #   recurs within a text (176 corpus-wide: a resumed text, a second
    #   volume) takes "~2", "~3" … in order.
    # Reconciliation: 432 documents = every abbreviated title the Manual's
    # Part Three lists (406 head entries plus the 26 further identifiers
    # its grouped entries wrap onto following lines: ROB6 … ROB103, WHIT19,
    # LAMB7 … LAMB15, WSERM32 …), none missing either way; 242 files = the
    # Manual's 242. The Manual names no total of texts.
    #
    # == Dry parse of the pinned file (2026-12-20)
    #
    # 432 documents (ang 150 · enm 144 · en 138), 24,065 passages from the
    # text segments (the segments holding only comments — the source-edition
    # lists, the Cameron numbers, headings that are editor's comments — give
    # them to the document's "notes"); 0 undefined letter codes; the file
    # reads in ~2 s, the whole parse ~1 min (the search-form fold).
    #
    # == Mined axes (the header of every text)
    #
    # - date: the Helsinki sub-period of the header's C item — O1 –850, O2
    #   850–950, O3 950–1050, O4 1050–1150, M1 1150–1250, M2 1250–1350, M3
    #   1350–1420, M4 1420–1500, E1 1500–1570, E2 1570–1640, E3 1640–1710
    #   (the Manual's section heads). A paired code (O2/3, M2/4) is
    #   composition / manuscript, "X" unknown (OX/3, MX/1): the date is the
    #   composition period, class composition, attributed to the corpus
    #   ("O2 (Helsinki period of composition)"); with the composition
    #   unknown it is the manuscript period, the witness's date (no class).
    #   The header's O and M items restate the same bands and ride verbatim.
    #   Both periods ride as composition_period / manuscript_period.
    # - lect: the period's letter is the language — O ang, M enm, E en —
    #   and the period code, verbatim, is the facet the lect rules stage
    #   from (ang:o1–o4, enm:m1–m4, en:early; composition unknown stays
    #   bare); the dialect code is the facet the Old English variety rules
    #   compose from (WS, K, AM, AN, A and their compounds). The Middle
    #   English dialect codes (SO, EMO, WML …) ride verbatim: the registry
    #   deliberately mints no Middle English dialect, and the delivered
    #   Manual parts do not define the codes' final O/L.
    # - kind: the text type (T) and verse/prose (V) → config/kind_map.yml;
    #   a text whose repeated header changes type keeps both (text_type,
    #   text_type_also).
    # - places: none. The dialect code is a language claim; the headers
    #   name no place of writing.
    # - The rest of the header rides verbatim, X (unknown) omitted: author,
    #   contemporaneity, relation to a foreign original and its language,
    #   relation to spoken language, the author's sex, age and rank, the
    #   audience, participant relation, interaction, setting, prototypical
    #   text category; a value a repeated header changes rides in
    #   header_variants.
    #
    # == Share of the corpus before 1500 (by words, from the period codes)
    #
    # The Manual's Part Three word counts (which leave out foreign-language
    # stretches and comments) by period letter: Old English 413,250, Middle
    # English 608,570, Early Modern English 551,000 — 1,572,820 words, of
    # which 1,021,820 (65.0%) fall before 1500 (O1–M4). The parsed surface,
    # counted the same way, gives 396,445 + 596,295 of 1,538,754 (64.5%).
    #
    # == Overlap with held sources (declared, both kept)
    #
    # The samples are extracts — a few thousand words a text — of standard
    # editions, many of which the library holds whole:
    # - ycoe: 26 of Helsinki's 70 Old English file names are YCOE file
    #   stems (coboeth, cobede, coorosiu, codocu1–4, colaece …); most other
    #   Old English prose files (the Chronicle manuscripts, the laws,
    #   Wulfstan, Ælfric's letters and prefaces, Gregory's Dialogues, the
    #   Martyrology) are YCOE texts under other names — YCOE's file names,
    #   periods and dialect labels descend from this corpus. Helsinki-only
    #   Old English: the interlinear glosses (Vespasian Psalter, Lindisfarne
    #   and Rushworth Gospels, the Durham Ritual), the prose Paris Psalter,
    #   the Prognostics.
    # - ycoep and aspr: all 14 YCOEP files are Helsinki's Old English verse
    #   files by name (YCOEP parses exactly these samples); every Old
    #   English verse sample is a poem ASPR holds whole.
    # - cme, pcmep: the same Middle English works recur — the Ayenbite,
    #   Chaucer's Astrolabe, the Ormulum, Cursor Mundi, the Brut, Trevisa's
    #   Polychronicon, Rolle, Mandeville, Malory.
    # - pceec2: the letter collections overlap (Paston, Stonor, Plumpton,
    #   Hatton …), PCEEC being the later, fuller corpus of the same team.
    # - eebo-tcp: the Early Modern printed books, the Authorized Version
    #   among them.
    #
    # == License (research_private)
    #
    # The LLDS record: "This item is Academic Use and licensed under: Oxford
    # Text Archive"; its rights statement: "Use of this resource is
    # restricted in some manner. Usually this means that it is available for
    # non-commercial use only with prior permission of the depositor and on
    # condition that this header is included in its entirety with any copy
    # distributed." The OTA User Agreement allows personal copies for
    # non-commercial research. Followed as the York corpora from the same
    # deposit host are: research_private, credited, never redistributed —
    # fixtures under the gitignored local/fixtures/helsinki/.
    class Helsinki < Nabu::Adapter
      SLUG = "helsinki"
      URN_PREFIX = "urn:nabu:helsinki:"
      RECORD_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/1477"
      FILE_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/1477/" \
                 "hki1477.txt?sequence=4&isAllowed=y"
      FILENAME = "hki1477.txt"
      # sha256 of the 9,771,565-byte file (Last-Modified 2022-08-31),
      # downloaded 2026-12-20.
      FILE_SHA256 = "0bee4f2c7401d00786ebaaf5fa2bcd412925a9d91880de4e9f1b0f3bf2a3c96b"

      # The Helsinki sub-periods (the Manual's section heads); O1 is open
      # below.
      PERIODS = {
        "O1" => [nil, 850], "O2" => [850, 950], "O3" => [950, 1050], "O4" => [1050, 1150],
        "M1" => [1150, 1250], "M2" => [1250, 1350], "M3" => [1350, 1420], "M4" => [1420, 1500],
        "E1" => [1500, 1570], "E2" => [1570, 1640], "E3" => [1640, 1710]
      }.freeze
      LANGUAGES = { "O" => "ang", "M" => "enm", "E" => "en" }.freeze
      PERIOD_CODE = %r{\A([OME])([X1-4])(?:/([X1-4]))?\z}

      # Header items → metadata keys (the reference code Q and period C are
      # handled on their own).
      FIELDS = {
        "N" => "name", "A" => "author", "O" => "original_date", "M" => "manuscript_date",
        "K" => "contemporaneity", "D" => "dialect", "V" => "form", "T" => "text_type",
        "G" => "relation_to_foreign_original", "F" => "foreign_original", "W" => "relation_to_spoken",
        "X" => "author_sex", "Y" => "author_age", "H" => "author_rank", "U" => "audience",
        "E" => "participant_relation", "J" => "interaction", "I" => "setting", "Z" => "prototypical_category"
      }.freeze

      TERMS = [
        "The LLDS record (#{RECORD_URL}): \"This item is Academic Use and licensed under: Oxford Text " \
        "Archive\"; its rights statement: \"Use of this resource is restricted in some manner. Usually this " \
        "means that it is available for non-commercial use only with prior permission of the depositor and on " \
        "condition that this header is included in its entirety with any copy distributed.\"",
        "The University of Oxford Text Archive User Agreement " \
        "(https://llds.ling-phil.ox.ac.uk/llds/xmlui/page/licence-ota): \"duplication or sale of all or " \
        "part of any of the data collections is not permitted, except that material may be duplicated by " \
        "you for your research use or educational purposes in electronic or print form\"; \"To use and to " \
        "make personal copies of any part of the data collections only for the purposes of non-commercial " \
        "research or teaching.\""
      ].join(" ").freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Helsinki Corpus of English Texts (diachronic part)",
        license: "#{TERMS} Read 2026-12-20 → local research ingest only, never redistributed",
        license_class: "research_private",
        upstream_url: RECORD_URL,
        parser_family: "helsinki-cocoa",
        credit: "The Helsinki Corpus of English Texts, diachronic part (Department of English, University of " \
                "Helsinki; compiled by Matti Rissanen, Merja Kytö, Leena Kahlas-Tarkka, Matti Kilpiö, Saara " \
                "Nevanlinna, Irma Taavitsainen, Terttu Nevalainen and Helena Raumolin-Brunberg, 1991); " \
                "Oxford Text Archive"
      )

      def self.manifest = MANIFEST

      # The probe HEADs the bitstream: reachability and Last-Modified drift
      # against the .file-fetch.json pin.
      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      def initialize(pin: FILE_SHA256)
        super()
        @pin = pin
        @corpus = {}
      end

      # One DocumentRef per text, in file order. A workdir without the file
      # yields nothing (the pre-fetch state).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, FILENAME)
        return unless File.file?(path)

        corpus(path).each_value do |text|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: urn(text), path: File.expand_path(path),
                                           metadata: { "file" => text.file, "text_id" => text.abbr }))
        end
      end

      def parse(document_ref)
        text = corpus(document_ref.path).fetch([document_ref.metadata.fetch("file"),
                                                document_ref.metadata.fetch("text_id")]) do
          raise Nabu::ParseError, "#{document_ref.id}: no such text in #{document_ref.path}"
        end
        build(document_ref, text)
      end

      # The single deposit file through FileFetch (conditional GET, attic
      # contract), the body checked against the sha256 pin before the tree
      # is touched.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: FILE_URL, dir: workdir, filename: FILENAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        base = fetch.not_modified? ? "not modified (304)" : "LLDS deposit sha pin verified"
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                        notes: [base, attic_notes(fetch.atticked)].compact.join("; "))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      # { "O1" … } → the period hash, nil for X or an unknown code.
      def self.period(code)
        span = PERIODS[code] or return nil
        { "label" => code, "not_before" => span[0], "not_after" => span[1] }.compact
      end

      # "O2/3" → [composition, manuscript] period hashes (either nil).
      def self.periods(code)
        match = PERIOD_CODE.match(code.to_s) or return [nil, nil]
        letter, first, second = match.captures
        [period("#{letter}#{first}"), period("#{letter}#{second || first}")]
      end

      private

      def corpus(path)
        stat = File.stat(path)
        @corpus[[path, stat.mtime, stat.size]] ||=
          HelsinkiCocoaParser.new.texts(path).to_h { |text| [[text.file, text.abbr], text] }
      end

      def urn(text) = "#{URN_PREFIX}#{text.file}.#{text.abbr.tr('/', '-')}"

      def build(document_ref, text)
        metadata = document_metadata(text)
        language = LANGUAGES.fetch(metadata.fetch("period", "")[0]) do
          raise Nabu::ParseError, "#{document_ref.id}: period code #{metadata['period'].inspect} names no language"
        end
        passages, notes = passages(document_ref.id, text, language)
        undefined = HelsinkiCocoaParser.undefined_codes(passages.map(&:text))
        metadata["notes"] = notes unless notes.empty?
        metadata["undefined_codes"] = undefined unless undefined.empty?
        document = Nabu::Document.new(urn: document_ref.id, language: language, canonical_path: document_ref.path,
                                      title: metadata["name"] || text.abbr, metadata: metadata)
        passages.each { |passage| document << passage }
        document
      end

      # [passages, notes]: a segment whose surface is empty (only comments —
      # the source-edition list, an omission note) gives its comments to the
      # document's notes.
      def passages(urn, text, language)
        seen = Hash.new(0)
        notes = []
        passages = []
        text.segments.each do |segment|
          surface, comments = HelsinkiCocoaParser.surface(segment.lines)
          next notes.concat(comments) if surface.empty?

          passages << Nabu::Passage.new(
            urn: "#{urn}:#{citation(segment, seen)}", language: language, text: surface,
            sequence: passages.size + 1,
            annotations: { "page" => segment.page, "line" => segment.line, "sample" => segment.sample,
                           "comments" => comments.empty? ? nil : comments }.compact
          )
        end
        [passages, notes]
      end

      def citation(segment, seen)
        base = [segment.page&.delete(" "), segment.line].compact.join(".")
        base = "0" if base.empty?
        seen[base] += 1
        seen[base] == 1 ? base : "#{base}~#{seen[base]}"
      end

      def document_metadata(text)
        first = text.headers.first
        metadata = { "file" => text.file, "text_id" => text.abbr, "reference_code" => first["Q"],
                     "period" => first["C"] }
        FIELDS.each do |code, key|
          value = first[code]
          metadata[key] = value if value && value != "X"
        end
        types = text.headers.filter_map { |header| header["T"] }.uniq.reject { |type| type == "X" }
        metadata["text_type_also"] = types[1] if types.size > 1
        variants = header_variants(text.headers)
        metadata["header_variants"] = variants unless variants.empty?
        metadata["samples"] = text.segments.filter_map(&:sample).uniq
        metadata.delete("samples") if metadata["samples"].empty?
        metadata.merge(period_metadata(first["C"])).compact
      end

      def header_variants(headers)
        (["C"] + FIELDS.keys).each_with_object({}) do |code, variants|
          values = headers.filter_map { |header| header[code] }.uniq
          variants[FIELDS.fetch(code, "period")] = values if values.size > 1
        end
      end

      def period_metadata(code)
        composition, manuscript = self.class.periods(code)
        date = if composition
                 period_date(composition, "Helsinki period of composition").merge("class" => "composition")
               elsif manuscript
                 period_date(manuscript, "Helsinki period of the manuscript")
               end
        { "composition_period" => composition, "manuscript_period" => manuscript, "date" => date }
      end

      def period_date(period, what)
        { "not_before" => period["not_before"], "not_after" => period["not_after"],
          "raw" => "#{period['label']} (#{what})" }.compact
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{SLUG}: downloaded file misses the sha256 pin (expected #{@pin}, got #{fetch.sha}) — the " \
              "deposit is frozen, so this is corruption or a re-deposit; read #{RECORD_URL} before re-pinning"
      end
    end
  end
end
