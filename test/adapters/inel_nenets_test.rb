# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::InelNenets: the INEL Nenets Corpus 1.0 (Universität
# Hamburg, record 16518) — Forest and Tundra Nenets texts of 1940–2011 on
# the shared INEL reader (InelCorpus). What this test adds to the Kamas
# one: the LatLng coordinate order, the Variety / Dialect facets the lect
# rule reads, the published-source tiers (st Cyrillic, stl, ltr).
class InelNenetsTest < Minitest::Test
  include AdapterConformance

  REINDEER = "urn:nabu:inel-nenets:RE_197012_Reindeer_nar"
  TENT = "urn:nabu:inel-nenets:KAP_1967_OldTent_nar"
  ELICIT = "urn:nabu:inel-nenets:LAF_2002_Sentences_el"
  KHANTY = "urn:nabu:inel-nenets:YaVD_1976_OldKhantysSon_flk"

  def conformance_adapter = Nabu::Adapters::InelNenets.new

  def conformance_workdir = Nabu::TestSupport.fixtures("inel-nenets")

  def conformance_expected_source_id = "inel-nenets"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  def document(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def test_manifest
    manifest = adapter.manifest
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license, "Creative Commons Attribution Non Commercial Share Alike 4.0 International"
    assert_equal "https://www.fdr.uni-hamburg.de/record/16518", manifest.upstream_url
    assert_includes manifest.credit, "Budzisch, Josefina; Wagner-Nagy, Beáta"
  end

  def test_discover_and_skips
    assert_equal [TENT, ELICIT, REINDEER, KHANTY], adapter.discover(workdir).map(&:id)
    skips = adapter.discovery_skips(workdir)
    assert_equal 0, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
  end

  def test_the_exports_and_panels_are_never_read
    %w[nar/RE_197012_Reindeer_nar/RE_197012_Reindeer_nar_s.exs nar/RE_197012_Reindeer_nar/RE_197012_Reindeer_nar.eaf
       nar/RE_197012_Reindeer_nar/RE_197012_Reindeer_nar_tei.xml corpus-utilities/gloss-panel-nenets.xml].each do |rel|
      assert File.file?(File.join(workdir, rel)), rel
      refute Nabu::Adapters::InelNenets.keep?(rel), rel
    end
    assert Nabu::Adapters::InelNenets.keep?("nenets.coma")
  end

  def test_variety_and_dialect_ride_as_facets_for_the_lect_rule
    facets = document(TENT).metadata["facets"]
    assert_equal "Tundra", facets.dig("variety", "value")
    assert_equal "Western", facets.dig("dialect_group", "value")
    assert_equal "Kanin", facets.dig("dialect", "value")
    forest = document(REINDEER).metadata["facets"]
    assert_equal "Forest", forest.dig("variety", "value")
    refute forest.key?("dialect_group"), "\"not relevant\" mints no facet"
    assert_equal "yrk", document(REINDEER).language
  end

  def test_the_latlng_pair_keeps_its_order
    place = document(REINDEER).metadata["place"]
    assert_equal({ "ancient" => "Leningrad", "geo" => "59.939099, 30.315877", "name_ru" => "Ленинград",
                   "region" => "Leningrad Oblast", "country" => "Russia" }, place)
    assert_equal({ "not_before" => 1970, "not_after" => 1970, "raw" => "1970" }, document(REINDEER).metadata["date"])
  end

  def test_the_published_source_rides_beside_the_transcription
    passage = document(TENT).first
    assert_equal "#{TENT}:001", passage.urn
    assert passage.text.start_with?("Sʼenʼnʼij mʼadʔ mʼarwaʔ")
    assert passage.annotations["st"].start_with?("Сеньний мядʼ"), "the published Cyrillic"
    assert passage.annotations["stl"].start_with?("Sʼenʼnʼij mʼadɁ")
    assert passage.annotations["ltr"].start_with?("В старинном чуме"), "the published Russian"
    assert_equal({ "form" => "Sʼenʼnʼij", "mb" => "sʼenʼnʼij", "mp" => "sʼenʼej", "ge" => "former", "gr" => "прежний",
                   "mc" => "adj", "ps" => "adj" }, passage.annotations["tokens"].first)
  end

  def test_sentence_counts
    assert_equal([3, 6, 5], [TENT, ELICIT, REINDEER].map { document(_1).size })
  end

  # Two sentences' labels merged into one ref event (upstream renumbered
  # the next one): the text loads whole, the merged event cited by its
  # first label (a trimmed specimen).
  def test_a_merged_ref_label_never_quarantines_the_text
    assert_equal(%w[068 069 070].map { "#{KHANTY}:#{_1}" }, document(KHANTY).map(&:urn))
  end

  def test_fetch_pins_the_v1_0_lite_directory
    assert_match %r{/nenets-1\.0-lite\.zip\z}, Nabu::Adapters::InelNenets::ZIP_URL
    assert_equal "46d1b00da64efa143b207b3f38fb79e1d946bd67977de6b51e56ceb04bfc78e6",
                 Nabu::Adapters::InelNenets::DIRECTORY_SHA256
  end
end
