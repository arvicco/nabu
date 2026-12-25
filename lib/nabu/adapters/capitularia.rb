# frozen_string_literal: true

require_relative "capitularia_tei_parser"
require_relative "source_read"

module Nabu
  module Adapters
    # Capitularia — the edition of the Frankish capitularies (Capitularia.
    # Edition der fränkischen Herrschererlasse; project lead Karl Ubl,
    # History Department, Cologne University, with the Cologne Center for
    # eHumanities; funded by the North Rhine-Westphalian Academy of Sciences
    # and Arts): the royal decrees of the Merovingian and Carolingian kings,
    # 507 to the late ninth century, as the Boretius–Krause text and as
    # the project's transcriptions of the manuscripts that carry them. The
    # data repository is github.com/cceh/capitularia (the website's code
    # and its TEI); site capitularia.uni-koeln.de.
    #
    # == Delivery grains (the tree at master, censused 2026-12-25: 713
    #    XML files, 692 with a TEI root)
    #
    # The sparse clone takes mss/*.xml and capit/*/*.xml (689 files, about
    # 27 MB); nothing else in the repository is text.
    #
    # - THE EDITION (mss/bk-textzeuge.xml, 3.8 MB): Boretius and Krause's
    #   text (MGH Capitularia regum Francorum, 1883–1897) as the project's
    #   collation base, one milestone per capitulary. ACCEPTED: one document
    #   per capitulary — 262 capitularies, 6,041 chapters and rubrics. The
    #   project has commented out 52 more (BK 164a, 171, 176, 182, 220 …);
    #   comments are not text and are not taken.
    # - THE WITNESSES (mss/<id>.xml, 343 files): one per manuscript, the
    #   description after Mordek's Bibliotheca capitularium plus the
    #   transcription of the folios carrying capitularies. ACCEPTED: one
    #   document per manuscript whose body carries a transcribed block —
    #   152 (12,604 blocks); it names the capitularies it carries
    #   (metadata `capitularies`) and points at the edition's documents of
    #   those it shares with it
    #   (`related`, kind=reference edges). SKIPPED BY RULE: 191 files that
    #   are the description only (no transcribed block, or an empty one).
    # - THE REGISTER (capit/{pre814,ldf,post840,undated}/*.xml, 342 files):
    #   the project's page on each capitulary — German commentary, the
    #   names given it, its dating by each authority, its manuscripts. Not
    #   text: SKIPPED BY RULE as documents, and read as the edition
    #   documents' dating and title.
    # - LISTS (capit/lists/*.xml, 3): the register's machine lists —
    #   SKIPPED BY RULE.
    # - Not fetched: mss/lists (manuscript lists), mss/texts (one trial of
    #   the new critical text of BK 137 with its backup copy and German
    #   translation, and its Classical Text Editor export), bibl/ (the
    #   bibliography), schemas and site code.
    #
    # Reconciliation: upstream holds 344 mss/*.xml (the edition + 343
    # witnesses) and 345 capit/*/*.xml. Through the adapter: 262 + 152 =
    # 414 documents (18,645 passages); 191 + 342 + 3 = 536 files skipped by
    # rule; 0 unrecognized. The scout that brought the source counted 701
    # TEI files over the whole repository; the tree carries 692.
    #
    # Reserved texts: the files and the site say some images and texts are
    # "only available to staff due to copyright issues". No file in the
    # public repository is marked reserved, embargoed or not public (no
    # @status, no availability other than the common statement); the
    # reserved texts are simply not in it. A file lacking the common
    # availability statement is unrecognized, never taken.
    #
    # == Identity
    #
    #   edition   urn:nabu:capitularia:bk-nr-<nnn>[a]   (BK.20a → bk-nr-020a,
    #             the register's own id); passages …:<chapter> from the
    #             block id (BK_TXT.77_1 → 77_1, BK_TXT.3_inscriptio_1)
    #   witness   urn:nabu:capitularia:<file id> (bamberg-sb-can-12);
    #             passages …:<folio>-<n> from the block id
    #             (bamberg-sb-can-12-67r-2 → 67r-2); a block whose id is a
    #             placeholder ("xxx") or missing is …:ab<ordinal>
    #
    # == Axes
    #
    # Dates. Edition: the envelope of every dating the register records
    # (each authority's date, earliest bound to latest; BK 77: Baluze 813 …
    # Mordek 802–803 → 801–813), class composition — the decree's own
    # date. Witness: the description's first dated origDate (Mordek's), the
    # copying date, no class; the other scholars' datings ride the raw. 149
    # of 152 witnesses are dated; 261 of 262 capitularies (BK 109's
    # register states no date). Places: the witness's origPlace
    # texts verbatim (139 of 152, "Frankreich (Oberitalien?,
    # Rätien?) (Hoffmann)"); the holding library rides settlement/
    # repository, never an origin; the edition claims no place. Kind:
    # metadata genre "capitulare" (upstream's own unit name), folded in
    # config/kind_map.yml. Language: lat, staged by the date band.
    #
    # == License (read first-hand 2026-12-25)
    #
    # Every file's <availability>: "Die Inhalte sind frei zugänglich und
    # nicht-kommerziell. Einige Digitalisate und Texte sind aus rechtlichen
    # Gründen jedoch Mitarbeitern vorbehalten." / "Content is freely
    # available on a non-commercial basis. Some digital images and texts
    # are only available to staff due to copyright issues." The site notice
    # (capitularia.uni-koeln.de/sitenotice/): "Die Texte und Informationen
    # auf dieser Webseite (Bildmaterial ausgenommen, s.u.) stehen unter
    # einer Creative Commons Share Alike-Lizenz." (linking CC BY-SA 4.0).
    # The repository has no LICENSE. The in-file statement governs the
    # files → nc. The Boretius–Krause text itself is in the public domain.
    class Capitularia < Nabu::Adapter
      REPO_URL = "https://github.com/cceh/capitularia"
      SITE = "https://capitularia.uni-koeln.de"
      SPARSE_PATHS = ["/mss/*.xml", "/capit/*/*.xml"].freeze
      MSS_DIR = "mss"
      CAPIT_DIR = "capit"
      LISTS_DIR = "lists"
      EDITION_FILE = "bk-textzeuge.xml"
      URN_PREFIX = "urn:nabu:capitularia:"
      LANGUAGE = "lat"
      GENRE = "capitulare"
      AVAILABILITY = /frei\s+zugänglich\s+und\s+nicht-kommerziell/
      TEI_ROOT = /<TEI[\s>]/
      TRANSCRIBED = %r{<ab\b[^>]*[^/>]>(?!\s*</ab>)}
      EDITION_NOTE = "Boretius, A. and Krause, V., Capitularia regum Francorum (MGH Capit. 1–2, 1883–1897), " \
                     "as encoded by Capitularia"

      MANIFEST = Nabu::SourceManifest.new(
        id: "capitularia",
        name: "Capitularia — the edition of the Frankish capitularies (Cologne): the Boretius–Krause text " \
              "and the manuscript transcriptions",
        license: "Non-commercial — every file's <availability>: \"Die Inhalte sind frei zugänglich und " \
                 "nicht-kommerziell.\" / \"Content is freely available on a non-commercial basis.\" (read " \
                 "2026-12-25); the site notice states CC BY-SA 4.0 for the site's texts. Cite Capitularia. " \
                 "Edition der fränkischen Herrschererlasse, ed. Karl Ubl et al., Köln 2014–, " \
                 "#{SITE}; data #{REPO_URL}",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "capitularia-tei"
      )

      def self.manifest = MANIFEST

      # Witness → edition edges (class note).
      def self.reference_edges? = true

      def self.reference_producer(catalog:, journal:)
        LibraryReferences.new(catalog: catalog, journal: journal, producer: "capitularia")
      end

      # The capitulary's urn key: "BK.20a" → "bk-nr-020a"; nil for a
      # capitulary outside Boretius–Krause (Mordek.27, Ansegis.1).
      def self.bk_key(capitulary)
        match = capitulary.to_s.match(/\ABK\.(\d+)([a-z]*)\z/)
        match && format("bk-nr-%<n>03d%<s>s", n: Integer(match[1], 10), s: match[2])
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        scan(workdir).refs.each(&block)
      end

      def discovery_skips(workdir)
        scan(workdir).skips
      end

      def parse(document_ref)
        case document_ref.metadata.fetch("grain")
        when "edition" then parse_edition(document_ref)
        when "witness" then parse_witness(document_ref)
        else raise ParseError, "#{document_ref.id}: unknown grain"
        end
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: REPO_URL, workdir: workdir, progress: progress, force: force, sparse: SPARSE_PATHS)
      end

      private

      Scan = Data.define(:refs, :skips)
      private_constant :Scan

      def scan(workdir)
        @scans ||= {}
        @scans[File.expand_path(workdir)] ||= build_scan(File.expand_path(workdir))
      end

      def build_scan(workdir)
        refs = []
        counts = Hash.new(0)
        unrecognized = []
        Dir.glob(File.join(workdir, MSS_DIR, "*.xml")).each do |path|
          classify_mss(workdir, path, refs, counts, unrecognized)
        end
        Dir.glob(File.join(workdir, CAPIT_DIR, "*", "*.xml")).each do |path|
          counts[File.basename(File.dirname(path)) == LISTS_DIR ? :list : :register] += 1
        end
        Scan.new(refs: refs.sort_by(&:id), skips: skips(counts, unrecognized))
      end

      def classify_mss(workdir, path, refs, counts, unrecognized)
        content = SourceRead.utf8_file(path, label: manifest.id)
        name = File.basename(path)
        if name == EDITION_FILE
          edition(workdir).each { |cap| refs << edition_ref(path, cap) if self.class.bk_key(cap.bk) }
        elsif !content.match?(TEI_ROOT) || !content.match?(AVAILABILITY)
          unrecognized << "#{MSS_DIR}/#{name}: not a TEI witness carrying the common availability statement"
        elsif content.match?(TRANSCRIBED)
          refs << witness_ref(path)
        else
          counts[:description] += 1
        end
      end

      def skips(counts, unrecognized)
        notes = []
        notes << "#{counts[:description]} manuscript files are the description only (no transcribed block)" if
          counts[:description].positive?
        if counts[:register].positive?
          notes << "#{counts[:register]} capitulary register pages (commentary and dating; read as the edition's " \
                   "dates, not documents)"
        end
        notes << "#{counts[:list]} register lists" if counts[:list].positive?
        DiscoverySkips.new(skipped_by_rule: counts.values.sum, unrecognized: unrecognized.size,
                           notes: notes + unrecognized)
      end

      def edition_ref(path, cap)
        key = self.class.bk_key(cap.bk)
        Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{key}", path: File.expand_path(path),
                              metadata: { "grain" => "edition", "bk" => cap.bk })
      end

      def witness_ref(path)
        stem = File.basename(path, ".xml")
        Nabu::DocumentRef.new(source_id: manifest.id, id: "#{URN_PREFIX}#{stem}", path: File.expand_path(path),
                              metadata: { "grain" => "witness", "stem" => stem })
      end

      # The edition's capitularies, memoized per workdir (one 3.8 MB read).
      def edition(workdir)
        @editions ||= {}
        @editions[workdir] ||= begin
          path = File.join(workdir, MSS_DIR, EDITION_FILE)
          if File.file?(path)
            doc = CapitulariaTeiParser.xml(SourceRead.utf8_file(path, label: manifest.id), path: path)
            CapitulariaTeiParser.edition(doc)
          else
            []
          end
        end
      end

      def workdir_of(path) = File.dirname(File.expand_path(path), 2)

      def parse_edition(ref)
        workdir = workdir_of(ref.path)
        bk = ref.metadata.fetch("bk")
        cap = edition(workdir).find { |c| c.bk == bk } or
          raise ParseError, "#{ref.path}: #{bk} vanished between discover and parse"
        register = register_doc(workdir, self.class.bk_key(bk))
        dating = register && CapitulariaTeiParser.register_dating(register)
        title = (register && CapitulariaTeiParser.register_title(register)) || bk.sub("BK.", "BK ")
        metadata = { "bk" => bk, "genre" => GENRE, "edition" => EDITION_NOTE }
        metadata["date"] = date_hash(dating, klass: "composition") if dating
        document = Nabu::Document.new(urn: ref.id, language: LANGUAGE, title: title,
                                      canonical_path: ref.path, metadata: metadata)
        cap.blocks.each do |block|
          suffix = block.id.to_s.sub(/\ABK_TXT\./, "")
          document << passage("#{ref.id}:#{suffix}", block, document.size)
        end
        document
      end

      def parse_witness(ref)
        stem = ref.metadata.fetch("stem")
        doc = CapitulariaTeiParser.xml(SourceRead.utf8_file(ref.path, label: manifest.id), path: ref.path)
        header = CapitulariaTeiParser.witness_header(doc)
        blocks = CapitulariaTeiParser.witness_blocks(doc)
        raise ParseError, "#{ref.path}: no transcribed block" if blocks.empty?

        document = Nabu::Document.new(urn: ref.id, language: LANGUAGE, title: header["title"],
                                      canonical_path: ref.path,
                                      metadata: witness_metadata(ref, header, blocks))
        seen = {}
        blocks.each_with_index do |block, index|
          suffix = witness_suffix(stem, block.id, index)
          suffix = "ab#{index + 1}" if seen[suffix]
          seen[suffix] = true
          document << passage("#{ref.id}:#{suffix}", block, document.size)
        end
        document
      end

      def witness_metadata(ref, header, blocks)
        heads = header["heads"]
        dating = CapitulariaTeiParser.witness_dating(heads)
        capitularies = blocks.filter_map(&:capitulary).uniq
        held = edition(workdir_of(ref.path)).map(&:bk)
        related = capitularies.select { |bk| held.include?(bk) }.map { |bk| "#{URN_PREFIX}#{self.class.bk_key(bk)}" }
        metadata = header.slice("settlement", "repository", "idno", "siglum").reject { |_, v| v.empty? }
        metadata["shelfmark"] = header["title"]
        metadata["transcribed"] = header["subtitle"] unless header["subtitle"].empty?
        metadata["genre"] = GENRE
        metadata["capitularies"] = capitularies
        metadata["related"] = related unless related.empty?
        metadata["date"] = date_hash(dating) if dating
        place = CapitulariaTeiParser.witness_place(heads)
        metadata["orig_place"] = place if place
        metadata
      end

      def witness_suffix(stem, id, index)
        key = id.to_s.delete_prefix("#{stem}-").delete_prefix("#{stem}_")
        return "ab#{index + 1}" if id.nil? || key == id.to_s || !key.match?(/\A[0-9A-Za-z][0-9A-Za-z._-]*\z/)

        key
      end

      def passage(urn, block, sequence)
        annotations = { "type" => block.type, "corresp" => block.corresp, "capitulary" => block.capitulary,
                        "folio" => block.folio, "tei_id" => block.id }.compact
        Nabu::Passage.new(urn: urn, language: LANGUAGE, text: block.text, sequence: sequence,
                          annotations: annotations)
      end

      def date_hash(dating, klass: nil)
        { "not_before" => dating.not_before, "not_after" => dating.not_after, "raw" => dating.raw,
          "class" => klass }.compact
      end

      def register_doc(workdir, key)
        path = Dir.glob(File.join(workdir, CAPIT_DIR, "*", "#{key}.xml")).min
        return nil if path.nil?

        CapitulariaTeiParser.xml(SourceRead.utf8_file(path, label: manifest.id), path: path)
      end
    end
  end
end
