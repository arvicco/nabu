# frozen_string_literal: true

require "test_helper"

module Query
  # The completed walk (CatalogJoin#walked_page): the one rule every
  # filtered search lane follows. A window the filters thin is widened
  # until the page fills or the matches run out, up to a read ceiling; a
  # short page then says which — "these are all" or "stopped at the limit
  # of N scanned" — in one line that the command line's footer and the
  # assistant tool's note both print.
  class CompletedWalkTest < Minitest::Test
    # A lane with no catalogue: +matches+ in rank order, +kept+ the ones the
    # filters keep.
    class Lane
      include Nabu::Query::CatalogJoin

      attr_reader :reads

      def initialize(matches, kept)
        @matches = matches
        @kept = kept
        @reads = []
      end

      def page(limit:, window:, filtered: true)
        walked_page(limit: limit, window: window, filtered: filtered,
                    read: lambda { |size|
                      @reads << size
                      @matches.first(size)
                    },
                    keep: ->(hits) { hits.select { |hit| @kept.include?(hit) } })
      end
    end

    def test_a_thinned_window_is_widened_until_the_page_fills
      lane = Lane.new((1..500).to_a, [7, 150, 420])
      assert_equal [7, 150], lane.page(limit: 2, window: 20)
      assert_equal [20, 200], lane.reads, "each step reads ten times the window"
      assert_nil lane.incomplete_hint, "a full page says nothing"
    end

    def test_a_walk_that_reads_every_match_says_these_are_all
      lane = Lane.new((1..50).to_a, [7])
      assert_equal [7], lane.page(limit: 5, window: 20)
      assert_equal Nabu::Query::CatalogJoin::WALK_COMPLETE_NOTE, lane.incomplete_hint
      refute_match(/may be incomplete/, lane.incomplete_hint)
    end

    def test_a_walk_cut_at_its_ceiling_says_where_it_stopped
      lane = Lane.new((1..50_000).to_a, [7])
      assert_equal [7], lane.page(limit: 5, window: 200)
      ceiling = Nabu::Query::CatalogJoin::WALK_READ_CEILING
      assert_equal [200, 2_000, ceiling], lane.reads
      assert_equal "stopped at the limit of #{ceiling.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} matches " \
                   "scanned — more may exist", lane.incomplete_hint
    end

    # Without a catalogue filter nothing thins the window: a short page is
    # every match, and the page says nothing more than its count.
    def test_an_unfiltered_short_page_reads_once_and_says_nothing
      lane = Lane.new((1..3).to_a, [1, 2, 3])
      assert_equal [1, 2, 3], lane.page(limit: 5, window: 20, filtered: false)
      assert_equal [20], lane.reads
      assert_nil lane.incomplete_hint
    end
  end
end
