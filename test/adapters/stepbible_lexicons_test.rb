# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# STEPBible's two brief lexicons of extended Strong numbers (TBESH Hebrew,
# TBESG Greek), one dictionary each, entries keyed by the disambiguated
# Strong id the TAHOT and TAGNT tokens carry. A dictionary shelf serves
# entries, not passages, so — the lexica stance — this test mirrors the
# conformance checks for the dictionary shape: manifest and license class,
# discover round-trip, unrecognized files counted, entry-id uniqueness and
# stability, NFC output for Greek, byte-verbatim Hebrew, idempotent load;
# then the source-specific facts. No network: fetch runs against WebMock.
class StepbibleLexiconsTest < Minitest::Test
  include StoreTestDB

  WORKDIR = Nabu::TestSupport.fixtures("stepbible-lexicons")
  ADAPTER = Nabu::Adapters::StepbibleLexicons

  def adapter = ADAPTER.new

  def dictionary(slug)
    @dictionaries ||= {}
    @dictionaries[slug] ||= adapter.parse(adapter.discover(WORKDIR).find { |r| r.metadata["dictionary"] == slug })
  end

  def entry(slug, id) = dictionary(slug).entries.find { |e| e.entry_id == id } || flunk("no #{slug} entry #{id}")

  def nfc(string) = string.unicode_normalize(:nfc)

  def test_manifest_identifies_the_source
    manifest = ADAPTER.manifest
    assert_equal "stepbible-lexicons", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/\ACC BY 4\.0/, manifest.license)
    assert_equal "https://github.com/STEPBible/STEPBible-Data", manifest.upstream_url
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_parts_pin_raw_urls_at_the_tagnt_commit
    assert_equal Nabu::Adapters::StepbibleTagnt::COMMIT, ADAPTER::COMMIT
    assert_equal %w[TBESH TBESG], ADAPTER::PARTS.map(&:dir)
    assert_equal "https://raw.githubusercontent.com/STEPBible/STEPBible-Data/" \
                 "5de0a47f35f0fc13dfe1430d104e5db8a4285f9c/Lexicons/" \
                 "TBESH%20-%20Translators%20Brief%20lexicon%20of%20Extended%20Strongs%20for%20Hebrew%20-%20" \
                 "STEPBible.org%20CC%20BY.txt",
                 ADAPTER::PARTS.first.url
  end

  def test_discover_yields_one_ref_per_lexicon_and_nothing_before_a_fetch
    refs = adapter.discover(WORKDIR).to_a
    assert_equal %w[tbesg:TBESG tbesh:TBESH], refs.map(&:id)
    assert(refs.all? { |r| r.source_id == "stepbible-lexicons" })
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_a_stray_text_file_is_unrecognized
    assert adapter.discovery_skips(WORKDIR).clean?
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "notes.txt"), "x")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
    end
  end

  def test_entries_are_keyed_by_the_disambiguated_strong_id
    assert_equal %w[H0001G H0001H H0001I H0002 H0003 H0004 H0005 H0006 H0007 H0008
                    H0430G H0430H H0430I H0776G H0776H H9048 H9049], dictionary("tbesh").map(&:entry_id)
    assert_equal "hbo", dictionary("tbesh").language
    assert_equal "grc", dictionary("tbesg").language
    assert_equal 16, dictionary("tbesg").size
  end

  # The join: a TAHOT token's "strong" is a TBESH entry id.
  def test_tahot_root_ids_resolve_on_tbesh
    tahot = Nabu::Adapters::StepbibleTahot.new
    fixtures = Nabu::TestSupport.fixtures("stepbible-tahot")
    gen = tahot.parse(tahot.discover(fixtures).find { |r| r.id.end_with?(":gen") })
    strongs = gen.flat_map { |p| p.annotations["tokens"].map { |t| t["strong"] } }
    assert_includes strongs, "H0430G"
    assert_includes strongs, "H0776G"
    ids = dictionary("tbesh").map(&:entry_id)
    assert_includes ids, "H0430G"
    assert_includes ids, "H0776G"
  end

  def test_a_hebrew_entry_reads_with_gloss_relation_and_verbatim_headword
    elohim = entry("tbesh", "H0430G")
    assert_equal nfc("אֱלֹהִים"), nfc(elohim.headword)
    assert_equal "אלהים", elohim.headword_folded
    assert_equal "God", elohim.gloss
    assert_equal "H0430", elohim.key_raw
    assert_match(/\AH0430G = a Name of H3068G/, elohim.body)
    unified = elohim.crossrefs.first
    assert_equal ["a Name of", "H3068G", "H3068G", nil],
                 [unified.kind, unified.target, unified.target_id, unified.to_dictionary]
    path = File.join(WORKDIR, "TBESH", ADAPTER::PARTS.first.filename)
    raw = File.binread(path).force_encoding(Encoding::UTF_8).lines.find { |l| l.start_with?("H0776\tH0776G") }
    assert_equal raw.split("\t")[3], entry("tbesh", "H0776G").headword, "Hebrew headwords are byte-verbatim"
  end

  # TBESH's Meaning column is the Online Bible abridged BDB, which its own
  # header says needs Online Bible's permission: never in the body.
  def test_the_tbesh_meaning_column_is_left_out
    father = entry("tbesh", "H0001G")
    refute_includes father.body, "father of an individual"
    assert_equal "father", father.gloss
  end

  def test_aramaic_entries_carry_their_language
    assert_equal "arc", entry("tbesh", "H0002").language
    assert_equal({ "language" => "arc" }, entry("tbesh", "H0002").annotations)
    assert_equal "hbo", entry("tbesh", "H0001G").language
    assert_equal "hbo", entry("tbesh", "H9049").language, "a suffix tag without a language prefix stays on the shelf"
  end

  def test_a_greek_entry_carries_the_abbott_smith_meaning_as_plain_text
    agape = entry("tbesg", "G0026")
    assert_equal "ἀγάπη", agape.headword
    assert_equal "αγαπη", agape.headword_folded
    assert_equal "love", agape.gloss
    refute_match(/<[a-z]/i, agape.body)
    assert_includes agape.body, "ἀγάπη, -ης, ἡ"
    dictionary("tbesg").each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
    end
  end

  # "the Greek of H0175" points into the Hebrew lexicon.
  def test_a_greek_name_points_into_tbesh
    aaron = entry("tbesg", "G0002").crossrefs.first
    assert_equal ["the Greek of", "H0175", "tbesh"], [aaron.kind, aaron.target_id, aaron.to_dictionary]
  end

  def test_ids_are_stable_across_parses
    first = adapter.parse(adapter.discover(WORKDIR).first).map(&:entry_id)
    second = adapter.parse(adapter.discover(WORKDIR).first).map(&:entry_id)
    assert_equal first, second
    assert_equal first.uniq, first
  end

  def test_a_repeated_entry_id_is_a_parse_error
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "TBESH"))
      row = "H0003\tH0003 =\tH0003\tאֵב\tev\tH:N-M\tgreenery\tx\n"
      File.write(File.join(dir, "TBESH", ADAPTER::PARTS.first.filename), row + row)
      assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "stepbible-lexicons", name: "stepbible-lexicons",
                                        adapter_class: ADAPTER.name, license: "CC BY 4.0",
                                        license_class: "attribution")
    load = -> { Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: WORKDIR) }
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 33, urns.size
    assert_includes urns.map(&:first), "urn:nabu:dict:tbesh:H0430G"
    assert_includes urns.map(&:first), "urn:nabu:dict:tbesg:G0026"
  end

  def test_fetch_lands_both_files_and_verifies_the_pins
    bodies = ADAPTER::PARTS.to_h do |part|
      body = File.binread(File.join(WORKDIR, part.dir, part.filename))
      stub_request(:get, part.url).to_return(status: 200, body: body)
      [part.filename, body]
    end
    pins = bodies.transform_values { |b| Nabu::Adapters::StepbibleTahot.blob_id(b) }
    Dir.mktmpdir do |dir|
      ADAPTER.new(pins: pins).fetch(dir)
      assert_equal %w[tbesg:TBESG tbesh:TBESH], ADAPTER.new.discover(dir).map(&:id)
    end
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new(pins: pins.transform_values { "0" * 40 }).fetch(dir) }
      assert_match(/drifted/, error.message)
      assert_empty Dir.children(dir)
    end
  end

  def test_the_remote_probe_heads_each_pinned_raw_url
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    targets = ADAPTER.http_probe_targets
    assert_equal ADAPTER::PARTS.map(&:url), targets.map(&:zip_url)
    assert_equal %w[TBESH TBESG], targets.map(&:state_subdir)
  end

  def test_registry_row_exists_wired_with_manual_sync_policy
    row = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["stepbible-lexicons"]
    refute_nil row
    assert_equal ADAPTER, row.adapter_class
    assert_equal "manual", row.sync_policy
    assert row.wired, "wired after the verified first sync of 2026-12-20"
  end
end
