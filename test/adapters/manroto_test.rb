# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"

# Nabu::Adapters::Manroto — the Manchu Studies Group's romanized Manbun rōtō
# (滿文老檔): one CRLF text file, a nine-digit locator per line (reign,
# fascicle, page, line), "# " opening each record. Fixture: three whole
# fascicles of the real file, byte-verbatim — Taizu 1 (the file's stray
# leading "f", an overflow line, the sexagenary years), Tiancong 43 (opens
# on a record, with upstream's out-of-sequence locator 243000001) and
# Chongde 11.
class ManrotoTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("manroto")
  FILE_URL = "https://www.manchustudiesgroup.org/wp-content/uploads/2026/03/MANROTO.txt"
  TAIZU = "urn:nabu:manroto:taizu.01"
  TIANCONG = "urn:nabu:manroto:tiancong.43"
  CHONGDE = "urn:nabu:manroto:chongde.11"

  def conformance_adapter = Nabu::Adapters::Manroto.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "manroto"

  def adapter = conformance_adapter

  def test_one_document_per_fascicle_in_file_order
    assert_equal [TAIZU, TIANCONG, CHONGDE], adapter.discover(FIXTURES).map(&:id)
  end

  def test_a_fascicle_is_its_heading_block_and_its_records
    document = parse(TAIZU)
    assert_equal "mnc", document.language
    assert_equal "Manbun rōtō — Taizu (太祖), fascicle 1", document.title
    heading, first = document.passages
    assert_equal "#{TAIZU}:101000101", heading.urn, "the stray leading f stays out of the locator"
    assert_equal "TONGKI FUKA SINDAHA HERGEN I DANGSE;", heading.text
    assert_equal({ "locator" => "101000101", "heading" => true }, heading.annotations)
    assert_equal "#{TAIZU}:101000102", first.urn
    assert first.text.start_with?("COOHA BE WAKI SEME TUMEN COOHA BE UNGGIFI TOSOHO, TERE\n"), first.text[0, 80]
    assert_equal({ "lines" => 193, "records" => 5 }, document.metadata.slice("lines", "records"))
  end

  def test_an_overflow_line_rejoins_the_line_it_left
    text = parse(TAIZU).passages[1].text
    assert_includes text, "FIONGDON JARGŪCI, HŪRHAN HIYA\n", "HIYA overflowed onto a line of its own"
  end

  def test_the_ascii_mollendorff_letters_are_transcoded
    text = parse(TAIZU).passages[1].text
    assert_includes text, "HŪRHAN HIYA INI GAJIRE SUNJA TANGGŪ"
    refute_includes text, 'U"'
    assert_equal "ŠAHŪN ŽIN G\"AI", Nabu::Adapters::ManrotoParser.transcode('S"AHU"N Z"IN G"AI'),
                 "only U\" S\" Z\" are letters; another quote is upstream's slip, verbatim"
  end

  def test_a_fascicle_opening_on_a_record_has_no_heading_block
    first = parse(TIANCONG).first
    assert_equal "#{TIANCONG}:243000001", first.urn, "upstream's mistyped locator, verbatim"
    assert_nil first.annotations["heading"]
    assert_equal({ "raw" => "ORIN JAKŪN DE", "day" => 28 }, first.annotations["entry_date"])
  end

  def test_records_carry_the_date_their_opening_clause_states
    dates = parse(TAIZU).passages.filter_map { |passage| passage.annotations["entry_date"] }
    assert_includes dates, { "raw" => "SUWAYAN BONIO ANIYA", "cycle" => "SUWAYAN BONIO", "year" => 1608 }
    assert_includes dates, { "raw" => "NENEME SOHON COKO ANIYA UYUN BIYADE", "cycle" => "SOHON COKO",
                             "year" => 1609, "month" => 9 }
  end

  def test_the_fascicle_envelope_brackets_its_records
    assert_equal({ "not_before" => 1607, "not_after" => 1609,
                   "raw" => "records state 1608, 1609; the fascicle lies between 1607 and 1609 in the " \
                            "reign's chronological order" }, parse(TAIZU).metadata["date"])
    assert_equal [1636, 1636], parse(CHONGDE).metadata["date"].values_at("not_before", "not_after")
    tiancong = parse(TIANCONG).metadata["date"]
    assert_equal [1627, 1632], tiancong.values_at("not_before", "not_after"),
                 "with no earlier Tiancong fascicle held, the reign part's first year opens the bracket"
  end

  def test_the_archive_genre_rides_every_fascicle
    assert_equal({ "value" => "dangse", "raw" => "TONGKI FUKA SINDAHA HERGEN I DANGSE" },
                 parse(CHONGDE).metadata.dig("facets", "genre"))
  end

  def test_loads_idempotently
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "manroto", name: "MANROTO", adapter_class: "Nabu::Adapters::Manroto",
                                        license_class: "open")
    first = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [3, 0], [first.added, first.errored]
    passages = db[:passages].count
    second = Nabu::Store::Loader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
    assert_equal [0, 3], [second.errored, second.skipped]
    assert_equal passages, db[:passages].count
    assert_equal [1], db[:passages].distinct.select_map(:revision)
  ensure
    db&.disconnect
  end

  def test_fetch_verifies_the_pin
    body = File.binread(File.join(FIXTURES, "MANROTO.txt"))
    stub_request(:get, FILE_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      instance = Nabu::Adapters::Manroto.new(pin: Digest::SHA256.hexdigest(body))
      assert_equal Digest::SHA256.hexdigest(body), instance.fetch(workdir).sha
      assert_equal [TAIZU, TIANCONG, CHONGDE], instance.discover(workdir).map(&:id)
    end
  end

  def test_fetch_aborts_on_a_pin_miss_with_the_tree_untouched
    stub_request(:get, FILE_URL).to_return(status: 200, body: "changed")
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Manroto.new.fetch(workdir) }
      assert_match(/sha256 pin/, error.message)
      refute File.exist?(File.join(workdir, "MANROTO.txt"))
    end
  end

  def test_registry_entry_agrees_with_the_manifest
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["manroto"]
    refute_nil entry
    assert_equal "Nabu::Adapters::Manroto", entry.adapter_class_name
    assert_equal "open", entry.manifest.license_class
  end

  private

  def parse(urn)
    ref = adapter.discover(FIXTURES).find { |candidate| candidate.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end
end
