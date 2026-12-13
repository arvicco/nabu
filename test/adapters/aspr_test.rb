# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Aspr adapter tests (P12-2): the Anglo-Saxon Poetic Records — OTA 3009, the
# complete OE poetry corpus as ONE 2.2 MB TEI file — minting one document per
# poem div keyed by its Cameron number (urn:nabu:aspr:A4.1 = Beowulf).
# Includes the shared AdapterConformance suite against the checked-in fixture
# trim (8 of 349 divs; Beowulf lines 1-24). No network: fetch runs against
# WebMock stubs of the real bitstream URL on the Oxford LLDS repository (the
# record's home since the old OTA host stopped answering). The held-ota-2019/
# subdirectory keeps the same trim cut from the copy fetched from the old
# host, so the re-pointed route is proven URN-stable against it.
class AsprTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("aspr")

  LLDS_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/3009/3009.xml"

  DOC_URNS = %w[
    urn:nabu:aspr:A3.34.15 urn:nabu:aspr:A3.34.22 urn:nabu:aspr:A4.1 urn:nabu:aspr:A16
    urn:nabu:aspr:A32.1 urn:nabu:aspr:A32.2 urn:nabu:aspr:A43.5 urn:nabu:aspr:A43.10
  ].freeze

  def conformance_adapter
    Nabu::Adapters::Aspr.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "aspr"
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_identifies_the_aspr_source
    manifest = Nabu::Adapters::Aspr.manifest
    assert_equal "aspr", manifest.id
    assert_match(/CC BY-SA 3\.0/, manifest.license)
    assert_equal "attribution", manifest.license_class
    assert_equal LLDS_URL, manifest.upstream_url
    assert_equal "aspr", manifest.parser_family
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_poem_in_file_order
    refs = Nabu::Adapters::Aspr.new.discover(FIXTURES).to_a
    assert_equal DOC_URNS, refs.map(&:id)
    assert_equal "Beowulf", refs.find { |r| r.id == "urn:nabu:aspr:A4.1" }.metadata["title"]
    assert(refs.all? { |r| r.source_id == "aspr" && r.metadata["language"] == "ang" })
  end

  def test_discover_keeps_the_title_collision_pair_apart
    refs = Nabu::Adapters::Aspr.new.discover(FIXTURES).to_a
    pair = refs.select { |r| r.metadata["title"] == "For Loss of Cattle" }
    assert_equal %w[urn:nabu:aspr:A43.5 urn:nabu:aspr:A43.10], pair.map(&:id),
                 "identical titles, distinct Cameron urns — the title-slug rejection made concrete"
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::Aspr.new.discover(dir).to_a
    end
  end

  # --- parse ------------------------------------------------------------------

  def test_parse_round_trips_beowulf_at_line_grain
    adapter = Nabu::Adapters::Aspr.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:aspr:A4.1" }
    document = adapter.parse(ref)
    assert_equal "urn:nabu:aspr:A4.1", document.urn
    assert_equal "ang", document.language
    assert_equal "Beowulf", document.title
    assert_equal 24, document.size
    assert_equal "Hwæt! We Gardena in geardagum,",
                 document.find { |p| p.urn == "urn:nabu:aspr:A4.1:1" }.text
  end

  # --- route change: the LLDS deposit vs the copy held from the old OTA host ---

  # The deposit's file differs from the held one only in two teiHeader lines
  # (the OTA contact email dropped, the idno re-pointed at the new handle);
  # every poem div is byte-identical. Both trims cut the same 8 divs, so the
  # re-pointed fetch must mint exactly the URNs and passages already held.
  def test_the_deposit_file_mints_the_same_urns_and_passages_as_the_held_copy
    adapter = Nabu::Adapters::Aspr.new
    signature = lambda do |workdir|
      adapter.discover(workdir).map do |ref|
        document = adapter.parse(ref)
        [ref.id, document.title, document.map { |p| [p.urn, p.text] }]
      end
    end
    held = signature.call(File.join(FIXTURES, "held-ota-2019"))
    Dir.mktmpdir do |workdir|
      FileUtils.cp(File.join(FIXTURES, "3009.xml"), workdir)
      deposit = signature.call(workdir)
      assert_equal DOC_URNS, deposit.map(&:first)
      assert_equal held, deposit, "the deposit file must reproduce every held URN, title and passage"
    end
  end

  def test_discover_at_the_fixture_root_reads_the_deposit_file_not_the_held_copy
    ref = Nabu::Adapters::Aspr.new.discover(FIXTURES).first
    assert_equal File.join(File.expand_path(FIXTURES), "3009.xml"), ref.path
  end

  # --- fetch (WebMock only, no network) ----------------------------------------

  def test_fetch_downloads_the_file_and_returns_report
    stub_request(:get, LLDS_URL).to_return(
      status: 200, body: File.read(File.join(FIXTURES, "3009.xml")),
      headers: { "Last-Modified" => "Wed, 31 Aug 2022 15:10:20 GMT" }
    )
    Dir.mktmpdir do |workdir|
      adapter = Nabu::Adapters::Aspr.new
      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_match(/\A\h{64}\z/, report.sha)
      assert_equal 8, adapter.discover(workdir).count, "the fetched file is discoverable in place"

      stub_request(:get, LLDS_URL)
        .with(headers: { "If-Modified-Since" => "Wed, 31 Aug 2022 15:10:20 GMT" })
        .to_return(status: 304)
      assert_equal report.sha, adapter.fetch(workdir).sha, "a 304 keeps the pinned sha"
    end
  end

  # The live case: a workdir pinned by a fetch from the old OTA host. The
  # re-pointed fetch asks LLDS conditionally with the old Last-Modified, gets
  # the newer deposit file and re-pins the state to the new URL.
  def test_fetch_over_a_workdir_pinned_to_the_old_host_moves_the_pin_to_llds
    Dir.mktmpdir do |workdir|
      FileUtils.cp(File.join(FIXTURES, "held-ota-2019", "3009.xml"), workdir)
      old_pin = {
        "last_modified" => "Fri, 19 Jul 2019 12:07:26 GMT", "sha256" => "0" * 64,
        "url" => "https://ota.bodleian.ox.ac.uk/repository/xmlui/bitstream/handle/20.500.12024/3009/3009.xml"
      }
      File.write(File.join(workdir, Nabu::FileFetch::STATE_FILE), JSON.generate(old_pin))
      stub_request(:get, LLDS_URL)
        .with(headers: { "If-Modified-Since" => "Fri, 19 Jul 2019 12:07:26 GMT" })
        .to_return(status: 200, body: File.read(File.join(FIXTURES, "3009.xml")),
                   headers: { "Last-Modified" => "Wed, 31 Aug 2022 15:10:20 GMT" })
      Nabu::Adapters::Aspr.new.fetch(workdir)
      state = JSON.parse(File.read(File.join(workdir, Nabu::FileFetch::STATE_FILE)))
      assert_equal LLDS_URL, state["url"]
      assert_equal "Wed, 31 Aug 2022 15:10:20 GMT", state["last_modified"]
      assert_equal File.read(File.join(FIXTURES, "3009.xml")), File.read(File.join(workdir, "3009.xml"))
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, LLDS_URL).to_return(status: 500)
    Dir.mktmpdir do |workdir|
      assert_raises(Nabu::FetchError) { Nabu::Adapters::Aspr.new.fetch(workdir) }
    end
  end

  # --- remote-health probe shape ------------------------------------------------

  def test_probe_targets_head_the_bitstream_with_no_metadata_endpoint
    assert_equal :http_zip, Nabu::Adapters::Aspr.remote_probe_strategy
    targets = Nabu::Adapters::Aspr.http_probe_targets
    assert_equal 1, targets.size
    target = targets.first
    assert_equal LLDS_URL, target.zip_url
    assert_nil target.metadata_url, "the license lives IN the fetched file; there is no metadata endpoint"
    assert_equal "", target.state_subdir
    assert_equal Nabu::FileFetch::STATE_FILE, target.state_file
  end

  # --- registry round-trip -------------------------------------------------------

  def test_registry_resolves_aspr_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["aspr"]
    refute_nil entry, "aspr must be registered in config/sources/"
    assert_equal Nabu::Adapters::Aspr, entry.adapter_class
    assert entry.wired, "aspr is live (owner sign-off 2026-07-11 after first sync + eyeball)"
    assert_equal Nabu::Adapters::Aspr.manifest, entry.manifest
  end
end
