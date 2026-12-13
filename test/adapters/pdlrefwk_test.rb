# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The canonical-pdlrefwk source: four dictionary shelves from one Perseus
# repo (the Middle Liddell on lexicon-tei, Smith's three dictionaries on
# refwork-tei). Dictionary-shaped, so — the lexica stance — this mirrors
# the conformance checks for the dictionary shape.
class PdlrefwkTest < Minitest::Test
  include StoreTestDB

  WORKDIR = Nabu::TestSupport.fixtures("pdlrefwk")
  SHELVES = %w[middle-liddell smith-antiquities smith-biography smith-geography].freeze

  def adapter = Nabu::Adapters::Pdlrefwk.new

  def documents
    @documents ||= adapter.discover(WORKDIR).to_h do |ref|
      document = adapter.parse(ref)
      [document.slug, document]
    end
  end

  def test_manifest_is_the_perseus_cc_by_sa_source
    manifest = Nabu::Adapters::Pdlrefwk.manifest
    assert_equal "pdlrefwk", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY-SA 4\.0/, manifest.license)
    assert_equal "https://github.com/PerseusDL/canonical-pdlrefwk", manifest.upstream_url
    assert_equal :dictionary, Nabu::Adapters::Pdlrefwk.content_kind
  end

  def test_discover_yields_one_ref_per_shelf_and_nothing_before_a_fetch
    refs = adapter.discover(WORKDIR).to_a
    assert_equal(SHELVES, refs.map { |ref| ref.metadata["dictionary"] })
    assert(refs.all? { |ref| ref.source_id == "pdlrefwk" && ref.id.start_with?("pdlrefwk:") })
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_other_two_works_skip_by_rule_with_their_notes
    skips = adapter.discovery_skips(WORKDIR)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/viaf32364342\.001\.xml: skipped by rule — Zoëga.*zoega shelf/, skips.notes.join("\n"))
    assert_match(/viaf39744457.*: skipped by rule — Allen and Greenough.*grammar/, skips.notes.join("\n"))
  end

  def test_shelves_carry_their_languages_and_entry_counts
    assert_equal({ "middle-liddell" => ["grc", 6], "smith-antiquities" => ["eng", 4],
                   "smith-biography" => ["eng", 6], "smith-geography" => ["eng", 3] },
                 documents.transform_values { |doc| [doc.language, doc.size] })
  end

  def test_the_probes_read
    logos = documents["middle-liddell"].entries.find { |e| e.headword == "λόγος" }
    assert_equal "the word", logos.gloss
    aediles = documents["smith-antiquities"].entries.find { |e| e.headword_folded == "aediles" }
    assert_equal "aediles-cn", aediles.entry_id
  end

  def test_ids_are_unique_and_stable_and_output_is_nfc
    snapshot = -> { adapter.discover(WORKDIR).map { |ref| adapter.parse(ref).map(&:entry_id) } }
    first = snapshot.call
    first.each { |ids| assert_equal ids.uniq, ids }
    assert_equal first, snapshot.call
    documents.each_value do |doc|
      doc.each do |entry|
        assert entry.headword.unicode_normalized?(:nfc)
        assert entry.body.unicode_normalized?(:nfc)
        refute_empty entry.body
      end
    end
  end

  def test_loading_the_fixture_twice_is_idempotent_and_resolves_see_pointers_by_id
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "pdlrefwk", name: "pdlrefwk", adapter_class: "Nabu::Adapters::Pdlrefwk",
                                        license: "CC BY-SA 4.0", license_class: "attribution")
    load = -> { Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(adapter, workdir: WORKDIR) }
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 19, urns.size
    assert_includes urns.map(&:first), "urn:nabu:dict:smith-antiquities:aediles-cn"
    assert_includes urns.map(&:first), "urn:nabu:dict:middle-liddell:n19870"
  end

  def test_registry_row_exists_wired_with_manual_sync_policy
    row = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["pdlrefwk"]
    refute_nil row
    assert_equal Nabu::Adapters::Pdlrefwk, row.adapter_class
    assert_equal "manual", row.sync_policy
    assert row.wired, "wired after the verified first sync of 2026-12-13"
  end
end
