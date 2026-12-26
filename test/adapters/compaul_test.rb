# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "digest"

# COMPAUL — the Old Latin witnesses of Romans, 1–2 Corinthians and Galatians
# (eData records 209–212). Fixture ground truth (retrieved 2026-12-26,
# test/fixtures/compaul/README.md): VL 84 (a lectionary of lections out of
# order, rubricated lection titles), VL 271, VL 73 and VL 31 whole; VL 75
# (the Claromontanus, a Greek-Latin bilingual: its GA partner 06) and
# Ambrosiaster (a commentary: the edition's reading, its apparatus as
# variants, an incipit div) trimmed; and the rejected grain, the Stuttgart
# Vulgate base text, trimmed (its header licenses it CC BY).
class CompaulTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "compaul"
  ADAPTER = Nabu::Adapters::Compaul
  FIXTURES = File.expand_path("../fixtures/compaul", __dir__)
  URN = "urn:nabu:compaul:"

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

  def test_manifest_is_cc_by_attribution_and_credits_compaul
    manifest = ADAPTER.manifest
    assert_equal [SLUG, "attribution", "ntvmr-tei"], [manifest.id, manifest.license_class, manifest.parser_family]
    assert_match(%r{Licence: Creative Commons: Attribution 4\.0", https://creativecommons\.org/licenses/by/4\.0},
                 manifest.license)
    assert_match(/an indication is given of any changes made/, manifest.license)
    assert_includes manifest.credit, "COMPAUL"
    %w[209 210 211 212].each { |record| assert_includes manifest.credit, "edata.bham.00000#{record}" }
  end

  def test_registered_and_wired_after_the_first_sync
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry.each_source.find { |source| source.slug == SLUG }
    refute_nil entry
    assert entry.wired
  end

  # --- discover ----------------------------------------------------------------

  def test_discover_mints_one_document_per_witness_and_letter
    ids = adapter.discover(FIXTURES).map(&:id).sort
    assert_equal %w[1cor:vl73 2cor:vl31 gal:amst gal:vl75 gal:vl84 rom:vl271].map { |tail| "#{URN}#{tail}" }, ids
  end

  def test_the_vulgate_base_text_is_skipped_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
    assert_match(%r{\Agal/09_basetext\.xml: the Stuttgart Vulgate base text — an edition}, skips.notes.first)
  end

  def test_a_file_of_another_letter_or_a_stray_file_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "rom"))
      FileUtils.cp(File.join(FIXTURES, "gal", "09_VL84.xml"), File.join(dir, "rom"))
      File.write(File.join(dir, "COMPAUL.xsl"), "")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert_includes skips.notes, "COMPAUL.xsl: non-corpus file"
    end
  end

  # --- parse -------------------------------------------------------------------

  def test_a_manuscript_is_titled_by_its_header_with_its_holding
    doc = document("gal:vl75")
    assert_equal "Galatians in VL 75 (Codex Claromontanus) (Paris, Bibliothèque nationale de France, grec 107)",
                 doc.title
    assert_equal "lat", doc.language
    meta = doc.metadata
    assert_equal %w[VL75 75 manuscript gal 06], meta.values_at("siglum", "vl", "category", "book", "ga_partner")
    assert_equal({ "category" => { "values" => ["manuscript"] } }, meta["facets"])
    assert_equal %w[https://edata.bham.ac.uk/212/ 10.25500/edata.bham.00000212], meta.values_at("record", "doi")
    assert_match(/\ALicensed under a Creative Commons Attribution 4\.0 International/, meta["license_statement"])
    assert_nil doc.license_override
    first = doc.passages.first
    assert first.text.start_with?("Paulus apostolus non ab hominibus neque per hominem sed per ihm xpm")
    assert_equal "GAL 1.1", first.annotations["tokens"].first["citation_part"]
  end

  def test_a_commentary_reads_the_editions_text_and_its_incipit
    doc = document("gal:amst")
    assert_equal "Galatians in the commentary of 'Ambrosiaster'", doc.title
    assert_equal %w[commentary AMst], doc.metadata.values_at("category", "siglum")
    assert_nil doc.metadata["vl"]
    assert_equal %w[gal.incipit gal.1.1 gal.1.2], tails(doc), "the incipit div keys its n-less ab"
    assert_equal "AD GALATAS", doc.passages.first.text
    verse2 = doc.passages.last
    assert verse2.text.start_with?("et qui mecum sunt omnes fratres ecclesiae galatiae"), "the editorial reading"
    readings = verse2.annotations["corrections"].first["readings"]
    assert_equal([%w[ed editorial omnes], ["var", "variant", ""]],
                 readings.map { |r| r.values_at("hand", "type", "reading") })
  end

  def test_a_lectionary_keeps_its_lections_in_manuscript_order
    doc = document("gal:vl84")
    assert_equal %w[gal.4.1 gal.2.9 gal.6.7 gal.3.27 gal.4.12 gal.3.11], tails(doc)
    assert_equal "Dico autem quamdio heres", doc.passages.first.text, "the rubricated lection title (fw) drops"
    assert_equal "Vatican City", doc.metadata["settlement"]
  end

  def test_each_letter_files_under_its_own_record
    assert_equal "https://edata.bham.ac.uk/209/", document("rom:vl271").metadata["record"]
    assert_equal "1 Corinthians in VL 73 (London, British Library, Add. MS 30846)", document("1cor:vl73").title
    assert_equal "ROM 8.22", document("rom:vl271").passages.first.annotations["tokens"].first["citation_part"]
  end

  def test_a_header_naming_another_witness_is_refused
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "gal"))
      FileUtils.cp(File.join(FIXTURES, "gal", "09_VL84.xml"), File.join(dir, "gal", "09_VL85.xml"))
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).first) }
      assert_match(/names "84", the file name VL85/, error.message)
    end
  end

  # --- fetch -------------------------------------------------------------------

  def test_fetch_unpacks_the_transcriptions_and_skips_the_mac_forks
    body, sha = zip
    deposit = ADAPTER::DEPOSITS.last.with(zip_sha256: sha, member_count: 4)
    stub_request(:get, deposit.zip_url).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      report = adapter(deposits: [deposit]).fetch(workdir)
      assert_match(%r{gal: zip sha256 pin verified; 4 transcriptions unpacked into gal/}, report.notes)
      assert_equal %w[.compaul-fetch-gal.json gal], Dir.children(workdir).sort, "no __MACOSX/"
      assert_equal 4, Dir.children(File.join(workdir, "gal")).size
      WebMock.reset!
      assert_match(/gal: held deposit reused/, adapter(deposits: [deposit]).fetch(workdir).notes)
    end
  end

  def test_the_declared_deposits_match_the_records
    assert_equal %w[rom 1cor 2cor gal], ADAPTER::DEPOSITS.map(&:id)
    assert_equal [33, 28, 28, 28], ADAPTER::DEPOSITS.map(&:member_count)
    assert_equal "https://edata.bham.ac.uk/210/1/1Corinthians.zip", ADAPTER::DEPOSITS[1].zip_url
    assert_equal 4, ADAPTER.http_probe_targets.size
  end

  private

  # The Galatians zip's shape in miniature: the fixture files at the root
  # beside __MACOSX AppleDouble forks → [body, sha256].
  def zip
    @zip ||= Dir.mktmpdir do |tmp|
      stage = File.join(tmp, "stage")
      FileUtils.mkdir_p(File.join(stage, "__MACOSX"))
      FileUtils.cp(Dir.glob(File.join(FIXTURES, "gal", "*.xml")), stage)
      File.write(File.join(stage, "__MACOSX", "._09_VL84.xml"), "")
      archive = File.join(tmp, "deposit.zip")
      Dir.chdir(stage) { Nabu::Shell.run("zip", "-qr", archive, ".") }
      body = File.binread(archive)
      [body, Digest::SHA256.hexdigest(body)]
    end
  end
end
