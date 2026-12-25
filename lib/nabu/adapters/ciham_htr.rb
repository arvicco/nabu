# frozen_string_literal: true

require_relative "htr_ground_truth"
require_relative "source_read"

module Nabu
  module Adapters
    # The CIHAM-HTR sets (the GitHub organisation CIHAM-HTR of the CIHAM,
    # Lyon; data management Ariane Pinche, CNRS): git repositories of
    # hand-keyed transcriptions of medieval manuscripts made in eScriptorium
    # as ground truth for handwriting recognition, following the CREMMA
    # transcription guidelines (Pinche 2022, hal-03697382) and the SegmOnto
    # layout vocabulary: graphemic, abbreviations kept as signs. Two sets
    # begin before 1500 — Liber (Bersuire's French Livy and Trevet's Latin
    # commentary) and Fabliaux — sharing one layout, so one class carries
    # them and one thin subclass per repository owns its record and its
    # manuscript table.
    #
    # == Delivery grains (each tree at its default branch, censused 2026-12-25)
    #
    # data/<manuscript folder>/ holds, per page: the image (.jpg/.jpeg),
    # <stem>.mufichecker.xml (the ALTO v4 page as transcribed, the name
    # left by the MUFI character check) and, in Liber only,
    # <stem>.mufichecker.chocomufin.xml (the page after the CI's rewrite
    # through table.csv — a derived normalization; at this commit byte-equal
    # to its source). ACCEPTED: the .mufichecker.xml page. The fetch is a
    # sparse clone of README.md and data/*/*.xml minus the chocomufin
    # copies, so neither images nor derived copies are transferred; present
    # anyway, each is skipped by rule (counted, named). A folder the
    # manuscript table does not name, and a file of another kind, are
    # unrecognized. Repository root otherwise (htr-united.yml, CITATION.cff,
    # table.csv, LICENSE, badges, CI): not fetched, not read.
    #
    # == The manuscript table
    #
    # Each README carries a "Data List" table (shelfmark, Biblissima link,
    # pages, century, language, content …) whose rows name no data/
    # folder, so the table is transcribed per folder into the subclass's
    # MANUSCRIPTS, each value with the README cell it comes from.
    #
    # == Identity
    #
    # urn:nabu:<slug>:<folder folded to [a-z0-9-]>; pages in natural order
    # of their stems (".mufichecker" dropped); passages <page>.l<n> (the
    # HtrGroundTruth ALTO rule: n counts every TextLine of the page, an
    # empty line keeps its number and mints nothing).
    #
    # == Axes
    #
    # Dates: the README's century per manuscript — the copying date
    # (:structured, no class). Places: the holding library rides
    # shelfmark/repository/holding_place, never an origin; no origin is
    # stated. Language: per manuscript (the house rule of cremma-medieval:
    # a French copy of the 13th–14th c. rides fro, of the 15th frm). Kind:
    # the README's Content (metadata "works"), folded in config/kind_map.yml.
    class CihamHtr < HtrGroundTruth
      FORMAT = :alto
      SPARSE_PATHS = ["/README.md", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"].freeze
      DATA_DIR = "data"
      PAGE_SUFFIX = ".mufichecker.xml"
      DERIVED_SUFFIX = ".chocomufin.xml"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      ORG_URL = "https://github.com/CIHAM-HTR"

      TRANSCRIPTION = "keyed by hand, graphemic (CREMMA guidelines: abbreviations kept as signs), " \
                      "aligned to the page images in eScriptorium"

      BNF = "Bibliothèque nationale de France"

      def self.manifest = self::MANIFEST

      def self.repo_url = "#{ORG_URL}/#{self::REPO}"

      # A label as a citation segment, diacritics folded first
      # ("Français_1593__btv1b6000803p_307" → "francais-1593-btv1b6000803p-307").
      def self.page_key(label) = super(label.unicode_normalize(:nfd).gsub(/\p{Mn}/, ""))

      # A century as the README words it ("14th", "13") → the copying date.
      def self.century(number)
        dated(((number - 1) * 100) + 1, number * 100, "#{number}th")
      end

      # One manuscript of the table: +folder+ the data/ folder, the rest as
      # the README states it.
      def self.manuscript(folder:, shelfmark:, repository:, holding_place:, century:, language:, works:, extra:)
        Manuscript.new(
          key: page_key(folder), shelfmark: shelfmark, repository: repository, holding_place: holding_place,
          title: "#{shelfmark} — #{works.join('; ')}", works: works.freeze, date: self.century(century),
          language: language, extra: { "upstream_folder" => folder }.merge(extra).freeze
        )
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: self.class.repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      private

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        known = manuscripts(workdir).to_h { |m| [m.extra.fetch("upstream_folder"), m.key] }
        data = File.join(workdir, DATA_DIR)
        (File.directory?(data) ? Dir.children(data).sort : []).each do |name|
          dir = File.join(data, name)
          next unless File.directory?(dir)

          census_folder(dir, "#{DATA_DIR}/#{name}", known[Normalize.nfc(name)], pages, by_rule, strays)
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by { |page| self.class.natural_key(page.label) } },
                   by_rule: by_rule, strays: strays)
      end

      def census_folder(dir, prefix, key, pages, by_rule, strays)
        Dir.children(dir).sort.each do |name|
          rel = "#{prefix}/#{name}"
          if key.nil?
            strays << "#{rel}: not a folder of the manuscript table"
          elsif name.end_with?(DERIVED_SUFFIX)
            by_rule << "#{rel}: the CI's character-table rewrite of a page (derived, not the transcription)"
          elsif name.match?(IMAGE)
            by_rule << "#{rel}: page image (never ingested)"
          elsif name.end_with?(PAGE_SUFFIX)
            pages[key] << PageFile.new(label: Normalize.nfc(name.delete_suffix(PAGE_SUFFIX)),
                                       path: File.join(dir, name))
          else
            strays << "#{rel}: not an ALTO page"
          end
        end
      end

      def record_metadata = { "repository_url" => self.class.repo_url }
    end

    # Liber (ANR project Liber, 2021–2025, ANR-21-CE27-0008; CIHAM, Lyon):
    # Pierre Bersuire's French translation of Livy (made 1354–1359 for King
    # John II) in two BnF copies, and Nicholas Trevet's Latin commentary on
    # Livy in the two Lisbon volumes. Transcribers Davide Aruta, Martina
    # Lenzi, Armelle Le Huërou; project manager Marylène Possamaï; quality
    # control Ariane Pinche.
    #
    # == License (read first-hand 2026-12-25)
    #
    # README "## License : CC-BY 4.0"; htr-united.yml "license: - name:
    # CC-BY 4.0 url: https://creativecommons.org/licenses/by/4.0/";
    # CITATION.cff "license: CC-BY-4.0". The repository's LICENSE file is
    # the MIT licence ("Copyright (c) 2023 CIHAM-HTR … the Software") —
    # read as covering the repository's code; the data's own statement is
    # CC BY 4.0 → attribution.
    #
    # == Reconciliation (the full tree at main, commit c4d4d3e, 2026-12-25)
    #
    # htr-united.yml: 3,789 lines over 37 files. The tree: 37 pages in
    # 4 folders, 3,789 TextLines, 1 empty → 3,788 passages, 4 documents.
    # The README's table has three rows: its "Lisboa … 134-135" row covers
    # two folders, one per volume — two documents.
    class CihamLiber < CihamHtr
      REPO = "Liber"
      CITE = "Aruta, D., Lenzi, M., Le Huërou, A., Possamaï, M., & Pinche, A. (2023). Liber [Data set]. " \
             "https://github.com/CIHAM-HTR/Liber"
      MANIFEST = Nabu::SourceManifest.new(
        id: "ciham-liber",
        name: "CIHAM-HTR Liber — Bersuire's French Livy and Trevet's commentary, " \
              "manuscript transcriptions, 14th–15th c.",
        license: "CC BY 4.0 — README \"License : CC-BY 4.0\", htr-united.yml \"CC-BY 4.0\" " \
                 "(https://creativecommons.org/licenses/by/4.0/), CITATION.cff \"CC-BY-4.0\", read " \
                 "2026-12-25 (the repository's LICENSE file is MIT, for its code). Cite: #{CITE}. " \
                 "Page images not ingested.",
        license_class: "attribution", upstream_url: "#{ORG_URL}/#{REPO}", parser_family: "alto-escriptorium"
      )
      BERSUIRE = "Pierre Bersuire, French translation of Livy" # README Content "Pierre Bersuire's translation"
      TREVET = "Nicholas Trevet, commentary on Livy" # README Content "Nicolas Trevet Commentaries"
      LISBON = "Biblioteca Nacional de Portugal"

      MANUSCRIPTS = [
        # README: "Paris, BnF, NAF, 27401" · 14th · fro · Davide Aruta
        manuscript(folder: "BnF_Naf_27401", shelfmark: "Paris, BnF, NAF 27401", repository: BNF,
                   holding_place: "Paris", century: 14, language: "fro", works: [BERSUIRE],
                   extra: { "gallica" => "https://gallica.bnf.fr/ark:/12148/btv1b10532600x",
                            "biblissima" => "https://data.biblissima.fr/entity/Q68441",
                            "transcriber" => "Davide Aruta", "upstream_language" => "fro" }),
        # README: "Paris, BnF, fr. 263" · 15th · fro (upstream) → frm by the house rule · Martina Lenzi
        manuscript(folder: "BnF_fr_263", shelfmark: "Paris, BnF, fr. 263", repository: BNF,
                   holding_place: "Paris", century: 15, language: "frm", works: [BERSUIRE],
                   extra: { "gallica" => "https://gallica.bnf.fr/ark:/12148/btv1b8451118s",
                            "biblissima" => "https://data.biblissima.fr/w/Item:Q49920",
                            "transcriber" => "Martina Lenzi", "upstream_language" => "fro" }),
        # README: "Lisboa, Bibi. nac., mss illum., 134-135." · 15th · lat · Armelle Le Huërou — one
        # row for the two volumes, one folder each
        manuscript(folder: "Lisboa_bibl_nac_134", shelfmark: "Lisbon, Biblioteca Nacional de Portugal, IL. 134",
                   repository: LISBON, holding_place: "Lisbon", century: 15, language: "lat", works: [TREVET],
                   extra: { "biblissima" => "https://data.biblissima.fr/entity/Q309089",
                            "transcriber" => "Armelle Le Huërou", "upstream_language" => "lat" }),
        manuscript(folder: "Lisboa_bibl_nac_135", shelfmark: "Lisbon, Biblioteca Nacional de Portugal, IL. 135",
                   repository: LISBON, holding_place: "Lisbon", century: 15, language: "lat", works: [TREVET],
                   extra: { "biblissima" => "https://data.biblissima.fr/entity/Q309089",
                            "transcriber" => "Armelle Le Huërou", "upstream_language" => "lat" })
      ].freeze
    end

    # Fabliaux (a Biblissima+ project, ANR-21-ESRE-0005; CIHAM, Lyon;
    # project manager Corinne Pierreville; transcription, alignment and
    # quality control Ariane Pinche): five pages from each of five fabliau
    # manuscripts of the 13th–14th c., Old French verse.
    #
    # == License (read first-hand 2026-12-25)
    #
    # README "## License : CC-BY 4.0"; htr-united.yml "license: - name:
    # CC-BY 4.0 url: https://creativecommons.org/licenses/by/4.0/";
    # CITATION.cff "license: CC-BY-4.0". No LICENSE file → attribution.
    #
    # == Reconciliation (the full tree at master, commit 8df34b4, 2026-12-25)
    #
    # htr-united.yml: 2,070 lines over 25 files. The tree: 25 pages in
    # 5 folders, 2,070 TextLines, none empty → 2,070 passages, 5 documents.
    class CihamFabliaux < CihamHtr
      REPO = "Fabliaux"
      CITE = "Pinche, A., Pierreville, C. (2023). Fabliaux [Data set]. https://github.com/CIHAM-HTR/Fabliaux"
      MANIFEST = Nabu::SourceManifest.new(
        id: "ciham-fabliaux",
        name: "CIHAM-HTR Fabliaux — Old French fabliau manuscript transcriptions, 13th–14th c.",
        license: "CC BY 4.0 — README \"License : CC-BY 4.0\", htr-united.yml \"CC-BY 4.0\" " \
                 "(https://creativecommons.org/licenses/by/4.0/), CITATION.cff \"CC-BY-4.0\", read " \
                 "2026-12-25. Cite: #{CITE}. Page images not ingested.",
        license_class: "attribution", upstream_url: "#{ORG_URL}/#{REPO}", parser_family: "alto-escriptorium"
      )

      # Each row of the README's Data List (Shelfmark · Century · Content),
      # Type "Fabliau" throughout.
      MANUSCRIPTS = [
        manuscript(folder: "bnf_fr_837", shelfmark: "Paris, BnF, fr. 837", repository: BNF, holding_place: "Paris",
                   century: 13, language: "fro", works: ["Trois dames qui troverent un vit"],
                   extra: { "gallica" => "https://gallica.bnf.fr/ark:/12148/btv1b55013464t" }),
        manuscript(folder: "bnf_fr_1593", shelfmark: "Paris, BnF, fr. 1593", repository: BNF, holding_place: "Paris",
                   century: 13, language: "fro", works: ["Boivin de Provins"],
                   extra: { "gallica" => "https://gallica.bnf.fr/ark:/12148/btv1b6000803p" }),
        manuscript(folder: "bern_354", shelfmark: "Bern, Burgerbibliothek, Cod. 354",
                   repository: "Burgerbibliothek Bern",
                   holding_place: "Bern", century: 14, language: "fro", works: ["Berangier au long cul"],
                   extra: { "e_codices" => "https://www.e-codices.unifr.ch/fr/list/one/bbb/0354" }),
        manuscript(folder: "bnf_fr_25545", shelfmark: "Paris, BnF, fr. 25545", repository: BNF,
                   holding_place: "Paris", century: 14, language: "fro",
                   works: ["Une seule femme qui servoit cent chevaliers",
                           "De chevalier qui faisait parler cons et culz"],
                   extra: { "gallica" => "https://gallica.bnf.fr/ark:/12148/btv1b9063357q" }),
        # the folder is spelled "Mazzarine" upstream; the library is the Mazarine
        manuscript(folder: "bnf_Mazzarine_1553", shelfmark: "Paris, Bibliothèque Mazarine, 1553",
                   repository: "Bibliothèque Mazarine", holding_place: "Paris", century: 13, language: "fro",
                   works: ["Dou Maunier de Aleus"],
                   extra: { "gallica" => "https://gallica.bnf.fr/ark:/12148/btv1b8454669r" })
      ].freeze
    end
  end
end
