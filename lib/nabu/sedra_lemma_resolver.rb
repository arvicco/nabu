# frozen_string_literal: true

require "json"
require "zlib"
require_relative "errors"
require_relative "normalize"

module Nabu
  # The SEDRA form resolver — the silver lemma lane for Classical Syriac
  # (`nabu lemma-enrich syc`, run through script/sedra_lemma_worker.rb).
  #
  # SEDRA (Beth Mardutho's Syriac lexical database, held as the `sedra`
  # dictionary source) carries 65,000 word forms, each with its consonantal
  # spelling and its lexeme. Each token of a Syriac passage is folded with
  # Normalize.search_form (vowel points, seyame and every other mark
  # stripped — the same fold the dictionary's headwords and the passage
  # index use) and matched EXACTLY against the folded consonantal forms;
  # the answer is the lexeme's headword, so a lemma folds to the very
  # headword `nabu define` looks up. No morphology is guessed: a form SEDRA
  # does not list stays without a lemma.
  #
  # == Candidates and ambiguity
  #
  # Several SEDRA lexemes can share one spelling. Lexemes whose headwords
  # fold alike (the four ܡܢ) are ONE lemma to the index, so candidates are
  # counted by distinct folded headword. A form left with more than one
  # (ܒܢܝ: ܒܪܐ "son" or ܒܢܝ "to build") is ambiguous; two rules:
  #
  # - "all" (the lane's default): every candidate is kept, each token
  #   tagged AMBIG. Measured 2026-12-24 against the hand-checked lexemes of
  #   the held ETCBC Peshitta New Testament (109,640 tokens): the right
  #   lexeme is among the candidates for 99.9% of ambiguous tokens, so a
  #   lemma search misses almost nothing; the price is the extra
  #   candidates (2.09 per ambiguous token on the syriac-corpus sample).
  # - "first": only the candidate with the largest SEDRA paradigm (most
  #   word rows), ties to the lower lexeme id — right for 67.6% of the
  #   ambiguous gold tokens.
  #
  # A token carrying seyame (U+0308, the plural mark) is matched first
  # against the forms SEDRA spells with seyame; only when the form has none
  # does the plain match stand. Multi-word SEDRA entries (is_phrase) are
  # not single tokens and are left out.
  #
  # Each answer is a [surface, lemma, tag] triple — the local-lemmas
  # shelf's token shape — tag "X" for a single candidate (or none: lemma
  # nil) and "AMBIG" for each of several.
  class SedraLemmaResolver
    RULES = %w[all first].freeze
    DEFAULT_RULE = "all"
    UNIQUE_TAG = "X"
    AMBIGUOUS_TAG = "AMBIG"
    LANGUAGE = "syc"
    # SEDRA's release README: "licensed under the Creative Commons
    # Attribution-NonCommercial 4.0 International licence (CC BY-NC 4.0)"
    # (config/sources/sedra.yml) — the lemma layer drawn from it is "nc".
    LICENSE_CLASS = "nc"
    SEYAME = "̈"
    WORDS_FILE = "words.jsonl.gz"
    LEXEMES_FILE = "lexemes.jsonl.gz"
    FETCH_RECORD = ".zip-fetch.json"

    # A run of letters and marks is a token; a token counts only when it
    # holds a Syriac letter (Syriac punctuation is neither).
    TOKEN = /[\p{L}\p{M}]+/
    SYRIAC = /\p{Syriac}/

    # One SEDRA word row reduced to what the match needs.
    Form = Data.define(:lexeme_id, :seyame)

    attr_reader :release, :word_rows

    # Load the word and lexeme tables of a SEDRA release directory (the
    # held canonical/sedra/). The release number is read from the fetch
    # record's URL ("unknown" without one).
    def self.load(dir)
      words = File.join(dir, WORDS_FILE)
      lexemes = File.join(dir, LEXEMES_FILE)
      [words, lexemes].each do |path|
        raise Nabu::Error, "no SEDRA table at #{path} — sync the sedra source first" unless File.file?(path)
      end
      new(words: each_row(words), lexemes: each_row(lexemes), release: release_of(dir))
    end

    def self.each_row(path)
      Zlib::GzipReader.open(path) { |gz| gz.each_line.map { |line| JSON.parse(line) } }
    end

    def self.release_of(dir)
      record = File.join(dir, FETCH_RECORD)
      return "unknown" unless File.file?(record)

      JSON.parse(File.read(record))["url"].to_s[%r{/releases/v([\d.]+)/}, 1] || "unknown"
    rescue JSON::ParserError
      "unknown"
    end

    def initialize(words:, lexemes:, release:)
      @release = release
      @headwords = {}
      lexemes.each do |lexeme|
        headword = lexeme["syriac"].to_s.strip
        @headwords[lexeme.fetch("id")] = Normalize.nfc(headword) unless headword.empty?
      end
      @forms = Hash.new { |hash, key| hash[key] = [] }
      @paradigm = Hash.new(0)
      @word_rows = 0
      words.each { |word| add_word(word) }
      @forms.default_proc = nil
    end

    # Distinct folded consonantal forms held.
    def form_count = @forms.size

    # The SEDRA lexeme ids spelling +token+ (folded), sorted.
    def lexeme_ids(token)
      @forms.fetch(fold(token), []).map(&:lexeme_id).uniq.sort
    end

    # +text+ → [surface, lemma, tag] per token, in text order (several per
    # ambiguous token under the "all" rule).
    def resolve(text, rule: DEFAULT_RULE)
      raise ArgumentError, "unknown ambiguity rule #{rule.inspect} (#{RULES.join(', ')})" unless RULES.include?(rule)

      text.to_s.scan(TOKEN).each_with_object([]) do |token, out|
        next unless token.match?(SYRIAC)

        candidates = candidates(token)
        if candidates.empty?
          out << [token, nil, UNIQUE_TAG]
        elsif candidates.size == 1
          out << [token, candidates.first, UNIQUE_TAG]
        else
          chosen = rule == "first" ? candidates.first(1) : candidates
          chosen.each { |lemma| out << [token, lemma, AMBIGUOUS_TAG] }
        end
      end
    end

    # The distinct candidate headwords of +token+, best first: the largest
    # paradigm, then the lower lexeme id; one per folded headword.
    def candidates(token)
      forms = @forms.fetch(fold(token), [])
      if token.include?(SEYAME)
        plural = forms.select(&:seyame)
        forms = plural unless plural.empty?
      end
      ids = forms.map(&:lexeme_id).uniq.sort_by { |id| [-@paradigm[id], id] }
      ids.each_with_object({}) do |id, seen|
        headword = @headwords[id]
        seen[fold(headword)] ||= headword
      end.values
    end

    private

    def add_word(word)
      return if word["is_phrase"]

      id = word["lexeme_id"]
      return unless @headwords.key?(id)

      key = fold(word["consonantals"].to_s)
      return if key.empty?

      @forms[key] << Form.new(lexeme_id: id, seyame: word["seyame"] ? true : false)
      @paradigm[id] += 1
      @word_rows += 1
    end

    def fold(text) = Normalize.search_form(text, language: LANGUAGE)
  end
end
