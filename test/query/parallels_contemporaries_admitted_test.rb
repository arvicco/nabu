# frozen_string_literal: true

require "test_helper"

module Query
  # The interactive engine's page is cut by score before the fold orders it
  # by date, so a text of the passage's own date that scores below the cut
  # never reached the "same date" tier (Luke 22:30 beside Matthew 19:28
  # stood at document rank 58 of a 33-document fetch). The engine now
  # looks below the cut for the passage's contemporaries — the documents
  # dated at the anchor's own point — and admits one that shares a run of
  # at least six words (three consecutive four-word runs) or scores at
  # least half the page's weakest hit. Earlier and later texts below the
  # cut stay out: admitting every document of the pool let one shared
  # common run lead John 1:1's page with Plato and Septuagint verses.
  class ParallelsContemporariesAdmittedTest < Minitest::Test
    include StoreTestDB

    Bounded = Nabu::Query::ParallelsBounded
    Contemporaries = Nabu::Query::ParallelsContemporaries

    # Twelve words no other passage holds: nine four-word runs.
    W = %w[alpha bravo carina delta echo foxtrot gemma hotel india iuliet kilo lima].freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(slug: "open", name: "Open", adapter_class: "TestAdapter",
                                         license_class: "open")
      @sequence = 0
    end

    def teardown
      @fulltext.disconnect
    end

    def passage(urn, text, from: nil)
      document = Nabu::Store::Document.create(source_id: @open.id, urn: urn.sub(/:[^:]+\z/, ""), title: urn,
                                              language: "lat", content_sha256: "x", revision: 1)
      @sequence += 1
      Nabu::Store::Passage.create(document_id: document.id, urn: urn, sequence: @sequence, language: "lat",
                                  text: text, text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
      return if from.nil?

      @catalog[:document_axes].insert(document_id: document.id, not_before: from, not_after: from + 50,
                                      axis_source: "test", date_class: "composition")
    end

    def words(range) = W[range].join(" ")

    # The anchor (dated 1), four later texts quoting it whole (they fill a
    # two-document page), a contemporary sharing six words, a contemporary
    # sharing two separate four-word runs only, and an earlier text sharing
    # the same six words as the first contemporary.
    def library(anchor_date: 1, extra: {})
      passage("urn:a:anchor:1", W.join(" "), from: anchor_date)
      extra.each { |urn, from| passage(urn, "sic #{words(6..11)} ait", from: from) }
      4.times { |i| passage("urn:l:later#{i}:1", "dixit #{W.join(' ')} finis", from: 300) }
      passage("urn:c:sibling:1", "et #{words(6..11)} amen", from: 1)
      passage("urn:c:formula:1", "#{words(0..3)} zulu #{words(2..5)}", from: 1)
      passage("urn:e:source:1", "ita #{words(6..11)} vale", from: -300)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def parallels(engine: Bounded, limit: 2)
      engine.new(catalog: @catalog, fulltext: @fulltext).run("urn:a:anchor:1", limit: limit)
    end

    def test_a_contemporary_sharing_six_words_enters_below_the_cut
      library
      result = parallels

      urns = result.hits.map(&:urn)
      assert_equal 3, urns.size
      assert_match(/\Aurn:l:later/, urns[0])
      assert_match(/\Aurn:l:later/, urns[1])
      assert_equal "urn:c:sibling:1", urns[2]
      assert_equal ["urn:c:sibling:1"], result.admitted
      refute_includes urns, "urn:c:formula:1", "two separate four-word runs are too weak"
      refute_includes urns, "urn:e:source:1", "only the passage's own date is looked for below the cut"
    end

    def test_the_fold_ranks_the_admitted_contemporary_in_the_same_date_tier
      library
      result = parallels
      folded = Nabu::Query::PassageCopies.new(catalog: @catalog, fulltext: @fulltext).fold_parallels(result)

      assert_equal "urn:c:sibling:1", folded.groups.first.hit.urn
      assert_equal ["urn:c:sibling:1"], folded.contemporaries
      assert_match(/at least six words/, result.contemporaries_note)
    end

    # Inside the anchor's era (1–51 here) a later-dated text enters too —
    # the fold ranks it by its own date; one dated after the era does not.
    def test_a_text_dated_inside_the_anchors_era_enters_and_one_after_it_does_not
      library(extra: { "urn:c:inside:1" => 40, "urn:c:after:1" => 60 })
      result = parallels

      assert_equal ["urn:c:inside:1", "urn:c:sibling:1"], result.admitted.sort
    end

    def test_an_undated_anchor_admits_nothing
      library(anchor_date: nil)
      result = parallels

      assert_equal 2, result.hits.size
      assert_empty result.admitted
      assert_nil result.contemporaries_note
    end

    def test_a_page_with_room_admits_nothing_extra
      library
      result = parallels(limit: 20)

      assert_empty result.admitted, "the sibling is on the page by its score"
      assert_includes result.hits.map(&:urn), "urn:c:sibling:1"
    end

    def test_the_explain_engine_explains_an_admitted_hit
      library
      result = parallels(engine: Nabu::Query::ParallelsBoundedExplain)

      admitted = result.hits.find { |hit| hit.urn == "urn:c:sibling:1" }
      refute_nil admitted
      assert_in_delta admitted.score, admitted.contributions.sum(&:contribution), 1e-9
    end

    # The parallels tool (the read panel): a one-hit page fetches six
    # documents; with seven later quotations the sibling stands below the
    # cut, enters, leads as a text of the same date, and the note says why.
    def test_the_tool_shows_the_admitted_contemporary_and_states_the_rule
      @open.update(enabled: true)
      3.times { |i| passage("urn:l:more#{i}:1", "inquit #{W.join(' ')} vale", from: 300) }
      library
      answer = JSON.parse(Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
                                          .call("nabu_parallels", { "urn" => "urn:a:anchor:1", "limit" => 1 })
                                          .fetch(:content).first.fetch(:text))

      assert_equal(["urn:c:sibling:1"], answer["hits"].map { |hit| hit["urn"] })
      assert answer["hits"].first["contemporary"]
      assert_includes answer["note"], Nabu::Query::ParallelsContemporaries::NOTE
    end

    # The admission rule itself: a run of three consecutive four-word runs
    # (six words), or a score at least half the floor's hit.
    def test_the_rule
      assert Contemporaries.strong?([4, 5, 6], 0.01, weakest: 1.0)
      assert Contemporaries.strong?([6, 4, 5, 5], 0.01, weakest: 1.0)
      refute Contemporaries.strong?([0, 2, 4, 6], 0.01, weakest: 1.0)
      assert Contemporaries.strong?([0, 2], 0.5, weakest: 1.0)
      refute Contemporaries.strong?([0, 2], 0.49, weakest: 1.0)
      refute Contemporaries.strong?([0], 0.49, weakest: nil)
    end
  end
end
