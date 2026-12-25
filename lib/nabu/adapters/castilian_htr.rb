# frozen_string_literal: true

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # castilian-htr — Towards a general open dataset and model for late
    # medieval Castilian text recognition (Matthias Gille Levenson, ENS de
    # Lyon / CIHAM; Zenodo 8406222, version 2, 2023; the data paper Zenodo
    # 8340483, Journal of Data Mining and Digital Humanities,
    # doi:10.46298/jdmdh.10416): the Castilian Regimiento de los príncipes
    # (the gloss of Giles of Rome's De regimine principum) in ten 15th-c.
    # manuscripts and the incunable of 1494, transcribed line by line in
    # eScriptorium as ground truth for handwriting recognition, beside an
    # out-of-domain test set of pages from twenty other Castilian books of
    # the 14th and 15th centuries — the Siete Partidas, the Fuero Real, the
    # Zifar, the Ordenamiento de Alcalá, the Liber regum, Calila e Dimna,
    # Sem Tob, the Mocedades de Rodrigo and others.
    #
    # == What the text is (the record and the data paper, read 2026-12-25)
    #
    # The paper: an "allographetic transcription" — the allographs kept (ꝺ,
    # ꝛ, ɼ, ſ, ʒ …), "The abbreviations are not expanded" (the record).
    # Lines are taken as given, NFC at the boundary.
    #
    # == Delivery grains (the zip's directory, read 2026-12-25)
    #
    # One zip, data_v2.zip (2,113,156,147 bytes, 1,124 members, one top
    # directory data_v2/): corpus/in_domain/<witness>[/<hand or unit>]/ and
    # corpus/out_of_domain/ hold per page the ALTO v4 export (<stem>.xml;
    # 318 in-domain, 29 out-of-domain), its graphematic copy
    # (<stem>.normalized.xml, 347 — the allographs reduced to graphemes by a
    # conversion table, a derived text) and the page image (.jpg/.jpeg/.png/
    # .tif, nearly all of the 2.1 GB); beside them six kraken models, the
    # character tables, the train/dev/test path lists, scripts and editor
    # debris. TAKEN by Range: the ALTO pages only — no image, no model, no
    # .normalized.xml byte is read. A .normalized.xml copy in the tree is
    # skipped by rule (REJECTED: a machine conversion of the taken page); a
    # page image is skipped by rule; anything else is unrecognized. The
    # ALTO pages lie in 26 runs between the images: 26 Range reads (3.5 MB)
    # after the three structural ones, paced ten seconds apart (Zenodo).
    #
    # == Identity: document = manuscript (or out-of-domain text)
    #
    # In-domain: one document per witness of the Regimiento, keyed by the
    # paper's siglum (urn:nabu:castilian-htr:regimiento-a … -z); a witness
    # whose pages sit in hand or unit sub-folders (A, L, S) carries the
    # sub-folder in the page label ("Hand_D/pg_10" → hand-d-pg-10: the hands
    # restart the page numbering), so the hand rides every citation.
    # Out-of-domain: one document per text of the paper's Table 7, the page
    # files mapped by name (the BnF Espagnol 12 carries two texts, two
    # documents); bodleian1/2 and calila_1/2 are told apart by their
    # content and their line counts (Tesoro 25 lines and the Seville
    # privilege 28; Calila X-III-4 32 lines and h-III-9 28 — Table 7's
    # figures). Passages <page>.l<n> (the HtrGroundTruth ALTO rule).
    #
    # == Reconciliation (the paper's own figures)
    #
    # Table 1: in-domain 318 pages, 27,593 lines (manuscripts 256 pages,
    # 22,037 lines; the incunable 62 pages, 5,556) — 318 ALTO pages in the
    # zip's in_domain/, sixteen folders, 11 witnesses. Table 7: 34
    # out-of-domain pages, 1,425 lines — the zip holds 29 page files (Sem
    # Tob 2 of 4, the Confesional, Flores and the Geografía 1 of 2 each:
    # double-page images; the record says 29), and its two Ordenamiento
    # pages carry 133 lines where Table 7 counts 68. Documents: 11 + 20 = 31.
    #
    # == Axes
    #
    # Dates: the paper — "All manuscripts are known to have been produced in
    # the 15th century. The incunabula was printed in 1494" (by Meinardo
    # Ungut and Estanislao Polono) — so each in-domain manuscript 1401–1500,
    # the incunable 1494; each out-of-domain text its Table 7 date (a year,
    # a span or a century). :structured, no class. Places: no origin is
    # stated; the holding library rides shelfmark/repository/holding_place
    # (footnote 11 and Table 7), never a place claim. Language: osp (Old
    # Castilian) throughout, the code as the claim. Kind: each document's
    # work, folded through config/kind_map.yml.
    #
    # == License (the Zenodo record, read 2026-12-25)
    #
    # The record's licence field: cc-by-nc-sa-4.0, and its text: "The global
    # licence for the dataset (except for images) is CC-BY-NC-SA." → nc.
    class CastilianHtr < HtrGroundTruth
      FORMAT = :alto
      RECORD_URL = "https://zenodo.org/records/8406222"
      DOI = "10.5281/zenodo.8406222"
      PAPER_DOI = "10.46298/jdmdh.10416"
      ZIP_URL = "https://zenodo.org/api/records/8406222/files/data_v2.zip/content"
      # sha256 of the zip's central directory (1,124 members, 144,350 bytes),
      # read by Range 2026-12-25.
      DIRECTORY_SHA256 = "ae1f23be6950d0ccc0bd70e8dea408eef1180326280a1da5a5551c9b9ba4dde8"
      IN_DOMAIN = "corpus/in_domain"
      OUT_OF_DOMAIN = "corpus/out_of_domain"
      NORMALIZED = ".normalized.xml"
      KEEP = %r{\Acorpus/(?:in_domain|out_of_domain)/.+\.xml\z}
      IMAGE = /\.(jpe?g|png|tiff?)\z/i

      TRANSCRIPTION = "keyed by hand in eScriptorium, allographetic (the allographs kept, abbreviations not " \
                      "expanded), SegmOnto zones"

      REGIMIENTO = "Regimiento de los príncipes"
      FIFTEENTH = "15th c. (the data paper: \"All manuscripts are known to have been produced in the 15th " \
                  "century\")"

      def self.witness(siglum, folder, shelfmark, repository, place, hands, extra = {})
        date = extra.delete(:date) || dated(1401, 1500, FIFTEENTH)
        Manuscript.new(key: "regimiento-#{siglum.downcase}", shelfmark: shelfmark, repository: repository,
                       holding_place: place, title: "#{REGIMIENTO} — #{siglum}, #{shelfmark}",
                       works: [REGIMIENTO].freeze, date: date, language: "osp",
                       extra: { "upstream_folder" => folder, "siglum" => siglum, "hands" => hands,
                                "domain" => "in" }.merge(extra).freeze)
      end

      def self.text(key, title, author, date, shelfmark, repository, place, stems)
        Manuscript.new(key: key, shelfmark: shelfmark, repository: repository, holding_place: place,
                       title: "#{title} — #{shelfmark}", works: [title].freeze, date: date, language: "osp",
                       extra: { "author" => author, "upstream_pages" => stems.join(", "),
                                "domain" => "out" }.compact.freeze)
      end

      SALAMANCA_BGH = "Biblioteca General Histórica, Universidad de Salamanca"
      ESCORIAL = "Real Biblioteca del Monasterio de El Escorial"
      ESCORIAL_PLACE = "San Lorenzo de El Escorial"
      BNF = "Bibliothèque nationale de France"
      BODLEIAN = "Bodleian Library"
      CENTURY14 = "14th cent."
      CENTURY15 = "15th cent."

      # The paper's footnote 11 (sigla and holdings) and Table 1 (hands).
      WITNESSES = [
        witness("A", "Mad_A", "Madrid, Fundación Lázaro Galdiano, ms. 289 (Inv. 15304)",
                "Fundación Lázaro Galdiano", "Madrid", "A1, A2"),
        witness("B", "Mad_B", "Madrid, Instituto Valencia de Don Juan, ms. 26.I.5",
                "Instituto Valencia de Don Juan", "Madrid", "B1"),
        witness("G", "Mad_G", "Madrid, Real Biblioteca, ms. II/215", "Real Biblioteca", "Madrid", "G1"),
        witness("J", "Sal_J", "Salamanca, BGH, ms. 2097", SALAMANCA_BGH, "Salamanca", "J1"),
        witness("L", "Sal_L", "Salamanca, BGH, ms. 2709", SALAMANCA_BGH, "Salamanca", "L1"),
        witness("M", "Esc_M", "El Escorial, RBME, ms. h.I.8", ESCORIAL, ESCORIAL_PLACE, "M1"),
        witness("Q", "Esc_Q", "El Escorial, RBME, ms. K.I.5", ESCORIAL, ESCORIAL_PLACE, "Q1"),
        witness("R", "Sev_R", "Sevilla, Biblioteca Universitaria, ms. 332/131", "Biblioteca Universitaria de Sevilla",
                "Sevilla", "R1"),
        witness("S", "Val_S", "Valladolid, Biblioteca Histórica de Santa Cruz, ms. 251",
                "Biblioteca Histórica de Santa Cruz", "Valladolid", "S1, S2, S3, S4"),
        witness("U", "Phil_U", "Philadelphia, Rosenbach, ms. 482/2", "The Rosenbach", "Philadelphia", "U1"),
        witness("Z", "Sev_Z", "Madrid, BNE, INC/901", "Biblioteca Nacional de España", "Madrid", "Z",
                date: dated(1494, 1494, "printed 1494"), "printers" => "Meinardo Ungut and Estanislao Polono",
                "kind_of_witness" => "incunable")
      ].freeze

      # The paper's Table 7, with the zip's page files of each text.
      TEXTS = [
        text("partidas", "Siete Partidas", "Alfonso X de Castilla", dated(1300, 1310, "1300-1310"),
             "El Escorial, RBME, Z-I-12", ESCORIAL, ESCORIAL_PLACE, %w[partidas]),
        text("fuero-real", "Fuero Real", nil, dated(1325, 1325, "1325"), "Salamanca, BGH, ms. 2673",
             SALAMANCA_BGH, "Salamanca", %w[BG_Ms_2673.pdf_page_1 BG_Ms_2673.pdf_page_2]),
        text("zifar", "Libro del Caballero Zifar", nil, dated(1301, 1400, CENTURY14), "Paris, BnF, Espagnol 36",
             BNF, "Paris", %w[zifar]),
        text("ordenamiento-alcala", "Ordenamiento de Alcalá", nil, dated(1301, 1400, CENTURY14),
             "El Escorial, RBME, Z-III-9", ESCORIAL, ESCORIAL_PLACE, %w[alcala alcala_2]),
        text("liber-regum", "Liber Regum", nil, dated(1401, 1450, "1401-1450"), "Salamanca, BGH, ms. 2011",
             SALAMANCA_BGH, "Salamanca", %w[regum.pdf_page_1 regum.pdf_page_2]),
        text("claras-virtuosas-mugeres", "Libro de las claras y virtuosas mugeres", "Álvaro de Luna",
             dated(1446, 1446, "1446"), "Salamanca, BGH, ms. 2654", SALAMANCA_BGH, "Salamanca",
             %w[virtuosas.pdf_page_1 virtuosas.pdf_page_2]),
        text("privilegio-sevilla", "Carta de privilegios otorgados a la ciudad de Sevilla", nil,
             dated(1447, 1447, "1447"), "Oxford, Bodleian Library, MS. Span. d. 2/1", BODLEIAN, "Oxford",
             %w[bodleian2]),
        text("calila-x-iii-4", "Calila e Dimna", nil, dated(1467, 1467, "1467"), "El Escorial, RBME, X-III-4",
             ESCORIAL, ESCORIAL_PLACE, %w[calila_1]),
        text("sem-tob", "Versos al rey D. Pedro del rabí don Sem Tob", "Sem Tob de Carrión",
             dated(1460, 1480, "1460-1480"), "El Escorial, RBME, b-IV-21", ESCORIAL, ESCORIAL_PLACE,
             %w[sem_tob_78r sem_tob_80r]),
        text("tesoro", "Tesoreto", "Brunetto Latini", dated(1467, 1467, "1467"),
             "Oxford, Bodleian Library, MS. Span. d. 1", BODLEIAN, "Oxford", %w[bodleian1]),
        text("confesional", "Confesional", "Alfonso de Madrigal", dated(1472, 1472, "1472"), "Madrid, BNE, MSS/4183",
             "Biblioteca Nacional de España", "Madrid", %w[confesional]),
        text("calila-h-iii-9", "Calila e Dimna", nil, dated(1401, 1500, CENTURY15), "El Escorial, RBME, h-III-9",
             ESCORIAL, ESCORIAL_PLACE, %w[calila_2]),
        text("cronica-espanna", "Cronica de España", "Alfonso X de Castilla", dated(1401, 1500, CENTURY15),
             "Paris, BnF, Espagnol 12", BNF, "Paris", %w[alfonso_cronica_de_espanna cronica_espanna_2]),
        text("flores-leyes", "Flores de las leyes", nil, dated(1401, 1500, CENTURY15), "El Escorial, RBME, b-IV-15",
             ESCORIAL, ESCORIAL_PLACE, %w[flores]),
        text("geografia", "Tratado de geografía", nil, dated(1401, 1500, CENTURY15), "Salamanca, BGH, ms. 2086",
             SALAMANCA_BGH, "Salamanca", %w[Ms_2086.pdf_page_1]),
        text("mocedades-rodrigo", "Mocedades de Rodrigo", nil, dated(1401, 1500, CENTURY15),
             "Paris, BnF, Espagnol 12", BNF, "Paris", %w[mocedades_1 mocedades_2]),
        text("monteria", "Libro de la montería de Alfonso XI", nil, dated(1401, 1500, CENTURY15),
             "Paris, BnF, Espagnol 218", BNF, "Paris", %w[alfonso_monteria]),
        text("morales", "Morales de sant Gregorio", nil, dated(1401, 1500, CENTURY15), "El Escorial, RBME, b-II-11",
             ESCORIAL, ESCORIAL_PLACE, %w[moralia]),
        text("soliloquio", "Soliloquio de San Agustín", nil, dated(1401, 1500, CENTURY15),
             "El Escorial, RBME, a-II-17", ESCORIAL, ESCORIAL_PLACE, %w[agustin_soliloquio_1 agustin_soliloquio_2]),
        text("vida-beata", "De vita beata", "Séneca (Alonso de Cartagena)", dated(1401, 1500, CENTURY15),
             "El Escorial, RBME, T-III-5", ESCORIAL, ESCORIAL_PLACE, %w[vida_beata_1 vida_beata_2])
      ].freeze

      MANUSCRIPTS = (WITNESSES + TEXTS).freeze
      FOLDERS = WITNESSES.to_h { |m| [m.extra.fetch("upstream_folder"), m.key] }.freeze
      STEMS = TEXTS.flat_map { |m| m.extra.fetch("upstream_pages").split(", ").map { |stem| [stem, m.key] } }
                   .to_h.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "castilian-htr",
        name: "Late medieval Castilian HTR ground truth — the Regimiento de los príncipes and twenty other " \
              "books, 14th–15th c.",
        license: "CC BY-NC-SA 4.0 — the Zenodo record's licence field (cc-by-nc-sa-4.0) and text (\"The global " \
                 "licence for the dataset (except for images) is CC-BY-NC-SA\"), read 2026-12-25. Cite: Gille " \
                 "Levenson, Towards a general open dataset and models for late medieval Castilian text " \
                 "recognition (HTR/OCR), Journal of Data Mining and Digital Humanities (2023), " \
                 "doi:10.46298/jdmdh.10416; data doi:10.5281/zenodo.8406222. Page images not ingested.",
        license_class: "nc",
        upstream_url: RECORD_URL,
        parser_family: "alto-escriptorium"
      )

      def self.manifest = MANIFEST

      def self.keep?(rel) = KEEP.match?(rel) && !rel.end_with?(NORMALIZED)

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "zenodo 8406222", zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::ZipRangeFetch::STATE_FILE,
                                            liveness_only: true)]
      end

      def fetch(workdir, progress: nil, force: false)
        range_fetch!(workdir, progress: progress, force: force,
                              zips: [ZipSpec.new(url: ZIP_URL, select: ->(rel) { self.class.keep?(rel) },
                                                 directory_sha256: DIRECTORY_SHA256, coalesce: true,
                                                 pace_seconds: ZENODO_PACE_SECONDS)])
      end

      private

      def record_metadata = { "doi" => DOI, "paper_doi" => PAPER_DOI }

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        Dir.glob("corpus/**/*", File::FNM_DOTMATCH, base: workdir).sort.each do |rel|
          path = File.join(workdir, rel)
          next unless File.file?(path)

          case classify(rel)
          in [:page, key, label] then pages[key] << PageFile.new(label: label, path: path)
          in [:by_rule, note] then by_rule << "#{rel}: #{note}"
          in [:stray, note] then strays << "#{rel}: #{note}"
          end
        end
        Census.new(pages: pages.to_h { |key, list| [key, list.sort_by { |p| self.class.natural_key(p.label) }] },
                   by_rule: by_rule, strays: strays)
      end

      def classify(rel)
        name = File.basename(rel)
        return [:by_rule, "page image (never ingested)"] if name.match?(IMAGE)
        return [:by_rule, "the graphematic copy of a page (a machine conversion; the allographetic page is taken)"] if
          name.end_with?(NORMALIZED)
        return [:stray, "not an ALTO page"] unless name.end_with?(".xml")

        if rel.start_with?("#{IN_DOMAIN}/") then in_domain(rel)
        elsif File.dirname(rel) == OUT_OF_DOMAIN then out_of_domain(name)
        else [:stray, "outside the deposit's two page folders"]
        end
      end

      def in_domain(rel)
        folder, *sub, name = rel.delete_prefix("#{IN_DOMAIN}/").split("/")
        key = FOLDERS[folder]
        return [:stray, "not a page of a known witness folder"] if key.nil? || sub.size > 1

        [:page, key, [*sub, File.basename(name, ".xml")].join("/")]
      end

      def out_of_domain(name)
        stem = File.basename(name, ".xml")
        key = STEMS[stem]
        key ? [:page, key, stem] : [:stray, "not a page of a text in the paper's Table 7"]
      end
    end
  end
end
