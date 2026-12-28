# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Mimation: an Akkadian citation form with its final -m
  # (Old Akkadian and Old Babylonian kalbum) and without it (the later
  # kalbu, ORACC's lemma) are one word for every join of the reader.
  class MimationTest < Minitest::Test
    Mimation = Nabu::Query::Mimation

    def test_the_two_spellings_of_one_akkadian_citation_form
      assert_equal %w[kalbum kalbu], Mimation.variants("kalbum", language: "akk")
      assert_equal %w[kalbu kalbum], Mimation.variants("kalbu", language: "akk")
      assert_equal %w[šarrim šarri], Mimation.variants("šarrim", language: "akk-x-oldbab")
      assert_equal "kalbu", Mimation.citation("kalbum", language: "akk")
    end

    def test_other_languages_and_other_endings_are_left_alone
      assert_equal %w[kalbum], Mimation.variants("kalbum", language: "lat")
      assert_equal %w[bīt], Mimation.variants("bīt", language: "akk"), "no case vowel, no mimation"
      assert_equal "templum", Mimation.citation("templum", language: "lat")
      refute Mimation.akkadian?("ar")
      assert Mimation.akkadian?("akk-x-neoass")
    end
  end
end
