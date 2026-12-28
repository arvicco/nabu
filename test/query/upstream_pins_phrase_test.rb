# frozen_string_literal: true

require "test_helper"
require "nabu/query/cite"

module Query
  # An Oracc passage's source holds one pin per project archive (145 on
  # the live library, 2026-12-28): `show` printed them all on one line.
  # The phrase lists the first few and counts the rest; a caller may ask
  # for every one.
  class UpstreamPinsPhraseTest < Minitest::Test
    Pins = Nabu::Query::UpstreamPins

    def pins(count)
      (1..count).map do |n|
        Pins::Pin.new(repo_url: "https://oracc.museum.upenn.edu/json/p#{n}.zip", sha: "#{n.to_s * 12}abcdef",
                      retrieved: Date.new(2026, 12, 21), basis: :fetched)
      end
    end

    def test_a_long_list_is_cut_with_the_rest_counted
      text = Pins.phrase(pins(145), limit: 10)
      assert_equal 10, text.scan("oracc.museum.upenn.edu").size
      assert_includes text, "and 135 more"
      assert text.end_with?("retrieved 2026-12-21")
    end

    def test_without_a_limit_or_within_it_every_pin_is_listed
      assert_equal 145, Pins.phrase(pins(145)).scan("oracc.museum.upenn.edu").size
      refute_includes Pins.phrase(pins(3), limit: 10), "more"
    end
  end
end
