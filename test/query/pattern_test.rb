# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Pattern: what word search and fragment search do with a
  # wildcard — answer it, or refuse it in plain words; never rewrite it.
  class PatternTest < Minitest::Test
    Pattern = Nabu::Query::Pattern

    # -- word search -------------------------------------------------------------

    def test_plain_words_and_trailing_prefix_are_not_patterns
      assert_nil Pattern.word_refusal("θεολογία")
      assert_nil Pattern.word_refusal("θεολογ*")
      assert_nil Pattern.word_refusal('"μηνιν αειδε" μην*')
      assert_nil Pattern.word_refusal("(μηνιν) ^αειδε")
    end

    def test_suffix_is_refused_naming_prefix_and_the_fragment_route
      message = Pattern.word_refusal("*λογία")
      assert_includes message, %("*λογία" is a suffix pattern (words ending in λογία))
      assert_includes message, "trailing *", "names what word search DOES support"
      assert_includes message, %(search --fuzzy "*λογία"), "names the lane that can answer it"
      assert_includes message, "papyri and inscriptions", "the fragment route's scope is stated, not implied"
      assert_includes message, "regular expressions are not supported"
    end

    def test_the_mcp_surface_names_its_own_fragment_argument
      message = Pattern.word_refusal("*λογία", surface: :mcp)
      assert_includes message, %(fuzzy: true with query "*λογία")
      refute_includes message, "--fuzzy"
    end

    def test_infix_and_inner_star_are_refused
      assert_includes Pattern.word_refusal("*λογ*"), "an infix pattern (λογ anywhere inside a word)"
      inner = Pattern.word_refusal("λ*γος")
      assert_includes inner, "a * inside a word"
      refute_includes inner, "--fuzzy", "fragment search cannot answer an inner star either"
    end

    def test_single_character_wildcard_is_refused
      assert_includes Pattern.word_refusal("λ?γος"), "single-character wildcard"
    end

    def test_a_question_mark_as_punctuation_is_not_a_pattern
      assert_nil Pattern.word_refusal("quid agis?")
      assert_nil Pattern.word_refusal("λογ? καὶ")
    end

    def test_dot_between_letters_is_refused_but_abbreviations_pass
      assert_includes Pattern.word_refusal("λ.γος"), "a dot inside a word"
      assert_nil Pattern.word_refusal("D.M."), "an epigraphic abbreviation is text, not a pattern"
      assert_nil Pattern.word_refusal("h.s.e"), "short dotted parts read as an abbreviation"
      assert_nil Pattern.word_refusal("1.2"), "digits are not letters"
    end

    def test_the_first_pattern_token_is_named
      assert_includes Pattern.word_refusal("θεός *λογία"), %("*λογία")
    end

    # -- fragment search ---------------------------------------------------------

    def test_fragment_anchors
      read = ->(text) { Pattern.fragment(text).then { |f| [f.anchor, f.core] } }
      assert_equal [:end, "λογια"], read.call("*λογια")
      assert_equal [:start, "θεολ"], read.call("θεολ*")
      assert_equal [nil, "λογ"], read.call("*λογ*")
    end

    def test_plain_fragment_carries_no_note
      fragment = Pattern.fragment("]μηνιν αει[")
      assert_nil fragment.anchor
      assert_nil fragment.note
      assert_equal "]μηνιν αει[", fragment.core
    end

    def test_starred_fragment_says_how_it_was_read
      assert_equal %(pattern "*λογια": the fragment "λογια" at the end of a word), Pattern.fragment("*λογια").note
      assert_equal %(pattern "*λογ*": the fragment "λογ" anywhere in a word), Pattern.fragment("*λογ*").note
    end

    def test_fragment_refuses_what_it_cannot_answer
      [["λ*γος", "a * inside"], ["λ?γος", "single-character"], ["λ.γος", "a dot inside"]].each do |text, words|
        error = assert_raises(Pattern::Unsupported) { Pattern.fragment(text) }
        assert_includes error.message, words
        assert_includes error.message, "*x (x at the end of a word)"
      end
    end
  end
end
