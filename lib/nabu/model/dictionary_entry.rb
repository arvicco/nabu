# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  # One citation a dictionary entry makes (P11-4). Minted only for <bibl>
  # elements whose @n carries a urn:cts: value; the human-readable display
  # ("Il. 1.1", "Cic. Off. 1, 2, 4") also flows into the entry body as plain
  # text, so URN-less citations are not lost — they simply mint no row.
  #
  # - +urn_raw+: the upstream @n verbatim (edition tokens, malformations and
  #   all — canonical means canonical).
  # - +cts_work+: the work-level prefix (urn:cts:<namespace>:<tg>.<work>),
  #   the resolution key — upstream edition tokens are dropped here because
  #   the lexica cite editions we may not hold (LSJ cites perseus-grc1, the
  #   catalog holds grc2); resolution re-anchors to whatever in-catalog
  #   edition of the WORK exists, at query time.
  # - +citation+: the dot-joined citation suffix ("1.1"), nil for bare work
  #   references.
  # - +label+: the human-readable citation text.
  # - +sense+: the index into the owning entry's +senses+ of the sense the
  #   citation stands in; nil when the parser reads no sense structure or
  #   the citation stands before the first sense.
  DictionaryCitation = Data.define(:urn_raw, :cts_work, :citation, :label, :sense) do
    def initialize(urn_raw:, cts_work:, citation:, label:, sense: nil)
      unless sense.nil? || (sense.is_a?(Integer) && !sense.negative?)
        raise ValidationError, "sense must be a non-negative Integer index or nil"
      end

      super(
        urn_raw: Model::Validation.present_string!(urn_raw, field: "urn_raw"),
        cts_work: cts_work.nil? ? nil : Model::Validation.present_string!(cts_work, field: "cts_work"),
        citation: citation.nil? ? nil : Model::Validation.present_string!(citation, field: "citation"),
        label: Model::Validation.present_string!(label, field: "label"),
        sense: sense
      )
    end

    # Absent when not held: a citation standing in no sense serialises
    # exactly as before senses existed (no nil key).
    def to_h(&)
      hash = super()
      hash.delete(:sense) if sense.nil?
      block_given? ? hash.to_h(&) : hash
    end
  end

  # One numbered sense of a dictionary entry, in the entry's own order: the
  # numeral upstream prints (+label+ — "VI", "a"; nil for an unnumbered
  # sense), its +path+ down the sense tree ("VI.a"), its depth (+level+,
  # upstream's own level where it gives one) and a short +gloss+ — the
  # sense's opening words (nil when it opens with none).
  DictionarySense = Data.define(:label, :path, :level, :gloss) do
    def initialize(label:, path:, level:, gloss: nil)
      raise ValidationError, "level must be a positive Integer" unless level.is_a?(Integer) && level.positive?

      super(
        label: label.nil? ? nil : Model::Validation.present_string!(label, field: "label"),
        path: Model::Validation.present_string!(path, field: "path"),
        level: level,
        gloss: gloss.nil? ? nil : Model::Validation.nfc_text!(gloss, field: "gloss")
      )
    end
  end

  # One descendant reflex a reconstruction entry names (P14-1): a worded
  # node of the kaikki `descendants` tree, flattened depth-first — the
  # machine-readable edge of the reconstruction crosswalk. The citation
  # pattern exactly: the parser mints it, the loader persists it, and
  # resolution against in-catalog lemmas happens at QUERY time only
  # (architecture §12) — nothing resolved is ever stored.
  #
  # - +lang_code+: the upstream Wiktionary code verbatim ("cu", "la",
  #   "zlw-ocs", even the lone malformed "ML." — canonical means canonical).
  # - +language+: the catalog-side language tag the fold and the crosswalk
  #   join speak — the parser's map for codes that differ (cu→chu, la→lat,
  #   sa→san), identity for shape-valid codes, nil for unmappable ones
  #   (nil = display-only, never a join candidate).
  # - +word+: the reflex verbatim, NFC (proto-to-proto reflexes keep their
  #   leading asterisk — upstream writes "*bogъ" under a PIE entry).
  # - +roman+: the upstream romanization when present — load-bearing for
  #   scripts the catalog's gold lemmas romanize (Gothic 𐌲𐌿𐌸 is unfindable;
  #   its roman "guþ" is a gold lemma).
  # - +word_folded+/+roman_folded+: conventions §9 search forms (leading
  #   asterisk stripped first — the define/etym query convention), folded
  #   with +language+; nil when unfoldable or when the fold comes out empty.
  # - +borrowed+ (P17-3): true when the upstream node carries a loan marker
  #   in raw_tags/tags ("borrowed", "learned borrowing" — the parser's
  #   /borrow/i census), false when parsed without one. The stored column
  #   is additionally nullable — NULL = "row predates the flag-aware
  #   reparse", an honest absence the parser itself never mints.
  # - +lang_name+ (P18-4): the upstream node's human `lang` name verbatim
  #   (NFC) — "Old Ruthenian" next to lang_code "zle-ort". NOT persisted per
  #   row and NOT part of the entry ContentHash (display metadata, not
  #   content identity): the loader aggregates it into the language_names
  #   census, which is what `nabu language` reads.
  # - +relation+ (migration 046): the typed edge, nil when the parser
  #   states none (every descendants-tree, MW, DÉRom and WOLD row). The
  #   ETYMON_RELATIONS (the kaikki etymology templates inh/der/bor/lbor)
  #   point UP — the named word is the owning entry's own ancestor or
  #   donor — so the descent walks skip them (Store::DictionaryReflex
  #   .descent). "cognate" (Lewis & Short's cognate chains) is
  #   direction-free, the MW cognate rows' standing.
  # - +attested+ / +attested_year+ (migration 046): the verbatim
  #   first-attestation date upstream prints for this reflex (DÉRom's
  #   "dp. 1220") and its parsed lower-bound year (nil when unparseable —
  #   the verbatim text stays the record).
  DictionaryReflex = Data.define(:lang_code, :language, :word, :roman,
                                 :word_folded, :roman_folded, :borrowed, :uncertain, :lang_name,
                                 :relation, :attested, :attested_year) do
    def initialize(lang_code:, word:, language: nil, roman: nil, word_folded: nil,
                   roman_folded: nil, borrowed: false, uncertain: false, lang_name: nil,
                   relation: nil, attested: nil, attested_year: nil)
      unless [true, false].include?(borrowed)
        raise ValidationError, "borrowed must be true or false (parser-minted reflexes are never NULL)"
      end
      unless [true, false].include?(uncertain)
        raise ValidationError, "uncertain must be true or false (parser-minted reflexes are never NULL)"
      end
      unless relation.nil? || DictionaryReflex::RELATIONS.include?(relation)
        raise ValidationError,
              "relation must be one of #{DictionaryReflex::RELATIONS.join(', ')} (got #{relation.inspect})"
      end
      unless attested_year.nil? || attested_year.is_a?(Integer)
        raise ValidationError, "attested_year must be an Integer or nil"
      end

      super(
        lang_code: Model::Validation.present_string!(lang_code, field: "lang_code"),
        language: language.nil? ? nil : Model::Validation.language!(language),
        word: Model::Validation.nfc_text!(word, field: "word"),
        roman: roman.nil? ? nil : Model::Validation.nfc_text!(roman, field: "roman"),
        word_folded: word_folded.nil? ? nil : Model::Validation.nfc_text!(word_folded, field: "word_folded"),
        roman_folded: roman_folded.nil? ? nil : Model::Validation.nfc_text!(roman_folded, field: "roman_folded"),
        borrowed: borrowed,
        uncertain: uncertain,
        lang_name: lang_name.nil? ? nil : Model::Validation.nfc_text!(lang_name, field: "lang_name"),
        relation: relation,
        attested: attested.nil? ? nil : Model::Validation.nfc_text!(attested, field: "attested"),
        attested_year: attested_year
      )
    end

    # Does this row name the owning entry's own ancestor/donor (an UP
    # edge) rather than a descendant or cognate?
    def etymon? = DictionaryReflex::ETYMON_RELATIONS.include?(relation)
  end

  class DictionaryReflex
    ETYMON_RELATIONS = %w[inherited derived borrowed learned-borrowing].freeze
    RELATIONS = (ETYMON_RELATIONS + %w[cognate]).freeze
  end

  # One entry→entry cross-reference (P123-1): a MACHINE-READABLE pointer
  # the entry makes to another headword of the same dictionary (LSJ <xr>,
  # JMdict <xref>/<ant>, kaikki synonyms/antonyms/related). The citation
  # pattern again — the parser mints it, the loader persists it and
  # resolves the TO entry by folded headword (unique match only).
  # P124-3 widens the shape: id-keyed pointers (+target_id+) and pointers
  # into ANOTHER dictionary (+to_dictionary+).
  #
  # - +kind+: the pointer class — normalized (see, equals, variant,
  #   false-reading, gloss, like, synonym, antonym, related, cf., q.v.)
  #   or the upstream relation type verbatim where it is already a
  #   controlled vocabulary (AED root/rootOf/partOf…, TLS hypernymy…,
  #   Unihan kSemanticVariant, the OSHB xref's bdb/twot).
  # - +label+: the pointer as the dictionary prints it ("v. μῦθος") — what
  #   renders when the target is not resolvable.
  # - +target+: the pointed-at headword as displayed (NFC).
  # - +target_folded+: its search form in the dictionary language — the
  #   resolution key; nil when the fold comes out empty.
  # - +target_id+ (P124-3): the target's UPSTREAM entry id, for
  #   dictionaries that point by id rather than headword (AED's
  #   <ref target="tla…">). When set it is THE resolution key (matched
  #   against entry_id) and target_folded stays nil.
  # - +to_dictionary+ (P124-3): the target dictionary's slug for a
  #   cross-DICTIONARY pointer (the OSHB xref's bdb/twot ids); nil means
  #   the entry's own dictionary.
  DictionaryCrossref = Data.define(:kind, :label, :target, :target_folded, :target_id, :to_dictionary) do
    def initialize(kind:, label:, target:, target_folded: nil, target_id: nil, to_dictionary: nil)
      super(
        kind: Model::Validation.present_string!(kind, field: "kind"),
        label: Model::Validation.nfc_text!(label, field: "label"),
        target: Model::Validation.nfc_text!(target, field: "target"),
        target_folded: target_folded.nil? ? nil : Model::Validation.nfc_text!(target_folded, field: "target_folded"),
        target_id: target_id && Model::Validation.present_string!(target_id, field: "target_id"),
        to_dictionary: to_dictionary && Model::Validation.present_string!(to_dictionary, field: "to_dictionary")
      )
    end
  end

  # One dictionary entry (P11-4): what the lexicon-tei parser yields and the
  # DictionaryLoader persists. NOT a passage — dictionaries are a separate
  # surface (improvements §1.3) with their own storage shape.
  #
  # - +entry_id+: the upstream entry id (@id, e.g. "n67485") — the stable
  #   upsert key within a dictionary.
  # - +key_raw+: the upstream @key verbatim (betacode in LSJ, homograph
  #   digits in Lewis & Short).
  # - +headword+: the Unicode NFC display form (betacode decoded).
  # - +headword_folded+: the lookup key, folded per conventions §9 with the
  #   entry's language — the same both-sides contract as lemma search, which
  #   is what lets a treebank lemma hit find its gloss.
  # - +gloss+: a short first gloss (best-effort; nil when the entry has none).
  # - +body+: the whole entry as structured plain text (sense labels on their
  #   own lines), Greek decoded, NFC.
  # - +citations+: DictionaryCitation values in entry order.
  # - +senses+: DictionarySense values in entry order — [] where the parser
  #   reads no sense structure; a citation's +sense+ indexes this list.
  # - +reflexes+: DictionaryReflex values in descendants-tree depth-first
  #   order (P14-1) — empty for every non-reconstruction shelf.
  # - +crossrefs+: DictionaryCrossref values in entry order (P123-1) —
  #   empty where the parser extracts none.
  # - +annotations+: the entry's categorical claims as upstream makes them
  #   (JMdict domain/usage/dialect labels, WOLD semantic fields, TLS
  #   concept assignments) — a JSON-shaped Hash, the Passage annotations
  #   contract at entry grain. Stored verbatim (annotations_json, NULL when
  #   empty) and projected into the entry facet surface under
  #   config/facet_map.yml's entry_fields by Store::EntryFacetBuilder.
  #
  # The P26-3 hbo/arc NFC exemption applies HERE too (P30-1 + P30-2,
  # independently required and identically shaped): Masoretic pointing is
  # not NFC-stable (dagesh ccc 21 written before vowel points ccc 10-19 —
  # measured: 3,217 of SDBH's 7,932 lemmas and 4,053/3,796/4,720 of the
  # OSHB lexicon's LexicalIndex/HebrewStrong/BDB headwords are non-NFC),
  # so an exempt-language entry's display text (headword/gloss/body) is
  # validated byte-verbatim exactly as Passage text is; headword_folded is
  # a SEARCH form and keeps the NFC contract for every language — the
  # exemption never widens to the lookup key.
  #
  # The per-SOURCE exemption (Normalize::NFC_EXEMPT_SOURCES) reaches an
  # entry the same way: an entry carries no URN naming its source, so the
  # parser of an exempt source names it (+source:+, its slug — not a
  # member, never stored; .with keeps it). Only the display text is
  # verbatim: senses, reflexes and cross-references are the parser's
  # readings of the entry and keep the NFC contract, as the key does.
  DictionaryEntry = Data.define(:entry_id, :key_raw, :language, :headword,
                                :headword_folded, :gloss, :body, :citations, :reflexes, :crossrefs,
                                :annotations, :senses) do
    def initialize(entry_id:, key_raw:, language:, headword:, headword_folded:, body:,
                   gloss: nil, citations: [], reflexes: [], crossrefs: [], annotations: {}, senses: [],
                   source: nil)
      unless citations.is_a?(Array) && citations.all?(Nabu::DictionaryCitation)
        raise ValidationError, "citations must be an Array of Nabu::DictionaryCitation"
      end
      unless reflexes.is_a?(Array) && reflexes.all?(Nabu::DictionaryReflex)
        raise ValidationError, "reflexes must be an Array of Nabu::DictionaryReflex"
      end
      unless crossrefs.is_a?(Array) && crossrefs.all?(Nabu::DictionaryCrossref)
        raise ValidationError, "crossrefs must be an Array of Nabu::DictionaryCrossref"
      end
      unless senses.is_a?(Array) && senses.all?(Nabu::DictionarySense)
        raise ValidationError, "senses must be an Array of Nabu::DictionarySense"
      end
      if citations.any? { |citation| citation.sense && citation.sense >= senses.size }
        raise ValidationError, "a citation names a sense the entry does not carry"
      end

      language = Model::Validation.language!(language)
      @source = source
      display_text = if Normalize.nfc_exempt?(language) || Normalize.nfc_exempt_source?(source)
                       Model::Validation.method(:verbatim_text!)
                     else
                       Model::Validation.method(:nfc_text!)
                     end
      super(
        entry_id: Model::Validation.present_string!(entry_id, field: "entry_id"),
        key_raw: Model::Validation.present_string!(key_raw, field: "key_raw"),
        language: language,
        headword: display_text.call(headword, field: "headword"),
        headword_folded: Model::Validation.nfc_text!(headword_folded, field: "headword_folded"),
        gloss: gloss.nil? ? nil : display_text.call(gloss, field: "gloss"),
        body: display_text.call(body, field: "body"),
        citations: citations.freeze,
        reflexes: reflexes.freeze,
        crossrefs: crossrefs.freeze,
        annotations: Model::Validation.json_hash!(annotations, field: "annotations").freeze,
        senses: senses.freeze
      )
    end

    # The source slug the parser named (+source:+), or nil.
    attr_reader :source

    # Data#with re-validates through #initialize: the source rides along,
    # so a verbatim entry stays valid when a field is replaced.
    def with(**changes) = self.class.new(**to_h, senses: senses, **changes, source: @source)

    # Absent when not held: an entry without senses serialises exactly as
    # before senses existed (no empty key).
    def to_h(&)
      hash = super()
      hash.delete(:senses) if senses.empty?
      block_given? ? hash.to_h(&) : hash
    end
  end
end
