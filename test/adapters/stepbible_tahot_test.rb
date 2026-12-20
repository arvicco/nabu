# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# TAHOT adapter tests: STEPBible-Data's Translators Amalgamated Hebrew OT,
# four word-per-row files, one document per OT book. Includes the shared
# AdapterConformance suite against the checked-in excerpts (README.md
# there). No network: fetch runs against WebMock stubs of the pinned raw
# URLs.
class StepbibleTahotTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("stepbible-tahot")
  ADAPTER = Nabu::Adapters::StepbibleTahot

  BOOK_URNS = %w[gen josh neh job ps dan mal].map { |tail| "urn:nabu:stepbible-tahot:#{tail}" }.freeze

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "stepbible-tahot"
  end

  def document(tail)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:stepbible-tahot:#{tail}" })
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_identifies_the_source
    manifest = ADAPTER.manifest
    assert_equal "stepbible-tahot", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/\ACC BY 4\.0/, manifest.license)
    assert_equal "https://github.com/STEPBible/STEPBible-Data", manifest.upstream_url
    assert_equal "tahot-tsv", manifest.parser_family
  end

  # The same repository and commit the held TAGNT pins.
  def test_parts_pin_raw_urls_at_the_tagnt_commit
    assert_equal Nabu::Adapters::StepbibleTagnt::COMMIT, ADAPTER::COMMIT
    assert_equal 4, ADAPTER::PARTS.size
    assert_equal "https://raw.githubusercontent.com/STEPBible/STEPBible-Data/" \
                 "5de0a47f35f0fc13dfe1430d104e5db8a4285f9c/Translators%20Amalgamated%20OT%2BNT/" \
                 "TAHOT%20Gen-Deu%20-%20Translators%20Amalgamated%20Hebrew%20OT%20-%20STEPBible.org%20CC%20BY.txt",
                 ADAPTER::PARTS.first.url
    assert(ADAPTER::PARTS.all? { |p| p.blob.match?(/\A\h{40}\z/) })
    assert_equal 39, ADAPTER::BOOKS.size
  end

  # The git blob id of a body — upstream's own identity for the file at
  # the commit (the held TAGNT file reproduces its tree entry this way).
  def test_blob_id_is_gits
    assert_equal "e69de29bb2d1d6434b8b29ae775ad8c2e48c5391", ADAPTER.blob_id("")
    assert_equal Digest::SHA1.hexdigest("blob 3\0abc"), ADAPTER.blob_id("abc")
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_book_in_canonical_order
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal BOOK_URNS, refs.map(&:id)
    assert(refs.all? { |r| r.source_id == "stepbible-tahot" })
    assert_equal(%w[Genesis Joshua Nehemiah Job Psalms Daniel Malachi], refs.map { |r| r.metadata["title"] })
  end

  # The urn tails are OSHB's own book stems (downcased), so the Hebrew
  # Bibles share book identity and the alignment map is OSHB's verbatim.
  def test_urn_tails_mirror_oshb
    oshb = %w[gen exod lev num deut josh judg ruth 1sam 2sam 1kgs 2kgs 1chr 2chr ezra neh esth job ps prov
              eccl song isa jer lam ezek dan hos joel amos obad jonah mic nah hab zeph hag zech mal]
    assert_equal oshb.sort, ADAPTER::BOOKS.values.map(&:first).sort
  end

  def test_discovery_skips_are_clean_on_the_fixture_tree
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert skips.clean?
    assert_equal 0, skips.unrecognized
  end

  def test_a_stray_text_file_is_unrecognized
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "notes.txt"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      refute skips.clean?
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
  end

  # --- parse ------------------------------------------------------------------

  def test_fixture_passage_counts
    counts = BOOK_URNS.to_h { |urn| [urn.split(":").last, document(urn.split(":").last).size] }
    assert_equal({ "gen" => 6, "josh" => 2, "neh" => 1, "job" => 1, "ps" => 3, "dan" => 2, "mal" => 6 }, counts)
  end

  def test_parse_carries_title_language_and_hebrew_grid
    doc = document("ps")
    assert_equal "urn:nabu:stepbible-tahot:ps", doc.urn
    assert_equal "Psalms", doc.title
    assert_equal "hbo", doc.language
    assert_equal "urn:nabu:stepbible-tahot:ps:3.1", doc.to_a[1].urn
    assert_equal "arc", document("dan").to_a.last.language
  end

  def test_parse_is_idempotent
    first = document("gen")
    second = document("gen")
    assert_equal first.map(&:urn), second.map(&:urn)
    assert_equal first.map(&:text), second.map(&:text)
    assert_equal first.map(&:annotations), second.map(&:annotations)
  end

  # --- fetch (WebMock only, no network) ------------------------------------------

  def test_fetch_lands_all_four_files_and_verifies_the_pins
    bodies = stub_parts
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(pins: pins_for(bodies)).fetch(dir)
      assert_equal ADAPTER::COMMIT, report.sha
      ADAPTER::PARTS.each do |part|
        assert_equal bodies.fetch(part.filename), File.binread(File.join(dir, part.dir, part.filename))
      end
      assert_equal BOOK_URNS, ADAPTER.new.discover(dir).map(&:id)
    end
  end

  def test_fetch_aborts_on_drift_with_the_tree_untouched
    bodies = stub_parts
    pins = pins_for(bodies).merge(ADAPTER::PARTS.last.filename => "0" * 40)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(pins: pins).fetch(dir) }
      assert_match(/drifted/, error.message)
      assert_empty Dir.children(dir), "no file is written when any pin fails"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    ADAPTER::PARTS.each { |part| stub_request(:get, part.url).to_return(status: 500) }
    Dir.mktmpdir do |dir|
      assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
    end
  end

  # --- registry round-trip -------------------------------------------------------

  def test_registry_resolves_the_source_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["stepbible-tahot"]
    refute_nil entry, "stepbible-tahot must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-20"
    assert_equal ADAPTER.manifest, entry.manifest
  end

  private

  def stub_parts
    ADAPTER::PARTS.to_h do |part|
      body = File.binread(File.join(FIXTURES, part.dir, part.filename))
      stub_request(:get, part.url).to_return(status: 200, body: body)
      [part.filename, body]
    end
  end

  def pins_for(bodies)
    bodies.transform_values { |body| ADAPTER.blob_id(body) }
  end
end
