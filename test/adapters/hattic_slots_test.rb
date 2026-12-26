# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The Hattic slots of the hattic-semitic comparison (data/hattic.tsv): one
# row per Leipzig–Jakarta slot, the Hattic form read from Schuster 1974 or
# Kammenhuber 1969 where a viewed source fills it. Filled slots become
# entries; empty slots are skipped by rule and counted. Trimmed-real
# fixture: the header and five rows (README).
class HatticSlotsTest < Minitest::Test
  include StoreTestDB

  ADAPTER = Nabu::Adapters::HatticSlots
  FIXTURES = Nabu::TestSupport.fixtures("hattic-slots")

  def document
    @document ||= begin
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(FIXTURES).first)
    end
  end

  def entry(id) = document.find { |e| e.entry_id == id } || flunk("#{id} missing")

  def test_manifest_quotes_the_data_licence
    manifest = ADAPTER.manifest
    assert_equal "hattic-slots", manifest.id
    assert_includes manifest.license, "Creative Commons Attribution 4.0 International (CC BY 4.0)"
    assert_includes manifest.license, "selection, arrangement, annotation and commentary"
    assert_equal "attribution", manifest.license_class
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_discover_yields_one_ref_and_nothing_before_a_fetch
    assert_equal ["hattic-slots:hattic.tsv"], ADAPTER.new.discover(FIXTURES).map(&:id)
    Dir.mktmpdir { |empty| assert_empty ADAPTER.new.discover(empty).to_a }
  end

  def test_filled_slots_become_entries_and_empty_slots_are_skipped_by_rule
    assert_equal "xht", document.language
    assert_equal %w[slot-3 slot-6 slot-11], document.map(&:entry_id)
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/2 empty slots/, skips.notes.join)
  end

  def test_a_secure_form_reads_with_its_slot_meaning_and_its_source
    tongue = entry("slot-6")
    assert_equal "aleb", tongue.headword
    assert_equal "tongue", tongue.gloss
    assert_includes tongue.body, "„Zunge“"
    assert_includes tongue.body, "secure"
    assert_includes tongue.body, "Schuster 1974, p. 96"
  end

  def test_a_doubtful_gloss_says_so
    come = entry("slot-11")
    assert_equal "a-ša-a", come.headword
    assert_includes come.body, "doubtful"
    assert_includes come.body, "exploratory"
  end

  def test_entry_ids_are_stable_and_output_nfc
    again = ADAPTER.new.then { |a| a.parse(a.discover(FIXTURES).first) }.map(&:entry_id)
    assert_equal document.map(&:entry_id), again
    document.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
    end
  end

  def test_loading_twice_is_idempotent
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "hattic-slots", name: "hattic-slots", adapter_class: ADAPTER.name,
                                        license: ADAPTER.manifest.license, license_class: "attribution")
    load = -> { Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(ADAPTER.new, workdir: FIXTURES) }
    load.call
    rows = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal rows, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 3, rows.size
  end

  def test_probe_heads_the_pinned_file
    assert_equal [ADAPTER::FILE_URL], ADAPTER.http_probe_targets.map(&:zip_url)
    assert_includes ADAPTER::FILE_URL, ADAPTER::COMMIT
  end

  def test_registry_row_is_wired
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["hattic-slots"]
    assert_equal ADAPTER, entry.adapter_class
    assert entry.wired, "wired after the verified first sync of 2026-12-26"
  end
end
