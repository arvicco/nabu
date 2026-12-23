# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require_relative "../support/adapter_conformance"

# Liv4ever adapter tests: the Livonian parallel corpus (tartuNLP), one
# document per (split, source) block, one passage per sentence pair with
# Livonian text and the other languages as translations. Fixtures:
# test/fixtures/liv4ever/README.md.
class Liv4everTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("liv4ever")

  def conformance_adapter = Nabu::Adapters::Liv4ever.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "liv4ever"

  def adapter = Nabu::Adapters::Liv4ever.new

  def document(urn)
    ref = adapter.discover(FIXTURES).find { |r| r.id == urn } || flunk("no #{urn}")
    adapter.parse(ref)
  end

  def test_manifest_records_the_nc_grant_and_the_citation
    manifest = Nabu::Adapters::Liv4ever.manifest
    assert_equal "nc", manifest.license_class
    assert_match(/CC BY-NC-SA 4\.0/, manifest.license)
    assert_match(/Rikters/, manifest.credit)
  end

  def test_one_document_per_block_with_a_suffix_for_a_repeated_source
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal 22, ids.size, "upstream's 22 blocks: train 10, dev 6, test 6"
    assert_includes ids, "urn:nabu:liv4ever:train:jeful"
    assert_includes ids, "urn:nabu:liv4ever:train:jeful-2"
    assert_includes ids, "urn:nabu:liv4ever:dev:livones.net"
    assert_equal ids.uniq, ids
  end

  def test_a_pair_is_livonian_text_with_its_translations
    doc = document("urn:nabu:liv4ever:train:satversme")
    assert_equal "liv", doc.language
    assert_equal "liv4ever train — the Constitution of Latvia (Satversme) in Livonian", doc.title
    assert_equal({ "split" => "train", "genre" => "satversme", "languages" => %w[liv en et lv] }, doc.metadata)
    first = doc.first
    assert_equal "urn:nabu:liv4ever:train:satversme:1", first.urn
    assert_equal "liv", first.language
    assert_equal %w[lv et en], first.annotations["translations"].keys
  end

  def test_empty_translation_fields_mint_nothing
    # The songs block declares lv and fr on every pair but fills them only
    # where a translation exists (the first pairs carry English alone).
    pair = document("urn:nabu:liv4ever:train:songs").first
    assert_equal({ "en" => "Have the strength to flow, sun," }, pair.annotations["translations"])
  end

  def test_a_pair_without_livonian_mints_nothing_and_is_counted
    doc = document("urn:nabu:liv4ever:train:stalte")
    assert_equal %w[1 2 3], doc.map { |p| p.urn.split(":").last }, "the fourth fixture pair has no Livonian"
    jeful = document("urn:nabu:liv4ever:train:jeful")
    assert_equal ["urn:nabu:liv4ever:train:jeful:3"], jeful.map(&:urn),
                 "passage numbers stay physical: pairs 1 and 2 carry only English"
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 4, skips.skipped_by_rule
    assert_includes skips.notes, "urn:nabu:liv4ever:train:stalte: 1 sentence pair(s) without Livonian"
  end

  def test_rejected_grains_are_not_discovered
    assert File.file?(File.join(FIXTURES, "liv4ever.py"))
    assert File.file?(File.join(FIXTURES, "card", "README.md"))
    refute(adapter.discover(FIXTURES).any? { |ref| ref.path.end_with?(".py", ".md") })
  end

  def test_translation_layer_is_registered
    assert Nabu::TranslationKeys.registered?("liv4ever")
  end

  def test_registry_row_is_wired_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    row = registry["liv4ever"]
    assert_equal Nabu::Adapters::Liv4ever, row.adapter_class
    assert row.wired, "wired once the first sync was verified"
    assert_equal "manual", row.sync_policy
  end

  # Plain-file fetches at the pinned revision probe as files: the three
  # splits and the card, each against its directory's FileFetch state.
  def test_probe_declares_one_file_target_per_fetched_file
    klass = Nabu::Adapters::Liv4ever
    targets = klass.http_probe_targets
    assert_equal :http_zip, klass.remote_probe_strategy
    assert_equal %w[train dev test card], targets.map(&:state_subdir)
    assert_equal format(klass::RESOLVE_URL, "train.json"), targets.first.zip_url
    assert_equal format(klass::RESOLVE_URL, "README.md"), targets.last.zip_url
    assert(targets.all? { |target| target.state_file == Nabu::FileFetch::STATE_FILE })
  end

  def test_discover_yields_nothing_before_a_first_fetch
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end
end
