# frozen_string_literal: true

require "test_helper"
require "nabu/ops/silver_lemma_stages"

# Nabu::Ops::SilverLemmaStages — the bookkeeping around the rebuild's
# silver-lemma projection stages: their names, and which lanes an
# incremental run must project again.
class SilverLemmaStagesTest < Minitest::Test
  include StoreTestDB

  S = Nabu::Ops::SilverLemmaStages

  def setup
    @catalog = store_test_db
    @fulltext = Sequel.sqlite
    Nabu::Store::LemmaFrequencies.create_table!(@fulltext)
    Nabu::Store::LemmaFrequencies.create_totals_table!(@fulltext)
  end

  def teardown
    @catalog.disconnect
    @fulltext.disconnect
  end

  def test_stage_names_carry_the_language_and_read_back
    assert_equal "silver_lemmas_syc", S.stage("syc")
    assert_equal "syc", S.language_of("silver_lemmas_syc")
    assert_nil S.language_of("lemma_rollups")
    assert_equal "silver lemmas syc", S.label("syc")
  end

  # The whole index re-derived (or the lemma table rebuilt): no silver
  # row of the lane is left, whatever replayed.
  def test_a_lane_without_silver_rows_is_owed
    owed = S.owed(catalog: @catalog, fulltext: @fulltext, languages: %w[lat], replayed: [])
    assert_equal([["lat", "the index holds no lat silver rows"]], owed.map { |item| [item.language, item.reason] })
  end

  def test_a_lane_with_rows_is_owed_only_when_a_replayed_source_carries_its_language
    @fulltext[:lemma_frequency_totals].insert(language: "lat", tier: "silver", passage_count: 5)
    @fulltext[:lemma_frequency_totals].insert(language: "syc", tier: "silver", passage_count: 2)
    source = @catalog[:sources].insert(slug: "peshitta", name: "Peshitta", adapter_class: "TestAdapter",
                                       license_class: "open")
    @catalog[:documents].insert(source_id: source, urn: "urn:x:1", language: "syc", content_sha256: "0" * 64)

    owed = S.owed(catalog: @catalog, fulltext: @fulltext, languages: %w[lat syc], replayed: %w[peshitta])
    assert_equal([["syc", "a replayed source carries syc passages"]], owed.map { |item| [item.language, item.reason] })
    assert_empty S.owed(catalog: @catalog, fulltext: @fulltext, languages: %w[lat syc], replayed: [])
  end
end
