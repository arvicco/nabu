# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "json"

# Nabu::AlimFetch against Solr select responses assembled from the real
# ALIM records in test/fixtures/alim/records/ (each record file IS the
# Solr document as served; the response envelope — numFound, docs — is
# restated at stub time for the slice the test serves). No network.
class AlimFetchTest < Minitest::Test
  SELECT = Nabu::AlimFetch::SELECT_URL
  RECORDS = File.join(Nabu::TestSupport.fixtures("alim"), "records")
  GRAINS = [
    Nabu::AlimFetch::Grain.new(name: "works", filter: "-isdocument_b:true", fields: %w[sf_unique_id title_s],
                               rows: 2),
    Nabu::AlimFetch::Grain.new(name: "charters", filter: "isdocument_b:true", fields: %w[sf_unique_id title_s],
                               rows: 3)
  ].freeze

  def docs(grain) = Dir.glob(File.join(RECORDS, grain, "*.json")).map { JSON.parse(File.read(_1)) }

  def body(total, slice) = JSON.generate({ "response" => { "numFound" => total, "start" => 0, "docs" => slice } })

  def stub_grain(grain, filter, rows, records: docs(grain), total: records.size)
    stub_request(:get, SELECT).with(query: hash_including("fq" => filter, "rows" => "0"))
                              .to_return(status: 200, body: body(total, []))
    records.each_slice(rows).with_index do |slice, page|
      stub_request(:get, SELECT)
        .with(query: hash_including("fq" => filter, "rows" => rows.to_s, "start" => (page * rows).to_s,
                                    "sort" => "sf_unique_id asc"))
        .to_return(status: 200, body: body(total, slice))
    end
  end

  def stub_all
    stub_grain("works", "-isdocument_b:true", 2)
    stub_grain("charters", "isdocument_b:true", 3)
  end

  def sync(dir, **)
    Nabu::AlimFetch.sync!(dir: dir, attic_dir: File.join(dir, ".attic"), grains: GRAINS, delay: 0, **)
  end

  def test_every_record_lands_as_one_file_per_grain
    stub_all
    Dir.mktmpdir do |dir|
      result = sync(dir)
      assert_equal 9, result.records
      assert_equal({ "works" => 4, "charters" => 5 }, result.counts)
      assert_match(/\A\h{64}\z/, result.sha)
      landed = JSON.parse(File.read(File.join(dir, "records", "works", "AgoraBook_188.json")))
      assert_equal "Carmen de Ambrosio grammatico", landed["title_s"]
      ledger = JSON.parse(File.read(File.join(dir, Nabu::AlimFetch::LEDGER_FILE)))
      assert_equal 9, ledger["files"].size
      assert_equal 6, ledger.dig("harvest", "requests"), "two counts + two works pages + two charter pages"
      refute Dir.exist?(File.join(dir, Nabu::AlimFetch::STAGING_DIR))
    end
  end

  def test_the_pace_sleeps_between_requests_never_before_the_first
    stub_all
    slept = []
    Dir.mktmpdir do |dir|
      Nabu::AlimFetch.sync!(dir: dir, attic_dir: File.join(dir, ".attic"), grains: GRAINS, delay: 3.0,
                            sleeper: ->(s) { slept << s })
    end
    assert_equal [3.0] * 5, slept
  end

  def test_a_short_page_aborts_with_the_live_tree_untouched
    stub_grain("works", "-isdocument_b:true", 2, records: docs("works").first(2), total: 3)
    stub_request(:get, SELECT).with(query: hash_including("fq" => "-isdocument_b:true", "start" => "2"))
                              .to_return(status: 200, body: body(3, []))
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::AlimFetch::Error) { sync(dir) }
      assert_match(/returned 0 of 1 records/, error.message)
      refute Dir.exist?(File.join(dir, "records"))
      refute Dir.exist?(File.join(dir, Nabu::AlimFetch::STAGING_DIR))
    end
  end

  def test_a_moved_total_aborts
    stub_request(:get, SELECT).with(query: hash_including("fq" => "-isdocument_b:true", "rows" => "0"))
                              .to_return(status: 200, body: body(3, []))
    stub_request(:get, SELECT).with(query: hash_including("fq" => "-isdocument_b:true", "rows" => "2"))
                              .to_return(status: 200, body: body(4, docs("works").first(2)))
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::AlimFetch::Error) { sync(dir) }
      assert_match(/numFound moved 3 → 4/, error.message)
    end
  end

  def test_a_record_upstream_stopped_serving_goes_to_the_attic
    stub_all
    Dir.mktmpdir do |dir|
      sync(dir)
      WebMock.reset!
      kept = docs("works").reject { |doc| doc["sf_unique_id"] == "AgoraBook_9924" }
      stub_grain("works", "-isdocument_b:true", 2, records: kept)
      stub_grain("charters", "isdocument_b:true", 3)
      doomed = nil
      result = sync(dir, guard: ->(paths) { doomed = paths })
      assert_equal [File.join(dir, "records", "works", "AgoraBook_9924.json")], doomed
      assert_equal ["records/works/AgoraBook_9924.json"], result.atticked
      assert_path_exists File.join(dir, ".attic", "records", "works", "AgoraBook_9924.json")
      refute_path_exists File.join(dir, "records", "works", "AgoraBook_9924.json")
    end
  end
end
