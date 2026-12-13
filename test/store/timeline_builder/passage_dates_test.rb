# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::TimelineBuilder::PassageDates: the declared registry of
  # sources whose passages carry a typed date of their own, projected as
  # PASSAGE-grain axis rows (one per dated passage). Seeded by loading the
  # REAL fixtures through the adapters: Gai's Kannada inscriptions (Nos.
  # 1, 3, 67 — "A.D. 709.", "About A.D. 732-3.", "Śaka 726 = A.D. 804.")
  # and three fascicles of the Manbun rōtō (taizu.01, tiancong.43,
  # chongde.11), whose records state a year, a month or only a day.
  class PassageDatesTest < Minitest::Test
    include StoreTestDB

    LANE = Nabu::Store::TimelineBuilder::PassageDates
    GAI = "urn:nabu:kannada-texts:gai-inscriptions-n1-67"
    PAMPA = "urn:nabu:kannada-texts:pampa-ādipurāṇaṁ-a1"
    TAIZU = "urn:nabu:manroto:taizu.01"
    TIANCONG = "urn:nabu:manroto:tiancong.43"
    CHONGDE = "urn:nabu:manroto:chongde.11"

    def setup
      @db = store_test_db
      load_source("kannada-texts", Nabu::Adapters::KannadaTexts)
      load_source("manroto", Nabu::Adapters::Manroto)
    end

    def teardown = @db&.disconnect

    def load_source(slug, klass)
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: klass.name,
                                          license_class: "attribution")
      Nabu::Store::Loader.new(db: @db, source: source)
                         .load_from(klass.new, workdir: Nabu::TestSupport.fixtures(slug))
    end

    def rows_for(urn)
      document_id = @db[:documents].where(urn: urn).get(:id)
      @db[:document_axes].where(document_id: document_id).order(:id).all
    end

    def bounds(rows) = rows.map { |r| [r[:passage_seq_from], r[:not_before], r[:not_after], r[:precision]] }

    def test_each_dated_inscription_becomes_one_passage_grain_row_with_its_find_place
      LANE.build(catalog: @db)
      rows = rows_for(GAI)

      assert_equal [[0, 709, 709, "year"], [1, 732, 733, "range"], [2, 804, 804, "year"]], bounds(rows)
      assert(rows.all? { |r| r[:passage_seq_from] == r[:passage_seq_to] }, "one inscription = one passage")
      assert_equal(["A.D. 709.", "About A.D. 732-3.", "Śaka 726 = A.D. 804."], rows.map { |r| r[:date_raw] })
      assert_equal ["Aihoḷe, Bijapur Dist. (Bombay Province)", "Aihoḷe, Bijapur Dist., Bombay Province", nil],
                   rows.map { |r| r[:place_name] }, "Gai's verbatim find-place; \"AT—?\" names none"
      assert(rows.all? { |r| r[:axis_source] == "kannada-texts-inscriptions" && r[:date_class] == "artifact" },
             "the inscription's own date — the artifact class, beside the work's composition row")
    end

    def test_works_without_passage_dates_contribute_nothing
      LANE.build(catalog: @db)
      assert_empty rows_for(PAMPA), "a README-dated work carries no passage dates"
    end

    def test_a_record_stating_its_year_rows_that_year
      LANE.build(catalog: @db)
      rows = rows_for(TAIZU)

      assert_equal [[2, 1607, 1608, "range"], [3, 1608, 1608, "year"], [5, 1609, 1609, "year"]], bounds(rows)
      assert_equal ["BOLORI UYUN BIYAI ICE NINGGUN DE", "SUWAYAN BONIO ANIYA", "NENEME SOHON COKO ANIYA UYUN BIYADE"],
                   rows.map { |r| r[:date_raw] }, "the opening clause rides verbatim"
      assert(rows.all? do |r|
        r[:axis_source] == "manroto-records" && r[:date_class] == "artifact" && r[:place_name].nil?
      end)
    end

    # Records naming only a month or a day leave the year to the records
    # before them (the archive's own convention): such a record lies
    # between the year in force and the next year a record states — the
    # fascicle's own envelope bounds at either end.
    def test_a_record_stating_only_a_day_lies_between_the_year_in_force_and_the_next_stated
      LANE.build(catalog: @db)
      rows = rows_for(TIANCONG)
      by_seq = rows.to_h { |r| [r[:passage_seq_from], [r[:not_before], r[:not_after]]] }

      assert_equal [1627, 1631], by_seq[0], "before the fascicle's first stated year: its envelope's opening year"
      assert_equal [1631, 1631], by_seq[21], "ŠAHŪN HONIN ANIYA — the record's own year"
      assert_equal [1631, 1632], by_seq[32], "after the last stated year: up to the envelope's close"
      assert_equal 20, rows.size, "every record with a stated date, none without"
      assert_equal [[1636, 1636]], rows_for(CHONGDE).map { |r| [r[:not_before], r[:not_after]] }.uniq
      assert_equal 6, rows_for(CHONGDE).size
    end

    def test_undated_passages_contribute_nothing_and_counts_are_reported
      summary = LANE.build(catalog: @db)

      assert_nil(rows_for(TIANCONG).find { |r| r[:passage_seq_from] == 5 }, "record 5 states no date")
      assert_equal({ documents: 1, passages: 3, unbounded: 0 }, summary["kannada-texts"])
      assert_equal({ documents: 3, passages: 29, unbounded: 0 }, summary["manroto"])
    end

    def test_a_raw_only_date_is_counted_never_rowed
      gai = @db[:documents].where(urn: GAI).get(:id)
      @db[:passages].where(document_id: gai, sequence: 1)
                    .update(annotations_json: JSON.generate("date" => { "raw" => "Middle of 8th cent." }))
      summary = LANE.build(catalog: @db)

      assert_equal([0, 2], rows_for(GAI).map { |r| r[:passage_seq_from] })
      assert_equal({ documents: 1, passages: 2, unbounded: 1 }, summary["kannada-texts"])
    end

    def test_rebuilding_twice_gives_identical_rows
      columns = %i[document_id not_before not_after precision date_raw place_name passage_seq_from
                   passage_seq_to axis_source date_class]
      snapshot = -> { @db[:document_axes].order(:document_id, :passage_seq_from).select_map(columns) }
      LANE.build(catalog: @db)
      first = snapshot.call
      2.times { %w[kannada-texts manroto].each { |slug| LANE.refresh_source!(catalog: @db, slug: slug) } }

      assert_equal first, snapshot.call
      refute_empty first
    end

    def test_refresh_source_drops_only_its_own_lane
      gai = @db[:documents].where(urn: GAI).get(:id)
      @db[:document_axes].insert(document_id: gai, not_before: 701, not_after: 1000, precision: "range",
                                 date_raw: "8th, 9th and 10th centuries A.D.", axis_source: "kannada-texts",
                                 date_class: "composition")
      assert_equal 3, LANE.refresh_source!(catalog: @db, slug: "kannada-texts")
      assert_equal 3, LANE.refresh_source!(catalog: @db, slug: "kannada-texts")

      assert_equal 4, rows_for(GAI).size, "the composition row + 3 inscriptions"
      assert_empty rows_for(TAIZU), "another registered slug is untouched"
      assert_equal 0, LANE.refresh_source!(catalog: @db, slug: "openmgh"), "an unregistered slug refreshes nothing"
    end

    def test_withdrawn_documents_never_row
      @db[:documents].where(urn: GAI).update(withdrawn: true)
      LANE.build(catalog: @db)
      assert_empty rows_for(GAI)
    end

    def test_the_full_rebuild_runs_the_lane
      summary = Nabu::Store::TimelineBuilder.rebuild!(catalog: @db, canonical_dir: Dir.mktmpdir)

      assert_equal 3, summary.passage_dates.dig("kannada-texts", :passages)
      assert_equal 3, @db[:document_axes].where(axis_source: "kannada-texts-inscriptions").count
    end
  end
end
