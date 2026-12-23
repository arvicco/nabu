# frozen_string_literal: true

require_relative "giellalt_xml_parser"

module Nabu
  module Adapters
    # The GiellaLT corpora — the public corpus repositories of GiellaLT
    # (Giellatekno at UiT The Arctic University of Norway and Divvun at the
    # Norwegian Sámi Parliament), one GitHub repository per language under
    # github.com/giellalt: running text in North, Inari, South, Lule, Skolt,
    # Kildin, Pite and Ume Sámi, Meänkieli (Tornedalen Finnish) and Kven,
    # converted by the project's own tooling into one XML format (the
    # giellalt-xml family). Mostly modern prose — Sámi parliament and state
    # pages, laws, news, school and church texts, fiction, theses — with
    # historical folders: the North Sámi Bible of 1895 (Friis orthography),
    # the New Testaments of 1840 and 1850, Leem's sermon of 1757, catechisms,
    # postils and hymnals of the 19th century and the newspapers
    # Muitalægje (1873–), Nuorttanaste and Sagai Muittalægje; the Lule Sámi
    # Låkkåmus samita of 1905–07; Borg's Inari tales of 1861; Halász's Pite
    # Sámi texts of 1893.
    #
    # == Roster (live enumeration of the org's corpus-* repos, 2026-12-23)
    #
    # Ten repositories, 23,217 converted XML files: corpus-sme 14,265 ·
    # corpus-smn 2,381 · corpus-sma 2,354 · corpus-smj 1,791 · corpus-sms
    # 1,279 · corpus-fkv 655 · corpus-fit 482 · corpus-sjd 4 · corpus-sje 3
    # · corpus-sju 3. OUT: corpus-vep, corpus-olo and corpus-vro, each of
    # which serves nothing but one re-wrapped Wikipedia dump (the rejected
    # grain below), and the closed corpora (private repositories, not
    # served).
    #
    # == Delivery grains (enumerated at fixture time, 2026-12-23)
    #
    # Each repository serves converted/ (the text, one XML file per
    # source file — THE document grain), analysed/ (the same files run
    # through the project's morphological analyser and disambiguator:
    # machine annotation, a possible future token layer), and in
    # corpus-sme also tmx/ (aligned translation memories),
    # goldstandard/ and correct-no-gs/ (spell-checker test material) and
    # stable/ (frozen test sets). The fetch is a SPARSE GitFetch of
    # /converted/ only; nothing else reaches canonical/. Inside converted/:
    # - SKIPPED BY RULE (counted in discovery_skips): converted/wikipedia/
    #   — a whole Wikipedia re-wrapped as one file (smnwiki, fitwiki; the
    #   Wikipedia's own CC BY-SA terms, not GiellaLT's corpus, and better
    #   taken from Wikipedia itself) — and converted/speccorp/ — the
    #   spell-checker test texts, whose paragraphs carry inline
    #   {error}€{correction} markup.
    # - Anything that is not an .xml file under converted/ is
    #   UNRECOGNIZED, never dropped silently.
    #
    # == Identity (FROZEN minting)
    #
    #   urn:nabu:giellalt-corpus:<lang>:<path under converted/, minus .xml>
    #     (…:sme:hist/bible/nt/58phmsme1895.sfm)
    #   passage: <urn>:<paragraph ordinal> (the parser note)
    #
    # The language segment is the repository's, so the urn never moves
    # when upstream re-tags a file.
    #
    # == Mining (the aggressive-mining law)
    #
    # The header carries: title, genre code, authors and translators
    # (names only; their birth data and the submitters' addresses are not
    # carried), the source language of a translation, the year, place,
    # publisher, collection, orthography (friis, leem, lonnrot …), the
    # conversion route (standard / ocr) and upstream's availability verdict
    # (free / license:standard), the original web address where it is one,
    # and the parallel-text languages. All ride document metadata. Dating:
    # the header's own four-digit <year> (the publication year of the
    # source, so the print year for the historical folders) projects on the
    # timeline's :year_key lane; a header without one is undated — file
    # names ("lakkamus_samita_3_1906") are not read for dates. Place: the
    # header's <place>, named, rare. Kind: metadata "corpus_genre" — the
    # top folder under converted/ (admin, bible, facta, ficti, laws, news,
    # science …), and for the historical folders hist/<next folder>
    # (hist/bible, hist/news, hist/ficti, hist_orig/ficti), folded in
    # config/kind_map.yml. A title-less header takes the file name.
    #
    # == License
    #
    # The repositories carry no licence file. GiellaLT's own documentation
    # (giellalt.github.io/ling/corpus_repositories.html, read 2026-12-23):
    # "The corpus is divided in a free part, where texts that we can
    # redistribute are gathered (essentially, texts in the public domain),
    # and a bound part, where we gather texts that we can’t redistribute."
    # The public repositories are the free part (the bound part is kept in
    # private repositories). Taken at face value as a redistribution
    # statement with credit → attribution. The per-file verdict rides
    # metadata "availability".
    #
    # == Reconciliation
    #
    # Expected on the full tree: 23,217 files = 23,213 documents + 4
    # skipped by rule (smnwiki, fitwiki and the two speccorp texts); files
    # with no non-empty paragraph quarantine as ParseError.
    class GiellaltCorpus < Nabu::Adapter
      SLUG = "giellalt-corpus"
      ORG_URL = "https://github.com/giellalt"
      URN_PREFIX = "urn:nabu:#{SLUG}:".freeze

      # repo → the language its documents are written in (the root
      # xml:lang wins when present; this is the fallback and the urn key).
      REPOS = {
        "corpus-sme" => "sme", "corpus-smn" => "smn", "corpus-sma" => "sma", "corpus-smj" => "smj",
        "corpus-sms" => "sms", "corpus-sjd" => "sjd", "corpus-sje" => "sje", "corpus-sju" => "sju",
        "corpus-fit" => "fit", "corpus-fkv" => "fkv"
      }.freeze

      CONVERTED = "converted"
      SPARSE = ["/#{CONVERTED}/"].freeze
      HISTORICAL = %w[hist hist_orig].freeze

      SKIP_RULES = [
        [%r{\A#{CONVERTED}/wikipedia/},
         "a Wikipedia dump re-wrapped as one file (the Wikipedia's own terms, not the corpus)"],
        [%r{\A#{CONVERTED}/speccorp/},
         "a spell-checker test text with inline error-correction markup"]
      ].freeze

      # Header keys the parser uses for its own work, never catalogued.
      PARSER_ONLY = %w[declared_languages].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "GiellaLT corpora — Sámi, Meänkieli and Kven text (Giellatekno and Divvun)",
        license: "Redistributable by GiellaLT's own statement: \"The corpus is divided in a free part, " \
                 "where texts that we can redistribute are gathered (essentially, texts in the public " \
                 "domain), and a bound part\" (giellalt.github.io/ling/corpus_repositories.html); the " \
                 "public repositories are the free part. No licence file in the repositories.",
        license_class: "attribution",
        upstream_url: ORG_URL,
        parser_family: "giellalt-xml",
        credit: "GiellaLT — Giellatekno (UiT The Arctic University of Norway) and Divvun (the " \
                "Norwegian Sámi Parliament), with the language communities who gave their texts."
      )

      def self.manifest = MANIFEST

      def self.upstream_repo_urls
        REPOS.keys.map { |repo| "#{ORG_URL}/#{repo}" }
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).each { |entry| yield entry[:ref] if entry[:ref] }
      end

      def discovery_skips(workdir)
        entries = census(workdir)
        skipped = entries.filter_map { |entry| entry[:skip] }
        unknown = entries.filter_map { |entry| entry[:unknown] }
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: skipped.size, unrecognized: unknown.size,
                                          notes: skipped + unknown)
      end

      def parse(document_ref)
        meta = document_ref.metadata
        parsed = parser.parse(document_ref.path, urn: document_ref.id, fallback_language: meta.fetch("language"))
        document = Nabu::Document.new(
          urn: document_ref.id, language: parsed.language,
          title: parsed.title || File.basename(document_ref.path, ".xml").sub(/\.[a-z]+\z/, ""),
          canonical_path: document_ref.path, metadata: document_metadata(meta, parsed.metadata)
        )
        parsed.passages.each do |row|
          document << Nabu::Passage.new(urn: row[:urn], language: row[:language], text: row[:text],
                                        sequence: document.size, annotations: row[:annotations])
        end
        raise ParseError, "#{document_ref.path}: no non-empty paragraph" if document.empty?

        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{SLUG} #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        pulls = git_pulls(workdir, progress)
        pulls.each_value(&:prepare!)
        guard_mass_deletion!(workdir, pulls.values.flat_map(&:doomed_paths), force: force)
        pulls.each_value(&:complete!)
        shas = pulls.transform_values(&:head_sha)
        Nabu::FetchReport.new(sha: shas.values.last, fetched_at: Time.now,
                              notes: fetch_notes(shas, pulls),
                              repos: shas.to_h { |repo, sha| [repo_url_for(repo), sha] })
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # Seams for tests (the house local-git pattern).
      def repos = REPOS

      def repo_url_for(repo) = "#{ORG_URL}/#{repo}"

      def parser
        @parser ||= GiellaltXmlParser.new
      end

      def git_pulls(workdir, progress)
        repos.keys.to_h do |repo|
          [repo, Nabu::GitFetch.new(
            repo_url: repo_url_for(repo), dir: File.join(workdir, repo),
            attic_dir: File.join(workdir, ATTIC_DIRNAME, repo), progress: progress, sparse: SPARSE
          )]
        end
      end

      def fetch_notes(shas, pulls)
        notes = shas.map { |repo, sha| "#{repo}=#{sha}" }.join(" ")
        atticked = pulls.values.sum { |pull| pull.atticked.size }
        atticked.positive? ? "#{notes} · atticked #{atticked} upstream-deleted file(s)" : notes
      end

      # One entry per file under each repo's converted/, in roster order:
      # { ref: } for a document, { skip: note } by rule, { unknown: note }.
      def census(workdir)
        repos.flat_map do |repo, language|
          base = File.join(workdir, repo)
          Dir.glob("#{CONVERTED}/**/*", base: base).sort.filter_map do |rel|
            next unless File.file?(File.join(base, rel))

            entry(repo, language, base, rel.unicode_normalize(:nfc))
          end
        end
      end

      def entry(repo, language, base, rel)
        rule = SKIP_RULES.find { |pattern, _| pattern.match?(rel) }
        return { skip: "#{repo}/#{rel}: #{rule[1]}" } if rule
        return { unknown: "#{repo}/#{rel}: not a converted XML file" } unless rel.end_with?(".xml")

        inner = rel.delete_prefix("#{CONVERTED}/").delete_suffix(".xml")
        { ref: Nabu::DocumentRef.new(
          source_id: SLUG, id: "#{URN_PREFIX}#{language}:#{inner}", path: File.expand_path(File.join(base, rel)),
          metadata: { "repo" => repo, "language" => language, "repo_path" => rel }
        ) }
      end

      def document_metadata(ref_meta, header)
        folders = File.dirname(ref_meta.fetch("repo_path")).split("/").drop(1)
        out = header.except(*PARSER_ONLY)
        out["repo"] = ref_meta.fetch("repo")
        out["subcorpus"] = folders.join("/") unless folders.empty?
        genre = HISTORICAL.include?(folders.first) && folders[1] ? folders.first(2).join("/") : folders.first
        out["corpus_genre"] = genre if genre
        out
      end
    end
  end
end
