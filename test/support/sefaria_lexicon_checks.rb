# frozen_string_literal: true

require "tmpdir"
require "fileutils"
require "json"

# The shared checks for a Sefaria lexicon shelf on the SefariaLexicon base
# (bdb-full, bdb-aramaic, jastrow, klein, sefer-hashorashim,
# ben-yehuda-dictionary, krupnik, levita-animadversions). A dictionary
# shelf serves entries, not passages, so — the CdslDictionaryChecks stance —
# it mirrors AdapterConformance for the dictionary shape: manifest validity
# and licence class, one discover ref under one stable id over the
# sefaria-lexicons module's tree (nothing while the module is absent), the
# other lexicons' documents skipped by rule with their notes, discover→parse
# round-trip, entry-id uniqueness and stability across two independent
# passes, the text law (NFC unless hbo/arc), the offline fetch (refusal
# naming the module, the pin), the probe shape, the DictionaryLoader
# contract (idempotent load, stable urns) and the registry row.
#
# The fixture is the MODULE's: test/fixtures/sefaria-lexicons/ holds the
# trimmed-real lexicon_entry.bson of every taken lexicon plus specimens of
# the others; a shelf's workdir is its sibling test/fixtures/<slug> (absent on
# disk — a shelf holds nothing of its own until its sync pins).
#
# Include into a Minitest::Test (with StoreTestDB) and define the hooks:
#
#   lexicon_adapter_class -> the SefariaLexicon subclass
#   lexicon_source        -> the source slug (= manifest id = shelf slug)
#   lexicon_entry_ids     -> the fixture's entry ids (Sefaria rids), file order
#   lexicon_language      -> the shelf language
#   lexicon_license_class -> the licence class
#   lexicon_wired?        -> whether the registry row is wired (default
#                            true; a shelf awaiting its first sync overrides)
module SefariaLexiconChecks
  DUMP = Nabu::SefariaLexiconFetch::DUMP_URL
  def module_fixtures = Nabu::TestSupport.fixtures("sefaria-lexicons")

  def lexicon_shelf = lexicon_source
  def lexicon_wired? = true
  def lexicon_workdir = Nabu::TestSupport.fixtures(lexicon_source)

  def lexicon_document
    @lexicon_document ||= begin
      adapter = lexicon_adapter_class.new
      adapter.parse(adapter.discover(lexicon_workdir).first)
    end
  end

  def lexicon_entry(id)
    lexicon_document.entries.find { |entry| entry.entry_id == id } or flunk "no #{lexicon_shelf} entry #{id}"
  end

  def fixture_raw(rid)
    File.open(File.join(module_fixtures, "lexicon_entry.bson"), "rb") do |io|
      Nabu::BsonReader.each_document(io).find do |document|
        document["parent_lexicon"] == lexicon_adapter_class::LEXICON && document["rid"] == rid
      end
    end
  end

  # A canonical root whose module tree is the fixture plus a pin carrying
  # the census (what a real module fetch writes).
  def with_fetched_module
    Dir.mktmpdir do |root|
      module_dir = File.join(root, "sefaria-lexicons")
      FileUtils.mkdir_p(module_dir)
      %w[lexicon_entry.bson lexicon.bson].each { |name| FileUtils.cp(File.join(module_fixtures, name), module_dir) }
      counts = Hash.new(0)
      File.open(File.join(module_dir, "lexicon_entry.bson"), "rb") do |io|
        Nabu::BsonReader.each_document(io) { |document| counts[document["parent_lexicon"]] += 1 }
      end
      pin = { "last_modified" => "Sat, 12 Dec 2026 01:40:45 GMT", "sha256" => "a" * 64,
              "entries" => counts.values.sum, "lexicons" => counts.sort.to_h, "url" => DUMP }
      File.write(File.join(module_dir, Nabu::SefariaLexiconFetch::STATE_FILE), JSON.generate(pin))
      yield root, module_dir
    end
  end

  # --- manifest + content kind ------------------------------------------------

  def test_manifest_identifies_the_sefaria_lexicon
    manifest = lexicon_adapter_class.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal lexicon_source, manifest.id
    assert_equal lexicon_shelf, lexicon_adapter_class::DICTIONARY_SLUG, "source and shelf share one slug"
    assert_equal lexicon_license_class, manifest.license_class
    assert_match(/Sefaria/, manifest.license, "the credit line names Sefaria")
    assert_equal DUMP, manifest.upstream_url
    assert_equal "sefaria-lexicon", manifest.parser_family
    assert_equal :dictionary, lexicon_adapter_class.content_kind
    assert_equal [Nabu::Adapters::SefariaLexicon::PIN_FILE], lexicon_adapter_class.materialized_paths
  end

  # The module fixture carries this lexicon's own record, verbatim.
  def test_the_module_fixture_carries_the_lexicon_record
    names = File.open(File.join(module_fixtures, "lexicon.bson"), "rb") do |io|
      Nabu::BsonReader.each_document(io).map { |record| record["name"] }
    end
    assert_includes names, lexicon_adapter_class::LEXICON
  end

  # --- discover -----------------------------------------------------------------

  def test_discover_yields_the_module_file_and_nothing_without_it
    adapter = lexicon_adapter_class.new
    refs = adapter.discover(lexicon_workdir).to_a
    assert_equal ["#{lexicon_shelf}:lexicon_entry.bson"], refs.map(&:id)
    assert_equal File.join(File.expand_path(module_fixtures), "lexicon_entry.bson"), refs.first.path
    assert_equal lexicon_source, refs.first.source_id
    Dir.mktmpdir { |root| assert_empty adapter.discover(File.join(root, lexicon_source)).to_a }
  end

  def test_other_lexicons_skip_by_rule_with_their_notes
    skips = lexicon_adapter_class.new.discovery_skips(lexicon_workdir)
    total = File.open(File.join(module_fixtures, "lexicon_entry.bson"), "rb") { |io| Nabu::BsonReader.each_raw(io).count }
    assert_equal total - lexicon_entry_ids.size, skips.skipped_by_rule
    assert(skips.notes.all? { |note| note.match?(/\A\d+ .+ entr(y|ies): skipped by rule — another lexicon\z/) })
    refute(skips.notes.any? { |note| note.match?(/\A\d+ #{Regexp.escape(lexicon_adapter_class::LEXICON)} entr/) })
  end

  # With the module's pin present the census comes from it, not a scan.
  def test_the_skip_census_reads_the_module_pin
    with_fetched_module do |root, _module_dir|
      skips = lexicon_adapter_class.new.discovery_skips(File.join(root, lexicon_source))
      assert_equal lexicon_adapter_class.new.discovery_skips(lexicon_workdir).to_h, skips.to_h
    end
  end

  # --- parse --------------------------------------------------------------------

  def test_parse_yields_one_dictionary_document_of_the_lexicon_entries
    assert_kind_of Nabu::DictionaryDocument, lexicon_document
    assert_equal lexicon_shelf, lexicon_document.slug
    assert_equal lexicon_language, lexicon_document.language
    assert_equal lexicon_entry_ids, lexicon_document.map(&:entry_id), "no other lexicon's document parses"
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = lexicon_adapter_class.new
      adapter.parse(adapter.discover(lexicon_workdir).first)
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

  # --- fetch: offline, through the module -----------------------------------------

  def test_a_shelf_whose_module_is_not_fetched_names_the_module_to_sync
    Dir.mktmpdir do |root|
      error = assert_raises(Nabu::FetchError) { lexicon_adapter_class.new.fetch(File.join(root, lexicon_source)) }
      assert_match(%r{run `bin/nabu sync sefaria-lexicons` first}, error.message)
      assert_equal 1, error.message.lines.size, "one line"
    end
  end

  def test_the_shelf_fetch_pins_the_module_content_and_holds_still
    with_fetched_module do |root, _module_dir|
      workdir = File.join(root, lexicon_source)
      report = lexicon_adapter_class.new.fetch(workdir)
      assert_equal "a" * 64, report.sha
      pin = JSON.parse(File.read(File.join(workdir, Nabu::Adapters::SefariaLexicon::PIN_FILE)))
      assert_equal lexicon_entry_ids.size, pin.fetch("entries")
      assert_equal lexicon_adapter_class::LEXICON, pin.fetch("lexicon")
      assert_equal ["#{lexicon_shelf}:lexicon_entry.bson"], lexicon_adapter_class.new.discover(workdir).map(&:id)
      assert_match(/\(unchanged\)\z/, lexicon_adapter_class.new.fetch(workdir).notes)
      assert_equal [Nabu::Adapters::SefariaLexicon::PIN_FILE], Dir.children(workdir), "nothing but the pin"
    end
  end

  def test_probe_heads_the_dump_and_reads_the_shelf_pin
    assert_equal :http_zip, lexicon_adapter_class.remote_probe_strategy
    targets = lexicon_adapter_class.http_probe_targets
    assert_equal 1, targets.size
    assert_equal DUMP, targets.first.zip_url
    assert_nil targets.first.metadata_url
    assert_equal Nabu::Adapters::SefariaLexicon::PIN_FILE, targets.first.state_file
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
                                                                          workdir: lexicon_workdir)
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

  def test_registry_row_requires_the_module_and_carries_its_wired_pin
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))[lexicon_source]
    refute_nil entry, "config/sources/ registers #{lexicon_source}"
    assert_equal lexicon_adapter_class, entry.adapter_class
    assert_equal ["sefaria-lexicons"], entry.requires
    assert_equal "manual", entry.sync_policy
    assert_equal lexicon_wired?, entry.wired, "wired only after the verified first sync"
  end
end
