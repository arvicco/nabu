# frozen_string_literal: true

require_relative "ko_wikisource_mk_works"

module Nabu
  module Adapters
    # One ProofreadPage <pages index="…" from=… to=… fromsection=…
    # tosection=… /> tag of a work page: the scan pages it transcludes,
    # and the part of each it takes (a section begins or ends a work
    # part mid-leaf: <section begin="효친장" /> … <section end="효친장" />).
    KoWikisourceMkPagesTag = Data.define(:index, :from, :to, :fromsection, :tosection) do
      tag = %r{<pages\s([^>]*?)/?>}i

      define_singleton_method(:pattern) { tag }

      # Every tag of +wikitext+, in page order.
      def self.scan(wikitext)
        wikitext.scan(pattern).filter_map { |(attrs)| from_attrs(attrs) }
      end

      # +wikitext+ as its pieces in order: text Strings and PagesTags.
      def self.split(wikitext)
        pieces = []
        rest = wikitext
        while (match = pattern.match(rest))
          pieces << match.pre_match
          tag = from_attrs(match[1])
          pieces << tag if tag
          rest = match.post_match
        end
        pieces << rest
      end

      def self.from_attrs(attrs)
        values = attrs.scan(/(\w+)\s*=\s*(?:"([^"]*)"|'([^']*)'|(\S+))/).to_h do |key, *vals|
          [key.downcase, vals.compact.first]
        end
        index = values["index"] or return nil
        from = values["from"].to_i
        to = values["to"]&.to_i || from
        return nil unless from.positive? && to >= from

        new(index: index, from: from, to: to, fromsection: values["fromsection"],
            tosection: values["tosection"])
      end

      # A scan page's text without its <noinclude> header and footer.
      def self.content(wikitext)
        wikitext.to_s.gsub(%r{<noinclude>.*?</noinclude>}m, "")
      end

      # ProofreadPage quality 0: a page without text (cover, blank leaf).
      def self.blank?(wikitext)
        wikitext.to_s.match?(/<pagequality\s+level="0"/)
      end

      def titles
        (from..to).map { |number| "#{KoWikisourceMkWorks::PAGE_PREFIX}#{index}/#{number}" }
      end

      # [title, text] for each of the tag's scan pages held in +scans+
      # (title → envelope), the first and last cut at their sections.
      def slices(scans)
        titles.each_with_index.filter_map do |title, i|
          page = scans[title] or next
          text = KoWikisourceMkPagesTag.content(page["wikitext"])
          text = after_begin(text, fromsection) if i.zero? && fromsection
          text = before_end(text, tosection) if i == titles.size - 1 && tosection
          [title, text]
        end
      end

      private

      def after_begin(text, name)
        at = text.index(%r{<section\s+begin\s*=\s*["']?#{Regexp.escape(name)}["']?\s*/?>})
        at ? text[at..] : text
      end

      def before_end(text, name)
        match = text.match(%r{<section\s+end\s*=\s*["']?#{Regexp.escape(name)}["']?\s*/?>})
        match ? text[0...match.end(0)] : text
      end
    end
  end
end
