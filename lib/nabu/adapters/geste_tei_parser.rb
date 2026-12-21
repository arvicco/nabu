# frozen_string_literal: true

require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # Parser family "geste-tei": the TEI P5 of J.-B. Camps's Geste corpus of
    # chansons de geste (the corpus's own ODD, odd/Modele.odd). A bespoke
    # family, not a reuse: BFM's verse lines are <lb/> milestones in verse
    # groups, Geste's are <l> containers; the Oudfries family has no entity
    # expansion, no <choice> layers and no elision encoding. The streaming
    # skeleton (StreamingTeiParser) is shared.
    #
    # == Passages
    #
    # One <l> inside <text><body> = one passage — the grain upstream's own
    # export takes (xsl/tei_to_txt_normalised.xsl selects body//l). Citation:
    # the line's own @n (the edition's continuous verse number), else "l<k>"
    # by body order; duplicates disambiguate ":b2" (the house tolerance).
    # A line with no reading text is skipped and counted. Annotations: the
    # laisse (<lg type="laisse" @n>); inside an apparatus entry, "app"
    # ("lem"/"rdg") and the witness siglum ("wit", "#" dropped). An <l>
    # inside an <rdg> is the variant witness's own line (Otinel's Anglo-
    # Norman opening, upstream-numbered 20–31) and stays a passage; an
    # <rdg> INSIDE a line is a word-level variant and drops from the text,
    # so a base line never reads its variant twice.
    #
    # == The reading text (canonical means canonical; rules from real bytes)
    #
    # The edited layer, the BFM rule: inside <choice> only, <abbr>/<orig>/
    # <sic> drop so the choice reads its <expan>/<reg>/<corr>; standalone
    # they read verbatim (a bare <abbr>emꝑ.</abbr> is the only spelling the
    # line has). Dropped subtrees: <note>, <del>, <metamark>, <fw>,
    # <figure>, <pc type="orig"> (manuscript punctuation — upstream's export
    # drops it too), and a line-internal <rdg>. <lb>/<cb>/<pb> inside a line
    # read as a space, <gap> as nothing. The allographetic transcriptions
    # (transcr_*) write their letters as DTD entities (dtd/abreviations.dtd,
    # e.g. &u-pour-v; = <choice><reg>v</reg><orig>u</orig></choice>): the
    # Reader loads the file's DTD from the checkout (DTDLOAD | NOENT, and
    # NONET — no network ever) so they expand to the markup they stand for.
    #
    # Word joining follows the corpus's encoding, as upstream's export does:
    # each <w> is a word (whitespace inside it is formatting and drops); a
    # <w rend="elision"> earns the apostrophe its bytes leave implicit unless
    # it carries one (<reg>'</reg>) or the next mark is a supplied apostrophe
    # <pc>, and joins the next word; rend="aggl" (a manuscript agglutination)
    # stays two words. <pc type="supplied"> punctuation attaches left (",",
    # ".", "?", "»"…), opening marks attach right ("«", "("), the dialogue
    # dash stands free; a <num> reads glued (".XII."). Text outside any <w>
    # (the untokenized editions) reads as it stands. Output is NFC.
    #
    # == Tokens
    #
    # One token per <w> carrying a non-empty @lemma: "form" (the word as the
    # line reads it), "lemma", "pos" (@pos, else the older files' @type),
    # "msd" (the corpus's morphology string, "NOMB.=s|GENRE=m|CAS=n",
    # verbatim). Upstream's homonym index splits off — "respondre1" →
    # lemma "respondre" + "homonym" "1" (the CorPH precedent), each part of a
    # contraction likewise ("a3+le" → "a+le", "lemma_raw" kept). A line with
    # no lemma-bearing word mints no tokens annotation (the silver files
    # carry @lemma="" or none).
    #
    # == Header
    #
    # One pass mines the teiHeader: main/sub title, type (ed = a digitized
    # edition, transcr = a fresh transcription), the Jonas work number
    # (TEI/@corresp "jns5643" → "5643", IRHT's repertory of medieval French
    # texts), the titleStmt editors, the <creation> dates and places (typed
    # dateComposition / dateManuscrit / lieuComposition with their @resp and
    # @cert; an untyped <creation> origDate is a composition dating too —
    # TEI's <creation> is the text's — taken only when no typed one is
    # there), the <langUsage> languages ranked by @usage, the first
    # msIdentifier and the <licence @target>s.
    class GesteTeiParser < StreamingTeiParser
      Result = Data.define(:meta, :lines, :skipped)
      Line = Data.define(:citation, :text, :annotations)

      # DTDLOAD | NOENT expand the transcriptions' entities; NONET keeps the
      # parse off the network whatever a DTD names.
      READER_OPTIONS = Nokogiri::XML::ParseOptions::DEFAULT_XML | Nokogiri::XML::ParseOptions::DTDLOAD |
                       Nokogiri::XML::ParseOptions::NOENT | Nokogiri::XML::ParseOptions::NONET

      def text(path)
        result = SourceRead.binary_file(path) do |io|
          Extraction.new(reader: Nokogiri::XML::Reader(io, path, "UTF-8", READER_OPTIONS), path: path).call
        end
        result.with(lines: disambiguate_collisions(result.lines))
      rescue Nokogiri::XML::SyntaxError => e
        raise ParseError, "#{path}: malformed XML: #{e.message}"
      end

      # The single-pass Reader state machine: the header phase mines the
      # metadata, the body phase builds the lines.
      class Extraction < StreamingTeiParser::Walker
        DROP = %w[note del metamark fw figure].freeze
        CHOICE_DROP = %w[abbr orig sic].freeze
        BREAKS = %w[lb cb pb].freeze
        APOSTROPHES = ["'", "’"].freeze
        OPENING = ["«", "(", "[", "“", "‹"].freeze
        FREE = ["—", "–", "-"].freeze
        HOMONYM = /\A(.*\D)\d+\z/
        JONAS = /\Ajns(\d+)\z/
        HEADER_CAPTURES = {
          "title" => "titleStmt", "editor" => "titleStmt", "origDate" => "creation",
          "origPlace" => "creation", "language" => "langUsage", "settlement" => "msIdentifier",
          "repository" => "msIdentifier", "idno" => "msIdentifier"
        }.freeze

        def initialize(reader:, path:)
          super
          @stack = []
          @meta = {}
          @dates = []
          @places = []
          @languages = []
          @licences = []
          @manuscript = {}
          @editors = []
          @lines = []
          @skipped = 0
          @ordinal = 0
          @laisses = []
          @apps = []
        end

        def call
          @reader.each { |node| process(node) }
          Result.new(meta: shape_meta, lines: @lines, skipped: @skipped)
        end

        private

        # -- dispatch -----------------------------------------------------------

        def start_element(node)
          name = local_name(node)
          empty = node.empty_element?
          if dropping?
            @stack.push(name) unless empty
            return
          end

          root_attributes(node) if name == "TEI" && @stack.empty?
          header_start(name, node) if within?("teiHeader")
          return if in_body? && body_start(name, node, empty) == :dropped

          @stack.push(name) unless empty
        end

        def end_element(node)
          name = local_name(node)
          if dropping?
            @stack.pop
            @drop_depth = nil if @stack.size < @drop_depth
            return
          end

          header_end(name) if within?("teiHeader")
          body_end(name) if in_body?
          @stack.pop
        end

        def text_node(node)
          return if dropping?

          @capture[:buffer] << node.value.to_s if @capture
          return unless @line

          if @word then @word[:buffer] << node.value.to_s
          elsif @pc then @pc[:buffer] << node.value.to_s
          else @line[:segments] << [:raw, node.value.to_s]
          end
        end

        def drop!(name, empty)
          return if empty

          @stack.push(name)
          @drop_depth = @stack.size
          :dropped
        end

        def within?(name) = @stack.include?(name)

        def in_body? = within?("body") && !within?("front") && !within?("back")

        # -- header -------------------------------------------------------------

        def root_attributes(node)
          @meta["type"] = node.attribute("type")
          @meta["jonas"] = node.attribute("corresp").to_s[JONAS, 1]
          @meta["xml_id"] = node.attribute("xml:id") || node.attribute("id")
        end

        def header_start(name, node)
          licence(node) if name == "licence"
          context = HEADER_CAPTURES[name]
          return unless context && within?(context) && !@capture
          return if %w[settlement repository idno].include?(name) && @manuscript[:done]

          attributes = node.attribute_hash
          @capture = { name: name, attributes: attributes, buffer: +"", depth: @stack.size + 1 }
          finish_capture if node.empty_element?
        end

        def header_end(name)
          finish_capture if @capture && @capture[:name] == name && @stack.size == @capture[:depth]
          @manuscript[:done] = true if name == "msIdentifier" && @manuscript.any?
        end

        def licence(node)
          target = node.attribute("target")
          @licences << target if target
        end

        def finish_capture
          capture = @capture
          @capture = nil
          text = flatten(capture[:buffer])
          attributes = capture[:attributes]
          case capture[:name]
          when "title" then title(attributes["type"], text)
          when "editor" then @editors << text if text
          when "origDate" then @dates << date(attributes, text)
          when "origPlace" then @places << [attributes["type"], text]
          when "language" then language(attributes)
          else @manuscript[capture[:name].to_sym] ||= text
          end
        end

        def title(type, text)
          return unless text

          key = { "main" => "title", "sub" => "title_sub" }[type]
          @meta[key] ||= text if key
        end

        def date(attributes, text)
          not_before = year(attributes["notBefore"] || attributes["when"])
          not_after = year(attributes["notAfter"] || attributes["when"])
          { "not_before" => not_before, "not_after" => not_after, "raw" => text, "resp" => attributes["resp"],
            "cert" => attributes["cert"], "type" => attributes["type"] }.compact
        end

        def year(value)
          match = value.to_s.match(/\A(-?\d{3,4})/)
          match && Integer(match[1], 10)
        end

        def language(attributes)
          ident = attributes["ident"].to_s.strip
          return if ident.empty?

          usage = attributes["usage"].to_s.match?(/\A\d+\z/) ? Integer(attributes["usage"], 10) : nil
          @languages << { "ident" => ident, "usage" => usage }.compact
        end

        def shape_meta
          meta = @meta.compact
          meta["editors"] = @editors unless @editors.empty?
          composition = bounded(@dates.select { |entry| entry["type"] == "dateComposition" }).first ||
                        bounded(@dates.reject { |entry| entry.key?("type") }).first
          meta["composition_date"] = composition if composition
          manuscript = bounded(@dates.select { |entry| entry["type"] == "dateManuscrit" }).first
          meta["manuscript_date"] = manuscript if manuscript
          place = @places.find { |type, text| type == "lieuComposition" && text } ||
                  @places.find { |type, text| type.nil? && text }
          meta["composition_place"] = place.last if place
          meta["languages"] = ranked_languages unless @languages.empty?
          ms = @manuscript.values_at(:settlement, :repository, :idno).compact
          meta["manuscript"] = ms.join(", ") unless ms.empty?
          meta["licences"] = @licences unless @licences.empty?
          meta
        end

        def bounded(dates)
          dates.select { |entry| entry["not_before"] && entry["not_after"] }
        end

        # Highest @usage first, document order on a tie (sort_by is not
        # stable, so the index rides the key).
        def ranked_languages
          @languages.each_with_index.sort_by { |entry, index| [-(entry["usage"] || 0), index] }.map(&:first)
        end

        # -- body ---------------------------------------------------------------

        def body_start(name, node, empty)
          case name
          when "lg" then @laisses.push(node.attribute("n")) unless empty
          when "lem", "rdg" then return app_start(name, node, empty)
          when "l" then return line_start(node, empty)
          end
          return unless @line

          line_element(name, node, empty)
        end

        def app_start(name, node, empty)
          return drop!(name, empty) if name == "rdg" && @line
          return if empty

          @apps.push([name, node.attribute("wit").to_s.split.first&.delete_prefix("#")])
        end

        def line_element(name, node, empty)
          return drop!(name, empty) if DROP.include?(name)
          return drop!(name, empty) if CHOICE_DROP.include?(name) && @stack.last == "choice"
          return drop!(name, empty) if name == "pc" && node.attribute("type") == "orig"

          case name
          when "w" then word_start(node, empty)
          when "pc" then @pc = { buffer: +"" } unless empty
          when "num" then @line[:segments] << [:glue_open] unless empty
          when *BREAKS then @line[:segments] << [:raw, " "]
          end
          nil
        end

        def body_end(name)
          case name
          when "lg" then @laisses.pop
          when "lem", "rdg" then @apps.pop
          when "l" then line_end if @line && @stack.count("l") == 1
          when "w" then word_end if @word
          when "pc" then pc_end if @pc
          when "num" then @line[:segments] << [:glue_close] if @line
          end
        end

        def line_start(node, empty)
          @ordinal += 1
          return if @line # a nested <l> reads into the line in progress

          n = node.attribute("n").to_s.gsub(/[^A-Za-z0-9_-]/, "")
          citation = n.empty? ? "l#{@ordinal}" : n
          @line = { citation: citation, segments: [], annotations: line_annotations }
          line_end if empty
        end

        def line_annotations
          annotations = {}
          laisse = @laisses.compact.last
          annotations["laisse"] = laisse if laisse
          app, wit = @apps.last
          annotations["app"] = app if app
          annotations["wit"] = wit if app && wit
          annotations
        end

        def word_start(node, empty)
          return if empty || @word

          attributes = %w[lemma pos type msd rend].to_h { |key| [key, node.attribute(key).to_s.strip] }
          @word = { buffer: +"", attributes: attributes }
        end

        def word_end
          word = @word
          @word = nil
          form = word[:buffer].gsub(/[[:space:]]+/, "")
          return if form.empty?

          @line[:segments] << [:w, form, word[:attributes]]
        end

        def pc_end
          text = @pc[:buffer].gsub(/[[:space:]]+/, "")
          @pc = nil
          @line[:segments] << [:pc, text] unless text.empty?
        end

        def line_end
          line = @line
          @line = nil
          text = Normalize.nfc(join(line[:segments]).gsub(/[[:space:]]+/, " ").strip)
          return @skipped += 1 if text.empty?

          annotations = line[:annotations]
          tokens = line[:segments].filter_map { |segment| token(segment) if segment.first == :w }
          annotations["tokens"] = tokens if tokens.any? { |token| token.key?("lemma") }
          @lines << Line.new(citation: line[:citation], text: text, annotations: annotations)
        end

        # -- joining ------------------------------------------------------------

        # Segments → the line's reading: [:w, form, attrs] words, [:pc, mark]
        # supplied punctuation, [:raw, text] character data outside any word
        # (the untokenized editions; line breaks ride as raw " "), and the
        # [:glue_open]/[:glue_close] brackets of a <num>. Raw text runs
        # concatenate verbatim; a whitespace-only run between tokens is
        # indentation and reads as nothing.
        def join(segments)
          out = +""
          prev = nil
          glue = 0
          glue_first = false
          segments.each_with_index do |segment, index|
            case segment.first
            when :glue_open
              glue += 1
              glue_first = true
              next
            when :glue_close
              glue -= 1 if glue.positive?
              next
            end
            next if segment.first == :raw && segment[1].strip.empty? && prev&.first != :raw

            out << separator(prev, segment, glue: glue, glue_first: glue_first)
            glue_first = false
            out << surface(segment, segments, index)
            prev = segment
          end
          out
        end

        def separator(prev, segment, glue:, glue_first:)
          return "" if prev.nil?
          return "" if prev.first == :raw && segment.first == :raw
          return " " if glue_first
          return "" if glue.positive?
          return "" if elision?(prev)
          return "" if APOSTROPHES.include?(text_of(prev))
          return "" if prev.first == :pc && OPENING.include?(text_of(prev))
          return " " unless segment.first == :pc

          punct = text_of(segment)
          OPENING.include?(punct) || FREE.include?(punct) ? " " : ""
        end

        def surface(segment, segments, index)
          text = segment[1]
          return text unless elision?(segment)
          return text if APOSTROPHES.any? { |mark| text.end_with?(mark) }

          following = segments[(index + 1)..].find do |entry|
            %i[w pc raw].include?(entry.first) && !entry[1].strip.empty?
          end
          following && following.first == :pc && APOSTROPHES.include?(following[1]) ? text : "#{text}'"
        end

        def elision?(segment) = segment.first == :w && segment[2]["rend"] == "elision"

        def text_of(segment) = segment[1].to_s

        # -- tokens -------------------------------------------------------------

        def token(segment)
          _kind, form, attributes = segment
          token = { "form" => Normalize.nfc(form) }
          lemma(token, attributes["lemma"])
          pos = attributes["pos"].empty? ? attributes["type"] : attributes["pos"]
          token["pos"] = pos unless pos.empty?
          token["msd"] = attributes["msd"] unless attributes["msd"].empty?
          token
        end

        def lemma(token, raw)
          return if raw.empty?

          raw = Normalize.nfc(raw)
          parts = raw.split("+", -1)
          if parts.size == 1
            match = HOMONYM.match(raw)
            token["lemma"] = match ? match[1] : raw
            token["homonym"] = raw.delete_prefix(match[1]) if match
          else
            stripped = parts.map { |part| part.match(HOMONYM)&.[](1) || part }.join("+")
            token["lemma"] = stripped
            token["lemma_raw"] = raw unless stripped == raw
          end
        end
      end
    end
  end
end
