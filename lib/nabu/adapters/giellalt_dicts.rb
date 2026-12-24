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
    # Veps and Livvi (Olonets Karelian) — and, since 2026-12-24, those of
    # the Permic, Mordvin and Mari languages and of the Saami languages
    # (the REPOS table below, one shelf giellalt-<from>-<to> each):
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
    # The Permic, Mordvin, Mari and Saami pairs (23 + 22 repositories) all
    # run in upstream's direction (mode :native) under the shelf language of
    # their headword side: kpv, udm, myv, mdf, mhr, mrj, sme, sma, smj, smn,
    # sms, sjd — or fin, est, hun, deu, eng, rus, nob, swe where the
    # majority language heads the file. The -mul files (sma-mul, sms-mul)
    # translate into several languages, each tg carrying its own xml:lang.
    #
    # Left out: dict-fin-izh and dict-fin-olo (GitHub reports no licence —
    # NOASSERTION — and neither repository states one), dict-vro-est (no
    # licence file); likewise, read 2026-12-24, dict-fin-sms, dict-sjd-rus,
    # dict-sjd-mul, dict-sje-mul, dict-koi-kpv, dict-udm-kpv, dict-myv-eng
    # and dict-myv-est (NOASSERTION, no LICENSE file); dict-sme-spa,
    # dict-smj-nob, dict-smj-nob-x-habmer, dict-sme-fin-x-vest and
    # dict-fin-sme-x-vest serve no dictionary file in src/. Not yet taken:
    # the multilingual dict-kpv-mul, dict-kpv-mul-x-kokkonen, dict-mdf-mul
    # and dict-myv-mul.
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
    # by rule. In the repositories added 2026-12-24 inc/ is NOT taken (raw
    # incoming exports: dict-kpv-rus's two 19 MB fu-lab files are not
    # well-formed, dict-rus-kpv's is a translationless word list) and
    # src/meta.xml, the dictionary's site metadata, is skipped by rule.
    # Upstream advertises no counts; the census of 2026-12-23 read:
    #
    #   dict-lav-liv 15,522 <e> in 10 files → 11,165 Livonian keys
    #   dict-fin-liv 26,226 <e> in 14 files → 17,708 Livonian keys
    #   dict-vot-rus    987 <e> in 12 files
    #   dict-rus-vot    984 <e> in 12 files
    #   dict-rus-vep  2,191 <e> in  4 files
    #   dict-olo-rus 13,384 <e> in  6 files
    #   dict-rus-olo 17,750 <e> in 13 files
    #
    # and the census of 2026-12-24 (entries / src files, headwordless
    # skips where any): kpv-rus 32,502/14 · rus-kpv 42,719/5 · kpv-koi
    # 1,981/10 · kpv-udm 5,020/14 · udm-fin 17,183/20 · fin-udm 14,858/14 ·
    # est-udm 4,054/11 · hun-udm 5,271/15 · udm-hun 4,020/15 · myv-deu
    # 12,691/14 · deu-myv 16,924/13 · eng-myv 7,627/10 · est-myv 1,469/16 ·
    # mdf-rus 29,771/18 · rus-mdf 8,415/5 · rus-myv 26,729/11 · mdf-eng
    # 12,104/13 (2 headwordless) · mdf-myv 3,676/12 · myv-mdf 3,610/12 ·
    # mhr-rus 31,929/14 · mrj-rus 2,297/8 · mhr-mrj 5,253/13 · mrj-mhr
    # 5,131/13 — 295,234 entries in 290 files; sme-nob 46,027/28 · nob-sme
    # 27,707/20 · fin-sme 27,439/16 · fin-smn 19,709/19 · sma-fin 2,570/9 (1
    # headwordless) · sma-mul 16,398/24 · sma-sme 4,213/1 · sma-swe 7,134/9
    # · sme-eng 7,959/1 · sme-fin 42,533/21 · sme-sma 4,960/1 · sme-smj
    # 10,451/1 · sme-smn 9,344/1 · smj-sme 8,824/1 · smn-fin 22,676/19 ·
    # smn-sme 7,673/1 · sms-mul 32,449/19 · swe-sma 3,349/2 · nob-sma
    # 12,697/12 · nob-smj 12,272/3 · nob-sms 5,994/19 · sjd-sjt 84/1 —
    # 332,462 entries in 228 files.
    #
    # == License
    #
    # Every taken repository carries a LICENSE file with the CC BY 4.0
    # legal code ("Attribution 4.0 International"; each of the 45 added
    # repositories read 2026-12-24), and its README reads "The content is
    # licensed under the CC-BY-4.0 license." (dict-smj-nob-x-habmer, left
    # out, has the LICENSE file and no such README line). The olo-rus files keep an older in-file header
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
    # language code, resolved through the registry (liv, vot, olo; rus; the
    # Uralic codes above and the majority-language codes).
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
                                   title: "Russian–Livvi (Olonets Karelian) dictionary (GiellaLT)"),
        "dict-kpv-rus" => Spec.new(slug: "giellalt-kpv-rus", language: "kpv", mode: :native,
                                   equivalents_language: "rus", title: "Komi-Zyrian–Russian dictionary (GiellaLT)"),
        "dict-rus-kpv" => Spec.new(slug: "giellalt-rus-kpv", language: "rus", mode: :native,
                                   equivalents_language: "kpv", title: "Russian–Komi-Zyrian dictionary (GiellaLT)"),
        "dict-kpv-koi" => Spec.new(slug: "giellalt-kpv-koi", language: "kpv", mode: :native,
                                   equivalents_language: "koi",
                                   title: "Komi-Zyrian–Komi-Permyak dictionary (GiellaLT)"),
        "dict-kpv-udm" => Spec.new(slug: "giellalt-kpv-udm", language: "kpv", mode: :native,
                                   equivalents_language: "udm", title: "Komi-Zyrian–Udmurt dictionary (GiellaLT)"),
        "dict-udm-fin" => Spec.new(slug: "giellalt-udm-fin", language: "udm", mode: :native,
                                   equivalents_language: "fin", title: "Udmurt–Finnish dictionary (GiellaLT)"),
        "dict-fin-udm" => Spec.new(slug: "giellalt-fin-udm", language: "fin", mode: :native,
                                   equivalents_language: "udm", title: "Finnish–Udmurt dictionary (GiellaLT)"),
        "dict-est-udm" => Spec.new(slug: "giellalt-est-udm", language: "est", mode: :native,
                                   equivalents_language: "udm", title: "Estonian–Udmurt dictionary (GiellaLT)"),
        "dict-hun-udm" => Spec.new(slug: "giellalt-hun-udm", language: "hun", mode: :native,
                                   equivalents_language: "udm", title: "Hungarian–Udmurt dictionary (GiellaLT)"),
        "dict-udm-hun" => Spec.new(slug: "giellalt-udm-hun", language: "udm", mode: :native,
                                   equivalents_language: "hun", title: "Udmurt–Hungarian dictionary (GiellaLT)"),
        "dict-myv-deu" => Spec.new(slug: "giellalt-myv-deu", language: "myv", mode: :native,
                                   equivalents_language: "deu", title: "Erzya–German dictionary (GiellaLT)"),
        "dict-deu-myv" => Spec.new(slug: "giellalt-deu-myv", language: "deu", mode: :native,
                                   equivalents_language: "myv", title: "German–Erzya dictionary (GiellaLT)"),
        "dict-eng-myv" => Spec.new(slug: "giellalt-eng-myv", language: "eng", mode: :native,
                                   equivalents_language: "myv", title: "English–Erzya dictionary (GiellaLT)"),
        "dict-est-myv" => Spec.new(slug: "giellalt-est-myv", language: "est", mode: :native,
                                   equivalents_language: "myv", title: "Estonian–Erzya dictionary (GiellaLT)"),
        "dict-mdf-rus" => Spec.new(slug: "giellalt-mdf-rus", language: "mdf", mode: :native,
                                   equivalents_language: "rus", title: "Moksha–Russian dictionary (GiellaLT)"),
        "dict-rus-mdf" => Spec.new(slug: "giellalt-rus-mdf", language: "rus", mode: :native,
                                   equivalents_language: "mdf", title: "Russian–Moksha dictionary (GiellaLT)"),
        "dict-rus-myv" => Spec.new(slug: "giellalt-rus-myv", language: "rus", mode: :native,
                                   equivalents_language: "myv", title: "Russian–Erzya dictionary (GiellaLT)"),
        "dict-mdf-eng" => Spec.new(slug: "giellalt-mdf-eng", language: "mdf", mode: :native,
                                   equivalents_language: "eng", title: "Moksha–English dictionary (GiellaLT)"),
        "dict-mdf-myv" => Spec.new(slug: "giellalt-mdf-myv", language: "mdf", mode: :native,
                                   equivalents_language: "myv", title: "Moksha–Erzya dictionary (GiellaLT)"),
        "dict-myv-mdf" => Spec.new(slug: "giellalt-myv-mdf", language: "myv", mode: :native,
                                   equivalents_language: "mdf", title: "Erzya–Moksha dictionary (GiellaLT)"),
        "dict-mhr-rus" => Spec.new(slug: "giellalt-mhr-rus", language: "mhr", mode: :native,
                                   equivalents_language: "rus",
                                   title: "Eastern (Meadow) Mari–Russian dictionary (GiellaLT)"),
        "dict-mrj-rus" => Spec.new(slug: "giellalt-mrj-rus", language: "mrj", mode: :native,
                                   equivalents_language: "rus",
                                   title: "Western (Hill) Mari–Russian dictionary (GiellaLT)"),
        "dict-mhr-mrj" => Spec.new(slug: "giellalt-mhr-mrj", language: "mhr", mode: :native,
                                   equivalents_language: "mrj",
                                   title: "Eastern (Meadow) Mari–Western (Hill) Mari dictionary (GiellaLT)"),
        "dict-mrj-mhr" => Spec.new(slug: "giellalt-mrj-mhr", language: "mrj", mode: :native,
                                   equivalents_language: "mhr",
                                   title: "Western (Hill) Mari–Eastern (Meadow) Mari dictionary (GiellaLT)"),
        "dict-sme-nob" => Spec.new(slug: "giellalt-sme-nob", language: "sme", mode: :native,
                                   equivalents_language: "nob",
                                   title: "North Saami–Norwegian Bokmål dictionary (GiellaLT)"),
        "dict-nob-sme" => Spec.new(slug: "giellalt-nob-sme", language: "nob", mode: :native,
                                   equivalents_language: "sme",
                                   title: "Norwegian Bokmål–North Saami dictionary (GiellaLT)"),
        "dict-fin-sme" => Spec.new(slug: "giellalt-fin-sme", language: "fin", mode: :native,
                                   equivalents_language: "sme", title: "Finnish–North Saami dictionary (GiellaLT)"),
        "dict-fin-smn" => Spec.new(slug: "giellalt-fin-smn", language: "fin", mode: :native,
                                   equivalents_language: "smn", title: "Finnish–Inari Saami dictionary (GiellaLT)"),
        "dict-sma-fin" => Spec.new(slug: "giellalt-sma-fin", language: "sma", mode: :native,
                                   equivalents_language: "fin", title: "South Saami–Finnish dictionary (GiellaLT)"),
        "dict-sma-mul" => Spec.new(slug: "giellalt-sma-mul", language: "sma", mode: :native,
                                   equivalents_language: "mul",
                                   title: "South Saami dictionary with translations into several languages (GiellaLT)"),
        "dict-sma-sme" => Spec.new(slug: "giellalt-sma-sme", language: "sma", mode: :native,
                                   equivalents_language: "sme", title: "South Saami–North Saami dictionary (GiellaLT)"),
        "dict-sma-swe" => Spec.new(slug: "giellalt-sma-swe", language: "sma", mode: :native,
                                   equivalents_language: "swe", title: "South Saami–Swedish dictionary (GiellaLT)"),
        "dict-sme-eng" => Spec.new(slug: "giellalt-sme-eng", language: "sme", mode: :native,
                                   equivalents_language: "eng", title: "North Saami–English dictionary (GiellaLT)"),
        "dict-sme-fin" => Spec.new(slug: "giellalt-sme-fin", language: "sme", mode: :native,
                                   equivalents_language: "fin", title: "North Saami–Finnish dictionary (GiellaLT)"),
        "dict-sme-sma" => Spec.new(slug: "giellalt-sme-sma", language: "sme", mode: :native,
                                   equivalents_language: "sma", title: "North Saami–South Saami dictionary (GiellaLT)"),
        "dict-sme-smj" => Spec.new(slug: "giellalt-sme-smj", language: "sme", mode: :native,
                                   equivalents_language: "smj", title: "North Saami–Lule Saami dictionary (GiellaLT)"),
        "dict-sme-smn" => Spec.new(slug: "giellalt-sme-smn", language: "sme", mode: :native,
                                   equivalents_language: "smn", title: "North Saami–Inari Saami dictionary (GiellaLT)"),
        "dict-smj-sme" => Spec.new(slug: "giellalt-smj-sme", language: "smj", mode: :native,
                                   equivalents_language: "sme", title: "Lule Saami–North Saami dictionary (GiellaLT)"),
        "dict-smn-fin" => Spec.new(slug: "giellalt-smn-fin", language: "smn", mode: :native,
                                   equivalents_language: "fin", title: "Inari Saami–Finnish dictionary (GiellaLT)"),
        "dict-smn-sme" => Spec.new(slug: "giellalt-smn-sme", language: "smn", mode: :native,
                                   equivalents_language: "sme", title: "Inari Saami–North Saami dictionary (GiellaLT)"),
        "dict-sms-mul" => Spec.new(slug: "giellalt-sms-mul", language: "sms", mode: :native,
                                   equivalents_language: "mul",
                                   title: "Skolt Saami dictionary with translations into several languages (GiellaLT)"),
        "dict-swe-sma" => Spec.new(slug: "giellalt-swe-sma", language: "swe", mode: :native,
                                   equivalents_language: "sma", title: "Swedish–South Saami dictionary (GiellaLT)"),
        "dict-nob-sma" => Spec.new(slug: "giellalt-nob-sma", language: "nob", mode: :native,
                                   equivalents_language: "sma",
                                   title: "Norwegian Bokmål–South Saami dictionary (GiellaLT)"),
        "dict-nob-smj" => Spec.new(slug: "giellalt-nob-smj", language: "nob", mode: :native,
                                   equivalents_language: "smj",
                                   title: "Norwegian Bokmål–Lule Saami dictionary (GiellaLT)"),
        "dict-nob-sms" => Spec.new(slug: "giellalt-nob-sms", language: "nob", mode: :native,
                                   equivalents_language: "sms",
                                   title: "Norwegian Bokmål–Skolt Saami dictionary (GiellaLT)"),
        "dict-sjd-sjt" => Spec.new(slug: "giellalt-sjd-sjt", language: "sjd", mode: :native,
                                   equivalents_language: "sjt", title: "Kildin Saami–Ter Saami dictionary (GiellaLT)")
      }.freeze

      # The repositories whose inc/ is taken: dict-rus-vep keeps its whole
      # dictionary there, dict-rus-olo one file of sorted-in entries. In the
      # other repositories inc/ holds raw incoming exports (some not
      # well-formed, some translationless word lists) and stays unread.
      INC_TAKEN = %w[dict-lav-liv dict-fin-liv dict-vot-rus dict-rus-vot dict-rus-vep dict-olo-rus
                     dict-rus-olo].freeze
      META_FILE = "meta.xml"

      SPARSE = ["/src/*.xml", "/inc/*.xml", "/LICENSE", "/README.md", "/README"].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "GiellaLT dictionaries — Livonian, Votic, Veps, Livvi, Komi, Udmurt, Erzya, Moksha, Mari " \
              "and the Saami languages (UiT Giellatekno/Divvun)",
        license: "CC BY 4.0 — each repository's LICENSE file and README (\"The content is licensed " \
                 "under the CC-BY-4.0 license.\"), read 2026-12-23 and 2026-12-24; the olo-rus files also carry an " \
                 "older in-file CC BY 3.0 notice",
        license_class: "attribution",
        upstream_url: ORG_URL,
        parser_family: "giellalt-dict",
        credit: "GiellaLT (Giellatekno and Divvun, UiT The Arctic University of Norway) — work by AKU, " \
                "the Kone Foundation, Giellatekno and members of the language communities; the " \
                "Livonian files by Jack Rueter. Cite the repository of each dictionary."
      )

      def self.manifest = MANIFEST

      # The sparse cone of one repository: inc/ only where it is read.
      def self.sparse_for(repo) = INC_TAKEN.include?(repo) ? SPARSE : SPARSE - ["/inc/*.xml"]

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

      # src/ always (meta.xml, the site metadata, rejected by rule); inc/
      # only for the first seven repositories, whose inc/ holds entries.
      def files(workdir, repo)
        subs = INC_TAKEN.include?(repo) ? %w[src inc] : %w[src]
        subs.flat_map { |sub| Dir.glob(File.join(workdir, repo, sub, "*.xml")) }
            .reject { |path| File.basename(path) == META_FILE }.sort
      end

      def git_pulls(workdir, progress)
        repos.keys.to_h do |repo|
          [repo, Nabu::GitFetch.new(
            repo_url: repo_url_for(repo), dir: File.join(workdir, repo),
            attic_dir: File.join(workdir, ATTIC_DIRNAME, repo), progress: progress,
            sparse: self.class.sparse_for(repo)
          )]
        end
      end
    end
  end
end
