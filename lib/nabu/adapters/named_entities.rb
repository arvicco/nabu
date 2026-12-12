# frozen_string_literal: true

require "nokogiri"

module Nabu
  module Adapters
    # Character-entity resolution for Perseus TEI whose named entities
    # have no reachable definition: the Middle Liddell declares the
    # PersDict DTD (unfetchable offline — the Reader warns and the
    # reference would vanish from the text), and Smith's Antiquities and
    # Geography use HTML/ISO entity names with no DOCTYPE at all (the
    # Antiquities file even carries a stray run of <!ENTITY> declarations
    # before its root, which no XML parser accepts). Resolving the names
    # to the characters they stand for is decoding at the adapter
    # boundary, not cleanup: the text reads as printed.
    #
    # Order: the five XML built-ins stay escaped; a name the file itself
    # declares takes its declared value (Antiquities: "[drachm]",
    # "[music1]" … — the file's own placeholders for glyphs Unicode
    # lacks); an HTML 4 name its character; the few HTML 5 / ISO names
    # these files use (EXTRA); a letter + diacritic name ("amacr",
    # "nacute", "ebreve" — the ISO composition pattern) the letter with
    # its combining mark, NFC-composed; anything else the file's own
    # placeholder form "[name]" — never dropped, never guessed.
    module NamedEntities
      XML_BUILTINS = %w[amp lt gt quot apos].freeze
      EXTRA = {
        "breve" => "˘", "dot" => "˙", "tprime" => "‴", "koppa" => "ϟ",
        "lpar" => "(", "rpar" => ")", "ast" => "*", "equals" => "=", "quest" => "?",
        "plus" => "+", "colon" => ":"
      }.freeze
      COMBINING = {
        "acute" => "́", "grave" => "̀", "circ" => "̂", "tilde" => "̃",
        "macr" => "̄", "breve" => "̆", "uml" => "̈", "cedil" => "̧",
        "dot" => "̇", "caron" => "̌"
      }.freeze
      COMPOSED = /\A(?<base>[A-Za-z])(?<mark>#{COMBINING.keys.join('|')})\z/
      REFERENCE = /&([A-Za-z][A-Za-z0-9]*);/
      DECLARATION = /<!ENTITY\s+(\S+)\s+"([^"]*)"\s*>/

      module_function

      # +text+ with every non-built-in named reference resolved.
      # +declared+ maps names the file itself declares to their values.
      def resolve(text, declared: {})
        return text unless text.include?("&")

        text.gsub(REFERENCE) { replacement(Regexp.last_match(1), declared) }
      end

      # [text without its <!ENTITY> declarations, {name => value}] — for a
      # file that carries declarations outside any DOCTYPE.
      def strip_declarations(text)
        declared = {}
        stripped = text.gsub(DECLARATION) do
          declared[Regexp.last_match(1)] = Regexp.last_match(2)
          ""
        end
        [stripped, declared]
      end

      def replacement(name, declared)
        return "&#{name};" if XML_BUILTINS.include?(name)
        return declared.fetch(name) if declared.key?(name)

        codepoint = Nokogiri::HTML4::NamedCharacters[name]
        return codepoint.chr(Encoding::UTF_8) if codepoint
        return EXTRA.fetch(name) if EXTRA.key?(name)

        composed = name.match(COMPOSED)
        return (composed[:base] + COMBINING.fetch(composed[:mark])).unicode_normalize(:nfc) if composed

        "[#{name}]"
      end
    end
  end
end
