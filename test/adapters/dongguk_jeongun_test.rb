# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"

# DonggukJeongun adapter tests: the Dongguk jeongun of 1448 (kabbala/rimedict)
# as a dictionary of prescribed Sino-Korean readings, one entry per
# character slot of each homophone group. Dictionary sources skip the
# passage conformance suite (the larth-etp / menggu-ziyun precedent); the
# fixture rows are byte-verbatim upstream (test/fixtures/dongguk-jeongun/).
class DonggukJeongunTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("dongguk-jeongun")
  ADAPTER = Nabu::Adapters::DonggukJeongun
  CSV_NAME = "東國正韻-1448.csv"

  def adapter = ADAPTER.new

  def parsed
    @parsed ||= begin
      refs = adapter.discover(FIXTURES).to_a
      assert_equal ["dongguk-jeongun:#{CSV_NAME}"], refs.map(&:id)
      adapter.parse(refs.first)
    end
  end

  def entry(id) = parsed.entries.find { |candidate| candidate.entry_id == id } || flunk("no entry #{id}")

  def headed(char) = parsed.entries.select { |candidate| candidate.headword == char }

  # --- manifest / capabilities ------------------------------------------------

  def test_manifest_credits_the_repository_and_the_wikisource_layer
    manifest = ADAPTER.manifest
    assert_equal "dongguk-jeongun", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/no licence/i, manifest.license, "upstream's silence is stated, not papered over")
    assert_match(%r{based on http://ko\.wikisource\.org}, manifest.license, "the README's own words")
    assert_match(/CC BY-SA 4\.0|Attribution-Share Alike 4\.0/, manifest.license)
    assert_equal :dictionary, ADAPTER.content_kind
  end

  # --- parse ------------------------------------------------------------------

  def test_one_entry_per_character_slot
    assert_equal "dongguk-jeongun", parsed.slug
    assert_equal "okm", parsed.language
    assert_equal 52, parsed.count, "53 slots in the 12 fixture groups, less the one hangul stray"
  end

  def test_a_slot_carries_its_reading_tone_rhyme_and_initial
    dong = headed("東").first || flunk("東")
    assert_equal "4-1-5.1", dong.entry_id
    assert_equal "도ᇰ", dong.gloss
    assert_equal({ "reading" => "도ᇰ", "reading_plain" => "도ᇰ", "tone" => "平聲", "tone_class" => "level",
                   "rhyme" => "公", "rhyme_group" => 4, "initial" => "斗", "group" => "4-1-5", "position" => 1,
                   "homophones" => "東蝀涷凍冬", "volume" => 1, "page" => 58, "year" => "1448" },
                 dong.annotations)
    assert_match(/^東 도ᇰ — 平聲 \(level tone\)$/, dong.body)
    assert_match(/^rhyme 公 \(rhyme group 4\), initial 斗$/, dong.body)
    assert_match(/^homophones: 東蝀涷凍冬$/, dong.body)
    assert_equal(%w[東 蝀 涷 凍 冬], (1..5).map { |n| entry("4-1-5.#{n}").headword })
  end

  def test_one_character_in_two_groups_is_two_entries
    readings = headed("絚").map { |found| [found.entry_id, found.gloss, found.annotations["tone"]] }
    assert_equal [["1-1-1.4", "그ᇰ", "平聲"], ["1-3-1.3", "그ᇰ〮", "去聲"]], readings
  end

  def test_tone_dots_and_old_jamo_survive_byte_for_byte
    ng = entry("1-3-4.1")
    assert_equal "凝", ng.headword
    assert_equal [0x114C, 0x1173, 0x11F0, 0x302E], ng.gloss.codepoints, "yesieung initial, ㆁ final, one dot"
    assert_equal [0x1159, 0x1173, 0x11F0], entry("1-1-17.1").gloss.codepoints, "yeorinhieut initial"
  end

  def test_the_one_decomposed_reading_composes_like_the_other_rows
    raw = "노ᇰ〯".dup.force_encoding("UTF-8")
    assert_equal [0x1102, 0x1169, 0x11F0, 0x302F], raw.codepoints, "upstream's bytes for 노ᇰ〯 (row 170)"
    nong = entry("4-2-8.1")
    assert_equal [0xB178, 0x11F0, 0x302F], nong.gloss.codepoints,
                 "NFC composes ᄂ+ᅩ into 노 and keeps the old final ᇰ and the two-dot rising tone mark — " \
                 "the shape every other row already has"
    assert_equal "〯", nong.gloss[-1]
  end

  def test_a_character_outside_unicode_is_kept_as_upstream_describes_it
    assert_equal "[多農]", entry("4-2-8.1").headword
    assert entry("4-2-8.1").annotations["unencoded"]
    assert_match(/not in Unicode/, entry("4-2-8.1").body)
    assert_equal "[亻瞢]", entry("1-1-12.6").headword, "the stray space inside the bracket goes"
    assert_equal "[ 亻瞢]", entry("1-1-12.6").key_raw
    assert_equal(%w[[棘棘] 束 襋 [礻亟]], (8..11).map { |n| entry("1-4-1.#{n}").headword })
  end

  def test_a_hangul_stray_in_the_character_cell_is_noted_never_minted
    assert_equal ["難"], parsed.entries.select { |found| found.entry_id.start_with?("10-1-7.") }.map(&:headword)
    assert_equal "난〯", entry("10-1-7.1").annotations["cell_note"]
    assert_match(/also carries 난〯/, entry("10-1-7.1").body)
  end

  def test_a_repeated_group_key_is_told_apart_in_file_order
    assert_equal %w[黜 朮], [entry("11-4-16.1").headword, entry("11-4-16b.1").headword]
    assert_equal "뜌ᇙ〮", entry("11-4-16b.1").gloss
  end

  def test_han_headwords_fold_to_themselves
    assert_equal "東", headed("東").first.headword_folded
    assert_equal Nabu::Normalize.search_form("𢫮", language: "okm"), entry("1-1-1.2").headword_folded
  end

  def test_entry_ids_are_unique_and_stable
    ids = parsed.entries.map(&:entry_id)
    assert_equal ids.uniq, ids
    assert_equal ids, adapter.parse(adapter.discover(FIXTURES).first).entries.map(&:entry_id)
  end

  def test_the_shelf_loads_idempotently
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "dongguk-jeongun", name: "Dongguk jeongun",
                                        adapter_class: ADAPTER.name, license_class: "attribution")
    2.times do
      result = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: FIXTURES)
      assert_equal 0, result.errored
      assert_equal 52, db[:dictionary_entries].count
    end
    assert_includes db[:dictionary_entries].select_map(:urn), "urn:nabu:dict:dongguk-jeongun:4-1-5.1"
  ensure
    db&.disconnect
  end

  def test_a_header_drift_is_a_parse_error
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, CSV_NAME), "volume,page,letter\n1,2,東\n")
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  # --- fetch ------------------------------------------------------------------

  def test_fetch_lands_the_csv_and_verifies_the_pin
    body = File.binread(File.join(FIXTURES, CSV_NAME))
    stub_request(:get, ADAPTER::CSV_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(csv_sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal body, File.binread(File.join(dir, CSV_NAME))
      refute_nil report.sha
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    body = File.binread(File.join(FIXTURES, CSV_NAME))
    stub_request(:get, ADAPTER::CSV_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(csv_sha256: "0" * 64).fetch(dir) }
      assert_match(/re-pin/, error.message)
      refute File.exist?(File.join(dir, CSV_NAME))
    end
  end
end
