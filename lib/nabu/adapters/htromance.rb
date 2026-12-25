# frozen_string_literal: true

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # The HTRomance sets (the HTRomance project, funded by the BnF DataLab
    # 2022 call for 2023; project management Thibault Clérice and Alix
    # Chagué; on the CREMMA infrastructure): four sibling git repositories
    # of the GitHub organisation HTRomance-Project — medieval-french,
    # medieval-latin, middle-ages-in-spain, medieval-italian — each a
    # sample of about ten columns from each of a dozen to thirty BnF
    # manuscripts of the 9th–16th centuries, keyed by hand in eScriptorium
    # as ground truth for handwriting recognition, following the SegmOnto
    # layout guidelines and the CREMMA graphemic transcription guidelines
    # (Pinche, Journal of Open Humanities Data 2023, hal-03828353): the
    # abbreviations are kept as signs, u/v and i/j are not distinguished.
    #
    # The four repositories share one organisation and one layout, so one
    # class carries them: this base owns the fetch, the census and the
    # manuscript table; one thin subclass per repository owns its record
    # (slug, URL, line count) and its language rule.
    #
    # == Delivery grains (each tree at main, censused 2026-12-25)
    #
    # data/<manuscript folder>/ holds, per page image: <stem>.jpg (the
    # image), <stem>.xml (the ALTO v4 page as transcribed) and
    # <stem>.chocomufin.xml (the same page after the repository's CI
    # rewrote every character through table.csv into the shared
    # CREMMA-generic character set — a derived normalization). ACCEPTED:
    # the plain .xml (the transcribers' own characters). The fetch is a
    # sparse git clone of README.md and data/*/*.xml minus the chocomufin
    # copies, so neither images nor the derived copies are transferred;
    # present anyway, each is skipped by rule (counted, named). A folder in
    # data/ the README's table does not name, and a file of another
    # extension, are unrecognized.
    #
    # == The manuscript table (README.md, between BeginTable and EndTable)
    #
    # The repository's README carries the corpus table its CI regenerates:
    # Shelfmark (linked to Gallica) · Links (the data/ folder) · Range (the
    # folios) · Type (prose/vers …) · Century · Color · Pages · Main Zones ·
    # Lines · Characters · Genre · Content (the work, "_" when unnamed). It
    # is read from the fetched tree, never copied into code; a folder named
    # by two rows (BnF fr. 13568 carries Joinville and Froissart) is one
    # manuscript with both works.
    #
    # == Identity
    #
    # urn:nabu:<slug>:<folder, diacritics folded, [a-z0-9-]> (bnf-smith-
    # lesouëf-12 → bnf-smith-lesouef-12); pages in natural order of their
    # file stems; passages <page>.l<n> (the HtrGroundTruth ALTO rule).
    #
    # == Axes
    #
    # Dates: the table's Century per manuscript — the copying date
    # (:structured, no class); never one date for a set. Places: the
    # holding library (BnF, Paris) rides shelfmark/repository/
    # holding_place, never an origin; no origin is stated. Language: the
    # subclass's rule over the century (French) or the manuscript (Spain,
    # Italy). Kind: the table's Content (metadata "works") and Genre
    # (metadata "genre"), folded through config/kind_map.yml.
    #
    # == License (read first-hand 2026-12-25)
    #
    # Each repository's htr-united.yml (the record it publishes to the
    # HTR-United catalogue): "license: name: CC-BY 4.0 url:
    # https://creativecommons.org/licenses/by/4.0/"; medieval-italian also
    # carries the CC BY 4.0 legal code as LICENSE. The READMEs state no
    # licence of their own. → attribution. Cite: Clérice, T., Chagué, A.
    # et al., HTRomance [Data set], https://htromance-project.github.io/.
    class Htromance < HtrGroundTruth
      FORMAT = :alto
      SPARSE_PATHS = ["/README.md", "/data/*/*.xml", "!/data/*/*.chocomufin.xml"].freeze
      DATA_DIR = "data"
      README = "README.md"
      DERIVED_SUFFIX = ".chocomufin.xml"
      IMAGE = /\.(jpe?g|png|tiff?)\z/i
      TEXT_STRING = /<String\b[^>]*\bCONTENT="[^"]+"/
      MANUSCRIPTS = [].freeze # read from the tree's README (#manuscripts)
      BNF = "Bibliothèque nationale de France"
      PROJECT_URL = "https://htromance-project.github.io/"
      CITE = "Cite: Clérice, T., Chagué, A. et al., HTRomance [Data set], #{PROJECT_URL}".freeze

      TRANSCRIPTION = "keyed by hand, graphemic (CREMMA guidelines: abbreviations kept, u/v and i/j not " \
                      "distinguished), aligned to the page images in eScriptorium"

      # One row of the README's table.
      Row = Data.define(:shelfmark, :gallica, :folder, :range, :type, :century, :genre, :content)

      def self.manifest = self::MANIFEST

      def self.repo_url = "https://github.com/HTRomance-Project/#{self::REPO}"

      # The license text every set's manifest carries.
      def self.license_text(repo)
        "CC BY 4.0 — the repository's htr-united.yml (\"license: name: CC-BY 4.0\", " \
          "https://creativecommons.org/licenses/by/4.0/), read 2026-12-25. #{CITE}; " \
          "https://github.com/HTRomance-Project/#{repo}. Page images not ingested."
      end

      # The folder as a urn segment: diacritics folded, then [a-z0-9-].
      def self.folder_key(folder)
        page_key(folder.unicode_normalize(:nfd).gsub(/\p{Mn}/, ""))
      end

      # The README's table rows (pipe table between the BeginTable and
      # EndTable markers; header and rule lines dropped).
      def self.table_rows(readme)
        body = readme[/<!-- BeginTable -->(.*?)<!-- EndTable -->/m, 1] or
          raise Nabu::ParseError, "README.md: no BeginTable/EndTable corpus table"
        lines = body.lines.map(&:strip).select { |line| line.start_with?("|") }
        lines.drop(2).map do |line|
          cells = line.delete_prefix("|").delete_suffix("|").split("|").map(&:strip)
          shelfmark, gallica = cells[0].match(/\A\[(.*)\]\((.*)\)\z/)&.captures || [cells[0], nil]
          folder = cells[1][%r{\(data/([^)]+)\)}, 1] or raise Nabu::ParseError, "README.md: no folder in #{line}"
          Row.new(shelfmark: Normalize.nfc(shelfmark), gallica: gallica, folder: Normalize.nfc(folder),
                  range: cells[2], type: cells[3], century: Integer(cells[4], exception: false),
                  genre: cells[10], content: cells[11])
        end
      end

      def self.blank?(value) = value.nil? || value.empty? || value.match?(/\A[-_]+\z/)

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: self.class.repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      # The manuscripts the README's table names, one per folder.
      def manuscripts(workdir)
        @manuscripts ||= {}
        @manuscripts[File.expand_path(workdir)] ||= read_manuscripts(File.expand_path(workdir))
      end

      # The subclass's language for a manuscript of +century+ in +folder+.
      def language_for(_century, _folder) = raise(NotImplementedError, "#{self.class} must state its language rule")

      private

      def read_manuscripts(workdir)
        path = File.join(workdir, README)
        return [] unless File.file?(path)

        rows = self.class.table_rows(SourceRead.utf8_file(path, label: manifest.id))
        rows.group_by(&:folder).map { |folder, group| manuscript_for(folder, group) }
      end

      def manuscript_for(folder, rows)
        first = rows.first
        works = rows.map(&:content).reject { |c| self.class.blank?(c) }.map { |c| c.delete_suffix("_").strip }.uniq
        century = rows.filter_map(&:century).min or raise Nabu::ParseError, "README.md: #{folder} has no century"
        shelfmark = "Paris, #{first.shelfmark}"
        Manuscript.new(
          key: self.class.folder_key(folder), shelfmark: shelfmark, repository: BNF, holding_place: "Paris",
          title: works.empty? ? shelfmark : "#{shelfmark} — #{works.join('; ')}", works: works.freeze,
          date: self.class.dated(((century - 1) * 100) + 1, century * 100, "#{century}th"),
          language: language_for(century, folder),
          extra: {
            "upstream_folder" => folder, "gallica" => first.gallica,
            "folios" => joined(rows.map(&:range)), "form" => joined(rows.map(&:type)),
            "genre" => joined(rows.map(&:genre))
          }.compact.freeze
        )
      end

      def joined(values)
        kept = values.reject { |v| self.class.blank?(v) }.uniq
        kept.empty? ? nil : kept.join("; ")
      end

      def build_census(workdir)
        pages = Hash.new { |hash, key| hash[key] = [] }
        by_rule = []
        strays = []
        known = manuscripts(workdir).to_h { |m| [m.extra.fetch("upstream_folder"), m.key] }
        data = File.join(workdir, DATA_DIR)
        (File.directory?(data) ? Dir.children(data).sort : []).each do |name|
          dir = File.join(data, name)
          next unless File.directory?(dir)

          census_folder(dir, "#{DATA_DIR}/#{name}", known[Normalize.nfc(name)], pages, by_rule, strays)
        end
        Census.new(pages: pages.transform_values { |list| list.sort_by { |page| self.class.natural_key(page.label) } },
                   by_rule: by_rule, strays: strays)
      end

      def census_folder(dir, prefix, key, pages, by_rule, strays)
        Dir.children(dir).sort.each do |name|
          rel = "#{prefix}/#{name}"
          if key.nil?
            strays << "#{rel}: not a page of a folder the README's table names"
          elsif name.end_with?(DERIVED_SUFFIX)
            by_rule << "#{rel}: the CI's character-table rewrite of a page (derived, not the transcription)"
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

      # A page whose ALTO carries no String with text: a segmentation-only
      # page (BnF lat. 6337 holds three beside their transcribed twins).
      def layout_only?(path) = !SourceRead.utf8_file(path, label: manifest.id).match?(TEXT_STRING)

      def record_metadata = { "project" => PROJECT_URL }
    end

    # HTRomance medieval French: Old and Middle French manuscripts of the
    # 13th–16th centuries (transcriptions Noé Leroy; supervision Ariane
    # Pinche and Jean-Baptiste Camps). Language: fro for a copy of the
    # 13th or 14th century, frm for the 15th and 16th (the house rule the
    # CREMMA Medieval set rides: the copy's century dates its language).
    #
    # Reconciliation (the full tree at main through this adapter,
    # 2026-12-25): see config/sources/htromance-french.yml.
    class HtromanceFrench < Htromance
      REPO = "medieval-french"
      MANIFEST = Nabu::SourceManifest.new(
        id: "htromance-french",
        name: "HTRomance — medieval French manuscript transcriptions, 13th–16th c.",
        license: license_text(REPO), license_class: "attribution",
        upstream_url: "https://github.com/HTRomance-Project/#{REPO}", parser_family: "alto-escriptorium"
      )

      def language_for(century, _folder) = century <= 14 ? "fro" : "frm"
    end

    # HTRomance medieval Latin: Latin manuscripts of the 9th–16th
    # centuries (transcriptions Anthony Glaise; supervision Thibault
    # Clérice, Federico Boschetti, Franz Fischer). Language: bare lat, the
    # stage left to the date band (lat:med, lat:ren, lat:new by the
    # copying century).
    class HtromanceLatin < Htromance
      REPO = "medieval-latin"
      MANIFEST = Nabu::SourceManifest.new(
        id: "htromance-latin",
        name: "HTRomance — medieval Latin manuscript transcriptions, 9th–16th c.",
        license: license_text(REPO), license_class: "attribution",
        upstream_url: "https://github.com/HTRomance-Project/#{REPO}", parser_family: "alto-escriptorium"
      )

      def language_for(_century, _folder) = "lat"
    end

    # HTRomance medieval Spain: manuscripts of the Iberian kingdoms of the
    # 13th–16th centuries (transcriptions Julie Bordier; supervision
    # Matthias Gille Levenson and Olivier Brisville-Fertin). The
    # repository's htr-united.yml says "language: lat"; the pages are not
    # Latin but Castilian, Catalan and Navarrese — each manuscript's
    # language is read off its own transcribed lines (the table below,
    # each row with the evidence).
    class HtromanceSpain < Htromance
      REPO = "middle-ages-in-spain"
      MANIFEST = Nabu::SourceManifest.new(
        id: "htromance-spain",
        name: "HTRomance — medieval Iberian manuscript transcriptions (Castilian, Catalan, Navarrese), 13th–16th c.",
        license: license_text(REPO), license_class: "attribution",
        upstream_url: "https://github.com/HTRomance-Project/#{REPO}", parser_family: "alto-escriptorium"
      )
      # Each manuscript's language, read off its transcribed lines
      # (2026-12-25): Castilian osp through the 15th century and es for the
      # 16th-century copy; Catalan ca; the Fors de Navarre in Navarrese an
      # (staged an:old by the date band).
      LANGUAGES = {
        "bnf-esp-256" => "osp", # Fuero Juzgo: "Delaley elos ioyzios ⁊ eelos iudgados"
        "bnf-esp-480" => "osp", # Burgos hospital charters: "escͥuãn publico de Burgos"
        "bnf-esp-36" => "osp", # Libro del caballero Zifar: "vjno enla era de mjll ⁊ trezientos años"
        "bnf-esp-440" => "osp", # Siete Partidas: "ffaziendoles creer q̃ nõ tã ssola mjẽnt ꝑderien"
        "bnf-esp-285" => "osp", # the Ayala lineage: "esel linaje dondebienen fijos ⁊ fijas"
        "bnf-esp-229" => "osp", # Juan de Mena, Laberinto de Fortuna, with glosses
        "bnf-esp-110" => "osp", # Suma de los reyes de España: "asi com̃o el q̃ camjna eñl fuerte estio"
        "bnf-esp-533" => "osp", # Bursario: "nasçen grãnds dificultades / por ende"
        "bnf-esp-368" => "es", # 16th c. Diálogos de los grados de perfección: "Fue Antigua Ley en le Academia"
        "bnf-esp-44" => "ca", # the Golden Legend in Catalan: "en aqueles bones custumes … mot en oracio"
        "bnf-esp-563" => "ca", # Avicenna's Canon in Catalan: "guardar sila sanch senyoreia"
        "bnf-esp-98" => "ca", # Ordinacions of Peter III of Aragon: "per lo molt alt senyor en. p."
        "bnf-esp-548" => "ca", # the consuls of the sea, 1443: "Dimecres A xvij de Juliol del any"
        "bnf-esp-225" => "ca", # Catalan songbook: "Romanç fet per Johan fogassot notari"
        "bnf-esp-65" => "an" # Fors de Navarre: "et ẜa nr̃o seynor … los montayneses"
      }.freeze

      def language_for(_century, folder) = LANGUAGES.fetch(folder) { raise Nabu::ParseError, "#{folder}: no language" }
    end

    # HTRomance medieval Italian: Italian manuscripts of the 14th–16th
    # centuries (transcriptions Rachele Alba and Giorgia Rubin;
    # supervision Federico Boschetti and Franz Fischer).
    class HtromanceItalian < Htromance
      REPO = "medieval-italian"
      MANIFEST = Nabu::SourceManifest.new(
        id: "htromance-italian",
        name: "HTRomance — medieval Italian manuscript transcriptions, 14th–16th c.",
        license: license_text(REPO), license_class: "attribution",
        upstream_url: "https://github.com/HTRomance-Project/#{REPO}", parser_family: "alto-escriptorium"
      )
      # Each manuscript's language, read off its transcribed lines
      # (2026-12-25): Tuscan and literary Italian it (staged it:old by the
      # date band); the two Venetian manuscripts vec (the repository's
      # htr-united.yml lists ita and vec). Declared coarse: the Roman
      # dialect of the Vita di Cola di Rienzo (it. 820, "haio", "mea vita")
      # rides it.
      LANGUAGES = {
        "bnf-it-481" => "it", # Boccaccio, Filocolo
        "bnf-it-79" => "it", # Dante, Commedia: "A gloria dicolui che tuto muoue"
        "bnf-it-590" => "it", # the Aeneid in Italian prose: "A la Reyna dido gia lungam̃te ferita"
        "bnf-it-434" => "it", # Marco Polo, Milione (the Tuscan version: "Li due frategli")
        "bnf-it-912" => "vec", # Venetian merchandise price lists: "Mieli ĩ zare", "Garoffali e nose"
        "bnf-it-783" => "vec", # Andrea Dandolo's chronicle in Venetian: "digando lui eſſer uegnudo"
        "bnf-it-594" => "it", # El Sinibaldo
        "bnf-it-70" => "it", # Dante, Commedia
        "bnf-it-583" => "it", # Boccaccio, Teseida
        "bnf-it-820" => "it", # Vita di Cola di Rienzo (Roman dialect, declared coarse)
        "bnf-it-1534" => "it" # G. B. Strozzi, Rime
      }.freeze

      def language_for(_century, folder) = LANGUAGES.fetch(folder) { raise Nabu::ParseError, "#{folder}: no language" }
    end
  end
end
