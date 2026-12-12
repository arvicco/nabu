# frozen_string_literal: true

require "tmpdir"

# The shared checks for a dictionary shelf on the GutenbergDictionary base
# (clark-hall, mayhew-skeat, luebben-walther). A dictionary shelf serves
# entries, not passages, so — the DefinitionsShelfChecks stance — it
# mirrors AdapterConformance for the dictionary shape: manifest validity
# and licence class, one discover ref (nothing before a fetch), the
# plain-text twin skipped by rule with its note, discover→parse
# round-trip, entry-id uniqueness and stability across two independent
# passes, NFC output, the mirror fetch (WebMock), the probe target, and
# the DictionaryLoader contract (idempotent load, stable urns).
#
# Include into a Minitest::Test (with StoreTestDB) and define the hooks:
#
#   gutenberg_adapter_class -> the GutenbergDictionary subclass
#   gutenberg_slug          -> the shelf slug (= manifest id)
#   gutenberg_ebook         -> the Gutenberg ebook number
#   gutenberg_mirror_url    -> the expected mirror URL of the HTML edition
#   gutenberg_language      -> the stored language tag
#   gutenberg_entry_count   -> the trimmed fixture's entry count
module GutenbergDictionaryChecks
  def gutenberg_fixtures = Nabu::TestSupport.fixtures(gutenberg_slug)

  def gutenberg_document
    @gutenberg_document ||= begin
      adapter = gutenberg_adapter_class.new
      adapter.parse(adapter.discover(gutenberg_fixtures).first)
    end
  end

  def gutenberg_entry(id) = gutenberg_document.entries.find { |entry| entry.entry_id == id }

  def gutenberg_html = "#{gutenberg_ebook}-h.htm"

  # The one element of +list+, asserting there is exactly one.
  def sole(list)
    assert_equal 1, list.size, "expected exactly one, got #{list.inspect}"
    list.first
  end

  def test_manifest_identifies_the_shelf
    manifest = gutenberg_adapter_class.manifest
    assert_kind_of Nabu::SourceManifest, manifest
    assert_equal gutenberg_slug, manifest.id
    assert_match(/Public domain in the USA/, manifest.license, "the catalogue page's status, verbatim")
    assert_match(/Project Gutenberg/, manifest.license)
    assert_equal "open", manifest.license_class
    assert_equal gutenberg_mirror_url, manifest.upstream_url
    assert_equal gutenberg_mirror_url, Nabu::Adapters::GutenbergDictionary.mirror_url(gutenberg_ebook)
    assert_equal "gutenberg-html", manifest.parser_family
    assert_equal :dictionary, gutenberg_adapter_class.content_kind
  end

  def test_discover_yields_the_html_edition_only_and_nothing_before_a_fetch
    adapter = gutenberg_adapter_class.new
    refs = adapter.discover(gutenberg_fixtures).to_a
    assert_equal(["#{gutenberg_slug}:#{gutenberg_html}"], refs.map(&:id))
    assert_equal gutenberg_slug, refs.first.source_id
    Dir.mktmpdir { |empty| assert_empty adapter.discover(empty).to_a }
  end

  # The plain-text twin is pinned as a real specimen beside the accepted
  # file and skips by rule, counted with its note — never silently.
  def test_the_plain_text_twin_skips_by_rule_with_its_note
    skips = gutenberg_adapter_class.new.discovery_skips(gutenberg_fixtures)
    assert_equal 1, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_match(/\A#{gutenberg_ebook}-0\.txt: skipped by rule — the plain-text twin/, skips.notes.first)
    Dir.mktmpdir { |empty| assert_equal 0, gutenberg_adapter_class.new.discovery_skips(empty).skipped_by_rule }
  end

  def test_parse_yields_the_dictionary_document
    assert_kind_of Nabu::DictionaryDocument, gutenberg_document
    assert_equal gutenberg_slug, gutenberg_document.slug
    assert_equal gutenberg_language, gutenberg_document.language
    assert_equal gutenberg_entry_count, gutenberg_document.size
  end

  def test_entry_ids_are_unique_and_stable_across_independent_passes
    snapshot = lambda do
      adapter = gutenberg_adapter_class.new
      adapter.parse(adapter.discover(gutenberg_fixtures).first).map(&:entry_id)
    end
    first = snapshot.call
    assert_equal first.uniq, first
    assert_equal first, snapshot.call
  end

  def test_entry_output_is_nfc_and_non_empty
    gutenberg_document.entries.each do |entry|
      assert entry.headword.unicode_normalized?(:nfc)
      assert entry.body.unicode_normalized?(:nfc)
      refute_empty entry.body
      refute_empty entry.headword_folded
    end
  end

  # Nothing of the Gutenberg packaging reaches an entry.
  def test_no_entry_carries_the_gutenberg_packaging
    gutenberg_document.entries.each { |entry| refute_match(/Gutenberg/i, entry.body) }
  end

  def test_fetch_downloads_the_html_from_the_mirror_and_honors_not_modified
    stub_request(:get, gutenberg_mirror_url).to_return(
      status: 200, body: File.binread(File.join(gutenberg_fixtures, gutenberg_html)),
      headers: { "Last-Modified" => "Mon, 28 Oct 2024 21:56:32 GMT" }
    )
    Dir.mktmpdir do |workdir|
      report = gutenberg_adapter_class.new.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_match(/\A\h{64}\z/, report.sha)
      assert_equal 1, gutenberg_adapter_class.new.discover(workdir).count

      stub_request(:get, gutenberg_mirror_url)
        .with(headers: { "If-Modified-Since" => "Mon, 28 Oct 2024 21:56:32 GMT" })
        .to_return(status: 304)
      assert_equal report.sha, gutenberg_adapter_class.new.fetch(workdir).sha, "a 304 keeps the pinned sha"
    end
  end

  def test_fetch_wraps_http_failure_in_fetch_error
    stub_request(:get, gutenberg_mirror_url).to_return(status: 503)
    Dir.mktmpdir { |workdir| assert_raises(Nabu::FetchError) { gutenberg_adapter_class.new.fetch(workdir) } }
  end

  def test_probe_target_heads_the_mirror_file
    assert_equal :http_zip, gutenberg_adapter_class.remote_probe_strategy
    target = sole(gutenberg_adapter_class.http_probe_targets)
    assert_equal gutenberg_mirror_url, target.zip_url
    assert_nil target.metadata_url
    assert_equal Nabu::FileFetch::STATE_FILE, target.state_file
  end

  def test_loading_the_fixture_twice_is_idempotent_with_stable_urns
    db = store_test_db
    source = Nabu::Store::Source.create(
      slug: gutenberg_slug, name: gutenberg_slug, adapter_class: gutenberg_adapter_class.name,
      license: gutenberg_adapter_class.manifest.license, license_class: "open"
    )
    load = lambda do
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(gutenberg_adapter_class.new, workdir: gutenberg_fixtures)
    end
    first = load.call
    assert_equal 0, first.errored
    urns = db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    load.call
    assert_equal urns, db[:dictionary_entries].order(:urn).select_map(%i[urn revision])
    assert_equal gutenberg_entry_count, urns.size
    assert(urns.all? { |urn, _| urn.start_with?("urn:nabu:dict:#{gutenberg_slug}:") })
  end

  def test_registry_row_exists_unwired_with_manual_sync_policy
    entry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))[gutenberg_slug]
    refute_nil entry, "config/sources/ registers #{gutenberg_slug}"
    assert_equal gutenberg_adapter_class, entry.adapter_class
    assert_equal "manual", entry.sync_policy
  end
end
