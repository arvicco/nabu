# frozen_string_literal: true

require "test_helper"

module Query
  # The extrabiblical → BHSA lexeme rule (Query::EtcbcLexemeJoin), on the
  # BHSA 2021 values of the three Hebrew lexemes spelled מלך (lex, sp,
  # gloss as tf/2021 ships them) and the Mesha Stele's two (tf/0.2: MLK
  # subs at line 1, MLK= verb at line 2). End-to-end coverage over the
  # real fixtures: test/query/token_gloss_search_test.rb.
  class EtcbcLexemeJoinTest < Minitest::Test
    BHSA = [
      { "lex" => "MLK/", "lex_utf8" => "מלך", "sp" => "subs", "lang" => "hbo", "gloss" => "king" },
      { "lex" => "MLK[", "lex_utf8" => "מלך", "sp" => "verb", "lang" => "hbo", "gloss" => "be king" },
      { "lex" => "MLK=[", "lex_utf8" => "מלך", "sp" => "verb", "lang" => "hbo", "gloss" => "counsel" },
      { "lex" => "MLK/", "lex_utf8" => "מלך", "sp" => "subs", "lang" => "arc", "gloss" => "king" }
    ].freeze

    def join(token, batches: [BHSA], complete: true)
      each_batch = lambda do |&block|
        batches.each { |batch| block.call(batch) }
        complete
      end
      Nabu::Query::EtcbcLexemeJoin.gloss(token, each_batch)
    end

    def word(lex, pos) = { "lex" => lex, "lex_utf8" => "מלך", "sp" => pos }

    def test_an_unmarked_lexeme_is_bhsas_unmarked_homograph_of_its_part_of_speech
      assert_equal "king", join(word("MLK", "subs"))
      assert_equal "be king", join(word("MLK", "verb"))
    end

    def test_a_marked_lexeme_never_joins_on_bhsas_homograph_number
      assert_equal %w[], Nabu::Query::EtcbcLexemeJoin.unmarked_ids("MLK=")
      assert_nil join(word("MLK=", "verb")), "two BHSA verbs מלך: be king / counsel — no guess"
    end

    def test_a_marked_lexeme_takes_the_one_gloss_of_its_consonants_and_part_of_speech
      assert_equal "king", join(word("MLK=", "subs"))
    end

    def test_an_unread_passage_makes_the_unique_answer_unsafe
      assert_nil join(word("MLK=", "subs"), complete: false)
      assert_equal "king", join(word("MLK", "subs"), complete: false), "rule 1 needs no complete read"
    end

    def test_aramaic_and_other_parts_of_speech_never_answer
      assert_nil join(word("MLK", "subs"), batches: [BHSA.select { |t| t["lang"] == "arc" }])
      assert_nil join(word("MLK", "adjv"))
    end

    # The rabbinic works (Mishnaic Hebrew) take rule 1 alone: a homograph
    # BHSA lacks never borrows the biblical gloss by its consonants.
    def test_a_post_biblical_word_takes_the_unmarked_lexeme_only
      refute Nabu::Query::EtcbcLexemeJoin.homographs?("urn:nabu:extrabiblical:pirqe:1.1")
      refute Nabu::Query::EtcbcLexemeJoin.homographs?("urn:nabu:extrabiblical:shirata:2.3")
      assert Nabu::Query::EtcbcLexemeJoin.homographs?("urn:nabu:extrabiblical:mesa:1.1")
      each_batch = lambda do |&block|
        block.call(BHSA)
        true
      end
      assert_nil Nabu::Query::EtcbcLexemeJoin.gloss(word("MLK=", "subs"), each_batch, homographs: false)
      assert_equal "king", Nabu::Query::EtcbcLexemeJoin.gloss(word("MLK", "subs"), each_batch, homographs: false)
    end

    def test_a_token_without_its_lexeme_fields_has_no_gloss
      assert_nil join({ "lex" => "=", "sp" => "advb" })
    end
  end
end
