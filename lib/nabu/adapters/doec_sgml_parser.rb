# frozen_string_literal: true

module Nabu
  module Adapters
    # The reader for one text of the Dictionary of Old English Corpus in its
    # 2000 SGML release (sgml-corpus/T<number>.sgml): a TEI P3 <tei.2>
    # document in lowercase SGML, which no XML parser reads as it stands —
    # the header's <catref> is an empty element written without its end
    # tag, attribute values come in single or double quotes, and every
    # special letter is an SDATA entity (&t; &d; &ae; …) declared only in
    # the corpus's DTD subset (sgml-corpus/corpus.ent). The structure is
    # flat and uniform across all 3,037 texts (census of the pinned
    # deposit, 2026-12-20), so this reader is a small closed tokenizer
    # rather than a general SGML parser:
    #
    #   <tei.2 id="T00160"><teiheader>
    #     <title type="st">Wan</title> <title type="ss">Wan</title>
    #     <idno>A3.6</idno>                           — the Cameron number
    #     <sourcedesc><bibl>The Wanderer:<author n="Krapp and Dobbie 1936">…
    #     <refsdecl><p>Cited by line no. following ed.</p></refsdecl>
    #     <catref target="V">                         — G / P / V
    #   </teiheader>
    #   <text><body><p>
    #     <s id="T00160000100" n="1"> Oft him anhaga … </s>
    #   </p></body></text></tei.2>
    #
    # Every text is ONE <p> of <s> segments ("meaningful units, usually
    # editorial sentences" — corpus.sgml's editorialDecl). A segment's id is
    # the text code plus six digits, "the sequence number of the segment
    # within the text" (refsDecl); its n is the citation in the text's own
    # reference system, which the header's refsdecl states in words.
    #
    # == Inline markup (the closed set; anything else is a ParseError)
    #
    # - <foreign>: "Non-Old English words and roman numerals … no attempt is
    #   made to distinguish Greek and Latin" (editorialDecl);
    # - <corr>: words "unclear in MS or emended in the edited sources";
    # - <hi rend="rune">: text "originally in runic script" (the corpus
    #   manual, doc/corpus.pdf §3), transliterated.
    # They may nest ("CORR and FOREIGN elements may be nested within each
    # other, but do not overlap"). The text keeps every letter: the tags come
    # off and their spans ride beside it as lists (foreign / corr / rune).
    #
    # == Entities
    #
    # Decoded at this boundary from the table below — corpus.ent's names and
    # descriptions, with the glyph each describes (the manual's character
    # table, doc/corpus.pdf §3, prints the same glyphs). &amp; is the
    # manual's "&" (corpus.ent notes it "should be tironian note"; the text
    # as published writes the ampersand, and so do the held York corpora).
    # An entity outside the table is a ParseError, never a guess.
    class DoecSgmlParser
      ENTITIES = {
        "amp" => "&", "lt" => "<", "gt" => ">",
        "ae" => "æ", "AE" => "Æ", "t" => "þ", "T" => "Þ", "d" => "ð", "D" => "Ð",
        "e" => "ę", "E" => "Ę",           # "e-tail" / "uppercase e tail" — e caudata
        "oe" => "œ",                      # "oe-ligature"
        "lbar" => "ƚ",                    # "barred l"
        "tbar" => "ꝥ",                    # "barred thorn"
        "bbar" => "ƀ",                    # "barred b"
        "amacron" => "ā", "cmacron" => "c̄", "emacron" => "ē", "imacron" => "ī", "nmacron" => "n̄",
        "omacron" => "ō", "pmacron" => "p̄", "qmacron" => "q̄", "rmacron" => "r̄",
        "egrave" => "è", "eacute" => "é", "Eacute" => "É", "agrave" => "à",
        "auml" => "ä", "ouml" => "ö", "uuml" => "ü", "oslash" => "ø", "Aring" => "Å",
        "supero" => "º",                  # "superior o" (bibliographic only: "Q&supero;")
        "Alpha" => "Α", "Omega" => "Ω", "omega" => "ω", "Lambda" => "Λ", "Omicron" => "Ο",
        "Tau" => "Τ", "Rho" => "Ρ", "Eta" => "Η", "Nu" => "Ν"
      }.freeze

      # corpus.sgml's classDecl taxonomy.
      CATEGORIES = { "G" => "Gloss", "P" => "Prose", "V" => "Verse" }.freeze

      INLINE = %w[foreign corr hi].freeze
      LAYERS = { "foreign" => "foreign", "corr" => "corr", "hi" => "rune" }.freeze

      Text = Data.define(:text_id, :cameron, :short_title, :short_short_title, :category, :title,
                         :bibl, :editions, :extent, :reference_system, :segments)
      # +foreign_only+: every letter of the segment sits inside <foreign>
      # (an unglossed Latin lemma, a Latin rubric) — no Old English in it.
      Segment = Data.define(:id, :sequence, :ref, :text, :layers, :foreign_only)

      SEGMENT = %r{<s\s+id="(T\d{5})(\d{6})"\s+n="([^"]*)">(.*?)</s>}m
      TAG = %r{<(/?)([a-z][a-z0-9.]*)((?:\s+[a-z]+=(?:"[^"]*"|'[^']*'))*)\s*>}
      ENTITY = /&([A-Za-z]+);/

      # One text file → Text. +label+ names it in errors.
      def parse(source, label:)
        text_id = source[/\A\s*<tei\.2\s+id="(T\d{5})">/, 1] or raise ParseError, "#{label}: no <tei.2 id=…> opening"
        header, body = split(source, label)
        Text.new(text_id: text_id, cameron: field(header, %r{<idno>(.*?)</idno>}m, label, "idno"),
                 short_title: field(header, %r{<title type="st">(.*?)</title>}m, label, "short title"),
                 short_short_title: optional(header, %r{<title type="ss">(.*?)</title>}m, label),
                 category: category(header, label), title: bibl_title(header, label),
                 bibl: optional(header, %r{<sourcedesc>(.*?)</sourcedesc>}m, label),
                 editions: header.scan(/<author n="([^"]*)">/).flatten.map { |name| decode(name, label) },
                 extent: optional(header, %r{<extent>(.*?)</extent>}m, label),
                 reference_system: optional(header, %r{<refsdecl>(.*?)</refsdecl>}m, label),
                 segments: segments(body, text_id, label))
      end

      # Entities → letters; an undeclared entity raises.
      def decode(text, label)
        text.gsub(ENTITY) do
          ENTITIES.fetch(Regexp.last_match(1)) do
            raise ParseError, "#{label}: undeclared entity &#{Regexp.last_match(1)};"
          end
        end
      end

      private

      def split(source, label)
        head_end = source.index("</teiheader>") or raise ParseError, "#{label}: no </teiheader>"
        body = source[head_end..][%r{<text><body><p>(.*)</p></body></text>\s*</tei\.2>\s*\z}m, 1]
        raise ParseError, "#{label}: the body is not one <text><body><p> of segments" unless body

        [source[0...head_end], body]
      end

      def field(header, pattern, label, what)
        optional(header, pattern, label) or raise ParseError, "#{label}: the header carries no #{what}"
      end

      # The element's text, tags off, entities decoded, whitespace collapsed;
      # nil when absent or empty.
      def optional(header, pattern, label)
        raw = header[pattern, 1] or return nil
        clean = squeeze(decode(raw.gsub(/<[^>]*>/, " "), label))
        clean.empty? ? nil : clean
      end

      def category(header, label)
        code = header[/<catref target="([A-Z])">/, 1]
        CATEGORIES.fetch(code) { raise ParseError, "#{label}: catref #{code.inspect} is not in the taxonomy" }
      end

      # The bibl's opening words, before its first <author>, <title> or
      # <edition>, the trailing ":"/";" off — the work's name in the Healey-
      # Venezky List of Texts ("The Wanderer", "King Æthelwulf to Winchester
      # Cathedral"). A bibl that names its editor in running text ("Bishop
      # Ealdred to Balwine, Sawyer 1407: Sweet 1887 …") is cut at its first
      # ": " / "; ". nil when nothing is left.
      def bibl_title(header, label)
        bibl = header[%r{<bibl>(.*?)</bibl>}m, 1] or return nil
        head = bibl.split(/<(?:author|title|edition)\b/, 2).first
        head = head.split(/[:;]\s/, 2).first if head == bibl
        title = squeeze(decode(head.gsub(/<[^>]*>/, " "), label)).sub(/\s*[:;,]\z/, "")
        title.empty? ? nil : title
      end

      def segments(body, text_id, label)
        segments = []
        rest = body.gsub(SEGMENT) do
          own, digits, ref, content = Regexp.last_match.captures
          raise ParseError, "#{label}: segment #{own}#{digits} outside its text #{text_id}" unless own == text_id

          segments << segment(own + digits, Integer(digits, 10), ref, content, label)
          ""
        end
        raise ParseError, "#{label}: text outside the segments: #{rest.strip[0, 80].inspect}" unless rest.strip.empty?
        raise ParseError, "#{label}: no segments" if segments.empty?

        segments
      end

      # Walk the segment's tags: text accumulates with the tags off, each
      # inline element's decoded span lands in its layer.
      def segment(id, sequence, ref, content, label)
        text = +""
        native = +""
        open = []
        layers = Hash.new { |hash, key| hash[key] = [] }
        position = 0
        content.scan(TAG) do
          match = Regexp.last_match
          chunk = decode(content[position...match.begin(0)], label)
          text << chunk
          native << chunk if open.none? { |name, _| name == "foreign" }
          position = match.end(0)
          close, name, attributes = match.captures
          inline!(name, attributes, label, id)
          if close.empty? then open << [name, text.length]
          else
            opened = open.pop
            raise ParseError, "#{label}: #{id}: </#{name}> closes #{opened&.first.inspect}" unless opened&.first == name

            layers[LAYERS.fetch(name)] << text[opened.last..]
          end
        end
        raise ParseError, "#{label}: #{id}: unclosed <#{open.last.first}>" unless open.empty?

        tail = decode(content[position..], label)
        text << tail
        native << tail
        spans = layers.transform_values { |list| list.map { |span| squeeze(span) }.reject(&:empty?) }
                      .reject { |_layer, list| list.empty? }
        Segment.new(id: id, sequence: sequence, ref: ref, text: squeeze(text), layers: spans,
                    foreign_only: spans.key?("foreign") && !native.match?(/\p{L}/))
      end

      # foreign and corr bare; hi only as rend="rune" (the corpus's one use).
      def inline!(name, attributes, label, id)
        expected = name == "hi" ? ' rend="rune"' : ""
        return if INLINE.include?(name) && (attributes.empty? || attributes == expected)

        raise ParseError, "#{label}: #{id}: <#{name}#{attributes}> is not in the inline set (foreign, corr, hi rune)"
      end

      def squeeze(text) = text.gsub(/\s+/, " ").strip
    end
  end
end
