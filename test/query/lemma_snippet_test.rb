# frozen_string_literal: true

require "test_helper"

module Query
  # Query::LemmaSnippet: a lemma hit's snippet is the stored text around
  # the token carrying the lemma, the token bracketed.
  class LemmaSnippetTest < Minitest::Test
    def render(text, forms, **) = Nabu::Query::LemmaSnippet.render(text, forms, **)

    def test_a_token_far_into_the_passage_is_windowed_and_marked
      text = "#{'བ་དང་། ' * 30}ཆོས་དང་ལྡན་པ་ #{'ཕྱི་དགྲ་དང་། ' * 10}"
      snippet = render(text, "ཆོས་")
      assert_match(/\A….*\[ཆོས་\]དང་ལྡན་པ་.*…\z/, snippet)
      assert_operator snippet.length, :<=, 104
    end

    def test_a_form_closed_by_punctuation_the_text_lacks_there_is_found_bare
      assert_equal "ཞེས་བྱ་བའི་[ཆོས]། །", render("ཞེས་བྱ་བའི་ཆོས། །", "ཆོས་")
    end

    def test_every_form_of_the_hit_in_the_window_is_marked_longest_first
      assert_equal "[ཆོས་ཀྱི་]སྐུ་ [ཆོས་]", render("ཆོས་ཀྱི་སྐུ་ ཆོས་", "ཆོས་, ཆོས་ཀྱི་")
    end

    def test_whole_words_before_inner_matches
      assert_equal "offert et [fert]", render("offert et fert", "fert")
    end

    def test_a_script_without_word_breaks_takes_the_bare_occurrence
      assert_equal "子曰[學]而時習之", render("子曰學而時習之", "學")
    end

    def test_no_form_found_keeps_the_opening_unmarked
      assert_equal "#{'a' * 100}…", render("a" * 150, "zzz")
      assert_equal "short text", render("short text", "")
    end

    def test_a_token_near_the_end_fills_the_window_backwards
      text = "#{'x ' * 80}finis"
      snippet = render(text, "finis")
      assert snippet.end_with?("[finis]")
      assert_operator snippet.length, :>=, 100
    end
  end
end
