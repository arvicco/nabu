# frozen_string_literal: true

module Nabu
  module Adapters
    # The readings of one Field unit, told apart by their sigla.
    #
    # Field prints a unit as running text: "Ο΄. ἡ δὲ γῆ ἦν ἀόρατος …
    # ’Α. ἡ δὲ γῆ ἦν κένωμα καὶ οὐθέν. Σ. … Θ. …". This class finds the
    # sigla by a CLOSED table (the forms counted over all 39 books of the
    # 1.1.0 release, 2026-12-28) and cuts the unit into readings at every
    # siglum group standing outside parentheses. A group is one siglum or
    # several joined by spaces, commas or καὶ ("Ἀ. Σ. Θ.", "Ὁ Ἑβραῖος καὶ
    # ὁ Σύρος"): one reading, several translators. A siglum inside
    # parentheses ("ἐν ἀρχῇ (Σ. Θ. ἐν ἀρχῇ)") is a sub-reading: it counts
    # for the unit's translators but stays inside the enclosing reading.
    # Text before the first siglum (a page's continuation, an auctarium
    # line) is a reading with no siglum.
    #
    # The cut is a reading aid over a machine transcription, never an
    # edition: a siglum the transcription garbled is not found, and the
    # unit's text as printed always rides beside the readings.
    class FieldHexaplaReadings
      PRIME = "[΄ʹʹ'’]"
      APOS = "[‘’'ʼ]"

      # [name, pattern] — longest forms first; the name is the facet value.
      SIGLA = [
        ["LXX", "Οἱ\\sΟ#{PRIME}\\.?"],
        ["the Three", "Οἱ\\sΓ#{PRIME}?\\.?"],
        ["the others", "Οἱ\\s(?:λοιποί|λοιποὶ|ἄλλοι(?:\\sἑρμηνευταί)?|ἕτεροι)"],
        ["all", "Οἱ\\sπάντες"],
        ["the Hebrew", "(?:Ὁ|#{APOS}Ο)\\s(?:Ἑ|#{APOS}Ε)βραῖος|Τὸ\\s(?:Ἑβραϊκ[όὸ]ν|Ἑβρ\\.)|#{APOS}Εβρ\\.|Ἑβρ\\."],
        ["the Syrian", "(?:Ὁ|#{APOS}Ο)\\sΣύρος"],
        ["the Samaritan", "Τὸ\\sΣαμαρειτικ[όὸ]ν"],
        ["another", "Ἄλλος"],
        ["the others", "Ἄλλοι"],
        ["other copies", "Alia\\sexempl\\."],
        ["LXX", "Ο#{PRIME}\\.?"],
        ["Aquila", "Ἀ\\.|#{APOS}Α\\."],
        ["Symmachus", "Σ\\."],
        ["Theodotion", "Θ\\."],
        ["Quinta", "Ε#{PRIME}\\.?"],
        ["Sexta", "[Ϛς]#{PRIME}\\.?"],
        ["Septima", "Ζ#{PRIME}\\.?"]
      ].freeze

      # Lower-case forms that continue a group after καὶ ("Ὁ Ἑβραῖος καὶ
      # ὁ Σύρος", "Τὸ Ἑβραϊκὸν καὶ οἱ λοιποί"); alone they are prose.
      CONTINUATIONS = [
        ["the Syrian", "ὁ\\sΣύρος"],
        ["the Hebrew", "ὁ\\sἙβραῖος|τὸ\\sἙβραϊκ[όὸ]ν"],
        ["the others", "οἱ\\s(?:λοιποί|λοιποὶ|ἄλλοι)"],
        ["the Three", "οἱ\\sΓ#{PRIME}"],
        ["the Samaritan", "τὸ\\sΣαμαρειτικ[όὸ]ν"]
      ].freeze

      TABLE = (SIGLA.map { |name, pattern| [name, pattern, false] } +
               CONTINUATIONS.map { |name, pattern| [name, pattern, true] }).freeze

      # A siglum starts the text or follows a space or an opening bracket,
      # and ends at a space, punctuation, a closing bracket or the end.
      PATTERN = Regexp.new(
        "(?<![^\\s(\\[])(?:#{TABLE.each_with_index.map { |(_, pattern, _), i| "(?<s#{i}>#{pattern})" }.join('|')})" \
        "(?=[\\s.,·:;)\\]^]|\\z|(?<=\\.))"
      )

      GROUP_GAP = /\A[\s,]*\z/
      CONTINUATION_GAP = /\A[\s,]*καὶ\s*\z/

      Hit = Data.define(:name, :form, :from, :to, :depth, :continuation)

      def initialize(text)
        @text = text
      end

      # Every translator named in the unit, at any depth (sorted, unique).
      def translators = hits.map(&:name).uniq.sort

      # [{"sigla" => [...], "translators" => [...], "text" => "..."}] in
      # print order; a leading reading with no siglum carries empty lists.
      def readings
        groups = top_level_groups
        out = []
        lead = @text[0...(groups.first&.first&.from || @text.size)].strip
        out << reading([], lead) unless lead.empty?
        groups.each_with_index do |group, index|
          stop = groups[index + 1]&.first&.from || @text.size
          out << reading(group, @text[group.last.to...stop].strip)
        end
        out
      end

      private

      def reading(group, text)
        { "sigla" => group.map(&:form), "translators" => group.map(&:name).uniq, "text" => text.sub(/\A[·:]\s*/, "") }
      end

      def top_level_groups
        hits.select { |hit| hit.depth.zero? }.each_with_object([]) do |hit, groups|
          previous = groups.last&.last
          gap = previous && @text[previous.to...hit.from]
          if previous && (gap.match?(GROUP_GAP) || (hit.continuation && gap.match?(CONTINUATION_GAP)))
            groups.last << hit
          elsif !hit.continuation
            groups << [hit]
          end
        end
      end

      def hits
        @hits ||= begin
          depths = depth_at
          found = []
          @text.scan(PATTERN) do
            match = Regexp.last_match
            index = TABLE.each_index.find { |i| match["s#{i}"] }
            name, _pattern, continuation = TABLE.fetch(index)
            found << Hit.new(name: name, form: match[0], from: match.begin(0), to: match.end(0),
                             depth: depths[match.begin(0)], continuation: continuation)
          end
          drop_stray_continuations(found)
        end
      end

      # A continuation form counts only right after a siglum and καὶ.
      def drop_stray_continuations(found)
        found.each_with_index.reject do |hit, index|
          next false unless hit.continuation

          previous = index.positive? ? found[index - 1] : nil
          previous.nil? || !@text[previous.to...hit.from].match?(CONTINUATION_GAP)
        end.map(&:first)
      end

      # Parenthesis depth before each character.
      def depth_at
        depth = 0
        @text.each_char.map do |char|
          current = depth
          depth += 1 if char == "("
          depth -= 1 if char == ")" && depth.positive?
          current
        end
      end
    end
  end
end
