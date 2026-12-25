# frozen_string_literal: true

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # cremma-medieval — CREMMA Medieval (CremmaLab, ed. Ariane Pinche,
    # École nationale des chartes; funded by the DIM MAP), the
    # git repository github.com/HTR-United/cremma-medieval: page-by-page
    # transcriptions of fourteen Old and Middle French manuscripts of the
    # 13th–15th centuries, keyed by hand and aligned to the page images in
    # eScriptorium as ground truth for handwriting recognition — saints'
    # lives (Wauchier de Denain's Seint Confessor, Jerome, Lambert), the
    # Chanson d'Otinel in two witnesses, the Image du monde, a bestiary,
    # the Sept Sages, the trouvère songbook of the Manuscrit du Roi, the
    # Enseignement des princes, the Pèlerinage de mademoiselle Sapience,
    # the Examens moraux and an Énéide in verse.
    #
    # == What the text is (the README, read first-hand 2026-12-24)
    #
    # "We chose a graphemic transcription method, following D. Stutzmann
    # definitions …, to have a sign in the image corresponding to a sign in
    # our text: all the abbreviations are kept, and u/v or i/j are not
    # distinguished. The spaces in the dataset are not homogeneously
    # represented, sometimes transcriptions reproduce the manuscript
    # spacing while others use lexical spaces." Keyed by hand (htr-united
    # automatically-aligned: false), mostly from existing transcriptions
    # of the projects the README names. The lines are taken as given —
    # abbreviation marks (q̃, ꝑ, ⁊, MUFI signs) and all — NFC at the
    # boundary.
    #
    # == Delivery grains (the git tree at main, censused 2026-12-24)
    #
    # data/<manuscript folder>/ holds, per page image: <stem>.jpg|.png (the
    # image, 227 + 52 files, ~930 MB), <stem>.xml (the ALTO v4 page as
    # transcribed, 279 files) and <stem>.chocomufin.xml (the same page after
    # the repository's CI rewrote every character through table.csv —
    # ꝗ̄ → q̃, ; → : … — a derived normalization, 279 files). ACCEPTED: the
    # plain .xml (the transcribers' own characters). The fetch is a sparse
    # git clone whose cone is data/*/*.xml minus the chocomufin files, so
    # neither images nor the derived copies are ever transferred; if one is
    # present in the tree it is skipped by rule (counted, named). The
    # repository root (README, table.csv, the CremmaLab keyboard, the CI
    # scripts, the htr-united.yml) is not in the cone. A file in data/ of
    # an unknown folder, or of another extension, is unrecognized.
    #
    # == Identity: document = manuscript, passage = line
    #
    # urn:nabu:cremma-medieval:<folder, lowercased, _ → ->; pages in
    # natural order of their file stems (the folio or the BnF Gallica view
    # number); passages <page>.l<n> (the HtrGroundTruth ALTO rule).
    #
    # == Reconciliation (the full tree at main through this adapter, 2026-12-24)
    #
    # 14 folders → 14 documents; 279 pages; 22,848 TextLines − 5 empty =
    # 22,843 passages. The repository's htr-united.yml advertises 22,848
    # lines, 279 files and 1,851 regions — all three exact. The README's
    # corpus table (state 2022-07-01) sums 22,662 lines over sixteen rows;
    # it predates the current tree and lists fr. 25516, which has no folder.
    #
    # == Axes
    #
    # Dates: the README's corpus table gives each manuscript's century
    # ("13th", "14th", "15th") — the copying date, :structured, no class.
    # Places: the holding library rides shelfmark/repository/holding_place,
    # never an origin; no origin is stated. Language: fro for the 13th and
    # 14th centuries, frm for the 15th (the registry's bands, fro 842–1330
    # and frm 1330–1600: a century that opens at or after the seam is frm,
    # one that straddles it rides the ancestor fro; the copy's date dates
    # the copy's language). Kind: the
    # manuscript's work, folded through config/kind_map.yml.
    #
    # Where the README disagrees with the tree, the tree stands: the
    # Arsenal 3516 folder transcribes the Image du monde (its first page:
    # "l livre de clergie en romans qⁱ est apelé lymage dou mō[de]"), not
    # the bestiary the README's list names; the 17229 pages open "ci
    # ꝯmence lauie .S'. lambert" (the README lists a life of Jerome); the
    # Sept Sages folder is fr. 22549 (the README's list says fr. 22550);
    # fr. 25516 (Beuve de Hantone, in the README's list and table) has no
    # folder in the tree.
    #
    # == License (read first-hand 2026-12-24)
    #
    # README: "Models and data are under a Creative Commons Licence CC-BY
    # 4.0."; the repository's htr-united.yml: CC-BY 4.0
    # (https://creativecommons.org/licenses/by/4.0/) → attribution. Cite:
    # Pinche, Ariane (2022), Cremma Medieval, doi:10.5281/zenodo.5235185.
    class CremmaMedieval < HtrGroundTruth
      FORMAT = :alto
      REPO_URL = "https://github.com/HTR-United/cremma-medieval"
      DOI = "10.5281/zenodo.5235185"
      # The sparse cone: the transcribed pages only — never the images or
      # the CI's character-harmonized copies.
      SPARSE_PATHS = ["/data/*/*.xml", "!/data/*/*.chocomufin.xml"].freeze
      DATA_DIR = "data"
      DERIVED_SUFFIX = ".chocomufin.xml"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i

      TRANSCRIPTION = "keyed by hand, graphemic (abbreviations kept, u/v and i/j not distinguished, " \
                      "spacing not homogeneous), aligned to the page images in eScriptorium"

      BNF = "Bibliothèque nationale de France"
      C13 = dated(1201, 1300, "13th")
      C14 = dated(1301, 1400, "14th")
      C15 = dated(1401, 1500, "15th")

      # The registry's Old/Middle French seam (nabu-lects frm [1330, 1600]).
      MIDDLE_FRENCH_FROM = 1330

      def self.language_for(date)
        date["not_before"] >= MIDDLE_FRENCH_FROM ? "frm" : "fro"
      end

      def self.manuscript(folder, shelfmark, repository, place, works, date, transcriber)
        language = language_for(date)
        Manuscript.new(key: folder.downcase.tr("_", "-"), shelfmark: shelfmark, repository: repository,
                       holding_place: place, title: "#{shelfmark} — #{works.join('; ')}", works: works.freeze,
                       date: date, language: language,
                       extra: { "upstream_folder" => folder, "transcriber" => transcriber }.compact.freeze)
      end

      # The fourteen folders of the tree, with the README's facts: the
      # shelfmark, the work, the century and who transcribed it.
      MANUSCRIPTS = [
        manuscript("bnf_arsenal_3516-imageDuMonde", "Paris, BnF, Arsenal 3516", BNF, "Paris",
                   ["L'Image du monde"], C13, "crowdsourced (Stanford Libraries, FromThePage)"),
        manuscript("bnf_fr_13496-saintJerome", "Paris, BnF, fr. 13496", BNF, "Paris",
                   ["Vie de saint Jérôme"], C13, "Ariane Pinche"),
        manuscript("bnf_fr_17229-saintLambert", "Paris, BnF, fr. 17229", BNF, "Paris",
                   ["Vie de saint Lambert"], C13, "Ariane Pinche"),
        manuscript("bnf_fr_1728", "Paris, BnF, fr. 1728", BNF, "Paris",
                   ["Le Livre de l'enseignement des roys et des princes"], C14, "Noé Leroy"),
        manuscript("bnf_fr_22549-septSages", "Paris, BnF, fr. 22549", BNF, "Paris",
                   ["Les Sept Sages"], C14,
                   "Camille Carnaille, Prunelle Deleville, Sophie Lecomte, Aminoel Meylan, Simone Ventura"),
        manuscript("bnf_fr_24428-bestiaire", "Paris, BnF, fr. 24428", BNF, "Paris",
                   ["Bestiaire"], C13, nil),
        manuscript("bnf_fr_411-saintLambert", "Paris, BnF, fr. 411", BNF, "Paris",
                   ["Vie de saint Lambert"], C14, "Ariane Pinche"),
        manuscript("bnf_fr_412-wauchier", "Paris, BnF, fr. 412", BNF, "Paris",
                   ["Li Seint Confessor"], C13, "Ariane Pinche"),
        manuscript("bnf_fr_844-manuscritDuRoi", "Paris, BnF, fr. 844", BNF, "Paris",
                   ["Manuscrit du Roi"], C13, "Viola Mariotti"),
        manuscript("bodmer_168-otinel", "Cologny, Fondation Martin Bodmer, Cod. Bodmer 168",
                   "Fondation Martin Bodmer", "Cologny", ["Chanson d'Otinel"], C13, "Jean-Baptiste Camps"),
        manuscript("kbr_9232-examensMoraux", "Brussels, KBR, ms. 9232", "KBR (Royal Library of Belgium)",
                   "Brussels", ["Examens moraux"], C15, "Prunelle Deleville"),
        manuscript("pennsylvania_660-pelerinageMademoiselleSapience",
                   "Philadelphia, University of Pennsylvania, Codex 660", "University of Pennsylvania Libraries",
                   "Philadelphia", ["Pèlerinage de mademoiselle Sapience"], C14, "Ariane Pinche"),
        manuscript("pennsylvania_codex_909-eneide", "Philadelphia, University of Pennsylvania, Codex 909",
                   "University of Pennsylvania Libraries", "Philadelphia", ["Énéide"], C15, "Lucien Dugaz"),
        manuscript("vaticane_reg_lat_1616-otinel", "Vatican City, BAV, Reg. lat. 1616",
                   "Biblioteca Apostolica Vaticana", "Vatican City", ["Chanson d'Otinel"], C14,
                   "Jean-Baptiste Camps")
      ].freeze

      FOLDERS = MANUSCRIPTS.to_h { |m| [m.extra.fetch("upstream_folder"), m.key] }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "cremma-medieval",
        name: "CREMMA Medieval — Old French manuscript transcriptions, 13th–15th c. (CremmaLab)",
        license: "CC BY 4.0 — the README (\"Models and data are under a Creative Commons Licence " \
                 "CC-BY 4.0\") and the repository's htr-united.yml, read 2026-12-24. Cite: Pinche, " \
                 "Ariane (2022), Cremma Medieval, https://github.com/HTR-United/cremma-medieval, " \
                 "doi:10.5281/zenodo.5235185. Page images not ingested.",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "alto-escriptorium"
      )

      def self.manifest = MANIFEST

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      def record_metadata = { "doi" => DOI }

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        data = File.join(workdir, DATA_DIR)
        (File.directory?(data) ? Dir.children(data).sort : []).each do |folder|
          dir = File.join(data, folder)
          next unless File.directory?(dir)

          key = FOLDERS[folder]
          Dir.children(dir).sort.each do |name|
            rel = "#{DATA_DIR}/#{folder}/#{name}"
            if key.nil?
              strays << "#{rel}: not a page of a known manuscript folder"
            elsif name.end_with?(DERIVED_SUFFIX)
              by_rule << "#{rel}: the CI's character-table rewrite of a page (derived, not the transcription)"
            elsif name.match?(IMAGE)
              by_rule << "#{rel}: page image (never ingested)"
            elsif name.end_with?(".xml")
              pages[key] << PageFile.new(label: File.basename(name, ".xml"), path: File.join(dir, name))
            else
              strays << "#{rel}: not an ALTO page"
            end
          end
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by { |page| self.class.natural_key(page.label) } },
                   by_rule: by_rule, strays: strays)
      end
    end
  end
end
