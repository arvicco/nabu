# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"
require_relative "../calendar_eras"
require_relative "../fetch/zip_fetch"

module Nabu
  module Adapters
    # PAThs colophons — the Coptic colophon corpus of the PAThs project
    # ("Tracking Papyrus and Parchment Paths: An Archaeological Atlas of
    # Coptic Literature", ERC Advanced Grant, Sapienza Università di Roma;
    # github.com/paths-erc/coptic-texts). A colophon is the note a copyist,
    # donor or reader wrote into a manuscript — the book's dedication to a
    # monastery or church, the donor and his village, the copyist's name,
    # rank and town, often the year by the Era of the Martyrs. 263 TEI files,
    # one colophon (or a manuscript's group of colophons) each, transcribed
    # diplomatically (`|` = the manuscript's line break, `(5)` = every fifth
    # line, `[ ]` restorations kept), with <persName type=… ref=
    # "paths.persons.N">, <placeName type=… ref="paths.places.N">,
    # <roleName type=…> and a few <date type="commemoration"> tags.
    #
    # == Upstream's delivery grains (census of the pinned tree, 2026-11-30)
    #
    # The repository at the pin holds 270 files:
    # - colophons/paths.colophons.<n>.xml — 263 files (n = 1..272, nine
    #   numbers unused): TAKEN, one document each. The file NUMBER is the
    #   identity: the in-file <title> is a copy-paste artefact on 60 files
    #   (most of 194–272, and 81, carry a neighbour's number, e.g. 230 says
    #   "paths.colophons 197"); it rides as "upstream_title".
    # - cc0152.xml, cc0256.xml, cc0407.xml, cc0418.xml — the four long
    #   hagiographic texts (Lives of Paul of Tamma, Apollo/Phib, Aphou,
    #   Longinus and Lucius; CMCL clavis numbers): REJECTED BY RULE, a
    #   duplicate grain — Coptic SCRIPTORIUM holds each one, re-annotated,
    #   built from exactly these files (its life-paul-tamma, life-phib,
    #   life-aphou and life-longinus-lucius corpora name
    #   paths-erc/coptic-texts/…/ccNNNN.xml as their source), and that
    #   source is live here. Counted in discovery_skips, never parsed.
    # - paths-schema.xsd (the validation schema), README.md, .gitignore:
    #   repository furniture, skipped by rule.
    # Anything else counts unrecognized.
    #
    # == The documents and passages
    #
    #   urn:nabu:paths-colophons:colophon.<n>         the file
    #   urn:nabu:paths-colophons:colophon.<n>:<tail>  one body <p>
    #
    # Upstream's only block is <p>: 261 files carry one, paths.colophons.16
    # two, paths.colophons.104 eight, each of those tagged fol="16v"… (the
    # folio it stands on). Passage = one body <p>, tail = its fol label when
    # present, else its 1-based position. Text = the p's text content,
    # whitespace collapsed, otherwise VERBATIM (line dividers, line numbers,
    # brackets, abbreviation expansions, editorial labels "Col. I", "B:" —
    # the edition as written). Language per passage: a passage written
    # wholly in Greek letters (no Coptic-block letter) is grc, every other
    # cop; the document takes cop unless every passage is grc.
    #
    # == Malformed files (libxml recovery, declared)
    #
    # Eight colophon files are not well-formed (an unclosed header <p>, an
    # attribute without a name, mis-nested persName/placeName, a missing
    # </TEI>). They are parsed in libxml's RECOVER mode (Nokogiri's
    # default) and carry "xml_recovered" (the error count and the first
    # error) in metadata; never quarantined for upstream's tag slips. Where
    # recovery still drops text (85, 139) the paragraph is re-read from the
    # markup (restore_lost_text!), so every letter upstream wrote is held;
    # a broken tag's own bytes can surface as text (4: "</p laceName>"
    # leaves "laceName>") — upstream's bytes, never cleaned.
    #
    # == Mined axes
    #
    # - Date: the colophon's own year by the Era of Diocletian / of the
    #   Martyrs (Anno Martyrum), read from the TEXT (no tag carries it):
    #   EraDates finds the era formula (ἀπὸ Διοκλητιανοῦ, ⲇⲓⲟⲕⲗⲏⲧⲓⲁⲛⲟⲩ,
    #   κατὰ χρόνου τῶν ἁγίων μαρτύρων, ⲛ̄ⲛⲉⲙⲁⲣⲧⲩⲣⲟⲥ …) and the alphabetic
    #   numeral beside it. CONVERSION: AM year Y began 1 Thoth (29 August)
    #   of 283+Y CE and ended in 284+Y, so the envelope is the signed-year
    #   pair (283+Y, 284+Y); several stated era years envelope min..max.
    #   The editors' expanded abbreviation ("ⲙ(ⲁ)ⲣ(ⲧⲩⲣⲱⲛ)") reads whole.
    #   Month and day ride raw (never a sub-year bound). The Hijra
    #   ("ἔτους Σαρακηνῶν", ⲥⲁⲣⲁⲕⲏⲛⲱⲛ) and the Alexandrian world era ("τοῦ
    #   κόσμου", "ⲭⲣ(ⲟⲛⲟⲥ) ⲁⲇⲁⲙ") convert through Nabu::CalendarEras: they
    #   bound a colophon that states no martyrs' year (seven do), and
    #   beside a martyrs' year they ride converted in the raw without
    #   moving the bounds (two colophons disagree by one to eight years —
    #   colophon 80's AH 560 against its AM 883/889). An indiction states
    #   the year's place in a fifteen-year cycle, not a year: it converts
    #   to nothing and stays in the text. An era formula whose numeral is
    #   lost, unreadable or behind an emptied lacuna dates nothing.
    # - Places: every <placeName> with its type (city_village,
    #   district_nomos, monastery …) and its PAThs place id as "paths_id"
    #   (paths.places.N — the PAThs gazetteer, no Trismegistos or Pleiades
    #   ids in the files). The document's "place" is the list of places
    #   the colophon names (the copyist's, donor's and recipient
    #   institution's places together — upstream does not tag which is the
    #   place of copying, so none is ranked). The names keep the edition's
    #   spelling with the manuscript line dividers joined.
    # - Persons and roles: every <persName> (type: copyist, donor, saint,
    #   monk, arch_angel, biblical …; PAThs person id) and <roleName> as
    #   passage annotations, the person/place id lists on the document.
    # - Dialect: upstream marks none (no dialect field on any file); the
    #   documents stay on the bare cop anchor (the posture's note).
    # - Kind: colophons are paratext — a source_kind declaration in
    #   config/kind_map.yml.
    #
    # == Reconciliation (whole-tree dry parse of the pinned archive, 2026-11-30)
    #
    # Upstream advertises its colophons (263 files) and "a selected corpus
    # of hagiographic and homiletic texts" (the four cc*.xml lives). The
    # tree: 263 colophon files → 263 documents / 271 passages (261 files
    # one <p>, 16 two, 104 eight), 0 errors; 7 skipped by rule (the 4
    # Scriptorium-held lives + paths-schema.xsd, README.md, .gitignore),
    # 0 unrecognized. 43 documents dated by their era year (AM 539–1074 =
    # 822–1358 CE) — 66 after the dry parse of 2026-12-28 read the
    # expanded martyrs' abbreviation and the Hijra and world years; 126
    # name a tagged place; 4 documents and 4 passages are wholly Greek; 8
    # recovered from malformed XML.
    #
    # == Licence
    #
    # README.md, verbatim: "All the documents are licensed CC BY-NC-SA 4.0
    # (https://creativecommons.org/licenses/by-nc-sa/4.0/). See the
    # individual files and subdirectories for more licensing information."
    # (no colophon file states another) → class nc.
    #
    # == fetch / pin
    #
    # The repository has no tags or releases and has not moved since
    # 2024-12-02. GitFetch pins tags and branches (`clone --branch`), not
    # bare commits, so the fetch is the house commit pin: ONE ZipFetch of
    # GitHub's commit-addressed archive (codeload …/zip/<COMMIT>, 364 KB),
    # sha256-verified BEFORE the tree mutates (the cntr choreography; two
    # downloads compared byte-identical at pin time). A later upstream push
    # never moves this source; a re-pin is an owner decision.
    class PathsColophons < Nabu::Adapter
      SLUG = "paths-colophons"
      REPO_URL = "https://github.com/paths-erc/coptic-texts"
      COMMIT = "65f8d1dfab5657ba2b5c4e77ecb81e74c55e24bd" # master @ 2024-12-02 ("Typo fix")
      ZIP_URL = "https://codeload.github.com/paths-erc/coptic-texts/zip/#{COMMIT}".freeze
      ZIP_SHA256 = "36390c882634dbca1387bec5f29b1fae9e8539acaa7ffd6e958b8177fb854236"

      URN_PREFIX = "urn:nabu:paths-colophons:"
      LANGUAGE = "cop"
      GREEK = "grc"

      COLOPHON_FILE = %r{\Acolophons/paths\.colophons\.(\d+)\.xml\z}
      LONG_TEXT = /\Acc\d{4}\.xml\z/
      # The Scriptorium corpus each long text lives in (its TT meta names
      # this repository's file as the source).
      HELD_IN_SCRIPTORIUM = {
        "cc0152.xml" => "life-paul-tamma", "cc0256.xml" => "life-phib",
        "cc0407.xml" => "life-aphou", "cc0418.xml" => "life-longinus-lucius"
      }.freeze
      FURNITURE = {
        "README.md" => "the repository readme (licence statement)",
        "paths-schema.xsd" => "the XSD validation schema — a grammar, not a text",
        ".gitignore" => "repository housekeeping"
      }.freeze

      # A passage is grc when it holds Greek letters (Greek and Coptic
      # block, Greek Extended) and no letter of the Coptic block nor the
      # Coptic-only letters of the Greek block (U+03E2–U+03EF: ϣ ϥ ϧ ϩ ϫ ϭ
      # ϯ). Coptic-block SYMBOLS (the ⳨ cross that opens a Greek colophon)
      # are not letters and decide nothing.
      COPTIC_LETTER = /(?=\p{L})[Ⲁ-⳿Ϣ-ϯ]/
      GREEK_LETTER = /[Ͱ-ϡϰ-Ͽἀ-῿]/

      LICENSE = "CC BY-NC-SA 4.0 — the repository README (#{REPO_URL}/blob/#{COMMIT}/README.md), " \
                "verbatim: \"All the documents are licensed CC BY-NC-SA 4.0 " \
                "(https://creativecommons.org/licenses/by-nc-sa/4.0/). See the individual files and " \
                "subdirectories for more licensing information.\"".freeze

      MANIFEST = Nabu::SourceManifest.new(
        id: SLUG,
        name: "PAThs colophons — Coptic manuscript colophons with persons, places and roles tagged",
        license: LICENSE,
        license_class: "nc",
        upstream_url: REPO_URL,
        parser_family: "paths-tei",
        credit: "PAThs — Tracking Papyrus and Parchment Paths: An Archaeological Atlas of Coptic " \
                "Literature (ERC, Sapienza Università di Roma), coptic-texts colophons, CC BY-NC-SA 4.0"
      )

      def self.manifest = MANIFEST

      # #parse re-reads only the one file its ref names.
      def self.parallel_parse? = true

      def self.remote_probe_strategy = :http_zip

      def self.http_probe_targets
        [Nabu::Adapter::HttpProbeTarget.new(
          label: "coptic-texts@#{COMMIT[0, 8]}.zip", zip_url: ZIP_URL, metadata_url: nil, state_subdir: ""
        )]
      end

      # +pin+ exists for the WebMock'd fetch tests — real syncs keep the
      # frozen ZIP_SHA256.
      def initialize(pin: ZIP_SHA256)
        super()
        @pin = pin
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        census(workdir).fetch(:accepted).sort_by(&:first).each do |number, rel|
          block.call(Nabu::DocumentRef.new(source_id: SLUG, id: "#{URN_PREFIX}colophon.#{number}",
                                           path: File.expand_path(File.join(workdir, rel)),
                                           metadata: { "colophon_no" => number }))
        end
      end

      def discovery_skips(workdir)
        result = census(workdir)
        notes = result.fetch(:skipped).map { |rel, why| "#{rel}: skipped by rule — #{why}" } +
                result.fetch(:unrecognized).map { |rel| "#{rel}: unrecognized file in the coptic-texts tree" }
        DiscoverySkips.new(skipped_by_rule: result.fetch(:skipped).size,
                           unrecognized: result.fetch(:unrecognized).size, notes: notes)
      end

      def parse(document_ref)
        number = document_ref.metadata.fetch("colophon_no")
        source = SourceRead.utf8_file(document_ref.path, label: SLUG)
        xml = Nokogiri::XML(source)
        errors = xml.errors.select { |error| error.error? || error.fatal? }
        xml.remove_namespaces!
        blocks = body_blocks(xml, document_ref.path)
        passages = blocks.each_with_index.map { |p, index| passage_of(document_ref.id, p, index) }
        restore_lost_text!(passages, source) if errors.any?
        tails = passages.map { |passage| passage[:tail] }
        if tails.uniq.size != tails.size
          raise ParseError, "#{document_ref.path}: duplicate passage tails #{tails.inspect}"
        end

        document = Nabu::Document.new(urn: document_ref.id, language: document_language(passages),
                                      title: "PAThs colophon #{number}", canonical_path: document_ref.path,
                                      metadata: document_metadata(xml, number, passages, errors))
        passages.each_with_index do |passage, sequence|
          document << Nabu::Passage.new(urn: "#{document_ref.id}:#{passage[:tail]}", language: passage[:language],
                                        text: passage[:text], annotations: passage[:annotations],
                                        sequence: sequence)
        end
        document
      end

      def fetch(workdir, progress: nil, force: false)
        fetch = Nabu::ZipFetch.new(url: ZIP_URL, dir: workdir,
                                   attic_dir: File.join(workdir, ATTIC_DIRNAME), progress: progress)
        begin
          fetch.prepare!
          verify_pin!(fetch)
          guard_mass_deletion!(workdir, fetch.doomed_paths, force: force)
          fetch.complete!
        ensure
          fetch.cleanup!
        end
        Nabu::FetchReport.new(sha: COMMIT, fetched_at: Time.now, notes: fetch_notes(fetch))
      rescue ZipFetch::Error, Nabu::Shell::Error => e
        raise Nabu::FetchError, "#{SLUG} fetch failed into #{workdir}: #{e.message}"
      end

      private

      # -- the tree census -----------------------------------------------------

      def census(workdir)
        result = { accepted: [], skipped: {}, unrecognized: [] }
        return result unless File.directory?(workdir)

        Dir.glob("**/*", File::FNM_DOTMATCH, base: workdir).sort.each do |rel|
          next if rel == ATTIC_DIRNAME || rel.start_with?("#{ATTIC_DIRNAME}/")
          next if File.basename(rel) == Nabu::ZipFetch::STATE_FILE
          next unless File.file?(File.join(workdir, rel))

          classify(rel, result)
        end
        result
      end

      def classify(rel, result)
        if (match = COLOPHON_FILE.match(rel))
          result[:accepted] << [Integer(match[1], 10), rel]
        elsif LONG_TEXT.match?(rel)
          corpus = HELD_IN_SCRIPTORIUM[rel]
          held = corpus ? "Coptic SCRIPTORIUM's #{corpus} corpus" : "Coptic SCRIPTORIUM"
          result[:skipped][rel] = "a long hagiographic text already held in #{held} (built from this file) — " \
                                  "a duplicate grain"
        elsif FURNITURE.key?(rel)
          result[:skipped][rel] = FURNITURE.fetch(rel)
        elsif rel == "manifest.yml"
          nil # a fixture dir's own sentinel file — never upstream data
        else
          result[:unrecognized] << rel
        end
      end

      # -- blocks and passages -------------------------------------------------

      # The body's outermost <p> elements (recovery can nest a p in a p).
      def body_blocks(xml, path)
        blocks = xml.xpath("//body//p[not(ancestor::p)]")
        raise ParseError, "#{path}: no <p> in the TEI body" if blocks.empty?

        blocks
      end

      def passage_of(urn, block, index)
        text = collapse(text_of(block))
        raise ParseError, "#{urn}: body <p> #{index + 1} carries no text" if text.empty?

        fol = block["fol"].to_s.strip
        tail = fol.match?(/\A\d+[rv]?\z/) ? fol : (index + 1).to_s
        language = greek_only?(text) ? GREEK : LANGUAGE
        annotations = annotations_of(block)
        annotations["fol"] = fol unless fol.empty?
        { tail: tail, text: SourceRead.nfc(text, language: language, source: SLUG), language: language,
          annotations: annotations, plain: text }
      end

      # A recovering parse can still DROP text after a fatal error (an
      # attribute without a name loses the rest of the paragraph in
      # paths.colophons.85, a mis-nested persName the tail of 139). When
      # the file's one body paragraph read back fewer letters than its
      # markup holds, its text is re-read from the markup itself: the body
      # with every tag removed (lb/gap as a space, the same rule as
      # text_of), whitespace collapsed. The annotations stay what the tree
      # yielded; "text_source" says which reading the passage carries.
      def restore_lost_text!(passages, source)
        return unless passages.size == 1

        body = source[%r{<body\b[^>]*>(.*?)(?:</body>|\z)}m, 1] or return
        stripped = collapse(body.gsub(/<!--.*?-->/m, "").gsub(/<(?:lb|gap)\b[^>]*>/, " ").gsub(/<[^>]*>/, ""))
        passage = passages.first
        return unless letters(stripped) > letters(passage[:plain])

        passage[:plain] = stripped
        passage[:language] = greek_only?(stripped) ? GREEK : LANGUAGE
        passage[:text] = SourceRead.nfc(stripped, language: passage[:language], source: SLUG)
        passage[:annotations]["text_source"] = "markup-stripped (the recovering parse lost text)"
      end

      def letters(text)
        text.scan(/\p{L}/).size
      end

      # Text nodes in document order; <lb/> and <gap/> read as a space
      # (gap: the edition's lacuna mark — the bracketed text stays).
      def text_of(node)
        out = +""
        node.traverse do |child|
          if child.text?
            out << child.content
          elsif child.element? && %w[lb gap].include?(child.name)
            out << " "
          end
        end
        out
      end

      def annotations_of(block)
        annotations = {}
        persons = tagged(block, "persName") { |node| entity(node, ref: true) }
        places = tagged(block, "placeName") { |node| entity(node, ref: true) }
        roles = tagged(block, "roleName") { |node| entity(node, ref: false) }
        dates = tagged(block, "date") { |node| entity(node, ref: false) }
        annotations["persons"] = persons unless persons.empty?
        annotations["places"] = places unless places.empty?
        annotations["roles"] = roles unless roles.empty?
        annotations["dates"] = dates unless dates.empty?
        annotations
      end

      def tagged(block, name, &)
        block.xpath(".//#{name}").filter_map(&)
      end

      # {"name", "type", "paths_id"} — the name with the manuscript's line
      # dividers joined (join_lines); empty tags (an empty roleName) mint
      # nothing. A ref lost to an attribute slip (raf=, a nameless
      # attribute) is simply absent.
      def entity(node, ref:)
        name = join_lines(collapse(text_of(node)))
        return nil if name.empty?

        entry = { "name" => Normalize.nfc(name) }
        type = node["type"].to_s.strip
        entry["type"] = type unless type.empty?
        id = node["ref"].to_s.strip
        entry["paths_id"] = id if ref && id.match?(/\Apaths\.(?:persons|places)\.\d+\z/)
        entry
      end

      # -- the document ---------------------------------------------------------

      def document_metadata(xml, number, passages, errors)
        metadata = {
          "colophon_no" => number,
          "upstream_title" => collapse(xml.at_xpath("//teiHeader//title")&.text.to_s),
          "upstream_url" => "#{REPO_URL}/blob/#{COMMIT}/colophons/paths.colophons.#{number}.xml"
        }
        metadata["xml_recovered"] = "#{errors.size} libxml error(s); first: #{errors.first.message.strip}" if
          errors.any?
        places = passages.flat_map { |passage| passage[:annotations].fetch("places", []) }
        place_list = places.uniq { |place| place["paths_id"] || place["name"] }
        metadata["place"] = place_list unless place_list.empty?
        ids = ->(key) { passages.flat_map { |p| p[:annotations].fetch(key, []) }.filter_map { |e| e["paths_id"] }.uniq }
        metadata["paths_person_ids"] = ids.call("persons")
        metadata["paths_place_ids"] = ids.call("places")
        date = EraDates.envelope(passages.map { |passage| passage[:plain] }.join(" "))
        metadata["date"] = date if date
        metadata.reject { |_, value| value.nil? || value == "" || value == [] }
      end

      def document_language(passages)
        passages.all? { |passage| passage[:language] == GREEK } ? GREEK : LANGUAGE
      end

      # Greek letters and no Coptic letter (COPTIC_LETTER / GREEK_LETTER).
      def greek_only?(text)
        !COPTIC_LETTER.match?(text) && GREEK_LETTER.match?(text)
      end

      def collapse(text)
        text.gsub(/\s+/, " ").strip
      end

      # The edition's line divider inside a word ("ⲡⲁⲛⲁⲛ|ⲧⲱⲗⲉⲟⲥ",
      # "ⲡⲉⲡⲣⲟ|(15)ⲫⲏⲧⲏⲥ") joins; between words it is a space.
      def join_lines(text)
        text.gsub(/(?<=\S)\|(?:\(\d+\))?(?=\S)/, "").gsub(/\s*\|\s*(?:\(\d+\)\s*)?/, " ").strip
      end

      def verify_pin!(fetch)
        return if fetch.not_modified? || fetch.sha == @pin

        raise Nabu::FetchError,
              "#{SLUG}: the commit archive misses its sha256 pin (expected #{@pin}, got #{fetch.sha}) — " \
              "the archive is commit-addressed (#{COMMIT[0, 12]}), so GitHub regenerated it or the body " \
              "is corrupt; re-verify #{ZIP_URL} and re-pin ZIP_SHA256 deliberately"
      end

      def fetch_notes(fetch)
        base = fetch.not_modified? ? "not modified (304)" : "commit #{COMMIT[0, 8]} archive sha256 pin verified"
        [base, attic_notes(fetch.atticked)].compact.join("; ")
      end

      # The Era of Diocletian / of the Martyrs read from a colophon's text
      # (class note): the era formula, then the alphabetic numeral after it
      # (within four words) or, failing that, before it (within four words —
      # "ⲯⲋ ⲛⲣⲟⲙⲡⲉ ⲛⲇⲓⲟⲕⲗⲏⲧⲓⲁⲛⲟⲥ").
      module EraDates
        VALUES = {
          "α" => 1, "ⲁ" => 1, "β" => 2, "ⲃ" => 2, "γ" => 3, "ⲅ" => 3, "δ" => 4, "ⲇ" => 4,
          "ε" => 5, "ⲉ" => 5, "ϛ" => 6, "ⲋ" => 6, "ζ" => 7, "ⲍ" => 7, "η" => 8, "ⲏ" => 8,
          "θ" => 9, "ⲑ" => 9, "ι" => 10, "ⲓ" => 10, "κ" => 20, "ⲕ" => 20, "λ" => 30, "ⲗ" => 30,
          "μ" => 40, "ⲙ" => 40, "ν" => 50, "ⲛ" => 50, "ξ" => 60, "ⲝ" => 60, "ο" => 70, "ⲟ" => 70,
          "π" => 80, "ⲡ" => 80, "ϙ" => 90, "ϟ" => 90, "ϥ" => 90, "ρ" => 100, "ⲣ" => 100,
          "σ" => 200, "ϲ" => 200, "ⲥ" => 200, "τ" => 300, "ⲧ" => 300, "υ" => 400, "ⲩ" => 400,
          "φ" => 500, "ⲫ" => 500, "χ" => 600, "ⲭ" => 600, "ψ" => 700, "ⲯ" => 700,
          "ω" => 800, "ⲱ" => 800, "ϡ" => 900
        }.freeze
        THOUSANDS = "͵" # U+0375 GREEK LOWER NUMERAL SIGN

        # Diocletian, any spelling and article ("ⲁⲡⲟ ⲇⲓⲟⲕⲗⲏⲧ(ⲓⲁⲛⲟⲩ)",
        # "ⲛⲇⲓⲟⲕⲗⲏϯⲁⲛⲟⲥ", "Διωκλ[η]διανοῦ", "ⲇⲓ̈ⲕ︦ⲗⲏ").
        DIOCLETIAN = /\A(?:ⲛ|ⲁⲡⲟ)?(?:διοκλ|διωκλ|ⲇⲓⲟⲕⲗ|ⲇⲓⲕⲗ)/
        # The martyrs, with any article prefix ("ⲛⲛⲉⲙⲁⲣⲧⲩⲣⲟⲥ", "ⲙμαρτ(ύρων)").
        MARTYRS = /\A[ⲛⲙⲧⲉⲓμ]{0,5}(?:μαρτ|ⲙⲁⲣⲧ|ⲙⲁⲩⲧ)/
        # A martyr word is the era only abbreviated ("μαρτ(ύρων)") or after
        # a time word: χρόνος, ⲣⲟⲙⲡⲉ, ἔτος, or the "holy" of "τῶν ἁγίων".
        TIME_WORD = /χρον|χρων|ⲭⲣⲟⲛ|ⲭⲣⲱⲛ|ⲣⲟⲙⲡ|ετου|αγι|ⲁⲅⲓⲟⲛ|ⲁⲅⲓⲱⲛ|ⲁⲕⲓⲱⲛ/
        # The Coptic ordinal prefix fused to a numeral ("ⲧⲙⲉϩⲱⲡⲅ", "ϯⲙⲁϩⲭⲙⲁ").
        ORDINAL = /\A(?:ϩⲛ)?ⲛ?[ⲧϯ]?(?:ⲙⲉϩ|ⲙⲁϩ)(?=\S)/
        TOKEN = /#{THOUSANDS}?\p{L}+(?:\(\p{L}*\)\p{L}*)*/
        WINDOW = 4
        RANGE = (100..1200) # AM 100–1200 = 383–1484 CE, the colophon era

        module_function

        # The Saracens' year (the Hijra: "ἔτους Σαρακηνῶν", "ⲥⲁⲣⲁⲕⲏⲛⲱⲛ",
        # "ⲥⲁⲣⲁⲕⲓⲛⲥ") and the year of the world or of Adam ("τοῦ κόσμου",
        # "ⲭⲣ(ⲟⲛⲟⲥ) ⲁⲇⲁⲙ"), each with its numeral AFTER it.
        HIJRA = /\A(?:σαρακ|ⲥⲁⲣⲁⲕ)/
        WORLD = /\A(?:κοσμου|ⲕⲟⲥⲙⲟⲩ|ⲕⲟⲥⲙⲟⲥ|ⲁⲇⲁⲙ)\z/
        HIJRA_RANGE = (100..900)   # AH 100–900 = 718–1495 CE
        WORLD_RANGE = (5800..7000) # the Alexandrian count, 307–1508 CE
        # An emptied lacuna ("[   ]", "[ ̣ ̣]" once the dots fold away)
        # between the formula and a numeral: the numeral is not the era's.
        LACUNA = /\[[^\p{L}\]]*\]/

        # The signed-year envelope of the colophon's date, or nil. The
        # martyrs' years bound it (several stated: min..max); a colophon
        # stating none is bounded by its Hijra and world years instead. A
        # Hijra or world year beside a martyrs' year converts into the raw
        # and never moves the bounds — the eras disagree in places (an
        # upstream slip or a lost letter), and the copy date is the
        # martyrs' year the Coptic colophons are written in. An indiction
        # is the year's place in a fifteen-year cycle, not a year: it
        # converts to nothing and stays in the text.
        def envelope(text)
          martyrs = years(text).map { |year, snippet| [Nabu::CalendarEras.diocletian(year), "AM #{year}: #{snippet}"] }
          others = hijri_years(text).map do |year, snippet|
            converted("AH", year, Nabu::CalendarEras.hijri(year), snippet)
          end
          others += world_years(text).map do |year, snippet|
            converted("AW", year, Nabu::CalendarEras.alexandrian_world(year), snippet)
          end
          bounding = martyrs.empty? ? others : martyrs
          return nil if bounding.empty?

          years = bounding.flat_map(&:first)
          { "not_before" => years.min, "not_after" => years.max,
            "raw" => (martyrs + others).map(&:last).uniq.join(" · ") }
        end

        def converted(label, year, bounds, snippet)
          [bounds, "#{label} #{year} (#{bounds.uniq.join('–')}): #{snippet}"]
        end

        # [[Hijri year, snippet], …]: the numeral within three words after
        # the Saracens' word, no emptied lacuna between.
        def hijri_years(text) = era_after(text, HIJRA, HIJRA_RANGE)

        # [[world year, snippet], …]: a thousands numeral within two words
        # after the world word (a prayer's "this world" carries none).
        def world_years(text) = era_after(text, WORLD, WORLD_RANGE, window: 2)

        def era_after(text, formula, range, window: 3)
          folded = fold(text)
          spans = folded.to_enum(:scan, TOKEN).map { [Regexp.last_match[0], Regexp.last_match.begin(0)] }
          found = []
          spans.each_with_index do |(token, start), index|
            next unless formula.match?(token)

            spans[(index + 1), window].to_a.each do |word, at|
              break if folded[start...at].match?(LACUNA)

              value = numeral(word)
              next unless value && range.cover?(value)

              found << [value, spans[[index - 2, 0].max..(index + 2)].map(&:first).join(" ")]
              break
            end
          end
          found.uniq(&:first)
        end

        # [[era year, snippet], …] in text order, one per era formula read.
        def years(text)
          tokens = fold(text).scan(TOKEN)
          found = []
          tokens.each_with_index do |token, index|
            next unless era?(tokens, token, index)

            year = numeral_near(tokens, index)
            found << [year, tokens[[index - 3, 0].max..(index + 2)].join(" ")] if year
          end
          found.uniq(&:first)
        end

        def era?(tokens, token, index)
          return true if DIOCLETIAN.match?(token)
          # The editors' expansions split the word ("ⲙ(ⲁ)ⲣ(ⲧⲩⲣⲱⲛ)"): read it whole.
          return false unless MARTYRS.match?(token.delete("()"))

          token.include?("(") || tokens[[index - 6, 0].max...index].any? { |word| TIME_WORD.match?(word) }
        end

        def numeral_near(tokens, index)
          after = tokens[(index + 1), WINDOW] || []
          before = tokens[[index - WINDOW, 0].max...index].reverse
          (after + [nil] + before).each do |word|
            next if word.nil?

            value = numeral(word)
            return value if value && RANGE.cover?(value)
          end
          nil
        end

        # An alphabetic numeral — hundreds, tens, units, each at most once,
        # descending; a leading ͵ multiplies the first letter by 1,000.
        def numeral(word)
          word = word.sub(ORDINAL, "")
          total = 0
          if word.start_with?(THOUSANDS)
            first = VALUES[word[1]] or return nil
            return nil if first >= 10

            total = first * 1000
            word = word[2..]
          end
          places = []
          word.each_char do |char|
            value = VALUES[char] or return nil
            place = Math.log10(value).floor
            return nil if places.include?(place) || (places.last && place > places.last)

            places << place
            total += value
          end
          places.empty? && total.zero? ? nil : total
        end

        # Marks stripped (overlines, supralinear strokes, dots), lowercased.
        def fold(text)
          text.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
        end
      end
    end
  end
end
