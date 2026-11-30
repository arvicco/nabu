# frozen_string_literal: true

require_relative "source_read"
require_relative "../xlsx"
require_relative "../fetch/file_fetch"

module Nabu
  module Adapters
    # DRAT — the Database of Ritual and Alchemical Texts (Olivier Dufault;
    # Zenodo record 5967736, version 1 of 3 February 2022). Upstream's own
    # description: "Includes ritual and alchemical recipes as well as
    # 'fixed ritual' also known as 'applied texts' (e.g. amulets) that were
    # written on various supports between 2000 BCE and 1100 CE. Version 1
    # contains 440 ritual and alchemical texts from Egypt dating from the
    # Middle Kingdom to the last years of the Fatimid dynasty." A METADATA
    # database — no text bodies: per recipe its edition number and title
    # (or single intended outcome), estimated date, century weights,
    # support, alleged provenance, archive, language, type of text, hand
    # proficiency, notes, the authority it names, and its purpose
    # categories. Sources: PGM/GMP (Greek and Demotic magical papyri),
    # Borghouts' Ancient Egyptian Magical Texts, Meyer and Smith's Ancient
    # Christian Magic (Coptic), Supplementum Magicum, Halleux's Leiden and
    # Stockholm alchemical papyri, the Kellis papyri, P.BM 10808.
    #
    # == Upstream's delivery grains (census of the record, 2026-11-30)
    #
    # The record serves ONE file, DRAT.xlsx (916,480 bytes). Inside it:
    # - sheet "DRAT" — 1,364 rows: two header rows (the column groups,
    #   then the column names) and 1,362 RECIPE rows. TAKEN.
    # - sheet "Info" — the summary, the source editions, the discarded
    #   recipes and the abbreviations: documentation, SKIPPED BY RULE
    #   (counted in discovery_skips), never a record.
    # - an embedded image (xl/media/image1.jpeg) — never read.
    #
    # == The documents: one per edition item, metadata only
    #
    #   urn:nabu:drat:<slug of the item number>   e.g. urn:nabu:drat:001-pgm-i
    #
    # A recipe row names its manuscript/edition item ("001 PGM I",
    # "Borghouts 015", "Meyer and Smith 133", "P.Leid. I 397"); the rows of
    # one item are contiguous. Document = item (501), its recipes the
    # "recipes" list in metadata (number, title, purpose categories,
    # authority, uniqueness notes) — the kyprianos catalogue-manuscript
    # shape: "text_layer" => "none", zero passages. The "Distinct
    # Manuscripts" column is upstream's own physical-manuscript count —
    # 440 marks on 439 items (Meyer and Smith 112 marked on two of its
    # rows): the advertised 440. The other 62 items are not marked — 61
    # Borghouts spells that upstream counts with a neighbouring item
    # ("Borghouts 15-21 part of a single ms") and P.Kell.G. I.85b (with
    # 85a). Each mark rides verbatim as "distinct_manuscript"; the
    # document stays the item (the marks and the notes disagree in places —
    # Borghouts 26-27 and 28-29 are two manuscripts by the notes, both
    # under 025's mark — so no merge is guessed).
    #
    # == Mined axes
    #
    # - Date: upstream's century weights (columns -4 … 12, a weight in
    #   each century the estimated date covers) → the signed-year envelope
    #   first century start … last century end (century c > 0: 100c−99 …
    #   100c; c < 0: 100c … 100c+99), union over the item's rows; the
    #   "Dating" prose (the editors' datings) and the "Date point" ride raw.
    #   DECLARED coarse: items without weights (the 146 Pharaonic Borghouts
    #   spells, "n/a") mint no envelope — "Pharaonic" and the "Period"
    #   label ride raw, never banded.
    # - Place: "Alleged provenance" verbatim (Thebes, Hermonthis,
    #   Oxyrhynchos, "Akhmim?" …; upstream's "alleged" and "?" kept) as
    #   the place; the archive hypothesis ("Theban Archive" …) beside it.
    #   No Trismegistos, LDAB or Pleiades ids exist in the file.
    # - Language: the first-listed language (Greek grc, Coptic and
    #   Proto-Coptic cop, Demotic egy-Egyd, Hieratic egy, Latin lat, Arabic
    #   ara); the full label verbatim ("Demotic and Greek").
    # - Kind: the recipes' purpose categories (the 16 "Category of recipe"
    #   columns, x-flagged), unioned per item as the "genre" facet, folded
    #   in config/kind_map.yml. Support → "material", type of text
    #   (formulary / fixed ritual) → "text_type" facets.
    #
    # == Reconciliation (whole-file dry parse of the pinned download, 2026-11-30)
    #
    # 1,362 recipe rows → 501 item documents (0 passages), 0 errors; 440
    # "Distinct Manuscripts" marks on 439 items = upstream's 440 texts; 294
    # items dated by their century weights, 83 placed; the Info sheet
    # skipped by rule; 0 unrecognized.
    #
    # == Licence
    #
    # The Zenodo record: license "cc-by-4.0" (Creative Commons Attribution
    # 4.0 International) → attribution; credit Olivier Dufault, DRAT
    # version 1, doi:10.5281/zenodo.5967736. The workbook states no other
    # terms.
    #
    # == fetch
    #
    # One FileFetch of the record's file, sha256-pinned and verified
    # BEFORE the tree mutates (the jsesh-signs choreography; Zenodo
    # publishes md5 6ba48878c5a01e1a3ae84fe979abb23e, matched at pin time).
    # A new version would be a new Zenodo record → a re-pin, an owner
    # decision → sync_policy manual.
    class Drat < Nabu::Adapter
      SLUG = "drat"
      RECORD_URL = "https://zenodo.org/records/5967736"
      FILENAME = "DRAT.xlsx"
      FILE_URL = "https://zenodo.org/api/records/5967736/files/DRAT.xlsx/content"
      FILE_SHA256 = "5b1eaacf67d4f48f1d7d8452a2c9ba7ddcf30e180759a23a0dde75702a8efb04"
      URN_PREFIX = "urn:nabu:drat:"
      SHEET = "DRAT"
      INFO_SHEET = "Info"
      HEADER_ROW = 1 # row 0 is the column-group banner

      # The columns the parse reads, by upstream's own names — a renamed or
      # dropped column is schema drift, a ParseError (loud).
      COLUMNS = {
        source: "Source", item: "Manuscript/Edition No.", distinct: "Distinct Manuscripts",
        recipe: "Manuscript.Recipe", title: "Manuscript.Recipe.Title or Single Intended Outcome",
        dating: "Dating", date_point: "Date point", period: "Period", hands: "Similar or identical hands",
        support: "Support", provenance: "Alleged provenance", archive: "Mss. allegedly part of an archive",
        language: "Language", text_type: "Type of text", notes_context: "Notes on context",
        notes_content: "Notes on content", other_notes: "Other notes", authority: "Name of Authority",
        unique: "is unique", rare: "is rare", banquet: "is related to banquets (lines)"
      }.freeze
      HAND_COLUMNS = ["Slow Writer", "Inexperienced Writer", "Informal or Documentary Hand", "Expert Hand"].freeze
      CENTURIES = %w[-4 -3 -2 -1 1 2 3 4 5 6 7 8 9 10 11 12].freeze
      FIRST_CATEGORY = "Unclear" # the "Category of recipe" group runs from here to the last column

      LANGUAGES = {
        "Greek" => "grc", "Coptic" => "cop", "Proto-Coptic" => "cop", "Demotic" => "egy-Egyd",
        "Hieratic" => "egy", "Latin" => "lat", "Arabic" => "ara"
      }.freeze
      NO_VALUE = ["n/a", ""].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "DRAT — the Database of Ritual and Alchemical Texts (Egypt, 2000 BCE–1100 CE; version 1)",
        license: "CC BY 4.0 — the Zenodo record (#{RECORD_URL}): license cc-by-4.0 (Creative Commons " \
                 "Attribution 4.0 International); the workbook states no other terms",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "drat-xlsx",
        credit: "Olivier Dufault, Database of Ritual and Alchemical Texts (DRAT), version 1 (3 February 2022), " \
                "doi:10.5281/zenodo.5967736, CC BY 4.0"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: FILENAME, zip_url: FILE_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE
        )]
      end

      # +file_sha256+ exists for the WebMock'd fetch tests — real syncs keep
      # the frozen pin.
      def initialize(file_sha256: FILE_SHA256)
        super()
        @file_sha256 = file_sha256
        @items = {}
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = workbook(workdir) or return
        items(path).each_key do |urn|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: urn, path: path,
                                           metadata: { "item" => items(path).fetch(urn).fetch(:item) }))
        end
      end

      def discovery_skips(workdir)
        notes = []
        skipped = 0
        if workbook(workdir)
          skipped += 1
          notes << "#{FILENAME}!#{INFO_SHEET}: skipped by rule — the workbook's documentation sheet " \
                   "(summary, sources, discarded recipes, abbreviations), not a record"
        end
        unknown = strays(workdir)
        notes.concat(unknown.map { |rel| "#{rel}: not the DRAT workbook — unrecognized, review" })
        DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: unknown.size, notes: notes)
      end

      def parse(document_ref)
        item = items(document_ref.path)[document_ref.id] or
          raise ParseError, "#{document_ref.path}: item #{document_ref.metadata['item']} not found"

        rows = item.fetch(:rows)
        Nabu::Document.new(urn: document_ref.id, language: language_of(rows), title: nfc(item.fetch(:item)),
                           canonical_path: document_ref.path, metadata: item_metadata(item, rows))
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = FileFetch.new(url: FILE_URL, dir: workdir, filename: FILENAME,
                              attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: attic_notes(fetch.atticked))
      rescue FileFetch::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- the workbook ----------------------------------------------------------

      def workbook(workdir)
        path = File.expand_path(File.join(workdir, FILENAME))
        File.file?(path) ? path : nil
      end

      def strays(workdir)
        return [] unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.select do |rel|
          next false unless File.file?(File.join(workdir, rel))
          next false if rel == FILENAME || File.basename(rel) == Nabu::FileFetch::STATE_FILE

          !rel.start_with?("#{ATTIC_DIRNAME}/")
        end
      end

      # { urn => { item:, rows: [{ column name => value }] } } in sheet order,
      # cached per path.
      def items(path)
        @items[path] ||= read_items(path)
      end

      def read_items(path)
        rows = Nabu::Xlsx.rows(path, sheet: SHEET)
        header = rows.fetch(HEADER_ROW) { raise ParseError, "#{path}: the #{SHEET} sheet has no header row" }
        names = header.map { |name| name.to_s.strip }
        check_columns!(path, names)
        records = rows.drop(HEADER_ROW + 1).map { |row| names.each_with_index.to_h { |name, i| [name, row[i]] } }
        group(path, records.reject { |record| record.values.all? { |value| value.to_s.strip.empty? } }, names)
      rescue Nabu::Xlsx::Error => e
        raise ParseError, "#{path}: #{e.message}"
      end

      def check_columns!(path, names)
        missing = (COLUMNS.values + HAND_COLUMNS + CENTURIES + [FIRST_CATEGORY]) - names
        return if missing.empty?

        raise ParseError, "#{path}: missing column(s) #{missing.join(', ')} — the workbook's schema drifted"
      end

      # Contiguous runs of one item number; an item reappearing after
      # another is a structural surprise (loud).
      def group(path, records, names)
        @categories = names[names.index(FIRST_CATEGORY)..].reject(&:empty?)
        out = {}
        records.chunk_while { |a, b| item_of(a) == item_of(b) }.each do |run|
          item = item_of(run.first)
          raise ParseError, "#{path}: a recipe row without an item number" if item.empty?

          urn = "#{URN_PREFIX}#{slug(item)}"
          raise ParseError, "#{path}: item #{item.inspect} recurs or collides (#{urn})" if out.key?(urn)

          out[urn] = { item: item, rows: run }
        end
        out
      end

      def item_of(record)
        record[COLUMNS.fetch(:item)].to_s.strip
      end

      # "001 PGM I" → 001-pgm-i; "P.Kell.G. I.85a" → p-kell-g-i-85a.
      def slug(item)
        Normalize.nfc(item).unicode_normalize(:nfkd).gsub(/\p{Mn}/, "").downcase
                 .gsub(/[^a-z0-9]+/, "-").delete_prefix("-").delete_suffix("-")
      end

      # -- the document ----------------------------------------------------------

      def item_metadata(item, rows)
        metadata = {
          "drat_item" => nfc(item.fetch(:item)),
          "text_layer" => "none",
          "edition_source" => joined(rows, :source),
          "distinct_manuscript" => joined(rows, :distinct),
          "dating" => joined(rows, :dating),
          "date_point" => joined(rows, :date_point),
          "period" => joined(rows, :period),
          "similar_hands" => joined(rows, :hands),
          "support" => joined(rows, :support),
          "provenance" => joined(rows, :provenance),
          "archive" => joined(rows, :archive),
          "languages" => joined(rows, :language),
          "text_type" => joined(rows, :text_type),
          "hand" => hands(rows),
          "notes_on_context" => joined(rows, :notes_context),
          "notes_on_content" => joined(rows, :notes_content),
          "other_notes" => joined(rows, :other_notes),
          "recipe_count" => rows.size,
          "recipes" => rows.map { |row| recipe(row) },
          "upstream_url" => RECORD_URL
        }
        date = date_of(rows, metadata["dating"])
        metadata["date"] = date if date
        place = metadata["provenance"]
        metadata["place"] = { "ancient" => place } if place
        facets = facets_of(rows, metadata)
        metadata["facets"] = facets unless facets.empty?
        metadata.reject { |_, value| value.nil? || value == [] }
      end

      def recipe(row)
        {
          "recipe" => cell(row, :recipe),
          "title" => cell(row, :title),
          "categories" => categories(row),
          "authority" => cell(row, :authority),
          "unique" => cell(row, :unique),
          "rare" => cell(row, :rare),
          "banquet" => cell(row, :banquet)
        }.reject { |_, value| value.nil? || value == [] }
      end

      def categories(row)
        @categories.select { |name| row[name].to_s.strip.casecmp?("x") }
      end

      def hands(rows)
        HAND_COLUMNS.select { |name| rows.any? { |row| !row[name].to_s.strip.empty? } }
      end

      def facets_of(rows, metadata)
        facets = {}
        genres = rows.flat_map { |row| categories(row) }.uniq
        facets["genre"] = { "value" => genres.join(" | ") } unless genres.empty?
        facets["material"] = { "value" => metadata["support"] } if metadata["support"]
        facets["text_type"] = { "value" => metadata["text_type"] } if metadata["text_type"]
        facets
      end

      # The century weights → the signed-year envelope (class note).
      def date_of(rows, dating)
        centuries = CENTURIES.select { |c| rows.any? { |row| !row[c].to_s.strip.empty? } }.map(&:to_i)
        return nil if centuries.empty?

        first, last = centuries.minmax
        raw = "centuries #{centuries.join(', ')} (DRAT's century weights)"
        raw += "; #{dating}" if dating
        { "not_before" => first.positive? ? (100 * first) - 99 : 100 * first,
          "not_after" => last.positive? ? 100 * last : (100 * last) + 99, "raw" => raw }
      end

      def language_of(rows)
        label = cell(rows.first, :language).to_s
        first = label.split(/,|\band\b/).first.to_s.strip
        LANGUAGES.fetch(first, "und")
      end

      # -- small helpers ---------------------------------------------------------

      def cell(row, key)
        value = row[COLUMNS.fetch(key)].to_s.strip
        NO_VALUE.include?(value) ? nil : nfc(value)
      end

      # The item's distinct values of one column, " | "-joined (nil if none).
      def joined(rows, key)
        values = rows.filter_map { |row| cell(row, key) }.uniq
        values.empty? ? nil : values.join(" | ")
      end

      def nfc(text)
        SourceRead.nfc(text, language: nil, source: SLUG)
      end

      def verify_pin!(fetch)
        return if fetch.sha == @file_sha256

        raise Nabu::FetchError,
              "#{SLUG}: #{FILENAME} drifted — fetched sha256 #{fetch.sha} != pinned #{@file_sha256}; " \
              "review #{RECORD_URL} and re-pin (owner decision)"
      end
    end
  end
end
