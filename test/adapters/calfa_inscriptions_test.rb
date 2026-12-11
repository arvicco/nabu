# frozen_string_literal: true

require "test_helper"
require "digest"
require "tmpdir"

# Calfa inscriptions adapter tests: the Corpus Inscriptionum Armenicarum
# Electronicum (the machine-read Divan hay vimagrutʻyan, vols I–X) — one
# document per notice, the human corrections overlaid on the extraction,
# the empty-transcription skip rule, the editors' AD conversions mined as
# dates, the volume's region as the place claim, the description's
# material words as a facet, and the WebMock'd two-artifact fetch with the
# commit-pinned sha256s. Fixtures are byte-verbatim upstream records
# (test/fixtures/calfa-inscriptions/README.md).
class CalfaInscriptionsTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("calfa-inscriptions")
  ADAPTER = Nabu::Adapters::CalfaInscriptions

  URNS = %w[
    urn:nabu:calfa-inscriptions:v3-n5
    urn:nabu:calfa-inscriptions:v3-n377
    urn:nabu:calfa-inscriptions:v3-n765
    urn:nabu:calfa-inscriptions:v5-n1
    urn:nabu:calfa-inscriptions:v7-n305
    urn:nabu:calfa-inscriptions:v7-n344
    urn:nabu:calfa-inscriptions:v7-n568
  ].freeze

  def conformance_adapter = ADAPTER.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "calfa-inscriptions"

  # The documented derivation: the diplomatic signs (⎡⎤ ⎣⎦ [ ] and the
  # stone's line-boundary "/") drop out of the search form, so a word the
  # editor restored or the stone broke across lines is found whole — the
  # upstream site's own search rule. Recomputable from the stored text.
  def conformance_search_source(passage) = ADAPTER.search_source(passage.text)

  def adapter = ADAPTER.new

  def refs = adapter.discover(FIXTURES).to_a

  def parsed(id)
    ref = refs.find { |r| r.id == "urn:nabu:calfa-inscriptions:#{id}" }
    refute_nil ref, "no ref for #{id}"
    adapter.parse(ref)
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_states_the_open_licence_and_credits_the_printed_volumes
    manifest = ADAPTER.manifest
    assert_equal "calfa-inscriptions", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(/CC BY-SA 4\.0/, manifest.license)
    assert_match(/Divan/, manifest.credit)
    assert_match(/Calfa/, manifest.credit)
  end

  def test_fetch_urls_are_pinned_to_one_commit
    assert_match(/\A\h{40}\z/, ADAPTER::COMMIT)
    assert_includes ADAPTER::NOTICES_URL, ADAPTER::COMMIT
    assert_includes ADAPTER::CORRECTIONS_URL, ADAPTER::COMMIT
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_yields_one_ref_per_transcribed_notice_in_file_order
    assert_equal URNS, refs.map(&:id)
  end

  def test_the_empty_transcription_notice_is_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/v1-n53/, skips.notes.join("\n"))
  end

  def test_urn_slugs_keep_upstream_ids_and_make_the_odd_marks_safe
    assert_equal "urn:nabu:calfa-inscriptions:v10-n1-star", ADAPTER.urn_for("v10-n1*")
    assert_equal "urn:nabu:calfa-inscriptions:v2-n98-101", ADAPTER.urn_for("v2-n98—101")
    assert_equal "urn:nabu:calfa-inscriptions:v4-n768-769", ADAPTER.urn_for("v4-n768,769")
    assert_equal "urn:nabu:calfa-inscriptions:v5-n81ա", ADAPTER.urn_for("v5-n81ա")
  end

  # --- parse: text --------------------------------------------------------------

  def test_one_passage_per_printed_line_with_the_signs_kept_verbatim
    document = parsed("v3-n377")
    assert_equal "xcl", document.language
    assert_equal ["Խ⎣Ա⎦ՉՍ ԳԹՈՒԹ⎣Ն⎦ ...", "ԹՎ. ։ՌԺԸ։ (1569)"], document.passages.map(&:text)
    assert_equal %w[urn:nabu:calfa-inscriptions:v3-n377:1 urn:nabu:calfa-inscriptions:v3-n377:2],
                 document.passages.map(&:urn)
  end

  def test_a_bilingual_stone_tags_each_line_by_its_script
    document = parsed("v7-n305")
    assert_equal "xcl", document.language
    assert_equal ["ԿԱՏԱՐԻՆԷ ՕՔՍԵՆՏԵԱՆ/", "ՔԷԼՕԵԱՆ", "Екатерина Авксентьевна/", "Келова. /1812-1892."],
                 document.passages.map(&:text), "the bare '/' line folds to nothing and joins no passage"
    assert_equal %w[xcl xcl rus rus], document.passages.map(&:language)
  end

  def test_a_stone_with_no_armenian_line_takes_its_lines_language
    document = parsed("v7-n568")
    assert_equal "und", document.language, "Polish in Latin letters — the script names no language"
    assert_equal %w[und], document.passages.map(&:language)
  end

  def test_the_search_form_drops_the_diplomatic_signs
    assert_equal "ՔԱՂԱՔԻՍ ՄԵՐ ՆՈՐՈԳԵԱԼ", ADAPTER.search_source("ՔԱՂԱՔԻ/Ս ՄԵՐ ՆՈՐՈԳԵ⎣Ա⎦Լ")
    assert_equal "ՍՈՒՐԲ", ADAPTER.search_source("Ս[ՈՒՐ]Բ")
    passage = parsed("v3-n377").passages.first
    assert_equal Nabu::Normalize.search_form("ԽԱՉՍ ԳԹՈՒԹՆ ...", language: "xcl"), passage.text_normalized
  end

  def test_a_published_correction_shadows_the_machine_reading
    document = parsed("v5-n1")
    first = document.passages.first.text
    assert_match(%r{\AՅԲ։ \(853\) ԹՈՒԱԿԱՆՈՒԹ⎡ԵԱՆ⎤/Ս ՀԱՅՈ⎣Ց⎦}, first,
                 "the reviewed correction's transcription, not the extraction's")
    assert_equal "reviewed", document.metadata["review_status"]
    assert_equal %w[description note reference transcription], document.metadata["corrected_fields"]
    assert_equal "corrected-ocr", document.metadata["text_nature"]
    assert_match(/Դադեան/, document.metadata["reference"])
  end

  def test_an_uncorrected_notice_is_marked_machine_read
    document = parsed("v3-n377")
    assert_equal "machine-ocr", document.metadata["text_nature"]
    assert_match(/machine-read/, document.metadata["ocr_note"])
    refute document.metadata.key?("corrected_fields")
  end

  def test_an_empty_correction_changes_nothing_but_records_its_status
    document = parsed("v3-n5")
    assert_equal "unreviewed", document.metadata["review_status"]
    refute document.metadata.key?("corrected_fields")
    assert_equal "machine-ocr", document.metadata["text_nature"]
  end

  # --- parse: metadata ----------------------------------------------------------

  def test_notice_and_volume_metadata
    meta = parsed("v5-n1").metadata
    assert_equal "v5-n1", meta["notice_id"]
    assert_equal "5", meta["volume"]
    assert_equal "1", meta["numero"]
    assert_equal "Արցախ", meta["volume_title"]
    assert_equal "S. G. Barkhudaryan", meta["volume_editors"]
    assert_equal 1982, meta["volume_year"]
    assert_equal "Artsakh", meta["region"]
    assert_equal "ԱՐԵՎԵԼՅԱՆ ԵԿԵՂԵՑՈՒ", meta["monument"]
    assert_equal ["CatInsc_5_000014"], meta["scan_pages"]
  end

  def test_title_names_the_volume_number_and_monument
    assert_equal "Divan V, no. 1 — ԱՐԵՎԵԼՅԱՆ ԵԿԵՂԵՑՈՒ", parsed("v5-n1").title
  end

  # --- dating -------------------------------------------------------------------

  def test_the_editors_ad_conversion_dates_the_inscription
    date = parsed("v3-n377").metadata["date"]
    assert_equal 1569, date["not_before"]
    assert_equal 1569, date["not_after"]
    assert_equal "(1569)", date["raw"]
  end

  def test_a_three_digit_year_needs_an_era_word_beside_it
    assert_equal 931, parsed("v3-n5").metadata.dig("date", "not_before"),
                 "(931) beside Թ⎣ՈՒԱ⎦Կ⎣ԱՆ⎦ԻՍ — the era word, read through the signs"
    assert_equal 853, parsed("v5-n1").metadata.dig("date", "not_before")
  end

  def test_a_converted_sum_of_money_is_not_a_date
    meta = parsed("v3-n765").metadata
    refute meta.key?("date"), "(500) ՍՊԻՏԱԿ is 500 silver coins, not a year: #{meta['date'].inspect}"
  end

  def test_a_bare_year_without_the_editors_parenthesis_stays_undated
    refute parsed("v7-n344").metadata.key?("date")
  end

  # --- places, material, object type --------------------------------------------

  def test_the_volume_region_is_the_place_claim
    assert_equal "Ukraine, Moldova", parsed("v7-n344").metadata["region"]
    assert_equal "Vayots Dzor: Yeghegnadzor and Azizbekov districts", parsed("v3-n5").metadata["region"]
  end

  def test_material_words_in_the_description_become_a_facet
    facets = parsed("v7-n344").metadata["facets"]
    assert_equal({ "values" => ["basalt"], "raw" => "բազալտից" }, facets["material"])
  end

  def test_the_monument_rides_as_the_object_type_facet
    facets = parsed("v3-n377").metadata["facets"]
    assert_equal({ "value" => "ԽԱՉՔԱՐԵՐ" }, facets["object_type"])
    assert_equal({ "value" => "Divan III" }, facets["collection"])
    refute facets.key?("material")
  end

  # --- fetch --------------------------------------------------------------------

  def stub_artifacts
    notices = File.binread(File.join(FIXTURES, "notices", "notices.jsonl"))
    corrections = File.binread(File.join(FIXTURES, "corrections", "corrections.json"))
    stub_request(:get, ADAPTER::NOTICES_URL).to_return(status: 200, body: notices)
    stub_request(:get, ADAPTER::CORRECTIONS_URL).to_return(status: 200, body: corrections)
    [notices, corrections]
  end

  def test_fetch_lands_both_artifacts_and_verifies_the_pins
    notices, corrections = stub_artifacts
    Dir.mktmpdir do |dir|
      fetcher = ADAPTER.new(notices_sha256: Digest::SHA256.hexdigest(notices),
                            corrections_sha256: Digest::SHA256.hexdigest(corrections))
      report = fetcher.fetch(dir)
      assert_equal notices, File.binread(File.join(dir, "notices", "notices.jsonl"))
      assert_equal corrections, File.binread(File.join(dir, "corrections", "corrections.json"))
      refute_nil report.sha
      assert_equal URNS, fetcher.discover(dir).map(&:id)
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    stub_artifacts
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) do
        ADAPTER.new(notices_sha256: "0" * 64, corrections_sha256: "0" * 64).fetch(dir)
      end
      assert_match(/re-pin/, error.message)
      refute File.exist?(File.join(dir, "notices", "notices.jsonl"))
    end
  end
end
