# frozen_string_literal: true

require_relative "page_xml_parser"
require_relative "../fetch/file_fetch"
require_relative "../zip_reader"

module Nabu
  module Adapters
    # cometa — COMETA, "Corpus de l'occitan médiéval comparatif et annoté:
    # Provence et Languedoc", ed. Marinus Wiedner (Freiburg), Zenodo record
    # 15300719 (DOI 10.5281/zenodo.15300719, 2025-05-01, the only version;
    # record language "pro"). Old Occitan prose and verse from 17
    # manuscripts in Carcassonne, Toulouse, the BnF and the British Library:
    # Flamenca, the Leys d'amors, the Song of the Albigensian Crusade, three
    # witnesses of the Vida de sant Honorat, two of the Roman de Philomena,
    # the lives of Douceline, Elzéar, Delphine and Enimia, Barlaam, the
    # Gospel of Nicodemus, the Aurillac arbitration sentences of 1280 and
    # 1298, the Mulomedicina and more — the library's first Old Occitan
    # literature of size.
    #
    # == What the text is (the record, read first-hand 2026-12-13)
    #
    # Corrected HTR. The record: "Ce corpus a été créé à l'aide d'un modèle
    # de Transkribus … « Old Occitan Handwriting » (Wiedner 2023) … Le taux
    # d'erreur des caractères est de 2,6% sur l'ensemble d'apprentissage et
    # de 3,51% sur l'ensemble de validation. Après la transcription
    # automatique, j'ai revu et corrigé les textes manuellement." — the
    # editor reviewed and corrected every text by hand; no second pass or
    # error rate after correction is claimed. The conventions are the
    # editor's: word division after the DOM (Dictionnaire de l'occitan
    # médiéval), scriptura continua split but no apostrophes inserted
    # ("<lost> est transcrit comme <l ost>"), vowels kept except u → v by
    # phonological criteria ("<chaualier> a été changé en <chavalier>"),
    # and "j'ai résolu les abréviations". All of that is upstream's; the
    # lines are taken exactly as given, in upstream's reading order, with
    # its [...] lacuna marks — nothing cleaned.
    #
    # == Delivery grains (the record's 51 files, censused 2026-12-13)
    #
    # Per manuscript: a .txt (17, 3.87 MB together), a .pdf (17, the page
    # images with the transcription, 2.1–271 MB each) and an .xlsx of
    # UD-UPOS tokens (17 + 4 "-verifié" sheets: four texts' tags checked by
    # hand, the rest pre-annotated by the COLaF tagger); and one
    # page-xml.zip (32,701,580 B) holding all 17 manuscripts as Transkribus
    # PAGE 2013 exports: page-xml/<folder>/page/<NNNN>_<image>.xml per page
    # image (2,701 pages) beside each folder's metadata.xml and mets.xml.
    # ACCEPTED: page-xml.zip — the one artifact carrying the page grain, so
    # every passage cites the page it stands on. The .txt files are exact
    # exports of the same regions (verified 2026-12-13: 5,069 regions, all
    # identical but two that differ only by an empty line), so they are a
    # rejected grain, never fetched; so are the PDFs (the same pages as
    # images) and the xlsx tag sheets (a token-annotation layer, mostly
    # machine tags — a possible later enrichment, not text). Inside the
    # zip, metadata.xml and mets.xml (Transkribus document records: doc
    # id, uploader, page file list — no dates, places or folio labels) are
    # skipped by rule; anything else that is not a page of a known folder is
    # unrecognized.
    #
    # The zip names six folders "Français_<n>" in CP850 bytes (ç = 0x87) and
    # three manuscripts' page files with CP850 accents, without the Unicode
    # path field: unzip and bsdtar cannot write them on APFS. So the zip is
    # stored VERBATIM (FileFetch, md5-pinned to the record) and read
    # in-process with Nabu::ZipReader, whose names stay binary; folder names
    # decode as UTF-8 when valid, else CP850.
    #
    # == Identity: document = manuscript
    #
    # urn:nabu:cometa:<key> — upstream's folder name downcased, ç → c,
    # _ → - (bmc-34, francais-1049, naf-11151, harley-7403 …). One document
    # per manuscript, deliberately coarse: five manuscripts carry several
    # works (Français 1049, 13504, 13509, NAF 11151, Harley 7403) but
    # upstream marks no work boundary in the text, so a split would be our
    # own editorial table; the works upstream lists ride the "works"
    # metadata (and the kind fold) instead.
    #
    # Passages follow the page's physical layout, from upstream's lines:
    #   verse-lines    one passage per written line, cited
    #                  p<page>.r<region>.l<line> — manuscripts written one
    #                  verse to a line (Flamenca, the Crusade song, the three
    #                  Honorat witnesses, Enimia, the Latin 901 planctus);
    #   prose-regions  one passage per text region, cited p<page>.r<region>,
    #                  its lines joined by line breaks — prose, and verse
    #                  written run-on (the Harley 3041 tenso, Harley 7403's
    #                  poems, the NAF 11180 planh).
    # <page> is the 4-digit sequence the page file opens with: the page
    # image's place in the manuscript's Transkribus document, which is also
    # the page of the record's PDF for that manuscript (one PDF page per
    # image). It is NOT a folio number — no folio labels exist anywhere in
    # the deposit. Regions and lines count from 1 in upstream's reading
    # order (the page-xml family); an empty line mints nothing but keeps its
    # number.
    #
    # Search form (conventions §9, the derivation contract): prose regions
    # keep their line breaks and line-end hyphens verbatim; text_normalized
    # is minted over ::search_source — a hyphen at a line end joins the two
    # halves, other breaks become spaces — a pure function of the stored
    # text. A word split across two regions or pages stays split.
    #
    # == Reconciliation (the full zip through this adapter, 2026-12-13)
    #
    # 17 folders = the record's 17 manuscripts ("8 textes écrits en Provence
    # et 9 en Languedoc") → 17 documents; 2,701 pages; 34 metadata/mets
    # members skipped by rule; 0 unrecognized. Passages 50,101: 46,969
    # verse lines in the seven verse-lines manuscripts + 3,132 regions in
    # the ten prose-regions ones; 758,787 whitespace tokens — exactly the
    # token count of the record's 17 .txt exports. The record advertises no
    # line or token count of its own (its 190,000 tokens are the HTR
    # model's training set, not this corpus), so the manuscript count is
    # the one upstream figure to reconcile, and it holds.
    #
    # == Overlap with held Old Occitan text
    #
    # One manuscript is held in another form. The UD old-occitan-cronoc
    # treebank is the Roman de Philomena of BL Additional 21218 (manuscript
    # B), built from THIS corpus's transcription: its README says the
    # COMETA text "was checked against the manuscript and manually
    # segmented into sentences and tokens", with some readings corrected.
    # Both are kept, because they are different layers of one witness. The
    # treebank gives corrected and annotated sentences; this source gives
    # the manuscript's own lines and pages. The other UD Old Occitan
    # treebank (CorAG, seven Gascon legal texts) and the held Occitan
    # dictionaries do not overlap with this source.
    #
    # == Axes
    #
    # Language pro (Old Occitan, the registry anchor; the record's own
    # language field, and the code the UD Old Occitan treebanks use).
    # Dates and places: the deposit carries none per manuscript — the
    # description groups the texts as "8 … en Provence et 9 en Languedoc"
    # without saying which, and its one year pair (the Aurillac sentences,
    # "1280 et 1298") dates two acts inside NAF 11151, not the manuscript;
    # the holding library rides "repository", never a place. Both layers
    # are postured pending on catalogue research. Kind: upstream's work
    # titles ride "works" ("; "-joined) and fold through
    # config/kind_map.yml.
    #
    # == License (read first-hand 2026-12-13)
    #
    # The record's license field is cc-by-4.0 (Creative Commons Attribution
    # 4.0 International) → attribution. Cite: Wiedner, Marinus (ed.) (2025):
    # COMETA, https://zenodo.org/records/15300719.
    class Cometa < Nabu::Adapter
      LANGUAGE = "pro"
      URN_PREFIX = "urn:nabu:cometa:"
      RECORD = "15300719"
      DOI = "10.5281/zenodo.15300719"
      ZIP_NAME = "page-xml.zip"
      ZIP_URL = "https://zenodo.org/api/records/#{RECORD}/files/#{ZIP_NAME}/content".freeze
      # The record's own published checksum (md5:baa078dede6d51abc813bf5a65e514a4;
      # sha256 614c69ee9458cb370b3adc85673a18e90b8a4ab03a5697e16a45b12a60c4ed42
      # at the 2026-12-13 download).
      ZIP_MD5 = "baa078dede6d51abc813bf5a65e514a4"

      TRANSCRIPTION = "Transkribus HTR (the editor's Old Occitan Handwriting model, CER 2.6% " \
                      "training / 3.51% validation), then reviewed and corrected by hand; " \
                      "abbreviations resolved, words divided after the DOM, u/v regularized"

      PAGE_MEMBER = %r{\Apage-xml/([^/]+)/page/(\d{4})_[^/]*\.xml\z}n
      FOLDER_RECORD = %r{\Apage-xml/([^/]+)/(metadata\.xml|mets\.xml)\z}n

      Manuscript = Data.define(:folder, :key, :shelfmark, :repository, :works, :witness, :layout)

      def self.manuscript(folder, shelfmark, repository, works, layout, witness: nil)
        key = folder.downcase.tr("ç_", "c-")
        Manuscript.new(folder: folder, key: key, shelfmark: shelfmark, repository: repository,
                       works: works.freeze, witness: witness, layout: layout)
      end

      BNF = "Bibliothèque nationale de France, Paris"
      BL = "British Library, London"

      # The 17 manuscripts as the record describes them: shelfmark, the works
      # it names (titles verbatim, witness sigla split off), and the layout
      # read from the transcription itself (one verse per line, or run-on).
      MANUSCRIPTS = [
        manuscript("BmC-34", "Carcassonne, Bibliothèque municipale, 34",
                   "Bibliothèque municipale de Carcassonne", ["Le Roman de Flamenca"], :verse),
        manuscript("BmT-2884", "Toulouse, Bibliothèque municipale, 2884",
                   "Bibliothèque municipale de Toulouse", ["Las leys d’amors"], :prose),
        manuscript("Arsenal_6355", "Paris, BnF, Arsenal 6355", BNF, ["La Vida de Santa Enimia"], :verse),
        manuscript("Français_1049", "Paris, BnF, Français 1049", BNF,
                   ["Trepas du roy Robert de Sicile, comte de Provence",
                    "Libre de vicis et de vertutz, rédaction A", "Barlam et Josaphas"], :prose),
        manuscript("Français_2232", "Paris, BnF, Français 2232", BNF, ["Roman de Philomena"], :prose,
                   witness: "P"),
        manuscript("Français_13503", "Paris, BnF, Français 13503", BNF, ["La vie de sainte Douceline"], :prose),
        manuscript("Français_13504", "Paris, BnF, Français 13504", BNF,
                   ["Vie de saint Elzéar", "Traduction d’une vision de Marguerite d’Oingt",
                    "Vie de Sainte Delphine"], :prose),
        manuscript("Français_13509", "Paris, BnF, Français 13509", BNF,
                   ["Vida de sant Honorat", "Fragment de sermon, en occitan",
                    "Début d’une prétendue Lettre de Jesus Crist"], :verse, witness: "R"),
        manuscript("Français_25425", "Paris, BnF, Français 25425", BNF,
                   ["Chanson de la Croisade contre les Albigeois"], :verse),
        manuscript("Latin_901", "Paris, BnF, Latin 901", BNF,
                   ["Version occitane des Plaintes de la Vierge"], :verse),
        manuscript("NAF_6195", "Paris, BnF, NAF 6195", BNF, ["La vida de sant Honorat"], :verse, witness: "M"),
        manuscript("NAF_11151", "Paris, BnF, NAF 11151", BNF,
                   ["Les sentences arbitrales entre l’abbé de Saint-Géraud et les consuls de cette " \
                    "ville (1280 et 1298)", "traduction occitane de la Mulomedicina", "la recepta del vi"],
                   :prose),
        manuscript("NAF_11180", "Paris, BnF, NAF 11180", BNF, ["Planh de la Vierge"], :prose),
        manuscript("Additional_10323", "London, British Library, Additional 10323", BL,
                   ["La vida de sant Honorat"], :verse, witness: "O"),
        manuscript("Additional_21218", "London, British Library, Additional 21218", BL,
                   ["Roman de Philomena"], :prose, witness: "B"),
        manuscript("Harley_3041", "London, British Library, Harley 3041", BL,
                   ["Tenson entre Aicart et Girard"], :prose),
        manuscript("Harley_7403", "London, British Library, Harley 7403", BL,
                   ["Traduction occitane de l’Évangile de Nicodème",
                    "traduction occitane (version B) du poème français sur les quinze signes de la fin " \
                    "du monde : Los XV signes que veno",
                    "traduction occitane de la légende du bois de la Croix", "traité de diététique en occitan",
                    "le repentir du pécheur", "doctrinal"], :prose)
      ].freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: "cometa",
        name: "COMETA — Corpus de l'occitan médiéval comparatif et annoté: Provence et Languedoc (Wiedner)",
        license: "CC BY 4.0 — the Zenodo record's license field (cc-by-4.0), read 2026-12-13. Cite: " \
                 "Wiedner, Marinus (ed.) (2025): COMETA : Corpus de l'occitan médiéval comparatif et " \
                 "annoté: Provence et Languedoc, https://zenodo.org/records/15300719, " \
                 "doi:10.5281/zenodo.15300719. Manuscript images (in the record's PDFs) not ingested.",
        license_class: "attribution",
        upstream_url: "https://zenodo.org/records/#{RECORD}",
        parser_family: "page-xml"
      )

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(label: ZIP_NAME, zip_url: ZIP_URL, metadata_url: nil,
                                            state_subdir: "", state_file: Nabu::FileFetch::STATE_FILE)]
      end

      # The search derivation (conventions §9): a line-end hyphen joins the
      # word's halves, every other line break reads as a space. Identity on
      # a single line.
      def self.search_source(text) = text.gsub("-\n", "").tr("\n", " ")

      # Decoded folder name of a zip member: UTF-8 when valid, else CP850
      # (the deposit's "Fran\x87ais" folders), NFC.
      def self.folder_name(bytes)
        utf8 = bytes.dup.force_encoding(Encoding::UTF_8)
        name = utf8.valid_encoding? ? utf8 : bytes.dup.force_encoding(Encoding::IBM850).encode(Encoding::UTF_8)
        Normalize.nfc(name)
      end

      # +pin+ overrides the zip's md5 (tests; a re-pin on a new record version).
      def initialize(pin: ZIP_MD5)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = zip_path(workdir) or return
        census = census(path)
        MANUSCRIPTS.select { |m| census[:pages].key?(m.folder) }.map do |manuscript|
          Nabu::DocumentRef.new(source_id: MANIFEST.id, id: "#{URN_PREFIX}#{manuscript.key}",
                                path: File.expand_path(path), metadata: { "manuscript" => manuscript.folder })
        end.sort_by(&:id).each(&block)
      end

      def discovery_skips(workdir)
        path = zip_path(workdir) or return DiscoverySkips.new
        census = census(path)
        DiscoverySkips.new(
          skipped_by_rule: census[:records].size, unrecognized: census[:strays].size,
          notes: census[:records].map { |name| "#{name}: Transkribus document record (not a page)" } +
                 census[:strays].map { |name| "#{name}: not a page of a known manuscript" }
        )
      end

      def parse(document_ref)
        manuscript = MANUSCRIPTS.find { |m| m.folder == document_ref.metadata.fetch("manuscript") }
        pages = census(document_ref.path)[:pages].fetch(manuscript.folder)
        reader = reader_for(document_ref.path)
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, canonical_path: document_ref.path,
          title: "#{manuscript.shelfmark} — #{manuscript.works.join('; ')}",
          metadata: metadata_for(manuscript, pages.size)
        )
        pages.each do |sequence, entry|
          page = PageXmlParser.new.parse_xml(reader.extract(entry).force_encoding(Encoding::UTF_8),
                                             label: "#{manuscript.folder} page #{sequence}")
          append_page(document, manuscript, sequence, page)
        end
        raise Nabu::ParseError, "#{document_ref.id}: no transcribed lines" if document.empty?

        document
      rescue Nabu::ZipReader::Error, Nabu::ValidationError => e
        raise Nabu::ParseError, "#{document_ref.path}: #{e.message}"
      end

      # One zip, md5-verified against the record BETWEEN download and any
      # tree mutation; a 304 replays the stored pin and touches nothing.
      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::FileFetch.new(url: ZIP_URL, dir: workdir, filename: ZIP_NAME,
                                    attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        fetch.prepare!
        verify_pin!(fetch)
        guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
        fetch.complete!
        notes = fetch.not_modified? ? "not modified (304)" : "md5 pin verified, sha256 #{fetch.sha}"
        Nabu::FetchReport.new(sha: fetch.sha, fetched_at: Time.now,
                              notes: [notes, attic_notes(fetch.atticked)].compact.join("; "))
      rescue Nabu::FileFetch::Error => e
        raise Nabu::FetchError, "cometa fetch failed into #{workdir}: #{e.message}"
      end

      private

      def zip_path(workdir)
        path = File.join(workdir, ZIP_NAME)
        File.file?(path) ? path : nil
      end

      def reader_for(path)
        @readers ||= {}
        @readers[[path, File.mtime(path)]] ||= Nabu::ZipReader.new(File.binread(path))
      end

      # {pages: {folder => [[sequence, entry], …] in page order},
      #  records: [names], strays: [names]} over the zip's members.
      def census(path)
        @censuses ||= {}
        @censuses[[path, File.mtime(path)]] ||= build_census(reader_for(path))
      end

      def build_census(reader)
        known = MANUSCRIPTS.map(&:folder)
        pages = Hash.new { |hash, key| hash[key] = [] }
        records = []
        strays = []
        reader.entries.each do |entry|
          next if entry.name.end_with?("/")

          if (match = PAGE_MEMBER.match(entry.name)) && known.include?(folder = self.class.folder_name(match[1]))
            pages[folder] << [match[2], entry]
          elsif (match = FOLDER_RECORD.match(entry.name)) && known.include?(self.class.folder_name(match[1]))
            records << display_name(entry.name)
          else
            strays << display_name(entry.name)
          end
        end
        { pages: pages.transform_values { |list| list.sort_by(&:first) }, records: records.sort, strays: strays.sort }
      end

      def display_name(bytes)
        bytes.split("/".b).map { |part| self.class.folder_name(part) }.join("/")
      end

      def metadata_for(manuscript, page_count)
        {
          "upstream_folder" => manuscript.folder,
          "shelfmark" => manuscript.shelfmark,
          "repository" => manuscript.repository,
          "works" => manuscript.works.join("; "),
          "witness" => manuscript.witness,
          "layout" => manuscript.layout == :verse ? "verse-lines" : "prose-regions",
          "pages" => page_count,
          "transcription" => TRANSCRIPTION,
          "zenodo_record" => RECORD,
          "doi" => DOI
        }.compact
      end

      def append_page(document, manuscript, sequence, page)
        page.regions.each_with_index do |region, region_ordinal|
          citation = "p#{sequence}.r#{region_ordinal + 1}"
          if manuscript.layout == :verse
            region.lines.each_with_index do |line, line_ordinal|
              next if line.text.strip.empty?

              append(document, "#{citation}.l#{line_ordinal + 1}", line.text,
                     "region_id" => region.id, "line_id" => line.id)
            end
          else
            lines = region.lines.map(&:text).reject { |text| text.strip.empty? }
            next if lines.empty?

            append(document, citation, lines.join("\n"), "region_id" => region.id, "lines" => lines.size)
          end
        end
      end

      def append(document, citation, text, annotations)
        text = Normalize.nfc(text)
        document << Nabu::Passage.new(
          urn: "#{document.urn}:#{citation}", language: LANGUAGE, text: text,
          text_normalized: Normalize.search_form(self.class.search_source(text), language: LANGUAGE),
          annotations: annotations, sequence: document.size
        )
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.md5 == @pin

        raise Nabu::FetchError,
              "cometa: #{ZIP_NAME} misses the record's published md5 (expected #{@pin}, got #{fetch.md5}) — " \
              "Zenodo files are immutable, so this is corruption or a new record version; read " \
              "https://doi.org/#{DOI} and re-pin ZIP_MD5 only after re-censusing"
      end
    end
  end
end
