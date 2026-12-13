# frozen_string_literal: true

require "csv"
require "json"
require "uri"
require_relative "source_read"

module Nabu
  module Adapters
    # Manx texts — the bilingual Manx Gaelic corpus behind the Manx corpus
    # search (github.com/david-allison/manx-search-data, David Allison and
    # contributors; transcriptions and translations chiefly by Rob Teare,
    # Max Wheeler and Christopher Lewin). Upstream's stated aim is "the
    # entire corpus of the Manx Language, paying specific attention to
    # classical Manx texts": the 18th- and 19th-century religious prints
    # (homilies, tracts, catechisms, sermons, carvals), the Manx abstracts
    # of the Acts of Tynwald, ballads, newspaper columns and letters, the
    # papers of Edward Faragher (Ned Beg Hom Ruy, 1831–1908) — and, beside
    # them, 20th-century revival writing, the Celtic League's magazine
    # Carn and transcribed sound recordings.
    #
    # == Upstream's delivery grains (census of master at cde76d2, 2026-12-11)
    #
    # Everything is data under OpenData/: one WORK per directory carrying
    # manifest.json.txt (JSON metadata: ident, name, author, created or
    # createdCircaStart/End, original, type, source …), document.csv (the
    # text, one row per line or paragraph: Manx and English columns plus
    # optional Diplomatic / Manx Original / Notes / Page / Speaker /
    # ManxColumnLanguage / Date / Source / SubStart / SubEnd) and
    # license.txt (per-layer licence statements). 829 works. A work
    # directory may hold further works (two collections are themselves a
    # work). The grains:
    # - a work directory: TAKEN (document = work, passage = CSV row) when it
    #   is pre-modern or an anonymous work out of copyright (below), else
    #   REJECTED BY RULE, counted per work with its date and author.
    # - a collection-level license.txt or README.md (Carn's permission note,
    #   a video series' readme): furniture, skipped by rule.
    # - the repository root README.md and LICENSE (the MIT licence of the
    #   validation code): furniture, skipped by rule.
    # - the C# validation suite, BrokenData/, TestData/, docs/, tools/ and
    #   the editor settings: outside the sparse checkout, never fetched.
    # Anything else counts unrecognized.
    #
    # == The rights cut (owner ruling 2026-12-11: pre-modern texts only)
    #
    # A work is taken when its LATEST stated year is before 1930: the
    # manifest's created date, else its createdCircaStart/End pair, else
    # (the two fragment collections, notesCitations: true) the rows' own
    # Date cells. Works dated 1930 or later are modern and in copyright and
    # skip by rule; a work with no date anywhere skips too (not shown to be
    # pre-modern). The ruling also admits a later work whose author died
    # more than 70 years ago: the asset records no author death before
    # 1956 for any post-1930 work (its own life dates: John Kneen
    # 1852–1958, Ned Maddrell 1877–1974, J. W. Radcliffe 1917–1984,
    # A. S. B. Davies 1920–1979 …; the revival writers Fargher, Gell and
    # Stowell died later still), so the clause admits nothing at this pin.
    # NOTE the license.txt of many modern works repeats the "published
    # before January 1, 1926 … public domain" boilerplate against its own
    # 1939–1977 date; the date decides, never that line.
    #
    # == Anonymous works: 70 years from publication
    #
    # An ANONYMOUS work's term runs 70 years from publication, so one
    # published to 1955 (ANONYMOUS_UNTIL, counted from 2026 and fixed so a
    # rebuild re-derives the same set) is taken whatever its date after
    # 1930. Anonymous is defined from upstream's own field: the manifest's
    # author statement (author / Author / authors / Original Author, the
    # first non-empty) LEADS with "unknown", case and surrounding space
    # aside — the whole statement, or "unknown" before a comma or a slash
    # that qualifies it. The qualified form covers two near-misses: the
    # government print Slattysyn 1936 ("unknown, Manx read out by Archdeacon
    # Kewley, likely author of the Manx" — the reader of the proclamation,
    # a conjecture, not a byline) and Goody Blake as Harry Gill 1942
    # ("Unknown / William Wordsworth (in notes)" — Wordsworth wrote the
    # English poem; the Manx translator, the journal says, "is,
    # unfortunately, not recorded"). A missing author field is not a
    # statement of anonymity (the Folklife Survey conversations, 1935 and
    # 1949, name their speaker in the title; the Gaelg Archive columns
    # simply lack the field); a pseudonym is a name (the 1953–54 Coraa ny
    # Gael columns by "Breagagh", "Kione Jiarg" …, and "Chalse y Crayne
    # (introduction by 'unknown')", whose statement leads with a name),
    # so they stay out. The rule admits 15 works at this pin:
    #   the Manx abstracts of the Acts of Tynwald (Slattysyn) of 1930, 1931,
    #   1932, 1936, 1938, 1941, 1942, 1944, 1945 and 1946 (that last printed
    #   1947-07-05) — ten;
    #   Giense ec Thie-Ooree Chollinson (1935), Giense Manninagh ec Rhumsaa
    #   (1939), Giense Manninagh ec Liverpool (1939) — newspaper reports of
    #   Manx-class dinners;
    #   Goody Blake as Harry Gill (1942), a Manx version of Wordsworth;
    #   A Carol of Christ's Coming (1945).
    # The one anonymous work after 1955 (Fockle Ayns Dty Cleash:
    # "Ard-choonceil hengagh", 1975) skips by rule.
    #
    # Census at the pin (dry parse 2026-12-13, the adapter over the live
    # tree): 829 works → 453 taken (438 pre-1930 — 436 by the manifest
    # date, the 2 fragment collections by their row dates, 1794–1912 — and
    # the 15 anonymous works of 1930–1947), 376 skipped (Carn 174, the
    # 1921–1990 newspaper columns and Noon as Noal series, the 1948–53
    # recordings, Culture Vannin reports …), 0 undated; with the 5
    # furniture files, 381 skipped by rule, 0 unrecognized. The whole
    # collection by latest year: 1700s 19, 1800–1849 74, 1850–1899 170,
    # 1900–1929 175 (Edward Faragher's papers 166 of them) — taken;
    # 1930–1959 95 (15 taken as anonymous), 1960–1989 181, 1990 on 115 —
    # skipped. Of the 453, one (Ned Beg's Parable Against Persecution)
    # carries two Windows-1252 0x92 bytes in its CSV and quarantines as not
    # valid UTF-8 → 452 documents / 29,337 passages expected (28,570 from
    # the pre-1930 works, 767 from the anonymous ones — Slattysyn 1936 48,
    # Goody Blake as Harry Gill 132).
    #
    # == Documents and passages
    #
    #   urn:nabu:manx-texts:<ident>        the work (manifest ident, unique)
    #   urn:nabu:manx-texts:<ident>:<n>    CSV data row n (1-based)
    #
    # Passage text = the row's Manx column (upstream's searchable text: the
    # printed Manx as transcribed; in Edward Faragher's papers the
    # transcriber's corrected spelling, CC BY 4.0, with his own spelling in
    # the Diplomatic column), whitespace runs collapsed (the CSV's
    # indentation and in-cell line breaks are layout), otherwise verbatim —
    # editorial brackets, footnote markers and speaker letters ("Q.", "A.")
    # kept as written. Rows with an empty Manx cell mint no passage (the
    # tail stays the row number). Row language: ManxColumnLanguage "en"/"la"
    # (untranslated English or Latin matter in the Manx column) → en/la;
    # blank or "mixed" → gv (mixed rides as an annotation).
    #
    # Annotations: diplomatic (the writer's own spelling), manx_original
    # (the print before the transcriber's corrections), transliteration_1872,
    # english_original (the English hymn a Manx version renders), page,
    # speaker, and for the fragment collections the row's date and source.
    # The English column rides as "english" ONLY when the work's
    # license.txt states its English layer public domain (the period
    # English of the Acts, homilies and tracts, Franklin's parable); a
    # modern translation is left out (metadata "english" says which).
    # Left out entirely: the Notes column and the manifest's notes /
    # curatorNotes (the transcribers' modern commentary), SubStart/SubEnd.
    #
    # == Mined axes
    #
    # - Date: {"not_before","not_after","raw"} from created (a one-year
    #   envelope, the day riding raw), the circa pair, or the row dates.
    # - Kind: the manifest's own type label (split at " / ") and the
    #   collection folder as the "genre" facet (config/kind_map.yml folds
    #   both; period and person folders are declared not-genre there).
    # - Author, translator, editor, the bibliographic source, the original
    #   language (Manx / English / Bilingual), the archive references
    #   (iMuseum, MNH ids) as metadata; the author as a facet.
    # - Places: no place field (one placeOfPublication on one work, kept
    #   raw); localities in the author strings ride there raw.
    #
    # == Licence
    #
    # No data licence for the repository (its LICENSE is the MIT licence
    # of the validation code). Each work's license.txt states its layers:
    # the original Manx "published before January 1, 1926, and is in the
    # public domain worldwide because the author died at least 100 years
    # ago"; corrected Manx and many English translations "Copyright (c)
    # <year> Rob Teare … licensed under the Isle of Man Open Government
    # Licence … [and] the Creative Commons Attribution License 4.0". Taken
    # at face value → attribution, the corpus and its transcribers
    # credited; each work's statements ride as "upstream_licence".
    #
    # == fetch
    #
    # Nabu::GitFetch of master, sparse to OpenData/ plus the root README.md
    # and LICENSE (the licence evidence): ~830 work directories, ~12 MB of
    # CSV. Never a plain pull; upstream deletions go to the attic.
    class ManxTexts < Nabu::Adapter
      SLUG = "manx-texts"
      REPO_URL = "https://github.com/david-allison/manx-search-data"
      URN_PREFIX = "urn:nabu:manx-texts:"
      LANGUAGE = "gv"
      DATA_DIR = "OpenData"
      SPARSE = ["/OpenData/", "/README.md", "/LICENSE"].freeze

      MANIFEST_FILE = "manifest.json.txt"
      CSV_FILE = "document.csv"
      LICENCE_FILE = "license.txt"
      WORK_FILES = [MANIFEST_FILE, CSV_FILE, LICENCE_FILE].freeze

      # The first year that is modern (the ruling: before 1930 is taken).
      MODERN_FROM = 1930
      # The last publication year an ANONYMOUS work is taken at (70 years
      # from publication, counted from 2026; fixed, so a rebuild re-derives
      # the same set — raise it deliberately with the census).
      ANONYMOUS_UNTIL = 1955
      AUTHOR_KEYS = ["author", "Author", "authors", "Original Author"].freeze
      # An author statement that LEADS with "unknown": the whole statement,
      # or "unknown" before a comma or a slash that qualifies it (class note).
      ANONYMOUS_STATEMENT = %r{\A\s*unknown\s*(?:\z|[,/])}i

      ROOT_FURNITURE = {
        "README.md" => "the repository readme (the corpus's aims and layout)",
        "LICENSE" => "the MIT licence of the repository's validation code — not a data licence"
      }.freeze
      COLLECTION_FURNITURE = {
        "license.txt" => "a collection-level licence note (no work of its own)",
        "README.md" => "a collection readme (no work of its own)"
      }.freeze
      # A fixture dir's own sentinel — never upstream data.
      FIXTURE_FILES = %w[manifest.yml].freeze

      ROW_LANGUAGES = { "" => LANGUAGE, "gv" => LANGUAGE, "en" => "en", "la" => "la", "mixed" => LANGUAGE }.freeze
      # CSV column → passage annotation key (kept when non-empty and, for a
      # Manx variant, different from the passage text).
      VARIANT_COLUMNS = {
        "Diplomatic" => "diplomatic", "Manx Original" => "manx_original",
        "1872 Transliteration" => "transliteration_1872"
      }.freeze
      PLAIN_COLUMNS = {
        "EnglishOriginal" => "english_original", "English Original" => "english_original",
        "Page" => "page", "Speaker" => "speaker", "Date" => "date", "Source" => "source"
      }.freeze
      ARCHIVE_KEYS = ["iMuseum", "mnhNewsComponent", "MNH ID", "googleBooksId"].freeze

      CREDIT = "Manx corpus (manx-search-data, github.com/david-allison/manx-search-data) — David Allison " \
               "and contributors; transcriptions and translations by Rob Teare, Max Wheeler, Christopher " \
               "Lewin and others"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Manx texts — the classical Manx Gaelic corpus of the Manx corpus search (works before 1930, " \
              "anonymous works to 1955)",
        license: "Per work, upstream's license.txt: the original Manx \"published before January 1, 1926, and " \
                 "is in the public domain worldwide\"; corrected Manx and English translations \"Copyright (c) " \
                 "Rob Teare … licensed under the Isle of Man Open Government Licence … [and] the Creative " \
                 "Commons Attribution License 4.0\". Only works dated before 1930, and anonymous works " \
                 "published to 1955 (70 years from publication), are loaded; modern translations are left " \
                 "out. Credit the corpus and its transcribers",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "manx-corpus-csv",
        credit: CREDIT
      )

      # One work directory: where it is, what its manifest says, its date.
      Work = Data.define(:dir, :manifest, :date)

      def self.manifest = MANIFEST

      # #parse re-reads only the one work its ref names.
      def self.parallel_parse? = true

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).fetch(:accepted).each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        notes = result.fetch(:skipped).map { |rel, why| "#{rel}: skipped by rule — #{why}" } +
                result.fetch(:unrecognized).map { |rel, why| "#{rel}: unrecognized — #{why}" }
        DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                           unrecognized: result.fetch(:unrecognized).size, notes: notes)
      end

      def parse(document_ref)
        dir = File.dirname(document_ref.path)
        manifest = read_manifest(dir)
        licence = licence_sections(dir)
        english = english_old?(licence)
        rows = read_rows(document_ref.path)
        passages = rows.each_with_index.filter_map { |row, index| passage_of(document_ref.id, row, index + 1, english) }
        if passages.empty?
          raise DocumentSkipped.new("#{document_ref.path}: no row carries Manx text", reason: "no Manx text")
        end

        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: Normalize.nfc(collapse(manifest.fetch("name", "").to_s)).then { |t| t.empty? ? nil : t },
          metadata: document_metadata(document_ref, manifest, licence, english)
        )
        passages.each_with_index do |passage, sequence|
          document << Nabu::Passage.new(urn: passage[:urn], language: passage[:language], text: passage[:text],
                                        annotations: passage[:annotations], sequence: sequence)
        end
        document
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE)
      end

      # The upstream the fetch clones (a test points it at a local repo).
      def repo_url = REPO_URL

      # The latest year a manifest states (created, createdCircaStart/End),
      # or nil.
      def self.manifest_years(manifest)
        %w[created createdCircaStart createdCircaEnd].filter_map { |key| year_of(manifest[key]) }
      end

      def self.year_of(value)
        value.to_s[/\A\s*(\d{4})/, 1]&.to_i
      end

      private

      # -- the tree census ------------------------------------------------------

      def census(workdir)
        result = { accepted: [], skipped: {}, unrecognized: {} }
        return result unless File.directory?(workdir)

        files = Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).select do |rel|
          next false if rel == ".git" || rel.start_with?(".git/")
          next false if rel == ATTIC_DIRNAME || rel.start_with?("#{ATTIC_DIRNAME}/")

          File.file?(File.join(workdir, rel))
        end
        work_dirs = files.select { |rel| File.basename(rel) == MANIFEST_FILE }.to_set { |rel| File.dirname(rel) }
        files.sort.each { |rel| classify_file(rel, work_dirs, result) }
        seen = {}
        work_dirs.sort.each { |dir| classify_work(workdir, dir, seen, result) }
        result[:accepted].sort_by!(&:id)
        result
      end

      def classify_file(rel, work_dirs, result)
        dir = File.dirname(rel)
        name = File.basename(rel)
        if work_dirs.include?(dir)
          result[:unrecognized][rel] = "a file in a work directory beside its three" unless WORK_FILES.include?(name)
        elsif dir == "."
          return if FIXTURE_FILES.include?(name)

          if ROOT_FURNITURE.key?(name)
            result[:skipped][rel] = ROOT_FURNITURE.fetch(name)
          else
            result[:unrecognized][rel] = "a root file outside the data tree"
          end
        elsif rel.start_with?("#{DATA_DIR}/") && COLLECTION_FURNITURE.key?(name)
          result[:skipped][rel] = COLLECTION_FURNITURE.fetch(name)
        else
          result[:unrecognized][rel] = "not part of a work directory"
        end
      end

      def classify_work(workdir, dir, seen, result)
        csv = File.join(workdir, dir, CSV_FILE)
        unless File.file?(csv)
          result[:unrecognized][dir] = "a work manifest without its #{CSV_FILE}"
          return
        end

        manifest = begin
          read_manifest(File.join(workdir, dir))
        rescue ParseError
          nil
        end
        # An unreadable manifest is damage, not a rule: the ref goes through
        # and parse quarantines it (the urn falls back to the directory).
        ident = manifest ? manifest["ident"].to_s.strip : ""
        ident = dir.split("/").last.gsub(/[^A-Za-z0-9_.-]+/, "-") if ident.empty?
        if (first = seen[ident])
          result[:unrecognized][dir] = "duplicate ident #{ident} (first at #{first})"
          return
        end

        seen[ident] = dir
        date = manifest && work_date(manifest, csv)
        reason = manifest && rejection(date, manifest)
        if reason
          result[:skipped][dir] = reason
        else
          metadata = { "work_dir" => dir }
          metadata["date"] = date if date
          result[:accepted] << Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{ident}",
                                                     path: File.expand_path(csv), metadata: metadata)
        end
      end

      def rejection(date, manifest)
        return "undated — no year in the manifest or the rows, so not shown to be before 1930" if date.nil?

        year = date.fetch("not_after")
        return nil if year < MODERN_FROM

        if anonymous?(manifest)
          return nil if year <= ANONYMOUS_UNTIL

          return "an anonymous modern work (dated #{date.fetch('raw')}, after #{ANONYMOUS_UNTIL} — under 70 " \
                 "years from publication) — in copyright, out of scope"
        end

        author = author_of(manifest)
        author = author ? "author #{collapse(author)}" : "no author stated"
        "a modern work (dated #{date.fetch('raw')}, after the 1930 cut; #{author}, not anonymous) — in " \
          "copyright, out of scope"
      end

      # The manifest's author statement (the first non-empty of its spellings).
      def author_of(manifest)
        AUTHOR_KEYS.lazy.map { |key| manifest[key] }.find { |v| v.is_a?(String) && !v.strip.empty? }
      end

      # Anonymous = the author statement leads with "unknown", alone or
      # qualified after a comma or a slash (class note).
      def anonymous?(manifest)
        author_of(manifest).to_s.match?(ANONYMOUS_STATEMENT)
      end

      # {"not_before","not_after","raw","basis"} or nil (class note).
      def work_date(manifest, csv)
        if manifest["created"] && (year = self.class.year_of(manifest["created"]))
          return { "not_before" => year, "not_after" => year, "raw" => manifest["created"].to_s.strip,
                   "basis" => "created" }
        end

        start = self.class.year_of(manifest["createdCircaStart"])
        finish = self.class.year_of(manifest["createdCircaEnd"])
        if start || finish
          raw = "c. #{[manifest['createdCircaStart'], manifest['createdCircaEnd']].compact.join(' – ')}"
          return { "not_before" => start || finish, "not_after" => finish || start, "raw" => raw,
                   "basis" => "circa" }
        end

        row_dates(csv)
      end

      # The fragment collections date per row (the Date cell, "21/09/1901"
      # or a bare year): the envelope of every row year, or nil.
      def row_dates(csv)
        rows = read_rows(csv)
        years = rows.filter_map { |row| row_year(row["Date"]) }
        return nil if years.empty?

        { "not_before" => years.min, "not_after" => years.max,
          "raw" => "row dates #{years.min}–#{years.max} (#{years.size} of #{rows.size} rows dated)",
          "basis" => "rows" }
      rescue ParseError
        nil
      end

      def row_year(cell)
        cell.to_s[/(?:\A|\D)(\d{4})(?:\D|\z)/, 1]&.to_i
      end

      # -- reading ----------------------------------------------------------------

      def read_manifest(dir)
        path = File.join(dir, MANIFEST_FILE)
        json = JSON.parse(SourceRead.utf8_file(path, label: SLUG).delete_prefix("﻿"))
        raise ParseError, "#{path}: the manifest is not a JSON object" unless json.is_a?(Hash)

        json
      rescue JSON::ParserError => e
        raise ParseError, "#{path}: unreadable manifest JSON: #{e.message.lines.first&.strip}"
      end

      def read_rows(path)
        text = SourceRead.utf8_file(path, label: SLUG).delete_prefix("﻿")
        # Duplicate headers ("Notes,Notes") keep their first column.
        CSV.parse(text, headers: true).map do |row|
          row.each_with_object({}) { |(key, value), hash| hash[key.to_s.strip] ||= value }
        end
      rescue CSV::MalformedCSVError => e
        raise ParseError, "#{path}: malformed CSV: #{e.message}"
      end

      # license.txt as {"<section heading>" => "<statement, whitespace
      # collapsed>"}; {} when absent.
      def licence_sections(dir)
        path = File.join(dir, LICENCE_FILE)
        return {} unless File.file?(path)

        text = SourceRead.utf8_file(path, label: SLUG).delete_prefix("﻿")
        text.split(/^##[ \t]*/).each_with_object({}) do |chunk, sections|
          heading, body = chunk.split("\n", 2)
          heading = collapse(heading.to_s)
          body = collapse(body.to_s)
          next if heading.empty? || body.empty?

          sections[Normalize.nfc(heading)] = Normalize.nfc(body)
        end
      end

      # The English layer is old when a licence section naming English
      # states it public domain (class note). "Original Manx, based loosely
      # on an English original" (Goody Blake as Harry Gill) names the poem
      # the Manx renders, not an English layer of the file: its English
      # column is the transcriber's modern translation.
      def english_old?(licence)
        licence.any? do |heading, body|
          heading.match?(/English/i) && !heading.match?(/\ban English original\b/i) && body.match?(/public domain/i)
        end
      end

      # -- passages ---------------------------------------------------------------

      def passage_of(urn, row, number, english)
        text = collapse(row["Manx"].to_s)
        return nil if text.empty?

        code = row["ManxColumnLanguage"].to_s.strip.downcase
        language = ROW_LANGUAGES.fetch(code, LANGUAGE)
        text = SourceRead.nfc(text, language: language, source: SLUG)
        { urn: "#{urn}:#{number}", language: language, text: text,
          annotations: annotations_of(row, text, code, english) }
      end

      def annotations_of(row, text, code, english)
        annotations = {}
        VARIANT_COLUMNS.each do |column, key|
          value = cell(row, column)
          annotations[key] = value if value && value != text
        end
        PLAIN_COLUMNS.each do |column, key|
          value = cell(row, column)
          annotations[key] ||= value if value
        end
        annotations["english"] = cell(row, "English") if english && cell(row, "English")
        annotations["manx_column_language"] = code unless code.empty? || code == LANGUAGE
        annotations
      end

      def cell(row, column)
        value = collapse(row[column].to_s)
        value.empty? ? nil : Normalize.nfc(value)
      end

      # -- the document -----------------------------------------------------------

      def document_metadata(ref, manifest, licence, english)
        dir = ref.metadata.fetch("work_dir")
        text = ->(*keys) { keys.lazy.map { |key| manifest[key] }.find { |v| v.is_a?(String) && !v.strip.empty? } }
        nfc = ->(value) { value && Normalize.nfc(collapse(value)) }
        author = nfc.call(text.call(*AUTHOR_KEYS))
        type = nfc.call(text.call("type", "Type"))
        collection = dir.split("/")[1]
        archive = ARCHIVE_KEYS.to_h { |key| [key, manifest[key]] }.compact
                              .transform_values { |v| Array(v).join(", ") }
        {
          "ident" => manifest["ident"], "work_dir" => dir, "collection" => collection,
          "date" => ref.metadata["date"],
          "title_en" => nfc.call(text.call("englishName", "English name", "English Title")),
          "author" => author, "translator" => nfc.call(text.call("translator", "Translator")),
          "editor" => nfc.call(text.call("editor", "Editor")), "type" => type,
          "original_language" => nfc.call(text.call("original")),
          "source" => nfc.call(text.call("source", "Source")),
          "place_of_publication" => nfc.call(text.call("placeOfPublication")),
          "archive_refs" => archive.empty? ? nil : archive,
          "english" => english ? "kept: the period English, stated public domain" : "omitted: a modern translation",
          "upstream_licence" => licence.empty? ? nil : licence,
          "upstream_url" => upstream_url(dir),
          "facets" => facets(type, collection, author)
        }.compact
      end

      def upstream_url(dir)
        "#{REPO_URL}/tree/master/#{dir.split('/').map { |segment| URI.encode_uri_component(segment) }.join('/')}"
      end

      def facets(type, collection, author)
        genres = type.to_s.split(%r{\s+/\s+}).map(&:strip).reject(&:empty?)
        genres << collection if collection
        facets = {}
        facets["genre"] = { "values" => genres.uniq } unless genres.empty?
        facets["author"] = { "values" => [author] } if author
        facets.empty? ? nil : facets
      end

      def collapse(text)
        text.gsub(/[[:space:]]+/, " ").strip
      end
    end
  end
end
