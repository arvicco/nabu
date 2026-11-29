# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# YCOEP adapter tests: the York-Helsinki Parsed Corpus of Old English
# Poetry, the prose corpus's sibling on the same shared York layer. The
# corpus is research_private (Academic Use; "not in the public domain"),
# so its bytes live only under the gitignored local/fixtures/ycoep/ (tree/
# mirrors the flat unpacked zip; README with the re-cut recipe) and every
# data-bearing case skips when they are absent.
class YcoepTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  SLUG = "ycoep"
  ZIP_URL = Nabu::Adapters::Ycoep::ZIP_URL
  BRUNAN = "urn:nabu:ycoep:cobrunan"
  EXETER = "urn:nabu:ycoep:coexeter"
  CYNEW = "urn:nabu:ycoep:cocynew"

  def conformance_adapter = Nabu::Adapters::Ycoep.new

  def conformance_workdir
    require_fixtures!
    tree
  end

  def conformance_expected_source_id = SLUG

  def adapter = Nabu::Adapters::Ycoep.new

  # --- manifest and fetch contract (run without bytes) --------------------------

  def test_manifest_is_research_private_with_the_verbatim_terms
    manifest = Nabu::Adapters::Ycoep.manifest
    assert_equal SLUG, manifest.id
    assert_equal "research_private", manifest.license_class
    assert_includes manifest.license, "available without fee for educational and research purposes, " \
                                      "but it is not in the public domain"
    assert_includes manifest.license, "To use and to make personal copies of any part of the data " \
                                      "collections only for the purposes of non-commercial research or teaching"
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/handle/20.500.14106/2425", manifest.upstream_url
  end

  def test_the_fetch_is_the_pinned_llds_bitstream
    assert_equal "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2425/" \
                 "2425.zip?sequence=4&isAllowed=y", ZIP_URL
    assert_equal "302f463d739862df389eca804fd99faf2b568c8ece61ff8539464072928eac1d",
                 Nabu::Adapters::Ycoep::ZIP_SHA256
    assert_empty Nabu::Adapters::Ycoep.materialized_paths
  end

  def test_fetch_aborts_on_a_sha_pin_mismatch_with_the_tree_untouched
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_of({ "note.txt" => "x\n" }))
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  # --- discover / parse (data-bearing) ---------------------------------------------

  def test_fetch_of_the_flat_zip_discovers_in_place
    require_fixtures!
    body = zip_of(Dir.children(tree).sort.to_h { |name| [name, File.binread(File.join(tree, name))] })
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      fetcher = Nabu::Adapters::Ycoep.new(pin: Digest::SHA256.hexdigest(body))
      fetcher.fetch(workdir)
      assert_equal [BRUNAN, CYNEW, EXETER], fetcher.discover(workdir).map(&:id)
      assert_equal 0, fetcher.discovery_skips(workdir).skipped_by_rule
    end
  end

  def test_passage_censuses_and_citations
    require_fixtures!
    assert File.binread(File.join(tree, "cobrunan.psd")).include?("\r"), "the specimen keeps upstream's bare CR"
    assert_equal({ BRUNAN => 26, CYNEW => 2, EXETER => 8 }, refs.to_h { |ref| [ref.id, adapter.parse(ref).size] })
    assert_equal "16.1.4", tails(document(BRUNAN)).first, "page.line.token, the ID after the file name"
    assert_equal "ang", document(BRUNAN).language
  end

  def test_the_surface_is_decoded_old_english_verse
    require_fixtures!
    first = document(BRUNAN).first.text
    assert first.start_with?("Her æþelstan cyning, eorla"), first
    refute_match(/\+[a-zA-Z]/, first)
    assert_includes document(BRUNAN).first.annotations.fetch("tokens"),
                    { "form" => "broþor", "pos" => "N", "morph" => "N" }
  end

  def test_a_tree_without_an_id_takes_its_predecessors_ref_with_a_suffix
    require_fixtures!
    brunan = document(BRUNAN)
    assert_includes tails(brunan), "18.40.32-2"
    assert_equal [{ "after" => "cobrunan,18.40.32", "id" => "cobrunan,18.40.32-2" }],
                 brunan.metadata.fetch("unnumbered_trees")
  end

  def test_the_full_stop_placeholder_leaves_the_surface_and_stays_a_token
    require_fixtures!
    passage = document(EXETER).find { |p| p.urn.end_with?(":145.86.180") }
    refute_includes passage.text, "FULL-STOP"
    assert passage.text.end_with?("wacran"), passage.text
    assert_includes passage.annotations.fetch("tokens"), { "form" => "FULL-STOP", "pos" => "." }
  end

  def test_a_marker_written_without_its_wrapper_reads_as_a_marker
    require_fixtures!
    assert_includes File.binread(File.join(tree, "cocynew.psd")), "\r(CODE <R_884>)\r", "the real unwrapped bytes"
    cynew = document(CYNEW)
    assert_equal(%w[90.883.731 90.884.733], tails(cynew))
    assert_equal 1, cynew.metadata.fetch("unwrapped_blocks")
    assert_equal "ELENE", cynew.title
    refute cynew.metadata.key?("unnumbered_trees"), "a marker is not a tree — it takes no ID"
  end

  def test_the_poem_titles_ride_the_document_and_each_passage
    require_fixtures!
    exeter = document(EXETER)
    assert_equal ["THE WANDERER", "THE SEAFARER"], exeter.metadata.fetch("poems")
    assert_equal "THE WANDERER · THE SEAFARER", exeter.title
    assert_equal "THE WANDERER", exeter.first.annotations.fetch("poem")
    assert_equal "THE SEAFARER", exeter.passages.last.annotations.fetch("poem")
    assert_equal "THE BATTLE OF BRUNANBURH 937", document(BRUNAN).title
  end

  def test_loads_idempotently_into_the_store
    require_fixtures!
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: SLUG, name: "YCOEP", adapter_class: "Nabu::Adapters::Ycoep",
                                        license_class: "research_private")
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 3, first.added
    assert_equal 36, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: tree, full: true)
    assert_equal 3, second.skipped
    assert_equal 36, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  def test_registry_resolves_the_source_wired
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))[SLUG]
    refute_nil entry
    assert_equal Nabu::Adapters::Ycoep, entry.adapter_class
    assert entry.wired, "live since the verified first sync (2026-11-29)"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (Academic Use: no redistribution — bytes never in git)"
  end

  def tree = File.join(Nabu::TestSupport.local_fixtures(SLUG), "tree")

  def refs = adapter.discover(tree).to_a

  def document(urn)
    ref = refs.find { |r| r.id == urn } || flunk("discover must yield #{urn}")
    adapter.parse(ref)
  end

  def tails(document) = document.map { |p| p.urn.delete_prefix("#{document.urn}:") }

  def zip_of(members)
    Dir.mktmpdir do |dir|
      staging = File.join(dir, "staging")
      members.each do |name, body|
        path = File.join(staging, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, body)
      end
      Nabu::Shell.run("zip", "-q", "-r", File.join(dir, "out.zip"), *members.keys, chdir: staging)
      File.binread(File.join(dir, "out.zip"))
    end
  end
end
