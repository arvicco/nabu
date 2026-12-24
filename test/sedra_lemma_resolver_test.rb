# frozen_string_literal: true

require "test_helper"

# Nabu::SedraLemmaResolver — the SEDRA form resolver behind the silver lemma
# lane for Classical Syriac: an exact match of each token's consonantal form
# (vowel points, seyame and other marks stripped by the search fold) against
# SEDRA's word-form table, answering the lexeme's headword. Fixture: a real
# row trim of the Sedra 5.0 release (test/fixtures/sedra-lemmas/README.md).
class SedraLemmaResolverTest < Minitest::Test
  FIXTURE = File.expand_path("fixtures/sedra-lemmas", __dir__)
  AMOS = "ܘܐܣܩܘ ܡܢ ܚܡܝܥܐ ܬܘܕܝܬܐ ܘܢܕܘܪܘ ܢܕܪ̈ܐ ܘܫܠܡܘ ܡܛܠ ܕܗܟܢܐ ܪܚܡܬܘܢ ܒܢ̈ܝ ܐܝܣܪܐܝܠ ܐܡܪ ܡܪܝܐ"

  def resolver
    @resolver ||= Nabu::SedraLemmaResolver.load(FIXTURE)
  end

  def test_load_reads_the_release_and_counts_its_forms
    assert_equal "5.0", resolver.release
    assert_equal 33, resolver.word_rows
    assert_equal 15, resolver.form_count,
                 "one key per distinct folded consonantal form (the 16 sample tokens less the one SEDRA lacks)"
  end

  def test_unique_forms_resolve_to_the_lexeme_headword
    tokens = resolver.resolve("ܘܐܣܩܘ ܡܢ ܚܡܝܥܐ")
    assert_equal [%w[ܘܐܣܩܘ ܣܠܩ X], %w[ܡܢ ܡܢ X], %w[ܚܡܝܥܐ ܚܡܝܥܐ X]], tokens
  end

  def test_homograph_lexemes_sharing_one_folded_headword_are_one_lemma
    assert_equal 4, resolver.lexeme_ids("ܡܢ").size, "four SEDRA lexemes spell ܡܢ"
    assert_equal [%w[ܡܢ ܡܢ X]], resolver.resolve("ܡܢ")
  end

  def test_a_token_with_no_sedra_form_is_kept_without_a_lemma
    assert_equal [["ܘܢܕܘܪܘ", nil, "X"]], resolver.resolve("ܘܢܕܘܪܘ")
  end

  def test_vowel_points_on_the_input_are_stripped_before_the_match
    assert_equal [%w[ܒܐܲܠܵܗܵܐ ܐܠܗܐ X], %w[ܡܫܲܪܸܝܢܲܢ ܫܪܐ X]], resolver.resolve("ܒܐܲܠܵܗܵܐ ܡܫܲܪܸܝܢܲܢ")
  end

  def test_an_ambiguous_form_keeps_every_candidate_marked_under_the_all_rule
    assert_equal [%w[ܒܢܝ ܒܪܐ AMBIG], %w[ܒܢܝ ܒܢܝ AMBIG]], resolver.resolve("ܒܢܝ", rule: "all")
  end

  def test_the_first_rule_keeps_the_candidate_with_the_largest_paradigm
    assert_equal [%w[ܒܢܝ ܒܪܐ AMBIG]], resolver.resolve("ܒܢܝ", rule: "first")
  end

  # Seyame (U+0308) marks a plural: when SEDRA spells the form with seyame
  # under some lexemes, those are the candidates — ܒܢ̈ܝ is "sons", never
  # "he built".
  def test_seyame_on_the_token_narrows_to_the_seyame_forms
    assert_equal [%w[ܒܢ̈ܝ ܒܪܐ X]], resolver.resolve("ܒܢ̈ܝ")
    assert_equal [%w[ܢܕܪ̈ܐ ܢܕܪܐ X]], resolver.resolve("ܢܕܪ̈ܐ"),
                 "no seyame row for the form: the plain match stands"
  end

  def test_punctuation_and_non_syriac_tokens_are_not_tokens
    assert_equal [%w[ܡܢ ܡܢ X]], resolver.resolve("܀ ܡܢ܆ 5 abc")
  end

  def test_the_whole_verse_resolves_token_by_token
    tokens = resolver.resolve(AMOS)
    assert_equal 14, tokens.size
    assert_equal 13, tokens.count { |_, lemma, _| lemma }, "one token of fourteen has no SEDRA form"
  end

  def test_an_unknown_rule_refuses
    assert_raises(ArgumentError) { resolver.resolve("ܡܢ", rule: "best") }
  end

  def test_a_directory_without_the_word_table_refuses_naming_it
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::Error) { Nabu::SedraLemmaResolver.load(dir) }
      assert_match(/words\.jsonl\.gz/, error.message)
    end
  end
end
