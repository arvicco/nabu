# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::StoredSnippet's marks: a mark that is no editorial sign,
  # every query word marked, a one-letter word never marked inside another
  # word, and the window opened at the rarest word when the caller ranks
  # the words.
  class StoredSnippetTest < Minitest::Test
    def build(text, terms, language: "grc", **)
      Nabu::Query::StoredSnippet.build(text: text, language: language, terms: terms, **)
    end

    def test_the_mark_is_not_an_editorial_bracket
      snippet = build("ὁ δὲ [λόγος] ἦν", ["λογος"])
      assert_equal "ὁ δὲ [⟪λόγος⟫] ἦν", snippet, "the editor's brackets stay, the match is marked apart"
      assert_equal "⟪", Nabu::Query::MatchMark::OPEN
    end

    def test_every_query_word_in_the_window_is_marked
      snippet = build("the wrath of Achilles and the anger of the gods", %w[of wrath], language: "eng")
      assert_equal "the ⟪wrath⟫ ⟪of⟫ Achilles and the anger ⟪of⟫ the gods", snippet
    end

    def test_a_one_letter_word_is_never_marked_inside_another_word
      assert_equal "⟪a⟫ thighearna ⟪a⟫ fhir", build("a thighearna a fhir", ["a"], language: "sga"),
                   "only where it stands alone"
      assert_equal "thighearna", build("thighearna", ["a"], language: "sga"),
                   "standing nowhere alone, it is not marked at all"
    end

    def test_a_short_word_inside_another_word_is_not_marked_when_it_stands_alone
      assert_equal "thighearna ⟪ar⟫ an", build("thighearna ar an", ["ar"], language: "sga")
    end

    def test_a_script_written_without_word_breaks_marks_inside_the_run
      assert_equal "學而時⟪習⟫之", build("學而時習之", ["習"], language: "lzh")
    end

    def test_a_prefix_word_is_marked_to_the_end_of_the_word
      assert_equal "τὰ ⟪λόγιά⟫ σου", build("τὰ λόγιά σου", ["λόγι*"])
    end

    def test_a_ranked_caller_opens_the_window_at_its_rarest_word
      text = "of #{'and so the story goes ' * 6}the wrath came"
      snippet = build(text, %w[wrath of], language: "eng", rarest_first: true)
      assert_includes snippet, "⟪wrath⟫", "the window holds the rare word"
      unranked = build(text, %w[of wrath], language: "eng")
      assert unranked.start_with?("⟪of⟫"), "an unranked caller opens at the earliest word, as before"
    end

    # A passage the length of a whole book (a Byzantine chronicle filed as
    # one passage holds a million characters) carrying a very common word
    # thousands of times: every occurrence is located once, so the work
    # grows with the text, not with the text times its occurrences. The
    # older locator re-read the whole text for each occurrence and took
    # minutes on such a passage.
    def test_a_long_passage_full_of_a_common_word_is_located_in_one_pass
      text = "#{'ὁ δὲ ἀνὴρ καὶ ἡ γυνή, ' * 4_000}ἡ δὲ γῆ ἦν ἀόρατος καὶ ἀκατασκεύαστος #{'καὶ ὁ λαός. ' * 4_000}"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      snippet = build(text, %w[ἀόρατος καὶ ἀκατασκεύαστος], rarest_first: true)
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      assert_includes snippet, "⟪ἀόρατος⟫ ⟪καὶ⟫ ⟪ἀκατασκεύαστος⟫", "the window opens at the rare word, all marked"
      assert_operator elapsed, :<, 2.0, "one pass over 180,000 characters and 12,000 occurrences"
    end

    def test_the_whole_word_test_over_a_long_passage_is_linear
      text = "#{'ὁ δὲ ἀνὴρ καὶ ἡ γυνή, ' * 4_000}ἀόρατος"
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert Nabu::Query::StoredSnippet.word_match?(text: text, language: "grc", terms: %w[καὶ ἀόρατος], exact: false)
      assert Nabu::Query::StoredSnippet.word_match?(text: "#{'ἀνδρὸς ' * 4_000}ἀνήρ", language: "grc",
                                                    terms: %w[ἀνήρ], exact: true)
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2.0
    end

    def test_a_quoted_phrase_is_marked_whole_and_its_words_are_not_marked_inside_it
      snippet = build("he conjured up a miraculous city", %w[conjured up a miraculous city],
                      language: "eng", preferred: ["conjured up a miraculous city"])
      assert_equal "he ⟪conjured up a miraculous city⟫", snippet
    end

    # Greek in capitals ends in Σ, which lower-cases to σ: the index matched
    # it on the Greek fold whatever language the passage is filed under, so
    # the snippet locates it on every fold the query has, not only the
    # passage language's own.
    def test_greek_capitals_with_a_final_sigma_are_marked_under_any_language
      assert_equal "ὁ ⟪ΛΟΓΟΣ⟫ ἦν", build("ὁ ΛΟΓΟΣ ἦν", ["λόγος"], language: "ell")
      assert_equal "ὁ ⟪ΛΟΓΟΣ⟫ ἦν", build("ὁ ΛΟΓΟΣ ἦν", ["λόγος"], language: "grc")
    end

    # A word the stored text splits with a slash or an editor's brackets
    # (λ/όγος, (λ)όγος, λ(όγος)) is still the word the reader asked for.
    def test_a_word_split_by_a_slash_or_brackets_is_marked_whole
      assert_equal "ὁ ⟪λ/όγος⟫ ἦν", build("ὁ λ/όγος ἦν", ["λόγος"])
      assert_equal "ὁ ⟪(λ)όγος⟫ ἦν", build("ὁ (λ)όγος ἦν", ["λόγος"])
      assert_equal "θ(εο)υ ⟪λ(όγος)⟫", build("θ(εο)υ λ(όγος)", ["λόγος"])
      assert_equal "⟪θάρσ[ει]⟫", build("θάρσ[ει]", ["θαρσει"]), "an edition's restoration inside the word"
      assert_equal "ttpp . ⟪anhb[m⟫ . d alp . šd]", build("ttpp . anhb[m . d alp . šd]", ["anhbm"], language: "uga")
      assert_equal "ὁ ⟪λόγος⟫ καὶ λ/όγος", build("ὁ λόγος καὶ λ/όγος", ["λόγος"]),
                   "a whole occurrence is preferred; the split one is read only when none stands"
    end

    # The other way round: a query typed as one stone writes the word
    # (Φρον/τείνου, edcs 66200108) marks it where another writes it whole
    # (edh hd068319) — the search read the typed word joined.
    def test_a_word_typed_with_a_stroke_is_marked_where_the_text_writes_it_whole
      assert_equal "⟪Φροντείνου⟫", build("Φροντείνου", ["Φρον/τείνου"])
    end
  end
end
