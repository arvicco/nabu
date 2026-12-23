# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"

# OkinawaGoJiten adapter tests: NINJAL's data edition of the Okinawa-go
# Jiten (1963; 9th printing, revised 2001) — three xlsx, of which the
# main text (okinawa_01) is the dictionary shelf (ryu) and the reverse
# index (okinawa_02) and the place-name appendix (okinawa_03) are
# skipped by rule. Dictionary sources skip the passage conformance suite
# (the baxter-sagart precedent); fixture cells are upstream's verbatim
# (test/fixtures/okinawa-go-jiten/README.md).
class OkinawaGoJitenTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("okinawa-go-jiten")
  KLASS = Nabu::Adapters::OkinawaGoJiten

  def adapter = KLASS.new

  def parsed
    @parsed ||= begin
      refs = adapter.discover(FIXTURES).to_a
      assert_equal ["okinawa-go-jiten:okinawa_01.xlsx"], refs.map(&:id)
      adapter.parse(refs.first)
    end
  end

  def entry(id) = parsed.entries.find { |e| e.entry_id == id } || flunk("#{id} missing")

  # --- manifest ---------------------------------------------------------------

  def test_manifest_quotes_the_licence_and_credits_ninjal
    manifest = KLASS.manifest
    assert_equal "okinawa-go-jiten", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/クリエイティブ・コモンズ 表示 4\.0 国際 ライセンス/, manifest.license)
    assert_match(/National Institute for Japanese Language and Linguistics/, manifest.license)
    assert_equal :dictionary, KLASS.content_kind
  end

  # --- discover / skips ---------------------------------------------------------

  def test_the_index_and_the_place_appendix_are_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.start_with?("okinawa_02/okinawa_02.xlsx: skipped by rule") })
    assert(skips.notes.any? { |n| n.start_with?("okinawa_03/okinawa_03.xlsx: skipped by rule") })
  end

  # --- parse ------------------------------------------------------------------

  def test_one_shelf_in_okinawan_with_every_data_row
    assert_equal "okinawa-go-jiten", parsed.slug
    assert_equal "ryu", parsed.language
    assert_equal 15, parsed.count, "15 data rows in the fixture, header dropped"
  end

  def test_homographs_keep_file_order_with_positional_ids
    first = entry("?aa")
    assert_equal "?aa", first.headword, "upstream's ? for the glottal stop stays verbatim"
    assert_equal "ああ", first.gloss
    assert_equal "泡", entry("?aa:2").gloss
    assert_equal "安和", entry("?aa:3").gloss
    assert_match(/^accent: ⓪$/, entry("?aa:2").body)
    assert_match(/^pos: 名$/, entry("?aa:2").body)
    assert_match(/^page: 99$/, first.body)
  end

  def test_numbered_senses_each_take_a_line_and_the_gloss_is_the_first
    agi = entry("?agi=juN")
    assert_equal "上げる", agi.gloss
    assert_match(/^1\.上げる。/, agi.body)
    assert_match(/^5\.もどす。吐く。/, agi.body)
    assert_match(/^pos: 他=raN,=ti$/, agi.body)
    assert_equal({ "pos" => "他=raN,=ti" }, agi.annotations)
  end

  def test_register_and_supplement_columns_ride_body_and_annotations
    abaraja = entry("?abaraja")
    assert_match(/^register: 文$/, abaraja.body)
    assert_equal({ "pos" => "名", "register" => "文" }, abaraja.annotations)
    assert_match(/^supplement: \?aneを強めて言った語$/, entry("?ane?ane").body)
  end

  def test_furigana_runs_never_leak_into_cell_text
    keesi = entry("keesi")
    assert_match(/^2\.し返し。返報。～\?ucuN\.し返しをする。復讐する。$/, keesi.body)
    refute_match(/フクシュウ/, keesi.body)
    note = entry("?aata、najuN")
    assert_match(/^data note: 1つの見出し語の中に、.*句切って入力。$/, note.body)
    refute_match(/ミダゴ/, note.body)
  end

  def test_an_entry_without_an_accent_type_omits_the_line
    buta = entry("buta-,-buta")
    refute_match(/^accent:/, buta.body)
    assert_match(/^pos: 接頭･接尾$/, buta.body)
  end

  def test_case_is_kept_in_the_headword_and_folded_for_lookup
    zuu = entry("ZuuSii")
    assert_equal "ZuuSii", zuu.headword
    assert_equal Nabu::Normalize.search_form("ZuuSii", language: "ryu"), zuu.headword_folded
  end

  def test_a_drifted_header_is_refused
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "okinawa_01"))
      FileUtils.cp(File.join(FIXTURES, "okinawa_02", "okinawa_02.xlsx"),
                   File.join(dir, "okinawa_01", "okinawa_01.xlsx"))
      ref = adapter.discover(dir).first
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/header/, error.message)
    end
  end

  # --- fetch ------------------------------------------------------------------

  def bodies
    KLASS::FILES.to_h do |name|
      [name, File.binread(File.join(FIXTURES, name, "#{name}.xlsx"))]
    end
  end

  def stub_all(bodies)
    bodies.each do |name, body|
      stub_request(:get, KLASS.file_url(name)).to_return(status: 200, body: body)
    end
  end

  def test_fetch_lands_the_three_workbooks_and_verifies_their_pins
    stub_all(bodies)
    pins = bodies.transform_values { |body| Digest::SHA256.hexdigest(body) }
    Dir.mktmpdir do |dir|
      report = KLASS.new(pins: pins).fetch(dir)
      bodies.each do |name, body|
        assert_equal body, File.binread(File.join(dir, name, "#{name}.xlsx"))
      end
      refute_nil report.sha
    end
  end

  def test_fetch_aborts_on_drift_with_the_tree_untouched
    stub_all(bodies)
    pins = bodies.transform_values { |body| Digest::SHA256.hexdigest(body) }
    pins["okinawa_02"] = "0" * 64
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { KLASS.new(pins: pins).fetch(dir) }
      assert_match(/re-pin/, error.message)
      assert_empty Dir.glob(File.join(dir, "**", "*.xlsx"))
    end
  end

  def test_the_frozen_pins_are_the_2017_files
    assert_equal "38fe3e32486d4698db18f7caa6ef605d474af4eaadfdbf51beb67c0c46387c12",
                 KLASS::PINS.fetch("okinawa_01")
  end

  # --- registry ---------------------------------------------------------------

  def test_registry_row_is_unwired_with_manual_sync_policy
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["okinawa-go-jiten"]
    refute_nil entry
    assert_equal KLASS, entry.adapter_class
    refute entry.wired, "wired only after the first sync is verified"
    assert_equal "manual", entry.sync_policy
  end
end
