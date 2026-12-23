# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::InelSelkup: the INEL Selkup Corpus 2.0 (Universität
# Hamburg, record 9754) — Kuzmina's archive of the 1960s–70s on the shared
# INEL reader. What this test adds: the Dialect group facet the lect rule
# reads (Northern / Central / Southern), settlements named without
# coordinates, the notebook's Cyrillic beside each sentence, the 2.1 GB
# zip read for its transcriptions only.
class InelSelkupTest < Minitest::Test
  include AdapterConformance

  WITCH = "urn:nabu:inel-selkup:KAI_1965_OldWitch_flk"
  LICE = "urn:nabu:inel-selkup:PVD_1964_Lice_nar"
  COW = "urn:nabu:inel-selkup:SGP_196X_Cow_nar"

  def conformance_adapter = Nabu::Adapters::InelSelkup.new

  def conformance_workdir = Nabu::TestSupport.fixtures("inel-selkup")

  def conformance_expected_source_id = "inel-selkup"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  def document(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def test_manifest
    manifest = adapter.manifest
    assert_equal "nc", manifest.license_class
    assert_equal "https://www.fdr.uni-hamburg.de/record/9754", manifest.upstream_url
    assert_includes manifest.credit, "Brykina, Maria; Orlova, Svetlana; Wagner-Nagy, Beáta"
  end

  def test_discover_skips_and_the_never_read_exports
    assert_equal [WITCH, LICE, COW], adapter.discover(workdir).map(&:id)
    skips = adapter.discovery_skips(workdir)
    assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
    assert_match(/AGS_1964_HeroAndDragon2_flk/, skips.notes.join)
    %w[nar/PVD_1964_Lice_nar/PVD_1964_Lice_nar_s.exs nar/PVD_1964_Lice_nar/PVD_1964_Lice_nar_tei.xml
       song/PFN_1964_Lovesong_song/PFN_1964_Lovesong_song.flextext].each do |rel|
      assert File.file?(File.join(workdir, rel)), rel
      refute Nabu::Adapters::InelSelkup.keep?(rel), rel
    end
    refute Nabu::Adapters::InelSelkup.keep?("nar/PVD_1964_Lice_nar/PVD_1964_Lice_nar.pdf")
  end

  def test_the_dialect_group_rides_as_the_facet_the_lect_rule_reads
    groups = [WITCH, LICE, COW].map { document(_1).metadata.dig("facets", "dialect_group", "value") }
    assert_equal %w[Northern Southern Central], groups
    assert_equal "Taz", document(WITCH).metadata.dig("facets", "dialect", "value")
    assert_equal "sel", document(WITCH).language
  end

  def test_a_settlement_without_coordinates_is_named_only
    assert_equal({ "ancient" => "Novosondorovo", "region" => "Tomsk Oblast", "country" => "Russia" },
                 document(LICE).metadata["place"])
  end

  def test_a_doubted_year_keeps_the_year_and_rides_the_doubt_raw
    assert_equal({ "not_before" => 1965, "not_after" => 1965, "raw" => "1965(?)" }, document(COW).metadata["date"])
  end

  def test_the_notebooks_cyrillic_and_the_note_ride_the_sentence
    passage = document(LICE).first
    assert_equal "Manan olou kazəmɨt.", passage.text
    assert_equal "ма′нан о′lоу̹ казъ′мыт.", passage.annotations["st"]
    assert_equal "у меня голова чешется", passage.annotations["ltr"]
    assert_equal ["[BrM:] 3PL?"], passage.annotations["nt"]
  end

  def test_fetch_pins_the_v2_0_noaudio_directory
    assert_match %r{/selkup-2\.0-noaudio\.zip\z}, Nabu::Adapters::InelSelkup::ZIP_URL
    assert_equal "5e0a4af350d52b6d507dadc4c33a3624bc95769f1dbc7e0c3b25dc4936a673e7",
                 Nabu::Adapters::InelSelkup::DIRECTORY_SHA256
  end
end
