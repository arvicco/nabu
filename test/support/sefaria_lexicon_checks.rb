# frozen_string_literal: true

require "tmpdir"
require "fileutils"

# The shared checks for a Sefaria lexicon shelf on the SefariaLexicon base
# (bdb, bdb-aramaic, jastrow, klein, sefer-hashorashim). A dictionary shelf
# serves entries, not passages, so — the CdslDictionaryChecks stance — it
# mirrors AdapterConformance for the dictionary shape: manifest validity
# and licence class, one discover ref under one stable id (nothing before
# a fetch), the other-lexicon specimen skipped by rule with its note,
# discover→parse round-trip, entry-id uniqueness and stability across two
# independent passes, the text law (NFC unless hbo/arc), the dump fetch
# (WebMock only — a tarball packed in the test from the fixture's own
# BSON files), the probe shape, the DictionaryLoader contract (idempotent
# load, stable urns) and the registry row.
#
# Include into a Minitest::Test (with StoreTestDB) and define the hooks:
#
#   lexicon_adapter_class -> the SefariaLexicon subclass
#   lexicon_source        -> the source slug (= manifest id = fixture dir)
#   lexicon_shelf         -> the dictionary slug
#   lexicon_entry_ids     -> the fixture's entry ids (Sefaria rids), file order
#   lexicon_language      -> the shelf language
#   lexicon_license_class -> the licence class
#   lexicon_foreign       -> the rejected specimen's lexicon name
module SefariaLexiconChecks
  DUMP = Nabu::SefariaLexiconFetch::DUMP_URL

  def lexicon_fixtures = Nabu::TestSupport.fixtures(lexicon_source)

  def lexicon_document
    @lexicon_document ||= begin
      adapter = lexicon_adapter_class.new
      adapter.parse(adapter.discover(lexicon_fixtures).first)
    end
  end

  def lexicon_entry(id)
    lexicon_document.entries.find { |entry| entry.entry_id == id } or flunk "no #{lexicon_shelf} entry #{id}"
  end

  # --- manifest + content kind ------------------------------------------------

  def test_manifest_identifies_the_sefaria_lexicon
    manifest = lexicon_adapter_class.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal lexicon_source, manifest.id
    assert_equal lexicon_license_class, manifest.license_class
    assert_match(/Sefaria/, manifest.license, "the credit line names Sefaria")
    assert_equal DUMP, manifest.upstream_url
    assert_equal "sefaria-lexicon", manifest.parser_family
    assert_equal :dictionary, lexicon_adapter_class.content_kind
  end

  # The fixture carries the lexicon's own record from the dump, verbatim.
  def test_the_fixture_lexicon_record_names_the_lexicon
    records = File.open(File.join(lexicon_fixtures, "lexicon.bson"), "rb") do |io|
      Nabu::BsonReader.each_document(io).to_a
    end
    assert_equal([lexicon_adapter_class::LEXICON], records.map { |record| record["name"] })
  end

  # --- discover -----------------------------------------------------------------

  def test_discover_yields_one_ref_and_nothing_before_a_fetch
    adapter = lexicon_adapter_class.new
    refs = adapter.discover(lexicon_fixtures).to_a
    assert_equal ["#{lexicon_shelf}:lexicon_entry.bson"], refs.map(&:id)
    assert_equal lexicon_source, refs.first.source_id
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_other_lexicon_specimen_skips_by_rule_with_its_note
    skips = lexicon_adapter_class.new.discovery_skips(lexicon_fixtures)
    assert_equal 1, skips.skipped_by_rule
    assert_equal ["1 #{lexicon_foreign} entry: skipped by rule — another lexicon"], skips.notes
    Dir.mktmpdir { |empty| assert_equal 0, lexicon_adapter_class.new.discovery_skips(empty).skipped_by_rule }
  end

  # --- parse --------------------------------------------------------------------

  def test_parse_yields_one_dictionary_document_of_the_lexicon_entries
    assert_kind_of Nabu::DictionaryDocument, lexicon_document
    assert_equal lexicon_shelf, lexicon_document.slug
    assert_equal lexicon_language, lexicon_document.language
    assert_equal lexicon_entry_ids, lexicon_document.map(&:entry_id), "the specimen never parses"
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = lexicon_adapter_class.new
      adapter.parse(adapter.discover(lexicon_fixtures).first)
             .map { |entry| [entry.entry_id, Nabu::Store::ContentHash.dictionary_entry(entry)] }
    end
    first = snapshot.call
    assert_equal first.map(&:first).uniq, first.map(&:first)
    assert_equal first, snapshot.call
  end

  # NFC unless the entry's language is hbo/arc (byte-verbatim there); the
  # search key is NFC always.
  def test_entry_text_obeys_the_hbo_arc_text_law
    lexicon_document.each do |entry|
      refute_empty entry.body
      assert entry.headword_folded.unicode_normalized?(:nfc)
      next if Nabu::Normalize.nfc_exempt?(entry.language)

      assert entry.headword.unicode_normalized?(:nfc), entry.entry_id
      assert entry.body.unicode_normalized?(:nfc), entry.entry_id
    end
  end

  # --- fetch (WebMock only) -----------------------------------------------------

  # The real dump's shape: ./dump/sefaria/<collection>.bson in a tar.gz,
  # packed here from the fixture's own BSON files.
  def fixture_dump_bytes
    Dir.mktmpdir do |dir|
      collection = File.join(dir, "dump", "sefaria")
      FileUtils.mkdir_p(collection)
      %w[lexicon_entry.bson lexicon.bson].each { |name| FileUtils.cp(File.join(lexicon_fixtures, name), collection) }
      archive = File.join(dir, "dump_small.tar.gz")
      Nabu::Shell.run("tar", "-czf", archive, "-C", dir, "./dump")
      File.binread(archive)
    end
  end

  def test_fetch_keeps_only_this_lexicon_then_keeps_the_pin_on_not_modified
    stamp = "Sat, 12 Dec 2026 01:40:45 GMT"
    stub_request(:get, DUMP).to_return(status: 200, body: fixture_dump_bytes, headers: { "Last-Modified" => stamp })
    Dir.mktmpdir do |workdir|
      report = lexicon_adapter_class.new.fetch(workdir)
      assert_match(/\A\h{64}\z/, report.sha)
      assert_equal 0, lexicon_adapter_class.new.discovery_skips(workdir).skipped_by_rule,
                   "the fetch drops the other lexicon's documents"
      fetched = lexicon_adapter_class.new.then { |adapter| adapter.parse(adapter.discover(workdir).first) }
      assert_equal lexicon_entry_ids, fetched.map(&:entry_id)
      assert_equal lexicon_document.map(&:body), fetched.map(&:body)

      stub_request(:get, DUMP).with(headers: { "If-Modified-Since" => stamp }).to_return(status: 304)
      assert_equal report.sha, lexicon_adapter_class.new.fetch(workdir).sha, "a 304 keeps the pinned sha"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, DUMP).to_return(status: 500)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { lexicon_adapter_class.new.fetch(workdir) } }
  end

  def test_probe_heads_the_dump_with_no_metadata_endpoint
    assert_equal :http_zip, lexicon_adapter_class.remote_probe_strategy
    targets = lexicon_adapter_class.http_probe_targets
    assert_equal 1, targets.size
    target = targets.first
    assert_equal DUMP, target.zip_url
    assert_nil target.metadata_url
    assert_equal Nabu::SefariaLexiconFetch::STATE_FILE, target.state_file
  end

  # --- DictionaryLoader contract + registry -------------------------------------

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: lexicon_source, name: lexicon_source, adapter_class: lexicon_adapter_class.name,
      license: lexicon_adapter_class.manifest.license, license_class: lexicon_license_class,
      upstream_url: DUMP, enabled: false
    )
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(lexicon_adapter_class.new,
                                                                          workdir: lexicon_fixtures)
    end
    first = load.call
    assert_equal lexicon_entry_ids.size, first.added
    assert_equal 0, first.errored
    second = load.call
    assert_equal 0, second.added
    assert_equal lexicon_entry_ids.size, second.skipped
    assert_equal lexicon_entry_ids.map { |id| "urn:nabu:dict:#{lexicon_shelf}:#{id}" }.sort,
                 db[:dictionary_entries].select_map(:urn).sort, "the Sefaria rid IS the entry id"
    assert_equal [1], db[:dictionary_entries].select_map(:revision).uniq
  end

  def test_registry_row_is_unwired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))[lexicon_source]
    refute_nil entry, "config/sources/ registers #{lexicon_source}"
    assert_equal lexicon_adapter_class, entry.adapter_class
    assert_equal "manual", entry.sync_policy
    refute entry.wired, "wired only after the first real sync"
  end
end
