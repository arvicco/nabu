# frozen_string_literal: true

require_relative "cgpg_vert_parser"
require_relative "../fetch/zip_fetch"

module Nabu
  module Adapters
    # Digital Matenagirk Hayots — the fifth-century Classical Armenian
    # authors of the Matenagirk Hayots edition (volumes 1–2, Antelias), OCR'd,
    # lemmatized and POS-tagged by the Digital Matenagirk Hayots project
    # (GREgORI, UCLouvain, with Calfa; 2023–2024): Grigor Lusavorich's
    # homilies, Sahak's canons, Koriun's Life of Mashtots, the Buzandaran,
    # Eznik, Ełišē, Giwt, Mambre, Anania, Yovhannēs Mandakuni, Agatʿangełos,
    # Movsēs Xorenacʿi and Łazar Pʿarpecʿi — the library's first Classical
    # Armenian literary shelf beyond the Bible. A composition of the
    # cgpg-vert family (the same producers' Sketch Engine verticals, read
    # through CgpgVertParser's MATENAGIRK dialect below); the adapter owns
    # identity, the per-author table, dating and the fetch.
    #
    # == The deposit (Zenodo 14841249, v1.0.0, 2025-02-09)
    #
    # One MatenagirkHayots.zip, one top directory (mh_zenodo_20250208/,
    # stripped by ZipFetch) of 39 files: per author, three deliveries of the
    # same edition pages —
    #
    #   MH_1_<vol>_<nn>_<Name>_HYE_text.vert   the vertical: one <w> block per
    #                                          token, form / folded form /
    #                                          segmented analysis / lemma / POS
    #   MH_1_<vol>_<nn>_<Name>_HYE_text.txt    the plain text by edition line
    #   MH_1_<vol>_<nn>_<Name>_HYE_ocr.txt     the raw OCR, line-by-line with
    #                                          its locator lines ("_ocr..txt"
    #                                          for five authors, verbatim)
    #
    # The vertical is the document (it alone carries the lemma and POS); the
    # 26 plain-text and raw-OCR files are the same pages without analysis,
    # skipped by rule and counted (discovery_skips).
    #
    # == Identity and grain
    #
    #   document urn  urn:nabu:matenagirk:<name>         one per author file
    #                                                    (koriun, gregor-lus, …)
    #   passage urn   <document-urn>:p<ed. page>         one per page of the
    #                                                    printed edition
    #
    # The vertical marks the author (its <doc id>) and the edition page on
    # every token; three small files add a section label (Giwt's and
    # Anania's paragraph numbers, Mambre's "text T, chap. C, par. P"). The
    # edition page is the one grain every file carries, so it is the
    # passage; the section labels ride the passage ("sections", in page
    # order) and group its text into lines. Upstream numbers three of
    # Mambre's paragraphs out of sequence (par. 47 before 43, 27 after 96, 17
    # after 116 — the print's numbers misread); the labels are kept
    # verbatim, and the page grain is what keeps the text in reading order.
    #
    # The vertical marks no work boundary inside an author's file, so the
    # document is the author's file, declared coarse: most files are one work
    # (Koriun, the Buzandaran, Eznik, Movsēs, Łazar, Agatʿangełos), but
    # Sahak's adds two letters to his canons, Ełišē's adds homilies and
    # commentaries to the History of Vardan, and Mandakuni's and Grigor's
    # are collections of discourses. Carving them needs a curated page plan
    # (the cgpg precedent), none of which upstream publishes.
    #
    # == Tokens and the lemma tier
    #
    # Tokens ride the passage as {form, lemma, analysis, pos, section}: the
    # dialect takes the fourth column (the bare lemma) as the lemma and keeps
    # the third (the segmented analysis — "զ@բան@ն", "այր (արանց)") where it
    # differs. Upstream on its own analysis (the record description, read
    # 2026-12-13): "Text transcriptions (OCR; accuracy 99,81%) and linguistic
    # analysis (lemmatization and POS-tagging; accuracy under evaluation) are
    # performed with AI models developed within the scope of the project,
    # with minimal manual proofreading of the results" — machine OCR, machine
    # lemmas: lemma_tier silver.
    #
    # == Reconciliation (dry parse of the whole deposit, 2026-12-13)
    #
    # 13 documents / 2,136 passages (edition pages) / 570,388 token rows:
    # 570,366 tokens (570,263 lemmatized; 551,176 rows with a letter), 22
    # empty-form rows (Agatʿangełos), 0 lost; 26 files skipped by rule. Upstream
    # advertises "2.319 pages and 542.410 wordforms": the page figure counts
    # the processed PDF pages (front matter, introductions and blank leaves
    # included — the edition pages run 7–2395 with gaps), the vertical holds
    # 2,136 edition pages with text; the wordform figure is smaller than the
    # token rows because punctuation and apparatus marks are rows too. Every
    # author file and every row is taken.
    #
    # == Dating and places
    #
    # Every <doc id> reads "MH 5th Cent. Arm. Auth. - <author>": upstream's
    # own attributed era for every author → "date" {401–500, class
    # composition, raw the label} on the :structured lane. Transcribed, not
    # corrected: Movsēs Xorenacʿi's date is disputed (5th vs 8th c.) and the
    # Agatʿangełos compilation is late fifth century at the earliest; the
    # deposit's label stands for both. The deposit names no place.
    #
    # == Fetch and license
    #
    # One immutable versioned-record file through ZipFetch under a hard
    # sha256 pin, verified between download and any tree mutation (the
    # record lists md5 0deccf69fab83ccb80fb3fdef8ae74d4; the sha256 measured
    # on the 2026-12-13 download agreed with it). The record's license
    # field: cc-by-4.0 ("Creative Commons Attribution 4.0 International") →
    # attribution.
    class Matenagirk < Nabu::Adapter
      SLUG = "matenagirk"
      LANGUAGE = "xcl"
      URN_PREFIX = "urn:nabu:matenagirk:"
      RECORD_URL = "https://zenodo.org/records/14841249"
      ZIP_URL = "https://zenodo.org/api/records/14841249/files/MatenagirkHayots.zip/content"
      RELEASE_SHA256 = "104465e24ed59853c9bed579538a38d31e9f20b8a78ca21fe33e305061207c2a"

      # MH_1_<vol>_<nn>_<Name>_HYE_text.vert
      MEMBER = /\AMH_1_(\d)_(\d\d)_(.+)_HYE_text\.vert\z/
      # The other two deliveries of the same pages.
      OTHER_GRAIN = /\AMH_1_\d_\d\d_.+_HYE_(?:text\.txt|ocr\.+txt)\z/

      ED_PAGE = /ed\. page (\d+)/
      # "text 1, chap. 2, par. 27 (ed. page 1111 - word id 5)" → the label
      # before the parenthesis; "ed. page 229 - PDF page 1 (word id 1)" has none.
      SECTION = /\A(.+?)\s*\(ed\. page/

      MATENAGIRK = CgpgVertParser::Dialect.new(
        label: SLUG,
        position: lambda { |id|
          page = id[ED_PAGE, 1] or next nil
          [Integer(page, 10), id[SECTION, 1]]
        },
        lemma_column: 3, analysis_column: 2, bare_forms: true, line_key: "section"
      )

      # The deposit's doc id carries the era for every author.
      DOC_ERA = /\AMH (\d+)th Cent\./

      OCR_NOTE = "Machine OCR of the printed edition (upstream: accuracy 99.81%, minimal manual " \
                 "proofreading); lemma and POS are automatic (accuracy under evaluation)."

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Digital Matenagirk Hayots — fifth-century Classical Armenian authors (OCR, lemmatized)",
        license: "CC BY 4.0 (Zenodo record 14841249 license field cc-by-4.0, \"Creative Commons " \
                 "Attribution 4.0 International\", verified 2026-12-13; cite GREgORI and Calfa, " \
                 "Texts of the Digital Matenagirk Hayots project (5th century), v1.0.0, 2025)",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "cgpg-vert",
        credit: "Digital Matenagirk Hayots project (GREgORI, UCLouvain; Calfa), Zenodo 14841249, " \
                "from Matenagirk Hayots vols. 1–2."
      )

      # Per author file (the file name's <nn>): the work(s) the file holds,
      # named from the file's own opening headings, and the census's genre
      # label where the file is one genre (nil = a mixed file, no claim).
      WORKS = {
        "01" => { work: "Yačaxapatum čaṙkʿ — the discourses attributed to Gregory the Illuminator",
                  genre: "homilies" },
        "02" => { work: "Canons (55 chapters), with the replies to the letters of Proclus and of Acacius", genre: nil },
        "03" => { work: "The Life of Mashtots (Patmutʿiwn varucʿ ew mahuan Mesropay)", genre: "vita" },
        "04" => { work: "Buzandaran Patmutʿiwnkʿ (the Epic Histories)", genre: "history" },
        "05" => { work: "Ełc aładancʿ (Refutation of the Sects)", genre: "refutation" },
        "06" => { work: "History of Vardan and the Armenian War, with the homilies and other works " \
                        "attributed to Ełišē", genre: nil },
        "07" => { work: "Letter of Bishop Giwt to Vačʿē", genre: "letter" },
        "08" => { work: "Discourses (Čaṙkʿ)", genre: "homilies" },
        "09" => { work: "On the mystery of the consummation of the Apostle Peter", genre: nil },
        "10" => { work: "Discourses (Čaṙkʿ)", genre: "homilies" },
        "11" => { work: "History of the Armenians (Agatʿangełos)", genre: "history" },
        "12" => { work: "History of the Armenians in three books", genre: "history" },
        "13" => { work: "History of the Armenians (Łazar Pʿarpecʿi)", genre: "history" }
      }.freeze

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "MatenagirkHayots.zip", zip_url: ZIP_URL, metadata_url: nil,
          state_subdir: "", state_file: Nabu::ZipFetch::STATE_FILE
        )]
      end

      # "MH_1_2_12_Movses_Khor_HYE_text.vert" → "movses-khor"; nil outside the shape.
      def self.key_of(filename)
        match = File.basename(filename).match(MEMBER) or return nil
        match[3].downcase.tr("_", "-")
      end

      # +pin+ overrides the release sha (tests; a future re-pin drill).
      def initialize(pin: RELEASE_SHA256)
        super()
        @pin = pin
      end

      # One ref per author vertical, in the deposit's own order (volume,
      # author number).
      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        members(workdir).sort_by { |path| File.basename(path) }.each do |path|
          yield Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}#{self.class.key_of(path)}",
                                      path: File.expand_path(path), metadata: {})
        end
      end

      # The plain-text and raw-OCR deliveries of the same pages: counted and
      # named, never documents.
      def discovery_skips(workdir)
        others = files(workdir).select { |path| File.basename(path).match?(OTHER_GRAIN) }
        notes = others.map do |path|
          "#{File.basename(path)}: the same edition pages as the author's vertical, without " \
            "lemma or POS (plain text / raw OCR)"
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: others.size, notes: notes)
      end

      def parse(document_ref)
        match = File.basename(document_ref.path).match(MEMBER)
        volume = CgpgVertParser.new(dialect: MATENAGIRK).pages(document_ref.path)
        author = volume.doc_id.to_s.split(" - ", 2).last
        entry = WORKS.fetch(match[2], {})
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: [author, entry[:work]].compact.join(" — "),
          metadata: metadata(volume, author, entry, match)
        )
        volume.pages.each_value.with_index do |page, index|
          document << passage(document_ref.id, index, page)
        end
        document
      rescue Nabu::ValidationError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir, stream: true,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "matenagirk fetch failed into #{workdir}: #{e.message}"
      end

      private

      def passage(urn, sequence, page)
        sections = page.tokens.filter_map { |token| token["section"] }.uniq
        annotations = { "ed_page" => page.number, "sections" => (sections unless sections.empty?),
                        "tokens" => page.tokens }.compact
        Nabu::Passage.new(urn: "#{urn}:p#{page.number}", language: LANGUAGE, sequence: sequence,
                          text: page.text, annotations: annotations)
      end

      def metadata(volume, author, entry, match)
        era = volume.doc_id.to_s[DOC_ERA, 1]
        century = era && Integer(era, 10)
        {
          "doc_id" => volume.doc_id, "author" => author, "work" => entry[:work],
          "mh_volume" => Integer(match[1], 10), "mh_number" => match[2],
          "facets" => entry[:genre] && { "genre" => { "value" => entry[:genre], "raw" => entry[:work] } },
          "date" => century && { "not_before" => ((century - 1) * 100) + 1, "not_after" => century * 100,
                                 "raw" => volume.doc_id[/\AMH (\d+th Cent\.)/, 1], "class" => "composition" },
          "text_nature" => "machine-ocr", "ocr_note" => OCR_NOTE,
          "empty_form_tokens" => volume.empty_form_tokens, "lost_tokens" => volume.lost_tokens
        }.compact
      end

      def members(workdir)
        files(workdir).select { |path| self.class.key_of(path) }
      end

      def files(workdir)
        Dir.glob(File.join(workdir, "MH_*")).select { |path| File.file?(path) }
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "matenagirk: downloaded MatenagirkHayots.zip misses the release sha256 pin (expected " \
              "#{@pin}, got #{fetch.sha}) — Zenodo record 14841249 is versioned-immutable; verify " \
              "the record and re-pin only after reading it"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "zenodo 14841249 sha pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end
    end
  end
end
