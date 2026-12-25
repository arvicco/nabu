# frozen_string_literal: true

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # e-ndp — The e-NDP project: the registers of the chapter of Notre-Dame
    # of Paris, 1326–1504 (Archives nationales LL 105–128), ground truth for
    # handwriting recognition (Julie Claustre, Darwin Smith, Sergio Torres
    # Aguilar et al.; LaMOP with the Archives nationales, the BnF, the École
    # nationale des chartes and the Bibliothèque Mazarine; Zenodo 7575693,
    # 2023): 512 pages sampled from the 26 registers in which the chapter's
    # notary recorded the canons' sessions — the canons present, the
    # deliberations and decisions on the cathedral, its estate and its
    # cloister — transcribed line by line in eScriptorium.
    #
    # == What the text is (the record, read 2026-12-25)
    #
    # "The transcriptions were manually completed in two rounds by a group
    # of 12 contributors, historians and paleographers, over the course of
    # 2021-2022 using eScriptorium". Transcription rules, in the record's
    # words: abbreviations "have been resolved" (suspension, contraction
    # and conventional signs: ⁊ → et, ꝓ → pro); named entities and the
    # notary's capitals capitalized; consonantal i and u written j and v;
    # the punctuation . and / kept, not modernized; "Corrections and words
    # that appear cancelled in the manuscript have been transcribed
    # surrounded by the sign $". Lines are taken as given, NFC at the
    # boundary.
    #
    # == Delivery grains (the zip's directory, read 2026-12-25)
    #
    # One zip, e-NDP_dataset.zip (913,791,912 bytes, 1,031 members; no
    # single top directory): HTR_Ground-Truth/images/ (512 page images,
    # ~905 MB — NEVER read); HTR_Ground-Truth/page_xml/ (512 PAGE 2019
    # files, one per page image, and a Windows desktop.ini), which lie
    # together at the zip's end (bytes 905,265,614–912,535,254); and
    # images_docs/ (the layout ontology and learning-curve images, the
    # transcription guideline PDF, GT-layout_list.txt — the list of the 364
    # pages with layout annotation). TAKEN by ONE coalesced Range read: the
    # page_xml/ folder, desktop.ini included because it lies inside the run
    # (it is skipped by rule as Windows folder debris). images_docs/ is
    # never read (nothing in it names a page's register). A page image in
    # the tree is skipped by rule; any other file is unrecognized.
    #
    # == Identity: document = register
    #
    # The file names do not name the register, and the PAGE files carry
    # none (their Metadata is eScriptorium's export stamp). The register is
    # read from the file name's shape against the project's own volume
    # table (the e-NDP HTR repository, github.com/chartes/e-NDP_HTR_benchmark,
    # No_Sketch_Engine/other_stuff/endp_volumes, read 2026-12-25), which
    # gives each register's run of Archives nationales image numbers:
    #   FRAN_0393_<n>_L     the AN image n → the register whose run holds n
    #                       (458 pages; LL111's run is printed "0933", read
    #                       01933, the number after LL110's last);
    #   LL123_<n>_<side>    LL 123–124 (20 pages; the AN digitized the two
    #                       volumes as one run, LL123_124, and so does the
    #                       project);
    #   <n>_Main_frame      LL 108A (14 pages): its text dates its sessions
    #                       1392 ("Anno domini millesimo CCCmo nonagesimo
    #                       secundo"), within LL 108A's 1392–1394, and no
    #                       FRAN image of LL 108A is in the set — the
    #                       project's README trains on "LL 108a (27 images)";
    #   <n>_Left, <n>_Right LL 125 (20 pages): its text is the 1492 chapter
    #                       (the election after Louis de Beaumont's death,
    #                       "millesimo quadringentesimo nonagesimo secundo"),
    #                       within LL 125's 1489–1493; the README: "LL 125 (20)".
    # urn:nabu:e-ndp:<register> (ll-105, ll-106a, ll-123-124 …); pages in
    # natural order of their file stems; passages <page>.r<r>.l<n> (the
    # HtrGroundTruth PAGE rule). Every zone is kept with its layout type
    # riding block_type (block, liste, Date, entrée, numérotation — the
    # project's five; an untyped region nil).
    #
    # == Reconciliation (the record's own figures)
    #
    # The record: 512 pages, 2,448 annotated regions, 34,231 lines.
    # Census of the 512 PAGE files 2026-12-25: 34,231 TextLines (exact),
    # 33,767 non-empty; typed regions block 833, liste 431, Date 448, entrée
    # 205, numérotation 531 (the record's layout table, exact). Documents:
    # 25 — the record's "26 registers" less LL 120, of which the deposit
    # holds no page; skipped by rule desktop.ini (1); 0 unrecognized.
    #
    # == Axes
    #
    # Dates: each register's span from the project's volume table (the
    # benchmark README, read 2026-12-25) — :structured, no class; LL 127–128
    # is not in that table: 1497–1504, from LL 126's end to the series end
    # the record states (its pages date sessions of 1501–1503). Places: the
    # registers were kept by the chapter of Notre-Dame in Paris →
    # orig_place Paris; the Archives nationales ride repository/
    # holding_place. Language: lat. The record: "More than 98% of the
    # content of the registers was written in Latin, the rest in French …
    # It is rare to find entire pages or blocks written in French" — the
    # French formulae and notes are not told apart (declared coarse).
    # Kind: administrative/register (kind_map source_kind).
    #
    # == License (the Zenodo record, read 2026-12-25)
    #
    # The record's licence field: cc-by-4.0 (Creative Commons Attribution
    # 4.0 International) → attribution.
    class ENdp < HtrGroundTruth
      FORMAT = :page
      RECORD_URL = "https://zenodo.org/records/7575693"
      DOI = "10.5281/zenodo.7575693"
      ZIP_URL = "https://zenodo.org/api/records/7575693/files/e-NDP_dataset.zip/content"
      # sha256 of the zip's central directory (1,031 members, 94,385 bytes),
      # read by Range 2026-12-25.
      DIRECTORY_SHA256 = "6a6947ee9a5577f468d73daa5f2fb1d92336773db288e27adacc9e864086f809"
      PAGE_DIR = "HTR_Ground-Truth/page_xml"
      KEEP = %r{\A#{PAGE_DIR}/[^/]+\z}
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      ARCHIVES = "Archives nationales"
      PARIS = "Paris"

      TRANSCRIPTION = "keyed by hand in eScriptorium in two rounds by 12 historians and paleographers: " \
                      "abbreviations resolved, consonantal i/u written j/v, named entities capitalized, " \
                      "cancelled words between $ signs"

      # The project's volume table: key, AN cote, the run of AN image
      # numbers (FRAN_0393_<n>), the register's dates.
      def self.register_key(cote) = "ll-#{cote.downcase.tr('–', '-')}"

      def self.register(cote, run, date, extra = {})
        span = "#{date['not_before']}–#{date['not_after']}"
        Manuscript.new(key: register_key(cote), shelfmark: "Archives nationales, LL #{cote}", repository: ARCHIVES,
                       holding_place: PARIS, orig_place: PARIS,
                       title: "Registre capitulaire de Notre-Dame de Paris, AN LL #{cote}, #{span}",
                       works: ["Registres capitulaires de Notre-Dame de Paris"].freeze, date: date,
                       language: "lat",
                       extra: { "image_run" => "FRAN_0393 #{run.min}–#{run.max}" }.merge(extra).freeze)
      end

      LL127_128_DATE = "1497-1504 (after LL 126's 1493-1497 to the series end 1504; its pages date " \
                       "sessions of 1501-1503)"

      REGISTERS = [
        ["105", 9060..9727, dated(1326, 1352, "1326-1352")],
        ["106A", 9728..10_061, dated(1356, 1361, "1356-1361")],
        ["106B", 1..292, dated(1362, 1364, "1362-1364")],
        ["107", 10_062..10_712, dated(1367, 1370, "1367-1370")],
        ["108A", 10_713..10_988, dated(1392, 1394, "1392-1394")],
        ["108B", 293..522, dated(1397, 1399, "1397-1399")],
        ["109A", 523..744, dated(1399, 1401, "1399-1401")],
        ["109B", 745..1048, dated(1401, 1405, "1401-1405")],
        ["109C", 1049..1252, dated(1405, 1407, "1405-1407")],
        ["110", 1253..1932, dated(1407, 1411, "1407-1411")],
        ["111", 1933..2340, dated(1412, 1414, "1412-1414")],
        ["112", 2341..2886, dated(1414, 1424, "1414-1424")],
        ["113", 2887..3280, dated(1425, 1432, "1425-1432")],
        ["114", 3281..3640, dated(1433, 1437, "1433-1437")],
        ["115", 3641..4350, dated(1440, 1444, "1440-1444")],
        ["116", 4351..5204, dated(1445, 1459, "1445-1459")],
        ["117", 5205..5722, dated(1450, 1454, "1450-1454")],
        ["118", 10_989..11_818, dated(1453, 1456, "1453-1456"), { "volume" => "minutes" }],
        ["119", 11_819..13_000, dated(1456, 1460, "1456-1460")],
        ["120", 13_001..13_732, dated(1460, 1465, "1460-1465")],
        ["121", 5723..6580, dated(1465, 1474, "1465-1474")],
        ["122", 6581..7124, dated(1474, 1481, "1474-1481")],
        ["123–124", 7125..7933, dated(1481, 1489, "1481-1489")],
        ["125", 7935..8390, dated(1489, 1493, "1489-1493")],
        ["126", 8391..9059, dated(1493, 1497, "1493-1497")],
        ["127–128", 13_733..14_578, dated(1497, 1504, LL127_128_DATE)]
      ].freeze

      MANUSCRIPTS = REGISTERS.map { |cote, run, date, extra| register(cote, run, date, extra || {}) }.freeze
      RUNS = REGISTERS.to_h { |cote, run, *| [register_key(cote), run] }.freeze

      # The pages named without an AN image number (class note, Identity).
      NAMED = { /\ALL123_\d+_(?:Left|Right)\z/ => "ll-123-124", /\A\d+_Main_frame\z/ => "ll-108a",
                /\A\d+_(?:Left|Right)\z/ => "ll-125" }.freeze
      FRAN = /\AFRAN_0393_(\d+)_L\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: "e-ndp",
        name: "e-NDP — the chapter registers of Notre-Dame of Paris, 1326–1504 (PAGE ground truth)",
        license: "CC BY 4.0 — the Zenodo record's licence field (cc-by-4.0), read 2026-12-25. Cite: Claustre, " \
                 "Smith, Torres Aguilar, Bretthauer, Brochard, Canteaut, Cottereau, Delivré, Denglos, Jolivet, " \
                 "Julerot, Kouamé, Lusset, Massoni, Nadiras, Perreaux, Regazzi, Treglia (2023), The e-NDP " \
                 "project: collaborative digital edition of the Chapter registers of Notre-Dame of Paris " \
                 "(1326-1504), doi:10.5281/zenodo.7575693. Page images not ingested.",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "page-xml"
      )

      def self.manifest = MANIFEST

      def self.keep?(rel) = KEEP.match?(rel)

      # The register key a page stem belongs to, or nil.
      def self.register_of(stem)
        if (match = FRAN.match(stem))
          number = match[1].to_i
          return RUNS.find { |_, run| run.cover?(number) }&.first
        end
        NAMED.find { |pattern, _| pattern.match?(stem) }&.last
      end

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: "zenodo 7575693", zip_url: ZIP_URL, metadata_url: nil,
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

      def record_metadata = { "doi" => DOI }

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        Dir.glob("HTR_Ground-Truth/**/*", File::FNM_DOTMATCH, base: workdir).sort.each do |rel|
          path = File.join(workdir, rel)
          next unless File.file?(path)

          case classify(rel)
          in [:page, key] then pages[key] << PageFile.new(label: File.basename(rel, ".xml"), path: path)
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
        return [:stray, "outside the deposit's page_xml folder"] unless File.dirname(rel) == PAGE_DIR
        return [:by_rule, "Windows folder debris (desktop.ini)"] if name.casecmp?("desktop.ini")
        return [:stray, "not a PAGE file"] unless name.end_with?(".xml")

        key = self.class.register_of(File.basename(name, ".xml"))
        key ? [:page, key] : [:stray, "no register's image run or name pattern holds this page"]
      end
    end
  end
end
