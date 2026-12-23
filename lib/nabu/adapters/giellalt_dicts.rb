# frozen_string_literal: true

require_relative "giellalt_dict_parser"

module Nabu
  module Adapters
    # The GiellaLT dictionaries (UiT The Arctic University of Norway's
    # Giellatekno and Divvun groups, github.com/giellalt): bilingual
    # dictionary sources kept one repository per language pair
    # (`dict-<from>-<to>`), the material behind sátni.org and the NDS
    # dictionaries. This adapter takes the pairs of the small Finnic
    # languages — the library's first dictionaries of Livonian, Votic,
    # Veps and Livvi (Olonets Karelian):
    #
    #   dict-lav-liv  Latvian → Livonian      shelf giellalt-lav-liv  liv (keyed by the Livonian word)
    #   dict-fin-liv  Finnish → Livonian      shelf giellalt-fin-liv  liv (keyed by the Livonian word)
    #   dict-vot-rus  Votic → Russian         shelf giellalt-vot-rus  vot
    #   dict-rus-vot  Russian → Votic         shelf giellalt-rus-vot  rus
    #   dict-rus-vep  Russian → Veps          shelf giellalt-rus-vep  rus
    #   dict-olo-rus  Livvi → Russian         shelf giellalt-olo-rus  olo
    #   dict-rus-olo  Russian → Livvi         shelf giellalt-rus-olo  rus
    #
    # The two Livonian files are keyed by their Livonian side (see
    # GiellaltDictParser, mode :invert — their README says they were
    # generated from the Livonian stem lexicon). The Russian-headed files
    # stay in upstream's direction under shelf language rus: their
    # translations are prose with inflection notes ("joks|ta (-eb, -i)"),
    # not lemmas a key could be cut from without rewriting upstream.
    #
    # Left out: dict-fin-izh and dict-fin-olo (GitHub reports no licence —
    # NOASSERTION — and neither repository states one), dict-vro-est (no
    # licence file). The other GiellaLT pairs (Saami, Permic, Mari,
    # Mordvin) are rows in the REPOS table away: the parser family is
    # pair-agnostic.
    #
    # == Delivery grains (census 2026-12-23)
    #
    # Each repository serves src/*.xml (one file per part of speech —
    # N, V, A, Adv … or nouns_lavliv, verbs_lavliv …), dict-rus-vep its
    # files under inc/, dict-rus-olo one more under inc/
    # (misc_incoming_rusolo.xml: real entries awaiting sorting — taken).
    # A file is the document; an <e> the entry. Not taken: dtd/ (the
    # schema), docs/, .github/ tooling, the README/LICENSE (fetched for
    # the record, not parsed). Entries with an empty headword are skipped
    # by rule. Upstream advertises no counts; the census of 2026-12-23
    # read:
    #
    #   dict-lav-liv 15,522 <e> in 10 files → 11,165 Livonian keys
    #   dict-fin-liv 26,226 <e> in 14 files → 17,708 Livonian keys
    #   dict-vot-rus    987 <e> in 12 files
    #   dict-rus-vot    984 <e> in 12 files
    #   dict-rus-vep  2,191 <e> in  4 files
    #   dict-olo-rus 13,384 <e> in  6 files
    #   dict-rus-olo 17,750 <e> in 13 files
    #
    # == License
    #
    # Every taken repository carries a LICENSE file with the CC BY 4.0
    # legal code, and its README reads "The content is licensed under the
    # CC-BY-4.0 license." The olo-rus files keep an older in-file header
    # ("made available under a Creative Commons Attribution license …
    # by/3.0/no"); both are attribution licences. Credit: "Work by AKU,
    # Kone foundation, Giellatekno at UiT and members of the language
    # communities" (the olo-rus header), and Jack Rueter for the Livonian
    # files.
    #
    # == Axes
    #
    # Dictionaries carry no document dates or places; the shelves are
    # modern lexicography (2010s–2020s). The lect of each shelf is its
    # language code, resolved through the registry (liv, vot, olo; rus).
    class GiellaltDicts < Nabu::Adapter
      SLUG = "giellalt-dicts"
      ORG_URL = "https://github.com/giellalt"

      Spec = GiellaltDictParser::Spec

      REPOS = {
        "dict-lav-liv" => Spec.new(slug: "giellalt-lav-liv", language: "liv", mode: :invert,
                                   equivalents_language: "lav",
                                   title: "Latvian–Livonian dictionary (GiellaLT), by the Livonian word"),
        "dict-fin-liv" => Spec.new(slug: "giellalt-fin-liv", language: "liv", mode: :invert,
                                   equivalents_language: "fin",
                                   title: "Finnish–Livonian dictionary (GiellaLT), by the Livonian word"),
        "dict-vot-rus" => Spec.new(slug: "giellalt-vot-rus", language: "vot", mode: :native,
                                   equivalents_language: "rus", title: "Votic–Russian dictionary (GiellaLT)"),
        "dict-rus-vot" => Spec.new(slug: "giellalt-rus-vot", language: "rus", mode: :native,
                                   equivalents_language: "vot", title: "Russian–Votic dictionary (GiellaLT)"),
        "dict-rus-vep" => Spec.new(slug: "giellalt-rus-vep", language: "rus", mode: :native,
                                   equivalents_language: "vep", title: "Russian–Veps dictionary (GiellaLT)"),
        "dict-olo-rus" => Spec.new(slug: "giellalt-olo-rus", language: "olo", mode: :native,
                                   equivalents_language: "rus",
                                   title: "Livvi (Olonets Karelian)–Russian dictionary (GiellaLT)"),
        "dict-rus-olo" => Spec.new(slug: "giellalt-rus-olo", language: "rus", mode: :native,
                                   equivalents_language: "olo",
                                   title: "Russian–Livvi (Olonets Karelian) dictionary (GiellaLT)")
      }.freeze

      SPARSE = ["/src/*.xml", "/inc/*.xml", "/LICENSE", "/README.md", "/README"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "GiellaLT dictionaries — Livonian, Votic, Veps and Livvi (UiT Giellatekno/Divvun)",
        license: "CC BY 4.0 — each repository's LICENSE file and README (\"The content is licensed " \
                 "under the CC-BY-4.0 license.\"), read 2026-12-23; the olo-rus files also carry an " \
                 "older in-file CC BY 3.0 notice",
        license_class: "attribution",
        upstream_url: ORG_URL,
        parser_family: "giellalt-dict",
        credit: "GiellaLT (Giellatekno and Divvun, UiT The Arctic University of Norway) — work by AKU, " \
                "the Kone Foundation, Giellatekno and members of the language communities; the " \
                "Livonian files by Jack Rueter. Cite the repository of each dictionary."
      )

      def self.manifest = MANIFEST

      def self.content_kind = :dictionary

      def self.upstream_repo_urls = REPOS.keys.map { |repo| "#{ORG_URL}/#{repo}" }

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        repos.each_key do |repo|
          files(workdir, repo).each do |path|
            yield Nabu::DocumentRef.new(
              source_id: SLUG, id: "#{repos.fetch(repo).slug}:#{File.basename(path, '.xml')}",
              path: File.expand_path(path),
              metadata: { "dictionary" => repos.fetch(repo).slug, "repo" => repo }
            )
          end
        end
      end

      # Entries with no headword text are skipped by rule and counted here.
      def discovery_skips(workdir)
        notes = repos.each_key.flat_map do |repo|
          files(workdir, repo).filter_map do |path|
            count = GiellaltDictParser.headwordless(path)
            "#{repo}/#{File.basename(path)}: #{count} entr#{count == 1 ? 'y' : 'ies'} without a headword" \
              if count.positive?
          end
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: notes.size, unrecognized: 0, notes: notes)
      end

      def parse(document_ref)
        repo = document_ref.metadata.fetch("repo")
        GiellaltDictParser.new.parse(document_ref.path, spec: repos.fetch(repo))
      rescue Nabu::ValidationError, Normalize::EncodingError => e
        raise Nabu::ParseError, "#{SLUG}: #{document_ref.id}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        pulls = git_pulls(workdir, progress)
        pulls.each_value(&:prepare!)
        guard_mass_deletion!(workdir, pulls.values.flat_map(&:doomed_paths), force: force)
        pulls.each_value(&:complete!)
        shas = pulls.transform_values(&:head_sha)
        Nabu::FetchReport.new(sha: shas.values.last, fetched_at: Time.now,
                              notes: shas.map { |repo, sha| "#{repo}=#{sha}" }.join(" "),
                              repos: shas.to_h { |repo, sha| [repo_url_for(repo), sha] })
      rescue Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # Seams for tests (the house local-git pattern).
      def repos = REPOS

      def repo_url_for(repo) = "#{ORG_URL}/#{repo}"

      def files(workdir, repo)
        %w[src inc].flat_map { |sub| Dir.glob(File.join(workdir, repo, sub, "*.xml")) }.sort
      end

      def git_pulls(workdir, progress)
        repos.keys.to_h do |repo|
          [repo, Nabu::GitFetch.new(
            repo_url: repo_url_for(repo), dir: File.join(workdir, repo),
            attic_dir: File.join(workdir, ATTIC_DIRNAME, repo), progress: progress, sparse: SPARSE
          )]
        end
      end
    end
  end
end
