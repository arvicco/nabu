# frozen_string_literal: true

require "test_helper"

module Store
  # Store::DateCensus: the precompiled (source, century) rollup behind
  # `nabu list --by-date` — written wholesale behind the timeline builder,
  # per source after a sync; an empty table means "never built".
  class DateCensusTest < Minitest::Test
    def setup
      @catalog = Nabu::Store.connect("sqlite::memory:")
      Nabu::Store.migrate!(@catalog)
      @ccmh = source("ccmh")
      @hgv = source("hgv")
    end

    def teardown
      @catalog.disconnect
    end

    def source(slug)
      @catalog[:sources].insert(slug: slug, name: slug, adapter_class: "X", license_class: "open")
    end

    def document(source_id, urn, withdrawn: false)
      @catalog[:documents].insert(source_id: source_id, urn: urn, content_sha256: "x", withdrawn: withdrawn)
    end

    def axis(doc, not_before:, not_after:, **extra)
      @catalog[:document_axes].insert(document_id: doc, not_before: not_before, not_after: not_after,
                                      axis_source: "hgv", **extra)
    end

    def rollup
      @catalog[:date_census].order(:source_id, :century)
                            .select_map(%i[source_id century documents multi_century])
    end

    def seed
      a = document(@ccmh, "urn:c:a")
      b = document(@ccmh, "urn:c:b")
      axis(a, not_before: 1050, not_after: 1080)
      axis(b, not_before: 1099, not_after: 1150) # spans two centuries → earliest bucket, multi
      multi_row = document(@ccmh, "urn:c:m")
      axis(multi_row, not_before: 1300, not_after: 1300)
      axis(multi_row, not_before: 1320, not_after: 1340) # one document, enveloped 1300..1340 (13th-14th c.)
      axis(multi_row, not_before: 1600, not_after: 1600, passage_seq_from: 0, passage_seq_to: 3)
      gone = document(@ccmh, "urn:c:w", withdrawn: true)
      axis(gone, not_before: 1300, not_after: 1300)
      estimate = document(@ccmh, "urn:c:e")
      axis(estimate, not_before: 900, not_after: 900, axis_source: Nabu::Store::SilverDates::AXIS_SOURCE)
      papyrus = document(@hgv, "urn:h:p")
      axis(papyrus, not_before: -250, not_after: -201)
    end

    def test_rebuild_writes_one_row_per_source_and_century
      seed
      assert_equal 3, Nabu::Store::DateCensus.rebuild!(catalog: @catalog)
      assert_equal [[@ccmh, 11, 2, 1], [@ccmh, 13, 1, 1], [@hgv, -3, 1, 0]], rollup,
                   "earliest-bound buckets; withdrawn, passage-grain and silver rows never count"
    end

    def test_rebuild_matches_the_live_tally
      seed
      Nabu::Store::DateCensus.rebuild!(catalog: @catalog)
      live = Nabu::Store::DateCensus.tally(@catalog)
      assert_equal(live.map { |(source_id, century), (docs, multi)| [source_id, century, docs, multi] }.sort,
                   rollup.sort)
    end

    def test_refresh_sources_rederives_only_the_named_sources
      seed
      Nabu::Store::DateCensus.rebuild!(catalog: @catalog)
      axis(document(@ccmh, "urn:c:new"), not_before: 1450, not_after: 1450)
      @catalog[:documents].where(urn: "urn:h:p").update(withdrawn: true)

      Nabu::Store::DateCensus.refresh_sources!(catalog: @catalog, slugs: ["ccmh"])
      assert_equal [[@ccmh, 11, 2, 1], [@ccmh, 13, 1, 1], [@ccmh, 15, 1, 0], [@hgv, -3, 1, 0]], rollup,
                   "ccmh re-derived; hgv's rows untouched until its own refresh"
      Nabu::Store::DateCensus.refresh_sources!(catalog: @catalog, slugs: %w[hgv unknown])
      assert_equal 3, rollup.size, "hgv's withdrawn papyrus leaves the census"
    end

    def test_refresh_leaves_a_never_built_table_empty
      seed
      assert_equal 0, Nabu::Store::DateCensus.refresh_sources!(catalog: @catalog, slugs: ["ccmh"])
      assert_empty rollup, "one source's rows alone would read as the whole library's census"
      refute Nabu::Store::DateCensus.built?(@catalog)
    end

    def test_a_catalog_without_the_table_is_a_clean_no_op
      seed
      @catalog.drop_table(:date_census)
      assert_equal 0, Nabu::Store::DateCensus.rebuild!(catalog: @catalog)
      assert_equal 0, Nabu::Store::DateCensus.refresh_sources!(catalog: @catalog, slugs: ["ccmh"])
      refute Nabu::Store::DateCensus.built?(@catalog)
    end
  end
end
