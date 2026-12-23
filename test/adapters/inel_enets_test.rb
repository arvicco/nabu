# frozen_string_literal: true

require "test_helper"

# Nabu::Adapters::InelEnets: the INEL Enets Corpus 1.1 (Universität
# Hamburg, record 18195) — Forest and Tundra Enets of 1962–2017 on the
# shared INEL reader. What this test adds: conversations (sentences cited
# by speaker, in timeline order), the texts coded with both Enets
# languages (the document Tundra by upstream's rule, each sentence its
# speaker's L1), the worded dates.
class InelEnetsTest < Minitest::Test
  include AdapterConformance

  TOILET = "urn:nabu:inel-enets:KIP_NVP_2008_Toilet_conv"
  LIFE = "urn:nabu:inel-enets:BAP_2005_MyLife2_nar"
  SOETA = "urn:nabu:inel-enets:KXN_1979_Soeta_flk"
  SONG = "urn:nabu:inel-enets:TZA_BZN_2010_MyFathersSong1_song"

  def conformance_adapter = Nabu::Adapters::InelEnets.new

  def conformance_workdir = Nabu::TestSupport.fixtures("inel-enets")

  def conformance_expected_source_id = "inel-enets"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  def document(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def test_manifest
    manifest = adapter.manifest
    assert_equal "nc", manifest.license_class
    assert_equal "https://www.fdr.uni-hamburg.de/record/18195", manifest.upstream_url
    assert_includes manifest.credit, "Shluinsky, Andrey; Khanina, Olesya; Wagner-Nagy, Beáta"
  end

  def test_discover_and_skips
    assert_equal [LIFE, TOILET, SOETA, SONG], adapter.discover(workdir).map(&:id)
    skips = adapter.discovery_skips(workdir)
    assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized]
    %w[_s.exs .eaf _tei.xml].each do |suffix|
      rel = "conv/KIP_NVP_2008_Toilet_conv/KIP_NVP_2008_Toilet_conv#{suffix}"
      assert File.file?(File.join(workdir, rel)), rel
      refute Nabu::Adapters::InelEnets.keep?(rel), rel
    end
  end

  def test_a_conversation_cites_by_speaker_in_timeline_order
    doc = document(TOILET)
    assert_equal(%w[NVP.001 KIP.001 KIP.002 KIP.003 NVP.002 KIP.004 KIP.005 NVP.003 KIP.006],
                 doc.map { |p| p.urn.delete_prefix("#{TOILET}:") })
    first, second = doc.first(2)
    assert_equal "Bagodo (kanʼ-)?", first.text
    assert_equal "NVP", first.annotations["speaker"]
    assert_equal(["Biɔmo,", "šiiʔ."], second.annotations["tokens"].map { _1["form"] },
                 "a speaker's words only, though the sentences overlap in time")
    assert_equal "enh", doc.language
  end

  def test_a_text_of_both_enets_languages_is_tundra_with_each_sentence_its_speakers
    doc = document(SONG)
    assert_equal "enh", doc.language, "upstream classes Forest-with-Tundra texts as Tundra"
    assert_equal %w[enh enf], doc.metadata["languages"]
    assert_equal({ "BZN" => "enf", "TZA" => "enh" }, doc.to_h { |p| [p.annotations["speaker"], p.language] })
  end

  def test_a_single_language_text_keeps_its_code_whatever_the_speakers_l1
    doc = document(LIFE)
    assert_equal "enf", doc.language
    assert(doc.all? { |p| p.language == "enf" })
  end

  def test_dialect_facet_and_place
    meta = document(SOETA).metadata
    assert_equal "Tundra", meta.dig("facets", "dialect", "value")
    assert_equal({ "ancient" => "Voroncovo", "geo" => "71.697298, 83.556572", "name_ru" => "Воронцово",
                   "region" => "Taymyr", "country" => "Russia" }, meta["place"])
    assert_equal({ "not_before" => 2008, "not_after" => 2008, "raw" => "2008-07-18" },
                 document(TOILET).metadata["date"])
  end

  def test_worded_dates_read_as_the_envelope_of_what_they_name
    bounds = ->(raw) { Nabu::Adapters::InelCorpus.date_bounds(raw) }
    assert_equal [1969, 1984], bounds.call("earliest 1969, latest 1984")
    assert_equal [1970, 1999], bounds.call("1970s to 1990s")
    assert_equal [1990, 1999], bounds.call("199X (according to L2002, 1992)")
    assert_equal [1990, 1990], bounds.call("1990 (or 1991 according to SB2005 or 1992 according to L2002)")
    assert_equal [1995, 1996], bounds.call("1995 or 1996")
    assert_equal [nil, 2006], bounds.call("2006 or earlier")
    assert_equal [2007, 2007], bounds.call("2007-03")
  end

  def test_a_stalled_fetch_fails_naming_the_zip_and_the_byte_range
    stub_request(:get, Nabu::Adapters::InelEnets::ZIP_URL).to_timeout
    quiet = ->(**kwargs) { Nabu::ZipRangeFetch.new(**kwargs, sleeper: ->(_) {}) }
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) do
        Nabu::Adapters::InelEnets.new(range_fetch: quiet).fetch(File.join(dir, "inel-enets"))
      end
      assert_includes error.message, Nabu::Adapters::InelEnets::ZIP_URL
      assert_includes error.message, "bytes=0-0"
    end
  end

  def test_fetch_pins_the_v1_1_lite_directory
    assert_match %r{/enets-1\.1-lite\.zip\z}, Nabu::Adapters::InelEnets::ZIP_URL
    assert_equal "21475035e727cc3160aa32d45392bc5ffa7b6333ccdd89bf30c293a1a6ba4d7f",
                 Nabu::Adapters::InelEnets::DIRECTORY_SHA256
  end
end
