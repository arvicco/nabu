# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Adapters
    # The marcion-msql family: Marcion's own backup dump of Crum's Coptic
    # Dictionary (cop-3357-8977-3.msql — a MySQL script whose statements
    # end in ";;;***;;;", one per line) read into dictionary entries. The
    # dump carries two tables: `coptwrd` (one row per Crum article) and
    # `coptdrv` (one row per derivative, compound or section header inside
    # an article). Rendering follows Marcion's own display code, read in
    # its sources (ctranslit.cpp CTranslit::to, cwordtemplate.cpp
    # CWordTemplate::formatw, crumresulttree.cpp CCrumResultTree::format).
    #
    # == The form field (`word`)
    #
    # "(S) ouoein (A,sA) oua$^e^$ine (B) ouwini" — groups of dialect sigla
    # in parentheses, each followed by comma-separated forms in Marcion's
    # Latin transliteration, mapped letter for letter onto Coptic by
    # COPTIC (CTranslit::lat → CTranslit::copt). Inside a form:
    #   $^x^$          an optional letter, shown "(ⲉ)"
    #   **/*/***/…     state and number labels before a form (FORM_LABELS,
    #                  formatw's table: imperative, plural, male …)
    #   ^^ / ^^^ / ^   Crum's dash for the headword, his "c" (with), and
    #                  "p c" (the conjunctive participle)
    #   = + -          the pronominal state, the qualitative, the
    #                  construct state — printed ⸗ (U+2E17, the CCL and
    #                  Coptic Scriptorium convention), † (Crum's own sign
    #                  for the qualitative) and "-"
    #   x. / ..xy.     Crum's abbreviation of the article's headword
    #                  (Marcion brackets it); kept as Crum prints it, "ⲁ."
    #   *^…^*          a note: kept as a parenthesis; when it holds an
    #                  <a href="ext …">Ext</a> link (Marcion's pointers into
    #                  its own Nag Hammadi library) it is dropped and counted.
    # A row with no sigla inherits its article's dialects: Crum omits them,
    # and the entry claims none.
    #
    # == The meaning field (`en`)
    #
    # "|"-separated segments; a leading "$" / "$$" marks the sense level;
    # [[…]] is Greek in Marcion's transliteration (GREEK), […] Coptic,
    # {…} a bold label (intr:, tr:, qual:), /*…*/ and /$…$/ Crum's
    # parentheses and brackets; "/$gk: [[…]]$/" is the Greek equivalent
    # Crum gives, kept in the sense line as "[gk: …]".
    class MarcionCrumParser
      LANGUAGE = "cop"

      # CTranslit::lat → CTranslit::copt (Marcion's dictionary transliteration).
      COPTIC = "abgdezhqiklmnjoprstufxcwSFHKQJGT".chars.zip("ⲁⲃⲅⲇⲉⲍⲏⲑⲓⲕⲗⲙⲛⲝⲟⲡⲣⲥⲧⲩⲫⲭⲯⲱϣϥϩϧⳉϫϭϯ".chars).to_h.freeze

      # CTranslit::tr_llg_cs → tr_glg_cs (the Greek transliteration, both cases).
      GREEK_LATIN = "aAbBgGdDeEzZhHqQiIkKlLmMnNjJoOpPrRsStTuUfFxXcCwW"
      GREEK = GREEK_LATIN.chars.zip("αΑβΒγΓδΔεΕζΖηΗθΘιΙκΚλΛμΜνΝξΞοΟπΠρΡσΣτΤυΥφΦχΧψΨωΩ".chars).to_h.freeze

      # formatw's label table, longest marker first (its own replace order).
      FORM_LABELS = [
        ["***$", "noun male/female"], ["$**", "neg"], ["$*", "(nn)"], ["**$", "noun female"],
        ["*$", "noun male"], ["*****", "noun"], ["****", "female"], ["***", "male"],
        ["**", "imperative"], ["*", "plural"]
      ].freeze

      # CTranslit::init's word classes (the `type` column).
      WORD_CLASSES = {
        1 => "noun male", 2 => "verb", 3 => "noun", 4 => "noun female", 5 => "pronoun", 6 => "adjective",
        7 => "adverb", 8 => "plural", 9 => "preposition", 10 => "numeral male", 11 => "numeral female",
        13 => "numeral", 14 => "interrogative pronoun", 15 => "interrogative adverb", 16 => "conjunction",
        17 => "particle", 18 => "interjection", 20 => "personal pronoun", 21 => "verbal prefix",
        22 => "noun male/female", 23 => "interrogative particle", 24 => "numeral male/female"
      }.freeze
      HEADER_TYPE = 99

      # ctranslit.cpp's quality table (the `quality` column of coptwrd):
      # Marcion's editorial completeness of the article.
      QUALITY = { 0 => "weak", 1 => "full", 2 => "word and derivations", 3 => "word", 4 => "word alone",
                  5 => "advanced", 6 => "complete", 7 => "complete+", 8 => "complete++",
                  9 => "complete+cz" }.freeze

      # Crum's sigla (crumresulttree.cpp CWItem::parseText) onto the
      # registry's Coptic nodes. Sa/Sf are Sahidic with Akhmimic/Fayyumic
      # colouring, sA is Subakhmimic (Crum's A2, now Lycopolitan), Fb
      # Fayyumic with Bohairic colouring; NH marks forms Marcion adds from
      # the Nag Hammadi codices — a corpus, not a dialect, so no node.
      DIALECT_LECTS = {
        "S" => "cop/sah", "Sa" => "cop/sah", "Sf" => "cop/sah", "A" => "cop/akh", "sA" => "cop/lyc",
        "B" => "cop/boh", "F" => "cop/fay", "Fb" => "cop/fay", "O" => "cop:old"
      }.freeze

      Row = Data.define(:table, :fields)
      # +raw+ keeps the transliteration for the abbreviation expansion.
      Form = Data.define(:label, :text, :raw)
      Group = Data.define(:sigla, :forms, :note)

      STATEMENT = /\Ainsert into `(\w+)` \(([^)]*)\) values \((.*)\);;;\*\*\*;;;\z/
      VALUE = /'((?:[^'\\]|\\.)*)'|(-?\d+)/
      LINK_NOTE = /<a\s+href=/i

      attr_reader :census

      def initialize
        @census = Hash.new(0)
      end

      # Every insert statement of +text+ as a Row (the DDL lines are skipped;
      # any other line is a format change, loudly).
      def rows(text)
        text.each_line.filter_map do |line|
          line = line.chomp
          next if line.empty? || ddl?(line)

          match = STATEMENT.match(line) or raise Nabu::ParseError,
                                                 "marcion-crum: unrecognized dump line #{line[0, 80].inspect}"
          names = match[2].delete("`").split(",")
          values = match[3].scan(VALUE).map { |quoted, number| quoted ? unescape(quoted) : Integer(number, 10) }
          unless values.size == names.size
            raise Nabu::ParseError, "marcion-crum: #{match[1]} row has #{values.size} values for #{names.size} columns"
          end

          Row.new(table: match[1], fields: names.zip(values).to_h)
        end
      end

      # The form field as dialect groups.
      def groups(word)
        notes = []
        text = word.gsub(/\*\^(.*?)\^\*/m) do
          note = Regexp.last_match(1)
          if note.match?(LINK_NOTE)
            @census[:nh_links] += 1
            ""
          else
            notes << note.strip
            " \uE000#{notes.size - 1}\uE000 "
          end
        end
        chunks = text.strip.split(/(?=\()/)
        chunks.filter_map { |chunk| group(chunk, notes) }
      end

      # One form (Marcion transliteration, no sigla) rendered as Crum prints it.
      def coptic(form)
        text = form.gsub("*+", "+")
        out = +""
        text.each_char { |c| out << COPTIC.fetch(c, c) }
        out = out.gsub("$^", "(").gsub("^$", ")")
        out = out.gsub(/(?<!\.)\.\.(?=[^\s.])/, "")
        out = out.gsub("^^^", "c ").gsub("^^", "―").gsub("^", "p c ")
        out = out.gsub("$$", "(?)").gsub("$", " &c")
        out = out.tr("=+", "⸗†")
        Normalize.nfc(out.squeeze(" ").strip)
      end

      # The lookup form of a derivative: Crum's abbreviation of the
      # article's headword expanded when the headword begins with the
      # abbreviated letters — "..ou." (Marcion's marked abbreviation) or a
      # free-standing "a." ("ⲉⲣ ⲁ." → "ⲉⲣ ⲁⲓⲁⲓ"); Crum's dash inside a
      # compound ("ⲙⲉⲧ―") is the headword too; "&c" drops; anything else stays.
      def lookup(raw, headword)
        stem = headword.delete("()⸗†-").sub(/\s.*/, "")
        return "" if raw.strip.empty?

        expanded = raw.gsub(/\$\^(.*?)\^\$/, '\1').gsub(/(?<!\^)\^\^(?!\^)/, stem).delete("$")
        expanded = expanded.gsub(/\.\.([^\s.]+)\./) { expansion(Regexp.last_match(1), stem) || Regexp.last_match(1) }
        expanded = expanded.gsub(/(\p{L}+)\./) { abbreviation(Regexp.last_match(1), stem) || Regexp.last_match(0) }
        coptic(expanded)
      end

      def greek(text)
        out = +""
        text.each_char { |c| out << GREEK.fetch(c, c) }
        out = out.gsub(/σ(?=[^\p{L}]|\z)/, "ς")
        Normalize.nfc(out)
      end

      # The meaning field as display lines (sense level by indent).
      def meaning_lines(text)
        text.split("|").filter_map do |segment|
          segment = segment.strip
          next if segment.empty?

          level = segment[/\A\$+/].to_s.size
          line = render_meaning(segment.sub(/\A\$+\s*/, ""))
          next if line.empty?

          "#{'  ' * level}#{line}"
        end
      end

      # The first sense as a short gloss: the first meaning line that is
      # more than a bold label, its Greek equivalent and Crum's
      # parenthetical comments dropped.
      def gloss(text)
        meaning_lines(text).each do |line|
          plain = line.strip.sub(/\A[^\s:]+:\s*/, "").gsub(/\[gk:[^\]]*\]/, "")
          plain = plain.gsub(/\([^()]*\)/, "") while plain.match?(/\([^()]*\)/)
          plain = plain.delete("()")
          plain = plain.sub(/\A[^\[]*\]/, "").sub(/\[[^\]]*\z/, "") # a Greek list the "|" split cut open
          plain = plain.gsub(/\s+/, " ").gsub(/\s+([,;:])/, '\1').strip.sub(/\A[,;:]\s*/, "").sub(/[,;:]\z/, "")
          return plain unless plain.empty? || line.strip.match?(/\A[^\s]+:\z/)
        end
        nil
      end

      # The `gr` column as a list of Greek words.
      def greek_list(text)
        text.to_s.split(",").map { |w| greek(w.strip) }.reject(&:empty?)
      end

      # The search key: the form with Crum's markers and optional-letter
      # brackets dropped (the CCL fold contract: "-" and "⸗" stripped first).
      def self.fold(form)
        key = form.to_s.gsub("&c", "").delete("()[]⸗†.?―-").gsub(/\s+/, " ").strip
        folded = Normalize.search_form(Normalize.nfc(key), language: LANGUAGE).strip
        folded.empty? ? nil : folded
      end

      private

      # The Coptic stem when it begins with the (transliterated) letters.
      def expansion(letters, stem)
        coptic_letters = letters.each_char.map { |c| COPTIC.fetch(c, c) }.join
        stem.start_with?(coptic_letters) ? stem : nil
      end

      # Every "x." in a form is Crum's abbreviation (formatw brackets them
      # all): the abbreviated letters close the token, after any compound
      # prefix ("ⲣⲉϥⲥ." = ⲣⲉϥ + ⲥ(ⲱⲧⲉ)). The longest tail of the token
      # that begins the stem is the abbreviation; none → nil.
      def abbreviation(letters, stem)
        token = letters.each_char.map { |c| COPTIC.fetch(c, c) }.join
        (0...token.size).each do |i|
          return token[0...i] + stem if stem.start_with?(token[i..])
        end
        nil
      end

      def ddl?(line)
        line.start_with?("drop table", "CREATE TABLE", "  ", ")")
      end

      def unescape(text)
        text.gsub(/\\(.)/m) do
          { "n" => "\n", "t" => "\t", "0" => "\u0000", "r" => "\r" }.fetch(Regexp.last_match(1), Regexp.last_match(1))
        end
      end

      def group(chunk, notes)
        sigla = []
        rest = chunk.strip
        if (m = rest.match(/\A\(([^)]*)\)/))
          sigla = m[1].split(",").map(&:strip).reject(&:empty?)
          rest = m.post_match.strip
        end
        note = nil
        rest = rest.gsub(/\uE000(\d+)\uE000/) do
          note = [note, notes.fetch(Regexp.last_match(1).to_i)].compact.join("; ")
          ""
        end.strip
        forms = rest.split(",").map(&:strip).reject(&:empty?).map { |raw| form(raw) }
        return nil if sigla.empty? && forms.empty? && note.nil?

        Group.new(sigla: sigla, forms: forms, note: note)
      end

      def form(raw)
        label, marker = FORM_LABELS.find { |m, _| raw.start_with?(m) }&.then { |m, l| [l, m] }
        if marker.nil? && raw.match?(/\A\^(?!\^)/)
          label = "p c"
          marker = "^"
        end
        text = marker ? raw.delete_prefix(marker) : raw
        Form.new(label: label, text: coptic(text), raw: text)
      end

      def render_meaning(segment)
        line = segment.gsub(/\[\[(.*?)\]\]/) { greek(Regexp.last_match(1)) }
        line = line.gsub(/\[([^\[\]]*)\]/) { "[#{coptic_meaning(Regexp.last_match(1))}]" }
        line = line.gsub("^+", "✠").delete("{}")
        line = line.gsub("/*", "(").gsub("*/", ")").gsub("/$", "[").gsub("$/", "]").gsub("$", "―")
        Normalize.nfc(line.gsub(/\s+/, " ").strip)
      end

      # A Coptic word cited inside a meaning ([ke-], [mmo=]): letters only,
      # Crum's state signs as in forms.
      def coptic_meaning(text)
        return text if text.start_with?("gk:")

        out = +""
        text.each_char { |c| out << COPTIC.fetch(c, c) }
        out.tr("=+", "⸗†")
      end
    end
  end
end
