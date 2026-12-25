# frozen_string_literal: true

require_relative "normalize"

module Nabu
  # The per-source lemma-key registry (P118-R4 S1). The lemma index
  # (Store::Indexer, passage_lemmas) reads a token's dictionary form from
  # the "lemma" key — the treebank families' (CoNLL-U LEMMA, PROIEL
  # @lemma) shape. Some gold sources store their lexemes under their OWN
  # upstream names instead, verbatim (the adapters never rename upstream
  # features), and were therefore invisible to `search --lemma`:
  #
  # - bhsa: "lex_utf8" — the consonantal Hebrew/Aramaic lexeme ("אדם").
  #   "lex" is the ETCBC transliteration id (">DM/"), not a typable
  #   dictionary form; lex_utf8 is the same lexeme in the script users
  #   query in (homographs merge — the deliberate coarseness of a
  #   consonantal key; the passage still shows the pointed surface form).
  # - dss: Abegg's "lex" (pointed, verbatim with "_N" homograph suffixes
  #   and "#" uncertainty placeholders for unreadable letters) AND
  #   "lex_utf8_etcbc", the ETCBC-harmonized crosswalk into BHSA's lexeme
  #   space. Both mint keys; they fold together wherever they agree. The
  #   "_N" suffix is stripped (a homograph index, not part of the word); a
  #   lex carrying "#" is a partial reconstruction and mints nothing.
  #
  # - etcbc-syrnt: "lexeme" — the hand-checked SEDRA lexeme of every word
  #   of the Syriac New Testament, in Syriac script (109,640 tokens); the
  #   source names it "lexeme", never "lemma".
  #
  # NOT here (measured 2026-10-11 against the live catalog): peshitta and
  # cuc carry no lexeme layer at all — peshitta's "etcbc" is the surface
  # word's transliteration, cuc tokens carry signs only — so neither has a
  # key to register.
  #
  # A registered source reads ONLY its declared keys (never "lemma"), the
  # equivalence-tier discipline. Everything else keeps the default.
  module LemmaKeys
    Spec = Data.define(:keys, :reject, :strip)

    DEFAULT = Spec.new(keys: %w[lemma].freeze, reject: nil, strip: nil)

    REGISTRY = {
      "bhsa" => Spec.new(keys: %w[lex_utf8].freeze, reject: nil, strip: nil),
      "dss" => Spec.new(keys: %w[lex lex_utf8_etcbc].freeze, reject: "#", strip: /_\d+\z/),
      "etcbc-syrnt" => Spec.new(keys: %w[lexeme].freeze, reject: nil, strip: nil)
    }.freeze

    module_function

    def spec_for(slug) = REGISTRY.fetch(slug, DEFAULT)

    # The token's dictionary forms under +spec+ (raw, upstream spelling
    # minus the declared homograph suffix), in key order.
    def lemmas(token, spec)
      return [] unless token.is_a?(Hash)

      spec.keys.filter_map do |key|
        value = token[key]
        next unless value.is_a?(String)

        next if spec.reject && value.include?(spec.reject)

        # Only a cleaning spec trims; the default keeps the lemma verbatim
        # (byte-identical rows for every pre-registry source).
        value = value.strip.sub(spec.strip, "") if spec.strip
        value.empty? ? nil : value
      end
    end

    # The cheap substring probe the indexer runs before a JSON parse.
    def probe?(json, spec) = spec.keys.any? { |key| json.include?("\"#{key}\"") }

    # == The key fold (both sides of the lemma index)
    #
    # A lemma's index key is the search form of its KEY FORM: the lemma
    # minus what is spelling around the word rather than the word. Tibetan
    # writes the intersyllabic tsheg after every syllable, the last one
    # included, so the Tibetan lemma sources (classical-tibetan, the Old
    # Tibetan layer) store འགྲོ་ where a reader types the citation form འགྲོ:
    # the closing tsheg (or its non-breaking twin) is not part of the key.
    # Inner tshegs separate syllables and stay. Every other script's lemma
    # is its own key form, byte for byte.
    TSHEGS = "་༌"
    FINAL_TSHEG = /(?<=\p{Tibetan})[#{TSHEGS}]+\z/
    # The Classical Tibetan Corpus marks the lemma of a grammatical
    # morpheme with √ and a tag after the word (དུ་√case, ནས་√cv, ང་√p,
    # གསུང་√1 — 376 lemmas over 141,816 rows, 2,081 more in the Old Tibetan
    # layer, counted 2026-12-25): upstream's classification, not the word,
    # so the key drops it (the raw lemma keeps it for display). Only after
    # Tibetan: a Sanskrit root lemma (√gam) is the lemma itself.
    ROOT_MARK = /(?<=\p{Tibetan})√[[:alnum:]]+[#{TSHEGS}]?\z/

    # +lemma+ without the spelling the key leaves out (ROOT_MARK, then
    # FINAL_TSHEG).
    def key_form(lemma)
      lemma.to_s.sub(ROOT_MARK, "").sub(FINAL_TSHEG, "")
    end

    # The stored key of +lemma+ in a passage of +language+.
    def fold(lemma, language:)
      Normalize.search_form(key_form(lemma), language: language)
    end

    # The query side: Normalize.query_forms of the lemma as typed (its
    # generic fold first, as every reader expects), of its key form — the
    # key an index built with #fold stores — and, for a Tibetan lemma, of
    # its tsheg-closed form, the key an index built before #fold stores.
    # So a lemma typed with or without its tsheg finds its rows on either.
    def query_variants(lemma)
      typed = lemma.to_s
      bare = key_form(typed)
      forms = [typed, bare]
      forms << "#{bare}་" if bare.match?(/\p{Tibetan}\z/)
      forms.uniq.flat_map { |form| Normalize.query_forms(form) }.uniq
    end
  end
end
