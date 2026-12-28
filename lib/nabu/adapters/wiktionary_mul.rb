# frozen_string_literal: true

require "json"

require_relative "wiktionary_kaikki"
require_relative "source_read"
require_relative "../translingual_character"

module Nabu
  module Adapters
    # Wiktionary-Translingual: English Wiktionary's Translingual CHARACTER
    # entries from kaikki.org's wiktextract extraction (the lang_code "mul"
    # split), on the shared WiktionaryKaikki base — the sign entries that
    # belong to no one language: a letter's names in its traditions, its
    # value, and its descent ("ᚠ … with the reconstructed name *fehu
    # (“cattle”), representing /ɸ/ or /f/ … Probably from the Etruscan 𐌅
    # (v), from the Phoenician character waw"). The generic sign card reads
    # them (Query::SignNotes); `define` finds them like any shelf.
    #
    # Stored language mul — ISO 639's code for multiple languages, which is
    # what Wiktionary's Translingual section is (Languages::SPECIAL_CODES:
    # it names no language, and no lect is claimed).
    #
    # == The grain
    #
    # The mul split is one JSONL of every Translingual record; the shelf
    # takes the records whose `pos` is "character" as its entries (one
    # word × pos × etymology section each, the family's entry id). Every
    # other Translingual record — taxonomic and other names, symbols
    # (IPA letters, units, abbreviations), nouns, adjectives, numerals,
    # punctuation, affixes — is a rejected grain, counted as skipped by
    # rule (discovery_skips), never dropped silently: they are not sign
    # entries, and the taxonomic names alone would outnumber them.
    #
    # Each entry carries the fields its definition states, as annotations
    # (TranslingualCharacter): letter_name, letter_value and descent; the
    # Han entries' head-line source tags (GJKV) are no romanization, so the
    # family's romanization keys are not read here.
    #
    # == Upstream (census 2026-12-27)
    #
    # https://kaikki.org/dictionary/Translingual/ — kaikki's per-language
    # page; the held 2026-10-30 extraction carries 94,036 records whose
    # top-level lang_code is mul: 46,936 character · 27,526 name · 16,224
    # symbol · 1,353 noun · 1,113 adj · 304 num · 250 punct · 136 prefix
    # · 114 suffix · 80 other. Accepted 46,936 + skipped by rule 47,100 =
    # 94,036. Of the character entries 41,881 are Han characters, 5,055
    # other signs (Latin 459, Cyrillic 248, Arabic 96, Brahmi 69, Runic
    # 61, Hebrew 42, Old Italic 30, Ogham 26, Greek 22 …); 1,148 carry an
    # etymology. Route and license: the WiktionaryKaikki class note.
    class WiktionaryMul < WiktionaryKaikki
      MANIFEST = Nabu::SourceManifest.new(
        id: "wiktionary-mul",
        name: "Wiktionary Translingual characters — kaikki.org machine-readable extract",
        license: LICENSE,
        license_class: "attribution",
        upstream_url: "https://kaikki.org/dictionary/Translingual/",
        parser_family: "wiktionary-jsonl"
      )

      FILENAME = "kaikki.org-dictionary-Translingual.jsonl"
      LANG_CODE = "mul"
      DICTIONARY_SLUG = "wiktionary-mul"
      LANGUAGE = "mul"
      TITLE = "Wiktionary — Translingual characters (kaikki.org extract)"

      # The one part of speech the shelf takes.
      KEPT_POS = %w[character].freeze
      CHARACTER_LINE = /"pos":\s*"character"/

      SKIP_NOTE = "Translingual records that are not character entries skipped by rule " \
                  "(names, symbols, words: not sign entries)"

      def parse(document_ref)
        document = Nabu::DictionaryDocument.new(
          slug: DICTIONARY_SLUG, language: LANGUAGE, title: TITLE, canonical_path: document_ref.path
        )
        WiktionaryJsonlParser.new(language: LANGUAGE, reflexes: true, etymons: true, keep_pos: KEPT_POS,
                                  annotate: TranslingualCharacter.method(:annotations))
                             .entries(document_ref.path).each { |entry| document << entry }
        document
      rescue Nabu::ValidationError => e
        raise Nabu::ParseError, "#{manifest.id}: #{document_ref.id}: #{e.message}"
      end

      # The rejected grain's census: every headworded record whose
      # top-level pos is not "character" (only lines naming that pos are
      # parsed; any other line is skipped by rule as it stands).
      def discovery_skips(workdir)
        ref = discover(workdir).first or return Nabu::Adapter::DiscoverySkips.new
        count = SourceRead.utf8_lines(ref.path, label: manifest.id).count do |line|
          next false if line.strip.empty?
          next true unless line.match?(CHARACTER_LINE)

          record = JSON.parse(line)
          !record["word"].to_s.strip.empty? && !KEPT_POS.include?(record["pos"])
        rescue JSON::ParserError
          false
        end
        Nabu::Adapter::DiscoverySkips.new(skipped_by_rule: count, unrecognized: 0,
                                          notes: count.zero? ? [] : ["#{count} #{SKIP_NOTE}"])
      end
    end
  end
end
