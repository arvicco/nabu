# frozen_string_literal: true

require "nokogiri"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The papyri-wl-tei family: one Papyri-Wörterlisten entry file (a TEI
    # document holding one <entry type="main">) → one DictionaryEntry.
    #
    # Every file has the same shape (census of all 38,606 files,
    # 2026-12-25): <div type="<category>"><entry xml:id="wl-…"> with a
    # <form type="lemma"> carrying the headword twice (<orth
    # type="original"> as printed, <orth type="regularised"> without
    # accents), the reversed headword (<form type="derivative"
    # value="reverse"> — the old Konträrindex, a sorting aid, dropped), a
    # <note type="resp"> with the date the lemma entered the lists, at
    # most one <note type="ref"> (1,107 entries: "s. auch <ref
    # target="#wl-…">…</ref>" — 1,265 id pointers, 767 of them into the
    # other language), the FileMaker number (<idno type="fp7">, dropped),
    # and <xr><list> of the volumes whose indexes list the word (177,718
    # items; every entry has at least one; 2,429 carry a <note
    # type="addInfo">, e.g. "Index 4"). @extent="part" marks the 1,873
    # incompletely preserved words ("αβλανα[", "]ασζητ"; four orths each).
    #
    # - entry_id: the PWL-ID (xml:id), stable since 2019.
    # - headword: the original orth, NFC (upstream writes 23,342 of them
    #   decomposed or with oxia; NFC at this boundary). key_raw is the same
    #   NFC form (the text is canonically equal to upstream's).
    # - headword_folded: Normalize.search_form in the shelf language after
    #   the print signs of incomplete and abbreviated words ([ ] ( ) ⟦ ⟧ ‹ ›
    #   ? and an underdot's companion spaces) and a trailing homograph
    #   number ("ἄν 2") are taken out.
    # - gloss: nil for a general word (the lists give no meanings); the
    #   category's label for a name, month or religious term.
    # - body: "<headword> — <label> (<language>), Papyri-Wörterlisten", the
    #   volumes ("Indexed in: …", addInfo in parentheses), the pointer note
    #   verbatim.
    # - annotations: category (the div type verbatim), volumes (the sigla),
    #   extent ("part" only), added (the date the lemma entered the lists:
    #   "before 2016" for @notAfter, else @when).
    # - crossrefs: each <ref target="#wl-…"> of the pointer note, id-keyed;
    #   a pointer into the other language's shelf names that shelf.
    class PapyriWlTeiParser
      CATEGORY_LABELS = {
        "general" => "word",
        "persons" => "personal name",
        "geography" => "geographical name",
        "monthsDays" => "month or day name",
        "religion" => "religion"
      }.freeze
      LANGUAGE_NAMES = { "grc" => "Greek", "lat" => "Latin" }.freeze
      PRINT_SIGNS = /[\[\]()⟦⟧‹›?]/
      HOMOGRAPH = /\s+\d+\z/

      # +dictionaries+: the upstream id prefix ("grc", "la") → shelf slug,
      # so a pointer can name the other shelf.
      def initialize(language:, dictionary:, dictionaries:)
        @language = language
        @dictionary = dictionary
        @dictionaries = dictionaries
      end

      def self.fold(text, language:)
        cleaned = Normalize.nfc(text).sub(HOMOGRAPH, "").gsub(PRINT_SIGNS, " ").gsub(/[[:space:]]+/, " ").strip
        folded = Normalize.search_form(cleaned, language: language).gsub(/[[:space:]]+/, " ").strip
        folded.empty? ? Normalize.search_form(Normalize.nfc(text), language: language) : folded
      end

      def entry(path)
        xml = Nokogiri::XML(SourceRead.utf8_file(path, label: "papyri-wl"))
        xml.remove_namespaces!
        node = xml.at_xpath("//text//entry")
        raise Nabu::ParseError, "papyri-wl: #{path}: no <entry>" unless node

        build(node, xml.at_xpath("//text//div")&.[]("type"))
      end

      private

      def build(node, category)
        orth = node.at_xpath("form[@type='lemma']/orth[@type='original']")
        raise Nabu::ParseError, "papyri-wl: #{node['id']}: no original orth" unless orth

        raw = orth.text.strip
        headword = Normalize.nfc(raw)
        items = node.xpath("xr/list/item")
        note = node.at_xpath("form[@type='lemma']/note[@type='ref']")
        Nabu::DictionaryEntry.new(
          entry_id: node["id"], key_raw: headword, language: @language, headword: headword,
          headword_folded: self.class.fold(raw, language: @language),
          gloss: category == "general" ? nil : CATEGORY_LABELS.fetch(category, category),
          body: Normalize.nfc(body(headword, category, items, note, orth["extent"])),
          crossrefs: crossrefs(note),
          annotations: annotations(node, category, items, orth["extent"])
        )
      end

      def body(headword, category, items, note, extent)
        head = "#{headword} — #{CATEGORY_LABELS.fetch(category, category)} (#{LANGUAGE_NAMES.fetch(@language)}), " \
               "Papyri-Wörterlisten"
        head += " (incompletely preserved)" if extent == "part"
        volumes = items.map do |item|
          info = item.at_xpath("note[@type='addInfo']")
          [squeeze(item.at_xpath("ref")&.text), info && "(#{squeeze(info.text)})"].compact.join(" ")
        end
        [head, "Indexed in: #{volumes.join(' · ')}", note && squeeze(note.text)].compact.join("\n")
      end

      def annotations(node, category, items, extent)
        date = node.at_xpath("form[@type='lemma']/note[@type='resp']/date[@type='creation']")
        added = if date&.[]("when") then date["when"]
                elsif date&.[]("notAfter") then "before #{date['notAfter']}"
                end
        {
          "category" => category,
          "volumes" => items.filter_map { |item| squeeze(item.at_xpath("ref")&.text) }.uniq,
          "extent" => extent == "part" ? "part" : nil,
          "added" => added
        }.compact
      end

      def crossrefs(note)
        return [] unless note

        label = squeeze(note.text)
        kind = label.start_with?("=") ? "equals" : "see"
        note.xpath(".//ref[starts-with(@target, '#wl-')]").map do |ref|
          target_id = ref["target"].delete_prefix("#")
          prefix = target_id.split("-")[1]
          shelf = @dictionaries[prefix]
          Nabu::DictionaryCrossref.new(kind: kind, label: Normalize.nfc(label),
                                       target: Normalize.nfc(squeeze(ref.text)), target_id: target_id,
                                       to_dictionary: shelf == @dictionary ? nil : shelf)
        end
      end

      def squeeze(text)
        return nil if text.nil?

        out = text.gsub(/[[:space:]]+/, " ").strip
        out.empty? ? nil : out
      end
    end
  end
end
