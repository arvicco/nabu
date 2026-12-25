# frozen_string_literal: true

require "nokogiri"

require_relative "htr_ground_truth"

module Nabu
  module Adapters
    # koenigsfelden — Charters and Records of Königsfelden Abbey and
    # Bailiwick, 1308–1662 (Colette Halter-Pernet, Simon Teuscher, Tobias
    # Hodel, Lukas Barwitzki, Salome Egloff, Fabian Henggeler, Michael Nadig,
    # Anina Steinmann, Sabine Stettler, Ismail Prada Ziegler; University of
    # Zurich with the Staatsarchiv Aargau; Zenodo 5179361, 2021): the
    # single-sheet charters of the Habsburg foundation of Poor Clares and
    # Franciscans at Königsfelden (Staatsarchiv Aargau, series U.17,
    # 1270–1659) and three of its cartularies (AA/0428, AA/0428a, AA/0429),
    # transcribed line by line in Transkribus by the edition project — the
    # PAGE XML beside the scholarly edition's TEI
    # (koenigsfelden.sources-online.org).
    #
    # == What the text is (the record and the cartulary record, read 2026-12-25)
    #
    # The record: "The data set has been manually prepared as a scholarly
    # edition with information about layout and text." The Transkribus
    # record of AA/0428: "Die Transkriptionen wurden zeichengetreu (mit
    # kombinierten Buchstaben, bspw. oͤ) und ohne Auflösung von Abkürzungen
    # vorgenommen" — character-true, superscript letters combined,
    # abbreviations not expanded. Each charter's TEI names its transcriber
    # and its collation. Lines are taken from the PAGE files as given, NFC
    # at the boundary; the TEI's edited text is not ingested.
    #
    # == Delivery grains (the record's four files, read 2026-12-25)
    #
    # - u17_pageXML.zip (21,207,954 bytes, 9,642 members): exports/
    #   export_job_<n>/<Transkribus docId>/<charter folder>/ with page/
    #   <stem>.xml (PAGE 2013, one per side: _r, _v, _s01 …; 3,010),
    #   metadata.xml and mets.xml (1,315 each), and a log.txt per job (28).
    # - kbs_pageXML.zip (8,264,842 bytes, 946): kbs/export_job_<n>/<docId>/
    #   <AA_0428 | AA_0428a | AA_0429>/ the same shape (924 pages).
    # - all_teis.zip (19,030,130 bytes, 3,104): all_teis/<name>.xml, the
    #   edition's TEI per charter (U-17_*, 1,096) and per cartulary copy
    #   (AA_*, 455), and a __MACOSX/ shadow of AppleDouble forks.
    # - digitized_documents.zip (21,002,456,080 bytes): the images. NEVER
    #   fetched.
    # The three XML zips are fetched whole (three requests; Range would cost
    # one request per member). TAKEN: the PAGE page — the line is the
    # passage. READ, skipped by rule: metadata.xml, mets.xml, log.txt, the
    # TEI (the charter's date, language, place, summary; the copies' line
    # references). REJECTED by rule: the __MACOSX debris; the export
    # TRAINING_TESTSET_Fricker_M3+ (a recognition test set, not a charter);
    # a second export of one Transkribus document and an older Transkribus
    # document of the same charter (the one last edited is kept); a charter
    # folder with no TEI file (64 — the deposit states no date and no
    # language for them, so nothing is guessed). Two page members named in
    # CP437 bytes (U-17_0329_r_[braucht]Ergänzung) cannot be unpacked and
    # are skipped loudly by the fetch's salvage path.
    #
    # == Identity: document = charter, or cartulary volume
    #
    # urn:nabu:koenigsfelden:<folder> — a single-sheet charter (its folder:
    # u-17-0778, u-17-0023-01 for one of two engrossments, each with its own
    # TEI) or a cartulary (aa-0428). A cartulary's copies overlap on shared
    # lines (2,358 lines claimed by two copies), so the volume is the
    # document and each line names the copy or copies whose TEI cites it
    # (annotation "copy"). Pages in natural order of their file stems,
    # labelled without the folder prefix (r, v, 002r); passages
    # <page>.r<r>.l<n> (the HtrGroundTruth PAGE rule).
    #
    # == Reconciliation (the deposit's own figures)
    #
    # The HTR-United catalogue: about 60,000 lines. Census of the zips
    # 2026-12-25: 3,934 PAGE pages; non-empty TextLines 48,940 in the
    # charters (one export per charter) and 10,526 in the cartularies
    # (27,957 TextLines, 17,431 empty) — 59,466; the adapter yields 59,463.
    # Documents: 1,096 TEI-backed charter folders + 3 cartularies; 64
    # TEI-less folders skipped by rule. The cartularies' empty PAGE lines
    # are copies whose text the edition keyed in the TEI only: those copies
    # are not held as lines here.
    #
    # Every zone is kept: on a charter the dorsal notes, archive stamps and
    # later signatures (block_type Dorsual_*, StAAG_*), on a cartulary the
    # numberings and later archivists' notes (*_Boner, *_Andere) — they ride
    # the document's (or the citing copy's) language, declared coarse.
    #
    # == Axes
    #
    # Dates: a charter's TEI origDate (@when, or @from/@to, @notBefore/
    # @notAfter; Julian as the edition gives it) → :structured; AA/0428 the
    # Transkribus record's created range (1335–1336); AA/0428a and AA/0429
    # state none and are undated (their copies' charter dates ride
    # "copied_charters", never a date). Places: origPlace where named
    # (Brugg, Baden, Wien …; "o.O." = no place) → orig_place; the archive
    # rides repository/holding_place. Language: each charter's TEI textLang
    # — Latein → lat (staged by the date band); German
    # ("Frühneuhochdeutsch", the edition's label for all its German) → gmh
    # when the text is dated before 1350, else de (staged onto de:early by
    # the date band); "Latein|Frühneuhochdeutsch" (5) rides the German code,
    # languages noted. A cartulary line takes its copy's language (the
    # volume's majority where copies disagree or none cites it). Kind: all
    # legal (kind_map source_kind).
    #
    # == License (the Zenodo record, read 2026-12-25)
    #
    # The record's licence field cc-by-4.0, and its text: "The textual data
    # is licensed under a CC-BY 4.0 International license." → attribution.
    class Koenigsfelden < HtrGroundTruth
      FORMAT = :page
      RECORD_URL = "https://zenodo.org/records/5179361"
      DOI = "10.5281/zenodo.5179361"
      FILES = "https://zenodo.org/api/records/5179361/files"
      # subdir → [zip URL, the zip body's sha256 read 2026-12-25]
      ZIPS = {
        "kbs" => ["#{FILES}/kbs_pageXML.zip/content",
                  "7814d98332dce11f2a91462f4253907709066d08a780240d8804c4fb09bc4498"],
        "u17" => ["#{FILES}/u17_pageXML.zip/content",
                  "be495f08066d6feba725f4e5ace0e04ac4a9758342d5acfbdc62ce66b1d58ecf"],
        "tei" => ["#{FILES}/all_teis.zip/content",
                  "b4931ed2593ea0d19ad5afd2de985a43657f765febe3ccc44f6c601d87baacb5"]
      }.freeze
      MANUSCRIPTS = [].freeze # read from the tree (#manuscripts)
      TEI_NS = { "t" => "http://www.tei-c.org/ns/1.0" }.freeze
      ARCHIVE = "Staatsarchiv des Kantons Aargau"
      AARAU = "Aarau"
      NO_PLACE = /\A(?:o\.\s?O\.?|)\z/
      GERMAN_SPLIT = 1350
      TRAINING = /\Atraining_testset/i
      VOLUMES = {
        "AA_0428" => dated(1335, 1336, "1335-01-09 – 1336-12-11 (the Transkribus document record's created range)"),
        "AA_0428a" => nil, "AA_0429" => nil
      }.freeze

      TRANSCRIPTION = "keyed by hand in Transkribus for the scholarly edition, character-true (\"zeichengetreu " \
                      "(mit kombinierten Buchstaben, bspw. oͤ) und ohne Auflösung von Abkürzungen\")"

      MANIFEST = Nabu::SourceManifest.new(
        id: "koenigsfelden",
        name: "Königsfelden — charters and cartularies of the abbey and bailiwick, 1270–1659 (PAGE ground truth)",
        license: "CC BY 4.0 — the Zenodo record's licence field (cc-by-4.0) and text (\"The textual data is " \
                 "licensed under a CC-BY 4.0 International license\"), read 2026-12-25. Cite: Halter-Pernet, " \
                 "Teuscher, Hodel, Barwitzki, Egloff, Henggeler, Nadig, Steinmann, Stettler, Prada Ziegler " \
                 "(2021), Charters and Records of Königsfelden Abbey and Bailiwick (1308-1662), " \
                 "doi:10.5281/zenodo.5179361. Images not ingested.",
        license_class: "attribution",
        upstream_url: RECORD_URL,
        parser_family: "page-xml"
      )

      Folder = Data.define(:zip, :job, :doc_id, :name, :pages)
      Tei = Data.define(:name, :shelfmark, :summary, :text_lang, :date, :date_text, :place, :keywords,
                        :material, :line_refs)
      Table = Data.define(:census, :manuscripts)

      def self.manifest = MANIFEST

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        ZIPS.map do |subdir, (url, _)|
          Nabu::Adapter::HttpProbeTarget.new(label: "zenodo 5179361 #{subdir}", zip_url: url, metadata_url: nil,
                                             state_subdir: subdir, state_file: Nabu::ZipFetch::STATE_FILE,
                                             liveness_only: true)
        end
      end

      # The three XML zips whole, each into its subdirectory: all
      # downloaded and pin-checked, then the breaker over every deletion,
      # then the writes.
      def fetch(workdir, progress: nil, force: false)
        fetches = ZIPS.map do |subdir, (url, sha)|
          dir = File.join(workdir, subdir)
          fetch = @zip_fetch.call(url: url, dir: dir, attic_dir: File.join(dir, ATTIC_DIRNAME),
                                  http: self.class.zenodo_http, progress: progress)
          fetch.prepare!
          if !fetch.not_modified? && fetch.sha != sha
            raise Nabu::FetchError, "koenigsfelden: #{url}: sha256 #{fetch.sha}, pinned #{sha} — the deposit " \
                                    "changed; re-read it before fetching"
          end
          fetch
        end
        guard_mass_deletion!(workdir, fetches.flat_map(&:doomed_paths), force: force)
        fetches.each(&:complete!)
        Nabu::FetchReport.new(sha: Digest::SHA256.hexdigest(fetches.map(&:sha).join("\n")), fetched_at: Time.now,
                              notes: fetches.all?(&:not_modified?) ? "not modified" : "3 zips fetched whole")
      rescue Nabu::ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "koenigsfelden fetch failed into #{workdir}: #{e.message}"
      ensure
        fetches&.each { |f| f.cleanup! if f.respond_to?(:cleanup!) }
      end

      def initialize(zip_fetch: ->(**kwargs) { Nabu::ZipFetch.new(**kwargs) }, **)
        super(**)
        @zip_fetch = zip_fetch
      end

      def manuscripts(workdir) = table(workdir).manuscripts

      # A cartulary line: the copies whose TEI cites it, and their language
      # when they agree (the copy's German staged by the volume's date).
      def line_facts(manuscript, page, line)
        copies = @page_copies&.[](page.path)&.[](line.id)
        return [nil, {}] if copies.nil?

        languages = copies.filter_map { |_, text_lang| language_code(text_lang, manuscript.date&.fetch("not_after")) }
        [languages.uniq.size == 1 ? languages.first : nil, { "copy" => copies.map(&:first).join(" ") }]
      end

      private

      def record_metadata = { "doi" => DOI }

      def build_census(workdir) = table(workdir).census

      def table(workdir)
        @tables ||= {}
        @tables[File.expand_path(workdir)] ||= build_table(File.expand_path(workdir))
      end

      def build_table(workdir)
        by_rule = []
        strays = []
        folders = Hash.new { |hash, key| hash[key] = [] }
        teis = {}
        each_file(workdir) do |rel, path|
          case classify(rel)
          in [:page, zip, job, doc_id, name]
            folders[[zip, name.downcase]] << [Folder.new(zip: zip, job: job, doc_id: doc_id, name: name, pages: []),
                                              path]
          in [:tei, name]
            teis[name.downcase] = read_tei(path, name)
            by_rule << "#{rel}: the edition's TEI (read for the charter's facts; its text is not ingested)"
          in [:by_rule, note] then by_rule << "#{rel}: #{note}"
          in [:stray, note] then strays << "#{rel}: #{note}"
          end
        end
        pages = {}
        manuscripts = []
        claims = {}
        teis.values.sort_by(&:name).each do |tei|
          tei.line_refs.each { |stem, id| ((claims[stem] ||= {})[id] ||= []) << [tei.name, tei.text_lang] }
        end
        @page_copies ||= {}
        folders.sort.each do |(zip, _), entries|
          chosen = choose(entries, by_rule)
          manuscript = zip == "kbs" ? volume(chosen, teis) : charter(chosen, teis[chosen.name.downcase])
          if manuscript.is_a?(String)
            chosen_pages(entries, chosen).each { |path| by_rule << "#{rel_of(workdir, path)}: #{manuscript}" }
            next
          end
          manuscripts << manuscript
          pages[manuscript.key] = chosen_pages(entries, chosen).sort_by { |path| self.class.natural_key(path) }
                                                               .map { |path| page_file(path, chosen.name) }
          next unless zip == "kbs"

          pages[manuscript.key].each { |page| @page_copies[page.path] = claims[File.basename(page.path, ".xml")] }
        end
        Table.new(census: Census.new(pages: pages, by_rule: by_rule, strays: strays),
                  manuscripts: manuscripts.sort_by(&:key).freeze)
      end

      def rel_of(workdir, path) = path.delete_prefix("#{workdir}/")

      def each_file(workdir)
        Dir.glob("{kbs,u17,tei}/**/*", File::FNM_DOTMATCH, base: workdir).sort.each do |rel|
          next if rel.split("/").include?(ATTIC_DIRNAME) || File.basename(rel) == Nabu::ZipFetch::STATE_FILE

          path = File.join(workdir, rel)
          yield rel, path if File.file?(path)
        end
      end

      def classify(rel)
        parts = rel.split("/")
        return classify_tei(parts) if parts.first == "tei"

        return [:by_rule, "a recognition training/test export, not a charter"] if parts[3]&.match?(TRAINING)

        case parts
        in [_, job, "log.txt"] if job.start_with?("export_job_") then [:by_rule, "the Transkribus export log"]
        in [_, _, _, _, "metadata.xml"] then [:by_rule, "the Transkribus document record"]
        in [_, _, _, _, "mets.xml"] then [:by_rule, "the export's METS (the page list; not a page)"]
        in [zip, job, doc_id, name, "page", file] if file.end_with?(".xml") then [:page, zip, job, doc_id, name]
        else [:stray, "not a page of a Transkribus export"]
        end
      end

      def classify_tei(parts)
        case parts
        in ["tei", "__MACOSX", *] then [:by_rule, "macOS archive debris (resource fork)"]
        in ["tei", "all_teis", file] if file.end_with?(".xml") then [:tei, File.basename(file, ".xml")]
        else [:stray, "not a TEI file of the edition"]
        end
      end

      # One folder name may come in several exports: the same Transkribus
      # document twice (the first export kept), or an older document of the
      # same charter (the one whose pages were edited last kept).
      def choose(entries, by_rule)
        by_doc = entries.group_by { |folder, _| folder.doc_id }
        doc_id = by_doc.max_by { |id, list| [list.map { |_, path| last_change(path) }.max.to_s, id.to_i] }.first
        job = by_doc.fetch(doc_id).map { |folder, _| folder.job }.min
        entries.each do |folder, path|
          next if folder.doc_id == doc_id && folder.job == job

          note = if folder.doc_id == doc_id then "a second export of the same Transkribus document"
                 else "an older Transkribus document of the same charter (document #{doc_id} kept)"
                 end
          by_rule << "#{folder.zip}/#{folder.job}/#{folder.doc_id}/#{folder.name}/page/#{File.basename(path)}: #{note}"
        end
        entries.find { |folder, _| folder.doc_id == doc_id && folder.job == job }.first
      end

      def chosen_pages(entries, chosen)
        entries.select { |folder, _| folder.doc_id == chosen.doc_id && folder.job == chosen.job }.map(&:last)
      end

      def last_change(path)
        SourceRead.binary_file(path) { |io| io.read(2048) }.to_s[%r{<LastChange>([^<]+)</LastChange>}, 1]
      end

      # The page label without the folder's own prefix: "U-17_0778_r" → "r",
      # "saa-0428_002r" → "002r".
      def page_file(path, folder)
        stem = File.basename(path, ".xml")
        label = stem.sub(/\A#{Regexp.escape(folder)}[_-]?/i, "").sub(/\Asaa-(?:AA)?\d{4}a?_/i, "")
        PageFile.new(label: label.empty? ? stem : label, path: path)
      end

      def charter(folder, tei)
        return "a charter folder with no TEI file: the deposit states no date and no language for it" if tei.nil?

        language = language_code(tei.text_lang, tei.date&.fetch("not_after"))
        return "the TEI's textLang #{tei.text_lang.inspect} is not one this adapter reads" if language.nil?

        extra = { "upstream_folder" => folder.name, "transkribus_document" => folder.doc_id,
                  "summary" => tei.summary, "keywords" => tei.keywords, "material" => tei.material,
                  "text_lang" => tei.text_lang, "date_text" => tei.date_text, "series" => "U.17" }
        extra["languages"] = "Latin and German (not told apart line by line)" if tei.text_lang.include?("|")
        Manuscript.new(key: self.class.page_key(folder.name), shelfmark: tei.shelfmark, repository: ARCHIVE,
                       holding_place: AARAU, orig_place: tei.place, date: tei.date, language: language,
                       title: [tei.shelfmark, tei.date_text].compact.join(", "), extra: extra.compact.freeze)
      end

      def volume(folder, teis)
        copies = teis.values.select { |tei| tei.name.downcase.start_with?("#{folder.name.downcase}_") }
        date = VOLUMES.fetch(folder.name) { return "not one of the three cartularies the record names" }
        tally = copies.filter_map { |tei| language_code(tei.text_lang, date&.fetch("not_after")) }.tally
        years = copies.filter_map { |tei| tei.date&.values_at("not_before", "not_after") }.flatten
        shelfmark = "StAAG #{folder.name.sub('_', '/')}"
        extra = { "upstream_folder" => folder.name, "transkribus_document" => folder.doc_id,
                  "genre" => "Kopialbuch", "copies" => copies.size, "series" => "AA",
                  "copied_charters" => years.empty? ? nil : "copies of charters dated #{years.min}–#{years.max}" }
        Manuscript.new(key: self.class.page_key(folder.name), shelfmark: shelfmark, repository: ARCHIVE,
                       holding_place: AARAU, date: date, language: tally.max_by { |code, n| [n, code] }&.first || "lat",
                       title: "#{shelfmark} — cartulary of Königsfelden", works: ["Kopialbuch"],
                       extra: extra.compact.freeze)
      end

      # Latein → lat; the edition's German → gmh before 1350, else de; a
      # mixed charter rides its German code.
      def language_code(text_lang, not_after)
        langs = text_lang.split("|")
        return nil if langs.empty? || (langs - %w[Latein Frühneuhochdeutsch]).any?
        return "lat" if langs == ["Latein"]

        not_after && not_after < GERMAN_SPLIT ? "gmh" : "de"
      end

      def read_tei(path, name)
        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: manifest.id))
        text = lambda do |xpath|
          value = doc.at_xpath(xpath, TEI_NS)&.text.to_s.strip
          value.empty? ? nil : Normalize.nfc(value)
        end
        origin = doc.at_xpath("//t:msDesc/t:history/t:origin/t:origDate", TEI_NS)
        place = text.call("//t:msDesc/t:history/t:origin/t:origPlace")
        Tei.new(name: name, shelfmark: text.call("//t:msDesc/t:msIdentifier/t:idno"),
                summary: text.call("//t:msDesc/t:msContents/t:summary"),
                text_lang: doc.xpath("//t:msDesc//t:msItem/t:textLang", TEI_NS).map { |n| n.text.strip }.join("|"),
                date: tei_date(origin), date_text: origin&.text&.strip,
                place: place.nil? || place.match?(NO_PLACE) ? nil : place,
                keywords: doc.xpath("//t:textClass//t:term", TEI_NS).map { |n| n.text.strip }.reject(&:empty?)
                             .join("; ").then { |s| s.empty? ? nil : s },
                material: text.call("//t:msDesc//t:support/t:material"), line_refs: line_refs(doc))
      end

      def tei_date(node)
        return nil if node.nil?

        first = node["when"] || node["from"] || node["notBefore"]
        last = node["when"] || node["to"] || node["notAfter"] || first
        return nil unless first && last

        attributes = %w[when from to notBefore notAfter].filter_map { |name| node[name] && "#{name}=#{node[name]}" }
        self.class.dated(first[/\A-?\d{1,4}/].to_i, last[/\A-?\d{1,4}/].to_i,
                         "#{node.text.strip} (#{attributes.join(' ')})")
      end

      # A cartulary copy's lines: (page stem, PAGE line id) for every
      # element whose facs points into a surface its pb names.
      def line_refs(doc)
        pages = doc.xpath("//t:text//t:pb[@facs][@source]", TEI_NS).to_h do |pb|
          [pb["facs"].delete_prefix("#"), pb["source"]]
        end
        return [] if pages.empty?

        doc.xpath("//t:text//*[@facs]", TEI_NS).filter_map do |node|
          surface, id = node["facs"].delete_prefix("#").match(/\A(facs_\d+)_(.+)\z/)&.captures
          [pages[surface], id] if surface && pages[surface]
        end.uniq
      end
    end
  end
end
