# frozen_string_literal: true

require "nokogiri"

require_relative "../normalize"

module Nabu
  module Adapters
    # The Bokselskap TEI parser family — the TEI P5 of bokselskap.no and its
    # partners (Det norske språk- og litteraturselskap, the National Library,
    # Henrik Ibsens skrifter, Ludvig Holbergs skrifter, Bergen Public
    # Library, OsloMet): the files the site's own XHTML is generated from.
    # Most files carry no TEI namespace (a bare <TEI>); six declare it — the
    # family reads both alike (namespaces removed). No file reaches 5 MB
    # (the largest, Elskede Amalie, is 4.6 MB), so the family reads DOM.
    #
    # The family reads ONE edition across one or more files (a multi-volume
    # letter edition is several files, read in name order), and leaves
    # documents and URNs to the adapter: Edition#read! walks one file,
    # Edition#passages is the reading text, .header the teiHeader's fields.
    #
    # == Divisions and passages (the XHTML adapter's numbering, kept)
    #
    # A top-level DIVISION is each element child of the text's <front>
    # (the title page excepted — it is furniture), <body> and <back>, in
    # document order: every <div> is one, and every run of loose blocks
    # between divs (a <prologue>, a castList outside a div) is one; a loose
    # <set> right after a division joins it (the site's rendering puts the
    # setting under the cast list). Page breaks, line breaks and anchors at
    # that level are no blocks. A <group> recurses into its texts. Each
    # file of an edition continues the count. A division is numbered
    # whether its text is kept or not, so the editorial rule never
    # renumbers the text — the same rule the page route's XHTML walk
    # applied (the TEI's front/body/back divs are the XHTML's div.chapter /
    # div.part / div.uchapter), so a passage keeps its <division>.<k>.
    #
    # A passage is one leaf block (a block holding no block): a paragraph
    # <p>, a verse line <l>, a heading <head>, a stage direction <stage>, a
    # cast-list item <castItem>, a list item <item>, a table row <row>
    # (cells joined " | "), a dateline, salute, signature, address line,
    # trailer, byline, label; whatever such a leaf holds is inline (a stage
    # direction inside a speech's paragraph stays in it, as the page shows
    # it). The section asterisk (<figure rend="asterisk"/>) is a passage
    # "*", as the page prints it; a block holding any other figure is an
    # illustration with its caption — counted, never read. The edition's
    # contents lists (list type="contents…") mint nothing. Containers (div,
    # lg, sp, castList, castGroup, list, table, opener, closer, postscript,
    # epigraph, a quote or cit holding blocks, set, prologue,
    # front/body/back, group/text) recurse, and a loose inline run inside a
    # container is its own passage. In a
    # speech the <speaker> mints nothing: it rides the speech's passages as
    # "speaker". Types: head / verse / stage / cast / item / row; plain
    # paragraphs and the letter blocks carry none.
    #
    # Inside a passage the text is the reading text: <choice> reads its
    # expansion (expan), else its correction (corr) or regularization
    # (reg) — the abbreviation, the error and the original spelling are
    # its witnesses, not the text; struck text (<del>), forme work (<fw>),
    # gaps, figures, the apparatus's rejected readings (<rdg>) and every
    # <note> are out; additions, expansions (<ex>), unclear letters and
    # every inline phrase (hi, emph, name, title, ref, foreign, date …)
    # are in; <lb/> reads as a space; whitespace collapses; nothing else
    # is touched. <pb n="…"/> moves the running printed page: a passage
    # carries "page" when a page is known (the page break that opens it,
    # else the running one).
    #
    # == The editors' matter
    #
    # Every <note> is out (commentary, the critical apparatus, the editors'
    # and the authors' footnotes alike — the page route's endnotes, never
    # read either). Whole top-level divisions are the editors' own matter
    # when (a) their div names it — @type or @subtype in EDITORIAL_TYPES
    # (bibliographies, commentaries, registers, the numbered introductions
    # of the National Library's source editions …) — or (b) the edition's
    # text carries a commentary or variant apparatus (a <note
    # type="commentary"|"criticalApp">) and the division carries none,
    # unless its div names it a work division (WORK_TYPES: a letter, a
    # poem, an act, a saga …). Such a division mints nothing; its heading
    # is listed (#editorial). An edition WITHOUT that apparatus keeps every
    # division but the typed ones.
    #
    # == Languages
    #
    # A division's xml:lang (Qvigstad's Sámi tales beside their Norwegian
    # translation; Dardel's French travel journal; the Nidaros books'
    # English introductions beside their Latin text) gives its passages
    # that language when LANGUAGES maps it; a Norwegian tag ("nob", "nor")
    # and every unmapped one leave the edition's own code. The <text>
    # element's own xml:lang is not read: the law editions tag their whole
    # text "non" (Old Norse) though their headings and the editors' matter
    # inside the parts are modern Norwegian — the edition's code (nor,
    # staged by the edition's date) is the honest coarse claim. An inline
    # <foreign> stays inside its host.
    class BokselskapTeiParser
      # Block elements: a block with no block child is a passage.
      BLOCKS = %w[div p l lg head stage sp castList castGroup castItem list item table row
                  dateline salute signed addrLine address opener closer postscript epigraph
                  trailer byline label set prologue epilogue argument docAuthor docTitle docDate
                  titlePart docImprint ab figure floatingText group text front body back].to_set.freeze
      # Elements that are a block only when they hold one (a quotation of
      # verse is a container; a quoted phrase inside a paragraph is text).
      MAYBE_BLOCKS = %w[quote cit q].to_set.freeze
      # Always leaves: whatever they hold is inline (a stage direction
      # inside a speech's paragraph stays in it, as the page shows it).
      LEAVES = %w[p l head stage castItem item row dateline salute signed addrLine trailer byline label
                  docAuthor docDate titlePart ab].to_set.freeze
      # Out of the reading text, subtree and all.
      DROPPED = %w[note del fw gap figure rdg speaker pb milestone anchor ptr graphic figDesc
                   abbr sic orig].to_set.freeze
      # Top-level elements that are no division (a page break between
      # chapters, a stray line break or anchor).
      NON_BLOCKS = %w[pb lb milestone anchor fw].to_set.freeze
      # The passage types (plain paragraphs and the letter blocks carry none).
      TYPES = { "head" => "head", "l" => "verse", "stage" => "stage", "castItem" => "cast", "item" => "item",
                "row" => "row" }.freeze
      # Division @type/@subtype values that are always the editors' matter.
      # INTRO is the National Library's law editions' introduction part
      # (Magnus Lagabøte's laws, the 2026-12-22 archive); the lower-case
      # "intro" of many other editions is NOT typed editorial — there the
      # apparatus rule decides.
      EDITORIAL_TYPES = %w[litlist commentary criticalApp register reg abbreviations variants
                           guidelines1 guidelines2 terms editor-intro NSL-preface contents INTRO].to_set.freeze
      EDITORIAL_TYPE = /\Aintro\d\z/
      # Division @type/@subtype values that are always the work's own text.
      WORK_TYPES = %w[letter letterpart lettepart postscript envelope attachment attachments poem
                      partOfPoem partOfOPoem act scene song source saga article fairytale shortStory
                      novel collectionPart castlist castList dedication author-preface epilogue
                      prologue essay translation music dikt].to_set.freeze
      # xml:lang tags of a division → the library's codes (ISO 639-1 where
      # the registry anchors one, as the Ibsen edition's adapter maps them).
      # eng/en: the Nidaros books' English preface and introduction, an
      # English poem in Obstfelder's manuscript; lat: those books' printed
      # text (the 2026-12-22 archive — no file of the first carries them).
      LANGUAGES = { "sme" => "sme", "fra" => "fr", "fre" => "fr", "eng" => "en", "en" => "en",
                    "lat" => "lat" }.freeze

      class << self
        # Parse +xml+ strictly (a malformed file is a Nabu::ParseError),
        # namespaces removed: most files carry none, six carry TEI's.
        def load(xml, label:)
          doc = Nokogiri::XML(xml) { |config| config.strict.nonet }
          doc.remove_namespaces!
          doc
        rescue Nokogiri::XML::SyntaxError => e
          raise Nabu::ParseError, "#{label}: malformed XML (#{e.message.strip})"
        end

        # The teiHeader's fields: the edition statement (titleStmt/title),
        # the source edition followed (sourceDesc/bibl: title, author,
        # editor, publisher, place, date, note) and the title page (author,
        # main and sub title, docDate), the text's own @type.
        def header(doc)
          bibl = doc.at_xpath("/TEI/teiHeader/fileDesc/sourceDesc/bibl")
          page = doc.at_xpath("/TEI/text//titlePage[1]")
          field = ->(node, path) { node&.at_xpath(path)&.then { |n| text_of(n) }.then { |t| t.to_s.empty? ? nil : t } }
          {
            "statement" => field.call(doc, "/TEI/teiHeader/fileDesc/titleStmt/title"),
            "source_title" => field.call(bibl, "./title"),
            "source_author" => field.call(bibl, "./author"),
            "source_editor" => field.call(bibl, "./editor"),
            "source_publisher" => field.call(bibl, "./publisher"),
            "source_place" => field.call(bibl, "./pubPlace"),
            "source_date" => field.call(bibl, "./date"),
            "source_note" => field.call(bibl, "./note"),
            "author" => field.call(page, ".//docAuthor"),
            "title" => field.call(page, ".//titlePart[@type='main']") || field.call(page, ".//titlePart"),
            "subtitle" => field.call(page, ".//titlePart[@type='sub']"),
            "date" => field.call(page, ".//docDate"),
            "text_type" => doc.at_xpath("/TEI/text")&.[]("type")
          }.compact
        end

        # Every typed year a letter's dateline gives (date@when /
        # @when-iso), the letters' own dates of writing.
        def dateline_years(doc)
          doc.xpath("/TEI/text//dateline//date[@when or @when-iso]").filter_map do |date|
            (date["when"] || date["when-iso"]).to_s[/\A(\d{4})/, 1]&.to_i
          end
        end

        # A node's text, <lb/> a space, notes out, whitespace collapsed.
        def text_of(node)
          parts = node.xpath(".//text()[not(ancestor::note)] | .//lb").map { |n| n.text? ? n.text : " " }
          Normalize.nfc(parts.join.gsub(/[[:space:]]+/, " ").strip)
        end
      end

      # One edition read into passages, file after file.
      class Edition
        attr_reader :passages, :editorial, :illustrations, :headers

        def initialize
          @passages = []
          @editorial = []
          @illustrations = 0
          @headers = []
          @apparatus = false
          @division = 0
          @k = 0
          @page = nil
        end

        # Does the edition's text carry a commentary/variant apparatus?
        def apparatus? = @apparatus

        def read!(doc)
          @headers << BokselskapTeiParser.header(doc)
          @apparatus ||= apparatus_in?(doc.root)
          doc.xpath("/TEI/text").each { |text| read_text!(text) }
        end

        private

        def read_text!(text)
          text.element_children.each do |part|
            case part.name
            when "front", "body", "back" then read_part!(part)
            when "group" then part.xpath("./text").each { |inner| read_text!(inner) }
            end
          end
        end

        def read_part!(part)
          loose = false
          part.element_children.each do |node|
            name = node.name
            next if name == "titlePage"

            if NON_BLOCKS.include?(name)
              @page = page_of(node) || @page if name == "pb"
              next
            end
            if name == "div"
              loose = false
              division!(node)
            elsif name == "set" && @last_was_division
              walk(node, heading: @heading, speaker: nil, language: @language)
              next
            else
              unless loose
                @division += 1
                @k = 0
                @heading = nil
                @language = nil
                loose = true
              end
              walk(node, heading: nil, speaker: nil, language: nil)
            end
            @last_was_division = name == "div"
          end
        end

        def division!(node)
          @division += 1
          @k = 0
          @heading = heading_of(node)
          @language = LANGUAGES[node["lang"].to_s]
          if editorial?(node)
            @editorial << (@heading || "division #{@division}") if substantive?(node)
            return
          end

          walk(node, heading: @heading, speaker: nil, language: @language)
        end

        def editorial?(node)
          types = [node["type"], node["subtype"]].compact
          return true if types.any? { |t| EDITORIAL_TYPES.include?(t) || t.match?(EDITORIAL_TYPE) }
          return false unless @apparatus
          return false if types.any? { |t| WORK_TYPES.include?(t) }

          !apparatus_in?(node)
        end

        def apparatus_in?(node)
          node.xpath(".//note[@type='commentary' or @type='criticalApp']").any?
        end

        # Text outside notes, figures and contents lists (an illustration-
        # or contents-only division is no editorial matter).
        def substantive?(node)
          node.xpath(".//text()[not(ancestor::note) and not(ancestor::figure) and " \
                     "not(ancestor::list[starts-with(@type, 'contents')])]").any? { |t| !t.text.strip.empty? }
        end

        def heading_of(node)
          head = node.at_xpath("./head")
          return nil unless head

          text = BokselskapTeiParser.text_of(head)
          text.empty? ? nil : text
        end

        def block?(node)
          return false unless node.element?
          return true if BLOCKS.include?(node.name)
          return false unless MAYBE_BLOCKS.include?(node.name)

          node.element_children.any? { |child| block?(child) }
        end

        def container?(node)
          return false if LEAVES.include?(node.name)

          node.element_children.any? { |child| walked?(child) }
        end

        # A block the walk descends into: every block but the dropped ones,
        # and a figure (an illustration, or the asterisk that breaks a
        # chapter into sections).
        def walked?(child) = block?(child) && (!DROPPED.include?(child.name) || child.name == "figure")

        # Walk a block: a leaf mints one passage; a container mints its
        # loose inline runs and recurses.
        def walk(node, heading:, speaker:, language:)
          return figure!(node, heading: heading, language: language) if node.name == "figure"
          return if contents?(node)

          language = LANGUAGES[node["lang"].to_s] || language if node.name == "div"
          if node.name == "sp"
            speaker = node.xpath("./speaker").map { |s| BokselskapTeiParser.text_of(s) }.join(" ").strip
            speaker = nil if speaker.empty?
          end
          return leaf!(node, heading: heading, speaker: speaker, language: language) unless container?(node)

          run = []
          node.children.each do |child|
            if walked?(child)
              inline_run!(run, heading: heading, speaker: speaker, language: language)
              run = []
              walk(child, heading: heading, speaker: speaker, language: language)
            else
              run << child
            end
          end
          inline_run!(run, heading: heading, speaker: speaker, language: language)
        end

        # The edition's table of contents (list type="contents_main" …, or
        # an untyped list straight inside the contents division, div
        # xml:id="contents" — the church-law edition's, and Harriet Backer's
        # letters', whose 65 contents entries were read as text before) —
        # book furniture, as on the page.
        def contents?(node)
          return false unless node.name == "list"

          node["type"].to_s.start_with?("contents") || (node.parent.name == "div" && node.parent["id"] == "contents")
        end

        # The section asterisk is a passage "*" (the page prints it so);
        # every other figure is an illustration, counted, never read.
        def figure!(node, heading:, language:)
          if node["rend"] == "asterisk"
            @page_before = @page
            emit!("*", page: @page, heading: heading, speaker: nil, type: nil, language: language)
          else
            @illustrations += 1
          end
        end

        def leaf!(node, heading:, speaker:, language:)
          # A block holding a picture is an illustration with its caption
          # (the page route's rule).
          if node.at_xpath(".//figure[not(@rend='asterisk')]")
            @illustrations += 1
            return
          end

          text, opening = node.name == "row" ? row_text(node) : inline_text([node])
          emit!(text, page: opening || @page_before, heading: heading, speaker: speaker,
                      type: type_of(node), language: language)
        end

        def inline_run!(nodes, heading:, speaker:, language:)
          return if nodes.empty?

          text, opening = inline_text(nodes)
          emit!(text, page: opening || @page_before, heading: heading, speaker: speaker, type: nil,
                      language: language)
        end

        def emit!(text, page:, heading:, speaker:, type:, language:)
          return if text.empty?

          @k += 1
          @passages << {
            division: @division, k: @k, text: text, language: language,
            annotations: { "division" => heading, "page" => page, "speaker" => speaker, "type" => type }.compact
          }
        end

        def type_of(node) = TYPES[node.name]

        def row_text(node)
          @page_before = @page
          cells = node.xpath("./cell").map { |cell| inline_text([cell]).first }.reject(&:empty?)
          [cells.join(" | "), nil]
        end

        # The text of inline +nodes+ → [text, page] where page is the page
        # break that opens the passage (before any text), if one does; a
        # page break further in moves the running page for what follows.
        def inline_text(nodes)
          @page_before = @page
          buffer = +""
          opening = nil
          collect = lambda do |node|
            if node.text? || node.cdata?
              buffer << node.text
            elsif node.element?
              case node.name
              when "pb"
                page = page_of(node)
                opening = page if page && buffer.strip.empty?
                @page = page if page
              when "lb" then buffer << " "
              when "choice" then choice_reading(node)&.then { |branch| collect.call(branch) }
              else
                node.children.each { |child| collect.call(child) } unless DROPPED.include?(node.name)
              end
            end
          end
          nodes.each { |node| collect.call(node) }
          [buffer.gsub(/[[:space:]]+/, " ").strip, opening]
        end

        def choice_reading(choice)
          %w[expan corr reg].each do |name|
            branch = choice.at_xpath("./#{name}")
            return branch if branch
          end
          choice.element_children.find { |child| !DROPPED.include?(child.name) }
        end

        def page_of(node)
          page = node["n"].to_s.gsub(/[\[\][:space:]]/, "")
          page.empty? ? nil : page
        end
      end
    end
  end
end
