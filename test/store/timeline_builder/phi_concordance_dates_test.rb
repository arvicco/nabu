# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # The PHI concordance lane: the Latin CTS editions date only their print,
  # their urns carry a PHI/Stoa author number, and Musisque Deoque's headers
  # carry the author's life dates under an MQDQ author code. The ruled table
  # config/phi_concordance.yml joins the two; a Latin edition of a joined
  # author gains a labeled composition row (axis_source "phi-concordance").
  # The mqdq metadata below is the shape the Mqdq adapter stores, with the
  # header values verbatim from the upstream files (VERG-aene.xml,
  # BOETH-*.xml, CIC-*.xml).
  class PhiConcordanceDatesTest < Minitest::Test
    include StoreTestDB

    LANE = Nabu::Store::TimelineBuilder::PhiConcordanceDates
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"

    def setup
      @db = store_test_db
    end

    def seed(slug, urn, metadata: {}, language: "lat")
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T",
                                          license_class: "attribution")
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: urn, language: language,
        content_sha256: urn, revision: 1, withdrawn: false,
        metadata_json: JSON.generate(metadata)
      )
    end

    def mqdq(id, author, dates, era)
      seed("mqdq", "urn:nabu:mqdq:#{id}",
           metadata: { "author_id" => author, "author_dates" => dates, "date" => era })
    end

    def vergil!
      mqdq("VERG-aene", "VERG", "70 - 19 a.",
           { "class" => "composition", "not_before" => -44, "not_after" => 37,
             "raw" => "3 aetas Augusti et Tiberii" })
    end

    def rows_for(urn)
      doc = @db[:documents].where(urn: urn).first
      @db[:document_axes].where(document_id: doc.fetch(:id), axis_source: LANE::AXIS_SOURCE).all
    end

    def test_the_aeneid_dates_to_the_first_century_bce_by_vergils_life
      vergil!
      seed("perseus-latin", AENEID, metadata: { "source_date" => "1881" })
      counts = LANE.build(catalog: @db)
      row = rows_for(AENEID).fetch(0)
      assert_equal [-70, -19], [row[:not_before], row[:not_after]]
      assert(row[:not_before] >= -100 && row[:not_after] <= -1, "inside the first century BCE")
      assert_equal "lifetime", row[:date_class], "Vergil's life is not the poem's composition"
      assert_nil row[:precision]
      assert_equal "dated by the mqdq concordance (phi0690 → VERG): life 70 - 19 a.", row[:date_raw]
      assert_equal({ "perseus-latin" => 1 }, counts)
    end

    # The acceptance end to end: the edition year and the composition row
    # side by side, and the search window answering on the composition date.
    def test_the_aeneid_answers_a_window_closing_at_100_ce
      vergil!
      aeneid = seed("perseus-latin", AENEID)
      @db[:document_axes].insert(document_id: aeneid.id, not_before: 1881, not_after: 1881, date_raw: "1881",
                                 axis_source: "perseus-latin", date_class: "edition")
      LANE.build(catalog: @db)
      join = Class.new do
        include Nabu::Query::CatalogJoin

        def initialize(catalog) = @catalog = catalog
        public :timeline_exists
      end.new(@db)
      found = lambda do |**window|
        @db[:documents].where(id: aeneid.id).where(join.timeline_exists(place: nil, **window)).any?
      end
      assert found.call(from: nil, to: 100), "the composition date answers --to 100"
      refute found.call(from: 1800, to: nil), "the 1881 print no longer dates the poem"
    end

    def test_an_author_without_a_clean_life_span_takes_mqdqs_era_envelope
      mqdq("BOETH-cons", "BOETH", "† 524", { "not_before" => 501, "not_after" => 700, "raw" => "11 saec. VI" })
      seed("perseus-latin", "urn:cts:latinLit:stoa0058.stoa001.perseus-lat1")
      LANE.build(catalog: @db)
      row = rows_for("urn:cts:latinLit:stoa0058.stoa001.perseus-lat1").fetch(0)
      assert_equal [501, 700, "era"], [row[:not_before], row[:not_after], row[:precision]]
      assert_equal "composition", row[:date_class], "an era code dates the work's age, not a life"
      assert_equal "dated by the mqdq concordance (stoa0058 → BOETH): era 11 saec. VI", row[:date_raw]
    end

    def test_unjoined_authors_translations_and_unknown_textgroups_mint_nothing
      vergil!
      mqdq("FLOR-carm", "FLOR", "aetate Hadriani", { "not_before" => 50, "not_after" => 200 })
      seed("perseus-latin", "urn:cts:latinLit:phi0690.phi003.perseus-eng2", language: "eng")
      seed("perseus-latin", "urn:cts:latinLit:phi1242.phi001.perseus-lat1") # Florus: declared unjoined
      seed("perseus-latin", "urn:cts:latinLit:phi9999.phi001.perseus-lat1")
      assert_equal({ "perseus-latin" => 0 }, LANE.build(catalog: @db))
      assert_equal 0, @db[:document_axes].count
    end

    def test_refresh_replaces_the_lane_for_the_target_and_the_witness_only
      vergil!
      seed("perseus-latin", AENEID)
      LANE.build(catalog: @db)
      assert_equal 1, LANE.refresh_source!(catalog: @db, slug: "mqdq")
      assert_equal 1, LANE.refresh_source!(catalog: @db, slug: "perseus-latin")
      assert_equal 1, @db[:document_axes].where(axis_source: LANE::AXIS_SOURCE).count, "refresh never duplicates"
      assert_equal 0, LANE.refresh_source!(catalog: @db, slug: "glaux")
    end

    def test_the_timeline_rebuild_runs_the_lane
      vergil!
      seed("perseus-latin", AENEID)
      summary = Nabu::Store::TimelineBuilder.rebuild!(catalog: @db, canonical_dir: Dir.pwd)
      assert_equal 1, summary.phi_concordance.fetch("perseus-latin")
      assert_equal 1, rows_for(AENEID).size
    end

    # Every life-span form MQDQ's author headers use, verbatim.
    def test_life_spans_parse_mqdqs_header_forms
      {
        "70 - 19 a." => [-70, -19], "fere 85 - 55 a." => [-85, -55], "43 a. - 17/18 p." => [-43, 18],
        "4 a.? - 65 p." => [-4, 65], "fere 125 - 170" => [125, 170], "354 - 430" => [354, 430],
        "fere 284 - 204 a." => [-284, -204]
      }.each { |text, span| assert_equal span, LANE.life_span(text), text }
      ["† 524", "saec. I p.", "348 - post 405", "cos. 68, † 101", "aetate Hadriani", "", nil].each do |text|
        assert_nil LANE.life_span(text), text.inspect
      end
    end
  end
end
