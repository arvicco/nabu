# frozen_string_literal: true

require "test_helper"
require "json"

# The sefaria-lexicons feature module: the ONE download of Sefaria's public
# MongoDB dump for every Sefaria lexicon shelf. Its fetch runs against a
# small tar.gz packed in the test from the module fixture's real BSON (the
# dump's own member layout, ./dump/sefaria/<collection>.bson) — WebMock
# only.
class SefariaLexiconsTest < Minitest::Test
  DUMP = Nabu::SefariaLexiconFetch::DUMP_URL
  FIXTURES = Nabu::TestSupport.fixtures("sefaria-lexicons")
  STAMP = "Sat, 12 Dec 2026 01:40:45 GMT"
  SHELVES = %w[bdb-full bdb-aramaic jastrow klein sefer-hashorashim levita-animadversions krupnik
               ben-yehuda-dictionary].freeze

  def fixture_raws
    File.open(File.join(FIXTURES, "lexicon_entry.bson"), "rb") { |io| Nabu::BsonReader.each_raw(io).to_a }
  end

  # A dump tarball whose lexicon_entry member is +raws+ (default: the
  # whole fixture).
  def dump_bytes(raws = fixture_raws)
    Dir.mktmpdir do |dir|
      collection = File.join(dir, "dump", "sefaria")
      FileUtils.mkdir_p(collection)
      File.binwrite(File.join(collection, "lexicon_entry.bson"), raws.join)
      FileUtils.cp(File.join(FIXTURES, "lexicon.bson"), collection)
      File.write(File.join(collection, "texts.bson"), "") # a rejected member beside them
      archive = File.join(dir, "dump_small.tar.gz")
      Nabu::Shell.run("tar", "-czf", archive, "-C", dir, "./dump")
      File.binread(archive)
    end
  end

  def pin(dir) = JSON.parse(File.read(File.join(dir, Nabu::SefariaLexiconFetch::STATE_FILE)))

  # --- shape ----------------------------------------------------------------------

  def test_manifest_and_module_shape
    klass = Nabu::Adapters::SefariaLexicons
    assert_equal "sefaria-lexicons", klass.manifest.id
    assert_equal DUMP, klass.manifest.upstream_url
    assert_equal "nc", klass.manifest.license_class, "the strictest licence of the shelves that read it"
    assert_equal %w[lexicon_entry.bson lexicon.bson .sefaria-lexicon.json], klass.materialized_paths
    Dir.mktmpdir { |dir| assert_empty klass.new.discover(dir).to_a, "a feature module mints no documents" }
    target = klass.http_probe_targets.first
    assert_equal [DUMP, Nabu::SefariaLexiconFetch::STATE_FILE], [target.zip_url, target.state_file]
  end

  def test_registry_carries_the_module_row_and_every_shelf_requires_it
    registry = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))
    row = registry["sefaria-lexicons"]
    assert_equal "module", row.kind
    assert_equal Nabu::Adapters::SefariaLexicons, row.adapter_class
    SHELVES.each { |slug| assert_equal ["sefaria-lexicons"], registry[slug].requires, slug }
  end

  # --- fetch ----------------------------------------------------------------------

  def test_fetch_keeps_both_members_verbatim_with_the_per_lexicon_census
    stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes, headers: { "Last-Modified" => STAMP })
    Dir.mktmpdir do |dir|
      report = Nabu::Adapters::SefariaLexicons.new.fetch(dir)
      assert_match(/\A\h{64}\z/, report.sha)
      %w[lexicon_entry.bson lexicon.bson].each do |name|
        assert_equal File.binread(File.join(FIXTURES, name)), File.binread(File.join(dir, name)), "#{name} verbatim"
      end
      assert_equal %w[.sefaria-lexicon.json lexicon.bson lexicon_entry.bson], Dir.children(dir).sort,
                   "no other member of the dump lands"
      held = pin(dir)
      assert_equal [STAMP, report.sha, 38], held.values_at("last_modified", "sha256", "entries")
      assert_equal({ "Animadversions by Elias Levita on Sefer HaShorashim" => 3, "BDB Aramaic Dictionary" => 3,
                     "BDB Augmented Strong" => 1, "BDB Dictionary" => 5, "Ben Yehuda Dictionary" => 4,
                     "Halachic Terminology" => 1, "Jastrow Dictionary" => 6, "Klein Dictionary" => 5,
                     "Kovetz Yesodot VaChakirot" => 1, "Krupnik Dictionary" => 6, "Sefer HaShorashim" => 3 },
                   held.fetch("lexicons"))
      assert_match(/\A11 lexicons, 38 entries\z/, report.notes)
    end
  end

  def test_a_304_holds_still_and_an_unchanged_recut_leaves_the_tree_alone
    stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes, headers: { "Last-Modified" => STAMP })
    Dir.mktmpdir do |dir|
      first = Nabu::Adapters::SefariaLexicons.new.fetch(dir)
      stub_request(:get, DUMP).with(headers: { "If-Modified-Since" => STAMP }).to_return(status: 304)
      not_modified = Nabu::Adapters::SefariaLexicons.new.fetch(dir)
      assert_equal [first.sha, "dump not modified"], [not_modified.sha, not_modified.notes]

      later = "Sun, 13 Dec 2026 01:40:45 GMT"
      WebMock.reset!
      stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes, headers: { "Last-Modified" => later })
      mtime = File.mtime(File.join(dir, "lexicon_entry.bson"))
      recut = Nabu::Adapters::SefariaLexicons.new.fetch(dir)
      assert_equal first.sha, recut.sha
      assert_match(/\(unchanged\)\z/, recut.notes)
      assert_equal mtime, File.mtime(File.join(dir, "lexicon_entry.bson")), "the live file never moved"
      assert_equal later, pin(dir).fetch("last_modified"), "the pin re-stamps Last-Modified"
    end
  end

  # The keep-half breaker: any held lexicon falling under half its count
  # aborts before the tree moves; --force accepts the shrink.
  def test_a_lexicon_shrinking_below_half_trips_the_breaker
    stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes)
    Dir.mktmpdir do |dir|
      Nabu::Adapters::SefariaLexicons.new.fetch(dir)
      before = File.binread(File.join(dir, "lexicon_entry.bson"))
      jastrow_once = false
      shrunk = fixture_raws.select do |raw|
        next true unless Nabu::BsonReader.decode(raw)["parent_lexicon"] == "Jastrow Dictionary"

        !jastrow_once && (jastrow_once = true)
      end
      WebMock.reset!
      stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes(shrunk))
      error = assert_raises(Nabu::SyncAborted) { Nabu::Adapters::SefariaLexicons.new.fetch(dir) }
      assert_equal [6, 5], [error.existing_count, error.would_withdraw_count]
      assert_equal before, File.binread(File.join(dir, "lexicon_entry.bson")), "the tree never moved"
      Nabu::Adapters::SefariaLexicons.new.fetch(dir, force: true)
      assert_equal 1, pin(dir).dig("lexicons", "Jastrow Dictionary")
    end
  end

  def test_an_empty_collection_and_an_http_failure_are_fetch_errors
    stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes([]))
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) { Nabu::Adapters::SefariaLexicons.new.fetch(dir) }
      assert_match(/lexicon_entry collection is empty/, error.message)
    end
    WebMock.reset!
    stub_request(:get, DUMP).to_return(status: 500)
    Dir.mktmpdir { |dir| assert_raises(Nabu::FetchError) { Nabu::Adapters::SefariaLexicons.new.fetch(dir) } }
  end

  # The family end to end: one module fetch, then every shelf pins and
  # parses its own lexicon offline.
  def test_one_module_fetch_serves_every_shelf
    stub_request(:get, DUMP).to_return(status: 200, body: dump_bytes, headers: { "Last-Modified" => STAMP })
    Dir.mktmpdir do |root|
      module_report = Nabu::Adapters::SefariaLexicons.new.fetch(File.join(root, "sefaria-lexicons"))
      counts = SHELVES.to_h do |slug|
        adapter = Nabu::SourceRegistry.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "sources"))[slug]
                                      .adapter_class.new
        workdir = File.join(root, slug)
        assert_equal module_report.sha, adapter.fetch(workdir).sha
        [slug, adapter.parse(adapter.discover(workdir).first).size]
      end
      assert_equal({ "bdb-full" => 5, "bdb-aramaic" => 3, "jastrow" => 6, "klein" => 5, "sefer-hashorashim" => 3,
                     "levita-animadversions" => 3, "krupnik" => 6, "ben-yehuda-dictionary" => 4 },
                   counts)
      assert_requested(:get, DUMP, times: 1)
    end
  end
end
