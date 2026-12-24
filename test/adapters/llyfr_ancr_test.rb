# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::LlyfrAncr: the Book of the Anchorite of Llanddewi Brefi
# (Oxford, Jesus College MS 119, 1346), part-of-speech tagged by hand at
# Marburg (Parina, Sackmann, Meelen; doi:10.17192/fdr/2.2, CC BY 4.0). The
# fixture set is three whole texts (Luc1 LF; Rhinweddau mixed CRLF/LF;
# Trindod CRLF with the U+0004 bytes) and the deposit's readme, the rejected
# grain.
class LlyfrAncrTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("llyfr-ancr")

  LUC1 = "urn:nabu:llyfr-ancr:luc1"
  RHINWEDDAU = "urn:nabu:llyfr-ancr:rhinweddau"
  TRINDOD = "urn:nabu:llyfr-ancr:trindod"

  def adapter(**) = Nabu::Adapters::LlyfrAncr.new(**)
  def conformance_adapter = Nabu::Adapters::LlyfrAncr.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "llyfr-ancr"

  def test_manifest_carries_the_licence_and_the_citation
    manifest = adapter.manifest
    assert_equal "llyfr-ancr", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY 4\.0/, manifest.license)
    assert_match(%r{10\.17192/fdr/2\.2}, manifest.license)
    assert_match(/Rhyddiaith Gymraeg 1300-1425/, manifest.license, "the transcription's own credit")
    assert_equal "slash-pos", manifest.parser_family
  end

  def test_discover_yields_one_ref_per_text_file_sorted
    assert_equal [LUC1, RHINWEDDAU, TRINDOD], adapter.discover(FIXTURES).map(&:id)
  end

  def test_the_readme_is_a_counted_skip
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule, "readme_marburg.pdf documents the deposit, it is not a text"
  end

  def test_luc1_is_rhybudd_gabriel_with_its_folios_and_date
    document = adapter.parse(ref_for(LUC1))
    assert_equal "wlm", document.language
    assert_equal "Rhybudd Gabriel", document.title
    assert_equal 32, document.passages.size
    assert_equal "Rybud gabriel angel at veir yw hwnn pann disgynnawd iessu grist yn y bru hi .",
                 document.passages.first.text
    meta = document.metadata
    assert_equal "134r–134v", meta.fetch("folios")
    assert_equal "Luc1", meta.fetch("text_id")
    assert_equal({ "not_before" => 1346, "not_after" => 1346,
                   "raw" => "1346, the manuscript's colophon" }, meta.fetch("date"))
    assert_equal "Llanddewi Brefi", meta.fetch("place")
    assert_equal({ "genre" => { "value" => "Rhybudd Gabriel" } }, meta.fetch("facets"))
  end

  def test_token_counts_match_the_census
    counts = [LUC1, RHINWEDDAU, TRINDOD].map do |urn|
      document = adapter.parse(ref_for(urn))
      [document.passages.size, document.passages.sum { |p| p.annotations.fetch("tokens").size }]
    end
    assert_equal [[32, 328], [20, 284], [34, 615]], counts
  end

  def test_trindod_opens_clean_of_its_control_byte
    passage = adapter.parse(ref_for(TRINDOD)).passages.first
    assert passage.text.start_with?("DAngos py wed y dyellir"), passage.text[0, 40]
    assert_equal "\u0004DAngos//VN", passage.annotations.fetch("tokens").first.fetch("raw")
  end

  def test_rhinweddau_keeps_an_emendation
    tokens = adapter.parse(ref_for(RHINWEDDAU)).passages.flat_map { |p| p.annotations.fetch("tokens") }
    assert_includes tokens, { "form" => "van", "pos" => "ADJ", "emended" => true, "raw" => "#van//ADJ" }
  end

  def test_load_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "llyfr-ancr", name: "Llyfr Ancr",
                                        adapter_class: "Nabu::Adapters::LlyfrAncr",
                                        license_class: "attribution")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 3, first.added
    assert_equal 0, first.errored
    assert_equal 86, db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal 3, second.skipped
    assert_equal 86, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  # --- fetch: 17 pinned bitstreams, no network ------------------------------

  def test_fetch_downloads_every_pinned_bitstream
    pins = { "Luc1.txt" => [Nabu::Adapters::LlyfrAncr::FILES.fetch("Luc1.txt").first, sha("Luc1.txt")] }
    stub_request(:get, Nabu::Adapters::LlyfrAncr.file_url(pins.dig("Luc1.txt", 0)))
      .to_return(status: 200, body: File.binread(File.join(FIXTURES, "Luc1.txt")))
    Dir.mktmpdir do |dir|
      report = adapter(files: pins, pause: 0).fetch(dir)
      assert_equal sha("Luc1.txt"), report.sha
      assert_equal File.binread(File.join(FIXTURES, "Luc1.txt")), File.binread(File.join(dir, "Luc1", "Luc1.txt"))
      assert_equal [LUC1], adapter.discover(dir).map(&:id)
    end
  end

  def test_fetch_refuses_a_body_that_misses_its_pin
    pins = { "Luc1.txt" => [Nabu::Adapters::LlyfrAncr::FILES.fetch("Luc1.txt").first, "0" * 64] }
    stub_request(:get, Nabu::Adapters::LlyfrAncr.file_url(pins.dig("Luc1.txt", 0)))
      .to_return(status: 200, body: "changed")
    Dir.mktmpdir do |dir|
      assert_raises(Nabu::FetchError) { adapter(files: pins, pause: 0).fetch(dir) }
      assert_empty Dir.glob(File.join(dir, "**", "*.txt")), "the tree stays untouched"
    end
  end

  def test_every_deposit_file_is_pinned
    assert_equal 17, Nabu::Adapters::LlyfrAncr::FILES.size, "16 texts and the readme"
    assert_equal 16, Nabu::Adapters::LlyfrAncr::TEXTS.size
  end

  private

  def sha(name) = Digest::SHA256.file(File.join(FIXTURES, name)).hexdigest

  def ref_for(urn)
    adapter.discover(FIXTURES).find { |ref| ref.id == urn } || flunk("no fixture ref #{urn}")
  end
end
