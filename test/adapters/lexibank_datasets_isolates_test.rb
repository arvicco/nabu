# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The lexibank-cldf intake for language isolates: two CC BY 4.0 dataset
# declarations over the family (lexibank_cldf_test.rb /
# lexibank_cldf_parser_test.rb pin the machinery), each pinned to its latest
# tag's commit through GitHub's commit-addressed archive. Per dataset: the
# declaration, the real trimmed fixture's discover → parse round trip, the
# rejected grains, the loader's idempotency, the pinned fetch and the unwired
# registry row. Fixture recipes: test/fixtures/<slug>/README.md.
class LexibankDatasetsIsolatesTest < Minitest::Test
  include StoreTestDB

  Expect = Data.define(:klass, :language, :entry_ids, :headwords, :reflexes, :skips, :census, :top)

  EXPECTED = [
    Expect.new(klass: Nabu::Adapters::Leeainu, language: "ain", entry_ids: %w[i-1 fire-1 fire-2],
               headwords: %w[I fire fire], reflexes: 35, skips: 1,
               census: { sets_minted: 3, forms_unjudged: 1 }, top: %w[cldf raw]),
    Expect.new(klass: Nabu::Adapters::Northperulex, language: "sai", entry_ids: %w[866 2928 2945],
               headwords: %w[momo water water], reflexes: 8, skips: 2,
               census: { sets_minted: 3, forms_unjudged: 0 }, top: %w[analysis cldf raw])
  ].freeze

  def fixtures(expect) = Nabu::TestSupport.fixtures(expect.klass.dataset.slug)

  def parsed(expect)
    adapter = expect.klass.new
    adapter.parse(adapter.discover(fixtures(expect)).first)
  end

  def set(klass, id)
    parsed(EXPECTED.find { |e| e.klass == klass }).find { |entry| entry.entry_id == id } || flunk("set #{id} missing")
  end

  # --- declarations ---------------------------------------------------------------------

  def test_each_declaration_is_a_cc_by_lexibank_cldf_dictionary_pinned_to_a_tag_commit
    EXPECTED.each do |expect|
      manifest = expect.klass.manifest
      slug = expect.klass.dataset.slug
      assert_equal slug, manifest.id
      assert_equal "lexibank-cldf", manifest.parser_family, slug
      assert_equal "attribution", manifest.license_class, slug
      assert_match(/\ACC BY 4\.0 \(README verbatim: "This dataset is licensed under a CC-BY-4\.0 license"/,
                   manifest.license, slug)
      assert_includes manifest.license, "Attribution 4.0 International", slug
      assert_equal expect.language, expect.klass.dataset.language, slug
      release = expect.klass.dataset.release
      assert_kind_of Nabu::Adapters::LexibankCldf::CommitArchive, release, slug
      assert_equal "https://github.com/lexibank/#{slug}", release.repo_url
      assert_equal :http_zip, expect.klass.remote_probe_strategy
    end
  end

  # --- fixtures: discover → parse ---------------------------------------------------------

  def test_each_fixture_discovers_one_bundle_and_parses_its_sets
    EXPECTED.each do |expect|
      slug = expect.klass.dataset.slug
      assert_equal ["#{slug}:cldf"], expect.klass.new.discover(fixtures(expect)).map(&:id)
      document = parsed(expect)
      assert_equal expect.language, document.language
      assert_equal expect.entry_ids, document.map(&:entry_id), slug
      assert_equal expect.headwords, document.map(&:headword), slug
      assert_equal expect.reflexes, document.sum { |entry| entry.reflexes.size }, slug
      assert(document.all? { |entry| entry.reflexes.all? { |r| r.word.unicode_normalized?(:nfc) } }, slug)
      adapter = expect.klass.new
      assert_equal expect.census, adapter.census(adapter.discover(fixtures(expect)).first), slug
    end
  end

  def test_rejected_grains_are_skipped_by_rule_with_their_specimens_pinned
    EXPECTED.each do |expect|
      skips = expect.klass.new.discovery_skips(fixtures(expect))
      assert_equal expect.skips, skips.skipped_by_rule, expect.klass.dataset.slug
      assert(skips.notes.all? { |note| note.include?("not ingested") })
    end
  end

  def test_entry_ids_are_unique_and_stable_across_two_parses
    EXPECTED.each do |expect|
      first = parsed(expect).map(&:entry_id)
      assert_equal first.uniq, first
      assert_equal first, parsed(expect).map(&:entry_id)
    end
  end

  # --- dataset-specific spot checks -------------------------------------------------------

  def test_leeainu_sends_the_sakhalin_dialects_to_the_registry_variety
    fire = set(Nabu::Adapters::Leeainu, "fire-2")
    by_name = fire.reflexes.to_h { |r| [r.lang_name, [r.lang_code, r.language, r.word]] }
    assert_equal ["ain-sak", "ain-sak", "'uɴci"], by_name["Ochiho"], "Glottocode-only sakh1245 → ain-sak"
    assert_equal ["ain", "ain", "'únci"], by_name["Sôya"], "the Hokkaido rows keep their ISO ain"
    hokkaido = set(Nabu::Adapters::Leeainu, "fire-1")
    assert(hokkaido.reflexes.all? { |r| r.language == "ain" })
    assert_includes fire.body, "no reconstruction in this dataset — the concept heads the set"
  end

  # The six varieties upstream gives only a Glottocode take the registry
  # nodes minted for them on 2026-12-24 (each a node of the nabu-lects
  # northern Peru package, read on the registry: sai-bor:pro through the
  # sai-bor-pro codemap row, sai-coe, sai-and, hib, sai-peb, sai-yri).
  def test_northperulex_puts_its_glottocode_only_varieties_on_their_registry_codes
    assert_equal({ "Proto-Bora-Muinane" => "sai-bor-pro", "Coeruna" => "sai-coe",
                   "MiranhaCarapana-Tapuya" => "sai-and", "Chibito" => "hib", "Pebas" => "sai-peb",
                   "Juri" => "sai-yri" }, Nabu::Adapters::Northperulex.dataset.varieties)
  end

  def test_northperulex_heads_with_proto_bora_muinane_and_keeps_isolates_on_their_iso_codes
    name = set(Nabu::Adapters::Northperulex, "866")
    assert_equal "momo", name.headword, "the declared proto row heads its set"
    assert_equal %w[oca boa bmr], name.reflexes.map(&:language)
    urarina = set(Nabu::Adapters::Northperulex, "2945").reflexes.first
    assert_equal %w[ura ura], [urarina.lang_code, urarina.language]
    assert_equal Nabu::Normalize.nfc("aʰkaɨ́"), urarina.word
  end

  # --- loader round trip -------------------------------------------------------------------

  def test_each_dataset_loads_through_the_dictionary_loader_idempotently
    EXPECTED.each do |expect|
      Dir.mktmpdir do |canonical_root|
        db = store_test_db
        slug = expect.klass.dataset.slug
        source = Nabu::Store::Source.create(
          slug: slug, name: slug, adapter_class: expect.klass.name, license: "CC BY 4.0",
          license_class: "attribution", upstream_url: expect.klass.manifest.upstream_url, enabled: false
        )
        loader = Nabu::Store::DictionaryLoader.new(
          db: db, source: source, ledger: ledger_test_db,
          language_shelf_dir: File.join(canonical_root, Nabu::LanguageShelf::SLUG)
        )
        adapter = expect.klass.new
        report = loader.load_from(adapter, workdir: fixtures(expect))
        assert_equal expect.entry_ids.size, report.added, slug
        assert_equal 0, report.errored, slug
        assert_equal expect.reflexes, db[:dictionary_reflexes].count, slug
        second = loader.load_from(adapter, workdir: fixtures(expect))
        assert_equal 0, second.added + second.updated + second.withdrawn, slug
      end
    end
  end

  # --- fetch (WebMock only) -------------------------------------------------------------------

  def zip_body(expect)
    Dir.mktmpdir do |dir|
      top = File.join(dir, "#{expect.klass.dataset.slug}-#{expect.klass.dataset.release.commit}")
      FileUtils.mkdir_p(top)
      expect.top.each { |grain| FileUtils.cp_r(File.join(fixtures(expect), grain), top) }
      zip = File.join(dir, "archive.zip")
      Dir.chdir(dir) { Nabu::Shell.run("zip", "-q", "-r", zip, File.basename(top)) }
      File.binread(zip)
    end
  end

  def test_fetch_refuses_an_archive_that_misses_the_pin_and_lands_one_that_matches
    EXPECTED.each do |expect|
      body = zip_body(expect)
      stub_request(:get, expect.klass.dataset.release.url).to_return(status: 200, body: body)
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { expect.klass.new.fetch(workdir) }
        assert_match(/sha256 pin/, error.message)
        assert_empty(Dir.children(workdir).reject { |child| child.start_with?(".") })
      end
      Dir.mktmpdir do |workdir|
        adapter = expect.klass.new(pin: Digest::SHA256.hexdigest(body))
        adapter.fetch(workdir)
        assert File.file?(File.join(workdir, "cldf", "forms.csv")), "the archive's single top dir flattens"
        assert_equal expect.skips, adapter.discovery_skips(workdir).skipped_by_rule
      end
    end
  end

  # --- registry -----------------------------------------------------------------------------

  def test_each_dataset_is_registered_wired_and_manual_on_the_etym_desk
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    EXPECTED.each do |expect|
      slug = expect.klass.dataset.slug
      entry = registry[slug]
      refute_nil entry, "#{slug} must be registered in config/sources/"
      assert_equal expect.klass, entry.adapter_class
      assert entry.wired, "#{slug}: wired once the first sync was verified"
      assert_equal "manual", entry.sync_policy
      assert_includes entry.axes, "etym", slug
    end
  end
end
