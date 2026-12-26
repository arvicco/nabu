# frozen_string_literal: true

require_relative "tamilex_lexicon_parser"
require_relative "../fetch/git_fetch"

module Nabu
  module Adapters
    # The TAMILEX lexicon — "the dictionary in progress" of the TAMILEX
    # project (Universität Hamburg; github.com/UHH-Tamilex/lexicon) — as the
    # tam-Latn dictionary shelf beside the held `tamilex` editions, the
    # oncoj/oncoj-lexicon sibling shape: the editions' adapter leaves this
    # repository out, this one takes nothing else.
    #
    # == Delivery grains (census of main, 2026-12-26, commit b82813d9)
    #
    # - lemmaindex.csv (641,616 B) — the lemma index: 16,430 data rows,
    #   3,254 head rows (one per lemma) + 13,177 attested-form rows keyed to
    #   their lemma by id. TAKEN: one entry per head row with a lemma id —
    #   3,248 entries; 6 malformed head rows (one two-word headword spilt
    #   across cells, its columns shifted) and 5 form rows whose id names no
    #   head row are skipped by rule (TamilexLexiconParser).
    # - the articles, <letter>/<headword>.xml (20 TEI files, 0.33 MB) — the
    #   worked entries (senses, quoted attestations with translations,
    #   notes, nikaṇṭu meanings, older dictionaries, commentators). TAKEN:
    #   each merges into the entry its entry/@corresp names; 18 of the 20
    #   ids are lemma-index ids, the other two ("mā", "paṉuval[TL]") mint
    #   entries of their own. Not one article per lemma: the project writes
    #   them one by one.
    # - _src/article-template.xml and new/example.xml — the article
    #   template and the in-browser editor's blank example: inside the cone
    #   (`/*/*.xml`), skipped by rule (no entry id).
    # - wordindex.db (76.8 MB), webindex.db (49.5 MB), lookupindex.db
    #   (17.5 MB), articles.html — generated from the editions' word splits
    #   (the gold tokens the `tamilex` source already holds) and from this
    #   index; the same wordindex.db is the Zenodo deposit's file. OUT of the
    #   cone: counted twice otherwise, and the bulk of the repository's
    #   history (about 1 GB) is their rebuilds.
    # - the site's scripts, styles and the editor (`*.mjs`, `*.css`,
    #   `new/*.mjs`, `candle/`) and the `lib` submodule — OUT (no lexicon
    #   content).
    #
    # Reconciliation: upstream advertises no total; its own reader
    # (_src/articleindex.mjs) lists every lemma-index row with a Column1 —
    # 3,254 — of which 3,248 mint and 6 are the malformed rows above; with
    # the 2 article-only entries the shelf holds 3,250 (dry parse of
    # b82813d9).
    #
    # == Fetch
    #
    # Sparse GitFetch of main (blobless, depth 1): the cone is
    # /lemmaindex.csv + /*/*.xml, about 1 MB of blobs; the ledger records
    # the commit. The release tags (v0.1, v0.2, 2025-06-17) predate the
    # lemma index, so the branch is followed; sync_policy manual — a
    # re-sync is a deliberate act.
    #
    # == Join with the held editions
    #
    # The editions' gold lemma is the word split's own form
    # (TamilexTeiParser), not a lexicon id: the two meet on the folded
    # headword, the ordinary dictionary hop of the lemma card. Census
    # against the live catalogue (2026-12-26): 2,007 of the 2,319 folded
    # headwords are gold lemmas of `tamilex` (120,279 of 273,949 lemma
    # attestations); a further set of gold lemmas are inflected forms this
    # index lists under their lemma (annotation `forms`), which the
    # headword hop does not follow.
    class TamilexLexicon < Nabu::Adapter
      REPO_URL = "https://github.com/UHH-Tamilex/lexicon"
      SPARSE_PATHS = ["/lemmaindex.csv", "/*/*.xml"].freeze

      INDEX = "lemmaindex.csv"
      DICTIONARY_SLUG = "tamilex-lexicon"
      TITLE = "TAMILEX lexicon — the dictionary of the classical Tamil corpus (Universität Hamburg)"
      # Upstream's own tooling directories inside the article cone.
      TOOLING_DIRS = {
        "_src" => "the article template of upstream's build scripts",
        "new" => "the in-browser editor's blank example article"
      }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: DICTIONARY_SLUG,
        name: "TAMILEX lexicon — the dictionary in progress of the classical Tamil corpus",
        license: "CC BY 4.0 — the lexicon's Zenodo deposit \"UHH-Tamilex/lexicon: database\" " \
                 "(doi:10.5281/zenodo.15680637, 2025-06-17, a supplement to " \
                 "github.com/UHH-Tamilex/lexicon) states the licence \"cc-by-4.0\"; the " \
                 "repository carries no licence file",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "tamilex-lexicon",
        credit: "TAMILEX (Universität Hamburg) — the lexicon of Eva Wilden and the project of " \
                "the Academies' Programme; cite the articles' editors where used."
      )

      def self.manifest = MANIFEST

      # Entries, not passages (architecture §11).
      def self.content_kind = :dictionary

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        index = File.join(workdir, INDEX)
        return unless File.file?(index)

        yield Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{DICTIONARY_SLUG}:#{INDEX}", path: File.expand_path(index),
          metadata: { "dictionary" => DICTIONARY_SLUG, "articles" => articles(workdir).map(&:last) }
        )
      end

      def discovery_skips(workdir)
        notes = tooling_articles(workdir).map do |relative|
          "#{relative}: #{TOOLING_DIRS.fetch(relative.split('/').first)}"
        end
        index = File.join(workdir, INDEX)
        if File.file?(index)
          parser = TamilexLexiconParser.new
          parser.entries(index, articles: articles(workdir))
          notes.concat(parser.skips.map(&:note))
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        workdir = File.dirname(document_ref.path)
        document = Nabu::DictionaryDocument.new(slug: DICTIONARY_SLUG, language: TamilexLexiconParser::LANGUAGE,
                                                title: TITLE, canonical_path: document_ref.path)
        TamilexLexiconParser.new.entries(document_ref.path, articles: articles(workdir)).each do |entry|
          document << entry
        end
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "tamilex-lexicon: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # [absolute path, path relative to the workdir] for every article.
      def articles(workdir)
        article_paths(workdir).reject { |relative| TOOLING_DIRS.key?(relative.split("/").first) }
                              .map { |relative| [File.join(workdir, relative), relative] }
      end

      def tooling_articles(workdir)
        article_paths(workdir).select { |relative| TOOLING_DIRS.key?(relative.split("/").first) }
      end

      def article_paths(workdir)
        Dir.glob("*/*.xml", base: workdir).reject { |relative| relative.start_with?(".") }
                                          .map { |relative| relative.unicode_normalize(:nfc) }.sort
      end

      # Seam for tests (the house local-git pattern).
      def repo_url = REPO_URL
    end
  end
end
