# frozen_string_literal: true

require "test_helper"

# Nabu::LemmaKeys' fold of a lemma into its index key — the one fold both
# sides of the lemma index read (the stored key, Store::Indexer; the query,
# Query::LemmaSearch). The Tibetan lemmas are the Classical Tibetan
# Corpus's own (test/fixtures/classical-tibetan: འགྲོ་ is the lemma of
# སོང་བ་ in mila:011a, དུ་√case of ར་ in bu_ston:001a).
class LemmaKeysTest < Minitest::Test
  def key_form(lemma) = Nabu::LemmaKeys.key_form(lemma)

  def fold(lemma, language: "xct") = Nabu::LemmaKeys.fold(lemma, language: language)

  # -- the Tibetan citation form ---------------------------------------------

  def test_a_final_tsheg_is_not_part_of_the_key
    assert_equal "འགྲོ", key_form("འགྲོ་")
    assert_equal "འགྲོ", key_form("འགྲོ")
    assert_equal "འགྲོ་དོན", key_form("འགྲོ་དོན་"), "only the closing tsheg goes; inner ones stay"
    assert_equal fold("འགྲོ"), fold("འགྲོ་"), "typed with or without the tsheg, one key"
  end

  # The Classical Tibetan Corpus marks its grammatical morphemes' lemmas
  # with √ and a tag (དུ་√case, ནས་√cv, གསུང་√1 — upstream's marking, the
  # tokens whose relation is `root`): the tag is not part of the word.
  def test_upstreams_grammatical_marking_is_not_part_of_the_key
    assert_equal "དུ", key_form("དུ་√case")
    assert_equal "འང", key_form("འང་√cl་")
    assert_equal "གསུང", key_form("གསུང་√1")
    assert_equal fold("དུ"), fold("དུ་√case")
  end

  def test_other_scripts_keep_their_lemma_whole
    assert_equal "√gam", key_form("√gam"), "a Sanskrit root lemma is the lemma itself"
    assert_equal "λέγω", key_form("λέγω")
    assert_equal "", key_form("")
  end

  def test_fold_is_the_search_form_of_the_key
    assert_equal Nabu::Normalize.search_form("λέγω", language: "grc"), fold("λέγω", language: "grc")
    assert_equal Nabu::Normalize.search_form("འགྲོ", language: "xct"), fold("འགྲོ་")
  end

  # -- the extrabiblical keys --------------------------------------------------

  # Mesha Stele line 2 (tf/0.2): אבי is two words, אב (>B subs) and the
  # 1sg suffix י (J prps); the suffix mints no key, the independent
  # pronoun אנך (>NKJ prps) and the noun do.
  def test_extrabiblical_reads_lex_utf8_and_skips_bound_suffixes
    spec = Nabu::LemmaKeys.spec_for("extrabiblical")
    assert_equal %w[אב], Nabu::LemmaKeys.lemmas({ "lex" => ">B", "lex_utf8" => "אב", "sp" => "subs" }, spec)
    assert_empty Nabu::LemmaKeys.lemmas({ "lex" => "J", "lex_utf8" => "י", "sp" => "prps" }, spec)
    assert_equal %w[אנכי], Nabu::LemmaKeys.lemmas({ "lex" => ">NKJ", "lex_utf8" => "אנכי", "sp" => "prps" }, spec)
    assert_empty Nabu::LemmaKeys.lemmas({ "lex" => "=", "sp" => "advb" }, spec), "an unidentified word has no lexeme"
    assert_equal %w[אב], Nabu::LemmaKeys.lemmas({ "lemma" => "אב" }, Nabu::LemmaKeys::DEFAULT)
  end

  # -- the etcbc-syriac keys ---------------------------------------------------

  # The ETCBC Syriac Corpus gives each word's lexeme only in the ETCBC
  # transcription (lex ">LH" for ܐܠܗܐ, Exodus 2:25); the key is the same
  # lexeme in Syriac script, its "=" homograph mark dropped.
  def test_etcbc_syriac_reads_lex_in_syriac_script
    spec = Nabu::LemmaKeys.spec_for("etcbc-syriac")
    assert_equal %w[ܐܠܗ], Nabu::LemmaKeys.lemmas({ "form" => "ܐܠܗܐ", "lex" => ">LH", "g_lex" => ">LH" }, spec)
    assert_equal %w[ܗܘܝ], Nabu::LemmaKeys.lemmas({ "form" => "ܗܘܐ", "lex" => "HWJ" }, spec)
    assert_equal %w[ܥܪܕ], Nabu::LemmaKeys.lemmas({ "lex" => "<RD=" }, spec), "the homograph mark is not the word"
    assert_empty Nabu::LemmaKeys.lemmas({ "lemma" => "ܐܠܗܐ" }, spec), "a registered source reads only its key"
  end

  # The transcription table is upstream's own: every word of the fixture
  # (tf/0.92 slices) spelled in the transcription (g_cons) reads, through
  # the table, as upstream's Syriac spelling of the same word (the token's
  # form, g_cons_utf8) — every letter of the 22 the lexemes use.
  def test_the_syriac_transcription_table_reproduces_upstreams_own_spelling
    adapter = Nabu::Adapters::EtcbcSyriac.new
    tokens = adapter.discover(Nabu::TestSupport.fixtures("etcbc-syriac")).flat_map do |ref|
      adapter.parse(ref).passages.flat_map { |passage| passage.annotations.fetch("tokens") }
    end
    # A suffix the text does not write (lex J "me", ls sffx, no g_cons)
    # has a lexeme and no spelling: 19 of the fixture's 4,107 words.
    tokens = tokens.select { |token| token["g_cons"] }
    assert_operator tokens.size, :>, 4000
    letters = tokens.flat_map { |token| token["g_cons"].to_s.chars }.uniq
    assert_equal Nabu::LemmaKeys::ETCBC_SYRIAC.keys.sort, letters.sort
    tokens.each do |token|
      assert_equal token["form"], Nabu::LemmaKeys.etcbc_syriac(token["g_cons"]), token["g_cons"]
    end
  end

  # -- the query side ----------------------------------------------------------

  def test_query_variants_lead_with_the_typed_forms_generic_fold
    assert_equal Nabu::Normalize.query_forms("λέγω"), Nabu::LemmaKeys.query_variants("λέγω"),
                 "a lemma outside Tibetan folds exactly as before"
    assert_equal Nabu::Normalize.query_forms("འགྲོ").first, Nabu::LemmaKeys.query_variants("འགྲོ").first
  end

  # An index built before the key fold stores the tsheg-closed lemma; one
  # built after stores the bare one. A query typed either way reaches both.
  def test_query_variants_reach_the_key_with_and_without_the_tsheg
    stored_before = Nabu::Normalize.search_form("འགྲོ་", language: "xct")
    stored_after = fold("འགྲོ་")
    refute_equal stored_before, stored_after

    %w[འགྲོ འགྲོ་].each do |typed|
      variants = Nabu::LemmaKeys.query_variants(typed)
      assert_includes variants, stored_before, "#{typed} reaches the index as it is today"
      assert_includes variants, stored_after, "#{typed} reaches the index after the next rebuild"
    end
  end

  def test_query_variants_of_a_marked_lemma_reach_its_stored_key
    variants = Nabu::LemmaKeys.query_variants("དུ")
    assert_includes variants, fold("དུ་√case"), "after the next rebuild the bare form finds the marked lemma"
    assert_includes Nabu::LemmaKeys.query_variants("དུ་√case"), fold("དུ"),
                    "the marked lemma typed in full reaches the key the next rebuild writes"
  end
end
