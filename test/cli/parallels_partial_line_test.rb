# frozen_string_literal: true

require "test_helper"

# `nabu parallels` ends an answer the bounded engine cut short
# (Query::ParallelsBounded) with one line saying what it compared.
class ParallelsPartialLineCliTest < Minitest::Test
  def test_a_partial_parallels_answer_says_what_it_compared
    coverage = Nabu::Query::ParallelsBounds::Coverage.new(runs_total: 640, runs_compared: 160, runs_stopped: :cap,
                                                          ranked: true, lemmas_total: 0, lemmas_compared: 0,
                                                          lemmas_stopped: nil)
    result = Nabu::Query::ParallelsBounds::Result.new(anchor_urn: "urn:a:1", anchor_title: "A", gram_count: 640,
                                                      hits: [], lemma_echoes: [], coverage: coverage)
    folded = Nabu::Query::PassageCopies::FoldedParallels.new(anchor_copies: [], groups: [], lemma_echoes: [],
                                                             earlier: [])
    out, = capture_io do
      Nabu::CLI.new.send(:print_parallels, result, urn: "urn:a:1", long: false, folded: folded, limit: 15)
    end
    assert_includes out, "note: partial — compared the 160 rarest of 640 four-word runs\n"
  end
end
