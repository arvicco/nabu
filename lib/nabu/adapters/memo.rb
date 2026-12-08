# frozen_string_literal: true

require "csv"
require "digest"
require "fileutils"
require "json"

require_relative "../fetch/zip_fetch"
require_relative "../fetch/hf_rows_fetch"
require_relative "../redirect_follow"
require_relative "source_read"

module Nabu
  module Adapters
    # memo: the MeMo corpus v1.1 ("Measuring Modernity: Literary and Social
    # Change in Scandinavia 1870–1900", University of Copenhagen; Jens
    # Bjerring-Hansen, Philip Diderichsen, Dorte Haltrup Hansen, June 2023)
    # — the original novels by Danish and Norwegian authors published in
    # Denmark 1870–1899, the Modern Breakthrough, as post-corrected OCR of
    # the Royal Danish Library's scans. Hugging Face dataset
    # MiMe-MeMo/Corpus-v1.1, pinned at revision
    # 7205897f1f3ee65e296072f3e96d49488e54e8ce (main; last modified
    # 2024-02-16).
    #
    # == Licence and citation (the dataset card, read 2026-12-08)
    #
    # The card's YAML: "license: cc-by-4.0", "language: - da". Its data
    # statement: "the project data (novels from 1870-1900) consist of
    # imaginative texts by non-living authors. The texts are
    # out-of-copyright." The card's citation fields ("Dataset Citation",
    # "DOI Data Statement") are left as "####"; the byline is "Jens
    # Bjerring-Hansen, Philip Diderichsen, Dorte Haltrup Hansen, June 2023",
    # the method reference Bjerring-Hansen et al., "Mending fractured
    # texts. A heuristic procedure for correcting OCR", DHNB 2022, 177–186
    # (ceur-ws.org/Vol-3232/paper14.pdf). → open, attribution in credit.
    #
    # == Homes
    #
    # Hugging Face is the only bulk home found (2026-12-08): the project's
    # GitHub organisation (github.com/mime-memo) holds research code and
    # annotation sets, no corpus; the CLARIN-DK repository search returns
    # no MeMo record; the Korp instance (alf.hum.ku.dk/korp/?mode=memo_all)
    # is search only. The resolve URLs at the pinned revision are public,
    # stable and need no account.
    #
    # == What the revision holds, and the 858-versus-558 reconciliation
    #
    # Root: README.md (the card), .gitattributes, the metadata catalogue
    # (MeMo-corpus-metadata-v1.1-2023-06-20.csv, the same as .xlsx, and a
    # .schema.csv describing its 35 columns), memo_all.vrt (2,499,648,885
    # bytes, LFS) and two directories of 858 .txt files each: texts/
    # (331,119,362 bytes) and normalized/ (330,668,705 bytes).
    #
    # The card's file table says texts/ holds "the now 558 novels"; its own
    # data statement says "It includes 858 volumes". The tree has 858 files
    # in each directory and 858 is the count the catalogue confirms: every
    # texts/ file is named by exactly one catalogue row (filename with .pdf
    # for .txt), so 558 is a slip for 858. 858 VOLUMES make 836 novels: 22
    # novels come in two files (Drachmann's Forskrevet _1/_2, Thorson's De
    # to Venner 1873 + 1875 …); two more files (Winther's Den Fredløses Søn
    # _2, Karstens' Frederik den Syvendes Ungdom _2) are one volume of a
    # novel whose other volume the release does not carry. The catalogue has 915
    # rows: 22 name no file (never received), 35 name a file the release
    # does not ship (discarded, quarantined or unreadable), 858 = texts/.
    # (The project site's "895 novels" counts the bibliography.)
    #
    # == The grains (every one the release serves)
    #
    # - texts/<stem>.txt — TAKEN: one document per file. The OCR-corrected
    #   text in the print's own orthography (Aa, capitalized nouns, the
    #   1892 reform's before and after as printed).
    # - normalized/<stem>.txt — skipped BY RULE: the same 858 volumes
    #   normalized to modern spelling (nouns lower-cased, aa → å, the 1948
    #   norm) — an editorial derivative of texts/, never the printed text.
    #   Counted from the pinned listing; never fetched.
    # - memo_all.vrt — skipped BY RULE: the corpus as one CWB vertical file,
    #   the same volumes tokenized and annotated (normalized form, lemma,
    #   part of speech, sentence and paragraph segmentation, page and line
    #   counters). Counted from the listing; never fetched (2.5 GB).
    # - the catalogue CSV (+ its schema) — fetched: the document metadata.
    #   The .xlsx duplicate and .gitattributes are not text and not walked.
    #
    # == Document grain: the volume, not the novel
    #
    # Every upstream unit is per volume: the file, the catalogue row, the
    # library's file id, the page count, the year (eight of the 22 two-volume
    # novels printed their volumes in different years) and the VRT's page
    # numbers, which restart in each volume. Joining volumes would merge two
    # citations and two dates by a heuristic key. So document = volume
    # (urn:nabu:memo:<file stem>, e.g. urn:nabu:memo:1890_Drachmann_Forskrevet_1)
    # and the novel rides as metadata: "volume" (the catalogue's volume
    # column, else the file stem's _N), "novel" (the stem without year and
    # _N — the grouping key) and "novel_volumes" (every held volume's urn,
    # when there is more than one).
    #
    # == Passage grain: the printed page
    #
    # The card: "a newline at line breaks in the book, and two newlines at
    # page breaks". Some breaks carry more blank lines (an empty first line
    # on the next page; 5,862 runs of three, 1,189 of four, a few longer).
    # Read against the VRT's own "Page no." column for all 858 volumes
    # (streamed 2026-12-08): a run of blank lines is ONE break; the page
    # number is the segment's ordinal, counting a file's empty opening
    # segment (1877_Bjoernson_Magnhild opens with six newlines: the VRT's
    # page 1 is empty, the half-title page 2) and the pages holding only
    # U+FEFF, but not the empty tail after the last break. With that rule
    # every page we mint carries the VRT's number: the first token agrees on
    # 268,172 of the 269,728 pages, the rest differ only by the VRT's
    # escaping (< → ﹤) or a page opening with an indented line; the highest
    # number matches in 843 volumes, the other 15 (the reprocessed set) end
    # in BOM-only pages that mint nothing. So passage = page,
    # urn:nabu:memo:<stem>:<n>, n = the VRT's page number; blank pages keep
    # their number and mint nothing. Within a page the lines keep their breaks
    # (hyphenation as printed); upstream's trailing space on every line and
    # the edge blank lines are dropped. The longest page in the corpus is
    # 3,870 characters, so no page is split.
    #
    # The 15 files of the v1.1 reprocessing (Malling, Pontoppidan × 4,
    # Lie, Bang, Wied …) open EVERY page with U+FEFF, and some pages hold
    # only that mark. U+FEFF is deleted at parse (a byte-order mark the
    # export repeated, not text — the bytes' meaning, not a correction),
    # after which such a page is blank: it keeps its number, mints nothing.
    #
    # == OCR, corrected upstream (declared)
    #
    # The card: Antikva texts corrected with hand-made substitution patterns
    # checked against the STO word base, Fraktur texts by a combined
    # procedure (word error rate 10.46 % → 2.84 %), "OCR errors (or wrong
    # corrections) in 2-3% of tokens" remain. The texts are TOKENIZED as
    # delivered ("Rejsen . ", "sagde Engelen , »") — upstream's export
    # spaced the punctuation, and canonical keeps it. text_nature
    # corrected-ocr; the catalogue's typeface (gothic = Fraktur, roman =
    # Antikva) rides as metadata.
    #
    # == Axes (aggressive mining)
    #
    # - date — the catalogue's year, the year of publication of a first
    #   edition (the corpus admits original novels only, no reprints), a
    #   one-year envelope with no class — the eltec-srp first-edition shape.
    # - place — none: no column names a place of publication (the corpus
    #   frame is "published in Denmark"); the publisher rides raw. Unplaced.
    # - kind — the corpus IS a corpus of novels (the card: "The corpus
    #   consists of novels"); config/kind_map.yml declares source_kind
    #   literary/narrative/novel.
    # - language — da for every volume. The card: the language is "late
    #   nineteenth century Danish (BCP-47: da)", and of the ~16 % by
    #   Norwegian authors "until 1907, written Norwegian was practically
    #   identical to written Danish". The author's nationality rides as
    #   metadata and a facet; it does not change the code (declared coarse:
    #   the registry holds no Dano-Norwegian node).
    # - author — first name + surname, else the pseudonym unless it is
    #   "anonym"; the pseudonym, gender (m/f), nationality (dk/no) ride raw;
    #   facets author, author_gender, author_nationality, typeface.
    # - everything else the catalogue says of the volume rides stripped:
    #   title, subtitle, pages, illustrations, publisher, price, historical
    #   (the project's tentative historical-novel flag), period and its
    #   notes, notes, the library's file id, the novel's first and last PDF
    #   page, and the quarantine/discard flags the release still ships with
    #   (six quarantined volumes and one marked discard ARE in texts/; they
    #   load as released, their flags visible). The catalogue's delivery
    #   bookkeeping (file received, file status, format, rescan pages,
    #   serial number) is not carried.
    #
    # == Whole-corpus dry parse (the pinned revision, 2026-12-08)
    #
    # Every texts/ file verified against its listed blob sha; discover
    # yields 858 refs, parse gives 858 documents / 269,728 passages, 0
    # errors; skipped by rule 859 (858 normalized/ + memo_all.vrt), 0
    # unrecognized — 858 + 859 = the 1,717 text-bearing files the revision
    # lists. 836 novels (44 volumes carry novel_volumes); 847 volumes name
    # an author; nationality dk 691 / no 127 / blank 40; every volume dated.
    #
    # == fetch
    #
    # The dataset API (main's sha — a drift note when main moved past the
    # pin), the three tree listings at the pin (root, texts/, normalized/),
    # then the card (as dataset-card.md), the catalogue and its schema, and
    # every texts/ file: each body verified against the listing's git blob
    # sha1 before it lands (tmp + rename), a held file whose blob sha
    # already matches is not re-fetched. The listing (hf-tree.json) lands
    # last. Nothing is ever deleted.
    class Memo < Nabu::Adapter
      SLUG = "memo"
      URN_PREFIX = "urn:nabu:memo:"
      REPO = "MiMe-MeMo/Corpus-v1.1"
      REVISION = "7205897f1f3ee65e296072f3e96d49488e54e8ce"
      DATASET_URL = "https://huggingface.co/datasets/#{REPO}".freeze
      API_URL = "https://huggingface.co/api/datasets/#{REPO}".freeze
      TREE_URL = "#{API_URL}/tree/#{REVISION}".freeze
      RESOLVE_URL = "#{DATASET_URL}/resolve/#{REVISION}/%s".freeze
      LANGUAGE = "da"

      TREE_FILE = "hf-tree.json"
      CARD_FILE = "README.md"
      CARD_TARGET = "dataset-card.md"
      METADATA_FILE = "MeMo-corpus-metadata-v1.1-2023-06-20.csv"
      SCHEMA_FILE = "MeMo-corpus-metadata-v1.1-2023-06-20.schema.csv"
      TEXTS_DIR = "texts"
      LISTED_DIRS = %w[texts normalized].freeze
      VOLUME_FILE = %r{\Atexts/([^/]+)\.txt\z}
      PAGE_BREAK = /\n{2,}/
      BOM = 0xFEFF.chr(Encoding::UTF_8)
      ANONYMOUS = "anonym"

      # const: crawl politeness pause between file GETs, not a corpus claim
      DELAY = 0.2

      # The rejected grains: [rule, how a listed path matches, the note].
      SKIP_RULES = [
        [:normalized, %r{\Anormalized/[^/]+\.txt\z},
         "file(s) in normalized/: skipped by rule — the orthographically normalized twin of a texts/ volume " \
         "(modern spelling, nouns lower-cased, aa → å): an editorial derivative, not the printed text"],
        [:vrt, /\Amemo_all\.vrt\z/,
         "file(s) memo_all.vrt: skipped by rule — the corpus as one CWB vertical file (tokenized and annotated " \
         "copies of the same texts/ volumes, never fetched)"]
      ].freeze

      GENDERS = { "f" => "female", "m" => "male" }.freeze
      NATIONALITIES = { "dk" => "Danish", "no" => "Norwegian" }.freeze

      # Catalogue column → metadata key, carried stripped (blank mints nothing).
      CARRIED = {
        "file_id" => "file_id", "firstname" => "author_firstname", "surname" => "author_surname",
        "pseudonym" => "pseudonym", "gender" => "author_gender", "nationality" => "author_nationality",
        "title" => "title", "subtitle" => "subtitle", "illustrations" => "illustrations",
        "typeface" => "typeface", "publisher" => "publisher", "price" => "price", "historical" => "historical",
        "period" => "period", "period_notes" => "period_notes", "notes" => "notes",
        "quarantine" => "quarantine", "discard" => "discard"
      }.freeze
      INTEGERS = { "year" => "year", "pages" => "pages", "novel_start" => "novel_start",
                   "novel_end" => "novel_end" }.freeze

      OCR_NOTE = "OCR of the Royal Danish Library's scans, post-corrected by the MeMo project (Antikva: " \
                 "substitution patterns checked against the STO word base; Fraktur: spelling correction, " \
                 "patterns and a second Tesseract layer) — 2–3 % of tokens still err (the card); the text " \
                 "is tokenized as delivered (punctuation spaced)."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "MeMo corpus v1.1 — Danish and Norwegian novels 1870–1899 (Measuring Modernity)",
        license: "cc-by-4.0 (the Hugging Face dataset card's license field, revision #{REVISION[0, 8]}); the " \
                 "card's data statement: \"imaginative texts by non-living authors. The texts are " \
                 "out-of-copyright\". The text is post-corrected OCR",
        license_class: "open",
        upstream_url: DATASET_URL,
        parser_family: "memo-txt",
        credit: "MeMo — Measuring Modernity, University of Copenhagen: Jens Bjerring-Hansen, Philip " \
                "Diderichsen, Dorte Haltrup Hansen, MeMo corpus v1.1 (2023), huggingface.co/datasets/#{REPO}; " \
                "scans and OCR from the Royal Danish Library"
      )

      Census = Data.define(:refs, :skips, :unrecognized)

      def self.manifest = MANIFEST

      # Each parse reads only its own volume; the catalogue row rides the ref.
      def self.parallel_parse? = true

      def self.materialized_paths = [TREE_FILE, CARD_TARGET, METADATA_FILE, SCHEMA_FILE, TEXTS_DIR]

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "MeMo dataset API", zip_url: API_URL, metadata_url: nil, state_subdir: "", liveness_only: true
        )]
      end

      def initialize(delay: DELAY, http: Nabu::ZipFetch.default_http)
        super()
        @delay = delay
        @http = http
      end

      # -- discover ------------------------------------------------------------

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        notes = SKIP_RULES.filter_map do |rule, _, note|
          count = result.skips[rule]
          "#{count} #{note}" if count.positive?
        end
        DiscoverySkips.new(skipped_by_rule: result.skips.values.sum, unrecognized: result.unrecognized.size,
                           notes: notes + result.unrecognized)
      end

      # -- parse ---------------------------------------------------------------

      def parse(document_ref)
        text = SourceRead.utf8_file(document_ref.path, label: SLUG)
        document = Nabu::Document.new(urn: document_ref.id, language: LANGUAGE,
                                      title: document_ref.metadata["display_title"],
                                      canonical_path: document_ref.path,
                                      metadata: document_ref.metadata.except("display_title"))
        self.class.pages(text).each do |number, page|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{number}", language: LANGUAGE,
                                        text: SourceRead.nfc(page, language: LANGUAGE, source: SLUG),
                                        sequence: document.size)
        end
        raise ParseError, "#{document_ref.path}: no page carries text" if document.empty?

        document
      end

      # [page number, text] for every page with text (class note): a run
      # of blank lines is one break; the page number is the segment's
      # ordinal — a file opening with blank lines has an empty page 1, a
      # page holding only U+FEFF keeps its number but mints nothing, the
      # empty tail after the last break is not a page. Each page's lines
      # keep their breaks; U+FEFF, trailing spaces and edge blank lines go.
      def self.pages(text)
        text.split(PAGE_BREAK).each_with_index.filter_map do |segment, i|
          lines = segment.delete(BOM).split("\n").map(&:rstrip)
          lines = lines.drop_while(&:empty?).reverse.drop_while(&:empty?).reverse
          lines.empty? ? nil : [i + 1, lines.join("\n")]
        end
      end

      # The volume's author as a reader names it: first name + surname, else
      # the pseudonym unless it only says the book was anonymous.
      def self.author(row)
        name = [row["firstname"], row["surname"]].map { |part| part.to_s.strip }.reject(&:empty?).join(" ")
        return name unless name.empty?

        pseudonym = row["pseudonym"].to_s.strip
        pseudonym.empty? || pseudonym == ANONYMOUS ? nil : pseudonym
      end

      # The novel a volume belongs to: the stem without its year and _N
      # (1873_Thorson_DeToVenner_1 and 1875_Thorson_DeToVenner_2 → Thorson_DeToVenner).
      def self.novel_key(stem) = stem.sub(/\A\d{4}_/, "").sub(/_\d+\z/, "")

      # -- fetch ---------------------------------------------------------------

      def fetch(workdir, progress: nil, force: false) # rubocop:disable Lint/UnusedMethodArgument
        FileUtils.mkdir_p(workdir)
        drift = revision_drift
        files = listing
        root_files = { CARD_FILE => CARD_TARGET, METADATA_FILE => METADATA_FILE, SCHEMA_FILE => SCHEMA_FILE }
        fetched = 0
        root_files.each { |path, target| fetched += 1 if land!(workdir, files.fetch(path), target) }
        volumes = files.values.select { |entry| VOLUME_FILE.match?(entry["path"]) }
        raise FetchError, "#{SLUG}: the pinned listing names no texts/ volume" if volumes.empty?

        volumes.each_with_index do |entry, i|
          fetched += 1 if land!(workdir, entry, entry["path"])
          progress&.call("#{SLUG}: #{i + 1}/#{volumes.size} volumes\n") if ((i + 1) % 100).zero?
        end
        atomic_write(File.join(workdir, TREE_FILE), "#{JSON.pretty_generate(
          'repo' => REPO, 'revision' => REVISION, 'files' => files.values.sort_by { |e| e['path'] }
        )}\n")
        notes = ["#{volumes.size} volumes at #{REVISION[0, 8]}, #{fetched} file(s) fetched", drift].compact
        Nabu::FetchReport.new(sha: REVISION, fetched_at: Time.now, notes: notes.join("; "))
      end

      private

      # -- the census ----------------------------------------------------------

      def census(workdir)
        tree_path = File.join(workdir, TREE_FILE)
        unless File.file?(tree_path)
          return Census.new(refs: [], skips: Hash.new(0),
                            unrecognized: ["#{TREE_FILE} absent — fetch materializes the pinned listing"])
        end

        listed = JSON.parse(SourceRead.utf8_file(tree_path, label: "#{SLUG} #{TREE_FILE}"))
                     .fetch("files").map { |entry| entry.fetch("path") }
        rows = catalogue(workdir)
        refs = []
        unrecognized = []
        listed.each do |path|
          stem = VOLUME_FILE.match(path)&.[](1) or next
          file = File.join(workdir, path)
          if !File.file?(file)
            unrecognized << "#{path}: listed at the pinned revision but not on disk (an interrupted fetch)"
          elsif (row = rows[stem]).nil?
            unrecognized << "#{path}: no row in #{METADATA_FILE} names it"
          else
            refs << [stem, file, row]
          end
        end
        unrecognized.concat(strays(workdir, listed))
        Census.new(refs: build_refs(refs), skips: skip_tally(workdir, listed), unrecognized: unrecognized)
      end

      # Rejected grains: the listed paths a rule names, plus any such file
      # on disk the listing does not (a pinned specimen), once each.
      def skip_tally(workdir, listed)
        on_disk = Dir.glob("normalized/*.txt", base: workdir) + Dir.glob("memo_all.vrt", base: workdir)
        (listed | on_disk).each_with_object(Hash.new(0)) do |path, tally|
          rule = SKIP_RULES.find { |_, pattern, _| pattern.match?(path) }
          tally[rule.first] += 1 if rule
        end
      end

      def strays(workdir, listed)
        dir = File.join(workdir, TEXTS_DIR)
        return [] unless File.directory?(dir)

        listed_set = listed.to_set
        Dir.children(dir).sort.filter_map do |name|
          rel = "#{TEXTS_DIR}/#{name}"
          "#{rel}: not in the pinned listing" unless listed_set.include?(rel) || name.start_with?(".")
        end
      end

      # filename stem → the catalogue row (cells stripped; blank → nil).
      def catalogue(workdir)
        path = File.join(workdir, METADATA_FILE)
        return {} unless File.file?(path)

        table = CSV.parse(SourceRead.utf8_file(path, label: "#{SLUG} catalogue"), headers: true)
        table.each_with_object({}) do |raw, rows|
          row = raw.to_h.transform_values { |value| value.to_s.strip.then { |v| v.empty? ? nil : v } }
          stem = row["filename"]&.sub(/\.(?:pdf|txt)\z/i, "")
          rows[stem] ||= row if stem
        end
      end

      def build_refs(entries)
        novels = entries.group_by { |stem, _, _| self.class.novel_key(stem) }
        entries.map do |stem, file, row|
          siblings = novels.fetch(self.class.novel_key(stem)).map { |s, _, _| "#{URN_PREFIX}#{s}" }.sort
          Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{stem}", path: File.expand_path(file),
                                metadata: volume_metadata(stem, row, siblings))
        end
      end

      def volume_metadata(stem, row, siblings)
        meta = CARRIED.each_with_object({}) { |(column, key), out| out[key] = row[column] }
        INTEGERS.each { |column, key| meta[key] = integer(row[column]) }
        volume = integer(row["volume"]) || integer(stem[/_(\d+)\z/, 1])
        year = meta["year"]
        meta.merge!(
          "memo_file" => stem, "author" => self.class.author(row), "volume" => volume,
          "novel" => self.class.novel_key(stem), "novel_volumes" => (siblings if siblings.size > 1),
          "date" => year && { "not_before" => year, "not_after" => year, "raw" => row["year"] },
          "text_nature" => "corrected-ocr", "ocr_note" => OCR_NOTE,
          "source_url" => format(RESOLVE_URL, "#{TEXTS_DIR}/#{stem}.txt"),
          "display_title" => display_title(row["title"] || stem, volume),
          "facets" => facets(meta, self.class.author(row))
        )
        meta.compact
      end

      def display_title(title, volume) = volume ? "#{title}, vol. #{volume}" : title

      def facets(meta, author)
        facets = {}
        facets["author"] = { "values" => [author] } if author
        if (gender = GENDERS[meta["author_gender"]])
          facets["author_gender"] = { "value" => gender, "raw" => meta["author_gender"] }
        end
        if (nationality = NATIONALITIES[meta["author_nationality"]])
          facets["author_nationality"] = { "value" => nationality, "raw" => meta["author_nationality"] }
        end
        facets["typeface"] = { "value" => meta["typeface"] } if meta["typeface"]
        facets.empty? ? nil : facets
      end

      def integer(value) = value.to_s.match?(/\A\d+\z/) ? Integer(value, 10) : nil

      # -- fetch internals -----------------------------------------------------

      def revision_drift
        main = JSON.parse(get(API_URL).first)["sha"]
        return nil if main.nil? || main == REVISION

        "upstream main is now #{main}; this source stays pinned to #{REVISION} (re-census before re-pinning)"
      rescue JSON::ParserError
        nil
      end

      # path → {"path","oid","size"(,"lfs_sha256")} over the root, texts/
      # and normalized/ listings at the pin (directories dropped).
      def listing
        [TREE_URL, *LISTED_DIRS.map { |dir| "#{TREE_URL}/#{dir}" }].each_with_object({}) do |url, files|
          tree_pages(url).each do |entry|
            next unless entry["type"] == "file"

            files[entry["path"]] = { "path" => entry["path"], "oid" => entry["oid"],
                                     "size" => entry.dig("lfs", "size") || entry["size"],
                                     "lfs_sha256" => entry.dig("lfs", "oid") }.compact
          end
        end
      end

      def tree_pages(url)
        entries = []
        while url
          body, headers = get(url)
          entries.concat(JSON.parse(body))
          url = headers["link"].to_s[/<([^>]+)>;\s*rel="next"/, 1]
        end
        entries
      rescue JSON::ParserError => e
        raise FetchError, "#{SLUG}: a tree listing is not JSON (#{e.message})"
      end

      # GET +entry+ into +target+ unless the held file's blob sha already
      # matches; verify the body's blob sha before it lands. The landed
      # path, nil when the held file already matched.
      def land!(workdir, entry, target)
        path = File.join(workdir, target)
        return nil if File.file?(path) && blob_sha(SourceRead.binary_file(path, &:read)) == entry["oid"]

        sleep(@delay) if @delay.positive?
        body, = get(format(RESOLVE_URL, entry["path"]))
        bytes = body.b
        unless blob_sha(bytes) == entry["oid"]
          raise FetchError, "#{SLUG}: #{entry['path']} misses its git blob sha (listing #{entry['oid']}, got " \
                            "#{blob_sha(bytes)}) — corruption, or the resolve URL served another object"
        end

        atomic_write(path, bytes)
        path
      end

      def blob_sha(bytes) = Digest::SHA1.hexdigest("blob #{bytes.bytesize}\0#{bytes}")

      def atomic_write(path, bytes)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite("#{path}.tmp", bytes)
        File.rename("#{path}.tmp", path)
      end

      def get(url)
        response, = Nabu::RedirectFollow.get(url, http: @http, error: FetchError,
                                                  headers: { "User-Agent" => Nabu::HfRowsFetch::USER_AGENT })
        [response.body.to_s.dup.force_encoding(Encoding::UTF_8), response.headers]
      end
    end
  end
end
