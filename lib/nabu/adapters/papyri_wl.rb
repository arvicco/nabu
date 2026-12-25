# frozen_string_literal: true

require_relative "papyri_wl_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # The Papyri-Wörterlisten (WL): the word lists compiled since 2000 by
    # Dieter Hagedorn (since 2017 with Klaus Maresch) from the indexes of
    # the editions of Greek and Latin documentary papyri and ostraca
    # published since about 1995 — every word, personal name, place name,
    # month and religious term those indexes list, each with the sigla of
    # the volumes whose index carries it (no meanings, no line references:
    # the list sends the reader to the volume). Egypt, c. 300 BCE–700 CE.
    # Two dictionary shelves: "papyri-wl" (Greek, grc) and "papyri-wl-lat"
    # (Latin, lat). The category (general · persons · geography ·
    # monthsDays · religion) rides every entry; names and places are
    # entries of their own category, never dropped. Parsing lives on
    # PapyriWlTeiParser (the papyri-wl-tei family).
    #
    # == Upstream and grains (verified 2026-12-25, commit edba80c57b5b,
    # master @ 2026-11-20, release v28 of 2026-11-23)
    #
    # github.com/cceh/papyri-wl-data (Cologne Center for eHumanities), the
    # data behind papyri.uni-koeln.de/papyri-woerterlisten:
    # - current/<lang>/<category>/wl-<lang>-NNNNN.xml — one TEI file per
    #   entry, 38,606 files in ten directories: TAKEN, the entry the grain,
    #   one DictionaryDocument per directory.
    # - current/corpus.xml — the aggregate teiCorpus (17 MB): the header
    #   with the bibliography of the indexed volumes and an <xi:include> of
    #   every entry file. Skipped by rule as a document; READ as the entry
    #   list (discovery takes exactly the files it includes).
    # - README.md (generated, carries the advertised count) and LICENSE
    #   (the CC BY 4.0 legal code): skipped by rule.
    # - meta/ (about, editors, literature, versions — the header parts
    #   corpus.xml already carries), staging/ (the XProc conversion from
    #   the compilers' FileMaker exports) and validation/ (the ODD and
    #   schema): outside the sparse cone, never fetched.
    #
    # == Reconciliation
    #
    # The README: "Die Wörterlisten umfassen 38606 Einträge, wovon 36216 in
    # griechischer und 2390 in lateinischer Sprache (Stand 20. November
    # 2026, 28. Fassung)". corpus.xml includes 38,606 files, all present;
    # by directory grc general 15,608 · geography 4,825 · monthsDays 105 ·
    # persons 15,128 · religion 550 = 36,216; la general 1,556 · geography
    # 75 · monthsDays 22 · persons 725 · religion 12 = 2,390 — the README's
    # per-category table exactly (census 2026-12-25). discovery_skips
    # re-states both numbers at every sync. The 28th Fassung is dated
    # 11.12.2025 by its compilers and was converted on 2026-11-20.
    #
    # Deliberately unmined (declared): the lists date and place nothing of
    # their own — the volumes they cite are editions; the reversed
    # headword (a sorting aid) and the FileMaker number are dropped; the
    # long titles of the volumes stay in corpus.xml (the sigla ride each
    # entry).
    #
    # == Licence
    #
    # Every entry file's and corpus.xml's teiHeader <licence
    # target="https://creativecommons.org/licenses/by/4.0/"
    # notBefore="2017-01-01">, verbatim: "Dieses Dokument wurde unter der
    # Creative Commons Attribution 4.0 Unported-Lizenz (CC BY 4.0)
    # veröffentlicht. Die Lizenz wurde per 1. Januar 2017 hinzugefügt."
    # The repository's LICENSE is the CC BY 4.0 legal code; GitHub reports
    # CC-BY-4.0. → attribution.
    #
    # == Fetch
    #
    # GitFetch, sparse to current/, the README and the LICENSE (about
    # 340 MB checked out). Unpinned: the lists grow by a new Fassung every
    # year or two; sync_policy manual, so a new version is taken when the
    # owner syncs.
    class PapyriWl < Nabu::Adapter
      REPO_URL = "https://github.com/cceh/papyri-wl-data"
      SPARSE_PATHS = ["/current/", "/README.md", "/LICENSE"].freeze
      CURRENT = "current"
      CORPUS = "corpus.xml"
      README = "README.md"
      LICENSE = "LICENSE"
      CATEGORIES = %w[general persons geography monthsDays religion].freeze
      # Upstream's directory / id prefix → [shelf slug, stored language, title].
      SHELVES = {
        "grc" => ["papyri-wl", "grc", "Papyri-Wörterlisten — Greek (Hagedorn and Maresch)"],
        "la" => ["papyri-wl-lat", "lat", "Papyri-Wörterlisten — Latin (Hagedorn and Maresch)"]
      }.freeze
      INCLUDE = /<xi:include\s+href="([^"]+)"/
      ENTRY_FILE = %r{\A(grc|la)/([A-Za-z]+)/wl-(?:grc|la)-\d+\.xml\z}
      # The README's count sentence (its spaces are \s: the pattern is /x).
      ADVERTISED = /umfassen\s(\d+)\sEinträge,\swovon\s(\d+)\sin\sgriechischer\sund\s(\d+)\sin\slateinischer
                    \sSprache\s\(Stand\s([^,]+),\s([^)]+)\)/x

      MANIFEST = Nabu::SourceManifest.new(
        id: "papyri-wl",
        name: "Papyri-Wörterlisten (D. Hagedorn and K. Maresch, Cologne) — Greek and Latin word lists of the " \
              "documentary papyri",
        license: "CC BY 4.0. Every file's teiHeader " \
                 "<licence target=\"https://creativecommons.org/licenses/by/4.0/\">, " \
                 "verbatim: \"Dieses Dokument wurde unter der Creative Commons Attribution 4.0 Unported-Lizenz " \
                 "(CC BY 4.0) veröffentlicht. Die Lizenz wurde per 1. Januar 2017 hinzugefügt.\" Credit: " \
                 "Papyri-Wörterlisten, compiled by Dieter Hagedorn and Klaus Maresch, Universität zu Köln " \
                 "(papyri.uni-koeln.de/papyri-woerterlisten; data github.com/cceh/papyri-wl-data, " \
                 "doi:10.5281/zenodo.836158).",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "papyri-wl-tei",
        credit: "Papyri-Wörterlisten, compiled by Dieter Hagedorn and Klaus Maresch (Universität zu Köln), CC BY 4.0"
      )

      def self.manifest = MANIFEST

      # Entries, not passages — SyncRunner/Rebuild load through
      # Store::DictionaryLoader (architecture §11).
      def self.content_kind = :dictionary

      # +repo_url+ exists for the fetch test (a local upstream repo).
      def initialize(repo_url: REPO_URL)
        super()
        @repo_url = repo_url
        @listed = nil
      end

      # One ref per language × category directory corpus.xml includes,
      # Greek first, categories in CATEGORIES order; nothing before a fetch.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        groups = listed(workdir).group_by { |rel| rel.split("/").first(2).join("/") }
        SHELVES.each_key do |prefix|
          CATEGORIES.each do |category|
            dir = "#{prefix}/#{category}"
            next unless groups.key?(dir)

            yield Nabu::DocumentRef.new(
              source_id: manifest.id, id: "#{manifest.id}:#{dir}",
              path: File.expand_path(File.join(workdir, CURRENT, prefix, category)),
              metadata: { "dictionary" => SHELVES.fetch(prefix).first, "prefix" => prefix, "category" => category }
            )
          end
        end
      end

      def discovery_skips(workdir)
        notes = []
        rules = { File.join(CURRENT, CORPUS) => "upstream's aggregate teiCorpus (the bibliography of the indexed " \
                                                "volumes and an XInclude of every entry file) — read as the entry " \
                                                "list, never loaded",
                  README => "upstream's generated README — read for its advertised count",
                  LICENSE => "the CC BY 4.0 legal code" }
        rules.each { |rel, why| notes << "#{rel}: skipped by rule — #{why}" if File.file?(File.join(workdir, rel)) }
        skipped = notes.size
        return DiscoverySkips.new(skipped_by_rule: 0, notes: []) if skipped.zero?

        listed = listed(workdir)
        present = entry_files(workdir)
        strays = (present - listed).map { |rel| "#{File.join(CURRENT, rel)}: an entry file corpus.xml does not list" }
        missing = (listed - present).map { |rel| "#{File.join(CURRENT, rel)}: listed in corpus.xml but absent" }
        notes << reconciliation(workdir, listed.size, (listed & present).size)
        DiscoverySkips.new(skipped_by_rule: skipped, unrecognized: strays.size, notes: notes + missing + strays)
      end

      def parse(document_ref)
        prefix = document_ref.metadata.fetch("prefix")
        category = document_ref.metadata.fetch("category")
        slug, language, title = SHELVES.fetch(prefix)
        workdir = File.expand_path(File.join(document_ref.path, "..", "..", ".."))
        document = Nabu::DictionaryDocument.new(slug: slug, language: language, title: title,
                                                canonical_path: document_ref.path)
        parser = PapyriWlTeiParser.new(language: language, dictionary: slug,
                                       dictionaries: SHELVES.transform_values(&:first))
        listed(workdir).each do |rel|
          next unless rel.start_with?("#{prefix}/#{category}/")

          path = File.join(workdir, CURRENT, rel)
          raise Nabu::ParseError, "#{manifest.id}: #{rel} is listed in corpus.xml but absent" unless File.file?(path)

          document << parser.entry(path)
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: @repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # The entry files corpus.xml includes, as paths under current/, in
      # its order (memoized per workdir: ten documents read one list).
      def listed(workdir)
        path = File.join(workdir, CURRENT, CORPUS)
        return [] unless File.file?(path)
        return @listed.last if @listed&.first == path

        rels = []
        SourceRead.utf8_lines(path, label: "papyri-wl corpus.xml") do |line|
          match = INCLUDE.match(line)
          rels << match[1] if match && ENTRY_FILE.match?(match[1])
        end
        @listed = [path, rels]
        rels
      end

      def entry_files(workdir)
        base = File.join(workdir, CURRENT)
        Dir.glob("{grc,la}/*/*.xml", base: base).grep(ENTRY_FILE)
      end

      def reconciliation(workdir, listed, present)
        readme = File.join(workdir, README)
        advertised = File.file?(readme) && ADVERTISED.match(SourceRead.utf8_file(readme, label: "papyri-wl README"))
        claim = if advertised
                  "upstream's README advertises #{advertised[1]} entries (#{advertised[2]} grc, #{advertised[3]} la; " \
                    "#{advertised[5]}, Stand #{advertised[4]})"
                else
                  "upstream's README states no count"
                end
        "reconciliation: #{claim}; corpus.xml lists #{listed}; #{present} listed entry files present"
      end
    end
  end
end
