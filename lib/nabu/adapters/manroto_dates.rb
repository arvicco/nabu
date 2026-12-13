# frozen_string_literal: true

module Nabu
  module Adapters
    # The dates of the Manbun rōtō's records (the manroto source), read from
    # each record's OPENING CLAUSE — the text after "# " up to the first
    # comma or semicolon, where the archive states when a record happened:
    #
    #   "SUWAYAN BONIO ANIYA"                     a sexagenary year (戊申)
    #   "SURE HAN I SUCUNGGA ANIYA"               a regnal year (Tiancong 1)
    #   "SOHON HONIN ANIYA ANIYA BIYAI ICE JUWE DE"   year, month 1, day 2
    #   "ANAGAN I … BIYA"                         a leap month
    #   "ORIN JAKŪN DE"                           a day alone (the 28th)
    #
    # Only what the clause states is minted (#entry): most records name the
    # day alone and leave month and year to the records before them. A
    # mention later in a record (a letter's own date line, a retrospective
    # "in the third year") is not the record's date and is not read.
    #
    # Years convert to the Gregorian year in which the Manchu (lunisolar)
    # year BEGINS: the sexagenary cycle through the 1600–1659 window (the
    # archive's whole span sits inside one cycle and a half of it), the
    # reign years from Tianming 1 = 1616, Tiancong 1 = 1627, Chongde 1 =
    # 1636. Months and days stay in the Manchu calendar — converting them
    # needs a lunisolar table the house does not carry — so a record of the
    # eleventh or twelfth month can fall in January–February of the next
    # Gregorian year: declared coarse.
    module ManrotoDates
      STEMS = %w[NIOWANGGIYAN NIOHON FULGIYAN FULAHŪN SUWAYAN SOHON ŠANGGIYAN ŠAHŪN SAHALIYAN SAHAHŪN].freeze
      BRANCHES = %w[SINGGERI IHAN TASHA GŪLMAHŪN MUDURI MEIHE MORIN HONIN BONIO COKO INDAHŪN ULGIYAN].freeze
      ORDINALS = %w[SUCUNGGA JAI ILACI DUICI SUNJACI NINGGUCI NADACI JAKŪCI UYUCI JUWANCI].freeze
      ERAS = { "ABKAI FULINGGA" => ["Tianming", 1616], "SURE HAN" => ["Tiancong", 1627],
               "WESIHUN ERDEMUNGGE" => ["Chongde", 1636] }.freeze
      MONTHS = %w[ANIYA JUWE ILAN DUIN SUNJA NINGGUN NADAN JAKŪN UYUN JUWAN OMŠON JORGON].freeze
      UNITS = %w[EMU JUWE ILAN DUIN SUNJA NINGGUN NADAN JAKŪN UYUN].freeze

      CYCLE_YEAR = /(?<![A-ZŪŠŽ])(#{STEMS.join('|')}) (#{BRANCHES.join('|')})(?: ANIYA)/
      ERA_YEAR = /(#{ERAS.keys.join('|')}) I (#{ORDINALS.join('|')})(?= [A-ZŪŠŽ ]*ANIYA)/
      MONTH = /(?<![A-ZŪŠŽ])(ANAGAN I )?(#{MONTHS.join('|')}) BIYA/
      DAY_PATTERNS = [
        [/(?<![A-ZŪŠŽ])ICE (#{UNITS.join('|')}|JUWAN)(?![A-ZŪŠŽ])/, ->(m) { day_unit(m[1]) || 10 }],
        [/(?<![A-ZŪŠŽ])ICE INENGGI/, ->(_) { 1 }],
        [/(?<![A-ZŪŠŽ])(JUWAN|ORIN) (#{UNITS.join('|')})(?![A-ZŪŠŽ])/,
         ->(m) { (m[1] == "JUWAN" ? 10 : 20) + day_unit(m[2]) }],
        [/(?<![A-ZŪŠŽ])TOFOHON(?![A-ZŪŠŽ])/, ->(_) { 15 }],
        [/(?<![A-ZŪŠŽ])(JUWAN|ORIN|GŪSIN)(?= (?:DE|INENGGI)(?![A-ZŪŠŽ]))/,
         ->(m) { { "JUWAN" => 10, "ORIN" => 20, "GŪSIN" => 30 }.fetch(m[1]) }]
      ].freeze

      PAGE_TURN = %r{\s\d+/\d+(?=\s|\z)}

      module_function

      # The record's stated date as a Hash, or nil when its opening clause
      # states none: "raw" (the clause), and whichever of "year"
      # (Gregorian), "cycle" ("SUWAYAN BONIO"), "era" ("Tiancong 1"),
      # "month", "leap" and "day" it names.
      def entry(text)
        clause = opening(text)
        found = {}
        year_parts(clause, found)
        rest = month_part(clause, found)
        day_part(rest, found)
        return nil if found.empty?

        { "raw" => clause }.merge(found)
      end

      # The record's text up to the first comma or semicolon, lines joined,
      # page-turn marks out.
      def opening(text)
        text.tr("\n", " ").gsub(PAGE_TURN, "").split(/[,;]/, 2).first.to_s.strip
      end

      # 0..59 position of a stem/branch pair, nil when the parities differ.
      def cycle_index(stem, branch)
        s = STEMS.index(stem)
        b = BRANCHES.index(branch)
        return nil unless s && b && s.even? == b.even?

        (0..59).find { |i| i % 10 == s && i % 12 == b }
      end

      # The Gregorian year (1600–1659 window) a sexagenary pair names.
      def cycle_year(stem, branch)
        index = cycle_index(stem, branch) or return nil
        year = 1564 + index # 1564 is a jiazi year (甲子)
        year < 1600 ? year + 60 : year
      end

      def day_unit(word)
        index = UNITS.index(word)
        index && (index + 1)
      end

      def year_parts(clause, found)
        if (match = clause.match(ERA_YEAR))
          name, start = ERAS.fetch(match[1])
          number = ORDINALS.index(match[2]) + 1
          found["era"] = "#{name} #{number}"
          found["year"] = start + number - 1
        end
        match = clause.match(CYCLE_YEAR) or return
        year = cycle_year(match[1], match[2]) or return
        found["cycle"] = "#{match[1]} #{match[2]}"
        found["year"] ||= year
      end

      # Mints the month; returns the clause after it (or the whole clause),
      # where the day is looked for.
      def month_part(clause, found)
        match = clause.match(MONTH) or return clause.sub(CYCLE_YEAR, "")
        found["month"] = MONTHS.index(match[2]) + 1
        found["leap"] = true if match[1]
        match.post_match
      end

      def day_part(rest, found)
        DAY_PATTERNS.find do |pattern, value|
          match = rest.match(pattern) or next false
          found["day"] = value.call(match)
        end
      end
    end
  end
end
