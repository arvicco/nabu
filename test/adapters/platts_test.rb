# frozen_string_literal: true

require "test_helper"
require "support/dsal_dictionary_checks"

# Platts, A Dictionary of Urdu, Classical Hindi, and English (1884), from
# the Digital Dictionaries of South Asia's print pages (CC BY-NC-ND 2.0 →
# nc). Fixture: pages 1 (the alif and ab articles), 392 (the jang
# homographs, trimmed to seven entries), 1254 (the last page, trimmed to
# four) and 1255, the first empty page (the rejected grain).
class PlattsTest < Minitest::Test
  include StoreTestDB
  include DsalDictionaryChecks

  def dsal_adapter_class = Nabu::Adapters::Platts
  def dsal_entry_count = 15
  def dsal_empty_page = 1255
  def dsal_license_class = "nc"
  def dsal_probe = %w[جنگ jang 392.2]

  def test_the_licence_is_the_pages_creative_commons_line
    assert_includes Nabu::Adapters::Platts.manifest.license, "This work is licensed under a Creative Commons License."
    assert_includes Nabu::Adapters::Platts.manifest.license, "creativecommons.org/licenses/by-nc-nd/2.0/"
  end

  def test_the_four_jang_homographs_stay_four_entries
    jang = dsal_document.select { |entry| entry.headword == "جنگ" }
    assert_equal %w[392.1 392.2 392.3 392.4], jang.map(&:entry_id)
    assert_equal ["A brass bell such as are suspended from bahlīs, ekkās, raths, &c.)", "Fighting",
                  "Emotion, impulse", "A kind of pot-herb, Convolvulus argenteus"], jang.map(&:gloss)
    assert_equal([%w[jang], %w[jang], %w[jung], %w[jung]], jang.map { |entry| entry.annotations["romanization"] })
    assert_equal(%w[Hindustani Persian Hindustani Sanskrit], jang.map { |entry| entry.annotations["origin"] })
  end

  def test_a_persian_noun_with_its_grammar_and_compounds_in_the_body
    war = dsal_entry("392.2")
    assert_equal "s.f.", war.annotations["grammar"]
    assert_equal "noun", war.annotations["pos"]
    assert_equal "f", war.annotations["gender"]
    assert_equal "Persian", war.annotations["loan_source"]
    assert_nil war.annotations["devanagari"], "a Persian word is printed without Devanagari"
    assert war.body.start_with?("P جنگ jang , s.f. Fighting; fight, battle, war")
    assert_includes war.body, "jang-o-jidāl, jang-o-jadal, s.m. Fighting; battle, conflict"
    assert_equal 392, war.annotations["page"]
  end

  def test_a_hindi_word_with_its_sanskrit_etymology_and_devanagari
    jung = dsal_entry("392.3")
    assert_equal "fr. S. युज्", jung.annotations["etymology"]
    assert_equal ["जुंग"], jung.annotations["devanagari"]
    assert_equal "Hindustani", jung.annotations["origin"]
    assert_nil jung.annotations["loan_source"], "H marks the inherited stratum, not a loan"
    bell = dsal_entry("392.1")
    assert_equal "prob. by redupl. for S घण्ट; P. zang", bell.annotations["etymology"]
  end

  def test_several_transliterations_and_equivalent_headwords
    assert_equal %w[yauna yaun], dsal_entry("1254.2").annotations["romanization"]
    assert_equal "adj. & s.m. (f. -ī)", dsal_entry("1254.2").annotations["grammar"]
    assert_equal %w[yoṅ joṅ], dsal_entry("1254.1").annotations["romanization"]
    assert_equal "pronominal adverb", dsal_entry("1254.1").annotations["pos"]
    last = dsal_entry("1254.4")
    assert_equal ["= H ييہو येहू ye-hū (dialec.)", "= H ييہي येही ye-hī"], last.annotations["equivalent"]
    assert_equal "emphat. form of ye, q.v", last.gloss
  end

  def test_the_alif_article_has_no_origin_letter
    alif = dsal_entry("1.1")
    assert_equal "ا", alif.headword
    assert_nil alif.annotations["origin"]
    assert_equal "Arabic", dsal_entry("1.3").annotations["origin"]
    assert_equal "originally ابو", dsal_entry("1.3").annotations["etymology"]
  end
end
