# frozen_string_literal: true

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # iforal — the iForal dataset (github.com/Arch-W/iForal-Dataset; the
    # iForal project of the University of Aveiro, iforal.hypotheses.org):
    # line-by-line transcriptions of 67 forais — the royal charters that
    # set a Portuguese town's law and dues — of 1217–1491, in Latin and in
    # Portuguese, aligned to the page images in eScriptorium as ground
    # truth for handwriting recognition. Many are the copies kept in the
    # royal registers, some with a later copy's rubric ("For d Villa
    # Franca") and some enclosed in a later notarial instrument (Guarda
    # 1411, Salvaterra 1475: a Portuguese instrument copying the Latin
    # charter).
    #
    # == What the text is (the README, read first-hand 2026-12-25)
    #
    # "Please note that while the transcriptions provided in this dataset
    # were made by specialists in the field of medieval Portuguese texts,
    # the creation of the dataset—including the segmentation of lines and
    # the assignment of transcriptions to the correct segments—was carried
    # out mainly by a non-specialist in this type of document. … user
    # discretion is advised, especially when working with highly damaged
    # or degraded documents, as some line-level segmentations may need
    # further refinement." Keyed by hand (htr-united: automatically-aligned
    # false), abbreviations unexpanded (ꝰ, ⁊, q̃, macrons). The lines are
    # taken as given, NFC at the boundary.
    #
    # == Delivery grains (the tree at main, censused 2026-12-25)
    #
    # data/foral_de_<place>[_<n>]_<year>/ holds per page <n>.xml (PAGE
    # 2019, 180 files) and <n>.jpg (178 + 2 .jpeg). ACCEPTED: the PAGE
    # pages; the charter (the folder) is the DOCUMENT. The fetch is a
    # sparse git clone of README.md and data/*/*.xml, so no image is
    # transferred; present anyway, an image is skipped by rule. A folder
    # the CHARTERS table does not name, and a file of another kind, are
    # unrecognized. The README is not read (no table in it).
    #
    # == Identity
    #
    # urn:nabu:iforal:<place>[-<n>]-<year> (foral_de_teloes_de_aguiar_2_1255
    # → teloes-de-aguiar-2-1255); pages in natural order of their numbers;
    # passages <page>.r<r>.l<n> (the HtrGroundTruth PAGE rule).
    #
    # == Reconciliation (the full tree at b09f7c75, 2026-12-25)
    #
    # 67 folders → 67 documents; 180 pages; 8,009 TextLines, none empty →
    # 8,009 passages; 183 regions. The repository's record in the
    # HTR-United catalogue: 8,009 lines, 180 files, 183 regions — all
    # exact. The project site (deti-iforal.ua.pt/documents) lists about
    # 205 forais; the dataset holds 67 of them, as its README says.
    #
    # == Axes
    #
    # Dates: the year of the folder name — the act's year as the project
    # files it (one-year envelope, :structured, no class); the copy's own
    # date is not stated. Places: the place of the folder name — the town
    # the charter is granted to — rides metadata "place" (with
    # place_country Portugal), never orig_place: the charter was issued
    # where the king was ("Fcta cta apud Santaren"), which the folder does
    # not say. The names are spelled as the project's own document list
    # spells them (Guardão, Monção, Póvoa d'el Rey). Language: each
    # charter's language as its lines read (the CHARTERS table, from a
    # count of Latin and Portuguese function words per charter,
    # 2026-12-25): Latin → lat (staged lat:med by the date band);
    # Portuguese before 1400 → roa-opt (Old Galician-Portuguese — the
    # registry's own note: "Old Portuguese IS the roa-opt parent node, and
    # a pre-1400 claim belongs there"), from 1400 → pt. Declared coarse: a
    # charter rides its majority language — a later copy's Portuguese
    # rubric on a Latin charter (Mós 1248, Urrós 1248, Freixo 1248) and the
    # Latin charter inside a Portuguese instrument (Guarda 1411, Salvaterra
    # 1475) ride the charter's code. Kind: every document is a charter
    # (kind_map.yml source_kind legal).
    #
    # == License (read first-hand 2026-12-25)
    #
    # The repository states no licence (no LICENSE file; the README is
    # silent). The record it publishes to the HTR-United catalogue
    # (github.com/HTR-United/htr-united, htr-united.yml, entry
    # "iForal-Dataset"): "license: name: CC-BY 4.0 url:
    # https://creativecommons.org/licenses/by/4.0/" → attribution, taken
    # at face value.
    class Iforal < HtrGroundTruth
      FORMAT = :page
      REPO_URL = "https://github.com/Arch-W/iForal-Dataset"
      SPARSE_PATHS = ["/README.md", "/data/*/*.xml"].freeze
      DATA_DIR = "data"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      FOLDER = /\Aforal_de_(?<place>[a-z_]+?)(?:_(?<ordinal>\d))?_(?<year>\d{4})\z/
      MANUSCRIPTS = [].freeze # read from the tree's folders (#manuscripts)
      PROJECT_URL = "https://iforal.hypotheses.org/"

      TRANSCRIPTION = "keyed by hand by specialists, abbreviations unexpanded; the lines segmented and the " \
                      "transcriptions assigned to them mainly by a non-specialist (the README's own warning: " \
                      "some line segmentations may need refinement), in eScriptorium"

      # The place of each folder name, spelled as the project's own document
      # list spells it (deti-iforal.ua.pt/documents, read 2026-12-25).
      PLACES = {
        "abrantes" => "Abrantes", "castreicao" => "Castreição", "condado" => "Condado",
        "contrasta" => "Contrasta", # the medieval name of Valença do Minho
        "estremoz" => "Estremoz", "evora" => "Évora", "folgosinho" => "Folgosinho",
        "freixo_de_espada_a_cinta" => "Freixo de Espada à Cinta", "gouveia" => "Gouveia",
        "guarda" => "Guarda", "guardao" => "Guardão", "linhares" => "Linhares", "marialva" => "Marialva",
        "melgaco" => "Melgaço", "mogadouro" => "Mogadouro", "moncao" => "Monção", "monsanto" => "Monsanto",
        "moreira" => "Moreira", "mos" => "Mós", "padornelos" => "Padornelos", "penedono" => "Penedono",
        "penela" => "Penela", "pinhel" => "Pinhel", "povoa_del_rey" => "Póvoa d'el Rey",
        "salvaterra" => "Salvaterra", "santarem" => "Santarém", "sortelha" => "Sortelha",
        "teloes_de_aguiar" => "Telões de Aguiar", "torres_novas" => "Torres Novas", "trancoso" => "Trancoso",
        "urros" => "Urrós", "valhelhas" => "Valhelhas", "vila_franca" => "Vila Franca"
      }.freeze

      # Each charter's language as its lines read (2026-12-25: Latin and
      # Portuguese function words counted per charter; the majority rules,
      # the mixed ones named). "pt" here is the language; the code is set by
      # the year (#language_code).
      CHARTERS = {
        "foral_de_abrantes_1217" => "lat", "foral_de_castreicao_1217" => "lat",
        "foral_de_castreicao_1222" => "lat",
        "foral_de_condado_1248" => "pt", # "Sabiam todos aqlos q esta carta uirẽ q eu Dõ A"
        "foral_de_condado_1255" => "pt", "foral_de_condado_1491" => "pt",
        "foral_de_contrasta_1217" => "lat", "foral_de_contrasta_1222" => "lat",
        "foral_de_contrasta_1395" => "lat", # a Latin confirmation: "Notum sit omibꝰ pressentes littas"
        "foral_de_estremoz_1_1258" => "pt", # "q eu Mateꝰ Mtĩz publio tabeliom de Stmoz vi"
        "foral_de_estremoz_2_1258" => "lat", "foral_de_evora_1218" => "lat",
        "foral_de_folgosinho_1217" => "lat", "foral_de_folgosinho_1222" => "lat",
        "foral_de_freixo_de_espada_a_cinta_1248" => "lat", # a Portuguese rubric, the charter Latin
        "foral_de_gouveia_1217" => "lat", "foral_de_gouveia_1222" => "lat",
        "foral_de_guarda_1217" => "lat", "foral_de_guarda_1222" => "lat",
        "foral_de_guarda_1250" => "pt", # "Esta e a carta do foro a qual encomendey seer"
        "foral_de_guarda_1411" => "lat", # a Portuguese instrument (pages 1–2) copying the Latin charter
        "foral_de_guardao_1380" => "pt", "foral_de_guardao_1472" => "pt",
        "foral_de_linhares_1217" => "lat", "foral_de_linhares_1222" => "lat",
        "foral_de_marialva_1_1217" => "lat", "foral_de_marialva_1222" => "lat",
        "foral_de_marialva_2_1217" => "lat", "foral_de_melgaco_1219" => "lat",
        "foral_de_melgaco_1261" => "lat", "foral_de_mogadouro_1272" => "lat",
        "foral_de_moncao_1269" => "lat", "foral_de_monsanto_1217" => "lat",
        "foral_de_monsanto_1222" => "lat", "foral_de_moreira_1217" => "lat",
        "foral_de_moreira_1222" => "lat", "foral_de_moreira_1460" => "pt",
        "foral_de_mos_1248" => "lat", # a Portuguese rubric, the charter Latin
        "foral_de_padornelos_1484" => "pt", # a Portuguese letter quoting a Latin inquest
        "foral_de_penedono_1_1217" => "lat", "foral_de_penedono_1222" => "lat",
        "foral_de_penedono_2_1217" => "lat", "foral_de_penela_1_1217" => "lat",
        "foral_de_penela_1222" => "lat",
        "foral_de_penela_1458" => "pt", # "Eu Afom ifante , filho do conde Dom Enrriq"
        "foral_de_penela_2_1217" => "lat", "foral_de_pinhel_1217" => "lat",
        "foral_de_pinhel_1222" => "lat", "foral_de_povoa_del_rey_1395" => "pt",
        "foral_de_salvaterra_1475" => "lat", # a Portuguese instrument (page 1) copying the Latin charter
        "foral_de_santarem_1347" => "pt", "foral_de_sortelha_1395" => "pt",
        "foral_de_teloes_de_aguiar_1_1255" => "pt", "foral_de_teloes_de_aguiar_1491" => "pt",
        "foral_de_teloes_de_aguiar_2_1255" => "pt", "foral_de_torres_novas_1217" => "lat",
        "foral_de_torres_novas_1222" => "lat", "foral_de_torres_novas_1251" => "pt",
        "foral_de_trancoso_1_1217" => "lat", "foral_de_trancoso_1222" => "lat",
        "foral_de_trancoso_1395" => "lat", "foral_de_trancoso_2_1217" => "lat",
        "foral_de_urros_1248" => "lat", # a Portuguese rubric, the charter Latin
        "foral_de_valhelhas_1217" => "lat", "foral_de_valhelhas_1222" => "lat",
        "foral_de_vila_franca_1217" => "lat", "foral_de_vila_franca_1222" => "lat"
      }.freeze

      # The registry's seam between Old Galician-Portuguese and Portuguese
      # (the pt node's note: a pre-1400 claim belongs to roa-opt).
      PORTUGUESE_FROM = 1400
      ORDINALS = { "1" => "first", "2" => "second" }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "iforal",
        name: "iForal — Portuguese royal charters (forais) in Latin and Portuguese, 1217–1491, line transcriptions",
        license: "CC BY 4.0 — the dataset's record in the HTR-United catalogue (\"license: name: CC-BY 4.0\", " \
                 "https://creativecommons.org/licenses/by/4.0/), read 2026-12-25; the repository itself states " \
                 "no licence. Cite: Matos, A., Neves, R., Monteiro, G., Coelho, C., Bastos, P., iForal-Dataset, " \
                 "#{REPO_URL} (the iForal project, #{PROJECT_URL}). Page images not ingested.",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "page-xml"
      )

      def self.manifest = MANIFEST

      # The parts of a folder name, or nil for a name outside the pattern.
      def self.parse_folder(folder)
        match = FOLDER.match(folder) or return nil

        { place: match[:place], ordinal: match[:ordinal], year: Integer(match[:year], 10) }
      end

      # The code of a charter's language: Latin bare lat; Portuguese
      # roa-opt before 1400, pt from 1400.
      def self.language_code(language, year)
        return "lat" if language == "lat"

        year < PORTUGUESE_FROM ? "roa-opt" : "pt"
      end

      def self.manuscript(folder)
        parts = parse_folder(folder) or return nil
        language = CHARTERS[folder] or return nil
        place = PLACES.fetch(parts[:place])
        year = parts[:year]
        which = parts[:ordinal] ? ", #{ORDINALS.fetch(parts[:ordinal], "no. #{parts[:ordinal]}")} charter" : ""
        Manuscript.new(
          key: page_key(folder.delete_prefix("foral_de_")), shelfmark: folder,
          title: "Foral de #{place} (#{year}#{which})", works: ["Foral de #{place}"].freeze,
          date: dated(year, year, year.to_s), language: language_code(language, year),
          extra: { "upstream_folder" => folder, "place" => place, "place_country" => "Portugal" }.freeze
        )
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      # One manuscript per charter folder the CHARTERS table names.
      def manuscripts(workdir)
        @manuscripts ||= {}
        @manuscripts[File.expand_path(workdir)] ||= folders(File.expand_path(workdir))
                                                    .filter_map { |folder| self.class.manuscript(folder) }
      end

      private

      def record_metadata = { "project" => PROJECT_URL }

      def folders(workdir)
        data = File.join(workdir, DATA_DIR)
        return [] unless File.directory?(data)

        Dir.children(data).sort.select { |name| File.directory?(File.join(data, name)) }
      end

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        folders(workdir).each do |folder|
          key = self.class.manuscript(folder)&.key
          dir = File.join(workdir, DATA_DIR, folder)
          Dir.children(dir).sort.each do |name|
            rel = "#{DATA_DIR}/#{folder}/#{name}"
            if key.nil?
              strays << "#{rel}: not a charter the adapter's table names"
            elsif name.match?(IMAGE)
              by_rule << "#{rel}: page image (never ingested)"
            elsif name.end_with?(".xml")
              pages[key] << PageFile.new(label: File.basename(name, ".xml"), path: File.join(dir, name))
            else
              strays << "#{rel}: not a PAGE page"
            end
          end
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by { |page| self.class.natural_key(page.label) } },
                   by_rule: by_rule, strays: strays)
      end
    end
  end
end
