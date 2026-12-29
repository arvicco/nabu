# frozen_string_literal: true

require "test_helper"

# Store::TierRuns: each source's runs of passage ids (the rowid of the
# full-text index), exact even where a revision appended a document's
# passages at the tail; read back with its staleness rules, and the tail a
# later sync adds filed by a refresh.
class TierRunsTest < Minitest::Test
  include StoreTestDB
  include BuilderWriteLaw

  Runs = Nabu::Store::TierRuns

  def setup
    @catalog = store_test_db
    @documents = {}
  end

  def source(slug)
    @catalog[:sources].where(slug: slug).get(:id) ||
      @catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
  end

  def document(slug, name)
    @documents[[slug, name]] ||= @catalog[:documents].insert(
      source_id: source(slug), urn: "urn:nabu:#{slug}:#{name}", title: name, language: "lat",
      content_sha256: "#{slug}#{name}", revision: 1, withdrawn: false
    )
  end

  # +count+ passages appended to +slug+'s document +name+; returns their ids.
  def add(slug, name, count)
    doc = document(slug, name)
    base = @catalog[:passages].where(document_id: doc).max(:sequence).to_i
    Array.new(count) do |i|
      @catalog[:passages].insert(document_id: doc, urn: "urn:nabu:#{slug}:#{name}:#{base + i + 1}",
                                 sequence: base + i + 1, language: "lat", text: "t", text_normalized: "t",
                                 content_sha_raw: "#{slug}#{name}#{base + i}", revision: 1, withdrawn: false,
                                 annotations_json: "{}")
    end
  end

  def seed
    add("poems", "a", 3)     # 1-3
    add("poems", "b", 2)     # 4-5
    add("books", "c", 4)     # 6-9
    add("poems", "d", 2)     # 10-11
    add("poems", "a", 2)     # 12-13: a revision appends poems:a at the tail
    add("books", "e", 1)     # 14
  end

  def runs(db = @catalog) = db[:tier_runs].order(:lo).select_map(%i[lo hi slug passages])

  def test_runs_are_exact_where_a_document_spans_others
    seed
    summary = Runs.rebuild!(catalog: @catalog)
    assert_equal [[1, 5, "poems", 5], [6, 9, "books", 4], [10, 13, "poems", 4], [14, 14, "books", 1]], runs
    assert_equal 4, summary.runs
    assert_equal 14, summary.high_water
    assert_equal 14, summary.passages
  end

  def test_two_documents_whose_passages_alternate_are_cut_into_single_ids
    add("poems", "x", 1) # 1
    add("books", "y", 1) # 2
    add("poems", "x", 1) # 3
    add("books", "y", 2) # 4-5
    Runs.rebuild!(catalog: @catalog)
    assert_equal [[1, 1, "poems", 1], [2, 2, "books", 1], [3, 3, "poems", 1], [4, 5, "books", 2]], runs
  end

  def test_the_snapshot_reads_the_runs_and_a_later_sync_is_the_live_tail
    seed
    Runs.rebuild!(catalog: @catalog)
    snapshot = Runs.snapshot(@catalog)
    assert snapshot.usable?
    assert_equal 14, snapshot.high_water
    assert_equal [1, 5, "poems"], snapshot.runs.first

    add("books", "e", 2) # 15-16
    add("poems", "f", 1) # 17
    assert Runs.snapshot(@catalog).usable?, "ids above the mark are the live tail, the runs below stay true"
    assert_equal 14, Runs.snapshot(@catalog).high_water

    summary = Runs.refresh!(catalog: @catalog)
    assert_equal :tail, summary.mode
    assert_equal [[1, 5, "poems", 5], [6, 9, "books", 4], [10, 13, "poems", 4], [14, 16, "books", 3],
                  [17, 17, "poems", 1]], runs
    assert_equal 17, Runs.snapshot(@catalog).high_water
    assert_equal :current, Runs.refresh!(catalog: @catalog).mode
  end

  def test_an_unbuilt_table_or_other_code_or_another_catalogue_is_not_usable
    seed
    assert_equal Runs::NOT_BUILT, Runs.snapshot(@catalog).reason
    Runs.rebuild!(catalog: @catalog)
    @catalog[:tier_runs_stamps].where(key: "format").update(value: "other")
    assert_match(/other code/, Runs.snapshot(@catalog).reason)
    assert_equal :whole, Runs.refresh!(catalog: @catalog).mode, "an unusable build is rebuilt whole"
    @catalog[:tier_runs].where(lo: 6).update(source_id: source("poems"))
    Runs.forget!(@catalog)
    assert_match(/no longer matches the catalogue/, Runs.snapshot(@catalog).reason)
  end

  # The table depends on the catalogue and on what a row means, never on
  # the bytes of its builder: a build is stamped with the row format, so an
  # edit to the builder file leaves it usable.
  def test_a_build_is_stamped_with_the_row_format_not_the_code
    seed
    Runs.rebuild!(catalog: @catalog)
    stamps = @catalog[:tier_runs_stamps].to_hash(:key, :value)
    assert_equal Runs::FORMAT, stamps["format"]
    refute stamps.key?("code"), "no digest of the builder's code"
    source = File.read(File.expand_path("../../lib/nabu/store/tier_runs.rb", __dir__))
    refute_match(/File\.read|Digest/, source, "the stamp reads no code file")
  end

  # A build stamped before the format, by the builder digest of the code
  # whose rows already mean format 1, stays usable; any other digest does not.
  def test_a_build_stamped_by_an_earlier_code_digest_of_the_same_rows_stays_usable
    seed
    Runs.rebuild!(catalog: @catalog)
    @catalog[:tier_runs_stamps].where(key: "format").delete
    @catalog[:tier_runs_stamps].insert(key: "code", value: Runs::FORMAT_ONE_CODES.first)
    Runs.forget!(@catalog)
    assert Runs.snapshot(@catalog).usable?
    @catalog[:tier_runs_stamps].where(key: "code").update(value: "0123456789abcdef")
    Runs.forget!(@catalog)
    assert_match(/other code/, Runs.snapshot(@catalog).reason)
  end

  def test_the_snapshot_is_read_once_per_handle_until_a_build
    seed
    Runs.rebuild!(catalog: @catalog)
    first = Runs.snapshot(@catalog)
    assert_same first, Runs.snapshot(@catalog), "kept on the handle while the stamps stand"
    add("books", "g", 1)
    Runs.refresh!(catalog: @catalog)
    refute_same first, Runs.snapshot(@catalog), "a build writes new stamps, so the runs are read again"
    assert_equal 15, Runs.snapshot(@catalog).high_water
  end

  def test_rebuild_is_idempotent
    seed
    Runs.rebuild!(catalog: @catalog)
    before = runs
    Runs.rebuild!(catalog: @catalog)
    assert_equal before, runs
  end

  # -- the shared builder law (test/support/builder_write_law.rb) -----------

  def builder_law_catalog
    seed if @catalog[:passages].empty?
    @catalog
  end

  def builder_law_build!(db) = Runs.rebuild!(catalog: db)

  def builder_law_starve!(db)
    db[:passages].delete
  end

  def builder_law_rows(db) = db[:tier_runs]
end
