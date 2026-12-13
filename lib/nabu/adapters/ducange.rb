# frozen_string_literal: true

require_relative "ducange_tei_parser"

module Nabu
  module Adapters
    # Du Cange: Charles du Fresne, sieur du Cange, et al., Glossarium
    # mediae et infimae latinitatis, éd. augm. (Niort: L. Favre,
    # 1883–1887, 10 vols) — the dictionary of medieval Latin, its
    # articles layered from Du Cange's 1678 Glossarium, the Benedictines
    # of Saint-Maur (1733–1736), Carpentier's Supplementum (1766),
    # Henschel (1840–1850) and Favre's own additions. The École nationale
    # des chartes TEI (the edition served at ducange.enc.sorbonne.fr),
    # two dictionary shelves:
    #
    # - "ducange" (lat) — the Latin glossarium, one document per letter
    #   file. Headwords are the Latin of the medieval centuries; the lect
    #   claim lat:med rides config/lect_overrides.yml.
    # - "ducange-fr" (fro) — the Glossaire français (Carpentier's glossary
    #   of the French words cited in the Glossarium, with Henschel's
    #   additions; the Favre edition's closing volume). Its headwords are
    #   Old (and some Middle) French and its articles are French, a
    #   different language and lookup surface from the Latin, so it is its
    #   own shelf; its "Gl. <ref>" pointers land on the Latin shelf
    #   (cross-dictionary crossrefs, same source).
    #
    # == Upstream / grains (verified 2026-12-13)
    #
    # github.com/cceh/kosh_data (last push 2023-05-09), directory
    # ducange/: A.xml … Z.xml (24 letter files — no J, no U — 91 MB) and
    # glossaire.tei (7.5 MB), all TAKEN; .kosh (the Kosh dataset config,
    # whose file list omits W.xml) and the two Kosh field mappings
    # (ducange_mapping.json, ducange_fr_mapping.json) are apparatus,
    # REJECTED by rule. The repository holds five other dictionaries
    # (de_alcedo, hiztegibatua, hoenig, tunico, wordnet_en): fetch is the
    # sparse GitFetch recipe (the aed precedent), cone ducange/ + the
    # README, so a sync transfers only this dictionary.
    #
    # == Reconciliation (dry parse of the full files, 2026-12-13)
    #
    # 90,388 Latin articles over the 24 letter files (A 10,448 · B 5,144 ·
    # C 11,938 · D 4,024 · E 3,530 · F 4,466 · G 3,139 · H 1,794 ·
    # I 4,014 · K 235 · L 3,063 · M 5,733 · N 1,150 · O 1,440 · P 8,207 ·
    # Q 749 · R 4,235 · S 8,679 · T 4,391 · V 3,142 · W 413 · X 37 · Y 132 ·
    # Z 285) + 24,223 Glossaire articles = 114,611 entries, 0 errored. Every
    # xml:id unique across the letter files. Upstream advertises no total
    # in the files or the repository; the print is described as "90,000
    # entries" — the measured 90,388 matches. One <entry> in P.xml sits in
    # an XML comment (an ENC editor's deletion) and is not an article.
    # Layers at census (entry @rend): benedictin 34,875 · carpentier
    # 26,411 · ducange 22,980 · favre 5,053 · henschel 1,069; Glossaire
    # carpentier 20,032 · henschel 4,191.
    #
    # == Licence
    #
    # Every letter file's teiHeader <availability status="restricted">,
    # verbatim: "L'École nationale des chartes met à disposition cette
    # ressource électronique structurée … selon les termes de la licence
    # Creative Commons : « Paternité - Pas d'Utilisation Commerciale - Pas
    # de Modification ; 2.0 France »" (CC BY-NC-ND 2.0 FR), asking any
    # derived publication to carry a link to the resource's permanent
    # address (ducange.enc.sorbonne.fr), the date of the source file and
    # the ENC's names. glossaire.tei carries an empty header; it is the
    # same ENC edition and is held under the same terms. The repository
    # has no licence file. → license_class "nc", the house class for
    # NC-ND text (e84000, pedecerto): stored verbatim, never altered
    # (canonical means canonical answers "Pas de Modification"). The
    # 1883–1887 print is public domain.
    class Ducange < Nabu::Adapter
      MANIFEST = Nabu::SourceManifest.new(
        id: "ducange",
        name: "Du Cange, Glossarium mediae et infimae latinitatis (École nationale des chartes TEI)",
        license: "CC BY-NC-ND 2.0 FR (verbatim teiHeader: \"selon les termes de la licence Creative " \
                 "Commons : « Paternité - Pas d'Utilisation Commerciale - Pas de Modification ; 2.0 " \
                 "France »\"); credit: École nationale des chartes, http://ducange.enc.sorbonne.fr/ " \
                 "(data via github.com/cceh/kosh_data); the 1883–1887 Favre print is public domain",
        license_class: "nc",
        upstream_url: "https://github.com/cceh/kosh_data",
        parser_family: "ducange-tei"
      )

      SPARSE_PATHS = ["/ducange/", "/README.md"].freeze
      DIR = "ducange"
      LATIN_SLUG = "ducange"
      FRENCH_SLUG = "ducange-fr"
      GLOSSAIRE = "glossaire.tei"
      DICTIONARIES = {
        LATIN_SLUG => { language: "lat", base_layer: "ducange",
                        title: "Glossarium mediae et infimae latinitatis (Du Cange, éd. Favre 1883–1887)" },
        FRENCH_SLUG => { language: "fro", base_layer: "carpentier",
                         title: "Glossaire français (Du Cange, Glossarium, éd. Favre 1883–1887) — Old French" }
      }.freeze
      REJECTED_FILES = {
        ".kosh" => "the Kosh search-engine dataset config, not dictionary content",
        "ducange_mapping.json" => "a Kosh Elasticsearch field mapping, not dictionary content",
        "ducange_fr_mapping.json" => "a Kosh Elasticsearch field mapping, not dictionary content"
      }.freeze

      def self.manifest = MANIFEST

      # Entries, not passages — SyncRunner/Rebuild load through
      # Store::DictionaryLoader (architecture §11).
      def self.content_kind = :dictionary

      # The letter files in letter order, then the Glossaire.
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        dir = File.join(workdir, DIR)
        Dir.glob(File.join(dir, "[A-Z].xml")).each do |path|
          yield ref(path, LATIN_SLUG)
        end
        glossaire = File.join(dir, GLOSSAIRE)
        yield ref(glossaire, FRENCH_SLUG) if File.file?(glossaire)
      end

      def discovery_skips(workdir)
        present = REJECTED_FILES.select { |name, _| File.file?(File.join(workdir, DIR, name)) }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: present.size,
          notes: present.map { |name, why| "#{DIR}/#{name}: skipped by rule — #{why}" }
        )
      end

      def parse(document_ref)
        slug = document_ref.metadata.fetch("dictionary")
        config = DICTIONARIES.fetch(slug)
        document = Nabu::DictionaryDocument.new(
          slug: slug, language: config.fetch(:language), title: config.fetch(:title),
          canonical_path: document_ref.path
        )
        parser(slug, config).entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "ducange: #{document_ref.id}: #{e.message}"
      end

      # Sparse clone of the multi-dictionary repo, cone ducange/ (class note).
      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      # Split out so fetch tests can point a singleton at a local git tmpdir.
      def repo_url = manifest.upstream_url

      def parser(slug, config)
        DucangeTeiParser.new(language: config.fetch(:language), base_layer: config.fetch(:base_layer),
                             latin_dictionary: slug == LATIN_SLUG ? nil : LATIN_SLUG)
      end

      def ref(path, slug)
        Nabu::DocumentRef.new(
          source_id: manifest.id, id: "#{slug}:#{File.basename(path)}",
          path: File.expand_path(path), metadata: { "dictionary" => slug }
        )
      end
    end
  end
end
