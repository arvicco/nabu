# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "digest"

# igntp-coptic — Coptic NT manuscripts in eData records 1042 (Sahidic John),
# 1271 (Galatians), 1272 (Ephesians), 1273 (whole Pauline manuscripts).
# Fixture ground truth (retrieved 2026-12-26, test/fixtures/igntp-coptic/
# README.md): sa 452 (John) whole; ly 3's Galatians whole (the Lycopolitan
# witness, a CC BY-SA header) beside its whole-manuscript file (Galatians
# only — so every book it holds is served per book); sa 16L's Ephesians
# whole (a lectionary); sa 507's Ephesians and whole-manuscript file
# trimmed (its Philippians becomes a document, its Ephesians is served by
# the per-book file).
class IgntpCopticTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "igntp-coptic"
  ADAPTER = Nabu::Adapters::IgntpCoptic
  FIXTURES = File.expand_path("../fixtures/igntp-coptic", __dir__)
  URN = "urn:nabu:igntp-coptic:"

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = SLUG

  def adapter(**knobs) = ADAPTER.new(**knobs)

  def document(tail)
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{tail}" }
    refute_nil ref, "no ref for #{tail}"
    adapter.parse(ref)
  end

  def tails(doc) = doc.passages.map { |p| p.urn.delete_prefix("#{doc.urn}:") }

  # --- manifest + registration -----------------------------------------------

  def test_manifest_is_attribution_naming_both_header_licences
    manifest = ADAPTER.manifest
    assert_equal [SLUG, "attribution", "ntvmr-tei"], [manifest.id, manifest.license_class, manifest.parser_family]
    assert_match(/Licensed under a Creative Commons Attribution 4\.0 International License \(CC BY 4\.0\)/,
                 manifest.license)
    assert_match(%r{Attribution-ShareAlike 4\.0 International License" \(https://creativecommons\.org/licenses/by-sa/4\.0/\)},
                 manifest.license)
    %w[Förster Strutwolf 00001042 00001271 00001272 00001273].each { |part| assert_includes manifest.credit, part }
  end

  def test_registered_and_wired_after_the_first_sync
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry.each_source.find { |source| source.slug == SLUG }
    refute_nil entry
    assert entry.wired
  end

  # --- discover ----------------------------------------------------------------

  def test_discover_mints_one_document_per_manuscript_and_book
    ids = adapter.discover(FIXTURES).map(&:id).sort
    assert_equal %w[eph:sa16l eph:sa507 gal:ly3 john:sa452 phil:sa507].map { |tail| "#{URN}#{tail}" }, ids
  end

  def test_a_whole_manuscripts_book_served_per_book_is_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal [2, 0], [skips.skipped_by_rule, skips.unrecognized]
    assert_equal ["paul/ly3.xml: gal — served by its per-book file; skipped by rule",
                  "paul/sa507.xml: eph — served by its per-book file; skipped by rule"], skips.notes.sort
  end

  def test_without_its_per_book_file_the_whole_manuscript_serves_the_book
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "paul"))
      FileUtils.cp(File.join(FIXTURES, "paul", "sa507.xml"), File.join(dir, "paul"))
      assert_equal %w[eph:sa507 phil:sa507].map { |tail| "#{URN}#{tail}" }, adapter.discover(dir).map(&:id).sort
      doc = adapter.parse(adapter.discover(dir).find { |r| r.id.end_with?("eph:sa507") })
      assert_equal %w[eph.2.15 eph.2.16], tails(doc), "only its own book's verses"
      assert_equal "https://edata.bham.ac.uk/1273/", doc.metadata["record"]
      assert doc.metadata["whole_manuscript_file"]
    end
  end

  def test_stray_files_are_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "john"))
      File.write(File.join(dir, "john", "coptic.xsl"), "")
      File.write(File.join(dir, "Galatians-synopsis.xml"), "")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_includes skips.notes, "Galatians-synopsis.xml: non-corpus file"
    end
  end

  # --- parse -------------------------------------------------------------------

  def test_a_sahidic_john_manuscript
    doc = document("john:sa452")
    assert_equal "sa 452, John", doc.title, "the John headers name no holding"
    assert_equal "cop", doc.language
    meta = doc.metadata
    assert_equal ["sa 452", "Sahidic", "john", "https://edata.bham.ac.uk/1042/"],
                 meta.values_at("siglum", "dialect", "book", "record")
    assert_equal({ "dialect" => { "values" => ["Sahidic"] } }, meta["facets"])
    assert_match(/\ALicensed under a Creative Commons Attribution 4\.0/, meta["license_statement"])
    assert_equal %w[john.1.1], tails(doc)
    assert_equal "JOHN 1.1", doc.passages.first.annotations["tokens"].first["citation_part"]
  end

  def test_the_lycopolitan_witness_and_its_share_alike_header
    doc = document("gal:ly3")
    assert_equal "ly 3, Galatians (Ann Arbor/Mich., University Library, P. Mich. Inv. No. 3535)", doc.title
    assert_equal %w[Lycopolitan gal], doc.metadata.values_at("dialect", "book")
    assert_match(/Attribution-ShareAlike 4\.0 International License/, doc.metadata["license_statement"])
    assert_equal "(C) 2025 Akademie der Wissenschaften zu Göttingen Digitale Gesamtedition und Übersetzung des " \
                 "koptisch-sahidischen Alten Testaments", doc.metadata["copyright"]
    assert_nil doc.license_override
    assert_equal "gal.5.11", tails(doc).first
  end

  def test_a_lectionary_is_flagged
    doc = document("eph:sa16l")
    assert_equal ["sa 16L", true], doc.metadata.values_at("siglum", "lectionary")
    assert doc.title.start_with?("sa 16L, Ephesians (Vatican City, Biblioteca Apostolica Vaticana")
  end

  def test_a_whole_manuscript_file_yields_its_other_books
    doc = document("phil:sa507")
    assert_equal %w[phil.3.4 phil.3.5], tails(doc)
    assert_equal "PHIL 3.4", doc.passages.first.annotations["tokens"].first["citation_part"]
    assert_equal "https://edata.bham.ac.uk/1273/", doc.metadata["record"]
  end

  def test_a_header_naming_another_manuscript_is_refused
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "john"))
      FileUtils.cp(File.join(FIXTURES, "john", "04_sa452.xml"), File.join(dir, "john", "04_sa296.xml"))
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
      assert_match(/names "sa452", the file name sa296/, error.message)
    end
  end

  # --- fetch -------------------------------------------------------------------

  def test_a_files_deposit_installs_each_pinned_file_under_its_book
    bytes = File.binread(File.join(FIXTURES, "gal", "NT_COP_ly3_Gal.xml"))
    url = "https://edata.bham.ac.uk/1271/55/NT_COP_ly3_Gal.xml"
    deposit = ADAPTER::DEPOSITS[1].with(files: [{ url: url, sha256: Digest::SHA256.hexdigest(bytes),
                                                  path: "gal/NT_COP_ly3_Gal.xml" }])
    stub_request(:get, url).to_return(status: 200, body: bytes)
    Dir.mktmpdir do |workdir|
      assert_match(/gal: 1 files, each sha256 pin verified/, adapter(deposits: [deposit]).fetch(workdir).notes)
      assert_equal %w[.igntp-coptic-fetch-gal.json gal], Dir.children(workdir).sort
      assert_equal ["#{URN}gal:ly3"], adapter.discover(workdir).map(&:id)
    end
  end

  def test_a_file_missing_its_pin_writes_nothing
    url = "https://edata.bham.ac.uk/1271/55/NT_COP_ly3_Gal.xml"
    deposit = ADAPTER::DEPOSITS[1].with(files: [{ url: url, sha256: "0" * 64, path: "gal/NT_COP_ly3_Gal.xml" }])
    stub_request(:get, url).to_return(status: 200, body: "<TEI/>")
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter(deposits: [deposit]).fetch(workdir) }
      assert_match(/NT_COP_ly3_Gal\.xml misses the sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  def test_the_declared_deposits_match_the_records
    john, gal, eph, paul = ADAPTER::DEPOSITS
    assert_equal ["sahidic-john-transcriptions", "04_*.xml", 150], [john.zip_top, john.member_glob, john.member_count]
    assert_equal [16, 16, 13], [gal.files.size, eph.files.size, paul.files.size]
    assert_equal "https://edata.bham.ac.uk/1273/13/sa4.xml", paul.files.find { |f| f[:path] == "paul/sa4.xml" }[:url]
    assert_equal 4, ADAPTER.http_probe_targets.size
  end
end
