# frozen_string_literal: true

module Nabu
  # A per-block grammar over the Unicode character names and the code
  # charts' aliases (NamesList.txt "= " lines), both held in canonical/ucd:
  # many historic blocks write a sign's number, its sound value or its
  # traditional name into the character name itself — LINEAR B SYLLABLE
  # B008 A, UGARITIC LETTER ALPA, RUNIC LETTER FEHU FEOH FE F, OLD TURKIC
  # LETTER ORKHON AEB, ANATOLIAN HIEROGLYPH A001 (= ego) — and this module
  # reads them back out as card fields, each with its source named.
  #
  # Pure: a name and its chart aliases in, Field rows out; no file is read.
  # A name no rule knows gives no field. A rule reads only what the name
  # states: where the name's shape leaves a part unclear (a multi-word
  # Hebrew presentation form, a Carian sign label) it gives nothing rather
  # than a guess.
  module SignNameGrammar
    Field = Data.define(:label, :value, :source)

    NAME = "Unicode character name"
    CHARTS = "Unicode code charts"

    # Alphabets whose names carry the letter's traditional name (Phoenician
    # ALF, Gothic AHSA, Ogham BEITH, Georgian AN, Glagolitic AZU …).
    LETTER_NAME_SCRIPTS = [
      "PHOENICIAN", "UGARITIC", "GOTHIC", "OGHAM", "GEORGIAN", "GEORGIAN MTAVRULI", "ARMENIAN",
      "COPTIC", "GLAGOLITIC", "OLD SOUTH ARABIAN", "OLD NORTH ARABIAN", "IMPERIAL ARAMAIC", "SAMARITAN",
      "SYRIAC", "HEBREW", "MANDAIC", "PALMYRENE", "NABATAEAN", "HATRAN", "ELYMAIC", "MANICHAEAN",
      "SOGDIAN", "OLD SOGDIAN", "INSCRIPTIONAL PARTHIAN", "INSCRIPTIONAL PAHLAVI", "PSALTER PAHLAVI",
      "CHORASMIAN", "OLD ITALIC"
    ].freeze
    # Alphabets whose names carry the scholarly transliteration.
    TRANSLITERATION_SCRIPTS = %w[LYCIAN LYDIAN AVESTAN].freeze
    # Abugidas and the Meroitic scripts: the name carries the sound value.
    VALUE_SCRIPTS = ["BRAHMI", "KHAROSHTHI", "MEROITIC HIEROGLYPHIC", "MEROITIC CURSIVE"].freeze
    # Letters named by their numeral use, not a letter name.
    NUMERAL_TAILS = %w[NINETY].freeze

    def self.alternation(list) = list.sort_by { |item| -item.size }.map { |item| Regexp.escape(item) }.join("|")

    LINEAR_B = /\ALINEAR B (SYLLABLE|SYMBOL|IDEOGRAM|MONOGRAM) (?:(VESSEL) )?(B\d{3}[FM]?)(?: (.+))?\z/
    LINEAR_A = /\ALINEAR A SIGN ((?:AB|A)\d{3}[A-Z]?(?:-[A-Z0-9]+)?)(?: ([A-Z0-9]+))?\z/
    CYPRO_MINOAN = /\ACYPRO-MINOAN SIGN (CM\d{3}[A-Z]?)\z/
    CYPRIOT = /\ACYPRIOT SYLLABLE ([A-Z]+)\z/
    OLD_PERSIAN = /\AOLD PERSIAN SIGN ([A-Z-]+\d?)\z/
    ANATOLIAN = /\AANATOLIAN HIEROGLYPH A(\d{3})([A-Z]?)(?: (.+))?\z/
    OLD_TURKIC = /\AOLD TURKIC LETTER (ORKHON|YENISEI) ([A-Z]+)\z/
    OLD_HUNGARIAN = /\AOLD HUNGARIAN (?:CAPITAL|SMALL) LETTER (.+)\z/
    RUNIC = /\ARUNIC LETTER (.+)\z/
    LETTER_NAME = /\A(#{alternation(LETTER_NAME_SCRIPTS)}) (?:(?:CAPITAL|SMALL) )?LETTER (.+)\z/
    TRANSLITERATION = /\A(#{alternation(TRANSLITERATION_SCRIPTS)}) LETTER ([A-Z0-9]+)\z/
    VALUE_LETTER = /\A(#{alternation(VALUE_SCRIPTS)}) LETTER ([A-Z]+)\z/

    LINEAR_B_CLASSES = {
      "SYLLABLE" => "syllabogram", "SYMBOL" => "syllabogram without an agreed value",
      "IDEOGRAM" => "ideogram", "MONOGRAM" => "monogram"
    }.freeze

    # Old Turkic: the vowel letters, and the vowel the consonant letter's
    # name opens with — the vowels it is written beside.
    TURKIC_VOWELS = %w[A AE I E O OE].freeze
    TURKIC_CONTEXT = [
      ["AE", "front (ä, e)"], ["OE", "rounded front (ö, ü)"], ["A", "back (a, ı)"],
      ["O", "rounded back (o, u)"], ["I", "with i, ı"], ["E", "either (front or back)"]
    ].freeze

    # Rune names of two letters (Anglo-Saxon ūr, ȳr, ōs, āc, īs, eh; Norse ár, fé):
    # names, not sound values.
    RUNE_SHORT_NAMES = %w[UR YR OS AC IS EH AR FE].freeze
    RUNE_FORMS = { "LONG-BRANCH-" => "long-branch", "SHORT-TWIG-" => "short-twig", "DOTTED-" => "dotted",
                   "OPEN-" => "open", "ICELANDIC-" => "Icelandic", "FRANKS CASKET " => "Franks Casket" }.freeze

    module_function

    # The fields a sign's Unicode +name+ and its chart +aliases+ give.
    def fields(name, aliases: [])
      name = name.to_s
      case name
      when LINEAR_B then linear_b(*Regexp.last_match.captures)
      when LINEAR_A then linear_a(*Regexp.last_match.captures)
      when CYPRO_MINOAN then [field("Cypro-Minoan sign number", Regexp.last_match(1))]
      when CYPRIOT then [field("sound value", Regexp.last_match(1).downcase)]
      when OLD_PERSIAN then old_persian(Regexp.last_match(1))
      when ANATOLIAN then anatolian(*Regexp.last_match.captures, aliases)
      when OLD_TURKIC then old_turkic(*Regexp.last_match.captures)
      when OLD_HUNGARIAN then old_hungarian(Regexp.last_match(1), aliases)
      when RUNIC then runic(Regexp.last_match(1))
      when LETTER_NAME then letter_name(Regexp.last_match(2))
      when TRANSLITERATION then [field("transliteration", Regexp.last_match(2).downcase)]
      when VALUE_LETTER then [field("sound value", Regexp.last_match(2).downcase)]
      else []
      end
    end

    def field(label, value, source = NAME) = Field.new(label: label, value: value, source: source)

    def linear_b(klass, vessel, number, tail)
      rows = [field("Bennett number", number), field("sign class", LINEAR_B_CLASSES.fetch(klass))]
      case klass
      when "SYLLABLE" then rows << field("sound value", tail.downcase) if tail
      when "IDEOGRAM"
        sense = [vessel, tail].compact.join(" ").downcase
        rows << field("sense", sense) unless sense.empty?
      when "MONOGRAM" then rows << field("monogram of", tail.downcase) if tail
      end
      rows
    end

    # The number is GORILA's, whole (A400-VAS, A709-2). A plain AB number
    # is a sign Linear A shares with Linear B under the same Bennett
    # number; the A7xx fraction signs carry their letter label after it.
    def linear_a(number, label)
      rows = [field("GORILA number", number)]
      rows << field("shared with Linear B as", "B#{number.delete_prefix('AB')}") if number.match?(/\AAB\d{3}\z/)
      rows << field("fraction sign", label) if label
      rows
    end

    # Short names are syllables (A, KA, THA); long ones are the five
    # logograms (AURAMAZDAA, XSHAAYATHIYA, DAHYAAUSH, BAGA, BUUMISH) and
    # their variants (-2, -HA).
    def old_persian(tail)
      return [field("sound value", tail.downcase)] if tail.size <= 3

      [field("logogram", tail.downcase)]
    end

    # The A-numbers are Laroche's sign numbers (a letter suffix marks a
    # sign added beside one); the charts' aliases give the conventional
    # logogram name (Latin, written in capitals) or "syllabic …" value.
    def anatolian(number, suffix, tail, aliases)
      rows = [field("Laroche number", "L. #{number.to_i}#{suffix.downcase}")]
      rows << field("sound value", tail.downcase) if tail
      aliases.each do |text|
        rows << if (value = text[/\Asyllabic (.+)\z/, 1])
                  field("syllabic value", value, CHARTS)
                else
                  field("logogram name", text.upcase, CHARTS)
                end
      end
      rows
    end

    def old_turkic(variety, letter)
      rows = [field("variety", variety == "ORKHON" ? "Orkhon" : "Yenisei")]
      return rows << field("vowel", letter.downcase) if TURKIC_VOWELS.include?(letter)

      if letter == "BASH"
        rows << field("letter name", "bash")
        return rows
      end
      opener, context = TURKIC_CONTEXT.find { |(prefix, _)| letter.start_with?(prefix) }
      return rows unless opener

      rows << field("consonant", letter.delete_prefix(opener).downcase)
      rows << field("vowel class", context)
    end

    def old_hungarian(tail, aliases)
      rows = [field("letter name", tail.downcase)]
      value = aliases.find { |text| text.match?(/\A\p{L}{1,3}\z/) }
      value ||= tail if %w[A E I O U].include?(tail)
      rows << field("sound value", value.downcase, value == tail ? NAME : CHARTS) if value
      rows
    end

    # RUNIC LETTER FEHU FEOH FE F: the rune's names in the traditions
    # Unicode lists (Common Germanic, Anglo-Saxon, Norse), then a final
    # single letter that is its sound value; a form word (long-branch,
    # short-twig, dotted …) names the variant.
    def runic(tail)
      rows = []
      RUNE_FORMS.each do |prefix, form|
        next unless tail.start_with?(prefix)

        rows << field("form", form)
        tail = tail.delete_prefix(prefix)
        break
      end
      tokens = tail.split
      value = tokens.pop if tokens.size > 1 && tokens.last.size == 1
      value ||= tokens.pop if tokens.size == 1 && tokens.first.size == 1
      names = tokens.select { |token| token.size >= 3 || RUNE_SHORT_NAMES.include?(token) }
      rows << field("rune names", names.map(&:downcase).join(" · ")) if names.any?
      rows << field("sound value", value.downcase) if value
      rows
    end

    def letter_name(tail)
      tokens = tail.split
      return [] if tokens.size > 2 || NUMERAL_TAILS.include?(tail)
      if tokens.first == "FINAL" && tokens.size == 2
        return [field("letter name", tokens.last.downcase), field("form", "final")]
      end
      return [] unless tokens.one?

      [field("letter name", tail.downcase)]
    end
  end
end
