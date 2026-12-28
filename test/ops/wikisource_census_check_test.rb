# frozen_string_literal: true

require_relative "../test_helper"
require "tmpdir"

# The read-only census check of the held Wikisource sources
# (Nabu::Ops::WikisourceCensusCheck): where a source keeps its own census
# in canonical/, every census entry must have its page file; where it
# keeps none, the held pages bound what the API's result-size cap could
# have dropped from a batch.
class WikisourceCensusCheckTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def write(rel, value)
    path = File.join(@root, rel)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, JSON.generate(value))
  end

  def envelope(pageid, title, bytes) = { "title" => title, "pageid" => pageid, "revid" => 1, "wikitext" => "a" * bytes }

  def row(slug) = Nabu::Ops::WikisourceCensusCheck.new(canonical_dir: @root, slugs: [slug]).rows.first

  def test_a_cone_census_with_every_page_held_is_whole
    write("ca/cone.json", "pages" => { "1" => "A", "2" => "B" }, "indexes" => {})
    write("ca/pages/1.json", envelope(1, "A", 10))
    write("ca/pages/2.json", envelope(2, "B", 10))
    result = row("ca")
    assert_equal :whole, result.verdict
    assert_equal ["cone.json", 2, 2], [result.census, result.census_count, result.held]
  end

  def test_a_cone_census_entry_without_its_page_is_short
    write("ca/cone.json", "pages" => { "1" => "A", "2" => "B" })
    write("ca/pages/1.json", envelope(1, "A", 10))
    result = row("ca")
    assert_equal :short, result.verdict
    assert_equal ["B"], result.missing
  end

  def test_a_proofread_index_census_is_read_by_page_number
    write("dict/index.json", "index" => "Index:X", "pages" => [{ "n" => 1, "title" => "Page:X/1" },
                                                               { "n" => 2, "title" => "Page:X/2" }])
    write("dict/pages/1.json", envelope(9, "Page:X/1", 10))
    result = row("dict")
    assert_equal :short, result.verdict
    assert_equal ["Page:X/2"], result.missing
  end

  def test_a_proofread_index_census_counts_only_the_body_its_reader_fetches
    write("dict/index.json", "pages" => [{ "n" => 1, "title" => "Page:X/1" }, { "n" => 2, "title" => "Page:X/2" }])
    write("dict/pages/2.json", envelope(9, "Page:X/2", 10))
    check = Nabu::Ops::WikisourceCensusCheck.new(canonical_dir: @root, slugs: ["dict"], bodies: { "dict" => (2..2) })
    assert_equal([:whole, 1], check.rows.first.then { |result| [result.verdict, result.census_count] })
  end

  def test_a_member_census_is_read_by_namespace
    write("newar/members.json", "members" => [{ "pageid" => 5, "ns" => 0, "title" => "Poem" },
                                              { "pageid" => 6, "ns" => 106, "title" => "Index:Y" },
                                              { "pageid" => 7, "ns" => 104, "title" => "Page:Y/1" }])
    write("newar/poems/5.json", envelope(5, "Poem", 10))
    write("newar/indexes/6.json", envelope(6, "Index:Y", 10))
    assert_equal :whole, row("newar").verdict
  end

  def test_without_a_census_small_batches_cannot_have_reached_the_cap
    write("ru/pages/1.json", envelope(1, "A", 1000))
    write("ru/pages/2.json", envelope(2, "B", 1000))
    result = row("ru")
    assert_equal :bounded, result.verdict
    assert_nil result.census
    assert_equal 2000, result.largest_batch_bytes
  end

  def test_without_a_census_a_batch_near_the_cap_is_at_risk
    big = (Nabu::Ops::WikisourceCensusCheck::SAFE_BATCH_BYTES / 2) + 1
    write("te/pages/1.json", envelope(1, "A", big))
    write("te/pages/2.json", envelope(2, "B", big))
    assert_equal :at_risk, row("te").verdict
  end

  def test_an_unheld_source_says_so
    assert_equal :not_held, row("nothing").verdict
  end
end
