# frozen_string_literal: true

require "nokogiri"

require_relative "../zip_reader"
require_relative "source_read"

module Nabu
  module Adapters
    # theot: THEOT — the Textual History of the Ethiopic Old Testament
    # (project directors Steve Delamarter and Curt Niccum; theotweb.github.io/
    # theot). The project transcribes, book by book, the Gǝʿǝz text of the Old
    # Testament as each of a sample of manuscripts carries it — the 14th- to
    # 20th-century codices of the Ethiopian Manuscript Microfilm Library
    # (EMML), the Ethiopic Manuscript Imaging Project (EMIP), Gunda Gunde,
    # the Bibliothèque nationale's d'Abbadie collection, the Bodleian, the
    # Vatican's Cerulli collection, UNESCO's Ethiopian microfilms, the
    # Institute of Ethiopian Studies and others — plus a few printed texts
    # (Ludolf's 1701 Psalter, the 20th-century Mahbara Hawaryat text, the
    # New Ge'ez Bible). The transcriptions are the project's working files,
    # marked "draft" in every file name, published as Word documents inside
    # the project website's GitHub repository.
    #
    # == License (the research class, admitted and credited)
    #
    # The repository carries no licence and the site states none (home,
    # about, reports pages read 2026-12-11). The manuscripts are public
    # domain; the transcriptions are the project's work, held in a private
    # research library with THEOT credited beside every passage, nothing
    # republished → research_private on the ociana/corpus-gysseling
    # non-grant precedent (no grant gate; the class keeps the text off MCP,
    # the site figures and nabu-data). Fixtures live under the gitignored
    # local/fixtures/theot/.
    #
    # == Upstream's delivery grains (census 2026-12-11, repo main @ f47da8ed)
    #
    # Everything sits under docs/reports/type1|type2/<book dir>/:
    # - the transcription DOCX — TAKEN as the document: one manuscript's text
    #   of one book (178 files; most under <book>/transcriptions/, Daniel's
    #   and one Nahum file one level up). A DOCX is a zip; word/document.xml
    #   is read with Nokogiri through Nabu::ZipReader (no new gem).
    # - the transcription in a legacy format — REJECTED, counted by rule:
    #   the five Ruth files as Word 97 binaries (.doc) and the New Ge'ez
    #   Bible Psalter as RTF (8.6 MB). Neither format is read.
    # - the book page book_<dir>.html (33 pages) — read as METADATA: its
    #   "Sample of Manuscripts" list and "Best Representative" lines date
    #   each manuscript ("EMML6686_17th", "Gunda Gunde 106 (1682-1706)").
    # - the variant reports (PDF "dots and bars" / dendrogram charts),
    #   manuscript photographs (JPG), carousels and scripts — the project's
    #   analysis and site furniture: outside the sparse cone, never fetched.
    #
    # Two DUPLICATE rules, both counted in discovery_skips: a file keys to
    # (book, manuscript) — the book from the file name, the manuscript from
    # its siglum — and one file per key is taken: the HIGHEST draft wins
    # (Nahum in EMIP 949: draft 08 in nah/ over draft 05 in
    # nah/transcriptions/), then the copy filed under its own book's
    # directory (the seven Obadiah files that also sit, byte-identical, in
    # exo/transcriptions/).
    #
    # == Reconciliation (census 2026-12-11)
    #
    # The cone holds 178 .docx + 5 .doc + 1 .rtf = 184 transcription files.
    # Expected: 170 documents + 14 skipped by rule (7 misfiled Obadiah
    # copies, 1 superseded Nahum draft, 6 legacy-format files). Dry parse
    # of the live tree through the adapter (2026-12-13): 170 documents /
    # 31,558 passages, 0 quarantined. One .docx — Proverbs in the New Ge'ez
    # Bible — is a "Strict Open XML" save (w:conformance="strict"), its
    # wordprocessingml under the ISO namespace
    # http://purl.oclc.org/ooxml/wordprocessingml/main; the reader picks
    # the document root's namespace (strict or transitional), so it reads
    # like the rest — 914 passages in the numbered layout (below; 1,986
    # paragraph blocks before that layout was read). The first sync, before
    # the namespace fix, read it as empty and quarantined it.
    #
    # == Documents and passages
    #
    #   urn:nabu:theot:<book>:<siglum>          e.g. …:oba:emml-6686
    #   urn:nabu:theot:<book>:<siglum>:<ch>.<v> e.g. …:oba:emml-6686:1.3
    #   urn:nabu:theot:<book>:<siglum>:b<k>     (unversified files)
    #
    # <book> is the USFM-style book token the alignment registry uses (oba,
    # nam, jol, sng; ps2 = Psalm 151, s3y = the Song of Azariah, lje = the
    # Epistle of Jeremiah); <siglum> is the file name's manuscript siglum,
    # slugged. Four layouts are read:
    # - VERSIFIED files label each line "Oba 01:03a", "Psalm 151:1b",
    #   "Deut. 1:1", "Bel 1": one passage per VERSE, cited <ch>.<v> (numbers
    #   unpadded; a flat label cites <v> alone; "01:21.1" — a line the
    #   manuscript adds after a verse — cites 1.21.1). The project's half-
    #   verse lines (a/b/c…) join into their verse with a space, their
    #   labels listed in the "labels" annotation. Verse 0 is the
    #   manuscript's own title or incipit line. A verse label repeated out
    #   of sequence keeps its own passage, suffixed :b2, :b3.
    # - NUMBERED files (a printed edition's own numbering — the New Ge'ez
    #   Bible's Proverbs: a bare chapter number over its "ምዕራፍ" heading,
    #   then "1 ምሳሌያተ …" verse lines whose unnumbered stich lines follow):
    #   one passage per verse, cited <ch>.<v> like the versified files, the
    #   printed number dropped from the text, the headings dropped as
    #   apparatus. A book's title line is its first chapter's verse 0; a
    #   closing "ተፈጸመ …" colophon cites after the last verse (<ch>.<v>.1,
    #   the Obadiah shape). A part marker ("Proverbs II") restarts the
    #   edition's count; its chapters map into the book's citation scheme
    #   through PART_CHAPTERS (Tägsas 1–5 → Proverbs 25–29, 6 → 31:10–31),
    #   the edition's own citation kept as "edition_citation" ("II 6:1").
    #   The edition's chapter 24 (24, 30 and 31:1–9 in the Septuagint order,
    #   81 verses under one count) keeps its printed numbers, declared:
    #   its 24.35–24.81 are the edition's, not a Hebrew-order verse.
    # - COLUMN files (the diplomatic drafts: "f. 131r" lines, then one
    #   paragraph per column "(col. 1) …") — one passage per column,
    #   annotated "folio" and "column".
    # - PAGE files (Exodus in EMML 7865: "image name: … original page
    #   number: N" lines) and other unlabeled layouts (Ludolf's Psalter, one
    #   printed line per paragraph) — one passage per paragraph, annotated
    #   "page" where the file names one.
    # Unversified passages cite b<k>, the block ordinal — never a bare
    # number that could pass for a verse.
    #
    # Text is the transcription VERBATIM: the project's editorial marks —
    # ( ) { } [ ] ‹ › + _ — and the manuscripts' own punctuation (፡ ። ፨) and
    # numerals stay as written; tabs become spaces, runs of spaces collapse.
    #
    # == Dropped (declared)
    #
    # - The front matter (every line before the first verse label, or
    #   before the first Gǝʿǝz-script line in an unversified file): the
    #   file title, folio range, the transcribers' credits, the image links,
    #   the transcribers' working notes — kept in metadata ("front_matter",
    #   "folios", "image_links"), never as passages.
    # - Latin-script lines after the front matter in a versified file (a
    #   stray working note) — counted in metadata "dropped_lines".
    # - Tracked deletions (w:delText) and the footnote/endnote parts
    #   (empty Word separators in every sampled file).
    #
    # == Mined
    #
    # Book, siglum, recension label from the file name ("Standardized",
    # "MTR", "Old Giyorgis", "Hebraist Edition"), draft number, folio
    # range, and the manuscript's DATE from the book page — a signed-year
    # envelope (:structured lane): "17th" → 1601–1700, "l15th" → 1451–1500,
    # "15-16th" → 1401–1600, "1588/9" → 1588–1589. A siglum the page does
    # not list (or lists undated) stays undated — except a printed edition
    # whose front matter carries its imprint ("The Bible Society of
    # Ethiopia (2021), …", the New Ge'ez Bible): that year, class edition.
    class Theot < Nabu::Adapter
      SLUG = "theot"
      REPO_URL = "https://github.com/theotweb/theot"
      SITE_URL = "https://theotweb.github.io/theot/"
      URN_PREFIX = "urn:nabu:theot:"
      LANGUAGE = "gez"
      REPORTS = File.join("docs", "reports")

      # The sparse cone: the transcriptions in every format upstream ships
      # them (so the legacy files are censused) and the book pages.
      SPARSE_PATHS = ["docs/reports/**/*.docx", "docs/reports/**/*.doc", "docs/reports/**/*.rtf",
                      "docs/reports/**/book_*.html"].freeze

      CREDIT = "THEOT — Textual History of the Ethiopic Old Testament (Steve Delamarter, Curt Niccum " \
               "and the THEOT transcription teams; #{SITE_URL})".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "THEOT — Ethiopic Old Testament manuscript transcriptions (Textual History of the Ethiopic " \
              "Old Testament)",
        license: "No licence stated (repository and site read 2026-12-11). The manuscripts are public " \
                 "domain; the draft transcriptions are THEOT's work, held in a private research library, " \
                 "credited beside every passage, nothing republished. Credit THEOT (Steve Delamarter, " \
                 "Curt Niccum and the THEOT transcription teams)",
        license_class: "research_private",
        upstream_url: REPO_URL,
        parser_family: "theot-docx",
        credit: CREDIT
      )

      # One book: the URN token, the display name, the website's directory
      # and the file-name pattern (tested in order — Psalm 151 before
      # Psalms, the Song of Azariah before the Song of Songs, Bel before
      # Daniel, the Epistle before Jeremiah).
      Book = Data.define(:code, :name, :dir, :pattern)

      BOOKS = [
        Book.new(code: "ps2", name: "Psalm 151", dir: "psa151", pattern: /psalm\s*151/i),
        Book.new(code: "psa", name: "Psalms", dir: "psa", pattern: /psalms\b/i),
        Book.new(code: "s3y", name: "Song of Azariah", dir: "three", pattern: /song\s+of\s+azariah/i),
        Book.new(code: "sng", name: "Song of Songs", dir: "song", pattern: /song\s+of\s+songs/i),
        Book.new(code: "bel", name: "Bel and the Dragon", dir: "bel",
                 pattern: /danielbel|bel\s+and\s+the\s+dragon/i),
        Book.new(code: "dan", name: "Daniel", dir: "dan", pattern: /daniel\b/i),
        Book.new(code: "lje", name: "Epistle of Jeremiah", dir: "epjer", pattern: /epistle\s+of\s+jeremiah/i),
        Book.new(code: "jer", name: "Jeremiah", dir: "jer", pattern: /jeremiah\b/i),
        Book.new(code: "amo", name: "Amos", dir: "amos", pattern: /amos\b/i),
        Book.new(code: "deu", name: "Deuteronomy", dir: "deu", pattern: /deuteronomy\b/i),
        Book.new(code: "ecc", name: "Ecclesiastes", dir: "ecc", pattern: /ecclesiastes\b/i),
        Book.new(code: "exo", name: "Exodus", dir: "exo", pattern: /exodus\b/i),
        Book.new(code: "hos", name: "Hosea", dir: "hos", pattern: /hosea\b/i),
        Book.new(code: "jdg", name: "Judges", dir: "judg", pattern: /judges\b/i),
        Book.new(code: "nam", name: "Nahum", dir: "nah", pattern: /nahum\b/i),
        Book.new(code: "oba", name: "Obadiah", dir: "oba", pattern: /obadiah\b/i),
        Book.new(code: "est", name: "Esther", dir: "est", pattern: /esther\b/i),
        Book.new(code: "ezk", name: "Ezekiel", dir: "ezek", pattern: /ezekiel\b/i),
        Book.new(code: "hab", name: "Habakkuk", dir: "hab", pattern: /habakkuk\b/i),
        Book.new(code: "hag", name: "Haggai", dir: "hag", pattern: /haggai\b/i),
        Book.new(code: "job", name: "Job", dir: "job", pattern: /job\b/i),
        Book.new(code: "jol", name: "Joel", dir: "joel", pattern: /joel\b/i),
        Book.new(code: "jon", name: "Jonah", dir: "jon", pattern: /jonah\b/i),
        Book.new(code: "mal", name: "Malachi", dir: "mal", pattern: /malachi\b/i),
        Book.new(code: "mic", name: "Micah", dir: "mic", pattern: /micah\b/i),
        Book.new(code: "pro", name: "Proverbs", dir: "pro", pattern: /proverbs\b/i),
        Book.new(code: "sus", name: "Susanna", dir: "sus", pattern: /susanna\b/i),
        Book.new(code: "zec", name: "Zechariah", dir: "zec", pattern: /zechariah\b/i),
        Book.new(code: "rut", name: "Ruth", dir: "ruth", pattern: /ruth\b/i)
      ].freeze

      # The file name's parts: the book, the manuscript siglum as written,
      # the recension label(s) after it, the draft number.
      NameParts = Data.define(:book, :siglum, :label, :draft)

      DRAFT = /d(?:ra|ar)ft[\s-]*0*(\d+(?:\.\d+)?)/i # "darft 04" is upstream's own typo
      DRAFT_TAIL = /[\s,._-]*d(?:ra|ar)ft[\s-]*\d.*\z/i
      PREPPED_TAIL = /\s*prepped\b.*\z/i
      LABEL_WORD = /\A(?:standardized|versified|ea|mtr\d*|hebraist edition|(?:extended )?old giyorgis)\z/i

      TRANSCRIPTION = /\.docx\z/i
      LEGACY = /\.(?:doc|rtf)\z/i

      WORD_NS = { "w" => "http://schemas.openxmlformats.org/wordprocessingml/2006/main" }.freeze
      # Word's "Strict Open XML" save names the same vocabulary under the
      # ISO strict namespace (the New Ge'ez Bible Proverbs).
      WORD_STRICT_NS = { "w" => "http://purl.oclc.org/ooxml/wordprocessingml/main" }.freeze
      DOCUMENT_XML = "word/document.xml".b

      ETHIOPIC = /\p{Ethiopic}/
      ETHIOPIC_LETTERS = /[\p{Ethiopic}&&\p{L}]/
      LATIN_LETTERS = /\p{Latin}/
      VERSE_LABEL = /\A\s*(?<token>[A-Za-z][A-Za-z.]*)\s*(?<ch>\d+)(?::\s*(?<v>\d+))?
                     (?<part>[a-z])?(?:\.(?<sub>\d+))?(?=\s|\z)/x
      FOLIO_MARK = /\A\s*ff?\.\s*(?<folio>\d+\s*[rv]{1,2})\s*\z/i
      PAGE_MARK = /original page number:\s*(?<page>\d+)/i
      COLUMN_MARK = /\A\s*\(\s*col\.?\s*(?<column>\d+)\s*\)?\s*/i
      FOLIO_RANGE = /\A\s*(?:ff?|pp?)\.?\s*\d/i
      URL = %r{https?://[^\s<>"]+}

      # The numbered layout of a printed edition (class note).
      CHAPTER_NUMBER = /\A\d+\z/
      CHAPTER_HEADING = "ምዕራፍ" # "chapter"
      NUMBERED_VERSE = /\A(?<v>\d+)\s+(?<text>\p{Ethiopic}.*)\z/
      PART_MARKER = /\A[A-Za-z][A-Za-z\s]*\s(?<roman>I{1,3})\z/
      COLOPHON = "ተፈጸመ" # "it is finished" — the closing formula
      # A later part of a book that restarts its chapter count, keyed
      # book code → part → its chapter → [the citation chapter, the verse
      # offset]. The Ethiopic Bible prints Proverbs as two books: Messale
      # (Proverbs I, chapters 1–24, its chapter 24 carrying 24, 30 and
      # 31:1–9 in the Septuagint order under one count) and Tägsas
      # (Proverbs II), whose chapters 1–5 are Proverbs 25–29 — the incipit
      # of II 1:1 is 25:1, the verse counts 28, 28, 27, 28, 27 those of
      # 25–29 — and whose chapter 6 is 31:10–31 (II 6:1 is "who can find a
      # virtuous woman", 22 verses).
      PART_CHAPTERS = {
        "pro" => { 2 => { 1 => [25, 0], 2 => [26, 0], 3 => [27, 0], 4 => [28, 0], 5 => [29, 0], 6 => [31, 9] } }
      }.freeze
      # A front-matter imprint line, "<publisher> (<year>), …" — the
      # printed edition's own date, class edition.
      IMPRINT = /\A(?<imprint>[^()\d]+?\s*\((?<year>1[5-9]\d\d|20\d\d)\))[,.]/

      # -- names, sigla, dates (pure; the unit tests drive them) -------------

      # NameParts for a transcription file's basename, or nil when no known
      # book opens it.
      def self.name_parts(basename)
        stem = File.basename(basename, File.extname(basename)).tr("_", " ").squeeze(" ").strip
        stem = stem.sub(/\ATHEOT\s+/i, "")
        book = BOOKS.find { |candidate| stem.match?(/\A#{candidate.pattern.source}/i) } or return nil

        rest = stem.sub(/\A#{book.pattern.source}/i, "").sub(/\A\s*(?:in\b\s*)?/i, "")
        draft = rest[DRAFT, 1]
        rest = rest.sub(DRAFT_TAIL, "").sub(PREPPED_TAIL, "").sub(/[\s,.-]+\z/, "").strip
        parts = rest.split(/\s*,\s*|\s+-\s+/)
        labels = []
        labels.unshift(parts.pop) while parts.size > 1 && parts.last.match?(LABEL_WORD)
        NameParts.new(book: book, siglum: parts.join(", "), label: labels.empty? ? nil : labels.join(", "),
                      draft: draft)
      end

      def self.slug(siglum)
        ascii(siglum).gsub(/[^a-z0-9]+/, "-").delete_prefix("-").delete_suffix("-")
      end

      def self.ascii(text)
        text.unicode_normalize(:nfkd).gsub(/[^\x00-\x7F]/, "").downcase
      end

      # The collection aliases a manuscript is cited under, across the file
      # names and the book pages ("BNd'Abb35", "BN Abb 035", "Bibliothèque
      # nationale Abbadie 35" are one codex). The leftmost alias in the
      # squeezed siglum wins; its shelf number follows it.
      # Short aliases are anchored at the siglum's start ("bl" must never
      # fire inside "Bibliothèque", nor "ies" inside "Davies").
      KEY_ALIASES = [
        [/abb(?:adie)?|\Abnab/, "abb"],
        [/hunt(?:ington)?/, "hunt"],
        [/(?:vat)?cer(?:ulli)?(?:vat)?/, "vatcer"],
        [/\Aunes(?:co)?/, "unes"],
        [/gundagunde(?:g)?|\Agg/, "gg"],
        [/\Aemml+/, "emml"],
        [/\Aemip/, "emip"],
        [/\Aies/, "ies"],
        [/\Aeap/, "eap"],
        [/\Acam(?:bridge)?(?:add)?/, "cam"],
        [/\Aprince(?:ton)?(?:gar(?:rett)?)?eth(?:iopic)?/, "princeeth"],
        [/\Adav(?:ies)?axum(?:churchof)?(?:zion)?/, "davaxum"],
        [/\Afait(?:lovitch)?(?:ms)?/, "fait"],
        [/\Abl(?:or)?/, "bl"]
      ].freeze
      SHELF_NUMBER = %r{\A[^0-9]*?(\d+(?:[./-]\d+)*)}

      # The comparable key of a siglum: an alias (else the siglum's leading
      # letters) + its shelf number with leading zeros dropped ("UNES 10.04"
      # == "UNES10.4", "IES00436" == "IES 436").
      def self.siglum_key(siglum)
        squeezed = ascii(siglum).gsub(%r{[^a-z0-9./-]}, "")
        hits = KEY_ALIASES.filter_map do |pattern, name|
          match = pattern.match(squeezed) and [match.begin(0), match.end(0), name]
        end
        _, finish, name = hits.min_by(&:first)
        number = squeezed[finish..][SHELF_NUMBER, 1] if name
        return name if name && !number # a codex cited without a shelf number ("DavAxumZion")

        unless name
          letters = squeezed[%r{\A[a-z./-]*}]
          name = letters.delete("./-")
          number = squeezed[letters.size..][SHELF_NUMBER, 1]
        end
        return squeezed.delete("./-") unless number

        "#{name}#{number.split(%r{[./-]}).map { |part| part.to_i.to_s }.join('.')}"
      end

      CENTURY = %r{\A([el]?)(\d{1,2})(?:st|nd|rd|th)?(?:\s*[-/–]?\s*([el]?)(\d{1,2})(?:st|nd|rd|th)?)?\z}
      YEARS = %r{\A(\d{4})(?:\s*[-/–]\s*(\d{1,4}))?\z}

      # A book page's date string as {not_before, not_after}, or nil. "e"
      # and "l" are the first and second half of the century.
      def self.date_bounds(raw)
        text = raw.to_s.strip.downcase
        if (years = YEARS.match(text))
          first = years[1].to_i
          last = years[2] ? (years[1][0, 4 - years[2].size] + years[2]).to_i : first
          return last >= first ? { "not_before" => first, "not_after" => last } : nil
        end
        century = CENTURY.match(text) or return nil
        low = century_bound(century[1], century[2].to_i, :low)
        last_half, last_century = century[4] ? [century[3], century[4]] : [century[1], century[2]]
        high = century_bound(last_half, last_century.to_i, :high)
        return nil unless low && high && low <= high

        { "not_before" => low, "not_after" => high }
      end

      def self.century_bound(half, century, side)
        return nil unless century.between?(1, 21)

        start = ((century - 1) * 100) + 1
        case [half, side]
        in ["l", :low] then start + 50
        in ["e", :high] then start + 49
        in [_, :low] then start
        in [_, :high] then century * 100
        end
      end

      # siglum key => raw date, read from a book page's manuscript list and
      # its "Best Representative" lines (the list wins).
      def self.book_page_dates(html)
        text = Nokogiri::HTML(html).text.gsub(/\s+/, " ")
        dates = {}
        sample = text[/Sample of Manuscripts:\s*(?:\d+\.\s*)?(.*?)(?:Number of Data Points|Earliest Attested|\z)/, 1]
        split_top_level(sample.to_s).each do |entry|
          name, raw = entry_date(entry)
          next unless name && raw

          dates[siglum_key(name)] ||= raw
        end
        text.scan(/Best Representative\s*[–-]\s*([^()–]+?)\s*\(([^()]+)\)/) do |name, raw|
          raw = raw.split(",").last.strip
          dates[siglum_key(name)] ||= raw if date_bounds(raw)
        end
        dates
      end

      # A sample list split at its top-level commas; an entry that is only a
      # parenthesized date ("Gunda Gunde 152 (C3-IV-3), (16th)") rejoins the
      # one before it.
      def self.split_top_level(list)
        entries = []
        depth = 0
        current = +""
        list.each_char do |char|
          depth += 1 if char == "("
          depth -= 1 if char == ")" && depth.positive?
          if char == "," && depth.zero?
            entries << current.strip
            current = +""
          else
            current << char
          end
        end
        entries << current.strip
        entries.reject(&:empty?).each_with_object([]) do |entry, joined|
          entry.start_with?("(") && joined.any? ? joined[-1] = "#{joined[-1]} #{entry}" : joined << entry
        end
      end

      # [name, raw date] of one sample entry: "EMML6686_17th",
      # "EMIP 0949 (Mekele Mikael 172, 20th)", "Gunda Gunde 152 (C3-IV-3) (16th)".
      def self.entry_date(entry)
        entry = entry.delete_prefix("(").strip
        if entry.include?("_") && !entry.include?("(")
          name, _, raw = entry.rpartition("_")
          return [name, raw]
        end
        name = entry[/\A[^(]+/].to_s.strip
        groups = entry.scan(/\(([^()]*)\)?/).flatten.compact
        raw = groups.reverse.lazy.map { |group| group.split(",").last.to_s.strip }.find { |cand| date_bounds(cand) }
        [name, raw]
      end

      def self.manifest
        MANIFEST
      end

      # -- discover ----------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).fetch(:refs).each(&block)
      end

      def discovery_skips(workdir)
        result = scan(workdir)
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                                          unrecognized: result.fetch(:unrecognized).size,
                                          notes: result.fetch(:skipped) + result.fetch(:unrecognized))
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      # -- parse -------------------------------------------------------------

      def parse(document_ref)
        lines = document_lines(document_ref.path)
        reading = Reading.new(lines, book_name: document_ref.metadata.fetch("book"),
                                     book_code: document_ref.metadata.fetch("book_code").downcase)
        meta = document_ref.metadata.merge(reading.metadata)
        meta["date"] ||= imprint_date(meta["front_matter"])
        title = "#{meta['book']} in #{meta['siglum']}#{" (#{meta['recension_label']})" if meta['recension_label']}"
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE,
                                      canonical_path: document_ref.path, title: title, metadata: meta)
        reading.passages.each do |passage|
          document << Nabu::Passage.new(
            urn: "#{document_ref.id}:#{passage[:tail]}", language: LANGUAGE,
            text: SourceRead.nfc(passage[:text], language: LANGUAGE, source: SLUG),
            sequence: document.size + 1, annotations: passage[:annotations]
          )
        end
        raise ParseError, "#{document_ref.path}: no passage carries Gǝʿǝz text" if document.empty?

        document
      end

      private

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end

      def scan(workdir)
        @scan ||= {}
        @scan[workdir] ||= build_scan(workdir)
      end

      def build_scan(workdir)
        skipped = []
        unrecognized = []
        candidates = []
        transcription_files(workdir).each do |path|
          relative = path.delete_prefix("#{workdir}/")
          if path.match?(LEGACY)
            skipped << "#{relative}: transcription in a legacy format (#{File.extname(path)}), not read"
            next
          end
          parts = self.class.name_parts(File.basename(path))
          if parts.nil? || parts.siglum.empty?
            unrecognized << "#{relative}: no known book or siglum in the file name"
            next
          end
          candidates << [path, relative, parts]
        end
        refs = []
        candidates.group_by { |_, _, parts| [parts.book.code, self.class.slug(parts.siglum)] }.each_value do |group|
          winner, *losers = group.sort_by { |path, _, parts| rank(path, parts) }
          losers.each { |_, relative, parts| skipped << skip_note(relative, parts, winner) }
          refs << ref_for(workdir, *winner)
        end
        { refs: refs.sort_by(&:id), skipped: skipped, unrecognized: unrecognized }
      end

      def transcription_files(workdir)
        Dir.glob(File.join(workdir, REPORTS, "**", "*")).select do |path|
          File.file?(path) && (path.match?(TRANSCRIPTION) || path.match?(LEGACY))
        end.sort
      end

      # Highest draft first, then the copy under its own book's directory.
      def rank(path, parts)
        [-parts.draft.to_f, path.include?("/#{parts.book.dir}/") ? 0 : 1, path]
      end

      def skip_note(relative, parts, winner)
        reason = parts.draft.to_f < winner[2].draft.to_f ? "superseded by a later draft" : "duplicate copy"
        "#{relative}: #{reason} of #{winner[1]}"
      end

      def ref_for(workdir, path, relative, parts)
        slug = self.class.slug(parts.siglum)
        metadata = {
          "book" => parts.book.name, "book_code" => parts.book.code.upcase, "siglum" => parts.siglum,
          "siglum_key" => self.class.siglum_key(parts.siglum), "recension_label" => parts.label,
          "draft" => parts.draft, "upstream_path" => relative, "status" => "draft"
        }.compact
        date = manuscript_date(workdir, parts)
        metadata["date"] = date if date
        Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{parts.book.code}:#{slug}",
                              path: File.expand_path(path), metadata: metadata)
      end

      def manuscript_date(workdir, parts)
        raw = book_dates(workdir, parts.book.dir)[self.class.siglum_key(parts.siglum)]
        basis = "THEOT book page (book_#{parts.book.dir}.html)"
        unless raw
          raw = parts.siglum[/\b(1[5-9]\d\d)\b/, 1] if parts.siglum.match?(/edition/i)
          basis = "the printed edition's year in the file name"
        end
        bounds = raw && self.class.date_bounds(raw) or return nil

        bounds.merge("raw" => raw, "basis" => basis)
      end

      # An undated printed edition's own imprint year from its front matter
      # (the New Ge'ez Bible: "The Bible Society of Ethiopia (2021), …") —
      # class edition: the print's date, not the text's.
      def imprint_date(front)
        Array(front).each do |line|
          match = IMPRINT.match(line) or next
          year = match[:year].to_i
          return { "not_before" => year, "not_after" => year, "class" => "edition", "raw" => match[:imprint],
                   "basis" => "the edition's front matter" }
        end
        nil
      end

      def book_dates(workdir, dir)
        @book_dates ||= {}
        @book_dates[[workdir, dir]] ||= begin
          page = Dir.glob(File.join(workdir, REPORTS, "*", dir, "book_#{dir}.html")).first
          page ? self.class.book_page_dates(SourceRead.utf8_file(page, label: SLUG)) : {}
        end
      end

      # The body's paragraphs as text lines (a line break or carriage return
      # inside a paragraph starts a new line; tabs become spaces).
      def document_lines(path)
        zip = SourceRead.zip_file(path)
        entry = zip.entries.find { |member| member.name == DOCUMENT_XML } or
          raise ParseError, "#{path}: not a Word document (no word/document.xml)"
        xml = Nokogiri::XML(SourceRead.utf8_member(zip, entry, label: path))
        names = xml.root&.namespace&.href == WORD_STRICT_NS.fetch("w") ? WORD_STRICT_NS : WORD_NS
        xml.xpath("//w:body//w:p", names).flat_map { |paragraph| paragraph_lines(paragraph, names) }
      rescue Nabu::ZipReader::Error => e
        raise ParseError, "#{path}: #{e.message}"
      end

      def paragraph_lines(paragraph, names)
        lines = [+""]
        paragraph.xpath(".//w:t|.//w:tab|.//w:br|.//w:cr", names).each do |node|
          case node.name
          when "t" then lines.last << node.text
          when "tab" then lines.last << " "
          else lines << +""
          end
        end
        lines.map { |line| line.gsub(/[[:space:]]+/, " ").strip }
      end

      # One file's lines read into passages + the front-matter metadata.
      class Reading
        attr_reader :passages, :metadata

        def initialize(lines, book_name:, book_code:)
          @book_name = Theot.ascii(book_name)
          @book_code = book_code
          @passages = []
          @dropped = 0
          first = lines.index { |line| verse_label(line) }
          if first
            @layout = "verse"
            front = lines[0...first]
            read_verses(lines[first..])
          elsif numbered?(lines)
            @layout = "numbered"
            first = lines.index { |line| ethiopic_dominant?(line) }
            front = lines[0...first]
            read_numbered(lines[first..])
          else
            @layout = "block"
            first = lines.index { |line| ethiopic_dominant?(line) } || lines.size
            front = lines[0...first]
            read_blocks(lines[first..], marks_from: front)
          end
          @metadata = front_metadata(front.reject(&:empty?))
        end

        private

        # A verse label, when the line opens with one: a colon-cited label,
        # or a flat one ("Bel 1") whose token opens the book's name; the rest
        # of the line must be empty or carry Gǝʿǝz text.
        def verse_label(line)
          match = VERSE_LABEL.match(line) or return nil
          token = match[:token].delete(".").downcase
          return nil unless match[:v] || @book_name.start_with?(token)

          rest = line[match.end(0)..].to_s
          return nil unless rest.strip.empty? || rest.match?(ETHIOPIC)

          match
        end

        def ethiopic_dominant?(line)
          line.scan(ETHIOPIC_LETTERS).size > line.scan(LATIN_LETTERS).size
        end

        def read_verses(lines)
          verses = []
          lines.each do |line|
            next if line.empty?

            if (match = verse_label(line))
              key = [match[:ch], match[:v], match[:sub]].compact.map(&:to_i)
              text = line[match.end(0)..].strip
              label = line[0...match.end(0)].strip
              if verses.last && verses.last[:key] == key
                verses.last[:parts] << text
                verses.last[:labels] << label
              else
                verses << { key: key, parts: [text], labels: [label], split: false }
              end
              verses.last[:split] ||= !match[:part].nil?
            elsif line.match?(ETHIOPIC) && verses.any?
              verses.last[:parts] << line
            else
              @dropped += 1
            end
          end
          seen = Hash.new(0)
          verses.each do |verse|
            text = verse[:parts].reject(&:empty?).join(" ")
            next if text.empty?

            tail = verse[:key].join(".")
            seen[tail] += 1
            tail = "#{tail}:b#{seen[tail]}" if seen[tail] > 1
            annotations = verse[:split] ? { "labels" => verse[:labels] } : {}
            @passages << { tail: tail, text: text, annotations: annotations }
          end
        end

        # A printed edition's own numbering: a bare chapter number on its own
        # line over its "ምዕራፍ" heading.
        def numbered?(lines)
          lines.each_cons(2).any? do |number, heading|
            number.match?(CHAPTER_NUMBER) && heading.start_with?(CHAPTER_HEADING)
          end
        end

        # The numbered layout (class note): chapter markers, numbered verse
        # lines and their unnumbered stich lines, a book's title line as its
        # first chapter's verse 0, a part marker ("Proverbs II") restarting
        # the count through the book's PART_CHAPTERS table, and a closing
        # "ተፈጸመ" colophon cited after the last verse.
        def read_numbered(lines)
          verses = []
          state = { part: 1, chapter: nil, title: nil }
          lines.each_with_index do |line, index|
            next if line.empty? || line.start_with?(CHAPTER_HEADING)

            if line.match?(CHAPTER_NUMBER) && lines[index + 1].to_s.start_with?(CHAPTER_HEADING)
              state[:chapter] = line.to_i
              verses << numbered_verse(state, 0, state.delete(:title)) if state[:title]
            elsif (part = PART_MARKER.match(line)) && !line.match?(ETHIOPIC)
              state[:part] = part[:roman].length
              state[:chapter] = nil
            elsif (verse = NUMBERED_VERSE.match(line)) && state[:chapter]
              verses << numbered_verse(state, verse[:v].to_i, verse[:text])
            elsif line.match?(ETHIOPIC) && line.start_with?(COLOPHON) && verses.any?
              last = verses.last
              verses << last.merge(key: last[:key] + [1], parts: [line], edition: nil)
            elsif line.match?(ETHIOPIC) && verses.any? && state[:chapter]
              verses.last[:parts] << line
            elsif line.match?(ETHIOPIC)
              state[:title] = line
            else
              @dropped += 1
            end
          end
          verses.each do |verse|
            annotations = verse[:edition] ? { "edition_citation" => verse[:edition] } : {}
            @passages << { tail: verse[:key].join("."), text: verse[:parts].join(" "), annotations: annotations }
          end
        end

        # One numbered verse keyed into the citation scheme: the first part's
        # numbers as printed, a later part's through PART_CHAPTERS (its own
        # citation kept as "edition_citation").
        def numbered_verse(state, verse, text)
          part, chapter = state.values_at(:part, :chapter)
          return { key: [chapter, verse], parts: [text], edition: nil } if part == 1

          mapping = PART_CHAPTERS.dig(@book_code, part, chapter) or
            raise ParseError, "no citation mapping for #{@book_code} part #{part} chapter #{chapter}"
          mapped, offset = mapping
          { key: [mapped, verse.zero? ? 0 : verse + offset], parts: [text],
            edition: verse.zero? ? nil : "#{'I' * part} #{chapter}:#{verse}" }
        end

        def read_blocks(lines, marks_from:)
          state = {}
          marks_from.each { |line| record_mark(state, line) }
          lines.each do |line|
            next if line.empty? || record_mark(state, line)

            unless line.match?(ETHIOPIC)
              @dropped += 1
              next
            end
            annotations = state.dup
            if (column = COLUMN_MARK.match(line))
              annotations["column"] = column[:column]
              line = line[column.end(0)..].strip
            end
            next if line.empty?

            @passages << { tail: "b#{@passages.size + 1}", text: line, annotations: annotations }
          end
        end

        # A folio or page marker line updates the running state and returns
        # the value it recorded; any other line returns nil.
        def record_mark(state, line)
          if (folio = FOLIO_MARK.match(line))
            state["folio"] = folio[:folio].delete(" ")
          elsif (page = PAGE_MARK.match(line))
            state["page"] = page[:page]
          end
        end

        def front_metadata(front)
          {
            "layout" => @layout,
            "front_matter" => front,
            "folios" => front.find { |line| line.match?(FOLIO_RANGE) },
            "image_links" => front.flat_map { |line| line.scan(URL) }.map { |url| url.sub(/[).,;]+\z/, "") },
            "dropped_lines" => @dropped
          }.reject { |_, value| value.nil? || value == [] }
        end
      end
      private_constant :Reading
    end
  end
end
