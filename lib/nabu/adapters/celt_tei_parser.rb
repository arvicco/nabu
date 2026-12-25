# frozen_string_literal: true

require "nokogiri"
require "stringio"

require_relative "source_read"
require_relative "streaming_tei_parser"

module Nabu
  module Adapters
    # The `celt-tei` family: one text of CELT, the Corpus of Electronic
    # Texts (University College Cork) — TEI P4 converted from the project's
    # SGML masters in 2005 ("Converted to XML" in every revisionDesc): root
    # <TEI.2 id>, numbered divisions <div0>…<div3> beside plain <div>,
    # CELT's name tags (<ps>/<fn>/<sn> persons, <pn> places), <frn lang>
    # foreign words, <app>/<lem>/<rdg> apparatus, <cecinit> verse
    # introductions, and verse set inside prose as a nested
    # <text type="poem"><body><lg>… within a <p>.
    #
    # == The adapter boundary (.prepare)
    #
    # The files are SGML-era XML: an ISO-8859-1 declaration, a DOCTYPE
    # naming a DTD the site does not serve (/dtds/tei/p4x/teicelt.dtd
    # answers 403), and named character entities that DTD would declare —
    # the HTML Latin-1 names (&aacute;), the ISO 8879 Latin-2 set
    # (&amacr; &emacr; &eogon; &lstrok;), and CELT's own Irish letters
    # (&ampersir; the Tironian et ⁊, &fdot; ḟ and the other dotted
    # consonants of lenition, &mmacr; m̄ the suspension stroke). An XML
    # reader refuses every one of them. .prepare transcodes the declared
    # encoding to UTF-8, drops the DOCTYPE, and expands every named
    # reference through ENTITIES (CELT and ISO Latin-2 first — &sdot; is
    # ṡ here, never HTML's dot operator — then Nokogiri's HTML4 table); an
    # unknown name is a ParseError, never a silent drop. A name enters the
    # table only from an authority (each block cites its own). Three names
    # met in the first full read (2026-12-25) have none and still stop
    # their texts: &yogh; (G600005; the HTML rendering prints "[yogh]"),
    # &etilde; (G301900; rendered as a bare "e") and &iacugr; (G600024,
    # L201080; no ISO set carries it, the renderings drop the Greek). A
    # reference inside a comment is left as it is (CELT parks doubtful
    # characters there). MARKUP_REPAIRS mends single files' markup slips.
    #
    # == Grain: the block
    #
    # A passage is one block of the body: a paragraph, a stanza (<lg>, its
    # lines joined " / "), a free verse line (<l> outside <lg>), a heading,
    # an item, a closer. A block opened inside an open block (the poem
    # inside the paragraph, the paragraphs inside a list inside a
    # paragraph) flushes what the outer block holds so far; the outer block
    # resumes after it. Citation: the division path (each div's @n,
    # sanitized, else its ordinal) and the block's ordinal inside its
    # division — "1.3", "U431.2" ; duplicates disambiguate positionally.
    #
    # == Dropped vs kept
    #
    # <note> bodies (the editors' and CELT's footnotes) ride the passage's
    # "notes" annotation; <rdg> readings ride "variants" ({wit, text}) —
    # the text keeps the <lem>. <front> and <back> (witness lists, title
    # pages, the editors' end matter) and <fw>/<figure> drop. Everything
    # else (<ex> expansions, <sup> supplied text, <corr>, <frn>, <hi>) is
    # reading text. Each passage carries the page it starts on ("page",
    # from <pb n>), the language of its nearest @lang ("lang", CELT's own
    # code — the adapter maps it), and the names inside it: "places"
    # (<pn>, with @reg) and "persons" (<ps>/<persName>, with @reg).
    class CeltTeiParser < StreamingTeiParser
      # ISO 8879 ISOlat2 — the Latin-2 names the HTML4 table lacks.
      ISO_LATIN2 = {
        "abreve" => 0x0103, "Abreve" => 0x0102, "amacr" => 0x0101, "Amacr" => 0x0100,
        "aogon" => 0x0105, "Aogon" => 0x0104, "cacute" => 0x0107, "Cacute" => 0x0106,
        "ccaron" => 0x010D, "Ccaron" => 0x010C, "ccirc" => 0x0109, "Ccirc" => 0x0108,
        "cdot" => 0x010B, "Cdot" => 0x010A, "dcaron" => 0x010F, "Dcaron" => 0x010E,
        "dstrok" => 0x0111, "Dstrok" => 0x0110, "ecaron" => 0x011B, "Ecaron" => 0x011A,
        "edot" => 0x0117, "Edot" => 0x0116, "emacr" => 0x0113, "Emacr" => 0x0112,
        "eogon" => 0x0119, "Eogon" => 0x0118, "gacute" => 0x01F5, "gbreve" => 0x011F,
        "Gbreve" => 0x011E, "Gcedil" => 0x0122, "gcirc" => 0x011D, "Gcirc" => 0x011C,
        "gdot" => 0x0121, "Gdot" => 0x0120, "hcirc" => 0x0125, "Hcirc" => 0x0124,
        "hstrok" => 0x0127, "Hstrok" => 0x0126, "Idot" => 0x0130, "imacr" => 0x012B,
        "Imacr" => 0x012A, "ijlig" => 0x0133, "IJlig" => 0x0132, "inodot" => 0x0131,
        "iogon" => 0x012F, "Iogon" => 0x012E, "itilde" => 0x0129, "Itilde" => 0x0128,
        "jcirc" => 0x0135, "Jcirc" => 0x0134, "kcedil" => 0x0137, "Kcedil" => 0x0136,
        "kgreen" => 0x0138, "lacute" => 0x013A, "Lacute" => 0x0139, "lcaron" => 0x013E,
        "Lcaron" => 0x013D, "lcedil" => 0x013C, "Lcedil" => 0x013B, "lmidot" => 0x0140,
        "Lmidot" => 0x013F, "lstrok" => 0x0142, "Lstrok" => 0x0141, "nacute" => 0x0144,
        "Nacute" => 0x0143, "eng" => 0x014B, "ENG" => 0x014A, "napos" => 0x0149,
        "ncaron" => 0x0148, "Ncaron" => 0x0147, "ncedil" => 0x0146, "Ncedil" => 0x0145,
        "odblac" => 0x0151, "Odblac" => 0x0150, "omacr" => 0x014D, "Omacr" => 0x014C,
        "racute" => 0x0155, "Racute" => 0x0154, "rcaron" => 0x0159, "Rcaron" => 0x0158,
        "rcedil" => 0x0157, "Rcedil" => 0x0156, "sacute" => 0x015B, "Sacute" => 0x015A,
        "scedil" => 0x015F, "Scedil" => 0x015E, "scirc" => 0x015D, "Scirc" => 0x015C,
        "tcaron" => 0x0165, "Tcaron" => 0x0164, "tcedil" => 0x0163, "Tcedil" => 0x0162,
        "tstrok" => 0x0167, "Tstrok" => 0x0166, "ubreve" => 0x016D, "Ubreve" => 0x016C,
        "udblac" => 0x0171, "Udblac" => 0x0170, "umacr" => 0x016B, "Umacr" => 0x016A,
        "uogon" => 0x0173, "Uogon" => 0x0172, "uring" => 0x016F, "Uring" => 0x016E,
        "utilde" => 0x0169, "Utilde" => 0x0168, "wcirc" => 0x0175, "Wcirc" => 0x0174,
        "ycirc" => 0x0177, "Ycirc" => 0x0176, "zacute" => 0x017A, "Zacute" => 0x0179,
        "zdot" => 0x017C, "Zdot" => 0x017B
      }.transform_values { |codepoint| [codepoint].pack("U") }.freeze

      # CELT's own names for the letters of Irish script: the Tironian et,
      # the dotted consonants of lenition (cdot/gdot are ISO Latin-2 above),
      # and the suspension stroke on consonants (no precomposed m̄/n̄ exists:
      # the letter plus U+0304, which NFC keeps as two code points).
      CELT = {
        "ampersir" => "⁊",
        "bdot" => "ḃ", "Bdot" => "Ḃ", "ddot" => "ḋ", "Ddot" => "Ḋ",
        "fdot" => "ḟ", "Fdot" => "Ḟ", "mdot" => "ṁ", "Mdot" => "Ṁ",
        "pdot" => "ṗ", "Pdot" => "Ṗ", "sdot" => "ṡ", "Sdot" => "Ṡ",
        "tdot" => "ṫ", "Tdot" => "Ṫ",
        "mmacr" => "m̄", "Mmacr" => "M̄", "nmacr" => "n̄", "Nmacr" => "N̄",
        "ymacr" => "ȳ", "Ymacr" => "Ȳ"
      }.freeze

      # More of CELT's own names, each established from CELT's own
      # documentation or from its HTML rendering of the same text (read
      # 2026-12-25):
      # - ndot/Ndot: the dot-over (séimhiú) on n, the family of bdot … tdot —
      #   celt.ucc.ie/method.html: "The séimhiú (dot-over) accent".
      # - Cmacr rmacr smacr tmacr: the suspension stroke on a consonant, as
      #   mmacr/nmacr (letter + U+0304) — method.html: "Macrons on
      #   non-vowels are shown by underlining only".
      # - aunderdot ạ: G503000's own header ("The elision of a … is
      #   indicated by the entity &aunderdot;") and method.html ("The
      #   dot-under accent used to indicate elision").
      # - ounce ℥, dram ʒ, scruple ℈, mcr ✠: the HTML renderings of G600005,
      #   G600008 and G600011 (&#x2125; &#x0292; &#x2108; &#x2720;).
      # - sub2 sub3 sub4: the subscript digits of a chemical formula
      #   (G600005, "K&sub2;SO&sub4;"), rendered as the digits there.
      # - the Ogham letters (G800011A): the HTML rendering writes each as its
      #   code point (X1681 for &beithOg; … X169C for &endOg;).
      CELT_MORE = {
        "ndot" => "ṅ", "Ndot" => "Ṅ",
        "Cmacr" => "C̄", "rmacr" => "r̄", "smacr" => "s̄", "tmacr" => "t̄",
        "aunderdot" => "ạ",
        "ounce" => "℥", "dram" => "ʒ", "scruple" => "℈", "mcr" => "✠",
        "sub2" => "₂", "sub3" => "₃", "sub4" => "₄"
      }.merge(
        { "spaceOg" => 0x1680, "beithOg" => 0x1681, "luisOg" => 0x1682, "fearnOg" => 0x1683, "sailOg" => 0x1684,
          "nionOg" => 0x1685, "uathOg" => 0x1686, "dairOg" => 0x1687, "tinneOg" => 0x1688, "collOg" => 0x1689,
          "muinOg" => 0x168B, "gortOg" => 0x168C, "ngeadalOg" => 0x168D, "straifOg" => 0x168E,
          "ruisOg" => 0x168F, "ailmOg" => 0x1690, "onnOg" => 0x1691, "urOg" => 0x1692, "eadhadhOg" => 0x1693,
          "iodhadhOg" => 0x1694, "eabhadhOg" => 0x1695, "orOg" => 0x1696, "uilleannOg" => 0x1697,
          "ifinOg" => 0x1698, "eamhanchollOg" => 0x1699, "endOg" => 0x169C }
          .transform_values { |codepoint| [codepoint].pack("U") }
      ).freeze

      # ISO 8879 ISOgrk1 (Greek letters) and ISOgrk2 (Greek accented
      # letters), as the W3C XML Entity Definitions for Characters carry
      # them; the HTML renderings of G600005 and L201090 agree (&agr; α,
      # &THgr; Θ).
      ISO_GREEK = {
        "agr" => 0x03B1, "bgr" => 0x03B2, "ggr" => 0x03B3, "dgr" => 0x03B4, "egr" => 0x03B5, "zgr" => 0x03B6,
        "eegr" => 0x03B7, "thgr" => 0x03B8, "igr" => 0x03B9, "kgr" => 0x03BA, "lgr" => 0x03BB, "mgr" => 0x03BC,
        "ngr" => 0x03BD, "xgr" => 0x03BE, "ogr" => 0x03BF, "pgr" => 0x03C0, "rgr" => 0x03C1, "sgr" => 0x03C3,
        "sfgr" => 0x03C2, "tgr" => 0x03C4, "ugr" => 0x03C5, "phgr" => 0x03C6, "khgr" => 0x03C7, "psgr" => 0x03C8,
        "ohgr" => 0x03C9,
        "Agr" => 0x0391, "Bgr" => 0x0392, "Ggr" => 0x0393, "Dgr" => 0x0394, "Egr" => 0x0395, "Zgr" => 0x0396,
        "EEgr" => 0x0397, "THgr" => 0x0398, "Igr" => 0x0399, "Kgr" => 0x039A, "Lgr" => 0x039B, "Mgr" => 0x039C,
        "Ngr" => 0x039D, "Xgr" => 0x039E, "Ogr" => 0x039F, "Pgr" => 0x03A0, "Rgr" => 0x03A1, "Sgr" => 0x03A3,
        "Tgr" => 0x03A4, "Ugr" => 0x03A5, "PHgr" => 0x03A6, "KHgr" => 0x03A7, "PSgr" => 0x03A8, "OHgr" => 0x03A9,
        "aacgr" => 0x03AC, "eacgr" => 0x03AD, "eeacgr" => 0x03AE, "iacgr" => 0x03AF, "idiagr" => 0x0390,
        "idigr" => 0x03CA, "oacgr" => 0x03CC, "uacgr" => 0x03CD, "udiagr" => 0x03B0, "udigr" => 0x03CB,
        "ohacgr" => 0x03CE,
        "Aacgr" => 0x0386, "Eacgr" => 0x0388, "EEacgr" => 0x0389, "Iacgr" => 0x038A, "Idigr" => 0x03AA,
        "Oacgr" => 0x038C, "Uacgr" => 0x038E, "Udigr" => 0x03AB, "OHacgr" => 0x038F
      }.transform_values { |codepoint| [codepoint].pack("U") }.freeze

      # ISO 8879 ISOnum, ISOpub and ISOdia names the HTML4 table lacks (the
      # values of the WHATWG named references, which carry those sets).
      ISO_NUM_PUB_DIA = {
        "excl" => "!", "quest" => "?", "lpar" => "(", "rpar" => ")", "semi" => ";", "plus" => "+",
        "verbar" => "|", "num" => "#", "ast" => "*", "dash" => "‐", "frac13" => "⅓",
        "rsquor" => "’", "rdquor" => "”", "rx" => "℞", "dot" => "˙", "grave" => "`"
      }.freeze

      ENTITIES = CELT.merge(CELT_MORE, ISO_LATIN2, ISO_GREEK, ISO_NUM_PUB_DIA).freeze
      XML_ENTITIES = %w[amp lt gt quot apos].freeze
      COMMENT = /<!--.*?-->/m
      DECLARATION = /\A\s*<\?xml[^>]*\?>/
      DECLARED_ENCODING = /\A\s*<\?xml[^>]*\bencoding\s*=\s*["']([A-Za-z0-9._-]+)["']/
      DOCTYPE = /<!DOCTYPE\s[^\[>]*(?:\[.*?\])?\s*>/m

      Result = Data.define(:header, :units)
      Unit = Data.define(:citation, :text, :annotations)

      # Raw file bytes → a UTF-8 XML string the reader accepts (class note).
      def self.prepare(bytes, path: "(bytes)")
        text = transcode(bytes, path)
        text = text.sub(DECLARATION, "").sub(DOCTYPE, "").delete("\r")
        expand_entities(repair_markup(text, path: path), path: path)
      end

      # Markup slips in single served files, each mended by its exact bytes
      # (the text is untouched: a missing "<", a missing ">", an unclosed
      # tag, a reference without its ";"). Each repair is a literal of that
      # file alone, replaced wherever it occurs; a file without it stays as
      # served and the reader stops on it as before. (Read 2026-12-25 on
      # the files as served.)
      MARKUP_REPAIRS = {
        # <lem>term type= … — the "<" of the term missing, twice.
        "G600009C" => [['<lem>term type="med" lang="la">', '<lem><term type="med" lang="la">']],
        # an m-pn type= … — the "<" of the place name missing.
        "G600030" => [['an m-pn type="city:Babylon">', 'an m-<pn type="city:Babylon">']],
        # a header keyword written "<termGiolla Riabach … </term".
        "G300010" => [["<termGiolla Riabach &Oacute; Cl&eacute;irigh</term\n",
                       "<term>Giolla Riabach &Oacute; Cl&eacute;irigh</term>\n"]],
        # </an</ps> — the ">" of the name part missing, eight times.
        "G100056" => [["<an>Damascenus</an</ps>", "<an>Damascenus</an></ps>"]],
        # <on …>Anglo-Saxons</ON> — the end tag in capitals.
        "E600001-030" => [['<on type="people">Anglo-Saxons</ON>', '<on type="people">Anglo-Saxons</on>']],
        # resp="BF"n="41" — no space between two attributes.
        "G600011" => [['<note type="auth" resp="BF"n="41">', '<note type="auth" resp="BF" n="41">']],
        # mar term type= … — the "<" of the term missing.
        # and a reference without its ";" (&Oacute Conchubhair).
        "G600021" => [['as leor mar term type="med" lang="ga">', 'as leor mar <term type="med" lang="ga">'],
                      ["&Oacute Conchubhair", "&Oacute; Conchubhair"]],
        # date.created="2016-15-10"date.updated= — no space between two
        # attributes of the teiHeader (served under texts/xml/).
        "E670001-001" => [['date.created="2016-15-10"date.updated=', 'date.created="2016-15-10" date.updated=']],
        # the header's <name>…<name>: the end tag written as a start tag.
        "E660001-001" => [["<name>Beatrix F&auml;rber <name>", "<name>Beatrix F&auml;rber </name>"]],
        # sections 1 and 2 of the first text never closed before the next opens.
        "G301004" => [["i m-Br&eacute;fne.</p>\n<div2 type=\"section\" n=\"2\">",
                       "i m-Br&eacute;fne.</p></div2>\n<div2 type=\"section\" n=\"2\">"],
                      ["bli<ex>cht</ex>uib.</q></p>\n<div2 type=\"section\" n=\"3\">",
                       "bli<ex>cht</ex>uib.</q></p></div2>\n<div2 type=\"section\" n=\"3\">"]]
      }.freeze

      def self.repair_markup(text, path:)
        MARKUP_REPAIRS.fetch(File.basename(path.to_s, ".xml"), []).reduce(text) do |out, (from, to)|
          out.gsub(from, to)
        end
      end
      private_class_method :repair_markup

      def self.transcode(bytes, path)
        declared = bytes.b[DECLARED_ENCODING, 1]&.upcase
        case declared
        when nil, "UTF-8", "UTF8" then SourceRead.utf8(bytes, label: "celt: #{path}")
        when "ISO-8859-1", "ISO_8859-1", "LATIN1"
          bytes.b.force_encoding(Encoding::ISO_8859_1).encode(Encoding::UTF_8)
        else raise ParseError, "#{path}: unhandled declared encoding #{declared}"
        end
      end
      private_class_method :transcode

      # Every named reference expanded to its character (the five XML ones
      # stay references). A comment is not text: a reference inside one
      # (CELT parks doubtful characters there, <!--&supa;-->) stays as it is.
      def self.expand_entities(source, path: "(string)")
        source.split(/(#{COMMENT})/o).each_with_index.map do |piece, index|
          index.odd? ? piece : expand_references(piece, path)
        end.join
      end

      def self.expand_references(source, path)
        source.gsub(/&([A-Za-z][A-Za-z0-9]*);/) do |match|
          name = Regexp.last_match(1)
          next match if XML_ENTITIES.include?(name)

          ENTITIES[name] || html4(name) ||
            raise(ParseError, "#{path}: unknown named entity &#{name}; (not CELT, ISO 8879 or HTML4)")
        end
      end
      private_class_method :expand_references

      def self.html4(name)
        codepoint = Nokogiri::HTML4::NamedCharacters[name]
        codepoint && [codepoint].pack("U")
      end
      private_class_method :html4

      # The prepared text's header fields (Header) and body units.
      def read(prepared, path:)
        header = Header.new(prepared).call
        units = extract(StringIO.new(prepared), path: path)
        Result.new(header: header, units: disambiguate_collisions(units))
      end

      private

      def extraction_class = Walker

      def no_passages_message = "no text in <text><body>"

      # The teiHeader fields, from a DOM parse of the header substring.
      class Header
        def initialize(source)
          @source = source
        end

        def call
          start = @source.index("<teiHeader")
          finish = @source.index("</teiHeader>")
          return {} unless start && finish

          root = Nokogiri::XML(@source[start...(finish + "</teiHeader>".length)]).root
          root ? mine(root) : {}
        end

        private

        def mine(root)
          title_stmt = root.at_xpath("fileDesc/titleStmt")
          {
            "title" => flat(title_stmt&.at_xpath("title[@type='uniform']") || title_stmt&.at_xpath("title")),
            "title_original" => flat(title_stmt&.at_xpath("title[@type='original']")),
            "authors" => list(title_stmt&.xpath("author")).grep_v(/\A\[?unknown\]?\z/i),
            "editors" => list(title_stmt&.xpath("editor")).uniq,
            "celt_id" => flat(root.at_xpath("fileDesc/publicationStmt/idno")),
            "availability" => list(root.xpath("fileDesc/publicationStmt/availability")),
            "words" => flat(root.at_xpath("fileDesc/extent/measure[@type='words']")),
            "manuscripts" => manuscripts(root),
            "source_edition" => flat(root.at_xpath("fileDesc/sourceDesc//biblStruct")),
            "sampling" => flat(root.at_xpath("encodingDesc/samplingDecl")),
            "creation" => creation(root.at_xpath("profileDesc/creation")),
            "lang_usage" => lang_usage(root),
            "keywords" => list(root.xpath("profileDesc/textClass/keywords/term"))
          }.reject { |_, value| value.nil? || value == [] || value == {} }
        end

        def manuscripts(root)
          lists = root.xpath("fileDesc/sourceDesc/listBibl")
          lists.select { |bibl| flat(bibl.at_xpath("head")).to_s.match?(/manuscript/i) }
               .flat_map { |bibl| list(bibl.xpath("bibl")) }
        end

        # The creation statement: its prose and its dates as stated —
        # every <dateRange from/to> and every <date> (@value or its text).
        def creation(node)
          return nil unless node

          ranges = node.xpath(".//dateRange").map do |range|
            { "from" => range["from"], "to" => range["to"], "text" => flat(range) }.compact
          end
          dates = node.xpath(".//date").filter_map { |date| presence(date["value"].to_s.strip) || flat(date) }
          { "text" => flat(node), "ranges" => ranges, "dates" => dates }.reject { |_, value| value.nil? || value == [] }
        end

        def lang_usage(root)
          root.xpath("profileDesc/langUsage/language").filter_map do |language|
            id = presence(language["id"].to_s.strip)
            id && { "id" => id, "text" => flat(language) }.compact
          end
        end

        def list(nodes) = Array(nodes).filter_map { |node| flat(node) }

        def flat(node)
          return nil unless node

          presence(Normalize.nfc(node.text.gsub(/[[:space:]]+/, " ").strip))
        end

        def presence(value) = value.nil? || value.empty? ? nil : value
      end

      # The single-pass Reader walk over <text><body> (class note).
      class Walker < StreamingTeiParser::Walker
        BLOCKS = %w[p lg l head closer opener trailer item signed dateline byline argument epigraph salute].freeze
        DIVS = %w[div div0 div1 div2 div3 div4 div5 div6 div7].freeze
        DROPPED = %w[front back fw figure teiHeader].freeze
        NAME_TAGS = { "pn" => "places", "placeName" => "places", "ps" => "persons", "persName" => "persons" }.freeze
        # Whitespace runs collapse — but the Ogham space mark (U+1680, &spaceOg;)
        # is a letter of the script, the stemline drawn between words, and stays.
        SPACE_RUN = /[[:space:]&&[^ ]]+/
        private_constant :BLOCKS, :DIVS, :DROPPED, :NAME_TAGS, :SPACE_RUN

        def initialize(reader:, path:)
          super
          @in_body = false
          @body_depth = nil   # the outer <body>; a nested <text><body> is transparent
          @drop_depth = nil
          @blocks = []        # open blocks: {name:, depth:, buffer:, page:, lang:, names:, notes:, variants:}
          @divs = []          # open divs: {depth:, segment:, blocks:, children:}
          @root_children = 0
          @root_blocks = 0
          @langs = []         # [[depth, lang]]
          @page = nil
          @note = nil         # [depth, buffer]
          @rdg = nil          # [depth, buffer, wit]
          @names = []         # open name tags: [[depth, key, buffer, reg]]
          @units = []
        end

        def call
          @reader.each { |node| process(node) }
          @units
        end

        private

        def start_element(node)
          name = local_name(node)
          push_lang(node)
          if name == "body" && !@in_body
            unless node.empty_element?
              @in_body = true
              @body_depth = node.depth
            end
            return
          end
          return unless @in_body && !dropping?

          return @drop_depth = (node.empty_element? ? nil : node.depth) if DROPPED.include?(name)

          element(node, name)
        end

        def element(node, name)
          if DIVS.include?(name) then open_div(node)
          elsif name == "pb" then @page = presence(node.attribute("n").to_s.strip) || @page
          elsif name == "lb" then append(" ")
          elsif name == "note" then open_note(node)
          elsif name == "rdg" then open_rdg(node)
          elsif NAME_TAGS.key?(name) then open_name(node, NAME_TAGS.fetch(name))
          elsif BLOCKS.include?(name) then open_block(node, name)
          end
        end

        def end_element(node)
          name = local_name(node)
          pop_lang(node)
          return unless @in_body

          if dropping?
            @drop_depth = nil if node.depth == @drop_depth
            return
          end
          close(node, name)
        end

        def close(node, name)
          if name == "body" && node.depth == @body_depth then finish_body
          elsif DIVS.include?(name) then close_div(node)
          elsif name == "note" then close_note(node)
          elsif name == "rdg" then close_rdg(node)
          elsif NAME_TAGS.key?(name) then close_name(node)
          elsif BLOCKS.include?(name) then close_block(node, name)
          end
        end

        def finish_body
          flush_segment(@blocks.pop) until @blocks.empty?
          @in_body = false
        end

        def text_node(node)
          return unless @in_body && !dropping?

          value = node.value.to_s
          return @note[1] << value if @note
          return @rdg[1] << value if @rdg

          @names.each { |entry| entry[2] << value }
          append(value)
        end

        def append(value)
          open_implicit_block if @blocks.empty? && value.match?(/[^[:space:]]/)
          @blocks.last[:buffer] << value unless @blocks.empty?
        end

        # -- languages -----------------------------------------------------------

        def push_lang(node)
          lang = node.attribute("lang").to_s.strip
          @langs << [node.depth, lang] unless lang.empty? || node.empty_element?
        end

        def pop_lang(node)
          @langs.pop if @langs.last && @langs.last.first == node.depth
        end

        def current_lang = @langs.last&.last

        # -- divisions -------------------------------------------------------------

        def open_div(node)
          flush_implicit
          parent = @divs.last
          ordinal = parent ? (parent[:children] += 1) : (@root_children += 1)
          n = node.attribute("n").to_s.strip.gsub(/[^A-Za-z0-9-]+/, "_").gsub(/\A_+|_+\z/, "")
          segment = n.empty? ? ordinal.to_s : n
          div = { depth: node.depth, segment: segment, blocks: 0, children: 0 }
          return if node.empty_element?

          @divs << div
        end

        def close_div(node)
          return unless @divs.last && @divs.last[:depth] == node.depth

          flush_implicit
          @divs.pop
        end

        def next_citation
          path = @divs.map { |div| div[:segment] }
          ordinal = @divs.empty? ? (@root_blocks += 1) : (@divs.last[:blocks] += 1)
          (path + [ordinal.to_s]).join(".")
        end

        # -- blocks ----------------------------------------------------------------

        def open_block(node, name)
          return if node.empty_element?
          return separate_line if name == "l" && @blocks.last && @blocks.last[:name] == "lg"

          flush_implicit
          outer = @blocks.last
          flush_segment(outer) if outer
          @blocks << new_block(name, node.depth)
        end

        # A line inside a stanza: the stanza's lines join " / ".
        def separate_line
          buffer = @blocks.last[:buffer]
          buffer << " / " if buffer.match?(/[^[:space:]]/)
        end

        def close_block(node, name)
          return unless @blocks.last && @blocks.last[:depth] == node.depth && @blocks.last[:name] == name

          flush_segment(@blocks.pop)
        end

        def new_block(name, depth)
          { name: name, depth: depth, buffer: +"", page: @page, lang: current_lang,
            annotations: Hash.new { |hash, key| hash[key] = [] } }
        end

        def open_implicit_block
          @blocks << new_block("implicit", -1)
        end

        def flush_implicit
          return unless @blocks.last && @blocks.last[:name] == "implicit"

          flush_segment(@blocks.pop)
        end

        # Mint the block's text so far as a passage (if any) and reset it, so
        # an outer block resumes empty after an inner one.
        def flush_segment(block)
          text = block[:buffer].gsub(SPACE_RUN, " ").strip.delete_suffix(" /").strip
          annotations = block[:annotations]
          if text.match?(/[^[:space:]]/)
            @units << Unit.new(citation: next_citation, text: text, annotations: shape(block, annotations))
            block[:annotations] = Hash.new { |hash, key| hash[key] = [] }
          end
          block[:buffer] = +""
          block[:page] = @page
          block[:lang] = current_lang
        end

        def shape(block, annotations)
          out = {}
          out["page"] = block[:page] if block[:page]
          out["lang"] = block[:lang] if block[:lang]
          annotations.each { |key, values| out[key] = values unless values.empty? }
          out
        end

        def annotate(key, value)
          target = @blocks.last || (open_implicit_block && @blocks.last)
          target[:annotations][key] << value
        end

        # -- notes, readings, names ------------------------------------------------

        def open_note(node)
          return if node.empty_element? || @note

          @note = [node.depth, +"", presence(node.attribute("n").to_s.strip),
                   presence(node.attribute("type").to_s.strip)]
        end

        def close_note(node)
          return unless @note && node.depth == @note.first

          _, text, n, type = @note
          @note = nil
          text = flatten(text)
          annotate("notes", { "n" => n, "type" => type, "text" => Normalize.nfc(text) }.compact) if text
        end

        def open_rdg(node)
          return if node.empty_element? || @rdg || @note

          @rdg = [node.depth, +"", presence(node.attribute("wit").to_s.strip)]
        end

        def close_rdg(node)
          return unless @rdg && node.depth == @rdg.first

          _, text, wit = @rdg
          @rdg = nil
          annotate("variants", { "wit" => wit, "text" => Normalize.nfc(flatten(text).to_s) }.compact)
        end

        def open_name(node, key)
          return if node.empty_element? || @note || @rdg

          @names << [node.depth, key, +"", presence(node.attribute("reg").to_s.strip)]
        end

        def close_name(node)
          return unless @names.last && @names.last.first == node.depth

          _, key, text, reg = @names.pop
          value = flatten(text)
          annotate(key, { "value" => Normalize.nfc(value), "reg" => reg && Normalize.nfc(reg) }.compact) if value
        end
      end
    end
  end
end
