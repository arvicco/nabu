# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Nabu::Adapters::GlossgaFetch — the paged read of the GlossGA API: every
# words page, the sources and authors listings, regrouped by work. WebMock
# only; the page bodies are built from the real fixture page (its 20
# records and meta block, test/fixtures/glossga), re-paged at 10 records
# so the paging and integrity rules can be exercised.
class GlossgaFetchTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("glossga")
  KLASS = Nabu::Adapters::GlossgaFetch
  PAGE = 10

  def real_page = JSON.parse(File.read(File.join(FIXTURES, "api", "words-page-1-limit-20.json")))

  def records = real_page["data"]

  def words_body(page, data: records.each_slice(PAGE).to_a.fetch(page - 1), total: 20, last_page: 2,
                 license: "CC BY 4.0")
    meta = real_page["meta"].merge("total" => total, "per_page" => PAGE, "current_page" => page,
                                   "last_page" => last_page)
    meta["license"] = meta["license"].merge("name" => license)
    JSON.generate("data" => data, "meta" => meta, "links" => {})
  end

  def stub_words(page, **)
    stub_request(:get, KLASS.words_url(page, page_size: PAGE)).to_return(status: 200, body: words_body(page, **))
  end

  def stub_listings(sources: File.read(File.join(FIXTURES, "sources.json")))
    stub_request(:get, KLASS.listing_url("sources")).to_return(status: 200, body: sources)
    stub_request(:get, KLASS.listing_url("authors"))
      .to_return(status: 200, body: File.read(File.join(FIXTURES, "authors.json")))
  end

  def sync(dir, guard: nil, sleeper: ->(_) {})
    KLASS.sync!(dir: dir, attic_dir: File.join(dir, ".attic"), page_size: PAGE, delay: 0, guard: guard,
                sleeper: sleeper)
  end

  def stub_all
    stub_words(1)
    stub_words(2)
    stub_listings
  end

  def test_lands_every_record_grouped_by_work_with_the_sidecars_and_state
    stub_all
    Dir.mktmpdir do |dir|
      result = sync(dir)
      assert_equal [20, 20, 1, 0, 4], [result.advertised, result.records, result.documents, result.unsourced,
                                       result.requests]
      assert_match(/\A\h{64}\z/, result.sha)
      landed = File.readlines(File.join(dir, "records", "100001.jsonl")).map { |line| JSON.parse(line) }
      assert_equal records.sort_by { |r| r["id"] }, landed
      assert_equal JSON.parse(File.read(File.join(FIXTURES, "sources.json"))),
                   JSON.parse(File.read(File.join(dir, "sources.json")))
      assert File.file?(File.join(dir, "authors.json"))
      state = JSON.parse(File.read(File.join(dir, KLASS::STATE_FILE)))
      assert_equal [20, ["records/100001.jsonl"]], [state["advertised"], state["files"]]
      refute Dir.exist?(File.join(dir, KLASS::STAGING_DIR)), "the staging is cleared after landing"
      assert_equal File.read(File.join(FIXTURES, "records", "100001.jsonl")),
                   File.read(File.join(dir, "records", "100001.jsonl")),
                   "the fixture's record file is exactly what the fetch lands"
    end
  end

  def test_the_read_is_paced_between_requests
    stub_all
    pauses = []
    Dir.mktmpdir do |dir|
      KLASS.sync!(dir: dir, attic_dir: File.join(dir, ".attic"), page_size: PAGE, delay: 1.0,
                  sleeper: ->(seconds) { pauses << seconds })
    end
    assert_equal [1.0, 1.0, 1.0], pauses, "one pause between each two of the four requests"
  end

  def test_a_record_naming_no_work_lands_in_the_unsourced_file
    unsourced = records.first(PAGE).each_with_index.map { |r, i| i.zero? ? r.merge("source" => nil) : r }
    stub_words(1, data: unsourced)
    stub_words(2)
    stub_listings
    Dir.mktmpdir do |dir|
      result = sync(dir)
      assert_equal [1, 2], [result.unsourced, result.documents]
      assert_equal 1, File.readlines(File.join(dir, "records", "unsourced.jsonl")).size
    end
  end

  def test_a_licence_drift_aborts_before_anything_lands
    stub_words(1, license: "CC BY-NC 4.0")
    Dir.mktmpdir do |dir|
      error = assert_raises(KLASS::Error) { sync(dir) }
      assert_match(/licence object reads "CC BY-NC 4\.0"/, error.message)
      refute Dir.exist?(File.join(dir, "records"))
    end
  end

  def test_a_total_that_moves_mid_read_aborts_and_clears_the_staging
    stub_words(1)
    stub_words(2, total: 21)
    Dir.mktmpdir do |dir|
      error = assert_raises(KLASS::Error) { sync(dir) }
      assert_match(/upstream moved mid-read/, error.message)
      refute Dir.exist?(File.join(dir, KLASS::STAGING_DIR))
      refute Dir.exist?(File.join(dir, "records"))
    end
  end

  def test_records_that_do_not_add_up_to_the_total_abort
    stub_words(1)
    stub_words(2, data: records.first(PAGE)) # page 2 repeats page 1: a boundary that moved
    stub_listings
    Dir.mktmpdir do |dir|
      error = assert_raises(KLASS::Error) { sync(dir) }
      assert_match(/hold 10 distinct of 20 records, upstream advertises 20/, error.message)
      refute Dir.exist?(File.join(dir, "records"))
    end
  end

  def test_a_listing_that_needs_paging_aborts
    stub_words(1)
    stub_words(2)
    sources = JSON.parse(File.read(File.join(FIXTURES, "sources.json")))
    sources["meta"]["last_page"] = 2
    stub_listings(sources: JSON.generate(sources))
    Dir.mktmpdir do |dir|
      error = assert_raises(KLASS::Error) { sync(dir) }
      assert_match(/sources: 2 pages/, error.message)
    end
  end

  def test_an_interrupted_read_resumes_at_the_page_grain_while_the_total_holds
    stub_words(1)
    stub_request(:get, KLASS.words_url(2, page_size: PAGE)).to_return(status: 404)
    Dir.mktmpdir do |dir|
      assert_raises(KLASS::Error) { sync(dir) }
      WebMock.reset!
      stub_words(1)
      stub_listings
      FileUtils.mkdir_p(File.join(dir, KLASS::STAGING_DIR, "pages"))
      File.write(File.join(dir, KLASS::STAGING_DIR, "pages", "00002.json"), words_body(2))
      result = sync(dir)
      assert_equal 20, result.records
      assert_not_requested :get, KLASS.words_url(2, page_size: PAGE)
    end
  end

  def test_a_server_error_retries_then_succeeds
    stub_request(:get, KLASS.words_url(1, page_size: PAGE))
      .to_return({ status: 503 }, { status: 200, body: words_body(1) })
    stub_words(2)
    stub_listings
    Dir.mktmpdir { |dir| assert_equal 20, sync(dir).records }
  end

  def test_a_vanished_work_is_atticked_after_the_guard_sees_it
    stub_all
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "records"))
      File.write(File.join(dir, "records", "100099.jsonl"), "{\"id\":1}\n")
      seen = nil
      result = sync(dir, guard: ->(doomed) { seen = doomed })
      assert_equal [File.join(dir, "records", "100099.jsonl")], seen
      assert_equal ["records/100099.jsonl"], result.atticked
      refute File.exist?(File.join(dir, "records", "100099.jsonl"))
      assert File.file?(File.join(dir, ".attic", "records", "100099.jsonl"))
      assert JSON.parse(File.read(File.join(dir, ".attic", Nabu::GitFetch::ATTIC_MANIFEST))).key?("records/100099.jsonl")
    end
  end

  def test_a_raising_guard_leaves_the_tree_unchanged
    stub_all
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "records"))
      File.write(File.join(dir, "records", "100099.jsonl"), "{\"id\":1}\n")
      assert_raises(Nabu::SyncAborted) do
        sync(dir, guard: lambda { |_|
          raise Nabu::SyncAborted.new(existing_count: 1, would_withdraw_count: 1, threshold: 0.2)
        })
      end
      assert File.file?(File.join(dir, "records", "100099.jsonl"))
      refute File.exist?(File.join(dir, "records", "100001.jsonl"))
    end
  end

  def test_the_adapter_fetch_reports_counts_in_its_notes
    stub_request(:get, KLASS.words_url(1)).to_return(status: 200, body: words_body(1, data: records, last_page: 1))
    stub_listings
    Dir.mktmpdir do |dir|
      report = Nabu::Adapters::Glossga.new(delay: 0).fetch(dir)
      assert_match(/\A20 word record\(s\) of 20 advertised in 1 work file\(s\) \(0 naming no work\); 3 request\(s\)\z/,
                   report.notes)
      assert_equal ["glossga:100001"], Nabu::Adapters::Glossga.new.discover(dir).map(&:id)
    end
  end
end
