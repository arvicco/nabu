# frozen_string_literal: true

require_relative "han_keys"
require_relative "char"

module Nabu
  module Query
    # The sign lookup's lens over the Han dictionary keys (Query::HanKeys,
    # registered on one line in SignLookup::LENSES): "Morohashi 14913",
    # "GSR 535a", "Cangjie YITD". A key that names one character answers
    # with that character's Han card (lens "han", so every reader draws it
    # as the Han card it already knows); a key several characters share
    # answers with the counted list (lens "han-index").
    module HanIndexLens
      def self.id = "han-index"

      def self.serves?(qualifier) = qualifier == "any" || HanKeys::QUALIFIERS.key?(qualifier)

      def self.answer(input, sources, qualifier: "any", **)
        return nil unless HanKeys.key?(input, qualifier: qualifier)

        catalog = sources.catalog
        result = HanKeys.lookup(catalog, input, qualifier: qualifier) or return nil
        return nil if result.total.zero?

        label = "#{result.label} #{result.key}"
        return single(result, sources, label, narrow(qualifier)) if result.total == 1

        SignLookup::Group.new(lens: id, as: narrow(qualifier), label: result.label, count: result.total,
                              summary: "#{result.total} Han characters at #{label}",
                              payload: HanKeys.json_record(result), result: result)
      end

      def self.narrow(qualifier) = qualifier == "any" ? id : qualifier

      def self.single(result, sources, label, as)
        glyph = result.matches.first.glyph
        query = Char.new(catalog: sources.catalog, fulltext: sources.fulltext)
        card = query.run(glyph) or return nil
        payload = { "kind" => "han", "key" => { "field" => result.field, "label" => result.label,
                                                "value" => result.matches.first.value } }
        SignLookup::Group.new(lens: "han", as: as, label: label, count: 1, summary: glyph,
                              payload: payload.merge(Char.json_payload(glyph, card)),
                              result: { card: card, held_cjk: query.held_cjk_sources })
      end

      # The command line's lines for the list (SignLookup's unknown-lens
      # renderer).
      def self.text_lines(group)
        result = group.result
        lines = ["#{result.label} #{result.key}: #{result.total} Han characters"]
        result.matches.each { |match| lines << "  #{match.glyph}  #{match.codepoint}  #{match.value}" }
        lines << "  … #{result.total - result.matches.size} more" if result.total > result.matches.size
        lines
      end
    end
  end
end
