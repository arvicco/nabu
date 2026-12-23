# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The GiellaLT dictionary-source parser family (giellalt-dict): one
    # file of a GiellaLT `dict-<from>-<to>` repository → one
    # Nabu::DictionaryDocument. The format is the GiellaLT/Giellatekno
    # dictionary XML ("fiu-dict-schema"): a root <r xml:lang=FROM> holding
    # <e> entries —
    #
    #   <e> <lg> <l pos=…>HEADWORD</l> [<stress>…</stress>] [<stg>…</stg>] </lg>
    #       [<pos>V</pos>]
    #       <mg> [<n>/<nr>] [<defNative>…</defNative>] [<l_ref>…</l_ref>]
    #            <tg xml:lang=TO> <t pos= Contlex=…>TRANSLATION</t>… </tg>
    #            | <tg> <tCtn> <t …>…</t> <re>restriction</re> </tCtn> </tg>
    #            <xg> <x>example</x> <xt>its translation</xt> </xg>…
    #       </mg>…
    #   </e>
    #
    # (censused over every file of the seven Finnic repositories,
    # 2026-12-23; the rus-* files carry mixed content — prose between the
    # elements, <i>/<b> inside defNative and t — which renders as text).
    #
    # Two modes, chosen per repository by the adapter:
    #
    #   :native  one dictionary entry per <e>, headword <l> — the
    #            dictionary in upstream's own direction.
    #   :invert  one entry per distinct translation <t> of the file, the
    #            <l> headwords that share it as its gloss. Used ONLY for the
    #            Latvian–Livonian and Finnish–Livonian files, whose own
    #            README says they were generated from the Livonian
    #            morphology's stem files: the Livonian lemma (with its
    #            inflection class, Contlex) is the unit those files list,
    #            so keying by it is the files' own grain, and it is what
    #            lets a Livonian word be looked up at all. Nothing is
    #            dropped: every <l> and every restriction <re> stays in
    #            the entry.
    #
    # Entry ids are "<file stem>:<key>" (file stems are upstream's part-of-
    # speech files — N_finliv, verbs_lavliv), an in-file repeat taking the
    # occurrence suffix ":2" (the house idiom). Text is whitespace-
    # collapsed and NFC; nothing else is touched.
    class GiellaltDictParser
      Spec = Data.define(:slug, :language, :title, :mode, :equivalents_language)

      def parse(path, spec:, canonical_path: path)
        xml = Nokogiri::XML(SourceRead.utf8_file(path, label: spec.slug)) { |config| config.strict.nonet }
        stem = File.basename(path, ".xml")
        document = Nabu::DictionaryDocument.new(slug: spec.slug, language: spec.language,
                                                title: spec.title, canonical_path: canonical_path)
        entries = xml.xpath("/r/e")
        spec.mode == :invert ? invert(entries, stem, spec, document) : native(entries, stem, spec, document)
        raise Nabu::ParseError, "#{canonical_path}: no dictionary entries" if document.empty?

        document
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{canonical_path}: malformed XML: #{e.message}"
      end

      # How many <e> carry no headword text (skipped, never silently: the
      # adapter's census reports them).
      def self.headwordless(path)
        xml = Nokogiri::XML(SourceRead.utf8_file(path, label: "giellalt-dicts"), &:nonet)
        xml.xpath("/r/e").count { |e| clean(e.at_xpath("lg/l")&.text).empty? }
      end

      def self.clean(text)
        Normalize.nfc(text.to_s.gsub(/[[:space:]]+/, " ").strip)
      end

      private

      def clean(text) = self.class.clean(text)

      def native(entries, stem, spec, document)
        seen = Hash.new(0)
        entries.each do |e|
          headword = clean(e.at_xpath("lg/l")&.text)
          next if headword.empty?

          seen[headword] += 1
          id = seen[headword] > 1 ? "#{stem}:#{headword}:#{seen[headword]}" : "#{stem}:#{headword}"
          document << native_entry(e, id: id, headword: headword, spec: spec)
        end
      end

      def native_entry(element, id:, headword:, spec:)
        pos = element.at_xpath("lg/l")["pos"] ||
              clean(element.at_xpath("pos")&.text).then { |p| p.empty? ? nil : p }
        meanings = element.xpath("mg").map { |group| render_meaning(group) }.reject(&:empty?)
        translations = element.xpath("mg/tg/t | mg/tg/tCtn/t").map { |t| clean(t.text) }.reject(&:empty?).uniq
        target = element.at_xpath("mg/tg")&.[]("xml:lang")
        annotations = { "pos" => pos, "translation_language" => target }.compact
        Nabu::DictionaryEntry.new(
          entry_id: id, key_raw: headword, language: spec.language, headword: headword,
          headword_folded: fold(headword, spec.language),
          gloss: translations.empty? ? nil : translations.join("; "),
          body: native_body(headword, pos, meanings),
          annotations: annotations
        )
      end

      def native_body(headword, pos, meanings)
        head = pos ? "#{headword} (#{pos})" : headword
        return head if meanings.empty?
        return "#{head} — #{meanings.first}" if meanings.size == 1

        ([head] + meanings.each_with_index.map { |m, i| "#{i + 1}. #{m}" }).join("\n")
      end

      # One <mg> as a line: its children in document order — numbers,
      # native definitions, references, translation groups, examples, and
      # any prose upstream left between them.
      def render_meaning(group)
        parts = group.children.filter_map do |node|
          text = if node.text? then clean(node.text)
                 else render_node(node)
                 end
          text unless text.nil? || text.empty?
        end
        clean(parts.join(" ")).gsub(/\(\s+/, "(").gsub(/\s+\)/, ")")
      end

      def render_node(node)
        case node.name
        when "tg" then render_translations(node)
        when "xg"
          example = clean(node.at_xpath("x")&.text)
          translation = clean(node.at_xpath("xt")&.text)
          translation.empty? ? "e.g. #{example}" : "e.g. #{example} — #{translation}"
        when "l_ref" then "→ #{clean(node.text)}"
        when "nr", "n" then nil
        else clean(node.text)
        end
      end

      def render_translations(group)
        items = group.xpath("t | tCtn").filter_map do |node|
          if node.name == "tCtn"
            word = clean(node.at_xpath("t")&.text)
            restriction = clean(node.at_xpath("re")&.text)
            restriction.empty? ? word : "#{word} (#{restriction})"
          else
            clean(node.text)
          end
        end.reject(&:empty?)
        return nil if items.empty?

        lang = group["xml:lang"]
        lang ? "#{lang}: #{items.join('; ')}" : items.join("; ")
      end

      # --- :invert ---------------------------------------------------------

      def invert(entries, stem, spec, document)
        groups = {}
        entries.each do |e|
          source_word = clean(e.at_xpath("lg/l")&.text)
          next if source_word.empty?

          e.xpath("mg/tg/t | mg/tg/tCtn/t").each do |t|
            word = clean(t.text)
            next if word.empty?

            group = (groups[word] ||= { pos: [], contlex: [], sources: [] })
            group[:pos] << t["pos"] if t["pos"]
            group[:contlex] << t["Contlex"] if t["Contlex"]
            restriction = clean(t.parent.name == "tCtn" ? t.parent.at_xpath("re")&.text : nil)
            group[:sources] << (restriction.empty? ? source_word : "#{source_word} (#{restriction})")
          end
        end
        groups.each { |word, group| document << inverted_entry(word, group, stem: stem, spec: spec) }
      end

      def inverted_entry(word, group, stem:, spec:)
        sources = group[:sources].uniq
        pos = group[:pos].uniq
        annotations = { "pos" => pos.first, "contlex" => group[:contlex].uniq,
                        "equivalents_language" => spec.equivalents_language }
        annotations.delete("contlex") if annotations["contlex"].empty?
        head = pos.empty? ? word : "#{word} (#{pos.join(', ')})"
        Nabu::DictionaryEntry.new(
          entry_id: "#{stem}:#{word}", key_raw: word, language: spec.language, headword: word,
          headword_folded: fold(word, spec.language),
          gloss: sources.join("; "),
          body: "#{head} — #{spec.equivalents_language}: #{sources.join('; ')}",
          annotations: annotations.compact
        )
      end

      def fold(text, language)
        folded = Normalize.search_form(text, language: language)
        folded.nil? || folded.empty? ? Normalize.nfc(text.downcase) : folded
      end
    end
  end
end
