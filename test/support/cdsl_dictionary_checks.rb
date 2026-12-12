# frozen_string_literal: true

require "tmpdir"
require "fileutils"

# The shared checks for a Cologne CDSL dictionary on the CdslDictionary
# base (bhsd, pwg, pw, ap90, gra, skd, vcp). A dictionary shelf serves entries, not
# passages, so — the DefinitionsShelfChecks stance — it mirrors
# AdapterConformance for the dictionary shape: manifest validity and
# license class, one discover ref under one stable id for both the plain
# file and the fetched zip (nothing before a fetch), the zip's apparatus
# member skipped by rule with its note, discover→parse round-trip,
# entry-id uniqueness and stability across two independent passes, NFC
# output, the FileFetch path (WebMock only), the probe shape, the
# DictionaryLoader contract (idempotent load, stable urns) and the
# registry row.
#
# Include into a Minitest::Test (with StoreTestDB) and define the hooks:
#
#   cdsl_adapter_class -> the CdslDictionary subclass
#   cdsl_slug          -> the shelf slug (= manifest id)
#   cdsl_code          -> Cologne's dictionary code (names zip and member)
#   cdsl_entry_ids     -> the trimmed fixture's entry ids, file order
#   cdsl_meta_language -> the gloss language the title names ("English" …)
module CdslDictionaryChecks
  def cdsl_fixtures = Nabu::TestSupport.fixtures(cdsl_slug)

  def cdsl_url = cdsl_adapter_class.manifest.upstream_url

  def cdsl_document
    @cdsl_document ||= begin
      adapter = cdsl_adapter_class.new
      adapter.parse(adapter.discover(cdsl_fixtures).first)
    end
  end

  def cdsl_entry(id)
    cdsl_document.entries.find { |entry| entry.entry_id == id } or flunk "no #{cdsl_slug} entry L=#{id}"
  end

  # --- manifest + content kind ------------------------------------------------

  def test_manifest_identifies_the_cdsl_dictionary
    manifest = cdsl_adapter_class.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal cdsl_slug, manifest.id
    assert_match(/CC BY-NC-SA 3\.0/, manifest.license)
    assert_match(/The Sanskrit Library and Thomas Malten/, manifest.license, "the credit line travels verbatim")
    assert_equal "nc", manifest.license_class, "the class of the held mw"
    upper = cdsl_code.upcase
    assert_equal "https://www.sanskrit-lexicon.uni-koeln.de/scans/#{upper}Scan/2020/downloads/#{cdsl_code}xml.zip",
                 manifest.upstream_url
    assert_equal "cdsl-xml", manifest.parser_family
    assert_equal :dictionary, cdsl_adapter_class.content_kind
  end

  # The operative grant travels inside the fixture exactly as upstream
  # ships it in the zip.
  def test_the_fixture_header_carries_the_cc_grant
    header = File.read(File.join(cdsl_fixtures, "#{cdsl_code}header.xml"))
    assert_match(/Creative Commons Attribution Non-Commercial Share Alike license/, header)
    assert_match(%r{creativecommons\.org/licenses/by-nc-sa/3\.0}, header)
  end

  # --- discover -----------------------------------------------------------------

  def test_discover_yields_one_ref_for_the_plain_xml_and_nothing_before_a_fetch
    adapter = cdsl_adapter_class.new
    refs = adapter.discover(cdsl_fixtures).to_a
    assert_equal ["#{cdsl_slug}:#{cdsl_code}.xml"], refs.map(&:id)
    assert_equal cdsl_slug, refs.first.source_id
    assert_nil refs.first.metadata["member"], "a plain file streams straight off disk"
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_licence_header_specimen_skips_by_rule_with_its_note
    skips = cdsl_adapter_class.new.discovery_skips(cdsl_fixtures)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/\A#{cdsl_code}header\.xml: skipped by rule — the licence and bibliographic header/,
                 skips.notes.first)
    Dir.mktmpdir { |empty| assert_equal 0, cdsl_adapter_class.new.discovery_skips(empty).skipped_by_rule }
  end

  # --- parse --------------------------------------------------------------------

  def test_parse_yields_one_san_dictionary_document_naming_its_gloss_language
    assert_kind_of Nabu::DictionaryDocument, cdsl_document
    assert_equal cdsl_slug, cdsl_document.slug
    assert_equal "san", cdsl_document.language
    assert_match(/Sanskrit–#{cdsl_meta_language}\z/, cdsl_document.title, "the meta-language rides the title")
    assert_equal cdsl_entry_ids, cdsl_document.map(&:entry_id)
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = cdsl_adapter_class.new
      adapter.parse(adapter.discover(cdsl_fixtures).first).map { |entry| [entry.entry_id, entry.body] }
    end
    first = snapshot.call
    assert_equal first.map(&:first).uniq, first.map(&:first)
    assert_equal first, snapshot.call
  end

  def test_entry_output_is_nfc_non_empty_and_keeps_the_scan_page
    cdsl_document.each do |entry|
      assert entry.headword.unicode_normalized?(:nfc)
      assert entry.body.unicode_normalized?(:nfc)
      refute_empty entry.body
      assert_match(/\A[\d,.\-a-z]+\z/, entry.annotations.fetch("page"), "the <pc> scan page-column")
      assert_equal Nabu::Normalize.search_form(entry.headword, language: "san"), entry.headword_folded
    end
  end

  # --- the zip shape (the real post-fetch canonical) --------------------------

  def with_fixture_zip
    Dir.mktmpdir do |workdir|
      staging = File.join(workdir, "staging")
      FileUtils.mkdir_p(File.join(staging, "xml"))
      FileUtils.cp(File.join(cdsl_fixtures, "#{cdsl_code}.xml"), File.join(staging, "xml"))
      Nabu::Shell.run("zip", "-q", File.join(workdir, "#{cdsl_code}xml.zip"), "xml/#{cdsl_code}.xml",
                      chdir: staging)
      FileUtils.rm_rf(staging)
      yield workdir
    end
  end

  def test_the_zip_parses_identically_under_the_same_stable_id
    with_fixture_zip do |workdir|
      adapter = cdsl_adapter_class.new
      refs = adapter.discover(workdir).to_a
      assert_equal ["#{cdsl_slug}:#{cdsl_code}.xml"], refs.map(&:id), "same ref id for both shapes"
      assert_equal "xml/#{cdsl_code}.xml", refs.first.metadata["member"]
      zipped = adapter.parse(refs.first)
      assert_equal cdsl_document.map(&:entry_id), zipped.map(&:entry_id)
      assert_equal cdsl_document.map(&:body), zipped.map(&:body)
    end
  end

  # --- fetch (WebMock only) -----------------------------------------------------

  def test_fetch_downloads_the_zip_then_keeps_the_pin_on_not_modified
    bytes = nil
    with_fixture_zip { |workdir| bytes = File.binread(File.join(workdir, "#{cdsl_code}xml.zip")) }
    stamp = "Tue, 13 Oct 2026 15:45:30 GMT"
    stub_request(:get, cdsl_url).to_return(status: 200, body: bytes, headers: { "Last-Modified" => stamp })
    Dir.mktmpdir do |workdir|
      report = cdsl_adapter_class.new.fetch(workdir)
      assert_match(/\A\h{64}\z/, report.sha)
      assert_equal(cdsl_entry_ids.size, cdsl_adapter_class.new.then { |a| a.parse(a.discover(workdir).first).size })

      stub_request(:get, cdsl_url).with(headers: { "If-Modified-Since" => stamp }).to_return(status: 304)
      assert_equal report.sha, cdsl_adapter_class.new.fetch(workdir).sha, "a 304 keeps the pinned sha"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, cdsl_url).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { cdsl_adapter_class.new.fetch(workdir) } }
  end

  def test_probe_heads_the_zip_with_no_metadata_endpoint
    assert_equal :http_zip, cdsl_adapter_class.remote_probe_strategy
    targets = cdsl_adapter_class.http_probe_targets
    assert_equal 1, targets.size
    target = targets.first
    assert_equal cdsl_url, target.zip_url
    assert_nil target.metadata_url, "the grant lives inside the zip"
    assert_equal Nabu::FileFetch::STATE_FILE, target.state_file
  end

  # --- DictionaryLoader contract + registry -------------------------------------

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: cdsl_slug, name: cdsl_slug, adapter_class: cdsl_adapter_class.name,
      license: cdsl_adapter_class.manifest.license, license_class: "nc", upstream_url: cdsl_url, enabled: false
    )
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(cdsl_adapter_class.new,
                                                                          workdir: cdsl_fixtures)
    end
    first = load.call
    assert_equal cdsl_entry_ids.size, first.added
    assert_equal 0, first.errored
    second = load.call
    assert_equal 0, second.added
    assert_equal cdsl_entry_ids.size, second.skipped
    assert_equal cdsl_entry_ids.map { |id| "urn:nabu:dict:#{cdsl_slug}:#{id}" }.sort,
                 db[:dictionary_entries].select_map(:urn).sort, "the Cologne L-id IS the entry id"
    assert_equal [1], db[:dictionary_entries].select_map(:revision).uniq
  end

  def test_registry_row_exists_unwired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))[cdsl_slug]
    refute_nil entry, "config/sources/ registers #{cdsl_slug}"
    assert_equal cdsl_adapter_class, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired: false until the first real sync is verified"
  end
end
