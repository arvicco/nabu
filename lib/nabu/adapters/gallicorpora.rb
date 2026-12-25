# frozen_string_literal: true

require "nokogiri"

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # The Gallicorpora ground-truth sets (the Gallic(orpor)a project,
    # funded by the BnF DataLab; Simon Gabay and Ariane Pinche project
    # managers, Noé Leroy transcriber; on the CREMMA infrastructure): two
    # sibling git repositories of the GitHub organisation Gallicorpora —
    # HTR-MSS-15e-Siecle (French manuscripts) and HTR-incunable-15e-siecle
    # (French incunabula and early prints) — each a sample of five to
    # twenty pages from each of a dozen Gallica items, keyed by hand in
    # eScriptorium as ground truth for handwriting and print recognition,
    # following the SegmOnto layout guidelines and the CREMMALAB
    # transcription norms (graphemic: abbreviations kept as signs, u/v and
    # i/j not distinguished, long s kept in the prints).
    #
    # The two repositories share one layout, so one class carries them:
    # this base owns the fetch, the census and the item table; one thin
    # subclass per repository owns its record (slug, URL, transcription
    # note).
    #
    # == Delivery grains (each tree at main, censused 2026-12-25)
    #
    # data/<ark>/ holds per page <ark>_f<view>.jpg (the image),
    # <ark>_f<view>.xml (the ALTO v4 page as transcribed) and
    # <ark>_f<view>.chocomufin.xml (the page after the CI rewrote every
    # character through table.csv — derived). ACCEPTED: the plain .xml.
    # data/<ark>.xml is a TEI file the project's alto2tei built from the
    # pages, its header filled from the BnF catalogue (title, author,
    # date, shelfmark, place and printer of a print): READ for its header
    # only — its body is a derived copy of the pages. data/<ark>.txt is a
    # derived plain-text copy: REJECTED. The fetch is a sparse git clone of
    # data/*.xml and data/*/*.xml minus the chocomufin copies, so neither
    # images, derived copies nor the .txt are transferred; present anyway,
    # each is skipped by rule. A folder with no TEI header beside it, and a
    # file of another kind, are unrecognized.
    #
    # == Identity
    #
    # urn:nabu:<slug>:<ark> (the Gallica ark of the item: btv1b… for a
    # manuscript or a print digitised by the manuscripts department,
    # bpt6k… for a print); pages in natural order of their file stems;
    # passages <page>.l<n> (the HtrGroundTruth ALTO rule).
    #
    # == Axes
    #
    # Dates: the TEI header's sourceDesc/bibl/date (the BnF catalogue's:
    # "1401-1500", "1285-1315", "1493") — the copying or printing date,
    # :structured, no class; where the catalogue record was not found the
    # item is undated (never the set's century). Places: for a print the
    # header's pubPlace — the place of printing, the catalogue's brackets
    # (a place supplied from outside the book) dropped — rides orig_place;
    # a manuscript's header names no origin. The holding library (BnF,
    # Paris) rides repository/holding_place, never a place claim.
    # Language: the copy's date dates its language (the cremma-medieval
    # rule: fro when the date opens before the registry's 1330 seam, frm
    # from it); an undated item rides frm, the language the set's own
    # record names (htr-united.yml "language: frm, fra"). Kind: the
    # header's title (metadata "works"), folded through config/kind_map.yml.
    #
    # == License (read first-hand 2026-12-25)
    #
    # Each repository carries LICENSE "CC0 1.0 Universal" (GitHub shows
    # CC0-1.0), but its own htr-united.yml — the record it publishes to the
    # HTR-United catalogue — says "license: name: CC-BY 4.0 url:
    # https://creativecommons.org/licenses/by/4.0/", and every TEI header
    # says <availability status="restricted" n="cc-by"> with the CC BY 4.0
    # licence URL. The stricter of the two is taken → attribution. Cite:
    # Gabay, S., Pinche, A., Leroy, N., Christensen, K., Gallic(orpor)a.
    class Gallicorpora < HtrGroundTruth
      FORMAT = :alto
      SPARSE_PATHS = ["/data/*.xml", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"].freeze
      DATA_DIR = "data"
      DERIVED_SUFFIX = ".chocomufin.xml"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      TEXT_STRING = /<String\b[^>]*\bCONTENT="[^"]+"/
      MANUSCRIPTS = [].freeze # read from the TEI headers (#manuscripts)
      BNF = "Bibliothèque nationale de France"
      # The catalogue harvester's "nothing found" fillers.
      NOT_FOUND = ["Digitised resource not found in BnF catalogue.", "Information not available."].freeze
      # The registry's Old/Middle French seam (nabu-lects frm [1330, 1600]).
      MIDDLE_FRENCH_FROM = 1330
      CITE = "Cite: Gabay, S., Pinche, A., Leroy, N., Christensen, K., Gallic(orpor)a, " \
             "https://github.com/Gallicorpora"

      def self.manifest = self::MANIFEST

      def self.repo_url = "https://github.com/Gallicorpora/#{self::REPO}"

      # The license text every set's manifest carries.
      def self.license_text(repo)
        "CC BY 4.0 — the repository's LICENSE says CC0 1.0 Universal, but its htr-united.yml " \
          "(\"license: name: CC-BY 4.0\", https://creativecommons.org/licenses/by/4.0/) and every TEI " \
          "header (availability n=\"cc-by\") say CC BY 4.0; the stricter is taken. Read 2026-12-25. " \
          "#{CITE}; https://github.com/Gallicorpora/#{repo}. Page images not ingested."
      end

      # A header value, nil for empty or a "not found" filler.
      def self.value(node)
        text = node&.text.to_s.gsub(/\s+/, " ").strip
        text.empty? || NOT_FOUND.include?(text) ? nil : Normalize.nfc(text)
      end

      # A catalogue date as bounds: "1401-1500", "1493"; nil otherwise.
      def self.date_for(raw)
        case raw.to_s
        when /\A(\d{4})\s*-\s*(\d{4})\z/ then dated(Integer(::Regexp.last_match(1), 10),
                                                    Integer(::Regexp.last_match(2), 10), raw)
        when /\A(\d{4})\z/ then dated(Integer(raw, 10), Integer(raw, 10), raw)
        end
      end

      # A catalogue imprint place without its supplied-place brackets
      # ("[Paris" → "Paris").
      def self.imprint_place(raw)
        return nil if raw.nil?

        place = raw.delete("[]").strip
        place.empty? ? nil : place
      end

      # The title without the catalogue's incipit/explicit ("… Début : « …").
      def self.title_for(raw)
        raw.to_s.split(/\s*Début\s*:/).first.to_s.strip
      end

      def self.language_for(date)
        return "frm" if date.nil?

        date["not_before"] < MIDDLE_FRENCH_FROM ? "fro" : "frm"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: self.class.repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      # One item per data/<ark>.xml TEI header.
      def manuscripts(workdir)
        @manuscripts ||= {}
        @manuscripts[File.expand_path(workdir)] ||= read_manuscripts(File.expand_path(workdir))
      end

      private

      def read_manuscripts(workdir)
        data = File.join(workdir, DATA_DIR)
        return [] unless File.directory?(data)

        Dir.children(data).sort.filter_map do |name|
          path = File.join(data, name)
          next unless name.end_with?(".xml") && File.file?(path)

          manuscript_for(File.basename(name, ".xml"), header(path))
        end
      end

      # The teiHeader alone, namespaces dropped (the body is a derived copy
      # of the pages and is never parsed).
      def header(path)
        xml = SourceRead.utf8_file(path, label: manifest.id)
        cut = xml.index("</teiHeader>") or raise Nabu::ParseError, "#{path}: no teiHeader"
        doc = Nokogiri::XML("#{xml[0, cut]}</teiHeader></TEI>")
        doc.remove_namespaces!
        doc.at_xpath("//teiHeader") or raise Nabu::ParseError, "#{path}: no teiHeader"
      end

      def manuscript_for(ark, head)
        bibl = head.at_xpath(".//sourceDesc/bibl")
        ident = head.at_xpath(".//sourceDesc/msDesc/msIdentifier")
        title = self.class.title_for(self.class.value(bibl&.at_xpath("title")))
        idno = self.class.value(ident&.at_xpath("idno"))
        repository = self.class.value(ident&.at_xpath("repository")) || (BNF if idno&.start_with?(BNF))
        settlement = self.class.value(ident&.at_xpath("settlement")) || ("Paris" if repository == BNF)
        raw_date = self.class.value(bibl&.at_xpath("date"))
        date = self.class.date_for(raw_date)
        shelfmark = idno.nil? || idno.start_with?(repository.to_s) ? idno : "#{repository}, #{idno}"
        Manuscript.new(
          key: self.class.page_key(ark), shelfmark: shelfmark || ark, repository: repository,
          holding_place: settlement, orig_place: orig_place(bibl), title: title.empty? ? ark : title,
          works: title.empty? ? [] : [title].freeze, date: date, language: self.class.language_for(date),
          extra: {
            "ark" => ark, "gallica" => "https://gallica.bnf.fr/ark:/12148/#{ark}",
            "author" => self.class.value(bibl&.at_xpath("author")),
            "catalogue_date" => (raw_date if date.nil?),
            "upstream_language" => self.class.value(head.at_xpath(".//langUsage/language"))
          }.merge(print_facts(bibl)).compact.freeze
        )
      end

      # A manuscript names no origin; a print's subclass reads its imprint.
      def orig_place(_bibl) = nil

      def print_facts(_bibl) = {}

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        known = manuscripts(workdir).to_h { |m| [m.extra.fetch("ark"), m.key] }
        data = File.join(workdir, DATA_DIR)
        (File.directory?(data) ? Dir.children(data).sort : []).each do |name|
          path = File.join(data, name)
          if File.directory?(path)
            census_folder(path, "#{DATA_DIR}/#{name}", known[name], pages, by_rule, strays)
          elsif name.end_with?(".txt")
            by_rule << "#{DATA_DIR}/#{name}: a derived plain-text copy of the pages"
          elsif !name.end_with?(".xml")
            strays << "#{DATA_DIR}/#{name}: not a TEI header or a page folder"
          end
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by { |page| self.class.natural_key(page.label) } },
                   by_rule: by_rule, strays: strays)
      end

      def census_folder(dir, prefix, key, pages, by_rule, strays)
        Dir.children(dir).sort.each do |name|
          rel = "#{prefix}/#{name}"
          if key.nil?
            strays << "#{rel}: no TEI header data/#{File.basename(dir)}.xml beside its folder"
          elsif name.end_with?(DERIVED_SUFFIX)
            by_rule << "#{rel}: the CI's character-table rewrite of a page (derived, not the transcription)"
          elsif name.match?(IMAGE)
            by_rule << "#{rel}: page image (never ingested)"
          elsif name.end_with?(".xml") && !SourceRead.utf8_file(File.join(dir, name), label: manifest.id)
                                                     .match?(TEXT_STRING)
            by_rule << "#{rel}: layout only — every line's CONTENT empty (segmentation ground truth, no text)"
          elsif name.end_with?(".xml")
            pages[key] << PageFile.new(label: File.basename(name, ".xml"), path: File.join(dir, name))
          else
            strays << "#{rel}: not an ALTO page"
          end
        end
      end

      def record_metadata = { "project" => "https://github.com/Gallicorpora" }
    end

    # Gallicorpora's French manuscripts: eleven BnF manuscripts, ten of the
    # 15th century and its edges (fr. 1376 of 1285–1315 with Florimont and
    # Erec et Enide; Arsenal 5103 of the 16th century, Budé's Institution
    # du prince) — Christine de Pizan, the Légende dorée, the Vie des
    # saints, Wauquelin's Alexandre, Berinus, the Guesclin romance, the
    # Baudouin de Flandres, a fabulous chronicle of France.
    #
    # Reconciliation (the full tree at 707a106f, 2026-12-25): 11 folders →
    # 11 documents; 85 pages; 5,937 TextLines, none empty → 5,937
    # passages. The repository's htr-united.yml: 5,937 lines over 85 files
    # — exact.
    class GallicorporaManuscripts < Gallicorpora
      REPO = "HTR-MSS-15e-Siecle"
      TRANSCRIPTION = "keyed by hand (Noé Leroy), graphemic (CREMMALAB norms: abbreviations kept, u/v and " \
                      "i/j not distinguished), aligned to the page images in eScriptorium"
      MANIFEST = Nabu::SourceManifest.new(
        id: "gallicorpora-manuscripts",
        name: "Gallicorpora — French manuscripts of the 15th century, line transcriptions",
        license: license_text(REPO), license_class: "attribution",
        upstream_url: "https://github.com/Gallicorpora/#{REPO}", parser_family: "alto-escriptorium"
      )
    end

    # Gallicorpora's French incunabula: thirteen BnF prints of 1483–1525
    # (Vérard's Paris editions, Lyon and Tours and Nantes printers) — the
    # Quatre fils Aymon, Valentin et Orson, the Vie des saints, the grant
    # Boèce, Laurentius Valla's fables, the Évangiles des quenouilles,
    # Meschinot's Lunettes des princes, Gringoire, Brant, Suso's Orloge de
    # sapience, the Mirouer de la redemption.
    #
    # Reconciliation (the full tree at 6e050f91, 2026-12-25): 13 folders →
    # 13 documents; 149 pages; 7,608 TextLines, 1 empty → 7,607 passages.
    # The repository's htr-united.yml: 7,608 lines over 149 files — exact.
    class GallicorporaIncunabula < Gallicorpora
      REPO = "HTR-incunable-15e-siecle"
      TRANSCRIPTION = "keyed by hand, graphemic (CREMMALAB norms: abbreviations kept, long s kept, u/v and " \
                      "i/j not distinguished), aligned to the page images in eScriptorium"
      MANIFEST = Nabu::SourceManifest.new(
        id: "gallicorpora-incunabula",
        name: "Gallicorpora — French incunabula and early prints, 1483–1525, line transcriptions",
        license: license_text(REPO), license_class: "attribution",
        upstream_url: "https://github.com/Gallicorpora/#{REPO}", parser_family: "alto-escriptorium"
      )

      private

      # The place of printing (the catalogue's imprint).
      def orig_place(bibl) = self.class.imprint_place(self.class.value(bibl&.at_xpath("pubPlace")))

      def print_facts(bibl)
        { "imprint_place" => self.class.value(bibl&.at_xpath("pubPlace")),
          "printer" => self.class.value(bibl&.at_xpath("publisher")) }
      end
    end
  end
end
