# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Adapters
    # The Khitan small-script pages of Multilingual Wikisource, read from
    # their wikitext. The pages are hand-keyed: every column of an
    # inscription is one {{KhitanSmall|…|vertical}} template, announced by
    # an HTML comment naming it ("<!--Column 12-->", "<!--Inscription on
    # epitaph cover in seal script Khitan characters-->"); the Chinese
    # lines of a bilingual or a Chinese cover title stand as plain lines
    # between {{Vertical rtl}} and {{Vertical end}}. Nothing is
    # transcluded, so the wikitext is the text (no rendering needed).
    #
    # One Line per template (a Khitan column, language zkt) or plain line
    # (Chinese, language lzh). +label+ is the announcing comment's text
    # ("Column 12" → column "12"); the lost-glyph marks □ and ⊠ and the
    # keyer's spacing are kept verbatim; <small> and other tags drop to
    # their text.
    class KhitanWikisourceParser
      Line = Data.define(:text, :language, :column, :label)

      TEMPLATE = /\{\{KhitanSmall\|(.*?)(?:\|vertical)?\}\}/m
      COMMENT = /<!--(.*?)-->/m
      COLUMN = /\AColumn\s+(\d+)\z/i

      def parse(wikitext)
        body = wikitext[/\{\{Vertical rtl\}\}(.*?)\{\{Vertical end\}\}/m, 1]
        return [] unless body

        lines = []
        label = nil
        body.each_line do |raw|
          line = raw.strip
          next if line.empty?

          if (comment = line[/\A#{COMMENT}\z/o, 1])
            label = comment.strip
            next
          end
          if (match = line.match(/\A#{TEMPLATE}\z/o))
            text = clean(match[1])
            lines << line_for(text, "zkt", label) unless text.empty?
          else
            text = clean(line.gsub(COMMENT, ""))
            lines << line_for(text, "lzh", label) unless text.empty?
          end
          label = nil
        end
        lines
      end

      private

      def line_for(text, language, label)
        column = label && label[COLUMN, 1]
        Line.new(text: text, language: language, column: column, label: column ? nil : label)
      end

      def clean(text)
        stripped = text.gsub(%r{</?[a-z][^>]*>}i, "").gsub(/\s+/, " ").strip
        Nabu::Normalize.nfc(stripped)
      end
    end
  end
end
