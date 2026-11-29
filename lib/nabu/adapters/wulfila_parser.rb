# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # The Project Wulfila data release reader (parser family "wulfila"):
    # the TEI P5 edition of the Gothic Bible (edition.xml) joined token by
    # token with the project's ad hoc annotation files — tokens.xml (one
    # <token> per TEI <w>, same T-id, carrying its lemma refs and tag
    # refs), lemmas.xml (the lemma records) and grammar.xml (the part-of-
    # speech classes and the morphological tags). The adapter (Wulfila)
    # owns identity, grains and axes; this class owns the bytes.
    #
    # == The edition's shape (census of the 2026-09-03 release)
    #
    # <body> → 21 <div type="book" n="1…21"> → <div type="chapter|leaf|
    # deed|month" n> → <ab type="verse|sentence|signature|day" n> → ONE
    # <app> → one or two <rdg xml:id="S…" wit="#CA">: Streitberg's
    # parallel-segmentation transcription of every witness in extenso.
    # Nine books open with an <opener> (the incipit) and close with a
    # <closer> (the explicit), each one <app> of the same shape. A reading
    # holds <w xml:id="T…"> tokens, <pc> punctuation, the <pb> page
    # milestone, <lacunaEnd/>/<lacunaStart/> where the manuscript resumes /
    # breaks off, <gap reason="illegible"/>, and the transparent wrappers
    # <seg type="diff"> (the variation markers between parallel readings),
    # <num>, <quote>, <q>, <add> and <del>; inside a <w>: <unclear>, <add>,
    # <del> and a word-internal <pb break="no"/>.
    #
    # == Text: upstream's own plain-text rendering
    #
    # The project derives a plain text from this TEI with its own style
    # sheet (gothic/text/derived/gotica.txt, one line per reading) and
    # documents the signs: < > Streitberg's additions, [ ] his deletions,
    # ( ) letters not identifiable with complete certainty (his italics),
    # ". . . ." where a lacuna ends or begins, « » quotations, ‘ ’ the <q>
    # words; punctuation attaches to the word before it. A passage's text
    # is exactly that rendering of its reading (verified line for line
    # against gotica.txt over the whole release — the adapter's class
    # notes carry the census), so the edition's editorial signs stay
    # visible and quotable, never silently resolved.
    class WulfilaParser
      # An <ab> reading, ready for the adapter to mint: the reading's
      # S-id, its witness siglum, the citation parts (chapter/division n,
      # verse n, or :incipit/:explicit), the rendered text and the token
      # annotations.
      Reading = Data.define(:id, :witness, :division, :verse, :text, :pages, :lacuna, :tokens)
      Book = Data.define(:number, :id, :head, :readings)

      # pc characters that attach to the preceding word (gotica.txt).
      CLOSING = %w[, ; : . ! ?].freeze
      # A lacuna's end or start and an illegible <gap> alike (gotica.txt).
      LACUNA = ". . . ."
      # Element wrappers that only group tokens (their content renders as is).
      TRANSPARENT = %w[seg].freeze
      # Container signs, outside or inside a word: [open, close].
      SIGNS = { "add" => ["<", ">"], "del" => ["[", "]"], "unclear" => ["(", ")"],
                "quote" => ["«", "»"], "q" => ["‘", "’"] }.freeze

      class Error < Nabu::Error; end

      # +edition+: the edition.xml text (UTF-8). Tokens/lemmas/grammar
      # are joined by the caller through #annotate (a Proc T-id → hash).
      def initialize(edition)
        @doc = Nokogiri::XML(edition) { |config| config.strict.nonet }
        @doc.remove_namespaces!
      rescue Nokogiri::XML::SyntaxError => e
        raise Error, "edition.xml is not well-formed XML: #{e.message}"
      end

      # [[n, xml:id, head]] for every book in document order.
      def book_index
        books.map { |book| [book["n"], book["id"], head_of(book)] }
      end

      # The parsed book +number+ (its n attribute) or nil when absent.
      # +annotate+ maps a T-id to that token's annotation hash (or nil).
      def book(number, annotate: ->(_id) {})
        node = books.find { |book| book["n"] == number.to_s }
        return nil unless node

        Book.new(number: node["n"], id: node["id"], head: head_of(node), readings: readings(node, annotate))
      end

      private

      def books
        @books ||= @doc.xpath("//body/div[@type='book']").to_a
      end

      def head_of(book)
        book.at_xpath("head")&.text&.strip
      end

      def readings(book, annotate)
        book.element_children.flat_map do |child|
          case child.name
          when "opener" then apps(child, division: nil, verse: :incipit, annotate: annotate)
          when "closer" then apps(child, division: nil, verse: :explicit, annotate: annotate)
          when "div" then division_readings(child, annotate)
          else []
          end
        end
      end

      def division_readings(division, annotate)
        division.xpath("ab").flat_map do |ab|
          apps(ab, division: division["n"], verse: ab["n"], annotate: annotate)
        end
      end

      def apps(node, division:, verse:, annotate:)
        node.xpath("app/rdg").map do |rdg|
          pieces = []
          state = { pages: [], lacuna: [] }
          render(rdg, pieces, state)
          tokens = rdg.xpath(".//w").map do |w|
            { "id" => w["id"] }.merge(annotate.call(w["id"]) || { "form" => word_text(w) })
          end
          Reading.new(id: rdg["id"], witness: rdg["wit"].to_s.delete_prefix("#"), division: division,
                      verse: verse, text: join(pieces), pages: state[:pages], lacuna: state[:lacuna], tokens: tokens)
        end
      end

      # Walk a reading's children into pieces: [:word, s] [:pc, s]
      # [:open, s] [:close, s] [:mark, s].
      def render(node, pieces, state)
        node.children.each do |child|
          next unless child.element?

          case child.name
          when "w" then pieces << [:word, word_text(child, state)]
          when "pc" then pieces << [CLOSING.include?(child.text.strip) ? :pc : :word, child.text.strip]
          when "lacunaEnd" then lacuna(pieces, state, "end")
          when "lacunaStart" then lacuna(pieces, state, "start")
          when "gap" then pieces << [:word, LACUNA]
          when "pb" then state[:pages] << child["n"] if child["n"]
          when "num" then numeral(child, pieces, state)
          when *TRANSPARENT then render(child, pieces, state)
          when *SIGNS.keys
            open, close = SIGNS.fetch(child.name)
            pieces << [:open, open]
            render(child, pieces, state)
            pieces << [:close, close]
          else raise Error, "reading #{node['id'] || node.ancestors('rdg').first&.[]('id')}: unexpected <#{child.name}>"
          end
        end
      end

      # A Gothic letter numeral (Nehemiah's census lists): its tokens, then
      # the edition's value in parentheses — "·m· ·e· (845)".
      def numeral(node, pieces, state)
        render(node, pieces, state)
        pieces << [:word, "(#{node['value']})"] if node["value"]
      end

      def lacuna(pieces, state, side)
        state[:lacuna] << side
        pieces << [:word, LACUNA]
      end

      # A word's surface with its inner signs (<add> <del> <unclear>);
      # a word-internal <pb break="no"/> is a milestone, no text.
      def word_text(word, state = nil)
        word.children.map do |child|
          next child.text if child.text?
          next "" unless child.element?

          if child.name == "pb"
            state[:pages] << child["n"] if state && child["n"]
            next ""
          end
          open, close = SIGNS.fetch(child.name) { raise Error, "word #{word['id']}: unexpected <#{child.name}>" }
          "#{open}#{word_text(child, state)}#{close}"
        end.join.gsub(/\s+/, "")
      end

      # Space-join with the house attachments: closing punctuation and a
      # sign's close hug the left, a sign's open hugs the right.
      def join(pieces)
        out = +""
        glue = true
        pieces.each do |kind, text|
          out << " " unless glue || kind == :pc || kind == :close || out.empty?
          out << text
          glue = kind == :open
        end
        out.strip
      end
    end

    # The token layer: tokens.xml streamed (12.7 MB — Nokogiri::XML::Reader,
    # never a DOM) and resolved through lemmas.xml and grammar.xml into
    # one annotation hash per T-id, plus each segment's (S-id) own record.
    #
    # A token's <analysis> names one <lemma ref> per reading of the word,
    # each with one or more <tag ref>s:
    # - one lemma → the token carries it flat: "lemma" (the lemma record's
    #   headword), "lemma_id" (its id, the key Streitberg's dictionary
    #   entries carry as dbref), "pos" (the grammar class name), "morph"
    #   (the tag names, "|"-joined where the project leaves a form
    #   ambiguous — allaim STRONG-MASC-DAT-PLUR|STRONG-NEUT-DAT-PLUR|…);
    #   the indeclinable tag FORM ("Lemma") is no inflection and is left out.
    # - several lemmas with subtoken numbers (enclisis: qiþanuh = qiþan +
    #   uh) → "parts", one analysis per subtoken with its "form";
    # - several lemmas without (an unresolved homograph) → "analyses",
    #   every candidate; neither carries a flat lemma, never a guess.
    # A tag's derivation attribute (past-participle …) rides "derivation".
    # Tokens without an analysis (1,001: numerals, conjectural fragments)
    # carry only their form. Upstream's per-token "var" (the parallel-
    # reading class), "emendation" (Streitberg's copy-text form,
    # "lisand[a]") and "manuscript" (the manuscript's own spelling where it
    # differs) ride verbatim.
    class WulfilaAnnotations
      Segment = Data.define(:id, :book, :unit, :n, :witness, :type, :var)

      FORM_TAG = "FORM"

      attr_reader :segments

      def initialize(tokens_path:, lemmas_path:, grammar_path:)
        @pos_names, @tag_names = grammar(grammar_path)
        @lemmas = lemmas(lemmas_path)
        @tokens = {}
        @segments = {}
        read_tokens(tokens_path)
      end

      # T-id → annotation hash (nil when tokens.xml lacks the id).
      def token(id)
        @tokens[id]
      end

      def size = @tokens.size

      private

      def xml(path)
        Nokogiri::XML(File.read(path, encoding: "UTF-8")) { |config| config.strict.nonet }
      rescue Nokogiri::XML::SyntaxError => e
        raise WulfilaParser::Error, "#{File.basename(path)} is not well-formed XML: #{e.message}"
      end

      def grammar(path)
        doc = xml(path)
        pos = doc.xpath("/grammar/classes/pos").to_h { |node| [node["id"], node.at_xpath("name")&.text&.strip] }
        tags = doc.xpath("/grammar/tags/tag").to_h { |node| [node["id"], node.at_xpath("name")&.text&.strip] }
        [pos, tags]
      end

      def lemmas(path)
        xml(path).xpath("/lemmas/lemma").to_h do |node|
          [node["id"], { form: Normalize.nfc(node.at_xpath("form").text.strip),
                         pos: @pos_names[node.at_xpath("pos")&.text&.strip] }]
        end
      end

      # Stream tokens.xml: <book> → <segment> → <token>; each token
      # element is expanded into a small DOM of its own (a few hundred
      # bytes), so the 67k-token file never sits in memory as one tree.
      def read_tokens(path)
        book = nil
        segment = nil
        File.open(path, encoding: "UTF-8") do |io|
          Nokogiri::XML::Reader(io).each do |node|
            next unless node.node_type == Nokogiri::XML::Reader::TYPE_ELEMENT

            case node.name
            when "book" then book = node.attribute("id")
            when "segment" then segment = segment!(node, book)
            when "token" then token!(fragment(node), segment)
            end
          end
        end
      rescue Nokogiri::XML::SyntaxError => e
        raise WulfilaParser::Error, "tokens.xml is not well-formed XML: #{e.message}"
      end

      # One streamed <token> as a small DOM of its own; a truncated token
      # is an error, never a silent nil.
      def fragment(node)
        root = Nokogiri::XML(node.outer_xml) { |config| config.strict.nonet }.root
        raise WulfilaParser::Error, "tokens.xml: a truncated <token>" unless root

        root
      end

      def segment!(node, book)
        @segments[node.attribute("id")] = Segment.new(
          id: node.attribute("id"), book: book, unit: node.attribute("unit"), n: node.attribute("n"),
          witness: node.attribute("wit"), type: node.attribute("type"), var: node.attribute("var")
        )
      end

      def token!(element, _segment)
        record = { "form" => text(element.at_xpath("form")) }
        analysis = element.at_xpath("analysis")
        record.merge!(analysis_fields(analysis)) if analysis
        { "var" => element["var"] }.each { |key, value| record[key] = value if value }
        %w[emendation manuscript].each do |name|
          value = text(element.at_xpath(name))
          record[name] = value if value && !value.empty?
        end
        @tokens[element["id"]] = record.compact
      end

      def analysis_fields(analysis)
        lemmas = analysis.xpath("lemma").to_a
        return {} if lemmas.empty?
        return reading(lemmas.first) if lemmas.size == 1
        return { "parts" => lemmas.map { |lemma| part(lemma, analysis) } } if lemmas.all? { |l| l["subtoken"] }

        { "analyses" => lemmas.map { |lemma| reading(lemma) } }
      end

      def part(lemma, analysis)
        form = text(analysis.parent.at_xpath("subtokens/st[@n='#{lemma['subtoken']}']"))
        { "form" => form }.compact.merge(reading(lemma))
      end

      def reading(lemma)
        record = @lemmas[lemma["ref"]] || {}
        tags = lemma.xpath("tag").map { |tag| @tag_names[tag["ref"]] }.compact - [FORM_TAG]
        derivation = lemma.xpath("tag").filter_map { |tag| tag["derivation"] }.uniq
        { "lemma" => record[:form], "lemma_id" => Integer(lemma["ref"], 10), "pos" => record[:pos],
          "morph" => tags.empty? ? nil : tags.join("|"),
          "derivation" => derivation.empty? ? nil : derivation.join("|") }.compact
      end

      def text(node)
        node && Normalize.nfc(node.text.strip)
      end
    end
  end
end
