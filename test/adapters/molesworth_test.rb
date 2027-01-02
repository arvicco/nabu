# frozen_string_literal: true

require "test_helper"
require "support/dsal_dictionary_checks"

# Molesworth, A Dictionary, Marathi and English (1857), from the Digital
# Dictionaries of South Asia's print pages (CC BY-NC-ND 2.0 → nc).
# Fixture: pages 1 (a … aūta, trimmed to nine), 919 (the alphabet's last
# page, trimmed to six), 920 (the supplementary words, trimmed to four)
# and 921, the first empty page (the rejected grain).
class MolesworthTest < Minitest::Test
  include StoreTestDB
  include DsalDictionaryChecks

  def dsal_adapter_class = Nabu::Adapters::Molesworth
  def dsal_entry_count = 19
  def dsal_empty_page = 921
  def dsal_license_class = "nc"
  def dsal_probe = %w[अईन aina 1.4]

  def test_a_noun_with_its_grammar_and_persian_etymology
    ain = dsal_entry("1.4")
    assert_equal "अईन", ain.headword
    assert_equal ["aīna"], ain.annotations["romanization"]
    assert_equal "f", ain.annotations["grammar"]
    assert_equal "noun", ain.annotations["pos"]
    assert_equal "f", ain.annotations["gender"]
    assert_equal "آئین P", ain.annotations["etymology"]
    assert_equal "Good behaviour or breeding", ain.gloss
  end

  def test_the_second_sense_is_numbered_the_first_is_not
    autya = dsal_entry("1.8")
    assert_equal([%w[1 1], %w[2 2]], autya.senses.map { |sense| [sense.label, sense.path] })
    assert_equal ["That holds or directs any agricultural implement or operation",
                  "That is become of age for field-work"], autya.senses.map(&:gloss)
  end

  def test_grouped_spellings_and_the_mark_letter
    group = dsal_entry("1.3")
    assert_equal "अइंचण", group.headword
    assert_equal %w[अइता अइरण अइरीण अईन अईनपईन अईलपईल अईसपईस], group.annotations["variants"]
    assert_equal 8, group.annotations["romanization"].size
    assert_equal "S", dsal_entry("919.1").annotations["mark"]
    assert_equal "C", dsal_entry("919.2").annotations["mark"]
    assert_nil dsal_entry("919.6").annotations["mark"], "\"A vulgar way …\" opens with the article"
    assert_equal "adjective", dsal_entry("919.6").annotations["pos"]
  end
end
