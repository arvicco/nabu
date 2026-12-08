# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The FarPaHC adapter: the Faroese Parsed Historical Corpus 0.1 (one pinned
# CLARIN-IS zip). Fixtures are the three real texts trimmed tree-by-tree
# (test/fixtures/farpahc/README.md) with their info records, the release
# README, and one pinned specimen each of the rejected text grains
# (tagged/, txt/, the README~ backup). Fetch runs against a WebMock stub of
# the bitstream URL with the sha pin overridden to the stub zip's own sha.
class FarpahcTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("farpahc")
  ZIP_URL = "https://repository.clarin.is/repository/xmlui/bitstream/handle/20.500.12537/92/" \
            "farpahc-v0.1.zip?sequence=5&isAllowed=y"

  DOC_URNS = %w[
    urn:nabu:farpahc:1823.ntmatt.rel-bib
    urn:nabu:farpahc:1928.ntacts.rel-bib
    urn:nabu:farpahc:1936.ntjohn.rel-bib
  ].freeze

  def conformance_adapter
    Nabu::Adapters::Farpahc.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "farpahc"
  end

  # --- manifest -----------------------------------------------------------------

  def test_manifest_carries_the_clarin_record_licence
    manifest = Nabu::Adapters::Farpahc.manifest
    assert_equal "farpahc", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "penn-psd", manifest.parser_family
    assert_includes manifest.license, "This item is Publicly Available and licensed under: Creative Commons - " \
                                      "Attribution 4.0 International (CC BY 4.0)"
    assert_includes manifest.license, "hdl 20.500.12537/92"
  end

  def test_the_pin_is_the_clarin_bitstream
    assert_equal "573b471dc5d809a6844a73a2369b131ce90df143e13722ae20486e61a209fcf8",
                 Nabu::Adapters::Farpahc::RELEASE_SHA256
    assert_equal ZIP_URL, Nabu::Adapters::Farpahc::ZIP_URL
    assert_equal [], Nabu::Adapters::Farpahc.materialized_paths, "the unpacked zip is upstream's own tree"
  end

  # --- discover: grains -----------------------------------------------------------

  def test_discover_mints_one_document_per_psd_text
    assert_equal DOC_URNS, Nabu::Adapters::Farpahc.new.discover(FIXTURES).map(&:id)
  end

  def test_the_derived_views_and_the_readme_backup_are_skipped_by_rule
    skips = Nabu::Adapters::Farpahc.new.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.start_with?("farpahc-v0.1/tagged/1823.ntmatt.rel-bib.tagged: ") })
    assert(skips.notes.any? { |n| n.start_with?("farpahc-v0.1/txt/1823.ntmatt.rel-bib.txt: ") })
    assert(skips.notes.any? { |n| n.start_with?("farpahc-v0.1/README~: ") })
  end

  def test_archiver_litter_is_skipped_by_rule_and_strangers_are_unrecognized
    with_copy do |dir|
      FileUtils.mkdir_p(File.join(dir, "__MACOSX", "farpahc-v0.1", "psd"))
      File.write(File.join(dir, "__MACOSX", "farpahc-v0.1", "psd", "._1823.ntmatt.rel-bib.psd"), "x")
      File.write(File.join(dir, "farpahc-v0.1", ".DS_Store"), "x")
      File.write(File.join(dir, "farpahc-v0.1", "psd", "notes.psd"), "x")
      FileUtils.cp(File.join(dir, "farpahc-v0.1", "info", "1823.ntmatt.rel-bib.info"),
                   File.join(dir, "farpahc-v0.1", "info", "1999.stray.rel-bib.info"))
      FileUtils.mkdir_p(File.join(dir, "xml"))
      File.write(File.join(dir, "xml", "a.xml"), "x")
      skips = Nabu::Adapters::Farpahc.new.discovery_skips(dir)
      assert_equal 5, skips.skipped_by_rule
      assert(skips.notes.any? { |n| n.start_with?("__MACOSX/farpahc-v0.1/psd/._1823.ntmatt.rel-bib.psd: ") })
      assert(skips.notes.any? { |n| n.start_with?("farpahc-v0.1/.DS_Store: ") })
      assert_equal 3, skips.unrecognized
      assert_includes skips.notes, "farpahc-v0.1/psd/notes.psd: not a <year>.<text>.<genre>.psd file — " \
                                   "unrecognized, review"
      assert_includes skips.notes, "farpahc-v0.1/info/1999.stray.rel-bib.info: an info record without its psd " \
                                   "text — unrecognized, review"
      assert_includes skips.notes, "xml/a.xml: not a release grain — unrecognized, review"
      assert_equal DOC_URNS, Nabu::Adapters::Farpahc.new.discover(dir).map(&:id)
    end
  end

  def test_the_release_notes_and_licences_are_neither_grains_nor_strangers
    with_copy do |dir|
      %w[cc-by-4.0.txt gpl.txt lgpl.txt].each { |name| File.write(File.join(dir, "farpahc-v0.1", name), "x") }
      skips = Nabu::Adapters::Farpahc.new.discovery_skips(dir)
      assert_equal 3, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::Farpahc.new.discover(dir).to_a
      assert_equal 0, Nabu::Adapters::Farpahc.new.discovery_skips(dir).skipped_by_rule
    end
  end

  # --- parse ---------------------------------------------------------------------

  def test_passage_counts_one_per_tree
    counts = DOC_URNS.to_h { |urn| [urn, parse(urn).size] }
    assert_equal({ DOC_URNS[0] => 11, DOC_URNS[1] => 4, DOC_URNS[2] => 5 }, counts)
  end

  def test_passage_urns_are_the_tree_id_tails
    assert_equal "urn:nabu:farpahc:1823.ntmatt.rel-bib:1", parse(DOC_URNS[0]).first.urn
    assert_equal "urn:nabu:farpahc:1936.ntjohn.rel-bib:28", parse(DOC_URNS[2]).passages.last.urn
    assert_equal "1928.NTACTS.REL-BIB,.18", parse(DOC_URNS[1]).passages.last.annotations.fetch("id")
  end

  def test_a_known_faroese_snippet_in_nfc
    john = parse(DOC_URNS[2])
    assert_equal "Í fyrstuni var orðið,", john.first.text
    assert_equal "og orðið var Guð.", john.passages[2].text
    assert_equal john.first.text.unicode_normalize(:nfc), john.first.text
    assert_equal "fao", john.language
  end

  def test_tokens_carry_part_of_speech_and_case_but_no_word_lemma
    tokens = parse(DOC_URNS[0]).find { |p| p.urn.end_with?(":4") }.annotations.fetch("tokens")
    assert_includes tokens, { "form" => "átti", "pos" => "VBDI" }
    assert_includes tokens, { "form" => "Isák", "pos" => "NPR", "morph" => "A" }
    refute(tokens.any? { |t| t["lemma"] && t["pos"] != "." && t["pos"] != "," }, "FarPaHC 0.1 lemmatizes nothing")
    assert parse(DOC_URNS[0]).first.annotations.fetch("tree").start_with?("((META (CODE <heading>)")
  end

  def test_the_verb_bliva_stays_on_the_surface
    passage = parse(DOC_URNS[0]).find { |p| p.urn.end_with?(":568") }
    assert passage.text.end_with?("hann skal blíva sáligur."), passage.text
  end

  def test_verse_markers_become_chapter_verse_references
    acts = parse(DOC_URNS[1]).passages
    assert_equal([%w[1:1 1:2 1:3], %w[1:4 1:5], %w[1:6], %w[1:18]], acts.map { |p| p.annotations["verses"] })
    john = parse(DOC_URNS[2]).passages
    assert_equal [%w[1:1], %w[1:1], %w[1:1], %w[1:2]], john.first(4).map { |p| p.annotations["verses"] },
                 "a tree opening without a marker continues the verse in force"
  end

  def test_headings_and_the_unmarked_first_verse_claim_no_verse
    matthew = parse(DOC_URNS[0])
    verses = matthew.to_h { |p| [p.annotations.fetch("id").split(",").last, p.annotations["verses"]] }
    assert_nil verses[".1"], "the book heading"
    assert_nil verses[".2"], "the chapter heading"
    assert_nil verses[".3"], "Matthew 1:1 carries no marker upstream — none invented"
    assert_equal %w[1:2], verses[".4"]
    assert_equal %w[1:2], verses[".5"]
    assert_equal %w[1:25], verses[".56"]
    assert_equal %w[1:25], verses[".57"]
    assert_nil verses[".58"], "the chapter-two heading never inherits 1:25"
    assert_equal %w[2:1], verses[".59"]
    assert_equal %w[3:4], verses[".111"]
  end

  def test_document_metadata_mines_the_info_record_and_the_file_name
    document = parse(DOC_URNS[1])
    assert_equal "Ápostlasögan (Acts of the Apostles)", document.title
    meta = document.metadata
    assert_equal({ "not_before" => 1928, "not_after" => 1928, "raw" => "1928 (file name)" }, meta["date"])
    assert_equal 1928, meta["year"]
    assert_equal "1928", meta["date_record"]
    assert_equal "rel-bib", meta["genre_code"]
    assert_equal "Bible translation", meta["genre"]
    assert_equal "Acts", meta["book"]
    assert_equal "Jákup Dahl", meta["author"]
    assert_equal "1878, died 1944 on his birthday, 5 June", meta["author_birthdate"]
    assert_equal "ntacts", meta["text_id"]
    assert_equal 17_758, meta["words"]
    assert_equal "From Greek", meta["translation"]
    assert_equal "http://old.bibelselskabet.dk/farbib/web/bibelen.htm", meta["text_online"]
    assert_equal "[Originally published in Varðin 8, 1928, as Ápostlasögan og hini almennu brævini (Acts of the " \
                 "Apostles and the Letters)]", meta["title_note"]
    assert_equal "\"1937. Nýggja Testamenti. [The New Testament] Givið út hevur Det danske Bibelselskab. " \
                 "[Published by the Danish Bible Society] P. Haase og söns boghandel, Keypmannahavn. [Copenhagen]\"",
                 meta["edition"]
    assert_equal "Sample is from Acts 1:1-17:34, pp. 251-295 This sample matches tyndnew-e1-p2.psd in the PPCEME",
                 meta["sample"]
    assert_equal "farpahc-v0.1/psd/1928.ntacts.rel-bib.psd", meta["file"]
  end

  def test_matthew_records_its_reprint_and_the_modernized_spelling
    meta = parse(DOC_URNS[0]).metadata
    assert_equal "Matthew", meta["book"]
    assert_equal "Modernized in FarPaHC", meta["spelling"]
    assert meta["reprinted"].start_with?("\"1973. Evangelium Sankta Matteusar.")
    assert_equal 1823, meta.dig("date", "not_before")
  end

  def test_the_info_reader_takes_spaced_labels_and_trailing_blanks
    record = Nabu::Adapters::Farpahc.info_record("Text online:\thttp://x\nWordcount:\t17758 \n" \
                                                 "Sample:\t\tline one\n\t\tline two\n")
    assert_equal({ "Text online" => "http://x", "Wordcount" => "17758", "Sample" => "line one line two" }, record)
  end

  def test_a_text_without_its_info_record_still_dates_from_its_file_name
    with_copy do |dir|
      File.delete(File.join(dir, "farpahc-v0.1", "info", "1936.ntjohn.rel-bib.info"))
      adapter = Nabu::Adapters::Farpahc.new
      document = adapter.parse(adapter.discover(dir).find { |r| r.id == DOC_URNS[2] })
      assert_equal "1936.ntjohn.rel-bib", document.title
      assert_equal 1936, document.metadata.dig("date", "not_before")
      refute document.metadata.key?("date_record")
    end
  end

  def test_a_verse_marker_of_another_book_is_a_parse_error
    with_copy do |dir|
      path = File.join(dir, "farpahc-v0.1", "psd", "1936.ntjohn.rel-bib.psd")
      File.write(path, File.read(path).sub("VS:I_2J", "VS:I_2M"))
      adapter = Nabu::Adapters::Farpahc.new
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).find { |r| r.id == DOC_URNS[2] }) }
      assert_match(/VS:I_2M/, error.message)
    end
  end

  def test_idempotent_two_parses_are_identical
    first = parse(DOC_URNS[0])
    second = parse(DOC_URNS[0])
    view = ->(document) { document.map { |p| [p.urn, p.text, p.annotations] } }
    assert_equal view.call(first), view.call(second)
    assert_equal first.metadata, second.metadata
  end

  # --- store: idempotent double-load -----------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "farpahc", name: "FarPaHC", adapter_class: "Nabu::Adapters::Farpahc",
                                        license_class: "attribution")
    adapter = Nabu::Adapters::Farpahc.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 3, first.added
    assert_equal 0, first.errored
    assert_equal 20, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 3, second.skipped, "a byte-identical reload skips every document"
    assert_equal 20, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry ------------------------------------------------------------------

  def test_registry_resolves_farpahc_unwired_with_the_manifest
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["farpahc"]
    refute_nil entry, "farpahc must be registered in config/sources/"
    assert_equal Nabu::Adapters::Farpahc, entry.adapter_class
    assert_equal Nabu::Adapters::Farpahc.manifest, entry.manifest
    assert_equal "frozen", entry.sync_policy
    refute entry.wired, "wired only after a verified first sync"
  end

  # --- fetch ---------------------------------------------------------------------

  def test_fetch_downloads_verifies_the_pin_and_unpacks_the_zip_root
    body = zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = Nabu::Adapters::Farpahc.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.exist?(File.join(dir, "farpahc-v0.1", "psd", "1936.ntjohn.rel-bib.psd")),
             "two top-level entries (the release dir and __MACOSX) — the zip root is the tree"
      assert_equal [DOC_URNS[2]], adapter.discover(dir).map(&:id)
      skips = adapter.discovery_skips(dir)
      assert_equal 0, skips.unrecognized, "the fetch state file is not a grain"
      assert_equal 1, skips.skipped_by_rule, "the AppleDouble member"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Farpahc.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.children(dir), "a failed pin never touches the tree"
    end
  end

  private

  def parse(urn)
    adapter = Nabu::Adapters::Farpahc.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == urn })
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # A real-fixture zip shaped like the deposit: the release directory
  # (farpahc-v0.1/) beside the archiver's __MACOSX/ directory, holding one
  # text's psd + info and the README.
  def zip_body
    Dir.mktmpdir do |staging|
      top = File.join(staging, "farpahc-v0.1")
      %w[psd info].each { |dir| FileUtils.mkdir_p(File.join(top, dir)) }
      FileUtils.cp(File.join(FIXTURES, "farpahc-v0.1", "psd", "1936.ntjohn.rel-bib.psd"), File.join(top, "psd"))
      FileUtils.cp(File.join(FIXTURES, "farpahc-v0.1", "info", "1936.ntjohn.rel-bib.info"), File.join(top, "info"))
      FileUtils.cp(File.join(FIXTURES, "farpahc-v0.1", "README"), top)
      FileUtils.mkdir_p(File.join(staging, "__MACOSX", "farpahc-v0.1"))
      File.write(File.join(staging, "__MACOSX", "farpahc-v0.1", "._README"), "x")
      zip = File.join(staging, "release.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "farpahc-v0.1", "__MACOSX", chdir: staging)
      File.binread(zip)
    end
  end
end
