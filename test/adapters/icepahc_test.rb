# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The native IcePaHC adapter: the Icelandic Parsed Historical Corpus,
# release 2024.03 (one pinned zip). Fixtures are four real texts trimmed
# tree-by-tree (test/fixtures/icepahc/README.md) — one per Icelandic stage
# plus the 1350 stage seam — with their info records, the release README
# and licence, and one pinned specimen each of the two rejected grains
# (tagged/, txt/). Fetch runs against a WebMock stub of the release URL
# with the sha pin overridden to the stub zip's own sha.
class IcepahcTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("icepahc")
  ZIP_URL = "https://github.com/antonkarl/icecorpus/raw/master/release/icepahc-v2024.03.zip"

  DOC_URNS = %w[
    urn:nabu:icepahc:1150.firstgrammar.sci-lin
    urn:nabu:icepahc:1350.finnbogi.nar-sag
    urn:nabu:icepahc:1480.jarlmann.nar-sag
    urn:nabu:icepahc:2008.mamma.nar-fic
  ].freeze

  def conformance_adapter
    Nabu::Adapters::Icepahc.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "icepahc"
  end

  # --- manifest -----------------------------------------------------------------

  def test_manifest_carries_the_release_licence_verbatim
    manifest = Nabu::Adapters::Icepahc.manifest
    assert_equal "icepahc", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "penn-psd", manifest.parser_family
    assert_includes manifest.license, "under the terms of the Creative Commons Attribution International " \
                                      "Public License (CC BY), either version 4.0 of the License, or (at " \
                                      "your option) any later version."
  end

  def test_the_pin_is_the_release_zip
    assert_equal "fa58fc815767d5b6bb35062df38bd0118c65d07bd21fe3a3f6404933e7e7b454",
                 Nabu::Adapters::Icepahc::RELEASE_SHA256
    assert_equal ZIP_URL, Nabu::Adapters::Icepahc::ZIP_URL
  end

  # --- discover: grains -----------------------------------------------------------

  def test_discover_mints_one_document_per_psd_text
    assert_equal DOC_URNS, Nabu::Adapters::Icepahc.new.discover(FIXTURES).map(&:id)
  end

  def test_the_tagged_and_txt_views_are_skipped_by_rule_never_dropped_silently
    skips = Nabu::Adapters::Icepahc.new.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.start_with?("tagged/1150.firstgrammar.sci-lin.tagged: ") })
    assert(skips.notes.any? { |n| n.start_with?("txt/1150.firstgrammar.sci-lin.txt: ") })
  end

  def test_an_unexpected_file_is_unrecognized_and_an_orphan_info_is_noted
    with_copy do |dir|
      File.write(File.join(dir, "psd", "notes.psd"), "x")
      FileUtils.cp(File.join(dir, "info", "2008.mamma.nar-fic.info"), File.join(dir, "info", "1999.stray.nar-fic.info"))
      FileUtils.mkdir_p(File.join(dir, "xml"))
      File.write(File.join(dir, "xml", "a.xml"), "x")
      skips = Nabu::Adapters::Icepahc.new.discovery_skips(dir)
      assert_equal 3, skips.unrecognized
      assert_includes skips.notes, "psd/notes.psd: not a <year>.<text>.<genre>.psd file — unrecognized, review"
      assert_includes skips.notes, "info/1999.stray.nar-fic.info: an info record without its psd text — " \
                                   "unrecognized, review"
      assert_includes skips.notes, "xml/a.xml: not a release grain — unrecognized, review"
      assert_equal DOC_URNS, Nabu::Adapters::Icepahc.new.discover(dir).map(&:id)
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::Icepahc.new.discover(dir).to_a
      assert_equal 0, Nabu::Adapters::Icepahc.new.discovery_skips(dir).skipped_by_rule
    end
  end

  # --- parse ---------------------------------------------------------------------

  def test_passage_counts_one_per_identified_tree
    counts = DOC_URNS.to_h { |urn| [urn, parse(urn).size] }
    assert_equal({ DOC_URNS[0] => 7, DOC_URNS[1] => 5, DOC_URNS[2] => 5, DOC_URNS[3] => 7 }, counts)
  end

  def test_passage_urns_are_the_tree_id_tails
    assert_equal "urn:nabu:icepahc:1350.finnbogi.nar-sag:625.1", parse(DOC_URNS[1]).first.urn
    assert_equal "urn:nabu:icepahc:2008.mamma.nar-fic:1747", parse(DOC_URNS[3]).passages.last.urn
  end

  def test_a_known_icelandic_snippet_keeps_thorn_eth_and_ash_in_nfc
    text = parse(DOC_URNS[0]).first.text
    assert text.start_with?("Í flestum löndum setja menn á bækur annað tveggja þann fróðleik")
    assert_equal text.unicode_normalize(:nfc), text
    finnbogi = parse(DOC_URNS[1])
    assert_equal "Ásbjörn hét maður.", finnbogi.first.text
    assert_equal "Þar bjó þá Drauma-Finni son Þorgeirs.", finnbogi.passages.last.text
    assert(parse(DOC_URNS[0]).any? { |p| p.text.include?("æ") })
    assert(parse(DOC_URNS[0]).any? { |p| p.text.include?("ð") })
  end

  def test_tokens_carry_the_gold_lemma_and_the_case
    tokens = parse(DOC_URNS[1]).first.annotations.fetch("tokens")
    assert_includes tokens, { "form" => "hét", "lemma" => "heita", "pos" => "VBDI" }
    assert_includes tokens, { "form" => "maður", "lemma" => "maður", "pos" => "N", "morph" => "N" }
  end

  def test_the_tree_id_rides_verbatim_as_the_ud_x_id_join_key
    assert_equal "1350.FINNBOGI.NAR-SAG,625.1", parse(DOC_URNS[1]).first.annotations.fetch("id")
  end

  def test_document_metadata_mines_the_info_record_and_the_file_name
    document = parse(DOC_URNS[1])
    assert_equal "isl", document.language
    assert_equal "Finnboga saga ramma", document.title
    meta = document.metadata
    assert_equal({ "not_before" => 1350, "not_after" => 1350, "raw" => "1350 (file name)" }, meta["date"])
    assert_equal 1350, meta["year"]
    assert_equal "1330-1370", meta["date_record"]
    assert_equal "nar-sag", meta["genre_code"]
    assert_equal "Narrative-Saga", meta["genre"]
    assert_equal "Unknown", meta["author"]
    assert_equal "finnbogi", meta["text_id"]
    assert_equal 23_040, meta["words"]
    assert_equal "The whole text, pp. 625-673.", meta["sample"]
    assert_equal "1985. Íslendinga sögur. Vol. I. Edited by Jón Torfason, Sverrir Tómasson and Örnólfur " \
                 "Thorsson. Following Hugo Gering's edition from 1879.", meta["edition"]
    assert_equal "psd/1350.finnbogi.nar-sag.psd", meta["file"]
  end

  def test_the_info_records_bom_and_crlf_are_upstream_noise_not_text
    finnbogi = parse(DOC_URNS[1]).metadata
    refute finnbogi.values.grep(String).any? { |v| v.include?("﻿") }, "the BOM-led info record"
    jarlmann = parse(DOC_URNS[2])
    assert_equal "Jarlmanns saga og Hermanns", jarlmann.title, "the CRLF info record"
    assert_equal "1475-1500", jarlmann.metadata["date_record"]
    assert_equal "1963. Agnete Loth (ed.): Late Medieval Icelandic Romances III. Munksgaard, Copenhagen.",
                 jarlmann.metadata["edition"]
  end

  def test_modern_authors_and_the_unidentified_tree_are_recorded
    meta = parse(DOC_URNS[3]).metadata
    assert_equal "Guðmundur Andri Thorsson", meta["author"]
    assert_equal "1957", meta["author_birthdate"]
    assert_equal [{ "sequence" => 6, "after" => "2008.MAMMA.NAR-FIC,.1745", "text" => "sofandi." }],
                 meta["unidentified_trees"]
  end

  def test_a_text_without_its_info_record_still_dates_from_its_file_name
    with_copy do |dir|
      File.delete(File.join(dir, "info", "1480.jarlmann.nar-sag.info"))
      adapter = Nabu::Adapters::Icepahc.new
      document = adapter.parse(adapter.discover(dir).find { |r| r.id == DOC_URNS[2] })
      assert_equal "1480.jarlmann.nar-sag", document.title
      assert_equal 1480, document.metadata.dig("date", "not_before")
      refute document.metadata.key?("date_record")
    end
  end

  def test_the_info_reader_folds_continuation_lines
    record = Nabu::Adapters::Icepahc.info_record("Author:\tA\nEdition:\tline one\n\t\tline two\n\nDate:\t1400\n")
    assert_equal({ "Author" => "A", "Edition" => "line one line two", "Date" => "1400" }, record)
  end

  def test_idempotent_two_parses_are_identical
    first = parse(DOC_URNS[3])
    second = parse(DOC_URNS[3])
    view = ->(document) { document.map { |p| [p.urn, p.text, p.annotations] } }
    assert_equal view.call(first), view.call(second)
    assert_equal first.metadata, second.metadata
  end

  # --- store: idempotent double-load -----------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "icepahc", name: "IcePaHC", adapter_class: "Nabu::Adapters::Icepahc",
                                        license_class: "attribution")
    adapter = Nabu::Adapters::Icepahc.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 4, first.added
    assert_equal 0, first.errored
    assert_equal 24, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 4, second.skipped, "a byte-identical reload skips every document"
    assert_equal 24, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry ------------------------------------------------------------------

  def test_registry_resolves_icepahc_unwired_with_the_manifest
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["icepahc"]
    refute_nil entry, "icepahc must be registered in config/sources/"
    assert_equal Nabu::Adapters::Icepahc, entry.adapter_class
    assert_equal Nabu::Adapters::Icepahc.manifest, entry.manifest
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired stays false until the first real sync is verified"
  end

  # --- fetch ---------------------------------------------------------------------

  def test_fetch_downloads_verifies_the_pin_and_unpacks_the_release_directory
    body = zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = Nabu::Adapters::Icepahc.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.exist?(File.join(dir, "psd", "2008.mamma.nar-fic.psd")), "the release top dir maps onto the workdir"
      assert_equal [DOC_URNS[3]], adapter.discover(dir).map(&:id)
      assert_equal 0, adapter.discovery_skips(dir).unrecognized, "the fetch state file is not a grain"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::Icepahc.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.children(dir), "a failed pin never touches the tree"
    end
  end

  private

  def parse(urn)
    adapter = Nabu::Adapters::Icepahc.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == urn })
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # A real-fixture zip shaped like the release: one top directory
  # (icepahc-v2024.03/) holding one text's psd + info and the licence.
  def zip_body
    Dir.mktmpdir do |staging|
      top = File.join(staging, "icepahc-v2024.03")
      %w[psd info].each { |dir| FileUtils.mkdir_p(File.join(top, dir)) }
      FileUtils.cp(File.join(FIXTURES, "psd", "2008.mamma.nar-fic.psd"), File.join(top, "psd"))
      FileUtils.cp(File.join(FIXTURES, "info", "2008.mamma.nar-fic.info"), File.join(top, "info"))
      FileUtils.cp(File.join(FIXTURES, "cc-by-4.0.txt"), top)
      FileUtils.cp(File.join(FIXTURES, "README"), top)
      zip = File.join(staging, "release.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "icepahc-v2024.03", chdir: staging)
      File.binread(zip)
    end
  end
end
