# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Musisque Deoque: the CLARIN-IT deposit's MQDQ.zip, one document per text
# file. The fixtures are whole zip members in upstream's tree shape
# (test/fixtures/mqdq/README.md names every grain): six text files chosen for
# their quirks and one apparatus file as the rejected-grain specimen. No
# network: fetch runs against a WebMock stub of the bitstream, zipped from the
# fixtures in the deposit's shape (author directories at the zip root).
class MqdqTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("mqdq")
  ADAPTER = Nabu::Adapters::Mqdq
  URN = "urn:nabu:mqdq:"
  STEMS = %w[ABLAB-epig ARGVM_PL-stic CARM_ARV-carm COM_INC-atel MIMOGR-ince VAL_SORA-frag].freeze

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "mqdq"
  end

  def document(stem)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == "#{URN}#{stem}" })
  end

  # --- manifest and pin -------------------------------------------------------

  def test_manifest_quotes_the_deposit_and_file_licence
    manifest = ADAPTER.manifest
    assert_equal "mqdq", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "\"Creative Commons - Attribution-ShareAlike 4.0 International (CC BY-SA 4.0)\""
    assert_includes manifest.license, "<licence target=\"http://creativecommons.org/licenses/by-sa/4.0\">"
    assert_equal "http://hdl.handle.net/20.500.11752/OPEN-555", manifest.upstream_url
  end

  def test_the_pin_is_the_deposits_bitstream
    assert_equal "https://dspace-clarin-it.ilc.cnr.it/server/api/core/bitstreams/" \
                 "8c22928e-ad3d-429f-873a-780a72a90181/content", ADAPTER::ZIP_URL
    assert_equal "bf5cd317e3d465257cb09ced24388c7cb2024163dba3fa2e7490cb8d333d6876", ADAPTER::ZIP_SHA256
  end

  # --- discover: grains -------------------------------------------------------

  def test_discover_mints_one_document_per_text_file_by_its_stem
    assert_equal STEMS.map { |stem| "#{URN}#{stem}" }, ADAPTER.new.discover(FIXTURES).map(&:id)
  end

  def test_the_apparatus_file_skips_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert skips.clean?
    assert_equal ["ABLAB/ABLAB-epig-app.xml: skipped by rule — the critical apparatus of its text file " \
                  "(word-id-anchored readings, witness sigla, loci similes) — a separate layer, not text"],
                 skips.notes
  end

  def test_an_unknown_file_counts_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "ABLAB"))
      FileUtils.cp(File.join(FIXTURES, "ABLAB", "ABLAB-epig.xml"), File.join(dir, "ABLAB"))
      File.write(File.join(dir, "ABLAB", "notes.txt"), "x")
      File.write(File.join(dir, "ENN-prae.xml"), "x") # a text file outside its author directory
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_equal ["#{URN}ABLAB-epig"], ADAPTER.new.discover(dir).map(&:id)
    end
  end

  # --- parse: text, citation, language ----------------------------------------

  def test_a_word_tokenized_verse_reads_as_its_line
    doc = document("ABLAB-epig")
    assert_equal "lat", doc.language
    assert_equal "Ablabius, epigramma", doc.title
    assert_equal ["#{URN}ABLAB-epig:1", "#{URN}ABLAB-epig:2"], doc.map(&:urn)
    first = doc.first
    assert_equal "Saturni aurea saecla quis requirat?", first.text
    assert_equal({ "n" => "1", "met" => "F", "metre" => "Phalecian hendecasyllables" }, first.annotations)
  end

  def test_carmina_inside_a_div_cite_by_their_label_and_unnumbered_lines_by_position
    doc = document("ARGVM_PL-stic")
    assert_equal 18, doc.count
    assert_equal "#{URN}ARGVM_PL-stic:1.@1", doc.first.urn, "the one unlabelled div1 adds no segment"
    assert_equal "1.", doc.first.text
    assert_equal({ "extra_text" => true }, doc.first.annotations)
    verse = doc.find { |passage| passage.urn == "#{URN}ARGVM_PL-stic:2.7" }
    assert_equal "Suam quisque retinet ac Sticho ludus datur.", verse.text
    assert_equal "G", verse.annotations["met"]
  end

  def test_extra_text_lines_cite_with_plus_for_upstreams_bar
    doc = document("VAL_SORA-frag")
    assert_equal %w[1.0+1 1.1 2.0+1 2.1 2.2 7.0+1 7.1].map { |tail| "#{URN}VAL_SORA-frag:#{tail}" }, doc.map(&:urn)
    assert_equal({ "n" => "0|1", "extra_text" => true }, doc.first.annotations)
    assert_equal "Iuppiter omnipotens regum rerumque deumque", doc.to_a[3].text
    assert_equal "V", doc.to_a.last.annotations["met"], "the div's own met"
  end

  def test_a_repeated_verse_number_takes_a_stable_suffix
    doc = document("MIMOGR-ince")
    assert_equal 18, doc.count
    choragium, choraula = doc.select { |passage| passage.annotations["n"] == "i" }
    assert_equal "#{URN}MIMOGR-ince:i", choragium.urn
    assert_equal "#{URN}MIMOGR-ince:i~2", choraula.urn
    assert_equal "Choraula", choraula.text
    assert_equal "F", doc.find { |passage| passage.urn.end_with?(":2") }.annotations["part"]
    assert_equal "<Is> quam diu ad aquas fuit, numquam est mortuus.",
                 doc.find { |passage| passage.urn.end_with?(":5") }.text
  end

  def test_a_wholly_greek_verse_is_grc_and_nfc
    doc = document("COM_INC-atel")
    assert_equal "lat", doc.language
    greek = doc.find { |passage| passage.urn == "#{URN}COM_INC-atel:4" }
    assert_equal "grc", greek.language
    # upstream writes Greek Extended oxia (U+1F77, U+1F71); NFC folds them to tonos
    assert_equal "Ὑγίαινε πάτερ, ὑγίαινε μῆτερ ...".unicode_normalize(:nfc), greek.text
    assert_equal "ί", greek.text[2]
    assert_equal "lat", doc.find { |passage| passage.urn == "#{URN}COM_INC-atel:a" }.language
  end

  # --- the header: author, work, era ------------------------------------------

  def test_the_header_is_mined
    metadata = document("ABLAB-epig").metadata
    assert_equal "Ablabius", metadata["author"]
    assert_equal "Flauius Ablabius", metadata["author_full"]
    assert_equal "ABLAB", metadata["author_id"]
    assert_equal "cos. 331", metadata["author_dates"]
    assert_equal "epigramma", metadata["work"]
    assert_equal "epigr.", metadata["work_abbr"]
    assert_equal "J. Blänsdorf, FPL, 1995", metadata["edition"]
    assert_equal 10, metadata["words"]
    assert_equal "Phalecian hendecasyllables", metadata["metre"]
    assert_equal "poetry", metadata["form"]
    assert_equal "literary", metadata["source_type"]
    assert_equal "5 saec. III - IV me.", metadata["era"]
    refute metadata.key?("xml_errors")
  end

  def test_the_era_code_dates_the_document_as_composition
    assert_equal({ "not_before" => 201, "not_after" => 350, "raw" => "5 saec. III - IV me.", "class" => "composition" },
                 document("ABLAB-epig").metadata["date"])
    assert_equal [-509, -27], document("VAL_SORA-frag").metadata["date"].values_at("not_before", "not_after")
    assert_equal [50, 200], document("ARGVM_PL-stic").metadata["date"].values_at("not_before", "not_after")
  end

  def test_the_very_ancient_class_stays_undated
    doc = document("CARM_ARV-carm")
    refute doc.metadata.key?("date")
    assert_equal "1 peruetusta", doc.metadata["era"]
    assert_equal "aeui antiquissimi", doc.metadata["author_dates"]
    assert_equal "carmen fratrum Arualium", doc.title, "no author name: the work alone"
    assert_equal "Triumpe triumpe triumpe trium<pe tri>umpe", doc.to_a.last.text
  end

  def test_the_era_table
    assert_equal [-44, 37], ADAPTER.era_date("3", "aetas Augusti et Tiberii").values_at("not_before", "not_after")
    assert_equal [350, 500], ADAPTER.era_date("6", "saec. IV me. - V").values_at("not_before", "not_after")
    assert_equal [501, 700], ADAPTER.era_date("7", "saec. VI - VII ex.").values_at("not_before", "not_after")
    assert_nil ADAPTER.era_date("8", "aetatis uariae"), "of various ages: undated"
    assert_nil ADAPTER.era_date("4", "aetas Augusti et Tiberii"), "a code with a foreign label dates nothing"
    assert_nil ADAPTER.era_date("9", "saec. VIII")
  end

  def test_id_validity_errors_ride_metadata
    assert_match(/\A2 libxml error\(s\); first: .*001c001 is not an NCName/,
                 document("ARGVM_PL-stic").metadata["xml_errors"])
  end

  # --- fetch -------------------------------------------------------------------

  def test_fetch_lands_the_zip_tree_and_verifies_the_pin
    body = zip_body
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body,
                                                   headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = ADAPTER.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.exist?(File.join(dir, "ABLAB", "ABLAB-epig.xml")), "the zip root maps onto the workdir"
      assert_equal STEMS.map { |stem| "#{URN}#{stem}" }, adapter.discover(dir).map(&:id)
      assert ADAPTER.new.discovery_skips(dir).clean?, "the fetcher's state file is not a stray"
    end
  end

  def test_fetch_rejects_a_sha_drift_with_the_tree_untouched
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: zip_body,
                                                   headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
      assert_match(/sha256 pin/, error.message)
      assert_empty Dir.children(dir)
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 500)
    Dir.mktmpdir do |dir|
      assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
    end
  end

  # --- registry ------------------------------------------------------------------

  def test_registry_resolves_the_source_unwired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["mqdq"]
    refute_nil entry, "mqdq must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    refute entry.wired, "wired only after the verified first sync"
    assert_equal ADAPTER.manifest, entry.manifest
  end

  private

  # The fixture tree in the deposit's zip shape: the author directories at
  # the zip root, no top directory.
  def zip_body
    Dir.mktmpdir do |staging|
      zip = File.join(staging, "MQDQ.zip")
      authors = Dir.children(FIXTURES).select { |name| File.directory?(File.join(FIXTURES, name)) }.sort
      Nabu::Shell.run("zip", "-q", "-r", zip, *authors, chdir: FIXTURES)
      File.binread(zip)
    end
  end
end
