# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "digest"

# Bailly 2020 — the dictionary-shelf mirror of AdapterConformance (the
# DefinitionsShelfChecks stance): manifest and licence class, discover
# (nothing before a fetch), the rejected grains skipped by rule,
# discover→parse round-trip, id uniqueness/stability, NFC, the
# DictionaryLoader idempotency contract, and the pinned release fetch
# (WebMock only). Fixture: a re-packed real slice of the v1.2 StarDict
# build (see test/fixtures/bailly/README.md).
class BaillyTest < Minitest::Test
  include StoreTestDB

  FIXTURES = Nabu::TestSupport.fixtures("bailly")
  ADAPTER = Nabu::Adapters::Bailly

  def document
    @document ||= begin
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(FIXTURES).first)
    end
  end

  def entry(id) = document.entries.find { |e| e.entry_id == id }

  def test_manifest_identifies_the_shelf_as_non_commercial
    manifest = ADAPTER.manifest
    assert_equal "bailly", manifest.id
    assert_equal "nc", manifest.license_class
    assert_match(/« Attribution-NonCommercial-NoDerivatives 4\.0 International »/, manifest.license,
                 "LICENCE.txt, verbatim")
    assert_equal "https://github.com/latin-dict/Bailly2020", manifest.upstream_url
    assert_equal "stardict", manifest.parser_family
    assert_equal :dictionary, ADAPTER.content_kind
  end

  def test_the_licence_quote_is_upstreams_own_wording
    licence = File.read(File.join(FIXTURES, "LICENCE.txt"))
    assert_includes licence, "selon les termes de la licence Creative Commons : " \
                             "« Attribution-NonCommercial-NoDerivatives 4.0 International »."
  end

  def test_discover_yields_the_one_dictionary_and_nothing_before_a_fetch
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal ["bailly:Bailly2020-grc-fra"], refs.map(&:id)
    assert_equal "bailly", refs.first.metadata["dictionary"]
    Dir.mktmpdir { |empty| assert_empty ADAPTER.new.discover(empty).to_a }
  end

  def test_the_abbreviation_key_and_the_icons_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 3, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/\ABailly2020-reference\.ifo: skipped by rule — the key to the author and work abbreviations/,
                 skips.notes.first)
    Dir.mktmpdir { |empty| assert_equal 0, ADAPTER.new.discovery_skips(empty).skipped_by_rule }
  end

  def test_parse_yields_the_dictionary_document
    assert_equal "bailly", document.slug
    assert_equal "grc", document.language
    assert_equal 44, document.size
  end

  def test_logos_reads_with_its_french_gloss_and_folds_for_define
    logos = entry("λόγος")
    assert_equal "λόγος", logos.headword
    assert_equal Nabu::Normalize.search_form("λόγος", language: "grc"), logos.headword_folded
    assert_equal "parole", logos.gloss
    assert_equal ["ου (ὁ) :", "A parole\u00A0:"], logos.body.lines(chomp: true).first(2)
    assert_includes logos.body, "ἔργα λόγου μέζω, HDT. 2, 35, actions au-dessus de ce qu’on en pourrait dire"
    refute_match(/<|&[a-z]+;/, logos.body)
  end

  # A key printed twice as two articles is numbered in index order; a
  # homograph whose key carries the print's superscript keeps it in the id
  # and drops it from the headword, so both fold to one lookup.
  def test_homographs_number_or_keep_their_superscript
    assert_equal "Lonkhè", entry("λόγχη:1").gloss
    assert_equal "lance", entry("λόγχη:2").gloss
    assert_nil entry("λόγχη")
    second = entry("αἰανής ²")
    assert_equal "αἰανής ²", second.key_raw
    assert_equal "αἰανής", second.headword
    assert_equal entry("αἰανής").headword_folded, second.headword_folded
    assert_equal "déplorable, triste", second.gloss
  end

  def test_the_gloss_skips_parentheses_and_greek_and_stays_nil_for_pointer_stubs
    assert_equal "habile à parler, disert, éloquent", entry("λόγιος").gloss
    assert_equal "dont la queue a de longs poils", entry("λόφουρος").gloss
    assert_nil entry("λόε").gloss, "\"v. λόω\" — a cross-reference stub, no translation"
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = ADAPTER.new
      adapter.parse(adapter.discover(FIXTURES).first).map(&:entry_id)
    end
    first = snapshot.call
    assert_equal first.uniq, first
    assert_equal first, snapshot.call
  end

  def test_entry_output_is_nfc_and_non_empty
    document.entries.each do |e|
      assert e.headword.unicode_normalized?(:nfc)
      assert e.body.unicode_normalized?(:nfc)
      refute_empty e.body
    end
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(slug: "bailly", name: "bailly", adapter_class: ADAPTER.name,
                                        license: ADAPTER.manifest.license, license_class: "nc")
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(ADAPTER.new, workdir: FIXTURES)
    end
    load.call
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal 44, urns.size
  end

  # --- fetch (WebMock only, no network) --------------------------------------

  # The release zip's shape: one top folder holding the StarDict files.
  def zip_body
    @zip_body ||= Dir.mktmpdir do |dir|
      top = File.join(dir, "Bailly2020-stardict")
      FileUtils.mkdir_p(top)
      FileUtils.cp(Dir[File.join(FIXTURES, "Bailly2020-*")] + [File.join(FIXTURES, "LICENCE.txt")], top)
      zip = File.join(dir, "bundle.zip")
      Dir.chdir(dir) { Nabu::Shell.run("zip", "-q", "-r", zip, "Bailly2020-stardict") }
      File.binread(zip)
    end
  end

  def test_the_zip_url_names_the_pinned_release
    assert_equal "https://github.com/latin-dict/Bailly2020/releases/download/v1.2/Bailly2020-stardict.zip",
                 ADAPTER::ZIP_URL
    assert_match(/\A[0-9a-f]{64}\z/, ADAPTER::ZIP_SHA256)
  end

  def test_fetch_pins_the_zip_sha_and_unpacks_a_flat_tree
    body = zip_body
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      fetcher = ADAPTER.new(pin: Digest::SHA256.hexdigest(body))
      report = fetcher.fetch(workdir)
      assert_equal Digest::SHA256.hexdigest(body), report.sha
      assert_equal ["bailly:Bailly2020-grc-fra"], fetcher.discover(workdir).map(&:id)
      assert_equal 44, fetcher.parse(fetcher.discover(workdir).first).size
      assert_equal 3, fetcher.discovery_skips(workdir).skipped_by_rule
    end
  end

  def test_fetch_refuses_a_body_that_misses_the_pin
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: zip_body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { ADAPTER.new.fetch(workdir) }
      assert_match(/sha256/, error.message)
      assert_empty Dir.glob(File.join(workdir, "*.ifo")), "a refused fetch leaves no tree"
    end
  end

  def test_registry_row_exists_unwired_with_manual_sync_policy
    row = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))["bailly"]
    refute_nil row
    assert_equal ADAPTER, row.adapter_class
    assert_equal "manual", row.sync_policy
    refute row.wired, "wired: false until the first real sync is verified"
  end
end
