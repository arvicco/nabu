# frozen_string_literal: true

require "nokogiri"
require_relative "normalize"
require_relative "adapters/source_read"

module Nabu
  # A pure READ seam over JSesh's sign description file
  # (signs_description.xml, Serge Rosmorduc's JSesh hieroglyphic editor,
  # CC BY 4.0): the sign-layer knowledge JSesh's palette and sign search
  # run on — 6,800 signs keyed by their JSesh (Gardiner-extended) code,
  # with variant-of relations (graphical similarity + the linguistic
  # degree), the signs each sign contains, Manuel-de-Codage transliteration
  # values (phonogram/ideogram/abbreviation/typical; keyboard/palette/
  # informative), descriptive tags with their en/fr labels, and the
  # bibliographic sign notes. The unikemet posture exactly: no catalog
  # table, no migration; the jsesh-signs feature module's one canonical
  # asset is canonical/jsesh-signs/signs_description.xml.
  #
  # The join to Unicode is the code itself: the file carries no
  # codepoints, and Unikemet's kEH_JSesh field spells the same code (each
  # space-delimited token is one code). Against Unicode 18.0 (measured
  # 2026-12-20, per token, with this pinned file): 3,786 of the 6,800
  # JSesh codes meet a Unikemet codepoint; the other 3,014 are JSesh-only
  # signs, served on the code lane of the Egyptian card; 76 Unikemet codes
  # (47 of them the NL/NU nome series) have no JSesh record. At 17.0 the
  # same count gave 3,773 / 3,027 / 72.
  #
  # Element census at the pin (2026-11-29): 6,800 <sign>, 2,954
  # <variantOf>, 5,017 <contains>, 2,630 <hasTransliteration>, 14,702
  # <hasTag>, 519 <signDescription> (lang en/fr), 382 <tagCategory>, 677
  # <tagLabel>. Codes are unique; every relation element sits inside its
  # own <sign>. Held after the read: 16 empty descriptions skipped (503
  # notes on 502 signs, en 501 · fr 1); 74 repeated tags on the same sign
  # folded (14,628 distinct sign-tag pairs); 348 tags carry labels.
  # Values stay verbatim: transliterations in MdC ASCII (Hr,
  # Hms), descriptions in JSesh's own inline markup (+l Latin, +i italic,
  # +b bold, +s back to hieroglyphs, -! line break) — canonical means
  # canonical, no rendering is invented here.
  class JseshSigns
    FILE = "signs_description.xml"
    SLUG = "jsesh-signs"

    Variant = Data.define(:code, :similar, :linguistic)
    Value = Data.define(:value, :type, :use)
    # One JSesh sign. +variant_of+ is the sign's own variantOf records
    # (base sign + isSimilar + linguistic degree); +variants+ the inverse
    # (codes declared variants OF this sign); +contains+ its partCodes in
    # file order, +part_of+ the inverse; +descriptions+ lang → text.
    Sign = Data.define(:code, :always_display, :variant_of, :variants, :contains, :part_of,
                       :values, :tags, :descriptions)

    def self.load(path)
      new(path)
    end

    # Feature-detect from the owner's canonical tree: nil when `nabu sync
    # jsesh-signs` has not landed the file (the lane-off posture).
    def self.load_default(config: Nabu::Config.load)
      path = File.join(config.canonical_dir, SLUG, FILE)
      return nil unless File.file?(path)

      (@cache ||= {})[path] ||= load(path)
    end

    def self.reset!
      @cache = nil
    end

    attr_reader :tag_labels

    def initialize(path)
      @raw = {}
      @tag_labels = Hash.new { |hash, key| hash[key] = {} }
      xml = Nabu::Adapters::SourceRead.utf8_file(path, label: SLUG)
      read(Nokogiri::XML::Reader(xml))
      @tag_labels = @tag_labels.to_h.freeze
      index
    end

    def sign_for_code(code)
      @by_code[code.to_s]
    end

    # Exact-key membership: is +code+ a sign code of the held file? The
    # card's code lane asks this for the 45 extended codes outside the
    # Gardiner shape (US1Z100EXT, Aa13VARA, G1000, nTrw…) — a hash probe,
    # never a pattern, so only codes the file names qualify.
    def code?(code) = @by_code.key?(code.to_s)

    def sign_count = @by_code.size

    def codes = @by_code.keys

    ELEMENT = Nokogiri::XML::Reader::TYPE_ELEMENT
    END_ELEMENT = Nokogiri::XML::Reader::TYPE_END_ELEMENT
    TEXTUAL = [Nokogiri::XML::Reader::TYPE_TEXT, Nokogiri::XML::Reader::TYPE_CDATA,
               Nokogiri::XML::Reader::TYPE_SIGNIFICANT_WHITESPACE].freeze
    private_constant :ELEMENT, :END_ELEMENT, :TEXTUAL

    private

    def read(reader)
      description = nil
      reader.each do |node|
        if description
          description = close_description(description, node)
          next
        end
        next unless node.node_type == ELEMENT

        description = element(node)
      end
    end

    # Accumulates a <signDescription>'s text until its end tag; returns
    # nil once closed (the caller resumes element dispatch).
    def close_description(description, node)
      if TEXTUAL.include?(node.node_type)
        description[:text] << node.value
        description
      elsif node.node_type == END_ELEMENT && node.name == "signDescription"
        text = Normalize.nfc(description[:text].strip)
        held = record(description[:code])[:descriptions]
        # 16 descriptions are empty at the pin (skipped); one sign carries
        # two non-empty notes in one language — both kept, in file order.
        held[description[:lang]] = [held[description[:lang]], text].compact.join("\n\n") unless text.empty?
        nil
      else
        description
      end
    end

    def element(node)
      attrs = node.attributes
      case node.name
      when "sign"
        record(attrs["sign"])[:always_display] = attrs["alwaysDisplay"] == "y"
      when "variantOf"
        record(attrs["sign"])[:variant_of] << Variant.new(code: attrs["baseSign"], similar: attrs["isSimilar"] != "n",
                                                          linguistic: attrs["linguistic"] || "unspecified")
      when "contains"
        record(attrs["sign"])[:contains] << attrs["partCode"]
      when "hasTransliteration"
        record(attrs["sign"])[:values] << Value.new(value: Normalize.nfc(attrs["transliteration"]),
                                                    type: attrs["type"] || "phonogram",
                                                    use: attrs["use"] || "keyboard")
      when "hasTag"
        record(attrs["sign"])[:tags] << Normalize.nfc(attrs["tag"])
      when "tagLabel"
        @tag_labels[Normalize.nfc(attrs["tag"])][attrs["lang"]] = Normalize.nfc(attrs["label"])
      when "signDescription"
        return nil if node.empty_element?

        return { code: attrs["sign"], lang: attrs["lang"] || "en", text: +"" }
      end
      nil
    end

    def record(code)
      @raw[code] ||= { always_display: false, variant_of: [], contains: [], values: [], tags: [],
                       descriptions: {} }
    end

    def index
      variants = Hash.new { |hash, key| hash[key] = [] }
      part_of = Hash.new { |hash, key| hash[key] = [] }
      @raw.each do |code, raw|
        raw[:variant_of].each { |variant| variants[variant.code] << code }
        raw[:contains].each { |part| part_of[part] << code }
      end
      @by_code = @raw.to_h do |code, raw|
        [code, Sign.new(code: code, always_display: raw[:always_display],
                        variant_of: raw[:variant_of].freeze, variants: variants.fetch(code, []).freeze,
                        contains: raw[:contains].freeze, part_of: part_of.fetch(code, []).freeze,
                        values: raw[:values].freeze, tags: raw[:tags].uniq.freeze,
                        descriptions: raw[:descriptions].freeze)]
      end
      @raw = nil
    end
  end
end
