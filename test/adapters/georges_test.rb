# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Georges (1913) — the dictionary-shelf mirror of AdapterConformance (the
# DefinitionsShelfChecks stance): manifest and licence class, discover
# (parts in order, nothing before a fetch), the rejected viewer page
# skipped by rule, discover→parse round-trip, id uniqueness/stability,
# NFC, and the DictionaryLoader idempotency contract. Trimmed-real
# fixture: 5 elements of part 1 and 2 of part 4 inside their real
# envelopes, plus the viewer page whole.
class GeorgesTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("georges")
  ADAPTER = Nabu::Adapters::Georges

  def documents
    @documents ||= begin
      adapter = ADAPTER.new
      adapter.discover(FIXTURES).map { |ref| adapter.parse(ref) }
    end
  end

  def entries = documents.flat_map(&:entries)

  def entry(id) = entries.find { |e| e.entry_id == id }

  def test_manifest_identifies_the_shelf_as_public_domain
    manifest = ADAPTER.manifest
    assert_equal "georges", manifest.id
    assert_equal "open", manifest.license_class
    assert_match(%r{Gemeinfrei / Public Domain}, manifest.license, "the viewer page, verbatim")
    assert_match(/Lizenz: Gemeinfrei/, manifest.license, "Zeno.org's article pages, verbatim")
    assert_equal "https://github.com/Poliorcetes/Georges-Lateinisch-Deutsch", manifest.upstream_url
    assert_equal "georges-json", manifest.parser_family
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_discover_yields_the_parts_in_order_and_nothing_before_a_fetch
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal %w[georges:georges_teil1.json georges:georges_teil4.json], refs.map(&:id)
    assert(refs.all? { |ref| ref.source_id == "georges" && ref.metadata["dictionary"] == "georges" })
    Dir.mktmpdir { |empty| assert_empty ADAPTER.new.discover(empty).to_a }
  end

  def test_the_viewer_page_skips_by_rule_with_its_note
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_match(/\Aindex\.html: skipped by rule — the static viewer page/, skips.notes.first)
    Dir.mktmpdir { |empty| assert_equal 0, ADAPTER.new.discovery_skips(empty).skipped_by_rule }
  end

  def test_parse_yields_one_dictionary_document_per_part
    assert_equal [5, 2], documents.map(&:size)
    assert(documents.all? { |doc| doc.slug == "georges" && doc.language == "lat" })
  end

  def test_virtus_is_on_the_shelf
    virtus = entry("georges_054289")
    assert_equal "virtus", virtus.headword
    assert_match(/\Avirtūs, ūtis, f\. \(vir\), ganz wie ἀρετή, eig\. die Mannheit/, virtus.body)
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = ADAPTER.new
      adapter.discover(FIXTURES).flat_map { |ref| adapter.parse(ref).map(&:entry_id) }
    end
    first = snapshot.call
    assert_equal first.uniq, first
    assert_equal first, snapshot.call
  end

  def test_entry_output_is_nfc_and_non_empty
    entries.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
      refute_empty e.body
    end
  end

  def test_a_part_whose_envelope_disagrees_with_its_name_is_a_parse_error
    Dir.mktmpdir do |dir|
      File.binwrite(File.join(dir, "georges_teil2.json"), File.binread(File.join(FIXTURES, "georges_teil1.json")))
      adapter = ADAPTER.new
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
      assert_match(/envelope says teil 1, the name 2/, error.message)
    end
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "georges", name: "georges", adapter_class: ADAPTER.name,
                                        license: ADAPTER.manifest.license, license_class: "open")
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(ADAPTER.new, workdir: FIXTURES)
    end
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 7, urns.size
    assert_includes urns.map(&:first), "urn:nabu:dict:georges:georges_054289"
  end

  def test_registry_row_exists_unwired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["georges"]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired: false until the first real sync is verified"
  end
end
