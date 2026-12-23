# frozen_string_literal: true

require "csv"
require "nokogiri"
require_relative "source_read"

module Nabu
  module Adapters
    # The paasonen-mw-xml reader: Paasonen's *Mordwinisches Wörterbuch* in
    # the EMERALD project's XML (github.com/rueter/emerald,
    # emerald/dictionaries/mordwinisches_woerterbuch_all.xml). See
    # Nabu::Adapters::PaasonenMw for the source; this class only reads.
    #
    # == The file's shape (censused 2026-12-23 over the whole 30 MB file)
    #
    #   <r> <letter name="a"> <ez> <e> <p isa="parent|child|sense"> <lg>
    #     <lb iso_lang="myv"> <l id="Э:1:N:чекарь"/> <l_var orig_var="če͔kaŕ">
    #       <geoU orig_geo="E:Mar"/> </l_var> … </lb>
    #     <lb iso_lang="mdf"> … </lb> </lg>
    #   <mg> <sense> <tg iso_lang="rus|deu"> <t>…</t> </tg> </sense>
    #     <xg> <xb> <x>example</x> <geoU/> <lit_src src pg/> </xb> <xt>…</xt> </xg> </mg>
    #   </p> <etymology>…</etymology> </e> </ez>
    #
    # 32 letters, 6,911 <ez> macro articles (upstream's "nearly 7,000"),
    # 21,562 <e>, 36,431 <p> with an <lg>. The file is NOT well-formed:
    # 676 macro articles fail to parse, most on stray closing tags
    # (`</t></tg>` with no opening pair — the raw edition is "under
    # development"), and the first one closes the document root early, so
    # a whole-file parse silently loses everything after letter č. The
    # reader therefore cuts the text into its <ez>…</ez> chunks (6,911
    # opens, 6,911 closes), drops each chunk's closing tags that close
    # nothing open, and parses each chunk alone in recover mode: a
    # malformed article loses only its own stray tags, never its text or
    # its neighbours.
    #
    # == What one entry is
    #
    # One entry per (<p> carrying an <lg>, language block that names a
    # form): a <p> is the dictionary's sub-article (the head word or one
    # derivative/compound under it) and gives a block per language. A
    # block whose lemma id is empty AND which lists no dialect form
    # (`<l id="Мa:1::"/>` alone — 28,402 blocks) is the dictionary's
    # "not recorded in this language" and mints nothing. Census: 24,235
    # Erzya and 19,866 Moksha entries.
    #
    # - entry_id: "<letter><n>.<k>" — the macro article's ordinal within
    #   its letter and the sub-article's ordinal within the macro article
    #   (upstream mints no ids; positional, stable while the file is); a
    #   second block of the same language in one sub-article adds "-2".
    # - key_raw: the <l> id verbatim ("Э:1:N:чекарь": language mark with
    #   upstream's "a"/"ba" flag, homonym number, part of speech, lemma).
    # - headword: the id's lemma (Cyrillic; for flagged ids a
    #   transliteration of the dialect form, e.g. "шäхорь" — kept
    #   verbatim); a lemma-less block falls back to its first dialect
    #   form in Paasonen's transcription.
    # - gloss: the first German translation of the sub-article (Paasonen's
    #   own; the Russian ones are the editors' later addition).
    # - body: one line per language block (lemma, part of speech, every
    #   dialect form with its locale codes and inline paradigm forms),
    #   then the senses, the examples with their locale and source page,
    #   and on the head sub-article the etymology.
    # - annotations: pos (the id's part of speech), locale (the form's
    #   locale codes, "E:Mar"), dialect (the locale table's dialect group,
    #   "myv:C") — the entry facets of config/facet_map.yml.
    class PaasonenMwParser
      CHUNK = %r{<ez>.*?</ez>}m
      LETTER = /<letter name="([^"]*)">/
      ID_SHAPE = /\A[ЭМ][a-z]*:\d*:([^:]*):(.*)\z/m
      TAG = %r{<(/?)([A-Za-z_][\w.-]*)[^>]*?(/?)>}

      # +locales+ maps a locale code ("E:Mar") to its dialect group
      # ("myv:C") — the erme_geo.csv sidecar; empty when absent.
      def initialize(locales: {})
        @locales = locales
      end

      # The locale table (emerald/dictionaries/erme_geo.csv): id → dialect.
      def self.locales(path)
        return {} unless path && File.file?(path)

        pairs = CSV.parse(SourceRead.utf8_file(path, label: "paasonen-mw locales"), headers: true).map do |row|
          [row["id"].to_s.strip, row["dialect"].to_s.strip]
        end
        pairs.reject { |id, dialect| id.empty? || dialect.empty? || dialect == "x" }.to_h
      end

      # Yields one Nabu::DictionaryEntry per (sub-article, +language+ block).
      def each_entry(path, language:)
        return enum_for(:each_entry, path, language: language) unless block_given?

        each_article(path) do |letter, ordinal, article|
          article.xpath(".//p[lg]").each_with_index do |sub, index|
            sub.xpath("./lg/lb[@iso_lang='#{language}']").each_with_index do |block, nth|
              id = "#{letter}#{ordinal}.#{index + 1}#{"-#{nth + 1}" if nth.positive?}"
              entry = build_entry(id, sub, block, language)
              yield entry if entry
            end
          end
        end
      end

      private

      # Yields [letter, ordinal within letter, the parsed chunk's root]: the
      # <ez> and, where upstream's unclosed tags still end it early, the
      # material recover mode leaves beside it.
      def each_article(path)
        text = SourceRead.utf8_file(path, label: "paasonen-mw")
        letters = []
        text.scan(LETTER) { letters << [Regexp.last_match.byteoffset(0).first, Regexp.last_match[1]] }
        counts = Hash.new(0)
        text.scan(CHUNK) do
          start = Regexp.last_match.byteoffset(0).first
          letter = letters.reverse_each.find { |pos, _| pos < start }&.last || "_"
          counts[letter] += 1
          chunk = drop_stray_closings(Regexp.last_match[0])
          doc = Nokogiri::XML("<root>#{chunk}</root>") { |config| config.recover.nonet }
          yield letter, counts[letter], doc.root
        end
      end

      # Removes every closing tag whose element is not open at that point
      # (the upstream defect: `</t></tg>` after text that never opened
      # them). Left in, recover mode reads them as closing the enclosing
      # sense, group, sub-article and macro article, and the rest of the
      # article falls outside it; dropped, the text stays where it stands.
      def drop_stray_closings(chunk)
        open = []
        chunk.gsub(TAG) do
          closing, name, self_closing = Regexp.last_match.captures
          if closing == "/"
            next "" unless open.include?(name)

            open.pop until open.last == name
            open.pop
          elsif self_closing.empty?
            open << name
          end
          Regexp.last_match[0]
        end
      end

      def build_entry(entry_id, sub, block, language)
        l = block.at_xpath("./l")
        key_raw = l&.[]("id").to_s
        pos, lemma = split_id(key_raw)
        forms = block.xpath("./l_var").map { |var| var["orig_var"].to_s.strip }.reject(&:empty?)
        headword = clean(lemma.to_s.empty? ? forms.first.to_s : lemma)
        return nil if headword.empty?

        Nabu::DictionaryEntry.new(
          entry_id: entry_id,
          key_raw: key_raw.empty? ? headword : key_raw,
          language: language,
          headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: language),
          gloss: gloss(sub),
          body: body(sub, headword),
          annotations: annotations(block, pos)
        )
      end

      # [part of speech or nil, lemma] from "Э:1:N:чекарь"; an id outside
      # the shape (32 bare lemma ids, "гуж-гаж") is the lemma itself.
      def split_id(id)
        match = ID_SHAPE.match(id) or return [nil, id]
        [match[1].empty? ? nil : match[1], match[2]]
      end

      def annotations(block, pos)
        locales = block.xpath("./l_var//geoU/@orig_geo").map { |attr| attr.value.strip }
        locales = locales.reject { |code| code.empty? || code.end_with?(":") }.uniq
        dialects = locales.filter_map { |code| @locales[code] }.uniq
        { "pos" => pos, "locale" => (locales unless locales.empty?),
          "dialect" => (dialects unless dialects.empty?) }.compact
      end

      def gloss(sub)
        tg = own(sub, "./mg//tg[@iso_lang='deu']").first || own(sub, "./mg//tg[@iso_lang='rus']").first
        return nil unless tg

        text = clean(tg.xpath(".//t").map { |t| render(t) }.join(", ")).sub(/[;,.:]+\z/, "")
        text.empty? ? nil : text
      end

      # The sub-article's own nodes under +xpath+ — never those of a
      # nested sub-article (1,840 <e> sit inside a <p>).
      def own(sub, xpath)
        sub.xpath(xpath).select { |node| node.ancestors("p").first == sub }
      end

      def body(sub, headword)
        lines = sub.xpath("./lg/lb").filter_map { |block| block_line(block) }
        sub.element_children.each do |child|
          case child.name
          when "lg", "p", "e" then next
          when "mg" then lines.concat(meaning_lines(child))
          else lines << render(child)
          end
        end
        lines.concat(tail_lines(sub)) if sub["isa"] == "parent"
        text = lines.map { |line| clean(line) }.reject(&:empty?).join("\n")
        Nabu::Normalize.nfc(text.empty? ? headword : text)
      end

      # The <e>'s own trailing material (its etymology; stray senses and
      # examples outside any <p>) rides the head sub-article.
      def tail_lines(sub)
        entry = sub.parent
        return [] unless entry&.name == "e"

        entry.element_children.reject { |child| %w[p e].include?(child.name) }.map do |child|
          child.name == "etymology" ? "etymology: #{render(child)}" : render(child)
        end
      end

      def meaning_lines(group)
        group.element_children.map do |child|
          child.name == "xg" ? "  #{render(child)}" : render(child)
        end
      end

      # "myv чекарь (N): če͔kaŕ E:Mar; čeḱeŕ E:Atr …"; nil for a block
      # that records nothing in its language.
      def block_line(block)
        pos, lemma = split_id(block.at_xpath("./l")&.[]("id").to_s)
        rest = block.children.reject { |node| node.element? && node.name == "l" }
        forms = clean(rest.map { |node| render(node) }.join(" ")).delete_prefix("―").strip
        return nil if lemma.to_s.empty? && forms.empty?

        head = [block["iso_lang"], lemma.to_s.empty? ? nil : lemma, ("(#{pos})" if pos)].compact.join(" ")
        forms.empty? ? head : "#{head}: #{forms}"
      end

      def render(node)
        return node.text unless node.element?

        case node.name
        when "geoU" then " #{node['orig_geo']} "
        when "lit_src" then " [#{['src', node['src'], node['pg'] && "p. #{node['pg']}"].compact.join(' ')}] "
        when "l_var" then "#{node['orig_var']} #{children(node)};"
        when "mini_paradigm" then "(#{node.xpath('./analysis').map { |a| render(a) }.join(', ')})"
        when "analysis" then "#{node['msd']} #{children(node)}"
        when "tg" then " #{node['iso_lang']}: #{children(node)} "
        when "xg" then "#{render_xb(node)} — #{node.xpath('./xt').map { |xt| children(xt) }.join(' ')}"
        when "cognate" then " #{node['iso_lang']} #{children(node)} "
        when "compg", "comp", "l" then ""
        when "br" then " "
        else children(node)
        end
      end

      def render_xb(group)
        group.xpath("./xb").map { |xb| children(xb) }.join(" ")
      end

      def children(node)
        node.children.map { |child| render(child) }.join
      end

      def clean(text)
        Nabu::Normalize.nfc(text.to_s.gsub(/\s+/, " ").gsub(/\s+([;,.)\]])/, '\1').gsub(/([(\[])\s+/, '\1')
                                    .gsub(/;+/, ";").gsub(/[;,]\s*\z/, "").strip)
      end
    end
  end
end
