# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "nabu/ops/segment_yield"

# The yield record per acquisition segment: the board's table names, per
# segment, its method and the slugs that went live; the tool reads the
# catalog's precompiled per-source counts and prints passages and entries
# per segment and per method.
class SegmentYieldTest < Minitest::Test
  include StoreTestDB

  BOARD = <<~MD
    # Plan

    ## Yield record per segment

    | Segment | Method | Lanes | Rows minted | Letters | Slugs live |
    |---|---|---|---|---|---|
    | P901 | desk re-census | 5 | 12 | 2 | `celt`, `lexica` |
    | P903 | one scout, walled hosts | 1 | 6 | 4 | dge, ghost-source |
    | P905 | desk re-census | 3 | 4 | 0 | — |

    ## Next section
  MD

  def setup
    @dir = Dir.mktmpdir("nabu-yield")
    FileUtils.mkdir_p(File.join(@dir, "acquisition"))
    File.write(File.join(@dir, "acquisition", "plan.md"), BOARD)
    @catalog = store_test_db
    stats(source("celt"), 4_000)
    lexica = source("lexica")
    stats(lexica, 0)
    entries(lexica, "lex-a", 2_000)
    dge = source("dge")
    stats(dge, 0)
    entries(dge, "dge", 64_373)
  end

  def teardown
    @catalog.disconnect
    FileUtils.rm_rf(@dir)
  end

  def source(slug)
    Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
  end

  def stats(source, passages)
    @catalog[:source_stats].insert(source_id: source.id, live_documents: 1, live_passages: passages,
                                   updated_at: Time.now, note: "test")
  end

  def entries(source, slug, count)
    id = @catalog[:dictionaries].insert(source_id: source.id, slug: slug, title: slug, language: "lat")
    @catalog[:dictionary_stats].insert(dictionary_id: id, slug: slug, source_id: source.id, language: "lat",
                                       entries: count)
  end

  def test_passages_and_entries_per_segment_and_per_method
    report = Nabu::Ops::SegmentYield.new(boards_dir: @dir, catalog: @catalog).run

    refute report.skipped
    p901 = report.segments.find { |row| row.segment == "P901" }
    assert_equal [4_000, 2_000, %w[celt lexica]], [p901.passages, p901.entries, p901.slugs]
    p903 = report.segments.find { |row| row.segment == "P903" }
    assert_equal [0, 64_373, %w[ghost-source]], [p903.passages, p903.entries, p903.unknown]
    assert_equal [], report.segments.find { |row| row.segment == "P905" }.slugs

    assert_equal({ "desk re-census" => [4_000, 2_000], "one scout, walled hosts" => [0, 64_373] },
                 report.methods)
    text = report.render
    assert_match(/P901.*4,000 passages.*2,000 entries/, text)
    assert_match(/not in the catalog: ghost-source/, text)
  end

  def test_no_board_or_no_table_skips
    Dir.mktmpdir do |dir|
      assert Nabu::Ops::SegmentYield.new(boards_dir: dir, catalog: @catalog).run.skipped
      FileUtils.mkdir_p(File.join(dir, "acquisition"))
      File.write(File.join(dir, "acquisition", "plan.md"), "# Plan\n\n## 1 · Ladder\n")
      assert Nabu::Ops::SegmentYield.new(boards_dir: dir, catalog: @catalog).run.skipped
    end
  end
end
