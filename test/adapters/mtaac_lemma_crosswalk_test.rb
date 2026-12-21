# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::MtaacLemmaCrosswalk: MTAAC's lemma spellings matched to
# Oracc's citation forms, keyed on (lemma, sense) so a homograph of another
# sense is left alone.
class MtaacLemmaCrosswalkTest < Minitest::Test
  CROSSWALK = Nabu::Adapters::MtaacLemmaCrosswalk

  def test_a_listed_word_takes_the_oracc_citation_form_and_keeps_its_own
    token = { "form" => "giŋ₄", "lemma" => "gig", "gw" => "unit", "xpos" => "N" }
    assert_equal token.merge("lemma" => "giŋ", "lemma_mtaac" => "gig"), CROSSWALK.apply(token)
  end

  def test_a_homograph_of_another_sense_is_left_alone
    token = { "form" => "gig", "lemma" => "gig", "gw" => "resin_type", "xpos" => "N" }
    assert_same token, CROSSWALK.apply(token), "gig 'resin type' is not ePSD2's giŋ 'unit'"
    big = { "lemma" => "gal", "gw" => "big", "xpos" => "V" }
    assert_same big, CROSSWALK.apply(big), "only gal 'be' is ŋal"
  end

  def test_a_name_is_read_in_the_class_its_tag_opens_with
    month = { "lemma" => "Nesag", "gw" => "1", "xpos" => "MN.GEN" }
    assert_equal "Ezemnesaŋ", CROSSWALK.apply(month)["lemma"]
    person = { "lemma" => "Nesag", "gw" => "1", "xpos" => "PN" }
    assert_same person, CROSSWALK.apply(person), "a personal name is never mapped"
  end

  def test_the_etcsri_stems_map_to_the_normalized_word
    assert_equal "arad", CROSSWALK.apply({ "lemma" => "arad₂", "gw" => "slave", "xpos" => "N" })["lemma"]
    assert_equal "Šulgir", CROSSWALK.apply({ "lemma" => "{d}šul-gi", "gw" => "1", "xpos" => "RN" })["lemma"]
  end

  def test_a_token_without_a_lemma_is_unchanged
    token = { "form" => "x", "xpos" => "X" }
    assert_same token, CROSSWALK.apply(token)
  end

  def test_every_rule_states_its_reason_and_no_entry_maps_to_itself
    CROSSWALK::RULES.each do |name, rule|
      refute_empty rule.reason.to_s, "#{name} carries no reason"
      refute_empty rule.entries, "#{name} lists no word"
      rule.entries.each do |(lemma, sense), form|
        refute_equal lemma, form, "#{name}: #{lemma} maps to itself"
        refute_empty sense.to_s, "#{name}: #{lemma} has no sense"
        assert_equal Nabu::Normalize.nfc(form), form, "#{name}: #{form} is not NFC"
      end
    end
    assert_equal CROSSWALK::RULES.values.sum { _1.entries.size }, CROSSWALK::TABLE.size,
                 "no (lemma, sense) is listed under two rules"
  end
end
