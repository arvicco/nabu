# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Nabu::Adapters::InelKamas: the INEL Kamas Corpus 2.0 (Universität
# Hamburg, record 13882) — Kai Donner's texts of 1912–1914 and Klavdiya
# Plotnikova's recordings of 1964–1970, transcribed and glossed by hand.
# Document = text (a .exb), passage = sentence (the ref tier), words with
# their glosses as tokens; metadata from the corpus catalogue (kamas.coma).
class InelKamasTest < Minitest::Test
  include AdapterConformance

  PRAYER = "urn:nabu:inel-kamas:NN_1914_Prayer_flk"
  HAIR = "urn:nabu:inel-kamas:PKZ_196X_BrushingHair_nar"
  MISC = "urn:nabu:inel-kamas:PKZ_196X_SU0220_rest2_misc"
  BROTHERS = "urn:nabu:inel-kamas:AA_1914_Brothers_flk"
  RAVEN = "urn:nabu:inel-kamas:PKZ_196X_SunMoonAndRaven_flk"

  def conformance_adapter = Nabu::Adapters::InelKamas.new

  def conformance_workdir = Nabu::TestSupport.fixtures("inel-kamas")

  def conformance_expected_source_id = "inel-kamas"

  def adapter = conformance_adapter

  def workdir = conformance_workdir

  def document(urn)
    ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("no ref #{urn}")
    adapter.parse(ref)
  end

  def passage(urn, citation) = document(urn).find { |p| p.urn == "#{urn}:#{citation}" } || flunk("no #{citation}")

  # -- manifest ---------------------------------------------------------------

  def test_manifest_is_non_commercial_by_the_records_own_licence
    manifest = adapter.manifest
    assert_equal "inel-kamas", manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes manifest.license, "Creative Commons Attribution Non Commercial Share Alike 4.0 International"
    assert_equal "https://www.fdr.uni-hamburg.de/record/13882", manifest.upstream_url
    assert_equal "exmaralda-exb", manifest.parser_family
  end

  # -- discover / skips -------------------------------------------------------

  def test_discover_yields_one_document_per_catalogued_transcript
    assert_equal [BROTHERS, PRAYER, HAIR, MISC, RAVEN], adapter.discover(workdir).map(&:id)
  end

  # Two texts whose ref labels carry upstream typos ("(004.007))",
  # "(002)np.h:S") load whole, cited by the label (trimmed specimens).
  def test_a_typo_in_the_ref_label_never_quarantines_the_text
    assert_equal(%w[068 069 070].map { "#{BROTHERS}:#{_1}" }, document(BROTHERS).map(&:urn))
    assert_equal(%w[001 002 003].map { "#{RAVEN}:#{_1}" }, document(RAVEN).map(&:urn))
    assert_equal "PKZ_196X_SunMoonAndRaven_flk.002 (002)np.h:S", passage(RAVEN, "002").annotations["ref"]
  end

  def test_a_communication_without_a_transcript_is_skipped_by_rule
    skips = adapter.discovery_skips(workdir)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/NN_1914_SU0233/, skips.notes.join)
  end

  def test_an_uncatalogued_exb_is_unrecognized
    Dir.mktmpdir("nabu-inel-stray") do |root|
      FileUtils.cp_r("#{workdir}/.", root)
      FileUtils.mkdir_p(File.join(root, "flk/X_flk"))
      FileUtils.cp(File.join(root, "flk/NN_1914_Prayer_flk/NN_1914_Prayer_flk.exb"),
                   File.join(root, "flk/X_flk/X_flk.exb"))
      skips = adapter.discovery_skips(root)
      assert_equal 1, skips.unrecognized
      assert_match(%r{flk/X_flk/X_flk\.exb}, skips.notes.join)
      refute(adapter.discover(root).any? { |ref| ref.id.end_with?("X_flk") })
    end
  end

  def test_the_exports_are_never_read
    %w[_s.exs .eaf _tei.xml].each do |suffix|
      rel = "nar/PKZ_196X_BrushingHair_nar/PKZ_196X_BrushingHair_nar#{suffix}"
      assert File.file?(File.join(workdir, rel)), "the pinned rejected specimen #{rel}"
      refute Nabu::Adapters::InelKamas.keep?(rel)
    end
    assert(adapter.discover(workdir).all? { |ref| ref.path.end_with?(".exb") })
  end

  def test_discover_yields_nothing_before_the_fetch
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  # -- documents --------------------------------------------------------------

  def test_document_metadata_comes_from_the_catalogue
    doc = document(PRAYER)
    assert_equal "xas", doc.language
    assert_equal "Prayer (NN_1914_Prayer_flk)", doc.title
    meta = doc.metadata
    assert_equal "INEL Kamas Corpus", meta["corpus"]
    assert_equal "Молитва", meta["title_ru"]
    assert_equal "flk", meta["genre"]
    assert_equal({ "genre" => { "value" => "flk", "raw" => "flk" },
                   "dialect" => { "value" => "Forest Kamas", "raw" => "Forest Kamas" } }, meta["facets"])
    assert_equal "Joki 1944: 100 (D)", meta.dig("coma", "Published in")
  end

  def test_the_recording_date_and_place_are_the_axes
    meta = document(PRAYER).metadata
    assert_equal({ "not_before" => 1914, "not_after" => 1914, "raw" => "1914" }, meta["date"])
    assert_equal({ "ancient" => "Abalakovo", "geo" => "55.06919, 94.831704", "region" => "Krasnoyarsk Krai",
                   "country" => "Russia" }, meta["place"])
    assert_equal({ "not_before" => 1964, "not_after" => 1969, "raw" => "1964-1969" }, document(HAIR).metadata["date"])
  end

  def test_date_bounds_read_every_catalogue_form
    bounds = ->(raw) { Nabu::Adapters::InelCorpus.date_bounds(raw) }
    assert_equal [1914, 1914], bounds.call("1914")
    assert_equal [1964, 1969], bounds.call("1964-1969")
    assert_equal [1960, 1969], bounds.call("196X")
    assert_equal [2008, 2008], bounds.call("2008-08-19")
    assert_equal [1962, 1962], bounds.call("1962-07/08")
    assert_nil bounds.call("unknown")
  end

  def test_speakers_ride_by_sigle_and_name
    assert_equal [{ "sigle" => "PKZ", "name" => "Plotnikova, Klavdiya", "sex" => "female", "l1" => ["rus"] }],
                 document(HAIR).metadata["speakers"]
  end

  # -- passages ---------------------------------------------------------------

  def test_one_passage_per_sentence_cited_by_the_ref
    assert_equal %w[001 002].map { "#{PRAYER}:#{_1}" }, document(PRAYER).map(&:urn)
    assert_equal 4, document(HAIR).size
    assert_equal 9, document(MISC).size
  end

  def test_the_passage_text_is_the_sentence_transcription
    p = passage(PRAYER, "001")
    assert_equal "Ijazaŋbə, abazaŋbə, tʼün eiet, tʼü_bün eiet, sanəlaʔ ige bojargut!", p.text
    assert_equal "xas", p.language
  end

  def test_translations_and_older_transcription_ride_by_tier_name
    notes = passage(PRAYER, "001").annotations
    assert_equal "NN", notes["speaker"]
    assert_equal "NN_1914_Prayer_flk.001 (001.001)", notes["ref"]
    assert notes["stl"].start_with?("i̯ăzăŋbɒʿ"), "Klumpp's phonetic transcription of Donner"
    assert notes["fe"].start_with?("My mothers, my fathers")
    assert notes["fr"].start_with?("Матери мои")
    assert notes["fg"].start_with?("Meine Mütter")
    assert notes["ltg"].start_with?("Unsere Mutter")
    refute notes.key?("ts"), "the transcription is the text, not a layer"
  end

  def test_words_ride_as_tokens_with_their_glosses
    token = passage(HAIR, "001").annotations["tokens"].last
    assert_equal({ "form" => "kadaʔsittə.", "mb" => "kadaʔ-sittə", "mp" => "kadaʔ-zittə", "ge" => "scratch-INF.LAT",
                   "gr" => "чесать-INF.LAT", "mc" => "v-v:n.fin", "ps" => "v", "BOR" => "RUS:calq" }, token)
  end

  def test_notes_ride_the_sentence
    assert_equal ["[GVY:] Most probably, this use is due to the Russian polysemy: чесать 'scratch; comb'"],
                 passage(HAIR, "001").annotations["nt"]
    assert_nil passage(HAIR, "002").annotations["nt"]
  end

  # -- fetch --------------------------------------------------------------------

  def test_the_fetch_cone_is_the_catalogue_and_the_transcriptions
    keep = ->(rel) { Nabu::Adapters::InelKamas.keep?(rel) }
    %w[kamas.coma flk/AA_1914_Hare_flk/AA_1914_Hare_flk.exb].each { |rel| assert keep.call(rel), rel }
    %w[flk/AA_1914_Hare_flk/AA_1914_Hare_flk.pdf flk/AA_1914_Hare_flk/AA_1914_Hare_flk_s.exs
       flk/AA_1914_Hare_flk/AA_1914_Hare_flk.eaf flk/AA_1914_Hare_flk/AA_1914_Hare_flk_tei.xml
       documentation/INEL_Kamas_Corpus.pdf coma_overview.html].each { |rel| refute keep.call(rel), rel }
  end

  def test_fetch_pins_the_v2_0_noaudio_directory
    assert_match %r{\Ahttps://www\.fdr\.uni-hamburg\.de/api/files/.+/kamas-2\.0-noaudio\.zip\z},
                 Nabu::Adapters::InelKamas::ZIP_URL
    assert_equal "1e3e9e86816ae477252e2fea9ae9be82edb376c45a76f42a68cd2a6d1167a872",
                 Nabu::Adapters::InelKamas::DIRECTORY_SHA256
  end

  FakeRange = Struct.new(:sha, :completed, keyword_init: true) do
    def prepare! = nil
    def not_modified? = false
    def doomed_paths = []
    def complete! = (self.completed = true)

    def result
      Nabu::ZipRangeFetch::Result.new(sha: sha, size: 1, kept: 155, skipped: 652, atticked: [], not_modified: false)
    end
  end

  def test_a_directory_pin_miss_aborts_before_any_tree_change
    fake = FakeRange.new(sha: "0" * 64, completed: false)
    kamas = Nabu::Adapters::InelKamas.new(range_fetch: ->(**) { fake })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { kamas.fetch(dir) }
      assert_match(/pin/, error.message)
    end
    refute fake.completed, "complete! never runs on a pin miss"
  end

  def test_a_pinned_directory_lands
    fake = FakeRange.new(sha: Nabu::Adapters::InelKamas::DIRECTORY_SHA256, completed: false)
    report = Dir.mktmpdir { |dir| Nabu::Adapters::InelKamas.new(range_fetch: ->(**) { fake }).fetch(dir) }
    assert fake.completed
    assert_equal Nabu::Adapters::InelKamas::DIRECTORY_SHA256, report.sha
    assert_match(/155 members kept by Range, 652 never read/, report.notes)
  end
end
