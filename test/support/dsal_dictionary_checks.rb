# frozen_string_literal: true

require "tmpdir"
require "fileutils"

# The shared checks for a Digital Dictionaries of South Asia shelf on the
# DsalDictionary base (platts, steingass, molesworth, paia-sadda-mahannavo,
# gundert). A dictionary shelf serves entries, not passages, so — the
# CdslDictionaryChecks stance — it mirrors AdapterConformance for the
# dictionary shape: manifest validity and licence class, one discover ref
# (nothing before a fetch), the empty page (the rejected grain) skipped by
# rule with its note, discover → parse round-trip, entry-id uniqueness and
# stability across two independent parses, NFC output, the fetch
# declaration and probe shape, the DictionaryLoader contract (idempotent
# load), `define` by headword and by romanization, and the registry row.
#
# Include into a Minitest::Test (with StoreTestDB) and define the hooks:
#
#   dsal_adapter_class -> the DsalDictionary subclass
#   dsal_entry_count   -> the fixture's entry count
#   dsal_empty_page    -> the fixture's empty page number (the rejected grain)
#   dsal_license_class -> the manifest's class
#   dsal_probe         -> [headword, romanization, entry id] one define probe
module DsalDictionaryChecks
  def dsal_slug = dsal_adapter_class.const_get(:SLUG)
  def dsal_fixtures = Nabu::TestSupport.fixtures(dsal_slug)

  def dsal_document
    @dsal_document ||= dsal_parse
  end

  def dsal_parse
    adapter = dsal_adapter_class.new(delay: 0)
    adapter.parse(adapter.discover(dsal_fixtures).first)
  end

  def dsal_entry(id)
    dsal_document.entries.find { |entry| entry.entry_id == id } or flunk "no #{dsal_slug} entry #{id}"
  end

  def test_manifest_identifies_the_dsal_dictionary
    manifest = dsal_adapter_class.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal dsal_slug, manifest.id
    assert_equal dsal_license_class, manifest.license_class
    assert_includes Nabu::SourceManifest::LICENSE_CLASSES, manifest.license_class
    assert_includes manifest.license, "dsal.uchicago.edu/dictionaries/"
    assert_includes manifest.credit, "Digital Dictionaries of South Asia"
    assert_equal "dsal-pages", manifest.parser_family
    assert_equal :dictionary, dsal_adapter_class.content_kind
  end

  def test_discover_yields_the_pages_directory_and_nothing_before_a_fetch
    adapter = dsal_adapter_class.new
    refs = adapter.discover(dsal_fixtures).to_a
    assert_equal ["#{dsal_slug}:pages"], refs.map(&:id)
    assert_equal dsal_slug, refs.first.source_id
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  def test_the_empty_page_is_skipped_by_rule_with_its_note
    skips = dsal_adapter_class.new.discovery_skips(dsal_fixtures)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    page = format("%04d", dsal_empty_page)
    assert_match(%r{\Apages/#{page}\.html: skipped by rule — page #{dsal_empty_page} carries no entry},
                 skips.notes.first)
  end

  def test_entries_parse_with_unique_stable_ids_in_page_order
    assert_equal dsal_slug, dsal_document.slug
    assert_equal dsal_entry_count, dsal_document.size
    ids = dsal_document.map(&:entry_id)
    assert_equal ids.uniq, ids
    ids.each { |id| assert_match(/\A\d+\.\d+\z/, id) }
    snapshot = ->(doc) { doc.map { |entry| [entry.entry_id, Nabu::Store::ContentHash.dictionary_entry(entry)] } }
    assert_equal snapshot.call(dsal_document), snapshot.call(dsal_parse)
  end

  def test_entry_output_is_nfc_and_carries_its_page
    dsal_document.each do |entry|
      assert entry.headword.unicode_normalized?(:nfc), entry.entry_id
      assert entry.body.unicode_normalized?(:nfc), entry.entry_id
      refute_empty entry.body
      assert_equal entry.entry_id.split(".").first.to_i, entry.annotations["page"]
    end
  end

  def test_fetch_declaration_prices_every_page_and_the_closing_one
    declared = dsal_adapter_class.fetch_declaration
    assert_equal dsal_adapter_class.last_page + 1, declared[:requests]
    assert_in_delta 1.0, declared[:delay]
    assert_equal :http_zip, dsal_adapter_class.remote_probe_strategy
    target = dsal_adapter_class.http_probe_targets.then { |targets| targets.size == 1 ? targets.first : flunk }
    assert target.liveness_only
    assert_equal "https://dsal.uchicago.edu/cgi-bin/app/#{dsal_adapter_class.dictionary}_query.py?page=1",
                 target.zip_url
  end

  def test_fetch_crawls_the_pages_and_stops_at_the_first_empty_page_past_the_last
    held = Dir[File.join(dsal_fixtures, "pages", "*.html")].to_h { |path| [File.basename(path, ".html").to_i, path] }
    full = held.keys.max_by { |number| number == dsal_empty_page ? -1 : number }
    # Built per test, never /o: the module serves five dictionaries, and a
    # once-only interpolation would pin the first one's script name for all.
    script = Regexp.escape("#{dsal_adapter_class.dictionary}_query.py")
    stub_request(:get, %r{\Ahttps://dsal\.uchicago\.edu/cgi-bin/app/#{script}})
      .to_return do |request|
        number = request.uri.query[/page=(\d+)/, 1].to_i
        path = number > 3 ? held.fetch(dsal_empty_page) : held.fetch(number, held[full])
        { status: 200, body: File.binread(path) }
      end
    adapter = dsal_adapter_class.new(delay: 0)
    Dir.mktmpdir do |dir|
      klass = dsal_adapter_class
      result = Nabu::Adapters::DsalFetch.sync!(dir: dir, dictionary: klass.dictionary, last_page: 3, delay: 0)
      assert_equal 4, result.asked, "pages 1–3 (held pages stand in) and the closing empty page 4"
      assert_equal 1, result.empty
      assert_equal 4, Dir[File.join(dir, "pages", "*.html")].size
      again = Nabu::Adapters::DsalFetch.sync!(dir: dir, dictionary: klass.dictionary, last_page: 3, delay: 0)
      assert_equal 0, again.asked, "a held page is never asked again: the crawl resumes"
      assert_equal result.sha, again.sha
      assert_equal 1, adapter.discover(dir).count
    end
  end

  def test_the_crawl_reads_on_past_the_last_page_while_pages_carry_entries
    full = File.binread(Dir[File.join(dsal_fixtures, "pages", "0001.html")].first)
    empty = File.binread(File.join(dsal_fixtures, "pages", format("%04d.html", dsal_empty_page)))
    stub_request(:get, %r{\Ahttps://dsal\.uchicago\.edu/cgi-bin/app/}).to_return do |request|
      { status: 200, body: request.uri.query[/page=(\d+)/, 1].to_i <= 5 ? full : empty }
    end
    Dir.mktmpdir do |dir|
      result = Nabu::Adapters::DsalFetch.sync!(dir: dir, dictionary: dsal_adapter_class.dictionary, last_page: 2,
                                               delay: 0)
      assert_equal 6, result.asked, "pages 3–5 still carry entries; page 6 closes the crawl"
    end
  end

  def test_a_first_page_without_entries_aborts_the_fetch
    empty = File.binread(File.join(dsal_fixtures, "pages", format("%04d.html", dsal_empty_page)))
    stub_request(:get, %r{\Ahttps://dsal\.uchicago\.edu/cgi-bin/app/}).to_return(status: 200, body: empty)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { dsal_adapter_class.new(delay: 0).fetch(dir) }
      assert_match(/page 1 of #{dsal_adapter_class.dictionary} carries no entry/, error.message)
    end
  end

  def test_loads_idempotently_and_define_finds_the_headword_and_the_romanization
    db = store_test_db
    source = Nabu::Store::Source.create(slug: dsal_slug, name: dsal_slug, adapter_class: dsal_adapter_class.name,
                                        license_class: dsal_license_class)
    2.times do
      report = Nabu::Store::DictionaryLoader.new(db: db, source: source).load_from(dsal_adapter_class.new,
                                                                                   workdir: dsal_fixtures)
      assert_equal 0, report.errored
      assert_equal dsal_entry_count, db[:dictionary_entries].count
    end
    facet_map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    Nabu::Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: facet_map)
    define = Nabu::Query::Define.new(catalog: db, lila: nil, form_lemma: nil, verb_lemma: nil, lects: nil)
    headword, roman, id = dsal_probe
    urn = "urn:nabu:dict:#{dsal_slug}:#{id}"
    assert_includes define.run(headword, limit: nil).map(&:urn), urn
    by_roman = define.run(roman, limit: nil).find { |result| result.urn == urn }
    refute_nil by_roman, "#{roman} reaches #{headword} through the romanization keys"
    assert_match(/matched by its romanization/, by_roman.matched)
  ensure
    db&.disconnect
  end

  def test_registry_row_is_unwired_and_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry[dsal_slug] or flunk "config/sources/ must register #{dsal_slug}"
    assert_equal dsal_adapter_class, entry.adapter_class
    refute entry.wired, "wired only after the first real sync is verified"
    assert_equal "manual", entry.sync_policy
  end
end
