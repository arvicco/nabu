# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::InelNganasan: the INEL Nganasan Corpus 1.0 (Universität
# Hamburg, record 17419) — the glossed part, 236 texts of 1933–2019, on
# the shared INEL reader. What this test adds: the coma's "Year of
# recording" key, the archival Communications without a transcript
# (skipped by rule), the dyurymy/sitaby genre codes.
class InelNganasanTest < Minitest::Test
  include AdapterConformance

  SITABY = "urn:nabu:inel-nganasan:ChND_041213_HalaudiSjazutye_flks"
  SLEDGE = "urn:nabu:inel-nganasan:KBD_71_Sledge_nar"
  DYURYMY = "urn:nabu:inel-nganasan:KSM_080804_Djajku_flkd"

  def conformance_adapter = Nabu::Adapters::InelNganasan.new

  def conformance_workdir = Nabu::TestSupport.fixtures("inel-nganasan")

  def conformance_expected_source_id = "inel-nganasan"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  def document(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def test_manifest
    manifest = adapter.manifest
    assert_equal "nc", manifest.license_class
    assert_equal "https://www.fdr.uni-hamburg.de/record/17419", manifest.upstream_url
    assert_includes manifest.credit, "Brykina, Maria; Gusev, Valentin; Szeverényi, Sándor; Wagner-Nagy, Beáta"
  end

  def test_the_archival_part_is_skipped_by_rule
    assert_equal [SITABY, SLEDGE, DYURYMY], adapter.discover(workdir).map(&:id)
    skips = adapter.discovery_skips(workdir)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/ASS_ChND_190726_Clothes_conv/, skips.notes.join)
    %w[_s.exs .eaf _tei.xml].each do |suffix|
      rel = "nar/KBD_71_Sledge_nar/KBD_71_Sledge_nar#{suffix}"
      assert File.file?(File.join(workdir, rel)), rel
      refute Nabu::Adapters::InelNganasan.keep?(rel), rel
    end
  end

  def test_the_year_of_recording_dates_the_text
    assert_equal({ "not_before" => 1971, "not_after" => 1971, "raw" => "1971" }, document(SLEDGE).metadata["date"])
    assert_equal({ "not_before" => 2004, "not_after" => 2004, "raw" => "2004" }, document(SITABY).metadata["date"])
  end

  def test_genre_dialect_and_place
    meta = document(SITABY).metadata
    assert_equal "nio", document(SITABY).language
    assert_equal "flks", meta.dig("facets", "genre", "value")
    assert_equal "Avam", meta.dig("facets", "dialect", "value")
    assert_equal "Ust`-Avam", meta.dig("place", "ancient")
    assert_equal "71.114071, 92.820798", meta.dig("place", "geo")
    assert_equal "Sitaby fragment", meta.dig("coma", "C1a Story type")
  end

  def test_the_cyrillic_source_and_its_rendering_ride_the_sentence
    passage = document(SITABY).first
    assert_equal "Sʼitəbɨ bəlɨ, HalaudʼiɁ SʼaðutɨɁə.", passage.text
    assert_equal "Ситəбы бəлы ХалаудиɁ СяӡутыɁə.", passage.annotations["st"]
    assert_equal "Sʼitəbɨ bəlɨ HalaudʼiɁ SʼaðutɨɁə.", passage.annotations["stl"]
    assert passage.annotations["fe"].start_with?("A song from the sitaba")
  end

  def test_a_word_spanning_source_tier_sits_on_its_first_word
    token = document(SLEDGE).first.annotations["tokens"].first
    assert_equal "куниӓ кандай ӈуθыка̄м.", token["so"]
    assert_equal 3, token["so_span"]
  end

  def test_sentence_counts
    assert_equal([7, 2, 11], [SITABY, SLEDGE, DYURYMY].map { document(_1).size })
  end

  def test_fetch_pins_the_v1_0_lite_directory
    assert_match %r{/nganasan-1\.0-lite\.zip\z}, Nabu::Adapters::InelNganasan::ZIP_URL
    assert_equal "045e567643adc84412b5a62369a4842cc5aaf1cd83c3f2349c0bb792e701a5a2",
                 Nabu::Adapters::InelNganasan::DIRECTORY_SHA256
  end
end
