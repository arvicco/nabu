# frozen_string_literal: true

require "csv"

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # cremma-medii-aevi — CREMMA Medii Aevi (formerly CREMMA-Medieval-LAT;
    # Thibault Clérice, Malamatenia Vlachou-Efstathiou, Alix Chagué, on
    # the CREMMA infrastructure), the git repository
    # github.com/HTR-United/CREMMA-Medieval-LAT: four to seventeen pages
    # from each of 21 Latin manuscripts of the 12th–16th centuries, keyed
    # by hand in eScriptorium as ground truth for handwriting recognition —
    # medicine (the De coitu tradition, De urinis, the Tractatus de
    # sterilitate, charms and the Sortes sanctorum), classical poetry and
    # prose (Martial, the Priapea in Boccaccio's hand, Seneca's letters and
    # Medea, Prudentius and Tibullus, Donatus on Terence), scholastic
    # theology (Rothwell and Wodeham on the Sentences, Plaoul, Abelard's Sic
    # et non), a Book of Hours, the penitential psalms and an Annunciation
    # text. Described in Clérice, Vlachou-Efstathiou, Chagué, "CREMMA Medii
    # Aevi: Literary manuscript text recognition in Latin", Journal of Open
    # Humanities Data 9 (2023), doi:10.5334/johd.97.
    #
    # == What the text is (the README and the htr-united.yml, 2026-12-25)
    #
    # "Transcription is graphematic": a graphemic transcription that keeps
    # the abbreviations and abbreviation signs (pro, pre, the Tironian et,
    # est), reduces ligatures to their letters, keeps the manuscript's
    # spacing and reduces two-part punctuation to ":". Some manuscripts
    # were aligned from existing transcriptions (the Sentences Commentary
    # Text Archive for five, HyperDonat for the Donatus pair) and
    # corrected against the page. Pages are sampled: on some, only part of
    # the page's segmented lines is transcribed (BIS 193, Mazarine 915, UBL
    # 758); the empty lines mint nothing.
    #
    # == Delivery grains (the tree at main, censused 2026-12-25)
    #
    # data/<folder>/ holds per page <stem>.jpg|.jpeg (the image), <stem>.xml
    # (ALTO v4 as transcribed), <stem>.chocomufin.xml (the CI's character-
    # table rewrite — derived) and <stem>.txt (a derived plain-text copy).
    # ACCEPTED: the plain .xml; a page whose every line is empty (Laur.
    # Plut. 53.09, view 0397: segmentation only) is skipped by rule.
    # data-registry.csv (one row per manuscript: shelfmark, folder,
    # notBefore/notAfter, script, content, scribe, origin and the origin's
    # source) is READ as the manuscript table. The fetch is a sparse git
    # clone of data-registry.csv and data/*/*.xml minus the chocomufin
    # copies; images, copies and .txt present anyway are skipped by rule. A
    # folder the registry does not name, and a file of another kind, are
    # unrecognized. The datapaper sources and images are not in the cone.
    #
    # == Identity
    #
    # urn:nabu:cremma-medii-aevi:<folder folded to [a-z0-9-]> (Egerton821 →
    # egerton821, LaurentianusPluteus53.09 → laurentianuspluteus53-09);
    # pages in natural order of their file stems; passages <page>.l<n>
    # (the HtrGroundTruth ALTO rule).
    #
    # == Reconciliation (the full tree at 29252596, 2026-12-25)
    #
    # 21 folders → 21 documents; 121 pages, 1 layout-only → 120; 7,274
    # TextLines, 463 empty (32 on the layout-only page) → 6,811 passages.
    # The README's line table and the repository's htr-united.yml: 7,274
    # lines over 121 files — exact. (The queue's "20–21 manuscripts": the
    # registry and the tree both hold 21.)
    #
    # == Axes
    #
    # Dates: the registry's notBefore/notAfter per manuscript (the copying
    # date; :structured, no class). Places: the registry's Origin — the
    # place the manuscript was written as its cited catalogue states it
    # (Southern France, Wettingen, Padoue/Bologne, Brügge …) — rides
    # orig_place, its source URL origin_source; "Not found" and "N/A" mint
    # nothing. The holding library rides shelfmark only. Language: bare
    # lat for all 21 (the record's "language: lat"), staged lat:med /
    # lat:ren / lat:new by each manuscript's own date band. Kind: the
    # registry's Type (metadata "genre": Medic., Lit., Schol., Gramm.,
    # Eccl.), folded through config/kind_map.yml; the Content rides
    # "works".
    #
    # == License (read first-hand 2026-12-25)
    #
    # The repository's htr-united.yml (its record in the HTR-United
    # catalogue): "license: - name: CC-BY 4.0 url:
    # https://creativecommons.org/licenses/by/4.0/"; no LICENSE file; the
    # README is silent → attribution.
    class CremmaMediiAevi < HtrGroundTruth
      FORMAT = :alto
      REPO_URL = "https://github.com/HTR-United/CREMMA-Medieval-LAT"
      SPARSE_PATHS = ["/data-registry.csv", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"].freeze
      REGISTRY = "data-registry.csv"
      DATA_DIR = "data"
      DERIVED_SUFFIX = ".chocomufin.xml"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      TEXT_STRING = /<String\b[^>]*\bCONTENT="[^"]+"/
      MANUSCRIPTS = [].freeze # read from data-registry.csv (#manuscripts)
      NO_ORIGIN = ["not found", "n/a", ""].freeze
      DOI = "10.5334/johd.97"

      TRANSCRIPTION = "keyed by hand, graphemic (abbreviations and their signs kept, ligatures resolved, the " \
                      "manuscript's spacing kept), aligned to the page images in eScriptorium; some pages " \
                      "only partly transcribed"

      MANIFEST = Nabu::SourceManifest.new(
        id: "cremma-medii-aevi",
        name: "CREMMA Medii Aevi — Latin manuscript transcriptions, 12th–16th c.",
        license: "CC BY 4.0 — the repository's htr-united.yml (\"license: name: CC-BY 4.0\", " \
                 "https://creativecommons.org/licenses/by/4.0/), read 2026-12-25. Cite: Clérice, T., " \
                 "Vlachou-Efstathiou, M., Chagué, A., CREMMA Medii Aevi, Journal of Open Humanities Data 9 " \
                 "(2023), doi:#{DOI}; #{REPO_URL}. Page images not ingested.",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "alto-escriptorium"
      )

      def self.manifest = MANIFEST

      def self.blank?(value) = value.nil? || value.strip.empty?

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      # The manuscripts the data registry names, one per folder.
      def manuscripts(workdir)
        @manuscripts ||= {}
        @manuscripts[File.expand_path(workdir)] ||= read_manuscripts(File.expand_path(workdir))
      end

      private

      def read_manuscripts(workdir)
        path = File.join(workdir, REGISTRY)
        return [] unless File.file?(path)

        CSV.parse(SourceRead.utf8_file(path, label: manifest.id), headers: true).map { |row| manuscript_for(row) }
      end

      def manuscript_for(row)
        folder = row.fetch("Folder").to_s.strip.delete_prefix("#{DATA_DIR}/")
        shelfmark = Normalize.nfc(row.fetch("Longer Shelfmark").strip)
        content = row["Content"]&.strip
        Manuscript.new(
          key: self.class.page_key(folder), shelfmark: shelfmark,
          title: self.class.blank?(content) ? shelfmark : "#{shelfmark} — #{content}",
          works: self.class.blank?(content) ? [] : [Normalize.nfc(content)].freeze,
          orig_place: origin(row["Origin"]), date: date_for(row, folder), language: "lat",
          extra: {
            "upstream_folder" => folder, "shelfmark_id" => row["Shelfmark ID"]&.strip,
            "genre" => row["Type"]&.strip, "script" => row["Script"]&.strip, "scribe" => present(row["Scribe"]),
            "origin_source" => (present(row["OriginSource"]) if origin(row["Origin"])),
            "folio_sampling" => present(row["Folio Sampling"]), "facsimile" => present(row["Link"]),
            "biblissima" => present(row["Biblissima"])
          }.compact.freeze
        )
      end

      def date_for(row, folder)
        from = Integer(row["notBefore"].to_s, 10, exception: false)
        to = Integer(row["notAfter"].to_s, 10, exception: false)
        raise Nabu::ParseError, "#{REGISTRY}: #{folder} has no notBefore/notAfter" if from.nil? || to.nil?

        self.class.dated(from, to, from == to ? from.to_s : "#{from}–#{to}")
      end

      def origin(value)
        text = value.to_s.strip
        NO_ORIGIN.include?(text.downcase) ? nil : Normalize.nfc(text)
      end

      def present(value) = self.class.blank?(value) ? nil : value.strip

      def record_metadata = { "doi" => DOI }

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        known = manuscripts(workdir).to_h { |m| [m.extra.fetch("upstream_folder"), m.key] }
        data = File.join(workdir, DATA_DIR)
        (File.directory?(data) ? Dir.children(data).sort : []).each do |name|
          dir = File.join(data, name)
          next unless File.directory?(dir)

          census_folder(dir, "#{DATA_DIR}/#{name}", known[name], pages, by_rule, strays)
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by { |page| self.class.natural_key(page.label) } },
                   by_rule: by_rule, strays: strays)
      end

      def census_folder(dir, prefix, key, pages, by_rule, strays)
        Dir.children(dir).sort.each do |name|
          rel = "#{prefix}/#{name}"
          if key.nil?
            strays << "#{rel}: not a page of a folder the data registry names"
          elsif name.end_with?(DERIVED_SUFFIX)
            by_rule << "#{rel}: the CI's character-table rewrite of a page (derived, not the transcription)"
          elsif name.end_with?(".txt")
            by_rule << "#{rel}: a derived plain-text copy of a page"
          elsif name.match?(IMAGE)
            by_rule << "#{rel}: page image (never ingested)"
          elsif name.end_with?(".xml") && layout_only?(File.join(dir, name))
            by_rule << "#{rel}: layout only — every line's CONTENT empty (segmentation ground truth, no text)"
          elsif name.end_with?(".xml")
            pages[key] << PageFile.new(label: File.basename(name, ".xml"), path: File.join(dir, name))
          else
            strays << "#{rel}: not an ALTO page"
          end
        end
      end

      def layout_only?(path) = !SourceRead.utf8_file(path, label: manifest.id).match?(TEXT_STRING)
    end
  end
end
