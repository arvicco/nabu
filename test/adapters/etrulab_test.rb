# frozen_string_literal: true

require "test_helper"

# EtruLab adapter tests: one document per CIE EpiDoc record, file-name
# identity, Pauli's face breaks and two-sided records, the Latin and the
# forged records, the find region and the holding collection, the named
# open-etruscan counterpart (a distinct edition, never skipped), the pinned
# ZipFetch (WebMock), and idempotent loading. Fixtures: six whole records
# (test/fixtures/etrulab/README.md).
class EtrulabTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("etrulab")

  URNS = %w[
    urn:nabu:etrulab:cie_116 urn:nabu:etrulab:cie_169 urn:nabu:etrulab:cie_27
    urn:nabu:etrulab:cie_272 urn:nabu:etrulab:cie_3 urn:nabu:etrulab:cie_88
  ].freeze

  def conformance_adapter = Nabu::Adapters::Etrulab.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "etrulab"

  def parse(urn)
    adapter = Nabu::Adapters::Etrulab.new
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_is_the_zenodo_cc_by_record
    manifest = Nabu::Adapters::Etrulab.manifest
    assert_equal "etrulab", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/cc-by-4\.0/, manifest.license)
    assert_equal "https://zenodo.org/records/25460388", manifest.upstream_url
    assert_equal :http_zip, Nabu::Adapters::Etrulab.remote_probe_strategy
  end

  def test_discover_takes_every_record_and_skips_nothing
    adapter = Nabu::Adapters::Etrulab.new
    assert_equal URNS, adapter.discover(FIXTURES).map(&:id)
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.skipped_by_rule, "a counterpart in open-etruscan is another edition, not a twin"
    assert_equal 0, skips.unrecognized
    assert_match(/5 of 6 records also held in open-etruscan/, skips.notes.join)
  end

  def test_a_two_sided_ossuary_cites_its_sides
    document = parse("urn:nabu:etrulab:cie_88")
    assert_equal "ett", document.language
    assert_equal %w[urn:nabu:etrulab:cie_88:a:1 urn:nabu:etrulab:cie_88:b:1], document.map(&:urn)
    assert_equal ["a · pecni", "ril · LIII · leine"], document.map(&:text)
  end

  def test_face_breaks_join_a_word_split_at_the_corner
    document = parse("urn:nabu:etrulab:cie_3")
    assert_equal "tular śpural ainpuratum visl", document.first.text
    assert_equal "[…]eχtatr[…]", document.to_a.last.text
  end

  def test_the_apparatus_alternative_stays_out_of_the_text
    assert_equal "[…] [ceicna] av · selcia · ril · LX", parse("urn:nabu:etrulab:cie_27").first.text
  end

  def test_latin_and_forged_records
    assert_equal "lat", parse("urn:nabu:etrulab:cie_116").language
    forged = parse("urn:nabu:etrulab:cie_169")
    assert_equal "forged", forged.metadata["authenticity"]
    assert_equal({ "ancient" => "Volterra (Volaterrae)", "cert" => "low" }, forged.metadata["place"])
  end

  def test_header_metadata_and_the_named_counterpart
    meta = parse("urn:nabu:etrulab:cie_88").metadata
    assert_equal "88", meta["cie"]
    assert_equal "Ossuary", meta.dig("facets", "object_type", "value")
    assert_equal "Alabaster (alabastrite stone)", meta.dig("facets", "material", "value")
    assert_equal "Guarnacci Museum, Volterra (no. 22)", meta["repository"]
    assert_equal "urn:nabu:open-etruscan:cie-88", meta["open_etruscan"]
    assert_equal ["urn:nabu:open-etruscan:cie-88"], meta["related"]
    meta = parse("urn:nabu:etrulab:cie_3").metadata
    assert_equal "3", meta["cie"]
    refute meta.key?("open_etruscan"), "CIE 3 is not an open-etruscan row"
    refute meta.key?("related")
  end

  def test_the_counterpart_list_names_open_etruscans_own_urns
    Nabu::Adapters::EtrulabEpidocParser::OPEN_ETRUSCAN_CIE.each do |cie|
      assert_match(/\Aurn:nabu:open-etruscan:cie-[0-9a-z]+\z/, Nabu::Adapters::OpenEtruscan.urn_for("CIE #{cie}"))
    end
    assert_equal 313, Nabu::Adapters::EtrulabEpidocParser::OPEN_ETRUSCAN_CIE.size
  end

  def test_fetch_verifies_the_release_pin
    Dir.mktmpdir do |dir|
      staged = File.join(dir, "epidoc_xml")
      FileUtils.mkdir_p(staged)
      FileUtils.cp(Dir.glob(File.join(FIXTURES, "*.xml")), staged)
      zip = File.join(dir, "release.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "epidoc_xml", chdir: dir)
      body = File.binread(zip)
      stub_request(:get, Nabu::Adapters::Etrulab::ZIP_URL)
        .to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
      workdir = File.join(dir, "etrulab")
      FileUtils.mkdir_p(workdir)

      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Etrulab.new.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)

      sha = Digest::SHA256.hexdigest(body)
      report = Nabu::Adapters::Etrulab.new(pin: sha).fetch(workdir)
      assert_equal sha, report.sha
      assert File.file?(File.join(workdir, "CIE_88.xml")), "the epidoc_xml/ root is stripped"
      assert_equal URNS, Nabu::Adapters::Etrulab.new.discover(workdir).map(&:id)
    end
  end

  def test_loading_twice_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "etrulab", name: "EtruLab", adapter_class: "Nabu::Adapters::Etrulab",
                                        license_class: "attribution")
    loader = Nabu::Store::Loader.new(db: catalog, source: source)
    loader.load_from(Nabu::Adapters::Etrulab.new, workdir: FIXTURES, full: true)
    counts = [catalog[:documents].count, catalog[:passages].count]
    second = loader.load_from(Nabu::Adapters::Etrulab.new, workdir: FIXTURES, full: true)
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal 0, second.added
    assert_equal [6, 10], counts
  end
end
