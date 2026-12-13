# frozen_string_literal: true

require_relative "dge_tei_parser"

module Nabu
  module Adapters
    # DGE: the Diccionario Griego-Español (CSIC, Madrid; dir. F. R.
    # Adrados, then J. Rodríguez Somolinos), in the TEI encoding the
    # project itself publishes as "DGE en línea" — github.com/dge-csic/
    # xdge_xml, one file per printed volume. Ancient Greek headwords,
    # Spanish articles: the third Greek dictionary beside LSJ and Bailly,
    # and the only one whose senses cite the papyri, the inscriptions and
    # Mycenaean beside the literary authors. Stored language grc — the bare
    # anchor: the dictionary runs from Mycenaean and Homer to the early
    # Byzantine authors, no one stage.
    #
    # == Upstream / grains (verified 2026-12-13, commit 8118ff7d9b21,
    # main @ 2023-07-18, the repository's last push)
    #
    # - xdge1.xml … xdge8.xml — the dictionary, ACCEPTED: one
    #   DictionaryDocument per volume file, the <entry> the grain. TEI P5,
    #   10–17 MB each (112 MB together).
    # - monstre_css.xml, monstre_xsl.xml — REJECTED by rule: the encoders'
    #   rendering specimens (15 and 18 entries copied from the volumes to
    #   test the CSS and XSL views), duplicates, not articles.
    # - html/ (the same volumes rendered by xdge_html.xsl, 173 MB), work/
    #   (XCIT-1…7.txt, the citation-string worklists for a planned
    #   re-encoding of the references, 61 MB), tools/ (the stylesheets,
    #   a bibliography TSV and an entry-statistics workbook), xdge.html,
    #   xdge.rng, xdge_xml.css, build.sh — derived views, encoders' tooling
    #   and the schema, outside the sparse cone (never fetched).
    #
    # == Census by a dry parse of the full repository (2026-12-13)
    #
    # 64,373 entries = upstream's own count: tools/xdge_stats.xlsx (built
    # by tools/xdge_stats.xsl, one row per <entry>) carries 64,373 rows,
    # and the xml:ids are unique over all eight files. By volume: 8,882 ·
    # 11,756 · 10,837 · 7,548 · 7,072 · 7,125 · 6,109 · 5,044. The range is
    # Α – ἐπισκήπτω: volumes 1–7 end at ἔξαυος, the end of printed volume
    # VII (2009) and the "α–ἔξαυος" the project advertises with its round
    # "about 60,000 entries"; xdge8.xml (ἔξαυρος – ἐπισκήπτω) carries the
    # part of volume VIII the repository adds beyond the older SourceForge
    # copy (its header still names "vol. VII" — an upstream copy slip).
    # Entry types: 4,560 cross-reference stubs, 2,432 lexicographers'
    # glosses (Hesychius-type lemmas marked with "·"), 647 Mycenaean
    # entries (forms reconstructed from Linear B, "*ἀϜαλαλκάνα"); the rest
    # ordinary articles. 55,890 entries yield a gloss (the first <def>),
    # 10,179 cross-references, 0 non-NFC output, 0 errored.
    #
    # Citations: 405,569 <bibl> references; DgeCitations maps the
    # author/title abbreviations of 318 held TLG works (Homer, Hesiod, the
    # historians, the dramatists, Plato, Aristotle, the orators speech by
    # speech, Josephus, the New Testament …) — 152,478 citation rows on
    # 21,816 entries, of which 151,678 carry a locus and 150,322 resolved
    # against the live catalog on the census date (99.1%). Each Greek quotation followed by
    # a mapped reference was checked against the resolved passage: its
    # longest word stands in the cited line/section for 78.8% and within
    # three lines (or, for the chapter-cited historians, in the cited
    # chapter) for 90.5% of 83,305 checks. The papyri, inscriptions,
    # fragments, lexicographers and Patrologia references (~250,000)
    # mint no row and read in the body.
    #
    # Deliberately unmined (declared): the dates and places inside the
    # references (<date>V a.C.</date>, <placeName>) date and place the
    # CITED inscription or papyrus, not the entry; the <etym> prose and
    # its cognates stay body text; the Mycenaean transcriptions
    # (a-wa-ra-ka-na) stay body text.
    #
    # == License
    #
    # Every volume's teiHeader (all eight identical), <licence
    # target="http://creativecommons.org/licenses/by-nc-sa/3.0/es/">,
    # verbatim: "The contents may be copied, distributed and publicly
    # communicated under the following conditions: Non-Commercial: We want
    # to encourage scholarly and scientific use of our electronic
    # resources; Share Alike: We allow derivative works to be created as
    # long as they are subject to the same license; Attribution: We ask
    # that any reference, copy or derivative publication of these
    # resources include: a link to the URL of the latest version of the
    # resource on our website; the date of the file consulted." — CC
    # BY-NC-SA 3.0 ES → license_class "nc".
    #
    # == Fetch
    #
    # GitFetch, sparse to the top-level XML files and the README, then the
    # HEAD is checked against PINNED_SHA: the repository has been still
    # since 2023, so upstream movement is an event to review (licence and
    # text), never a silent re-parse.
    class Dge < Nabu::Adapter
      REPO_URL = "https://github.com/dge-csic/xdge_xml"
      PINNED_SHA = "8118ff7d9b21684276d774e92578bf777e2eedd2" # main @ 2023-07-18
      SPARSE_PATHS = ["/*.xml", "/README.md"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "dge",
        name: "Diccionario Griego-Español (DGE en línea, CSIC) — TEI volumes 1–8",
        license: "CC BY-NC-SA 3.0 ES. teiHeader <licence>, verbatim: \"The contents may be copied, " \
                 "distributed and publicly communicated under the following conditions: Non-Commercial: We " \
                 "want to encourage scholarly and scientific use of our electronic resources; Share Alike: We " \
                 "allow derivative works to be created as long as they are subject to the same license; " \
                 "Attribution: We ask that any reference, copy or derivative publication of these resources " \
                 "include: a link to the URL of the latest version of the resource on our website; the date " \
                 "of the file consulted.\" Credit: Diccionario Griego-Español, CSIC (http://dge.cchs.csic.es/), " \
                 "TEI by S. Thuillier, J. Rodríguez Somolinos and F. Glorieux; files of 2023-07-18.",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "dge-tei"
      )

      DICTIONARY_SLUG = "dge"
      TITLE = "Diccionario Griego-Español (DGE)"
      VOLUME = /\Axdge(\d+)\.xml\z/
      REJECTED = {
        /\Amonstre_\w+\.xml\z/ => "the encoders' rendering specimen (entries copied from the volumes " \
                                  "to test the CSS/XSL views) — duplicates, not articles"
      }.freeze

      def self.manifest = MANIFEST

      # Entries, not passages — SyncRunner/Rebuild load through
      # Store::DictionaryLoader (architecture §11).
      def self.content_kind = :dictionary

      # +repo_url+/+pinned_sha+ exist for the tests (local upstream repos);
      # no-arg construction stays the registry contract.
      def initialize(repo_url: REPO_URL, pinned_sha: PINNED_SHA)
        super()
        @repo_url = repo_url
        @pinned_sha = pinned_sha
      end

      # One ref per volume file, in volume order; nothing before a fetch.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        volumes(workdir).each do |number, path|
          yield Nabu::DocumentRef.new(
            source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{File.basename(path)}",
            path: File.expand_path(path), metadata: { "dictionary" => DICTIONARY_SLUG, "volume" => number.to_s }
          )
        end
      end

      def discovery_skips(workdir)
        notes = top_level_xml(workdir).filter_map do |name|
          rule = REJECTED.find { |pattern, _| pattern.match?(name) }
          "#{name}: skipped by rule — #{rule.last}" if rule
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, notes: notes)
      end

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: DgeTeiParser::LANGUAGE, title: TITLE,
          canonical_path: document_ref.path
        )
        DgeTeiParser.new.entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        report = git_fetch!(repo_url: @repo_url, workdir: workdir, progress: progress, force: force,
                            sparse: SPARSE_PATHS)
        return report if report.sha == @pinned_sha

        raise Nabu::FetchError,
              "#{manifest.id}: upstream #{@repo_url} is at #{report.sha[0, 12]}, but the source is pinned " \
              "to #{@pinned_sha[0, 12]} — review the new commits (licence + text) and re-pin"
      end

      private

      def top_level_xml(workdir)
        Dir.glob(File.join(workdir, "*.xml")).map { |path| File.basename(path) }.sort
      end

      def volumes(workdir)
        top_level_xml(workdir).filter_map do |name|
          match = VOLUME.match(name)
          [match[1].to_i, File.join(workdir, name)] if match
        end.sort
      end
    end
  end
end
