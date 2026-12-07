# frozen_string_literal: true

require "test_helper"
require "nabu/ops/reconstruction/positions"

# `reconstruct positions`: which copy of each crawl is newest — the tree
# here, the newest this box has seen, and the position a copy's record
# carries.
class ReconstructionPositionsTest < Minitest::Test
  Positions = Nabu::Ops::Reconstruction::Positions
  Position = Nabu::Ops::CrawlPositions::Position

  def at(held, settled, box) = Position.new(slug: "e-rara", held: held, settled: settled, at: nil, box: box)

  def record(held, settled)
    { "reference" => { "as_of" => "2026-12-07" },
      "crawls" => { "e-rara" => { "held" => held, "settled" => settled, "at" => nil, "box" => "box-one" } } }
  end

  def rows(here:, seen:, record: nil)
    Positions.rows(slugs: ["e-rara"], here: ->(_) { here }, seen: ->(_) { seen }, record: record)
  end

  def test_a_newer_record_says_restore_it
    row = rows(here: at(869, 900, "box-two"), seen: at(869, 900, "box-two"), record: record(1005, 1100)).first

    assert_match(/the record's copy is NEWER than the tree here — restore it/, row.verdict)
    text = Positions.render([row], record: record(1005, 1100))
    assert_match(/here:   held 869, settled 900 \(box-two\)/, text)
    assert_match(/record: held 1,005, settled 1,100 \(box-one\)/, text)
    assert_match(/two boxes never crawl the same source at the same moment/, text)
  end

  def test_an_older_tree_than_this_box_has_seen_is_named
    row = rows(here: at(869, 900, "b"), seen: at(1005, 1100, "b")).first
    assert_match(/OLDER than one this box has seen — a crawl start refuses it/, row.verdict)
  end

  def test_the_tree_here_matching_the_record_and_the_mark_reads_plain
    assert_equal "the tree here is the record's copy",
                 rows(here: at(5, 5, "b"), seen: at(5, 5, "b"), record: record(5, 5)).first.verdict
    assert_equal "the tree here is the newest this box has seen", rows(here: at(5, 5, "b"), seen: nil).first.verdict
  end
end
