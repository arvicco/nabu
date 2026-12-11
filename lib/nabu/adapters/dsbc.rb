# frozen_string_literal: true

require "csv"
require "nokogiri"

module Nabu
  module Adapters
    # The Digital Sanskrit Buddhist Canon (DSBC) — the University of the
    # West's romanized Sanskrit Buddhist etext library (www.dsbcproject.org,
    # keyed by the Nagarjuna Institute of Exact Methods, Kathmandu): sūtras,
    # śāstras, tantras, stotras, avadānas and vinaya texts, most of them
    # typed from 20th-century printed editions (the Darbhanga Buddhist
    # Sanskrit Texts series and others).
    #
    # == The route: the Intellexus meta-repository, not the website
    #
    # The DSBC site serves each text as paged HTML; there is no download.
    # The ERC-funded Intellexus project scraped the whole site, joined each
    # text's pages, stripped the HTML and wrapped every text in a TEI header
    # (github.com/con-jo-ry/ilx_skt, `corpus/dsbc/`, 455 files, 35 MB; the
    # catalogue `metadata/dsbc.csv`, one row per file). That repository is
    # 662 MB with six other collections, so the fetch is a SPARSE GitFetch
    # cone of exactly the DSBC tree, its catalogue and the repository
    # readme — the only network cost is the cone's blobs, no page crawl.
    #
    # == Document and passage grain
    #
    # Document = one TEI file = one DSBC catalogue entry
    # (urn:nabu:dsbc:<book number>, the number of the DSBC page
    # canon-text/book/<n> and of the file's `dsbc_catalog` idno — stable
    # upstream ids, never the transliterated filename). Each `<div>` is one
    # DSBC chapter page: one `<head>` (the section annotation) and one `<p>`
    # holding the page text as plain lines. The scrape kept three layouts:
    #
    # - blank-line blocks (most texts): a block is a passage; a block of up
    #   to KEEP_WHOLE characters with internal line breaks (a stanza) stays
    #   whole;
    # - print lines (about ninety texts keyed line by line from the printed
    #   page, few or no blank lines): a block past KEEP_WHOLE splits into
    #   its lines;
    # - single giant lines (a whole chapter in one line, up to 339,183
    #   characters): a unit past LONG_UNIT splits at daṇḍa boundaries into
    #   pieces of at most CHUNK characters, annotated split: long-line.
    #
    # Two readings ride on top. HALF-VERSE PAIRING: where the site set the
    # two halves of a numbered verse as separate blocks ("… |" then
    # "… || 1 ||"), the pair is one passage — only a short unit ending in a
    # single daṇḍa followed by a short unit ending in a NUMBERED double
    # daṇḍa pairs, so prose paragraphs and unnumbered pādas stay apart.
    # PAGE MARKS: a unit that is only a
    # bracketed number ("( 1 )", the printed edition's page) is no passage;
    # it rides as the page annotation of the passages after it in its div.
    # Passage urn = <doc>:<div ordinal>.<passage ordinal>. Text is verbatim
    # (whitespace collapsed, NFC): the editions' own ṃ/ṁ, avagraha and
    # bracketed conjectures stay as keyed.
    #
    # == What is left out (skipped by rule, counted in discovery_skips)
    #
    # - the TEXT-LESS record: one file whose divs are all empty
    #   (Jñānaprasthāna, book_102 — the site lists its chapters only);
    # - MODERN WORKS (MODERN_WORKS, 27 files, each with its evidence): the
    #   library admits pre-modern texts under a digitizer's claim, and these
    #   are not — 20th-century Sanskrit compositions (Śānti Bhikṣu Śāstrī's
    #   kāvyas, a dance-drama, essays, two glossaries citing modern editions
    #   by page) and modern translations or restorations INTO Sanskrit from
    #   Pali, Tibetan or Chinese (named in their own colophons, a
    #   "(kha) saṃskṛte punaruddhṛtam" line, a Tibetan-translators' colophon
    #   or a bilingual Sanskrit/Tibetan title header, or in the catalogue's
    #   own remark). The catalogue's `reconstructed (y/n)` column is empty on
    #   every row, so a restoration that does not announce itself in its
    #   text cannot be told apart and stays in.
    #
    # Census 2026-12-11 (commit 895fc555, the 2026-10-17 tip; the
    # meta-repository's catalogue lists 455 DSBC texts in 455 rows,
    # matching the 455 files one to one; dsbcproject.org itself refused
    # this census's one request, robots.txt included, with a 406):
    # 455 = 427 documents + 1 text-less + 27 modern.
    # The 427 parse to 162,308 passages (1,130 of them long-line pieces,
    # 18,484 carrying a page), 0 errors.
    #
    # == Metadata mined (header + catalogue row)
    #
    # title, author (24 files) with author_ref (the meta-repository's
    # person id), the DSBC credits (input_personnel, proof_reader), toh (the
    # catalogue's Derge numbers "D4035" as the e84000 join key "toh4035"),
    # cbeta (Taishō numbers verbatim, "?" kept), dsbc_url, source_scan (the
    # archive.org pointer), dsbc_catalog, and from the catalogue row the
    # GRETIL duplicate: gretil_witness (urn:nabu:gretil:<file stem> — 160
    # rows point into gretil_sa, the corpus the gretil source holds) with
    # best_text false (the meta-repository ranks the GRETIL text higher).
    # No composition date, place or genre is carried anywhere: the header
    # date 2008 is the digitization's.
    #
    # == License (class nc)
    #
    # The usage policy, verbatim in every file's <availability>: "These
    # e-texts are compiled and provided by the University of the West
    # strictly for noncommercial educational and research purposes. Rights
    # in the compilation, indexing, and transliteration are held by the
    # University of the West. Reproduction of DSBC contents without
    # permission is prohibited." The texts themselves are pre-modern and in
    # the public domain; the claim is the digitizer's, admitted and credited.
    # Never redistributed: the fixture bytes live in the gitignored
    # local/fixtures/dsbc/.
    class Dsbc < Nabu::Adapter
      SLUG = "dsbc"
      REPO_URL = "https://github.com/con-jo-ry/ilx_skt"
      SPARSE_PATHS = ["corpus/dsbc", "metadata/dsbc.csv", "readme.md"].freeze
      CORPUS_DIR = File.join("corpus", "dsbc")
      CATALOGUE = File.join("metadata", "dsbc.csv")
      LANGUAGE = "san-Latn"

      USAGE_POLICY = "These e-texts are compiled and provided by the University of the West strictly for " \
                     "noncommercial educational and research purposes. Rights in the compilation, indexing, " \
                     "and transliteration are held by the University of the West. Reproduction of DSBC " \
                     "contents without permission is prohibited."

      CREDIT = "Digital Sanskrit Buddhist Canon (University of the West; keyed by the Nagarjuna Institute " \
               "of Exact Methods), www.dsbcproject.org — in the TEI conversion of the Intellexus project " \
               "(github.com/con-jo-ry/ilx_skt)"

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "Digital Sanskrit Buddhist Canon (DSBC, University of the West)",
        license: "DSBC usage policy, verbatim: \"#{USAGE_POLICY}\" The underlying texts are pre-modern and in " \
                 "the public domain; the policy is the digitizer's claim, honored — noncommercial research " \
                 "use, credited, never redistributed.",
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "dsbc-tei",
        credit: CREDIT
      )

      # The modern works held out, by DSBC catalogue number, each with the
      # evidence read in the file itself (or the catalogue's own remark).
      MODERN_WORKS = {
        # 20th-century compositions
        "book_111" => "Vikramāraccivaibhava — verse by Śānti Bhikṣu Śāstrī, signed with his Leipzig doctorate, " \
                      "dated Buddhist era 2510 (1966)",
        "book_229" => "Bauddhatantrakośa (I) — a modern dictionary of tantric terms, every quotation cited by " \
                      "page of a modern edition",
        "book_272" => "Nālandādahana — a modern dance-drama by Subrahmaṇya, staged at the gate of Nālandā " \
                      "university",
        "book_353" => "Upodghāta — the introduction to a modern edition of the Caryāgītikoṣa, signed by " \
                      "Śāntibhikṣu (Śānti Bhikṣu Śāstrī)",
        "book_719" => "Bauddha manīṣā Bauddheṣu Pramāṇamīmāṃsā — a modern essay on Buddhist epistemology",
        "book_747" => "Śvānastavakāvya — by Jñāneśvara of Davuldeṇa (20th-century Sri Lanka), so its closing " \
                      "verse",
        "book_749" => "Bauddhapāribhāṣikā śabdā — a modern glossary, every quotation cited by page of a " \
                      "modern edition",
        "book_823" => "Bauddhadharme tathā purāṇeṣu karuṇā — a modern monograph citing university presses " \
                      "and publishers",
        "book_832" => "Vajrayānadarśanamīmāṃsā — a modern treatise surveying the Vajrayāna and its " \
                      "translations",
        "book_848" => "Saṅgītamālikā — songs by Dr Yatīndravimala Caudhurī (20th century), so its opening",
        "book_893" => "Ālavakasūtta — modern Sanskrit prose (it cites French scientists on the Sahara)",
        "book_909" => "Buddhodayakāvya — by Śānti Bhikṣu Śāstrī (20th century), so its opening",
        # modern translations and restorations into Sanskrit
        "book_30" => "Āryasāgaranāgarājaparipṛcchā — restored into Sanskrit from the Tibetan, so its opening " \
                     "(\"saṃskṛte punaruddhṛtam\")",
        "book_64" => "Āryacaturdharmanirdeśasūtra — restored into Sanskrit from the Tibetan, so its opening " \
                     "(\"saṃskṛte punaruddhāritam\")",
        "book_97" => "Abhidharmāmṛta — Śānti Bhikṣu Śāstrī's restoration from the Chinese (T1553; the " \
                     "Sanskrit original is lost)",
        "book_100" => "Āryadharmadhātugarbhavivaraṇa — opens with the bilingual Sanskrit/Tibetan title header " \
                      "of the restorations from the Tibetan",
        "book_103" => "Subodhālaṅkāra — Saṅgharakṣita's Pali work translated into Sanskrit by Dr Brahmamitra " \
                      "Avasthī, so its colophon",
        "book_243" => "Madhyamakāvatāra — opens with the bilingual Sanskrit/Tibetan title header of the " \
                      "restorations from the Tibetan",
        "book_251" => "Satyadvayāvatāra — closes with the Tibetan translators' colophon, the mark of a " \
                      "restoration from the Tibetan",
        "book_261" => "Bodhisattvādikarmikamārgāvatāradeśanā — closes with the Tibetan translator's colophon, " \
                      "the mark of a restoration from the Tibetan",
        "book_274" => "Nītiśāstra (Masūrākṣa) — closes with the Tibetan translators' colophon, the mark of a " \
                      "restoration from the Tibetan",
        "book_279" => "Āryaprajñāpāramitāvajracchedikāṭīkā — restored into Sanskrit from the Tibetan, so its " \
                      "colophon",
        "book_321" => "Āryaśālistambakamahāyānasūtraṭīkā — restored into Sanskrit from the Tibetan, so its " \
                      "opening (\"saṃskṛta-punaruddhāraḥ\")",
        "book_334" => "Pañcaskandhaprakaraṇa — restored into Sanskrit from the Tibetan by Śānti Bhikṣu " \
                      "Śāstrī, so its colophon",
        "book_867" => "Mahāyānasaṃgraha — a restoration from the Tibetan and Chinese, so the catalogue's own " \
                      "remark (\"reconstructed from Chn or TIb\")",
        "book_879" => "Vimalaratnalekha — opens with the bilingual Sanskrit/Tibetan title header of the " \
                      "restorations from the Tibetan",
        "book_901" => "Dharmadhātudarśanagīti — closes with the Tibetan translators' colophon, the mark of a " \
                      "restoration from the Tibetan"
      }.freeze

      KEEP_WHOLE = 600   # a blank-line block up to this length stays whole (a stanza)
      LONG_UNIT = 5000   # a unit past this length is split…
      CHUNK = 2500       # …into pieces of at most this length
      HALF_VERSE = 160   # the longest unit that pairs as a half-verse
      SINGLE_DANDA_END = /(?<!\|)\|\s*\z/
      NUMBERED_VERSE_END = /\|\|[^|]*\d[^|]*\|\|\s*\z/
      PAGE_MARK = /\A\(\s*(\d+)\s*\)\z/
      DANDA_BREAK = /(?<=\|)\s+(?=[^\s|\d(])/
      BLANK_LINE = /\n[ \t\r]*\n/

      # One parsed file header.
      Header = Data.define(:catalog, :title, :author, :author_ref, :input_personnel, :proof_reader,
                           :toh, :cbeta, :dsbc_url, :source_scan)
      private_constant :Header

      def self.manifest = MANIFEST

      # #parse is pure per ref: it reads only the ref's file and the
      # catalogue row discover put in the ref's metadata (the census memo is
      # discovery-side), so rebuild may fan it out to forked workers. The
      # serial parse of the whole cone took 711 s on 2026-12-11, nearly all
      # of it the passages' search-form minting.
      def self.parallel_parse? = true

      # Sparse GitFetch (class note): only the DSBC cone materializes.
      def fetch(workdir, progress: nil, force: false)
        @census = nil
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir)[:refs].each(&block)
      end

      def discovery_skips(workdir)
        result = census(workdir)
        notes = result[:textless].map { |name| "#{name}: text-less record (every div empty) — skipped by rule" }
        notes += result[:modern].map { |name, why| "#{name}: modern work (#{why}) — skipped by rule" }
        notes += result[:unrecognized].map { |name| "#{name}: no dsbc_catalog idno — unrecognized" }
        Nabu::Adapter::DiscoverySkips.new(
          skipped_by_rule: result[:textless].size + result[:modern].size,
          unrecognized: result[:unrecognized].size,
          notes: notes
        )
      end

      def parse(document_ref)
        xml = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: SLUG))
        xml.remove_namespaces!
        header = read_header(xml) || raise(ParseError, "#{document_ref.id}: no dsbc_catalog idno")
        document = Nabu::Document.new(
          urn: document_ref.id, language: LANGUAGE, title: header.title,
          canonical_path: document_ref.path,
          metadata: metadata_for(header, document_ref.metadata.fetch("catalogue", {}))
        )
        sequence = 0
        xml.xpath("//text/body/div").each_with_index do |div, index|
          passages_for(div).each_with_index do |(text, annotations), k|
            sequence += 1
            document << Nabu::Passage.new(urn: "#{document_ref.id}:#{index + 1}.#{k + 1}", language: LANGUAGE,
                                          text: text, annotations: annotations, sequence: sequence)
          end
        end
        raise ParseError, "#{document_ref.id}: no passages" if sequence.zero?

        document
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{document_ref.id}: #{e.message}"
      end

      # --- segmentation (public for tests and the census) ------------------

      # The div's passages as [text, annotations] pairs (class note).
      def passages_for(div)
        section = clean(div.at_xpath("head")&.text)
        units = div.xpath("p").flat_map { |p| units_of(p.text) }
        page = nil
        out = []
        pending = nil
        units.each do |unit|
          if (mark = unit[PAGE_MARK, 1])
            out << pending if pending
            pending = nil
            page = mark
            next
          end
          base = { "section" => section, "page" => page }.compact
          if pending && unit.length <= HALF_VERSE && unit.match?(NUMBERED_VERSE_END)
            out << ["#{pending[0]} #{unit}", pending[1]]
            pending = nil
            next
          end
          out << pending if pending
          pending = nil
          if half_verse?(unit)
            pending = [unit, base]
          else
            out.concat(split_long(unit).map do |piece, split|
              [piece, split ? base.merge("split" => "long-line") : base]
            end)
          end
        end
        out << pending if pending
        out
      end

      private

      def repo_url = REPO_URL

      def half_verse?(unit)
        unit.length <= HALF_VERSE && unit.match?(SINGLE_DANDA_END) && !unit.match?(NUMBERED_VERSE_END)
      end

      # The <p> text as units: blank-line blocks, a long block split into
      # its lines; whitespace collapsed, NFC.
      def units_of(text)
        text.split(BLANK_LINE).flat_map do |block|
          block = block.strip
          next [] if block.empty?

          parts = block.length <= KEEP_WHOLE ? [block] : block.split("\n")
          parts.filter_map { |part| clean(part) }
        end
      end

      # [[piece, split?]] — a unit past LONG_UNIT in daṇḍa-bounded pieces.
      def split_long(unit)
        return [[unit, false]] if unit.length <= LONG_UNIT

        pieces = []
        current = +""
        unit.split(DANDA_BREAK).flat_map { |segment| hard_wrap(segment) }.each do |segment|
          if !current.empty? && current.length + 1 + segment.length > CHUNK
            pieces << current
            current = +""
          end
          current = current.empty? ? +segment : "#{current} #{segment}"
        end
        pieces << current unless current.empty?
        pieces.map { |piece| [piece, true] }
      end

      # A daṇḍa-less stretch past CHUNK breaks at the last space before it.
      def hard_wrap(segment)
        out = []
        while segment.length > CHUNK
          cut = segment.rindex(" ", CHUNK) || CHUNK
          cut = CHUNK if cut.zero?
          out << segment[0, cut]
          segment = segment[cut..].lstrip
        end
        out << segment unless segment.empty?
        out
      end

      def clean(text)
        return nil if text.nil?

        value = Nabu::Normalize.nfc(text.gsub(/\s+/, " ").strip)
        value.empty? ? nil : value
      end

      # --- discovery --------------------------------------------------------

      def census(workdir)
        @census ||= {}
        @census[File.expand_path(workdir)] ||= take_census(workdir)
      end

      def take_census(workdir)
        result = { refs: [], textless: [], modern: [], unrecognized: [] }
        dir = File.join(workdir, CORPUS_DIR)
        return result unless File.directory?(dir)

        rows = catalogue_rows(workdir)
        Dir.glob(File.join(dir, "*.xml")).each do |path|
          name = File.basename(path)
          raw = begin
            SourceRead.utf8_file(path, label: SLUG)
          rescue ParseError
            nil # bad bytes: counted unrecognized, never a silent drop
          end
          catalog = raw && raw[%r{<idno type="dsbc_catalog">\s*([^<\s]+)\s*</idno>}, 1]
          if catalog.nil?
            result[:unrecognized] << name
          elsif (why = MODERN_WORKS[catalog])
            result[:modern] << ["#{catalog} #{name}", why]
          elsif body_empty?(raw)
            result[:textless] << "#{catalog} #{name}"
          else
            result[:refs] << ref_for(path, catalog, rows[catalog])
          end
        end
        result[:refs].sort_by!(&:id)
        result
      end

      def body_empty?(raw)
        body = raw[%r{<body>(.*)</body>}m, 1].to_s
        !body.match?(%r{<p>[^<]*\S[^<]*</p>})
      end

      def ref_for(path, catalog, row)
        Nabu::DocumentRef.new(
          source_id: SLUG, id: "urn:nabu:dsbc:#{catalog.delete_prefix('book_')}",
          path: File.expand_path(path), metadata: { "catalogue" => row || {} }
        )
      end

      # The catalogue rows this adapter reads, keyed by catalogue number.
      def catalogue_rows(workdir)
        path = File.join(workdir, CATALOGUE)
        return {} unless File.file?(path)

        CSV.parse(SourceRead.utf8_file(path, label: SLUG), headers: true).each_with_object({}) do |row, by_no|
          number = row["catalogue_no"].to_s.strip
          next if number.empty?

          by_no[number] = {
            "duplicate_of_standard" => row["duplicate_of_standard"].to_s.strip,
            "best_text" => row["best_text"].to_s.strip
          }
        end
      end

      # --- header -----------------------------------------------------------

      def read_header(xml)
        catalog = clean(xml.at_xpath("//sourceDesc//idno[@type='dsbc_catalog']")&.text)
        return nil if catalog.nil?

        author = xml.at_xpath("//titleStmt/author")
        Header.new(
          catalog: catalog,
          title: clean(xml.at_xpath("//titleStmt/title")&.text),
          author: clean(author&.text),
          author_ref: clean(author&.[]("ref")),
          input_personnel: resp_name(xml, "Input Personnel"),
          proof_reader: resp_name(xml, "Proof Reader"),
          toh: split_ids(xml.at_xpath("//sourceDesc//idno[@type='tōhoku']")&.text).map { |d| toh_key(d) },
          cbeta: split_ids(xml.at_xpath("//sourceDesc//idno[@type='cbeta']")&.text),
          dsbc_url: clean(xml.at_xpath("//sourceDesc//ptr[@type='dsbc_url']")&.[]("target")),
          source_scan: clean(xml.at_xpath("//sourceDesc//ptr[@type='archive_url']")&.[]("target"))
        )
      end

      def resp_name(xml, resp)
        clean(xml.xpath("//titleStmt/respStmt").find { |r| clean(r.at_xpath("resp")&.text) == resp }
                &.at_xpath("name")&.text)
      end

      def split_ids(text)
        return [] if text.nil?

        text.split(",").filter_map { |id| clean(id) }
      end

      # "D4035" → "toh4035" (the e84000 join-key spelling); anything else verbatim.
      def toh_key(id) = id.sub(/\AD(?=\d)/, "toh")

      def metadata_for(header, row)
        meta = {
          "author" => header.author, "author_ref" => header.author_ref,
          "input_personnel" => header.input_personnel, "proof_reader" => header.proof_reader,
          "toh" => header.toh, "cbeta" => header.cbeta,
          "dsbc_url" => header.dsbc_url, "source_scan" => header.source_scan,
          "dsbc_catalog" => header.catalog
        }
        witness = row["duplicate_of_standard"].to_s
        if witness.start_with?("gretil_sa/")
          meta["gretil_witness"] = "urn:nabu:gretil:#{File.basename(witness, '.xml')}"
          meta["best_text"] = false if row["best_text"] == "n"
        elsif !witness.empty?
          meta["duplicate_of"] = witness
        end
        meta.reject { |_key, value| value.nil? || (value.respond_to?(:empty?) && value.empty?) }
      end
    end
  end
end
