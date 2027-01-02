# frozen_string_literal: true

require "test_helper"

# DictionaryEntry + DictionaryReflex (P14-1): the reconstruction shelf adds
# machine-readable descendant edges (reflexes) to dictionary entries — the
# citation pattern exactly: a validated value the parser mints and the
# loader persists, resolved at query time only.
class DictionaryEntryTest < Minitest::Test
  def reflex(**overrides)
    Nabu::DictionaryReflex.new(
      lang_code: "cu", language: "chu", word: "богъ",
      roman: nil, word_folded: "богъ", roman_folded: nil, **overrides
    )
  end

  def entry(**overrides)
    Nabu::DictionaryEntry.new(
      entry_id: "bogъ:noun", key_raw: "bogъ", language: "sla-pro",
      headword: "bogъ", headword_folded: "bogъ", body: "god", **overrides
    )
  end

  # --- DictionaryReflex ---------------------------------------------------------

  def test_reflex_carries_upstream_code_mapped_language_and_folds
    r = reflex
    assert_equal "cu", r.lang_code
    assert_equal "chu", r.language
    assert_equal "богъ", r.word
    assert_equal "богъ", r.word_folded
    assert_nil r.roman
    assert_nil r.roman_folded
  end

  def test_reflex_roman_and_its_fold_travel_together
    r = reflex(lang_code: "got", language: "got", word: "𐌲𐌿𐌸",
               roman: "guþ", word_folded: "𐌲𐌿𐌸", roman_folded: "guþ")
    assert_equal "guþ", r.roman
    assert_equal "guþ", r.roman_folded
  end

  def test_reflex_requires_word_and_codes
    assert_raises(Nabu::ValidationError) { reflex(word: "") }
    assert_raises(Nabu::ValidationError) { reflex(lang_code: nil) }
    assert_raises(Nabu::ValidationError) { reflex(language: "Not A Code") }
  end

  # The etymology-mining fields: a typed relation (closed vocabulary), the
  # verbatim first-attestation date and its parsed lower-bound year.
  def test_reflex_relation_and_attestation_default_absent
    r = reflex
    assert_nil r.relation
    assert_nil r.attested
    assert_nil r.attested_year
  end

  def test_reflex_carries_a_closed_vocabulary_relation
    Nabu::DictionaryReflex::RELATIONS.each do |relation|
      assert_equal relation, reflex(relation: relation).relation
    end
    assert_raises(Nabu::ValidationError) { reflex(relation: "descends-somehow") }
  end

  def test_etymon_relations_name_the_entrys_own_ancestor_or_donor
    assert_equal %w[inherited derived borrowed learned-borrowing], Nabu::DictionaryReflex::ETYMON_RELATIONS
    assert reflex(relation: "inherited").etymon?
    refute reflex(relation: "cognate").etymon?
    refute reflex.etymon?
  end

  def test_reflex_carries_verbatim_attestation_and_its_year
    r = reflex(attested: "dp. 1220", attested_year: 1220)
    assert_equal "dp. 1220", r.attested
    assert_equal 1220, r.attested_year
    assert_raises(Nabu::ValidationError) { reflex(attested_year: "1220") }
    assert_raises(Nabu::ValidationError) { reflex(attested: "") }
  end

  # --- DictionaryEntry#reflexes ---------------------------------------------------

  def test_entry_reflexes_default_empty_and_frozen
    assert_equal [], entry.reflexes
    assert entry.reflexes.frozen?
  end

  def test_entry_accepts_reflexes_and_rejects_non_reflex_values
    e = entry(reflexes: [reflex])
    assert_equal ["богъ"], e.reflexes.map(&:word)
    assert e.reflexes.frozen?

    assert_raises(Nabu::ValidationError) { entry(reflexes: ["not a reflex"]) }
    assert_raises(Nabu::ValidationError) { entry(reflexes: nil) }
  end

  # --- DictionaryEntry#annotations (the entry-facet seam) -----------------------

  # Per-entry categorical claims upstream makes (JMdict <field>, WOLD
  # Semantic_field, TLS concepts) ride a JSON-shaped annotations hash —
  # the passage annotations contract at entry grain; default empty.
  def test_entry_annotations_default_empty_and_frozen
    assert_equal({}, entry.annotations)
    assert entry.annotations.frozen?
  end

  def test_entry_accepts_json_shaped_annotations
    e = entry(annotations: { "field" => %w[computing medicine],
                             "concept" => [{ "value" => "WORLD", "ref" => "uuid-1" }] })
    assert_equal %w[computing medicine], e.annotations["field"]
    assert_raises(Nabu::ValidationError) { entry(annotations: nil) }
    assert_raises(Nabu::ValidationError) { entry(annotations: ["field"]) }
    assert_raises(Nabu::ValidationError) { entry(annotations: { "x" => Object.new }) }
  end

  def test_reconstruction_language_codes_pass_validation
    %w[sla-pro ine-pro gem-pro].each do |code|
      assert_equal code, entry(language: code).language
    end
  end

  # --- the hbo/arc NFC exemption on the dictionary surface (P30-2) ---------------

  # Masoretic pointing is not NFC-stable (dagesh ccc 21 written before vowel
  # points ccc 10-19); the P26-3 owner ruling stores hbo/arc bytes verbatim.
  # Passage already routes exempt text through verbatim validation — the
  # dictionary surface must too, or no pointed Hebrew headword could ever
  # construct. בֹּהוּ below is a real SDBH lemma in upstream byte order.
  BOHU = "בֹּהוּ"

  def test_exempt_language_entries_accept_non_nfc_hebrew_byte_verbatim
    refute BOHU.unicode_normalized?(:nfc), "the fixture premise: upstream mark order is not NFC"
    e = entry(language: "hbo", headword: BOHU, key_raw: BOHU,
              headword_folded: "בהו", body: "glosses: emptiness #{BOHU}")
    assert_equal BOHU, e.headword, "bytes exactly as upstream shipped them"
    assert_includes e.body, BOHU
    assert e.headword_folded.unicode_normalized?(:nfc), "the search form keeps the NFC contract"
  end

  def test_exempt_language_gloss_is_verbatim_too
    e = entry(language: "arc", gloss: BOHU)
    assert_equal BOHU, e.gloss
  end

  def test_non_exempt_languages_still_reject_non_nfc_text
    assert_raises(Nabu::ValidationError) { entry(language: "grc", headword: BOHU) }
    assert_raises(Nabu::ValidationError) { entry(language: "grc", body: BOHU) }
  end

  def test_exempt_entries_still_reject_empty_and_invalid_text
    assert_raises(Nabu::ValidationError) { entry(language: "hbo", headword: "") }
    assert_raises(Nabu::ValidationError) { entry(language: "hbo", body: "") }
    assert_raises(Nabu::ValidationError) { entry(language: "hbo", headword: "\xC3".b) }
  end

  # --- The P30-1 NFC exemption (Normalize::NFC_EXEMPT_LANGUAGES) ------------------

  # Upstream Masoretic bytes: bet + dagesh (ccc 21) BEFORE qamats (ccc 18) —
  # the mark order the WLC and the OSHB lexicon ship, which NFC would reorder
  # (the P26-3 owner ruling). Measured upstream: 4,053 LexicalIndex / 3,796
  # HebrewStrong / 4,720 BDB headwords are not NFC-normalized.
  # בָּרָא exactly as LexicalIndex.xml ships it: bet, dagesh, qamats, resh,
  # qamats, alef - spelled in escapes so no editor can silently reorder it.
  MASORETIC = "\u05D1\u05BC\u05B8\u05E8\u05B8\u05D0"

  def test_exempt_language_headword_gloss_and_body_stay_byte_verbatim
    refute MASORETIC.unicode_normalized?(:nfc), "the exemplar must exercise the exemption"
    %w[hbo arc].each do |language|
      e = entry(language: language, headword: MASORETIC, headword_folded: "ברא",
                gloss: MASORETIC, body: MASORETIC)
      assert_equal MASORETIC.bytes, e.headword.bytes, "#{language} headword must keep upstream byte order"
      assert_equal MASORETIC.bytes, e.gloss.bytes
      assert_equal MASORETIC.bytes, e.body.bytes
    end
  end

  def test_non_exempt_language_still_rejects_non_nfc_text
    assert_raises(Nabu::ValidationError) { entry(headword: MASORETIC) }
    assert_raises(Nabu::ValidationError) { entry(body: MASORETIC) }
    assert_raises(Nabu::ValidationError) { entry(gloss: MASORETIC) }
  end

  def test_exempt_language_headword_folded_stays_nfc_checked
    # The search form is minted NFC for every language (Normalize.search_form);
    # the exemption never widens to the folded lookup key.
    assert_raises(Nabu::ValidationError) do
      entry(language: "hbo", headword: MASORETIC, headword_folded: MASORETIC)
    end
  end

  # --- the per-SOURCE NFC exemption (Normalize::NFC_EXEMPT_SOURCES) -----------------

  # The Madras Tamil Lexicon's transliteration line "- kōṇ," exactly as the
  # copy writes it (docs/கோண்): a precomposed ō, then n + U+0323 — bytes NFC
  # would compose to ṇ. An entry has no URN, so its parser names the source.
  KON = "- kōṇ,"

  def test_an_exempt_source_keeps_its_display_text_byte_verbatim
    refute KON.unicode_normalized?(:nfc), "the exemplar must exercise the exemption"
    e = entry(language: "ta", body: KON, gloss: KON, source: "madras-lexicon")
    assert_equal KON.bytes, e.body.bytes
    assert_equal KON.bytes, e.gloss.bytes
    assert_equal "madras-lexicon", e.source
    assert_equal KON.bytes, e.with(annotations: { "pos" => "noun" }).body.bytes, "with keeps the exemption"
    assert_equal entry(language: "ta"), entry(language: "ta", source: "madras-lexicon"), "the source is not a member"
  end

  def test_a_source_off_the_list_still_rejects_non_nfc_text
    assert_raises(Nabu::ValidationError) { entry(language: "ta", body: KON) }
    assert_raises(Nabu::ValidationError) { entry(language: "ta", body: KON, source: "tamilex") }
    assert_raises(Nabu::ValidationError) do
      entry(language: "ta", headword_folded: KON, source: "madras-lexicon")
    end
  end

  # --- senses: absent when not held ----------------------------------------------

  # A citation with no sense and an entry with no senses serialise exactly
  # as before senses existed: the keys are absent, never nil or empty, so
  # every shelf that reads no senses parses byte-identically.
  def test_a_citation_without_a_sense_carries_no_sense_key
    plain = Nabu::DictionaryCitation.new(urn_raw: "u", cts_work: nil, citation: nil, label: "X 1")
    assert_equal({ urn_raw: "u", cts_work: nil, citation: nil, label: "X 1" }, plain.to_h)
    assert_equal 2, plain.with(sense: 2).to_h.fetch(:sense)
  end

  def test_an_entry_without_senses_carries_no_senses_key
    refute entry.to_h.key?(:senses)
    sense = Nabu::DictionarySense.new(label: "I", path: "I", level: 1, gloss: "god")
    assert_equal [sense], entry(senses: [sense]).to_h.fetch(:senses)
  end
end
