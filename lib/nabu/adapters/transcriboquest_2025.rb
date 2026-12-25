# frozen_string_literal: true

require "nokogiri"

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # transcriboquest-2025 — TranscriboQuest 2025, Medieval Vernacular
    # Religious Texts (Ciaran McDonough, Pontus Henningsson, Barbara
    # Denicolò, Roxane Bougrelle, María Florencia Vieira, Irene Salvo
    # García, Catherine Dehaut, Ariane Pinche; Zenodo 17062963, 2025):
    # pages of seven manuscripts of the 11th–15th centuries, each in its own
    # language, keyed by hand by a working group as ground truth for
    # handwriting recognition — the Amra Coluim Chille in the Lebor na
    # hUidre (Old/Middle Irish with Latin), the Conception Nostre Dame (Old
    # French), Simon de Hesdin's and Nicolas de Gonesse's Valerius Maximus
    # (Middle French), the Legend of St Barbara in Codex Oxenstiernianus
    # (Old Swedish), the Legenda aurea and Pero López de Ayala's Livy (Old
    # Castilian) and Der Heiligen Leben (Bavarian Early New High German).
    #
    # == What the text is (the deposit's README, read first-hand 2026-12-25)
    #
    # "we chose a graphemic transcription system. Allographic variants
    # ('u/v' and 'i'/'j') were normalised … every allograph of 's' was
    # transcribed by 's', and we made a difference between 's' and 'z'. We
    # didn't separate agglutinated words … Abbreviations were not developed
    # and we transcribed them adhering to MUFI." The CATMuS Medieval
    # guidelines and the SegmOnto zones (MainZone, MarginTextZone,
    # NumberingZone, RunningTitleZone …). For Old Swedish a small antiphon
    # "a̶" was made where MUFI has none. Lines are taken as given, NFC at
    # the boundary.
    #
    # == Text quality: one page is a machine reading
    #
    # The README's table counts 19 transcribed lines for RIA 23 E 25; the
    # deposit's one page of it carries 107 TextLines, and they read as an
    # uncorrected recognition, not as the Amra ("onmenech dorigneo. Pro
    # drillan" where the codex names Dallán). That document carries
    # text_nature machine-htr (dropped by `export passages --exclude-ocr`)
    # and a text_note saying so; the hand-keyed 19 cannot be told apart.
    # The other six read as transcriptions.
    #
    # == Delivery grains (the zip's directory, read 2026-12-25)
    #
    # One zip, TranscriboQuest25_MedVernacReligio.zip (61,486,845 bytes, 110
    # members): data/<manuscript folder>/ holds per page the ALTO v4 export
    # (<stem>.xml, 18 pages) and the page image (<stem>.jpg, ~60 MB in
    # all), and one METS.xml per folder (7) listing the images and exports
    # page by page; beside data/ the README.md and README.pdf, and a
    # __MACOSX/ tree of AppleDouble resource forks and .DS_Store files
    # (archive debris). TAKEN by Range: the ALTO pages, the METS files and
    # README.md — no image byte and no __MACOSX member is ever read. The
    # ALTO page is the page grain; the METS gives the page order and is
    # skipped by rule as a page; README.md (its facts are transcribed into
    # the manuscript table below) is skipped by rule; an image, a resource
    # fork or a .DS_Store in the tree is skipped by rule; anything else is
    # unrecognized.
    #
    # == Identity: document = manuscript, passage = line
    #
    # urn:nabu:transcriboquest-2025:<key> (the table below); pages in the
    # METS export order (natural order of the stems for a page the METS
    # does not list); passages <page>.l<n> (the HtrGroundTruth ALTO rule).
    #
    # == Reconciliation (the deposit's own figures)
    #
    # The README's metrics: "total number of documents (18); number of
    # regions (74); total number of lines (1279); total number of words
    # (11365); total number of characters (59696)" — 18 ALTO pages in the
    # zip's directory, 7 folders → 7 documents. (The HTR-United catalogue
    # filed the character count, not the line count, under lines.) The
    # README's per-manuscript line column sums to 1,033: it counts fewer
    # lines than the pages carry (RIA 23 E 25: 19 in the table, 107
    # TextLines on its one page), so the 1,279 total is the figure to meet.
    #
    # == Axes
    #
    # Dates: the README's table gives each manuscript's copying date
    # (a year, a span or a century) — :structured, no class. Places: the
    # holding library rides shelfmark/repository/holding_place, never an
    # origin; none is stated. Language: each manuscript's own, from the
    # README's table (the copy's date dates the copy's language): fr. 282
    # (1401) frm, fr. 818 (1251–1300) fro, RIA 23 E 25 (11th–12th c.) mga,
    # KB A 110 (1385–1400) sv → sv:old and the Munich codex (15th c.) de →
    # de:early by the source rows in config/lect_overrides.yml, the two
    # Castilian manuscripts osp. The Irish page's Latin lines are not told
    # apart upstream (one language per page), declared coarse. Kind: the
    # manuscript's work, folded through config/kind_map.yml.
    #
    # == License (the Zenodo record, read 2026-12-25)
    #
    # The record's licence field: cc-by-4.0 (Creative Commons Attribution
    # 4.0 International) → attribution. The README states no licence of its
    # own. Cite: McDonough, Henningsson, Denicolò, Bougrelle, Vieira, Salvo
    # García, Dehaut, Pinche (2025), TranscriboQuest 2025 Medieval
    # Vernacular Religious Texts, doi:10.5281/zenodo.17062963.
    class Transcriboquest2025 < HtrGroundTruth
      FORMAT = :alto
      RECORD_URL = "https://zenodo.org/records/17062963"
      DOI = "10.5281/zenodo.17062963"
      ZIP_URL = "https://zenodo.org/api/records/17062963/files/TranscriboQuest25_MedVernacReligio.zip/content"
      # sha256 of the zip's central directory (110 members, 17,806 bytes),
      # read by Range 2026-12-25.
      DIRECTORY_SHA256 = "e90e4e98b60b08ab97ba4cee5fad3d9be56c02fb9c15624f48c92d47ee43202b"
      ROOT = "TranscriboQuest25_MedVernacReligio"
      DATA_DIR = File.join(ROOT, "data")
      KEEP = %r{\A#{ROOT}/(?:README\.md|data/[^/]+/[^/]+\.xml)\z}
      METS = "METS.xml"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      METS_NS = { "m" => "http://www.loc.gov/METS/", "xlink" => "http://www.w3.org/1999/xlink" }.freeze

      TRANSCRIPTION = "keyed by hand, graphemic after the CATMuS Medieval guidelines (abbreviations kept in " \
                      "MUFI, u/v and i/j normalized, every s-allograph s), SegmOnto zones"

      # The Irish page (class note, Text quality).
      RIA_NOTE = "The deposit's README counts 19 transcribed lines for this manuscript; its one page carries " \
                 "107 TextLines whose text reads as an uncorrected machine recognition (\"onmenech dorigneo. " \
                 "Pro drillan\" where the codex has Dallán's name); the hand-keyed lines cannot be told apart."

      BNF = "Bibliothèque nationale de France"
      PARIS = "Paris"

      def self.manuscript(folder, key, shelfmark, repository, place, work, date, language, script, transcriber,
                          extra = {})
        Manuscript.new(key: key, shelfmark: shelfmark, repository: repository, holding_place: place,
                       title: "#{shelfmark} — #{work}", works: [work].freeze, date: date, language: language,
                       extra: { "upstream_folder" => folder, "script" => script,
                                "transcriber" => transcriber }.merge(extra).freeze)
      end

      # The seven folders of the zip, with the README's table: shelfmark,
      # date, language, text, script and transcriber.
      MANUSCRIPTS = [
        manuscript("bne_ms_12732_alto_202509050823", "bne-12732", "Madrid, BNE, ms. 12732",
                   "Biblioteca Nacional de España", "Madrid", "Décadas de Tito Livio", dated(1433, 1433, "1433"),
                   "osp", "Gothic cursiva", "Irene Salvo García",
                   "translator" => "Pero López de Ayala, from Bersuire's French translation"),
        manuscript("bnf_ms_fr_282_alto_202509050824", "bnf-fr-282", "Paris, BnF, fr. 282", BNF, PARIS,
                   "Les Faits et Dits mémorables de Valère le Grant", dated(1401, 1401, "1401"), "frm",
                   "Gothic cursiva", "Roxane Bougrelle",
                   "translator" => "Simon de Hesdin and Nicolas de Gonesse"),
        manuscript("bnf_ms_fr_818_alto_202509050824", "bnf-fr-818", "Paris, BnF, fr. 818", BNF, PARIS,
                   "La Conception Nostre Dame", dated(1251, 1300, "1251-1300"), "fro", "Gothic",
                   "Catherine Dehaut"),
        manuscript("esc_ms_h_1_4_alto_202509050822", "escorial-h-i-14", "El Escorial, RBME, ms. h-I-14",
                   "Real Biblioteca del Monasterio de El Escorial", "San Lorenzo de El Escorial", "Legenda aurea",
                   dated(1201, 1400, "13-14th c."), "osp", "Gothic cursiva", "María Florencia Vieira"),
        manuscript("kb_ms_se_a110_alto_202509050821", "kb-a-110", "Stockholm, KB, A 110, ff. [250r]–[254r]",
                   "Kungliga biblioteket (National Library of Sweden)", "Stockholm", "Legend om S. Barbara",
                   dated(1385, 1400, "1385-1400"), "sv", "Cursiva gothica recentior", "Pontus Henningsson",
                   "codex" => "Codex Oxenstiernianus (Järtteckensboken)"),
        manuscript("munich_university_library_2_cod__alto_202509050822", "munich-ub-2-cod-ms-314",
                   "Munich, University Library, 2° Cod. ms. 314", "Universitätsbibliothek der LMU München",
                   "Munich", "Der Heiligen Leben (Sommerteil)", dated(1401, 1500, "15th c."), "de", "Bastarda",
                   "Barbara Denicolò", "dialect" => "Bavarian, Early New High German"),
        manuscript("ria_ms_23_e_25_alto_202509050823", "ria-23-e-25", "Dublin, RIA, 23 E 25, pp. 5–8",
                   "Royal Irish Academy", "Dublin", "Amra Coluim Chille",
                   dated(1001, 1200, "11-12th c (MS). 8/9th c (Text)"), "mga", "Insular Carolingian minuscule",
                   "Ciaran McDonough", "codex" => "Lebor na hUidre", "languages" => "Old/Middle Irish and Latin",
                                       "text_nature" => "machine-htr", "text_note" => RIA_NOTE)
      ].freeze

      FOLDERS = MANUSCRIPTS.to_h { |m| [m.extra.fetch("upstream_folder"), m.key] }.freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "transcriboquest-2025",
        name: "TranscriboQuest 2025 — medieval vernacular religious manuscripts, 11th–15th c.",
        license: "CC BY 4.0 — the Zenodo record's licence field (cc-by-4.0), read 2026-12-25. Cite: " \
                 "McDonough, Henningsson, Denicolò, Bougrelle, Vieira, Salvo García, Dehaut, Pinche (2025), " \
                 "TranscriboQuest 2025 Medieval Vernacular Religious Texts, doi:10.5281/zenodo.17062963. " \
                 "Page images not ingested.",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "alto-escriptorium"
      )

      def self.manifest = MANIFEST

      def self.keep?(rel) = KEEP.match?(rel)

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "zenodo 17062963", zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::ZipRangeFetch::STATE_FILE,
                                            liveness_only: true)]
      end

      def fetch(workdir, progress: nil, force: false)
        range_fetch!(workdir, progress: progress, force: force,
                              zips: [ZipSpec.new(url: ZIP_URL, select: ->(rel) { self.class.keep?(rel) },
                                                 directory_sha256: DIRECTORY_SHA256,
                                                 pace_seconds: ZENODO_PACE_SECONDS)])
      end

      private

      def record_metadata = { "doi" => DOI }

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        orders = {}
        by_rule = []
        strays = []
        each_file(workdir) do |rel, path|
          verdict = classify(rel)
          case verdict
          in [:page, key] then pages[key] << PageFile.new(label: File.basename(rel, ".xml"), path: path)
          in [:mets, key]
            orders[key] = mets_order(path)
            by_rule << "#{rel}: the manuscript's METS (its page order is read; not a page)"
          in [:by_rule, note] then by_rule << "#{rel}: #{note}"
          in [:stray, note] then strays << "#{rel}: #{note}"
          end
        end
        Census.new(pages: pages.to_h { |key, list| [key, ordered(list, orders[key])] }, by_rule: by_rule,
                   strays: strays)
      end

      # Every file under the zip's two top directories (the deposit and
      # its __MACOSX shadow); the workdir root carries only the fetch's own
      # state and attic beside them.
      def each_file(workdir)
        Dir.glob("{#{ROOT},__MACOSX}/**/*", File::FNM_DOTMATCH, base: workdir).sort.each do |rel|
          path = File.join(workdir, rel)
          yield rel, path if File.file?(path)
        end
      end

      def classify(rel)
        name = File.basename(rel)
        return [:by_rule, "macOS archive debris (resource fork or Finder file)"] if macos?(rel, name)
        return [:by_rule, "the deposit's README (its facts are transcribed into the manuscript table)"] if
          rel.start_with?("#{ROOT}/README.")
        return [:stray, "outside the deposit's data folder"] unless rel.start_with?("#{DATA_DIR}/")

        folder = rel.delete_prefix("#{DATA_DIR}/").split("/").first
        key = FOLDERS[folder]
        return [:stray, "not a page of a known manuscript folder"] if key.nil? || rel.count("/") != 3
        return [:by_rule, "page image (never ingested)"] if name.match?(IMAGE)
        return [:mets, key] if name == METS
        return [:page, key] if name.end_with?(".xml")

        [:stray, "not an ALTO page"]
      end

      def macos?(rel, name)
        rel.start_with?("__MACOSX/") || name.start_with?("._") || name == ".DS_Store"
      end

      # The ALTO exports in the METS's own order.
      def mets_order(path)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: manifest.id))
        doc.xpath("//m:fileGrp[@USE='export']/m:file/m:FLocat/@xlink:href", METS_NS)
           .map { |href| File.basename(href.value, ".xml") }
      end

      # Pages the METS lists in its order, then any it does not list in
      # natural order of their stems.
      def ordered(list, order)
        rank = (order || []).each_with_index.to_h
        listed, unlisted = list.partition { |page| rank.key?(page.label) }
        listed.sort_by { |page| rank.fetch(page.label) } +
          unlisted.sort_by { |page| self.class.natural_key(page.label) }
      end
    end
  end
end
