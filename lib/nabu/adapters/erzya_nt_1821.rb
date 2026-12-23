# frozen_string_literal: true

require "nokogiri"
require_relative "../fetch/git_fetch"
require_relative "macula_greek"
require_relative "source_read"

module Nabu
  module Adapters
    # The Erzya New Testament of 1821–1827 — the first connected text of
    # the Mordvin languages: the Gospels printed by the Russian Bible
    # Society in St Petersburg in 1821, Acts, the Epistles and Revelation
    # in 1827, keyed by Rimma Averyanova (2001) and edited as XML by Jack
    # Rueter and Olga Erina (github.com/rueter/emerald,
    # emerald/myv_new-testament_1821-1827/; Zenodo concept DOI
    # 10.5281/zenodo.2629443, "Erzya New Testament 1821–1827").
    #
    # == Licence (read first-hand 2026-12-23)
    #
    # The repository has no LICENSE; the directory README asks only for
    # the citation ("If you use this data set in an academic publication,
    # we would be ever so grateful if you cited it as follows: Olga Erina &
    # Jack Rueter & Rimma Averyanova. (2019, April 5). Erzya New Testament
    # 1821--1827 (Version v0.5)"). The Zenodo record's licence field reads
    # other-open (the scout's reading, 2026-12-21; Zenodo refused this
    # lane's read with a traffic challenge, not worked around). The 1821
    # and 1827 prints are public domain by age → attribution, crediting
    # the keyers and editors and citing the DOI.
    #
    # == Delivery grains (the cone)
    #
    # - myv-NT-1821_XML02.xml — the whole New Testament, well-formed:
    #   27 <book> (datefrom/dateto 1821 or 1827), <chapter id="b.MAT.1">,
    #   <sentence id="b.MAT.1.1"> per verse, lectionary marks
    #   ("((Ушод: 2.))") in <p>. TAKEN: one document per book on the
    #   sblgnt book stems (urn:nabu:erzya-nt-1821:matt), one passage per
    #   sentence; the title page before the first book is its own
    #   document (…:front).
    # - myv-Bible_Books-vrtxml_1821-1827/myv-41_MAT-1821_vrt.xml —
    #   Matthew as VRT (word, lemma, pos, msd per token). Read as the
    #   token layer of Matthew's passages, joined by sentence id where
    #   the VRT sentence's text is the XML sentence's.
    # - myv-NT-1821_XML01.xml — SKIPPED BY RULE: an earlier rendering of
    #   the same text without sentence ids, not well-formed (14 parse
    #   errors).
    # - Bible-New-Testament_myv_1821.html, ErzianNewTest1821.html —
    #   SKIPPED BY RULE: HTML presentations of the same text.
    # - README.md — prose, skipped by rule.
    #
    # Reconciliation: upstream advertises no count. XML02 holds 27 books,
    # 260 chapters and 7,178 sentences: 7,172 with an id and 6 without
    # (the title page's 5 and one chapter heading printed as a sentence,
    # "Пря 12.", which mints nothing) → 28 documents, 7,177 passages.
    # Upstream's ids are not all clean: 8 are used twice and 9 end in "?"
    # (the editors' doubt) — the urn drops the "?", a repeated C.V takes a
    # "-2" suffix (17 passages), and sentence_id keeps the id as given.
    # Matthew's VRT gives tokens to 1,005 of its 1,102 passages (the rest
    # differ from the VRT in text or id).
    #
    # The title page names the place of printing (St Petersburg, the
    # Russian Bible Society); it is an imprint, never a place claim.
    class ErzyaNt1821 < Nabu::Adapter
      REPO_URL = "https://github.com/rueter/emerald"
      DIR = "emerald/myv_new-testament_1821-1827"
      SPARSE_PATHS = [DIR].freeze
      TEXT = "myv-NT-1821_XML02.xml"
      VRT_DIR = "myv-Bible_Books-vrtxml_1821-1827"
      LANGUAGE = "myv"
      BOOKS = MaculaGreek::BOOKS
      SKIPPED = {
        "myv-NT-1821_XML01.xml" => "an earlier rendering without sentence ids, not well-formed",
        "Bible-New-Testament_myv_1821.html" => "an HTML presentation of the same text",
        "ErzianNewTest1821.html" => "an HTML presentation of the same text",
        "README.md" => "the directory's prose"
      }.freeze
      SENTENCE_ID = /\Ab\.([0-9A-Z]{3})\.(\d+)\.(\d+)(\??)\z/
      HEADING = /\AПря\s+\d+\.?\z/

      MANIFEST = Nabu::SourceManifest.new(
        id: "erzya-nt-1821",
        name: "Erzya New Testament 1821–1827 (EMERALD)",
        license: "Public domain by age (printed 1821 and 1827); the electronic text asks for its " \
                 "citation: \"Olga Erina & Jack Rueter & Rimma Averyanova. (2019, April 5). Erzya New " \
                 "Testament 1821--1827 (Version v0.5)\", doi:10.5281/zenodo.2629443 (licence field " \
                 "other-open). Keyed by Rimma Averyanova (2001); XML and analysis by Jack Rueter",
        license_class: "attribution",
        upstream_url: REPO_URL,
        parser_family: "emerald-nt-xml"
      )

      def self.manifest
        MANIFEST
      end

      def discover(workdir, &block)
        return enum_for(:discover, workdir) unless block

        path = File.join(workdir, DIR, TEXT)
        return unless File.file?(path)

        xml = SourceRead.utf8_file(path, label: "erzya-nt-1821")
        meta = { "file" => TEXT }
        yield ref("front", path, meta.merge("book" => "front")) if xml[0,
                                                                       xml.index("<book ") || 0].include?("<sentence")
        xml.scan(/<book\b[^>]*\bid="b\.([0-9A-Z]{3})"/) do |(code)|
          stem, = BOOKS.fetch(code) { raise ParseError, "#{path}: unknown book code #{code}" }
          yield ref(stem, path, meta.merge("book" => code))
        end
      end

      def discovery_skips(workdir)
        dir = File.join(workdir, DIR)
        names = Dir.exist?(dir) ? Dir.children(dir).select { |name| File.file?(File.join(dir, name)) } : []
        notes = []
        unrecognized = 0
        names.sort.each do |name|
          next if name == TEXT

          if (why = SKIPPED[name])
            notes << "#{DIR}/#{name}: skipped by rule (#{why})"
          else
            unrecognized += 1
            notes << "#{DIR}/#{name}: unrecognized"
          end
        end
        DiscoverySkips.new(skipped_by_rule: notes.size - unrecognized, unrecognized: unrecognized, notes: notes)
      end

      def parse(document_ref)
        doc = Nokogiri::XML(SourceRead.utf8_file(document_ref.path, label: "erzya-nt-1821")) { |config| config.strict.nonet }
        doc.remove_namespaces!
        code = document_ref.metadata.fetch("book")
        code == "front" ? parse_front(document_ref, doc) : parse_book(document_ref, doc, code)
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{document_ref.path}: #{e.message}"
      end

      def fetch(workdir, progress: nil, force: false)
        git_fetch!(repo_url: repo_url, workdir: workdir, progress: progress, force: force,
                   sparse: SPARSE_PATHS)
      end

      private

      def ref(stem, path, meta)
        Nabu::DocumentRef.new(source_id: manifest.id, id: "urn:nabu:#{manifest.id}:#{stem}",
                              path: File.expand_path(path), metadata: meta)
      end

      # The title page: the sentences before the first book.
      def parse_front(ref, doc)
        sentences = doc.xpath("//sentence[not(ancestor::book)]")
        document = Nabu::Document.new(
          urn: ref.id, language: LANGUAGE, canonical_path: ref.path,
          title: "Erzya New Testament 1821 — title page",
          metadata: { "file" => TEXT, "book" => "front", "datefrom" => "18210101", "dateto" => "18211231" }
        )
        sentences.each do |sentence|
          text = clean(sentence.text)
          next if text.empty?

          document << passage(document, "#{ref.id}:#{document.size + 1}", text, {})
        end
        document
      end

      def parse_book(ref, doc, code)
        book = doc.at_xpath("//book[@id='b.#{code}']") or raise ParseError, "#{ref.path}: no book #{code}"
        _, english = BOOKS.fetch(code)
        document = Nabu::Document.new(
          urn: ref.id, language: LANGUAGE, canonical_path: ref.path, title: "#{english} (Erzya, #{year(book)})",
          metadata: { "file" => TEXT, "book" => code, "datefrom" => book["datefrom"], "dateto" => book["dateto"],
                      "edition" => book["lang"] }.compact
        )
        tokens = code == "MAT" ? vrt_tokens(ref.path) : {}
        seen = Hash.new(0)
        book.xpath(".//sentence").each do |sentence|
          add_sentence(document, ref.id, sentence, tokens, seen)
        end
        raise ParseError, "#{ref.id}: the book holds no sentence" if document.empty?

        document
      end

      def add_sentence(document, urn, sentence, tokens, seen)
        text = clean(sentence.text)
        id = sentence["id"].to_s
        match = SENTENCE_ID.match(id)
        return if text.empty? || (match.nil? && HEADING.match?(text))

        cite = match ? "#{match[2]}.#{match[3]}" : "x#{document.size + 1}"
        seen[cite] += 1
        cite = "#{cite}-#{seen[cite]}" if seen[cite] > 1
        annotations = { "sentence_id" => (id unless id.empty?) }.compact
        layer = tokens[id]
        annotations["tokens"] = layer[:tokens] if layer && layer[:text] == text
        document << passage(document, "#{urn}:#{cite}", text, annotations)
      end

      def passage(document, urn, text, annotations)
        Nabu::Passage.new(urn: urn, language: LANGUAGE, text: Nabu::Normalize.nfc(text),
                          sequence: document.size + 1, annotations: annotations)
      end

      def year(book) = book["datefrom"].to_s[0, 4]

      def clean(text) = text.to_s.gsub(/\s+/, " ").strip

      # Matthew's VRT: sentence id → {text:, tokens: [{form, lemma, pos,
      # msd}]}, "_" values dropped; an id used twice keeps its first.
      def vrt_tokens(text_path)
        path = File.join(File.dirname(text_path), VRT_DIR, "myv-41_MAT-1821_vrt.xml")
        return {} unless File.file?(path)

        doc = Nokogiri::XML(SourceRead.utf8_file(path, label: "erzya-nt-1821 vrt"), &:nonet)
        doc.xpath("//sentence").each_with_object({}) do |sentence, map|
          map[sentence["id"]] ||= { text: clean(sentence["text"]), tokens: vrt_rows(sentence.text) }
        end
      end

      def vrt_rows(body)
        body.each_line.filter_map do |line|
          cells = line.chomp.split("\t")
          next if cells.size < 5

          { "form" => cells[1], "lemma" => cells[2], "pos" => cells[3], "msd" => cells[4] }
            .reject { |_, value| value.nil? || value == "_" }
            .transform_values { |value| Nabu::Normalize.nfc(value) }
        end
      end

      # Seam for tests (the house local-git pattern).
      def repo_url
        REPO_URL
      end
    end
  end
end
