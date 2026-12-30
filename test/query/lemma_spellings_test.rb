# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::LemmaSpellings: a lemma's spellings in page order — each
  # verified stem's commonest spelling, then the verified spellings, then
  # the lemmatizer's. The spellings and counts are λέγω's suppletive
  # paradigm as the index folds them (λεγ-, ειπ-, ερ-).
  class LemmaSpellingsTest < Minitest::Test
    def order(forms, gold, read:) = Nabu::Query::LemmaSpellings.order(forms, gold, read: read).map(&:form)

    def test_every_stem_leads_before_the_commonest_stems_endings
      forms = [["λεγει", 900], ["λεγειν", 800], ["λεγων", 700], ["λεγουσι", 600], ["ειπεν", 500], ["ερει", 90],
               ["λεξον", 3]]
      gold = { "λεγει" => 90, "λεγειν" => 80, "λεγων" => 70, "λεγουσι" => 60, "ειπεν" => 50, "ερει" => 9 }
      assert_equal %w[λεγει ειπεν ερει λεγειν λεγων λεγουσι λεξον], order(forms, gold, read: 359)
    end

    def test_a_stem_below_the_floor_does_not_lead
      forms = [["λεγει", 900], ["λεγειν", 800], ["ερει", 90]]
      gold = { "λεγει" => 300, "λεγειν" => 200, "ερει" => 4 }
      assert_equal %w[λεγει λεγειν ερει], order(forms, gold, read: 504), "4 of 504 is under 1 per cent"
      assert_equal %w[λεγει ερει λεγειν], order(forms, gold, read: 300), "4 of 300 is over it"
    end

    def test_without_verified_spellings_the_tables_order_stands
      forms = [["λεγει", 900], ["ειπεν", 500]]
      assert_equal %w[λεγει ειπεν], order(forms, {}, read: 0)
    end
  end
end
