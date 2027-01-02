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
  # - extrabiblical: "lex_utf8" — the ETCBC consonantal lexeme of every
  #   word of the Iron Age inscriptions, the Mesha Stele, Deir ʿAlla, three
  #   Qumran scrolls and two rabbinic works (39,862 words), the bhsa key.
  #   This encoding writes the pronominal suffix as a word of its own
  #   (sp "prps"); the suffix lexemes (BOUND_PRONOUNS — never attested as a
  #   free word, censused over tf/0.2) mint no key: their consonantal
  #   spelling (ו, כ, י, מ, ה) would otherwise pose as the conjunction, the
  #   prepositions and the article.
  #
  # - bomm: "lemma" — the DOM's headword for every word of the Montferrand
  #   accounts, verbatim with the DOM's homograph numbers ("que2", "lo2");
  #   the number is stripped (a homograph index, the dss rule), and the
  #   numeral placeholder "@num@" mints no key.
  #
  # - gloss-vibe: "lemma" — the edition's lemma of every gloss word, with
  #   its homograph numbers ("primus_1", "ocus_2"); the number is stripped
  #   (the dss rule).
  #
  # - crm14: "lemma" — the corpus's hand lemma of every word of the
  #   14th-century Middle Dutch charters. The charters' own punctuation
  #   tokens (the virgula "/", the point) carry themselves as lemma
  #   upstream, tagged code "Punc(…)"; they mint no key.
  # - rea: "lemma" — the Referenzkorpus Altdeutsch leaves an ambiguous
  #   token's analysis open, its lemma, part of speech and inflection each
  #   a list of the readings joined by ¦ and aligned ("edere¦esse" with
  #   pos "VVFIN¦VAFIN" for a Latin est; "herza¦herza¦herza" with three
  #   inflections): the token mints the joined lemma as typed AND each
  #   reading once, so `search --lemma esse` and `--lemma edere` both reach
  #   it and the lemma tables count it under each (measured 2027-01-01:
  #   9,921 joined lemmas, some 62,000 attestations, goh and lat). Only
  #   here: elsewhere the mark is no list of readings (EEBO-TCP's "cor¦pus",
  #   one word split).
  #
  # Every source, registered or not: a lemma ending in a homograph number
  # after "#" (PROIEL/TOROT's volo#1) mints its bare form too (#bare).
  #
  # NOT here (measured 2026-10-11 against the live catalog): peshitta and
  # cuc carry no lexeme layer at all — peshitta's "etcbc" is the surface
  # word's transliteration, cuc tokens carry signs only — so neither has a
  # key to register.
  #
  # A registered source reads ONLY its declared keys (never "lemma"), the
  # equivalence-tier discipline. Everything else keeps the default.
  module LemmaKeys
    # +skip+ (nil, or a predicate over the token): a token it accepts mints
    # no key at all. +join+ (nil, or the mark joining a token's readings):
    # a joined lemma mints itself and each reading.
    Spec = Data.define(:keys, :reject, :strip, :skip, :join) do
      def initialize(keys:, reject: nil, strip: nil, skip: nil, join: nil)
        super
      end
    end

    DEFAULT = Spec.new(keys: %w[lemma].freeze)

    # The extrabiblical pronominal-suffix lexemes (lex, sp "prps"): 3,745
    # words in tf/0.2, none ever written free (2026-12-26). The independent
    # pronouns (>NJ, >NKJ, HW>, HJ>, >TH, HMH, HM=, …) keep their keys.
    BOUND_PRONOUNS = %w[W= K J M HM H= NW NJ HW KM N HN MW K== H].to_set.freeze

    REGISTRY = {
      "bhsa" => Spec.new(keys: %w[lex_utf8].freeze),
      "bomm" => Spec.new(keys: %w[lemma].freeze, reject: "@", strip: /\d+\z/),
      "dss" => Spec.new(keys: %w[lex lex_utf8_etcbc].freeze, reject: "#", strip: /_\d+\z/),
      "crm14" => Spec.new(keys: %w[lemma].freeze, skip: ->(token) { token["code"].to_s.start_with?("Punc") }),
      "etcbc-syrnt" => Spec.new(keys: %w[lexeme].freeze),
      "gloss-vibe" => Spec.new(keys: %w[lemma].freeze, strip: /_\d+\z/),
      "rea" => Spec.new(keys: %w[lemma].freeze, join: "¦"),
      "extrabiblical" => Spec.new(keys: %w[lex_utf8].freeze,
                                  skip: ->(token) { token["sp"] == "prps" && BOUND_PRONOUNS.include?(token["lex"]) })
    }.freeze

    module_function

    def spec_for(slug) = REGISTRY.fetch(slug, DEFAULT)

    # The token's dictionary forms under +spec+ (raw, upstream spelling
    # minus the declared homograph suffix), in key order.
    def lemmas(token, spec)
      return [] unless token.is_a?(Hash)
      return [] if spec.skip&.call(token)

      values = spec.keys.filter_map do |key|
        value = token[key]
        next unless value.is_a?(String)

        next if spec.reject && value.include?(spec.reject)

        # Only a cleaning spec trims; the default keeps the lemma verbatim
        # (byte-identical rows for every pre-registry source).
        value = value.strip.sub(spec.strip, "") if spec.strip
        value.empty? ? nil : value
      end
      values = values.flat_map { |value| [value, *readings(value, spec)] }.uniq if spec.join
      values.flat_map { |value| [value, bare(value)].compact }.uniq
    end

    # A lemma's homograph number, as PROIEL and TOROT write it (volo#1,
    # εἰμί#1, ꙗко#1 — measured 2027-01-02: `search --lemma εἰμί --source
    # proiel` found nothing, the key was εἰμί#1).
    HOMOGRAPH_NUMBER = /(?<=[^#\s])#\d+\z/

    # +lemma+ without its homograph number; nil for a lemma that carries
    # none. Every lemma reading mints this bare form beside the numbered
    # one, so `search --lemma volo` and `--lemma volo#1` both reach the
    # token (the lemma tables count it under each, the joined-lemma rule).
    def bare(lemma)
      stripped = lemma.to_s.sub(HOMOGRAPH_NUMBER, "")
      stripped == lemma.to_s ? nil : stripped
    end

    # The readings a joined lemma lists, each once, in order; none for a
    # lemma that is not joined or a spec that joins nothing.
    def readings(lemma, spec)
      return [] unless spec.join && lemma.to_s.include?(spec.join)

      lemma.split(spec.join).map(&:strip).reject(&:empty?).uniq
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
