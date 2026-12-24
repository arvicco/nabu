# frozen_string_literal: true

require "test_helper"
require "digest"
require "fileutils"
require "tmpdir"

# Nabu::Adapters::LinearAAccounting — Goi's accounting edition of the Linear
# A administrative documents (Zenodo record 25114361, CC BY 4.0), one
# document per record. Runs against a trim of the real unpacked zip (six
# records with every row hanging off them — README.md). Includes the shared
# AdapterConformance suite.
class LinearAAccountingTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("linear-a-accounting")
  ADAPTER = Nabu::Adapters::LinearAAccounting
  URN = "urn:nabu:linear-a-accounting:"
  DOC_IDS = %w[HT105 HT13 HT94 HTWa1019 KH7 PH(?)31].freeze

  def conformance_adapter = ADAPTER.new

  def conformance_workdir = FIXTURES

  def conformance_expected_source_id = "linear-a-accounting"

  def documents
    @documents ||= ADAPTER.new.then do |adapter|
      adapter.discover(FIXTURES).to_h { |ref| [ref.id, adapter.parse(ref)] }
    end
  end

  def test_manifest_is_cc_by_attribution_with_the_record
    manifest = ADAPTER.manifest
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "cc-by-4.0"
    assert_includes File.read(File.join(FIXTURES, "README.upstream.md")),
                    "Licence: [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) for our tables, counts " \
                    "and paraphrases, **except** the folder `sigla_cc-by-nc-sa/`"
    assert_match(/Goi/, manifest.credit)
  end

  def test_registry_row_is_wired_manual_on_the_epigraphy_axis
    entry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))["linear-a-accounting"]
    refute_nil entry
    assert entry.wired, "wired after the verified first sync"
    assert_equal "manual", entry.sync_policy
    assert_instance_of ADAPTER, entry.build_adapter
  end

  def test_discover_mints_one_document_per_record_in_file_order
    assert_equal DOC_IDS.sort, ADAPTER.new.discover(FIXTURES).map { |ref| ref.id.delete_prefix(URN) }.sort
  end

  def test_discover_yields_nothing_before_the_first_fetch
    Dir.mktmpdir { |dir| assert_empty ADAPTER.new.discover(dir).to_a }
  end

  def test_the_summary_passage_is_the_accounting_paraphrase_verbatim
    document = documents.fetch("#{URN}HT13")
    assert_equal "eng", document.language
    summary = document.passages.first
    assert_equal "#{URN}HT13:summary", summary.urn
    assert summary.text.start_with?("Wine (VIN); KU-RO total, TE; 6 entries; KU-RO 130 1/2 vs sum 131 (+1/2;")
    assert_equal "HT 13 — accounting record", document.title
  end

  def test_each_claim_is_a_passage_with_its_author_page_and_reference
    document = documents.fetch("#{URN}HT13")
    claims = document.passages.drop(1)
    assert_equal 8, claims.size, "claims.csv carries eight rows for HT13"
    assert_equal "#{URN}HT13:claim-1", claims.first.urn
    claims.each { |claim| assert claim.annotations["author"], "#{claim.urn}: the claim names its author" }
    # The Italian working paraphrase rides where upstream has one: the 157
    # claims read from Hogan's and Gurdzhi's machine layers carry none.
    machine, read = claims.partition { |claim| claim.annotations["author"].match?(/\A(Hogan|Gurdzhi)\z/) }
    assert(read.all? { |claim| claim.annotations["paraphrase_it"] })
    assert(machine.none? { |claim| claim.annotations.key?("paraphrase_it") })
    montecchi = claims.find { |claim| claim.annotations["short_ref"] == "Montecchi 2009" }
    refute_nil montecchi
    assert_match(/Montecchi/, montecchi.annotations["full_ref"])
  end

  def test_the_edition_readings_ride_the_metadata_verbatim
    meta = documents.fetch("#{URN}HT94").metadata
    assert_equal "HT 94", meta["gorila_siglum"]
    assert_equal "HT94a;HT94b", meta["faces"]
    assert_equal "VIR+[?]; VIR+*313b; CYP; NI", meta["commodities"]
    assert_equal "KU-RO; KI-RO", meta["operators"]
    assert_equal "LMIB", meta["context"], "the tablet's phase, carried raw (class note: not the record's date)"
    totals = meta.fetch("totals")
    assert_equal(%w[HT94a HT94b], totals.map { |total| total["face"] })
    assert_equal "110", totals.first["total_Younger"]
    refute meta.key?("accounting_paraphrase_en"), "the paraphrase is the passage, not metadata"
    refute meta.key?("date")
    refute meta.key?("place")
  end

  def test_words_mentions_and_contested_readings_ride_their_document
    meta = documents.fetch("#{URN}KH7").metadata
    assert(meta.fetch("words").all? { |word| word.key?("transliteration") && word.key?("is_fragment") })
    assert(meta.fetch("contested").any? { |row| row["issue_id"] == "B_value" })
    refute documents.fetch("#{URN}HTWa1019").metadata.key?("totals"), "a nodule with no entries has no totals"
  end

  def test_the_rejected_grains_are_skipped_by_rule_and_named
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule, "out-of-scope claims, the SigLA-licensed folder, the scripts (trim)"
    notes = skips.notes.join("\n")
    assert_match(%r{data/claims_out_of_scope\.csv \(1 claims\)}, notes)
    assert_match(/CC BY-NC-SA/, notes)
  end

  def test_fetch_unpacks_the_pinned_zip_into_the_workdir
    body = edition_zip
    stub_request(:get, ADAPTER::URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = ADAPTER.new(sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.file?(File.join(dir, "data", "documents.csv")), "the top folder maps onto the workdir"
      assert_equal DOC_IDS.size, ADAPTER.new.discover(dir).count
    end
  end

  def test_fetch_refuses_a_zip_that_misses_the_pin
    stub_request(:get, ADAPTER::URL).to_return(status: 200, body: edition_zip)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
      assert_match(/misses its sha256 pin/, error.message)
      refute File.exist?(File.join(dir, "data"))
    end
  end

  private

  def edition_zip
    Dir.mktmpdir("linear-a-zip") do |dir|
      top = File.join(dir, "linear-a-accounting-edition-v0.3")
      FileUtils.cp_r(FIXTURES, top)
      FileUtils.rm_f(File.join(top, "manifest.yml"))
      Nabu::Shell.run("zip", "-q", "-r", File.join(dir, "e.zip"), "linear-a-accounting-edition-v0.3", chdir: dir)
      File.binread(File.join(dir, "e.zip"))
    end
  end
end
