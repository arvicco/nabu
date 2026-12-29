# frozen_string_literal: true

require_relative "sign_search"

module Nabu
  module Query
    # The sign lookup's lenses over the sign search index (Query::SignSearch):
    # a component, a sense, and the five Han readings the Han reading lens
    # does not search. Each answers its own qualifier; under "any" they
    # are asked only when no other lens answered (SignLookup#run), so a
    # sign value or a Unicode name is never buried under a gloss search.
    # Registered on one line in SignLookup::LENSES; the command line prints
    # a group through #text_lines, the tool and the page read its record.
    module SignSearchLens
      # const: the qualifier words these lenses answer (command line, tool, page)
      QUALIFIERS = {
        "component" => "what a sign is made of: every Han character, cuneiform compound or hieroglyph " \
                       "containing all the components given (氵青 · 氵 青 · AN · ŠEŠ KI · N35)",
        "sense" => "what a sign means: every cuneiform sign, hieroglyph and Han character one of whose " \
                   "glosses carries the words (water · high water)",
        "cantonese" => "a Han reading in Cantonese, with or without its tone number (seoi · seoi2)",
        "korean" => "a Han reading in Korean, romanized or in hangul (swu · 수)",
        "vietnamese" => "a Han reading in Vietnamese, with or without its tone marks (thuy · thuỷ)",
        "middle-chinese" => "a Han reading in Middle Chinese, in Baxter's notation (syijX · syij)",
        "old-chinese" => "a Han reading in Old Chinese, Baxter and Sagart's reconstruction (*s.turʔ · sturʔ)"
      }.freeze

      # Other words for the same qualifiers.
      ALIASES = { "components" => "component", "meaning" => "sense", "meanings" => "sense", "senses" => "sense",
                  "jyutping" => "cantonese", "mc" => "middle-chinese", "oc" => "old-chinese" }.freeze

      # What a reader is told when the index the lenses read is not built.
      NOT_BUILT = "Signs are searched by component, sense and reading from the library's sign index, " \
                  "which is not built in this library yet."

      # One lens: +search+ runs the query (query, input, offset:, limit:).
      class Lens
        attr_reader :id, :qualifier, :label

        def initialize(id:, qualifier:, label:, &search)
          @id = id
          @qualifier = qualifier
          @label = label
          @search = search
        end

        def serves?(qualifier) = qualifier == @qualifier

        # Asked under "any" when no other lens answered.
        def fallback? = true

        def answer(input, sources, qualifier:, limit: nil, offset: 0, **)
          catalog = sources.catalog or return nil
          asked = qualifier == @qualifier
          query = SignSearch.new(catalog: catalog)
          return asked ? not_built(input) : nil unless query.built?

          result = @search.call(query, input, offset: offset.to_i, limit: limit)
          return nil if result.total.zero? && !asked

          SignLookup::Group.new(lens: id, as: @qualifier, label: @label, count: result.total,
                                summary: SignSearchLens.summary(result), payload: SignSearch.json_payload(result),
                                result: result)
        end

        def text_lines(group) = SignSearchLens.text_lines(group.result, group.payload)

        private

        def not_built(input)
          payload = { "kind" => "sign-search", "search" => @qualifier, "input" => input, "total" => 0,
                      "scripts" => [], "sources" => [], "note" => NOT_BUILT }
          SignLookup::Group.new(lens: id, as: @qualifier, label: @label, count: 0, summary: NOT_BUILT,
                                payload: payload, result: nil)
        end
      end

      READING_LENSES = Nabu::Store::SignSearch::READING_LANGUAGES.map do |language, name|
        Lens.new(id: "han-#{language}", qualifier: language, label: "#{name} reading") do |query, input, **page|
          query.readings(language, input, **page)
        end
      end

      LENSES = [
        Lens.new(id: "sign-component", qualifier: "component", label: "component") do |query, input, **page|
          query.components(input, **page)
        end,
        Lens.new(id: "sign-sense", qualifier: "sense", label: "sense") do |query, input, **page|
          query.senses(input, **page)
        end,
        *READING_LENSES
      ].freeze

      def self.ids = LENSES.map(&:id)

      # One line: how many signs answer, and how many in each script.
      def self.summary(result)
        return result.note if result.total.zero?

        noun = result.scripts.one? ? result.scripts.first.label : "signs"
        noun = noun.sub(/s\z/, "") if result.total == 1
        verb = case result.search
               when "component" then "#{result.total == 1 ? 'contains' : 'contain'} #{result.terms.join(' and ')}"
               when "sense" then "#{result.total == 1 ? 'means' : 'mean'} #{result.input}"
               else "#{result.total == 1 ? 'is' : 'are'} read #{result.input} in " \
                    "#{Nabu::Store::SignSearch::READING_LANGUAGES.fetch(result.language)}"
               end
        line = "#{count(result.total)} #{noun} #{verb}"
        return line if result.scripts.one?

        "#{line} — #{result.scripts.map { |script| "#{script.label} #{count(script.count)}" }.join(' · ')}"
      end

      def self.count(number) = number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      # The command line's lines: the summary, then each script's list,
      # each line naming the sign as its card is opened.
      def self.text_lines(result, payload)
        return [payload["note"]] if result.nil? || result.total.zero?

        lines = [summary(result)]
        result.scripts.each do |script|
          lines << ""
          shown = script.hits.size
          head = "#{script.label} (#{count(script.count)}"
          head += ", #{result.offset + 1}–#{result.offset + shown} shown" if shown < script.count
          head += "; the characters the library's texts carry most first" if script.script == "han" && result.order
          lines << "#{head}):"
          lines.concat(hit_lines(result.search, script))
          rest = script.count - result.offset - shown
          lines << "  … #{count(rest)} more" if rest.positive?
        end
        lines << ""
        lines << "Each sign's card: nabu char SIGN (a cuneiform sign by its name)."
        lines
      end

      def self.hit_lines(search, script)
        if search == "component" && script.script == "han"
          return script.hits.each_slice(4).map do |slice|
            "  #{slice.map { |hit| [hit.glyph, hit.text].compact.join(' ') }.join('    ')}"
          end
        end

        script.hits.map do |hit|
          glyph = SignSearch.shown_glyph(hit.glyph)
          name = case script.script
                 when "cuneiform" then [glyph, hit.sign].compact.join(" ")
                 when "hieroglyph" then [glyph || hit.sign, hit.code].compact.join(" ")
                 else glyph || hit.sign
                 end
          detail = if search == "sense"
                     "#{SignSearch::FIELD_LABELS.fetch(hit.field, hit.field)}: #{hit.text}"
                   else
                     hit.text
                   end
          "  #{[name, detail].compact.join('  ')}"
        end
      end
    end
  end
end
