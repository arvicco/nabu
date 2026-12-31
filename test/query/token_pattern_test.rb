# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::TokenPattern: the bracket notation of the token query
  # (`[lemma="sa" & case="dat"] [pos="NOUN"]`), parsed into positions whose
  # conditions are read against a token through Query::TokenView. The
  # tokens here are real ones from the UD Gothic PROIEL fixture
  # (test/fixtures/ud/gothic-proiel, sentence 46931: "faura liugnapraufetum
  # þaim") and the PROIEL Cicero fixture.
  class TokenPatternTest < Minitest::Test
    PATTERN = Nabu::Query::TokenPattern

    # liugnapraufetum, from `liugnapraufetus NOUN Nb Case=Dat|Gender=Masc|Number=Plur`
    NOUN = { "id" => "3", "form" => "liugnapraufetum", "lemma" => "liugnapraufetus", "upos" => "NOUN",
             "xpos" => "Nb", "feats" => "Case=Dat|Gender=Masc|Number=Plur" }.freeze
    # þaim, from `sa DET Pd Case=Dat|Gender=Masc|Number=Plur`
    DET = { "id" => "4", "form" => "þaim", "lemma" => "sa", "upos" => "DET", "xpos" => "Pd",
            "feats" => "Case=Dat|Gender=Masc|Number=Plur" }.freeze
    # te, from the PROIEL Cicero fixture: `lemma="tu" part-of-speech="Pp" morphology="2s---ma--i"`
    PROIEL_TE = { "id" => "1196671", "form" => "te", "lemma" => "tu", "part_of_speech" => "Pp",
                  "morphology" => "2s---ma--i" }.freeze

    def view(token, source: "ud", language: "got")
      Nabu::Query::TokenView.new(token, source: source, language: language)
    end

    def match?(query, token, **)
      PATTERN.parse(query).positions.first.match?(view(token, **))
    end

    def test_one_token_by_each_key
      assert match?('[word="liugnapraufetum"]', NOUN)
      assert match?('[form="liugnapraufetum"]', NOUN), "form is word's other name"
      assert match?('[lemma="liugnapraufetus"]', NOUN)
      assert match?('[pos="NOUN"]', NOUN)
      assert match?('[tag="Nb"]', NOUN)
      assert match?('[case="dat"]', NOUN)
      refute match?('[case="acc"]', NOUN)
      refute match?('[pos="VERB"]', NOUN)
    end

    def test_values_fold_and_alias_as_the_other_search_lanes_do
      assert match?('[word="LIUGNAPRAUFETUM"]', NOUN), "the form folds both sides"
      assert match?('[number="pl"]', NOUN), "pl is the alias of plur"
      assert match?('[pos="noun"]', NOUN), "a part of speech is read in either case"
    end

    def test_combinations
      assert match?('[lemma="sa" & case="dat" & number="pl"]', DET)
      refute match?('[lemma="sa" & case="nom"]', DET)
      assert match?('[pos="NOUN" | pos="DET"]', DET)
      assert match?('[case="dat" & !(pos="NOUN")]', DET)
      refute match?('[case="dat" & !(pos="NOUN")]', NOUN)
      assert match?('[pos!="NOUN"]', DET)
      assert PATTERN.parse('[] [pos="NOUN"]').positions.first.match?(view(DET)), "an empty bracket is any word"
    end

    def test_regular_expressions_and_the_case_flag
      assert match?('[lemma="liugna.*"]', NOUN)
      refute match?('[lemma="praufetus"]', NOUN), "a value matches the whole lemma"
      assert match?('[lemma="liugna.*s"]', NOUN)
      refute match?('[word="LIUGNA.*"]', NOUN), "a pattern reads the form as stored"
      assert match?('[word="LIUGNA.*"%c]', NOUN), "%c ignores case"
      # braid, from `braiþs* ADJ A-`: the upstream lemma carries a star.
      braid = { "form" => "braid", "lemma" => "braiþs*", "upos" => "ADJ" }
      assert match?('[lemma="braiþs\\*"]', braid), "a backslash escapes the star"
      refute match?('[lemma="braiþs*"]', braid), "an unescaped star repeats the s"
    end

    def test_proiel_tags_read_through_the_same_names
      assert match?('[pos="PRON" & case="acc" & person="2"]', PROIEL_TE, source: "proiel", language: "lat")
      assert match?('[tag="Pp"]', PROIEL_TE, source: "proiel", language: "lat")
    end

    def test_a_sequence_has_one_position_per_bracket
      pattern = PATTERN.parse('[pos="NOUN"] [lemma="sa" & case="dat"]')

      assert_equal 2, pattern.positions.size
      assert pattern.positions[0].match?(view(NOUN))
      assert pattern.positions[1].match?(view(DET))
    end

    def test_an_unknown_name_is_answered_with_the_known_ones
      error = assert_raises(PATTERN::Error) { PATTERN.parse('[kase="dat"]') }

      assert_match(/unknown attribute "kase"/, error.message)
      assert_match(/\bword\b.*\blemma\b.*\bpos\b.*\btag\b/, error.message)
      assert_match(/\bcase\b/, error.message)
      assert_match(/\bnumber\b/, error.message)
    end

    def test_malformed_patterns_say_what_is_wrong
      assert_match(/bracket/, assert_raises(PATTERN::Error) { PATTERN.parse('lemma="sa"') }.message)
      assert_match(/unterminated/, assert_raises(PATTERN::Error) { PATTERN.parse('[lemma="sa]') }.message)
      assert_match(/closing \]/, assert_raises(PATTERN::Error) { PATTERN.parse('[lemma="sa"') }.message)
      assert_match(/regular expression/, assert_raises(PATTERN::Error) { PATTERN.parse('[lemma="(sa"]') }.message)
      assert_match(/at most #{PATTERN::MAX_POSITIONS}/,
                   assert_raises(PATTERN::Error) { PATTERN.parse("[]" * (PATTERN::MAX_POSITIONS + 1)) }.message)
      assert_match(/empty/, assert_raises(PATTERN::Error) { PATTERN.parse("  ") }.message)
      assert_match(/at least one condition/, assert_raises(PATTERN::Error) { PATTERN.parse("[] []") }.message)
    end

    # The index anchor: a lemma every match must carry (a literal lemma in a
    # position's top-level conjunction) lets the walk read only the passages
    # the lemma index lists.
    def test_the_lemma_anchor
      assert_equal "sa", PATTERN.parse('[pos="NOUN"] [lemma="sa" & case="dat"]').anchor_lemma
      assert_nil PATTERN.parse('[lemma="sa" | pos="NOUN"]').anchor_lemma, "a disjunction anchors nothing"
      assert_nil PATTERN.parse('[lemma="s.*"]').anchor_lemma, "a pattern anchors nothing"
      assert_nil PATTERN.parse('[lemma!="sa"]').anchor_lemma
      assert_nil PATTERN.parse('[case="dat"]').anchor_lemma
      assert_equal %w[ἐν ἀρχή], PATTERN.parse('[lemma="ἐν"] [lemma="ἀρχή" & case="dat"]').anchor_lemmas,
                   "every plain lemma is a candidate; the search anchors on the rarest"
    end
  end
end
