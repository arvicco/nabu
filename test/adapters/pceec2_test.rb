# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# The PCEEC2 adapter: the Parsed Corpus of Early English Correspondence,
# second edition (one pinned LLDS zip). Fixtures are ten real letters from
# seven collections under test/fixtures/pceec2/tree/ (README.md there) —
# Middle English (signet 1417, stonor 1482) and Early Modern (bacon 1569,
# cliffo 1530s, henslo 1600s, more 1534, plumpto 1501) — with the trimmed
# associated information file, the repo's README and LICENSE, and one
# pinned specimen each of the rejected .psd and documentation grains. Fetch
# runs against a WebMock stub of the bitstream with the pin overridden to
# the stub zip's own sha.
class Pceec2Test < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("pceec2"), "tree")
  ADAPTER = Nabu::Adapters::Pceec2
  ZIP_URL = "https://llds.ling-phil.ox.ac.uk/llds/xmlui/bitstream/handle/20.500.14106/2589/" \
            "pceec2-main.zip?sequence=3&isAllowed=y"

  LETTERS = %w[bacon_001 bacon_002 cliffo_053 henslo_001 henslo_002 henslo_003 more_033 plumpto_074
               signet_003 stonor_119].freeze
  DOC_URNS = LETTERS.map { |letter| "urn:nabu:pceec2:#{letter}" }.freeze

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "pceec2"

  # --- manifest -------------------------------------------------------------------

  def test_manifest_follows_the_llds_record_and_records_the_conflicting_zip_licence
    manifest = ADAPTER.manifest
    assert_equal "pceec2", manifest.id
    assert_equal "nc", manifest.license_class
    assert_equal "penn-psd", manifest.parser_family
    assert_includes manifest.license, "Creative Commons - Attribution-NonCommercial-ShareAlike 4.0 International " \
                                      "(CC BY-NC-SA 4.0)"
    assert_includes manifest.license, ADAPTER::ZIP_STATEMENT
    licence = File.read(File.join(FIXTURES, "LICENSE.rst")).gsub(/\s+/, " ")
    assert_includes licence, ADAPTER::ZIP_STATEMENT, "the zip's statement is LICENSE.rst verbatim"
  end

  def test_the_pin_is_the_version_1_1_zip
    assert_equal "1b86a3b1670291df7a4b8b827aeaa51abfb5b907fad0145d4d26ff4977dd8e66", ADAPTER::ZIP_SHA256
    assert_equal ZIP_URL, ADAPTER::ZIP_URL
  end

  # --- discover: grains -------------------------------------------------------------

  def test_discover_mints_one_document_per_letter
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal DOC_URNS, refs.map(&:id)
    henslo = refs.select { |r| r.metadata.fetch("collection") == "henslo" }
    assert_equal(%w[HENSLO_001 HENSLO_002 HENSLO_003], henslo.map { |r| r.metadata.fetch("letter") })
    assert_equal ["data/lemmatized/henslo.lem"], henslo.map { |r| r.metadata.fetch("file") }.uniq
  end

  def test_the_psd_view_and_the_documentation_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 5, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |n| n.start_with?("data/parsed/henslo.psd: the unlemmatized parse") })
    assert(skips.notes.any? { |n| n.start_with?("docs/metadata.html: the corpus documentation") })
    assert(skips.notes.any? { |n| n.start_with?("README.rst: ") })
    refute(skips.notes.any? { |n| n.start_with?("data/aif_") }, "the CSV is mined, not skipped")
  end

  def test_housekeeping_dot_files_skip_by_rule_and_strays_are_unrecognized
    with_copy do |dir|
      # The release's .gitattributes/.gitignore/.DS_Store cannot be pinned in
      # this repo's tree (they would act on it): stand-ins.
      %w[.gitattributes .gitignore .DS_Store data/.DS_Store docs/.DS_Store].each do |rel|
        File.write(File.join(dir, rel), "x")
      end
      File.write(File.join(dir, "data", "notes.txt"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 10, skips.skipped_by_rule
      assert_equal 1, skips.unrecognized
      assert_includes skips.notes, "docs/.DS_Store: Finder litter"
      assert_includes skips.notes, "data/notes.txt: not a corpus file — unrecognized, review"
      assert_equal DOC_URNS, ADAPTER.new.discover(dir).map(&:id)
    end
  end

  def test_an_unfetched_workdir_discovers_nothing
    Dir.mktmpdir do |dir|
      assert_empty ADAPTER.new.discover(dir).to_a
      assert_equal 0, ADAPTER.new.discovery_skips(dir).skipped_by_rule
    end
  end

  # --- parse ------------------------------------------------------------------------

  def test_passage_counts_one_per_tree_of_the_letter
    counts = LETTERS.zip(DOC_URNS).to_h { |letter, urn| [letter, parse(urn).size] }
    assert_equal({ "bacon_001" => 18, "bacon_002" => 21, "cliffo_053" => 7, "henslo_001" => 21, "henslo_002" => 8,
                   "henslo_003" => 9, "more_033" => 13, "plumpto_074" => 17, "signet_003" => 3,
                   "stonor_119" => 4 }, counts)
  end

  def test_passage_urns_are_the_tree_id_after_the_collection
    assert_equal "urn:nabu:pceec2:henslo_001:F83.16", parse(DOC_URNS[3]).first.urn
    assert_equal "urn:nabu:pceec2:bacon_001:I,7.17", parse(DOC_URNS[0]).first.urn
    assert_equal "urn:nabu:pceec2:stonor_119:II,148.3705", parse(DOC_URNS[9]).first.urn
    assert_equal "HENSLO,F83.16", parse(DOC_URNS[3]).first.annotations.fetch("id")
  end

  def test_known_snippets_middle_and_early_modern
    assert_equal "By þe kyng", parse(DOC_URNS[8]).first.text, "+t decodes to thorn"
    assert parse(DOC_URNS[0]).first.text.start_with?("Brother, I reseyved a letter from yow by Mr Calthroppe")
    paren = parse(DOC_URNS[6]).find { |p| p.text.include?("(") }
    assert_includes paren.text, "at a firme and fast point, (I trust in God 's great mercie) this good"
  end

  def test_tokens_carry_the_lemma
    tokens = parse(DOC_URNS[3]).first.annotations.fetch("tokens")
    assert_includes tokens, { "form" => "remembered", "lemma" => "remember_v", "pos" => "VAN" }
    assert_includes tokens, { "form" => "Allin", "pos" => "NPR" }, "the NA lemma mints no lemma key"
  end

  def test_the_letter_record_rides_the_document
    henslo = parse(DOC_URNS[3])
    assert_equal "en", henslo.language
    assert_equal "WILLIAM FAWNTE to EDWARD ALLEYN (HENSLO_001)", henslo.title
    meta = henslo.metadata
    assert_equal "WILLIAM_FAWNTE", meta["author"]
    assert_equal "MALE", meta["author_gender"]
    assert_equal "1575?", meta["author_birth"]
    refute meta.key?("author_relationship"), "'_' is not known"
    assert_equal "EDWARD_ALLEYN", meta["recipient"]
    assert_equal "E2", meta["letter_period"]
    assert_equal "1600S", meta["letter_date"]
    assert_equal "AUTOGRAPH", meta["authenticity"]
    assert_equal "OTHER", meta["recipient_class"]
    assert_equal "HEN_A_1600S_T_WFAWNTE", meta["text_identifier"]
    assert_equal({ "not_before" => 1600, "not_after" => 1609, "raw" => "1600S (letter record)" }, meta["date"])
    assert_equal "SIR", meta["author_api"]
    assert_equal "ok", meta["aif_change"]
    assert_equal "data/lemmatized/henslo.lem", meta["file"]
  end

  def test_middle_english_letters_are_enm
    signet = parse(DOC_URNS[8])
    assert_equal "enm", signet.language
    assert_equal "M3", signet.metadata["letter_period"]
    assert_equal "enm", parse(DOC_URNS[9]).language
    assert_equal "M4", parse(DOC_URNS[9]).metadata["letter_period"]
    assert_equal "BISHOP_OF_DURHAM/LORD_CHANCELLOR", signet.metadata["recipient_api"]
  end

  def test_letter_dates_read_every_censused_shape
    assert_equal({ "not_before" => 1569, "not_after" => 1569, "raw" => "1569 (letter record)" },
                 ADAPTER.letter_date("1569"))
    assert_equal({ "not_before" => 1569, "not_after" => 1569, "raw" => "1569? (letter record)" },
                 ADAPTER.letter_date("1569?"))
    assert_equal({ "not_before" => 1510, "not_after" => 1519, "raw" => "1510S (letter record)" },
                 ADAPTER.letter_date("1510S"))
    assert_equal({ "not_before" => 1530, "not_after" => 1539, "raw" => "1530S? (letter record)" },
                 ADAPTER.letter_date("1530S?"))
    assert_equal({ "raw" => "c1500 (letter record)" }, ADAPTER.letter_date("c1500"))
    assert_nil ADAPTER.letter_date(nil)
    assert_equal({ "not_before" => 1530, "not_after" => 1539, "raw" => "1530S? (letter record)" },
                 parse(DOC_URNS[2]).metadata["date"])
  end

  def test_the_csv_row_spelled_otherwise_still_joins
    assert_equal "SIR/LORD_CHANCELLOR(DNB)", parse(DOC_URNS[6]).metadata["author_api"], "MORE_03 → MORE_033"
  end

  def test_a_tree_without_its_metadata_node_stays_in_its_letter
    plumpton = parse(DOC_URNS[7])
    assert_equal 17, plumpton.size
    assert_equal "ROBERT_EYRE_III", plumpton.metadata["author"]
  end

  def test_a_tree_naming_another_letter_quarantines_the_letter
    with_copy do |dir|
      path = File.join(dir, "data", "lemmatized", "cliffo.lem")
      File.write(path, File.read(path).sub("(LETTER CLIFFO_053:", "(LETTER CLIFFO_054:"))
      adapter = ADAPTER.new
      error = assert_raises(Nabu::ParseError) { adapter.parse(adapter.discover(dir).find { |r| r.id == DOC_URNS[2] }) }
      assert_includes error.message, "holds trees of CLIFFO_054"
    end
  end

  def test_idempotent_two_parses_are_identical
    view = ->(document) { document.map { |p| [p.urn, p.text, p.annotations] } }
    assert_equal view.call(parse(DOC_URNS[0])), view.call(parse(DOC_URNS[0]))
    assert_equal parse(DOC_URNS[0]).metadata, parse(DOC_URNS[0]).metadata
  end

  # --- store: idempotent double-load ---------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "pceec2", name: "PCEEC2", adapter_class: "Nabu::Adapters::Pceec2",
                                        license_class: "nc")
    adapter = ADAPTER.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 10, first.added
    assert_equal 0, first.errored
    assert_equal 121, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 10, second.skipped, "a byte-identical reload skips every document"
    assert_equal 121, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry + fetch ------------------------------------------------------------------

  def test_registry_resolves_pceec2_with_the_manifest
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["pceec2"]
    refute_nil entry, "pceec2 must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert_equal ADAPTER.manifest, entry.manifest
    assert_equal "manual", entry.sync_policy
    assert entry.wired, "live since the verified first sync (2026-11-29)"
  end

  def test_fetch_downloads_verifies_the_pin_and_unpacks_the_repo_directory
    body = zip_body
    stub_request(:get, ZIP_URL).to_return(status: 200, body: body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      adapter = ADAPTER.new(pin: Digest::SHA256.hexdigest(body))
      report = adapter.fetch(dir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert File.exist?(File.join(dir, "data", "lemmatized", "henslo.lem")), "pceec2-main/ maps onto the workdir"
      assert_equal DOC_URNS[3..5], adapter.discover(dir).map(&:id)
      assert_equal 0, adapter.discovery_skips(dir).unrecognized, "the fetch state file is not a grain"
    end
  end

  def test_fetch_rejects_a_sha_drift_loudly
    stub_request(:get, ZIP_URL).to_return(status: 200, body: zip_body, headers: { "Content-Type" => "application/zip" })
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(dir) }
      assert_match(/pin/, error.message)
      assert_empty Dir.children(dir), "a failed pin never touches the tree"
    end
  end

  private

  def parse(urn)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == urn })
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end

  # A real-fixture zip shaped like the deposit: one top directory
  # (pceec2-main/) holding one collection, the CSV and the licence.
  def zip_body
    Dir.mktmpdir do |staging|
      top = File.join(staging, "pceec2-main")
      FileUtils.mkdir_p(File.join(top, "data", "lemmatized"))
      FileUtils.cp(File.join(FIXTURES, "data", "lemmatized", "henslo.lem"), File.join(top, "data", "lemmatized"))
      FileUtils.cp(File.join(FIXTURES, "data", "aif_2026_11_03.csv"), File.join(top, "data"))
      FileUtils.cp(File.join(FIXTURES, "LICENSE.rst"), top)
      zip = File.join(staging, "deposit.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip, "pceec2-main", chdir: staging)
      File.binread(zip)
    end
  end
end
