# frozen_string_literal: true

require "json"

require_relative "../normalize"
require_relative "entry"

module Nabu
  module SignLists
    # The Character pages of the two Vienna epigraphic wikis — the
    # Thesaurus Inscriptionum Raeticarum (tir.univie.ac.at) and the Lexicon
    # Leponticum (lexlep.univie.ac.at): each letter, numeral and mark of the
    # North Italic alphabets in which Raetic and Lepontic are written, as the
    # editors file it. Held by the tir-characters and lexlep-characters
    # modules as the wiki fetcher's page envelopes
    # (canonical/<slug>/pages/Character/*.json).
    #
    # Per page, the {{character}} block: the page title is the editors'
    # label for the sign — the capital of the letter they transliterate it
    # with (A, Θ, Ś, Þ), a numeral, or a mark (punctuation, separator) —
    # +name+ the letter's name (alpha, theta, san/sade), +phoneme+ the sound
    # it writes ({{p|a}} is /a/), +sortform+ its place in the editors'
    # alphabet order. A page with no {{character}} block (TIR's "$", a
    # recurring sign of unknown meaning) gives no entry. The editors'
    # internal check level and "problem" notes are workflow, not content,
    # and are left out (the tir-words precedent).
    #
    # The code point: the letter's Old Italic character, by the letter's
    # name (LETTERS below) — the block Unicode encodes the North Italic
    # alphabets in, its letters unified by name and function across the
    # Etruscan, Venetic, Raetic and Lepontic forms (St. Andrew's cross,
    # which the Raetic alphabets use for theta, is OLD ITALIC LETTER THE).
    # The Raetic special character (thorn), Lepontic gē, the ligatures and
    # the marks have no Old Italic character of their own and stay
    # unencoded rather than be matched by shape.
    module WikiCharacters
      CATEGORY = "Character"

      # The letter's name on the page → the Old Italic character name.
      LETTERS = {
        "alpha" => "A", "beta" => "BE", "gamma" => "KE", "delta" => "DE", "epsilon" => "E",
        "e psilon" => "E", "waw" => "VE", "digamma, waw" => "VE", "zeta" => "ZE", "heta" => "HE",
        "theta" => "THE", "iota" => "I", "kappa" => "KA", "lambda" => "EL", "mu" => "EM", "nu" => "EN",
        "omicron" => "O", "pi" => "PE", "san, sade" => "SHE", "qoppa" => "KU", "rho" => "ER",
        "sigma" => "ES", "tau" => "TE", "upsilon" => "U", "y psilon" => "U", "ksi" => "EKS",
        "phi" => "PHE", "chi" => "KHE"
      }.transform_values { |letter| "OLD ITALIC LETTER #{letter}" }
       .merge("one" => "OLD ITALIC NUMERAL ONE", "five" => "OLD ITALIC NUMERAL FIVE",
              "ten" => "OLD ITALIC NUMERAL TEN", "fifty" => "OLD ITALIC NUMERAL FIFTY").freeze

      TEMPLATE = /\{\{character\s*\n(.*?)\n\}\}/m
      PHONEME = /\{\{p\|([^{}]*)\}\}/
      WORD = /\{\{w\|([^{}]*)\}\}/

      # The shared reading; Tir and Lexlep name their slug, script and label.
      module Reader
        def entries(canonical_dir, ucd: nil)
          dir = File.join(canonical_dir.to_s, list, "pages", CATEGORY)
          return [] unless File.directory?(dir)

          pages = Dir.glob(File.join(dir, "*.json")).map { |path| JSON.parse(File.read(path, encoding: "UTF-8")) }
          pages.sort_by { |page| page.fetch("title") }.filter_map { |page| entry(page, ucd) }
        end

        def entry(page, ucd)
          params = WikiCharacters.params(page.fetch("wikitext").to_s) or return nil
          title = Nabu::Normalize.nfc(page.fetch("title").delete_suffix(" (character)"))
          name = WikiCharacters.plain(params["name"])
          value = WikiCharacters.phoneme(params["phoneme"])
          order = params["sortform"].to_s[/\A\d+\z/]&.to_i
          fields = []
          fields << ["place in the alphabet order", order.to_s] if order
          fields << ["page", "#{url}/#{page.fetch('title').tr(' ', '_')}"]
          Entry.new(list: list, script: script, number: title, codepoint: WikiCharacters.codepoint(name, ucd),
                    name: name, value: value, fields: fields, position: order)
        end
      end

      module_function

      # The {{character}} block's parameters, or nil without one.
      def params(wikitext)
        block = wikitext[TEMPLATE, 1] or return nil
        block.split(/\n(?=\|)/).to_h do |line|
          key, value = line.delete_prefix("|").split("=", 2)
          [key.to_s.strip, value.to_s.strip]
        end
      end

      # A name given as plain text (a name the wiki computes with a query
      # template is not a name we can state).
      def plain(text)
        return nil if text.nil? || text.empty? || text.include?("{{")

        Nabu::Normalize.nfc(text)
      end

      # The sound the letter writes: {{p|a}} → /a/, {{p|ku̯|k<sup>u̯</sup>}}
      # → /ku̯/, {{p||t}} → /t/, a written-out /{{p|k}}{{p|s}}/ → /ks/;
      # {{w|10}} (a word) → 10; prose ("word border") kept as written.
      def phoneme(text)
        return nil if text.nil? || text.empty?

        out = text.gsub(%r{/(?=\{\{p\|)}, "").gsub(%r{(?<=\}\})/}, "")
                  .gsub(PHONEME) { "/#{Regexp.last_match(1).split('|').reject(&:empty?).first}/" }
                  .gsub(WORD) { Regexp.last_match(1).split("|").reject(&:empty?).first.to_s }
                  .gsub("//", "").gsub(/<[^>]+>/, "").strip
        out.empty? ? nil : Nabu::Normalize.nfc(out)
      end

      def codepoint(name, ucd)
        target = LETTERS[name.to_s] or return nil
        ucd&.name_index&.exact(target)
      end

      # Raetic: the Thesaurus Inscriptionum Raeticarum.
      module Tir
        extend Reader

        def self.list = "tir-characters"
        def self.script = "Raetic (North Italic alphabets)"
        def self.label = "Thesaurus Inscriptionum Raeticarum — Character pages (Univ. Vienna; CC BY-NC-SA 4.0)"
        def self.url = "https://tir.univie.ac.at/wiki"
      end

      # Lepontic: the Lexicon Leponticum.
      module Lexlep
        extend Reader

        def self.list = "lexlep-characters"
        def self.script = "Lepontic (North Italic alphabets)"
        def self.label = "Lexicon Leponticum — Character pages (Univ. Vienna; CC BY-NC-SA 4.0)"
        def self.url = "https://lexlep.univie.ac.at/wiki"
      end
    end
  end
end
