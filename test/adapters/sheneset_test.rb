# frozen_string_literal: true

require "test_helper"

# Sheneset adapter tests: one document per tractate from the deposit's
# nhc_fulltext_split/tei/ files, the codex + tractate identity checked
# against the file's own witness siglum, one passage per source segment
# (title/text/subscript/colophon parts), the <w> tokens joined as the
# source file spaced them, lacunae as the house gap marker with their
# unit, the restored ⲍ/ⲯ letters read through and counted, the header's
# dialect / manufacture date / Nag Hammadi place, the declared overlap
# with the held Gospel of Thomas, every rejected grain skipped by rule,
# the pinned bsdtar ZipFetch (WebMock), and idempotent loading. Fixtures:
# test/fixtures/sheneset/README.md.
class ShenesetTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("sheneset")

  URNS = %w[
    urn:nabu:sheneset:nhc.ii.2 urn:nabu:sheneset:nhc.vi.7 urn:nabu:sheneset:nhc.xi.2a
  ].freeze

  def conformance_adapter = Nabu::Adapters::Sheneset.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "sheneset"

  def parse(urn)
    adapter = Nabu::Adapters::Sheneset.new
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  def test_manifest_is_the_zenodo_cc_by_record
    manifest = Nabu::Adapters::Sheneset.manifest
    assert_equal "sheneset", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/cc-by-4\.0/, manifest.license)
    assert_match(/public domain/, manifest.license)
    assert_equal "https://zenodo.org/records/24454947", manifest.upstream_url
    assert_equal :http_zip, Nabu::Adapters::Sheneset.remote_probe_strategy
    assert_equal [Nabu::ZipFetch::STATE_FILE], Nabu::Adapters::Sheneset.materialized_paths
  end

  def test_discover_takes_one_document_per_tractate_file
    refs = Nabu::Adapters::Sheneset.new.discover(FIXTURES).to_a
    assert_equal URNS, refs.map(&:id)
    assert(refs.all? { |ref| ref.path.include?("/nhc_fulltext_split/tei/") })
  end

  def test_every_rejected_grain_is_skipped_by_rule
    skips = Nabu::Adapters::Sheneset.new.discovery_skips(FIXTURES)
    # curated eugnostos encoding, the Greek Republic, lexicon + parallels +
    # catalog.xml + catalog.tsv, and the tsv / txt / nhc_all.tsv
    # serializations of the tractates
    assert_equal 9, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    notes = skips.notes.join("\n")
    assert_match(/1 curated second encoding/, notes)
    assert_match(/1 Greek parallel text/, notes)
    assert_match(/4 apparatus file/, notes)
    assert_match(/3 alternate serialization/, notes)
  end

  def test_an_unrecognized_tei_file_name_is_named
    Dir.mktmpdir do |dir|
      tei = File.join(dir, "source", "nhc_fulltext_split", "tei")
      FileUtils.mkdir_p(tei)
      File.write(File.join(tei, "notes.xml"), "<TEI/>")
      skips = Nabu::Adapters::Sheneset.new.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_match(/notes\.xml/, skips.notes.join)
      assert_empty Nabu::Adapters::Sheneset.new.discover(dir).to_a
    end
  end

  def test_prayer_of_thanksgiving_segments_as_the_source_spaced_them
    document = parse("urn:nabu:sheneset:nhc.vi.7")
    assert_equal "cop", document.language
    assert_equal "The Prayer of Thanksgiving (NHC VI,7)", document.title
    assert_equal 27, document.size
    first = document.first
    assert_equal "urn:nabu:sheneset:nhc.vi.7:1", first.urn
    assert_equal "ⲡⲁⲓ ⲡⲉ ⲡ ϣⲗⲏⲗ ⲛⲧⲁⲩ ϫⲟⲟϥ", first.text
    assert_equal({ "part" => "text", "segment" => "VI-7508284" }, first.annotations)
    second = document.to_a[1]
    assert_equal "ⲧⲛϣⲡ ϩⲙⲟⲧ ⲛⲧⲟⲟⲧ ⲕ ⲯⲩⲭⲏ ⲛⲓⲙ", second.text
    assert_equal 1, second.annotations["restored_words"], "the word-level ⲍ/ⲯ restoration mark is counted"
    colophon = document.to_a[25]
    assert_equal "urn:nabu:sheneset:nhc.vi.7:26", colophon.urn
    assert_equal "colophon", colophon.annotations["part"]
  end

  def test_header_metadata_dialect_date_place_and_work
    meta = parse("urn:nabu:sheneset:nhc.vi.7").metadata
    assert_equal "VI,7", meta["nhc"]
    assert_equal "VI", meta["codex"]
    assert_equal "prayer-of-thanksgiving", meta["work"]
    assert_equal({ "en" => "The Prayer of Thanksgiving", "ja" => "感謝の祈り",
                   "fr" => "Prière d'action de grâces" }, meta["titles"])
    assert_equal({ "value" => "Sahidic", "raw" => "Coptic (Sahidic)" }, meta.dig("facets", "dialect"))
    assert_equal({ "not_before" => 300, "not_after" => 400, "raw" => "4th c. CE",
                   "basis" => "manufacture of the codices (the header's origDate)" }, meta["date"])
    assert_equal({ "ancient" => "Nag Hammadi", "orig_place" => "Egypt" }, meta["place"])
    assert_equal "Cairo, Coptic Museum, NHC VI", meta["repository"]
    assert_equal "pp. 63,33–65,7 (+ scribal note 65,8–14)", meta["pages"]
    assert_equal "unannotated", meta["annotation"]
    refute meta.key?("related"), "only the declared overlap mints an edge"
  end

  def test_lycopolitan_fragment_with_a_lacuna_and_bound_groups
    document = parse("urn:nabu:sheneset:nhc.xi.2a")
    assert_equal "On the Anointing (NHC XI,2a)", document.title
    meta = document.metadata
    assert_equal({ "value" => "Lycopolitan / Subachmimic", "raw" => "Coptic (Lycopolitan / Subachmimic)" },
                 meta.dig("facets", "dialect"))
    assert_equal "on-the-anointing", meta["work"]
    assert_equal "automatic draft", meta["annotation"]
    passage = document.first
    assert passage.text.start_with?("[…] ⲣⲉ ϩ ⲕⲁⲧⲁ ⲡ ⲧⲩⲡⲟⲥ"), "the gap marker sits where the lacuna sat"
    assert_equal [{ "reason" => "lacuna", "unit" => "line", "extent" => "unknown" }], passage.annotations["gaps"]
  end

  def test_supplied_letters_read_through_and_the_overlap_is_declared
    document = parse("urn:nabu:sheneset:nhc.ii.2")
    assert_equal "The Gospel of Thomas (NHC II,2)", document.title
    saying = document.first
    assert_equal "urn:nabu:sheneset:nhc.ii.2:16", saying.urn
    assert_includes saying.text, "ⲛ ⲧⲯⲩⲭⲏ ⲟⲩⲟⲉⲓ ⲛ ⲧⲯⲩⲭⲏ"
    assert_equal 2, saying.annotations["restored_words"]
    subscript = document.to_a.last
    assert_equal "ⲡ ⲉⲩⲁⲅⲅⲉⲗⲓⲟⲛ ⲡ ⲕⲁⲧⲁ ⲑⲱⲙⲁⲥ", subscript.text
    assert_equal "subscript", subscript.annotations["part"]
    meta = document.metadata
    assert_equal ["urn:nabu:coptic-scriptorium:nh.thomas.NHAM02:0-114"], meta["related"]
    assert_equal "coptic-scriptorium", meta.dig("overlap", "source")
  end

  def test_a_witness_siglum_that_contradicts_the_file_name_quarantines
    Dir.mktmpdir do |dir|
      tei = File.join(dir, "source", "nhc_fulltext_split", "tei")
      FileUtils.mkdir_p(tei)
      body = File.read(File.join(FIXTURES, "source/nhc_fulltext_split/tei/06-7_prayer-of-thanksgiving.xml"))
      File.write(File.join(tei, "06-8_asclepius.xml"), body)
      adapter = Nabu::Adapters::Sheneset.new
      ref = adapter.discover(dir).first
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/NHC VI,7.*VI,8|VI,8.*NHC VI,7/, error.message)
    end
  end

  def test_fetch_verifies_the_release_pin
    Dir.mktmpdir do |dir|
      zip = File.join(dir, "other.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "source", chdir: FIXTURES)
      workdir = File.join(dir, "sheneset")
      FileUtils.mkdir_p(workdir)
      stub_request(:get, Nabu::Adapters::Sheneset::ZIP_URL).to_return(status: 200, body: File.binread(zip))
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Sheneset.new.fetch(workdir) }
      assert_match(/misses the release sha256 pin/, error.message)
      assert_empty Dir.children(workdir), "a pin miss touches nothing"
    end
  end

  def test_fetch_unpacks_a_pinned_zip_through_bsdtar
    Dir.mktmpdir do |dir|
      zip = File.join(dir, "deposit.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "source", "data", chdir: FIXTURES)
      sha = Digest::SHA256.file(zip).hexdigest
      workdir = File.join(dir, "sheneset")
      FileUtils.mkdir_p(workdir)
      stub_request(:get, Nabu::Adapters::Sheneset::ZIP_URL).to_return(status: 200, body: File.binread(zip))
      report = Nabu::Adapters::Sheneset.new(pin: sha).fetch(workdir)
      assert_equal sha, report.sha
      assert_equal URNS, Nabu::Adapters::Sheneset.new.discover(workdir).map(&:id)
    end
  end

  def test_double_load_is_idempotent
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "sheneset", name: "Sheneset", adapter_class: "Nabu::Adapters::Sheneset",
                                        license_class: "attribution")
    load = lambda {
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: FIXTURES, full: true)
    }
    load.call
    counts = [catalog[:documents].count, catalog[:passages].count]
    revisions = catalog[:documents].select_hash(:urn, :revision)
    assert_equal [3, 2 + 27 + 1], counts
    load.call
    assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
    assert_equal revisions, catalog[:documents].select_hash(:urn, :revision)
  end
end
