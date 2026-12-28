# frozen_string_literal: true

require "test_helper"
require "logger"
require "stringio"

module Query
  # A term-less browse by place (`search --place oxyrhynch%`) took over 300 s
  # on the live library: the place condition was a correlated check made
  # per passage, so the planner walked every passage of the core (each with
  # the edition-succession checks) and sorted them before it. The browse
  # now names the documents of the place first — an uncorrelated set read
  # off the date-and-place rows, a pattern with a literal head walking the
  # place-name index (Query::PlacePrefix) — and the walk starts from them.
  # The answer is the one the place condition gives.
  class SearchPlaceBrowseTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                         license_class: "open")
    end

    def teardown
      @fulltext.disconnect
    end

    def placed(urn, place: nil, ref: nil, silver: false)
      doc = Nabu::Store::Document.create(source_id: @open.id, urn: urn, title: urn, language: "grc",
                                         content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1", sequence: 1, language: "grc",
                                  text: "χαίρειν", text_normalized: "χαιρειν", content_sha_raw: "x", revision: 1)
      @catalog[:document_axes].insert(document_id: doc.id, not_before: 200, not_after: 200, precision: "x",
                                      place_name: place, place_ref: ref,
                                      axis_source: silver ? "silver-dates" : "papyri")
    end

    def library
      placed("urn:p:1", place: "Oxyrhynchus")
      placed("urn:p:2", place: "Hermopolis")
      placed("urn:p:3", place: "OXYRHYNCHOS")
      placed("urn:p:4", place: "oxyrhynchite nome")
      placed("urn:p:5", place: "Oxyrhynchus", silver: true)
      placed("urn:p:6", place: "Pathyris", ref: "tm:1524")
      placed("urn:p:7", place: "Ôxyrhynchus")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def browse(place, sql: nil)
      @catalog.loggers << Logger.new(sql) if sql
      Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).browse(place: place).map(&:urn)
    ensure
      @catalog.loggers.clear
    end

    def listed(cap)
      search = Nabu::Query::Search
      held = search::PLACE_DOCUMENTS_LISTED
      search.send(:remove_const, :PLACE_DOCUMENTS_LISTED)
      search.const_set(:PLACE_DOCUMENTS_LISTED, cap)
      yield
    ensure
      search.send(:remove_const, :PLACE_DOCUMENTS_LISTED)
      search.const_set(:PLACE_DOCUMENTS_LISTED, held)
    end

    def test_a_prefix_pattern_finds_every_case_of_the_place_in_corpus_order
      library
      assert_equal %w[urn:p:1:1 urn:p:3:1 urn:p:4:1], browse("oxyrhynch%")
    end

    def test_the_browse_starts_from_the_places_documents_through_the_name_index
      library
      log = StringIO.new
      browse("oxyrhynch%", sql: log)
      read = log.string.lines.grep(/SELECT `document_axes`\.`document_id` FROM `document_axes`/).first
      assert_includes read, "(`document_axes`.`place_name` >= 'OXYR')", "the place's documents off the name index"
      ids = @catalog[:document_axes].where(place_name: ["Oxyrhynchus", "OXYRHYNCHOS", "oxyrhynchite nome"])
                                    .exclude(axis_source: "silver-dates").select_map(:document_id).sort
      statement = log.string.lines.grep(/FROM `passages`/).last
      assert_includes statement, "(`documents`.`id` IN (#{ids.join(', ')}))", "then listed in the walk"
    end

    # A commoner place keeps the documents as a subquery of the walk.
    def test_a_place_of_many_documents_keeps_the_subquery
      library
      log = StringIO.new
      listed(1) { assert_equal %w[urn:p:1:1 urn:p:3:1 urn:p:4:1], browse("oxyrhynch%", sql: log) }
      statement = log.string.lines.grep(/FROM `passages`/).last
      assert_match(/`documents`\.`id` IN \(SELECT `document_axes`\.`document_id` FROM `document_axes`/, statement)
    end

    def test_a_pattern_without_a_literal_head_and_an_identity_answer_as_before
      library
      assert_equal %w[urn:p:1:1 urn:p:3:1 urn:p:4:1 urn:p:7:1], browse("%xyrhynch%")
      assert_equal %w[urn:p:6:1], browse("tm:1524")
    end

    def test_the_head_is_spelled_in_every_case_of_its_first_letters
      spellings = Nabu::Query::PlacePrefix.spellings("oxyrhynch%")
      assert_equal 16, spellings.size
      assert_includes spellings, "oxyr"
      assert_includes spellings, "OXYR"
      assert_includes spellings, "oXyR"
      assert_equal %w[Ôx ÔX], Nabu::Query::PlacePrefix.spellings("Ôx%"), "SQLite folds the ASCII letters only"
      assert_equal %w[1a 1A], Nabu::Query::PlacePrefix.spellings("1a_")
      assert_nil Nabu::Query::PlacePrefix.spellings("%rhynch")
      assert_nil Nabu::Query::PlacePrefix.spellings("_xy")
      assert_equal "oxz", Nabu::Query::PlacePrefix.successor("oxy")
    end
  end
end
