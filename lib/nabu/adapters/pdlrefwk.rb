# frozen_string_literal: true

require_relative "lexicon_tei_parser"
require_relative "refwork_tei_parser"

module Nabu
  module Adapters
    # Perseus reference works (PerseusDL/canonical-pdlrefwk): the "Middle
    # Liddell" — Liddell and Scott, An Intermediate Greek-English Lexicon
    # (Oxford, 1889) — and William Smith's three classical dictionaries,
    # A Dictionary of Greek and Roman Antiquities (1890, ed. Smith, Wayte
    # and Marindin), Dictionary of Greek and Roman Geography (1854) and A
    # Dictionary of Greek and Roman Biography and Mythology (1848). One
    # clone, four dictionary shelves — the lexica adapter's shape (one
    # Perseus repo, several dictionaries), a separate source because it is
    # a separate repository (architecture §11).
    #
    # == Shelves, not documents
    #
    # Smith's dictionaries are English-language encyclopaedias, not
    # lexica: an article per headword (an institution, a place, a person),
    # pages long. The house models every headword-keyed reference work as
    # a dictionary shelf — Mahan Kosh, the encyclopaedic dictionary of
    # the Gurbani vocabulary, is the precedent — and that is what makes
    # an article findable by its headword (`nabu define Aediles`), with
    # the article text as the entry body and the bracketed "[See …]"
    # pointers as id-resolved crossrefs. As documents the articles would
    # be full-text searchable but unreachable by name. Stored language
    # eng: the articles are English prose and the headwords are the
    # English-usage (Latinised) forms of the names; tagging the shelves
    # lat or grc would hand their article openings to Latin/Greek gloss
    # lookups. The lect posture is the identity.
    #
    # The Middle Liddell is a Greek shelf (grc) on the lexicon-tei family:
    # PersDict P4 like LSJ, but <entry> elements, Unicode text under a
    # betacode @key, and base-word pointers as <etym><xr> (the parser's
    # entry_element / key_betacode / :xr options).
    #
    # == Upstream / grains (verified 2026-12-13, master 02768b0c)
    #
    # The repository (~111 MB as GitHub reports it) serves under data/:
    #   viaf66541464/001/…perseus-eng1.xml  Middle Liddell — ACCEPTED
    #   viaf88890045/001/….001.xml          Antiquities — ACCEPTED
    #   viaf88890045/002/….002.xml          Geography — ACCEPTED
    #   viaf88890045/003/….perseus-eng1.xml Biography — ACCEPTED
    #   viaf32364342/001/….001.xml          Zoëga's Old Icelandic dictionary
    #     — REJECTED by rule: the library's zoega shelf already carries
    #     this book (from the stscoundrel JSON edition).
    #   viaf39744457/001/….perseus-eng1.xml Allen and Greenough's New Latin
    #     Grammar — REJECTED by rule: a grammar, not a headword-keyed work.
    # The __cts__.xml catalog stubs and readme files are metadata. The
    # README's viaf66541464.001.perseus-eng2.xml is gone upstream
    # ("removed … as this file appeared older than perseus-eng1 and did
    # not validate").
    #
    # == Census (dry parse of the full files, 2026-12-13)
    #
    # Middle Liddell 36,491 entries (30,677 main + 5,814 compound-verb
    # "cv" entries) = every <entry> of the file. Antiquities 3,404 = 3,409
    # entry divs − 5 numbered-sense divs folded into their 3 articles.
    # Geography 10,292 = every entry div (its 1,302 subentry divisions stay
    # in their articles). Biography 19,893 = every entry div (432 of them
    # nested persons, split). Upstream states no article totals; the
    # Perseus catalog lists the works, not their counts. Declared coarse:
    # about 150 short Greek runs in the Smith files carry no language tag
    # and stay in betacode as printed upstream ("(*Qe/os)"); five entity
    # names with no standard meaning (&c; &D; &brevemacr; &macrbreve; in
    # the Antiquities, &c; once in the Geography) keep the file's own
    # "[name]" placeholder form (NamedEntities).
    #
    # == License
    #
    # README and data/readme.md, verbatim: "these texts may be freely
    # distributed under a CC BY-SA 4.0 license, subject to the following
    # restrictions: You credit Perseus … You leave this availability
    # statement intact … You offer Perseus any modifications you make";
    # the repository licence is CC-BY-SA-4.0 → license_class
    # "attribution", the lexica class.
    class Pdlrefwk < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "pdlrefwk",
        name: "Perseus reference works — Middle Liddell + Smith's Antiquities, Geography and Biography",
        license: "CC BY-SA 4.0 (credit Perseus Digital Library; data from github.com/PerseusDL/canonical-pdlrefwk)",
        license_class: "attribution",
        upstream_url: "https://github.com/PerseusDL/canonical-pdlrefwk",
        parser_family: "lexicon-tei"
      )

      DICTIONARIES = {
        "middle-liddell" => {
          title: "An Intermediate Greek-English Lexicon (Liddell and Scott 1889)", language: "grc",
          path: "data/viaf66541464/001/viaf66541464.001.perseus-eng1.xml", family: :lexicon
        },
        "smith-antiquities" => {
          title: "A Dictionary of Greek and Roman Antiquities (Smith, Wayte and Marindin 1890)", language: "eng",
          path: "data/viaf88890045/001/viaf88890045.001.xml", family: :refwork, nested: :fold
        },
        "smith-geography" => {
          title: "Dictionary of Greek and Roman Geography (Smith 1854)", language: "eng",
          path: "data/viaf88890045/002/viaf88890045.002.xml", family: :refwork, nested: :split
        },
        "smith-biography" => {
          title: "A Dictionary of Greek and Roman Biography and Mythology (Smith 1848)", language: "eng",
          path: "data/viaf88890045/003/viaf88890045.003.perseus-eng1.xml", family: :refwork, nested: :split
        }
      }.freeze

      REJECTED = {
        "data/viaf32364342/001/viaf32364342.001.xml" =>
          "Zoëga's Old Icelandic dictionary, already held as the zoega shelf",
        "data/viaf39744457/001/viaf39744457.001.perseus-eng1.xml" =>
          "Allen and Greenough's New Latin Grammar — a grammar, not a headword-keyed reference work"
      }.freeze

      def self.manifest
        MANIFEST
      end

      def self.content_kind = :dictionary

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        DICTIONARIES.sort.each do |slug, config|
          path = File.join(workdir, config.fetch(:path))
          next unless File.file?(path)

          yield Nabu::DocumentRef.new(
            source_id: manifest.id, id: "pdlrefwk:#{slug}:#{File.basename(path)}",
            path: File.expand_path(path), metadata: { "dictionary" => slug }
          )
        end
      end

      def discovery_skips(workdir)
        present = REJECTED.select { |rel, _| File.file?(File.join(workdir, rel)) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: present.size,
          notes: present.map { |rel, why| "#{rel}: skipped by rule — #{why}" }
        )
      end

      def parse(document_ref)
        slug = document_ref.metadata.fetch("dictionary")
        config = DICTIONARIES.fetch(slug)
        document = Nabu::DictionaryDocument.new(
          slug: slug, language: config.fetch(:language), title: config.fetch(:title),
          canonical_path: document_ref.path
        )
        entries(document_ref.path, config).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "pdlrefwk: #{document_ref.id}: #{e.message}"
      end

      private

      def entries(path, config)
        if config.fetch(:family) == :lexicon
          LexiconTeiParser.new.entries(path, language: config.fetch(:language), entry_element: "entry",
                                             key_betacode: true, etym: :xr)
        else
          RefworkTeiParser.new(language: config.fetch(:language), nested: config.fetch(:nested)).entries(path)
        end
      end

      def repo_url
        manifest.upstream_url
      end
    end
  end
end
