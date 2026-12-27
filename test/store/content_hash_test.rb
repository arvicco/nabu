# frozen_string_literal: true

require "test_helper"

# ContentHash is a PERSISTENT FORMAT (its own header note): P14-1 adds
# reflexes to dictionary entries, and the encoding appends them ONLY when
# non-empty so every reflex-less entry on every existing shelf keeps its
# stored sha — no revision storm on the next full load. The hex pins below
# were computed BEFORE the reflex field existed; they must never change.
class ContentHashTest < Minitest::Test
  def citation
    Nabu::DictionaryCitation.new(urn_raw: "urn:cts:x:y", cts_work: "urn:cts:x",
                                 citation: "1.1", label: "X 1.1")
  end

  def entry(**overrides)
    Nabu::DictionaryEntry.new(
      entry_id: "богъ:noun", key_raw: "богъ", language: "chu",
      headword: "богъ", headword_folded: "богъ",
      gloss: "god", body: "Inherited from Proto-Slavic *bogъ.\ngod",
      citations: [citation], **overrides
    )
  end

  def reflex(**overrides)
    Nabu::DictionaryReflex.new(
      lang_code: "cu", language: "chu", word: "богъ",
      roman: nil, word_folded: "богъ", roman_folded: nil, **overrides
    )
  end

  # The pre-P14-1 pins: reflex-less entries hash EXACTLY as they always did.
  def test_reflexless_entry_sha_is_pinned_pre_reflex_encoding
    assert_equal "5f8a81bdf8d59d25a731716491920e651e9ed5f93b8f7fe772e38efc9b7c9844",
                 Nabu::Store::ContentHash.dictionary_entry(entry)
  end

  def test_minimal_reflexless_entry_sha_is_pinned_pre_reflex_encoding
    minimal = Nabu::DictionaryEntry.new(
      entry_id: "a", key_raw: "a", language: "chu",
      headword: "a", headword_folded: "a", body: "b"
    )
    assert_equal "c3fd41c44df7f12c696f6ef60d5c591719aa0704d96f2af994657eaac5a8671b",
                 Nabu::Store::ContentHash.dictionary_entry(minimal)
  end

  def test_reflexes_are_content
    with_reflex = entry(reflexes: [reflex])
    assert_equal Nabu::Store::ContentHash.dictionary_entry(with_reflex),
                 Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex]))
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry),
                 Nabu::Store::ContentHash.dictionary_entry(with_reflex)
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex(word: "боже", word_folded: "боже")]))
  end

  # P17-3: the borrowed flag is DELIBERATELY part of the reflex encoding —
  # the flag-aware reparse changes the sha of every reflex-carrying entry,
  # which is exactly what re-mints their revisions (and thus backfills
  # migration 010's column) at the next owner-fired parse-only resync.
  # Reflex-less entries stay pinned above, byte for byte.
  def test_borrowed_is_content_on_reflex_carrying_entries_only
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex(borrowed: false)])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex(borrowed: true)]))
  end

  # P18-4: lang_name is DELIBERATELY NOT content — it feeds the derived
  # language_names census, not entry identity. The name-aware parse must not
  # revise a single stored entry (no revision storm; the census recovers at
  # any rebuild/resync regardless).
  def test_lang_name_is_display_metadata_never_content
    assert_equal Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex])),
                 Nabu::Store::ContentHash.dictionary_entry(
                   entry(reflexes: [reflex(lang_name: "Old Church Slavonic")])
                 )
  end

  # P123-1: cross-references are content, appended only when present —
  # the pins above (crossref-less entries) are untouched by construction.
  def crossref(target = "богъ")
    Nabu::DictionaryCrossref.new(kind: "synonym", label: "synonym #{target}", target: target,
                                 target_folded: target)
  end

  def test_crossrefs_are_content_and_absent_crossrefs_change_nothing
    plain = Nabu::Store::ContentHash.dictionary_entry(entry)
    assert_equal plain, Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: []))
    with = Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref]))
    refute_equal plain, with
    assert_equal with, Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref]))
    refute_equal with, Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref("богы")]))
  end

  def test_crossrefs_never_collide_with_a_reflex_encoding
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref]))
  end

  # P124-3: the id-keyed pointer field (target_id) enters the
  # encoding ONLY when set — a P123-1 headword-keyed crossref keeps the sha
  # pinned here (computed before those fields existed): no revision storm
  # on LSJ / JMdict / recon.
  def test_headword_keyed_crossref_sha_is_pinned_pre_target_id_encoding
    assert_equal "baec93bf1b5840dd692bb71b43076bd5a169d90091a19e4eeaede00813137962",
                 Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref]))
  end

  def test_a_target_id_is_content
    id_keyed = Nabu::DictionaryCrossref.new(kind: "synonym", label: "synonym богъ", target: "богъ",
                                            target_folded: "богъ", target_id: "tla1")
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [id_keyed]))
  end

  # The etymology-mining fields (relation, attested, attested_year) join
  # the reflex encoding ONLY when set: every reflex row minted before they
  # existed keeps this sha (computed before the fields existed) — no
  # revision storm on the shelves that mint none.
  def test_a_relationless_undated_reflex_sha_is_pinned_pre_relation_encoding
    assert_equal "3fe63b8a49a194405ab247348adf0cbce56121b28bee7f69e30532ef2b12b58d",
                 Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex]))
  end

  def test_relation_and_attestation_are_content
    plain = Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex]))
    refute_equal plain, Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex(relation: "inherited")]))
    refute_equal plain, Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex(attested: "dp. 1220")]))
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(reflexes: [reflex(attested: "dp. 1220")])),
                 Nabu::Store::ContentHash.dictionary_entry(
                   entry(reflexes: [reflex(attested: "dp. 1220", attested_year: 1220)])
                 )
  end

  def test_a_target_dictionary_is_content
    within = Nabu::DictionaryCrossref.new(kind: "bdb", label: "BDB a", target: "a", target_id: "a")
    across = within.with(to_dictionary: "bdb")
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [within])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [across]))
  end

  # The entry-facet seam: annotations are content (a reparse that mines a
  # new label re-mints the entry, which is what lands its facet rows),
  # appended ONLY when present — every pin above holds byte for byte.
  def test_annotations_are_content_and_absent_annotations_change_nothing
    plain = Nabu::Store::ContentHash.dictionary_entry(entry)
    assert_equal plain, Nabu::Store::ContentHash.dictionary_entry(entry(annotations: {}))
    with = Nabu::Store::ContentHash.dictionary_entry(entry(annotations: { "field" => ["Buddhism"] }))
    refute_equal plain, with
    assert_equal with, Nabu::Store::ContentHash.dictionary_entry(entry(annotations: { "field" => ["Buddhism"] }))
    refute_equal with, Nabu::Store::ContentHash.dictionary_entry(entry(annotations: { "field" => ["law"] }))
  end

  def test_annotations_never_collide_with_a_crossref_encoding
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(crossrefs: [crossref])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(annotations: { "crossrefs" => ["богъ"] }))
  end

  # The sense tree is content (a reparse that reads it re-mints the entry,
  # which is what lands its sense rows), appended ONLY when present, and a
  # citation's sense joins its encoding only when set — every pin above
  # holds byte for byte.
  def sense(label = "I")
    Nabu::DictionarySense.new(label: label, path: label, level: 1, gloss: "god")
  end

  def test_senses_are_content_and_absent_senses_change_nothing
    plain = Nabu::Store::ContentHash.dictionary_entry(entry)
    assert_equal plain, Nabu::Store::ContentHash.dictionary_entry(entry(senses: []))
    with = Nabu::Store::ContentHash.dictionary_entry(entry(senses: [sense]))
    refute_equal plain, with
    refute_equal with, Nabu::Store::ContentHash.dictionary_entry(entry(senses: [sense("II")]))
    placed = entry(senses: [sense], citations: [citation.with(sense: 0)])
    refute_equal with, Nabu::Store::ContentHash.dictionary_entry(placed)
  end

  def test_senses_never_collide_with_an_annotation_encoding
    refute_equal Nabu::Store::ContentHash.dictionary_entry(entry(senses: [sense])),
                 Nabu::Store::ContentHash.dictionary_entry(entry(annotations: { "senses" => ["I"] }))
  end

  def annotated_passage
    Nabu::Passage.new(urn: "urn:nabu:test:a:1", language: "grc", text: "μῆνιν ἄειδε",
                      annotations: { "upos" => "NOUN", "feats" => { "Number" => "Sing", "Case" => "Acc" } },
                      sequence: 3)
  end

  # The passage encoding is persistent too: pinned before the loader
  # started handing in its once-serialized annotations.
  def test_passage_sha_is_pinned
    assert_equal "94eef27829eadef30b903c2f425fb4189a90c70425db78daedf042e8a35b61cc",
                 Nabu::Store::ContentHash.passage(annotated_passage)
  end

  # The loader serializes a passage's annotations once and feeds the same
  # string to the sha and the stored column; the precomputed form must hash
  # exactly as the self-serialized one.
  def test_passage_sha_accepts_the_precomputed_annotations_json
    json = Nabu::Store::ContentHash.canonical_json(annotated_passage.annotations)

    assert_equal Nabu::Store::ContentHash.passage(annotated_passage),
                 Nabu::Store::ContentHash.passage(annotated_passage, annotations_json: json)
  end
end
