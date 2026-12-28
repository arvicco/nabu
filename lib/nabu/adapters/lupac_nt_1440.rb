# frozen_string_literal: true

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # lupac-nt-1440 — "HTR Winter School 2023/2024 - Medieval Czech - New
    # Testament of Martin Lupáč (ONB Cod. 3304)" (Zenodo record 10619017,
    # DOI 10.5281/zenodo.10619017, v1.0.1, published 2024-02-05): a semi-
    # diplomatic transcription, line by line, of ten runs of folios of an
    # Old Czech New Testament manuscript written in 1440 (Vienna, ÖNB Cod.
    # 3304; "1440, 320 × 210 mm, Old Czech" — the record), the copy that
    # carries the Utraquist redaction of the Czech New Testament made under
    # the direction of Martin Lupáč (d. 1468) in the 1430s. Transcribed by
    # the participants of the HTR Winter School 2023/2024 in Vienna over
    # Transkribus PyLaia output (each page's Creator: "PyLaia@Transkribus
    # Platform … model_id=49812"), corrected by hand to status FINAL; the
    # record's first creator, Anna Michalcová, led the group. The first Old
    # Czech MANUSCRIPT text in the library (the 1488 Prague Bible GT from
    # the same school is a print).
    #
    # == What the text is
    #
    # Semi-diplomatic: long s, the ¬ line-break hyphen, the ḡ / ṡ / ṙ
    # abbreviation and superscript marks stay as keyed; decorated initials
    # are not keyed (Matthew opens "niha" — the K is the painted initial).
    # Transkribus tags carry abbreviation expansions (722), superscripts
    # (44), person names (7) and one unclear span; they ride per-line
    # annotations over the verbatim line. NFC at the boundary, nothing else.
    #
    # == Delivery grains (the record's eleven files, read 2026-12-28)
    #
    # Ten zips, one per transcriber, named <n>_<Name>_<folios>_<book>_pdf.zip
    # (133,644–217,138 bytes, 1,888,726 together; md5 as the record states,
    # sha256 pinned below) — despite "_pdf" each holds ONLY PAGE 2013 XML,
    # one file per manuscript page (p002–p011, ten pages a zip; no image,
    # no PDF), under one top directory, plus CITATION.cff (the authors; a
    # placeholder DOI 10.5281/zenodo.1234 — not read). ACCEPTED: the ten
    # text pages of each zip. REJECTED by rule: p001.xml in five zips — the
    # PDF export's cover, a 927-byte page with status NEW and no TextRegion.
    # Anything else in the tree is unrecognized. The page images stay with
    # the ÖNB (not in the deposit). No normalized-text export exists.
    #
    # == Identity: document = one transcriber's run of folios
    #
    # urn:nabu:lupac-nt-1440:<first folio>-<last folio> (e.g. 1r-5v), ten
    # documents, each titled with the record's own book and verse range.
    # Pages are folios: the record gives each run's folio range, every run
    # is ten sides and every zip numbers them p002–p011, so p<NNN> is the
    # (NNN−2)th side after the run's first folio (Katscher's 182v and 183r
    # carry the manuscript's own foliation as a region — 182v, 183 — which
    # confirms it). Vassmar's run is written "265-270r": ten sides end at
    # 270r only from 265v, so it starts there (declared, inferred). A
    # passage is a TextLine, cited <folio>.r<region>.l<line> (the
    # HtrGroundTruth PAGE rule): urn:nabu:lupac-nt-1440:1r-5v:1r.r1.l2.
    # Every region is kept; its layout type rides "block_type" — upstream
    # types regions only in Katscher's run (heading = the running head
    # "Prwa K∙ Tymoteowi" / "Kapitola II ∙", paragraph = a text column; the
    # foliation region untyped); elsewhere the running head is the first
    # line of the first column (declared, not guessed).
    #
    # == Bible references: lines only
    #
    # The deposit marks no book, chapter or verse: no structure tags, no
    # verse milestones. Chapter rubrics are keyed as text ("kapitola
    # prwnie", "Kap vi", "Trze.kap.ij") and the running heads name the
    # book, so they are searchable, but nothing is mined into the house's
    # verse references; each document carries the record's range verbatim
    # ("Mt 1,1 - Mt 6,16") as metadata "passage_range".
    #
    # == Reconciliation (all ten zips, 2026-12-28)
    #
    # 105 page files: 100 text pages (status FINAL) + 5 cover stubs (by
    # rule); 7,689 TextLines, 3 empty (each mints nothing, keeping its
    # number) → 10 documents / 7,686 passages: 1r-5v 755, 51v-56r 780,
    # 66v-71r 780, 118r-122v 779, 90r-94v 777, 34r-38v 750, 182v-187r 776,
    # 159v-164r 761, 230v-235r 768, 265v-270r 760. The record advertises
    # ten transcribed runs of folios, all ten held.
    #
    # == Axes
    #
    # Date: 1440, the manuscript's own (the record: "1440"), on every
    # document (MetadataDates :structured, no class — the artifact's date).
    # Place: Bohemia (orig_place) — the Czech redaction's home, declared
    # coarse at country grain; Vienna is where the codex is kept
    # (holding_place, never a place claim). Language: cs, staged cs:old by
    # the whole-source override (config/lect_overrides.yml). Kind:
    # scripture (config/kind_map.yml). Martin Lupáč rides "redactor" — the
    # redaction was made under his direction; the scribe is not named.
    #
    # == License (read first-hand 2026-12-28)
    #
    # The Zenodo record's license field: cc-by-4.0 ("Creative Commons
    # Attribution 4.0 International"). The deposited CITATION.cff states
    # no licence.
    class LupacNt1440 < HtrGroundTruth
      FORMAT = :page
      RECORD = "10619017"
      DOI = "10.5281/zenodo.10619017"
      RECORD_URL = "https://zenodo.org/records/#{RECORD}".freeze
      FILES_URL = "https://zenodo.org/api/records/#{RECORD}/files".freeze
      SHELFMARK = "Vienna, Österreichische Nationalbibliothek, Cod. 3304"
      LANGUAGE = "cs"
      DATE = dated(1440, 1440, "1440")
      ORIGIN = "Bohemia"
      REDACTOR = "Martin Lupáč (d. 1468) — the Utraquist redaction of the Czech New Testament made " \
                 "under his direction in the 1430s"
      TRANSCRIPTION = "semi-diplomatic, keyed over Transkribus PyLaia output and corrected by hand " \
                      "(status FINAL) by the HTR Winter School 2023/2024, Vienna; abbreviation and " \
                      "superscript marks kept, expansions as annotations"

      # The Transkribus tags kept as line annotations, by their annotation key.
      SPAN_KEYS = { "abbrev" => "abbreviations", "textStyle" => "superscript", "person" => "persons",
                    "unclear" => "unclear" }.freeze

      PAGE_FILE = /\Ap(\d{3})\.xml\z/
      FIRST_TEXT_PAGE = 2

      # One zip of the record: its name, md5 (the record's), sha256 (pinned
      # 2026-12-28), the run's first folio, its number of sides, the
      # record's own line (folios · range · transcriber, verbatim) and the
      # books it carries.
      Section = Data.define(:zip, :md5, :sha256, :first_folio, :sides, :record_folios, :passage_range,
                            :transcriber, :books) do
        def stem = zip.delete_suffix(".zip")
        def url = "#{FILES_URL}/#{zip}/content"
      end

      SECTIONS = [
        Section.new(zip: "1_Julie_Mizerova_1r-5v_Mt_pdf.zip", md5: "d76790f9e962939b7a800afcf93b6fc3",
                    sha256: "e202829a82be9c86e02058c1f43d0e77f5523d3575b0f63642a5df9f5319b825",
                    first_folio: "1r", sides: 10, record_folios: "1r-5v", passage_range: "Mt 1,1 - Mt 6,16",
                    transcriber: "Julie Mizerová", books: ["Matthew"]),
        Section.new(zip: "2_Leon_Glaser_51v-56r_Mk_L_pdf.zip", md5: "b3f771437194000314062b1777b1d8d6",
                    sha256: "593d29b66f0e5a767e15b7c1b6721218568f9d932a4af22df1413d55e7a7e6ac",
                    first_folio: "51v", sides: 10, record_folios: "51v-56r", passage_range: "Mc, L",
                    transcriber: "Leon Glaser", books: %w[Mark Luke]),
        Section.new(zip: "3_Martina_Kramaric_66v-71r_L_pdf.zip", md5: "9ca07d6d40106870937005da730fec03",
                    sha256: "ca899446522e55127891dac0fbabac1e3c2d93fe8bd72b387be87a88df98c399",
                    first_folio: "66v", sides: 10, record_folios: "66v-71r", passage_range: "L",
                    transcriber: "Martina Kramaric", books: ["Luke"]),
        Section.new(zip: "4_Jozef_Miklos_118r-122v_predmluva_k_R_R_pdf.zip",
                    md5: "740184145a4b99ffd860737d94e542e9",
                    sha256: "29b1231a661ec6339b342a5e7269d41410ccf83030ff3871d7aa562f433367bb",
                    first_folio: "118r", sides: 10, record_folios: "118r-122v",
                    passage_range: "Preface of Romans, R", transcriber: "Jozef Mikloš", books: ["Romans"]),
        Section.new(zip: "5_Eliska_Penkavova_90r-94v_J_pdf.zip", md5: "44c94d6ab33c276adaf0f94c071db74c",
                    sha256: "9b4b75b3c91db5a5e36564a41dcf9bb8bc6b5005ccf179d174309540fc278b05",
                    first_folio: "90r", sides: 10, record_folios: "90r-94v",
                    passage_range: "the beginning of John's Gospel", transcriber: "Eliška Pěnkavová",
                    books: ["John"]),
        Section.new(zip: "6_Klara_Vucicova_34r_38v_Mc_pdf.zip", md5: "22cf42ae00065888594b2eaa2978351a",
                    sha256: "f106d2d7814b21f250d2080669733909d5339c0c8c1b287f40fe618bed18f360",
                    first_folio: "34r", sides: 10, record_folios: "34r-38v",
                    passage_range: "the beginning of Marc's Gospel", transcriber: "Klára Vučicová",
                    books: ["Mark"]),
        Section.new(zip: "7_Daniel_Katscher_182v-187r_1T_pdf.zip", md5: "1280e8528a83ba38ba96aa7b2fc137d0",
                    sha256: "602ab2fb0a11b25364592dfa473a40d4ac12d76f7662da4005f0eae26be5446e",
                    first_folio: "182v", sides: 10, record_folios: "182v-187r", passage_range: "1Ti",
                    transcriber: "Daniel Katscher", books: ["1 Timothy", "2 Timothy"]),
        Section.new(zip: "8_Martina_Spevackova_159v-164r_ListGalatskym_pdf.zip",
                    md5: "c375abe8e8194c685003fbf0518f53e5",
                    sha256: "6f342237df9857370a116c8d94eb2f97fa74483222cd0cdd564279edd8950fb3",
                    first_folio: "159v", sides: 10, record_folios: "159v-164r",
                    passage_range: "Gl, Epistle to the Galatians", transcriber: "Martina Spěváčková",
                    books: ["Galatians"]),
        Section.new(zip: "9_Eva_Pasackova_230v-235r_SkutkyApostolske_pdf.zip",
                    md5: "a838e838e389ceb8b2df83f1a29f466a",
                    sha256: "81811c4001b0918ed16d3ebc76e907263b050dd6e89763ca7ad18dfdd3cce8b1",
                    first_folio: "230v", sides: 10, record_folios: "230v-235r", passage_range: "Act",
                    transcriber: "Eva Pasáčková", books: ["Acts"]),
        # The record writes "265-270r"; ten sides end at 270r only from 265v.
        Section.new(zip: "10_Martina_Vassmar_265-270r_Zj_pdf.zip", md5: "7e30b232915e453694edc0b15f570834",
                    sha256: "b3d2df096971d93976f486a796faff2c87d1b87241f2afae8c9b7c66b09f7288",
                    first_folio: "265v", sides: 10, record_folios: "265-270r", passage_range: "Ap",
                    transcriber: "Martina Vassmar", books: ["Revelation"])
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "lupac-nt-1440",
        name: "New Testament of Martin Lupáč (1440; ÖNB Cod. 3304) — HTR Winter School 2023/2024 " \
              "Medieval Czech ground truth",
        license: "CC BY 4.0 — the Zenodo record's license field (cc-by-4.0, \"Creative Commons " \
                 "Attribution 4.0 International\"), read 2026-12-28; the deposited CITATION.cff states " \
                 "no licence. Cite: Michalcová, Spěváčková, Kramarić, Mikloš, Mizerová, Katscher, " \
                 "Filipová, Pasáčková, Vassmar, Pěnkavová, Glaser, Vučičová, HTR Winter School 2023/2024 " \
                 "- Medieval Czech - New Testament of Martin Lupáč (ONB Cod. 3304), doi:#{DOI}. " \
                 "Images: ÖNB (not ingested).",
        license_class: "attribution",
        upstream_url: "https://doi.org/#{DOI}",
        parser_family: "page-xml"
      )

      def self.manifest = MANIFEST

      # "51v" + 3 sides → "53r".
      def self.folio_after(first, offset)
        number, side = first.match(/\A(\d+)([rv])\z/).captures
        index = (Integer(number, 10) * 2) + (side == "v" ? 1 : 0) + offset
        "#{index / 2}#{index.odd? ? 'v' : 'r'}"
      end

      def self.last_folio(section) = folio_after(section.first_folio, section.sides - 1)

      def self.section_key(section) = "#{section.first_folio}-#{last_folio(section)}"

      MANUSCRIPTS = SECTIONS.map do |section|
        Manuscript.new(
          key: section_key(section), shelfmark: SHELFMARK,
          repository: "Österreichische Nationalbibliothek", holding_place: "Vienna", orig_place: ORIGIN,
          title: "New Testament of Martin Lupáč (1440), ff. #{section_key(section).sub('-', '–')}: " \
                 "#{section.passage_range}",
          works: section.books, date: DATE, language: LANGUAGE,
          extra: { "redactor" => REDACTOR, "transcriber" => section.transcriber,
                   "folio_range" => section.record_folios, "passage_range" => section.passage_range,
                   "upstream_zip" => section.zip }.freeze
        )
      end.freeze

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        SECTIONS.map do |section|
          Nabu::Adapter::HttpProbeTarget.new(label: section.zip, zip_url: section.url, metadata_url: nil,
                                             state_subdir: section.stem, state_file: Nabu::ZipFetch::STATE_FILE)
        end
      end

      def initialize(zip_fetch: ->(**kwargs) { Nabu::ZipFetch.new(**kwargs) }, sleeper: ->(s) { sleep(s) })
        super()
        @zip_fetch = zip_fetch
        @sleeper = sleeper
      end

      # The ten zips, one at a time, ZENODO_PACE_SECONDS apart, each into
      # its own subdirectory (the zip's stem; ZipFetch drops the single top
      # directory), its body checked against the pinned sha256 BEFORE the
      # tree is touched — a changed deposit is a loud failure.
      def fetch(workdir, progress: nil, force: false)
        results = SECTIONS.each_with_index.map do |section, index|
          @sleeper.call(ZENODO_PACE_SECONDS) if index.positive?
          fetch_section(workdir, section, progress: progress, force: force)
        end
        atticked = results.flat_map { |_, result| result[:atticked] }
        fresh = results.count { |_, result| !result[:not_modified] }
        Nabu::FetchReport.new(
          sha: Digest::SHA256.hexdigest(results.map { |_, result| result[:sha] }.join("\n")),
          fetched_at: Time.now,
          notes: ["#{fresh} of #{SECTIONS.size} zips unpacked", attic_notes(atticked)].compact.join("; ")
        )
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "lupac-nt-1440 fetch failed into #{workdir}: #{e.message}"
      end

      # A PAGE line's Transkribus tags as annotations over the verbatim
      # line (abbreviation expansions, superscripts, person names, unclear).
      def line_facts(_manuscript, _page, line)
        extra = {}
        line.spans.group_by(&:tag).each do |tag, spans|
          name = SPAN_KEYS[tag] || next
          list = spans.filter_map { |span| span_annotation(tag, span) }
          extra[name] = list unless list.empty?
        end
        [nil, extra]
      end

      private

      def record_metadata = { "doi" => DOI }

      def fetch_section(workdir, section, progress:, force:)
        dir = File.join(workdir, section.stem)
        fetch = @zip_fetch.call(url: section.url, dir: dir, attic_dir: File.join(workdir, ATTIC_DIRNAME, section.stem),
                                http: self.class.zenodo_http, progress: progress)
        begin
          fetch.prepare!
          verify_sha!(section, fetch)
          guard_mass_deletion!(dir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        [section, { sha: fetch.sha, atticked: fetch.atticked, not_modified: fetch.not_modified? }]
      end

      def verify_sha!(section, fetch)
        return if fetch.not_modified? || fetch.sha == section.sha256

        raise Nabu::FetchError, "lupac-nt-1440: #{section.zip}: sha256 #{fetch.sha}, pinned #{section.sha256} — " \
                                "the deposit changed; re-read the record before fetching"
      end

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        stems = SECTIONS.to_h { |section| [section.stem, section] }
        Dir.children(workdir).sort.each do |name|
          next if name.start_with?(".") || name == ATTIC_DIRNAME

          dir = File.join(workdir, name)
          section = stems[name]
          unless section && File.directory?(dir)
            strays << "#{name}: not a zip of the record"
            next
          end
          census_section(section, dir, pages, by_rule, strays)
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by(&:path) },
                   by_rule: by_rule, strays: strays)
      end

      def census_section(section, dir, pages, by_rule, strays)
        key = self.class.section_key(section)
        Dir.children(dir).sort.each do |name|
          next if name.start_with?(".")

          rel = "#{section.stem}/#{name}"
          path = File.join(dir, name)
          number = name[PAGE_FILE, 1]&.then { |digits| Integer(digits, 10) }
          if number.nil?
            strays << "#{rel}: not a PAGE page of the record"
          elsif !SourceRead.utf8_file(path, label: manifest.id).include?("<TextRegion")
            by_rule << "#{rel}: an empty page stub (no text region — the PDF export's cover)"
          elsif number < FIRST_TEXT_PAGE || number >= FIRST_TEXT_PAGE + section.sides
            strays << "#{rel}: a page outside the record's folio range #{section.record_folios}"
          else
            folio = self.class.folio_after(section.first_folio, number - FIRST_TEXT_PAGE)
            pages[key] << PageFile.new(label: folio, path: path)
          end
        end
      end

      def span_annotation(tag, span)
        return if tag == "textStyle" && span.attributes["superscript"] != "true"

        entry = { "offset" => span.offset, "length" => span.length, "form" => Normalize.nfc(span.form) }
        entry["expansion"] = Normalize.nfc(span.attributes["expansion"].to_s) if tag == "abbrev"
        entry
      end
    end
  end
end
