# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # kaufman-pmed — Kaufman & Justeson's Preliminary Mayan Etymological
  # Dictionary (2003) in the lexibank CLDF edition (lexibank/kaufmanpmed),
  # a declaration over the lexibank-cldf family pinned to one commit through
  # GitHub's commit-addressed archive. Fixture recipe and the delivery-grain
  # census: test/fixtures/kaufman-pmed/README.md. No passage conformance
  # suite — a pure dictionary source (the iecor/westoldturkic precedent);
  # the family's own tests pin the shared machinery.
  class KaufmanPmedTest < Minitest::Test
    include StoreTestDB

    KLASS = Nabu::Adapters::KaufmanPmed
    FIXTURES = Nabu::TestSupport.fixtures("kaufman-pmed")
    COMMIT = "c29bbfb1bcd1f7d211cc72047e9dcb32e86db930"

    def adapter(**) = KLASS.new(**)
    def document = @document ||= adapter.parse(adapter.discover(FIXTURES).first)
    def entry(id) = document.find { |e| e.entry_id == id } || flunk("set #{id} missing")

    # --- declaration --------------------------------------------------------------

    def test_the_declaration_is_a_cc_by_lexibank_cldf_dictionary
      manifest = KLASS.manifest
      assert_equal "kaufman-pmed", manifest.id
      assert_equal "lexibank-cldf", manifest.parser_family
      assert_equal "attribution", manifest.license_class
      assert_match(/\ACC BY 4\.0 \(README verbatim: "This dataset is licensed under a CC-BY-4\.0 license"/,
                   manifest.license)
      assert_includes manifest.license, "Kaufman"
      assert_equal "https://github.com/lexibank/kaufmanpmed", manifest.upstream_url
      assert_equal :dictionary, KLASS.content_kind
      assert KLASS.reflex_bearing?
      assert_equal "myn", KLASS.dataset.language
    end

    def test_the_fetch_is_pinned_to_one_commit_archive
      release = KLASS.dataset.release
      assert_kind_of Nabu::Adapters::LexibankCldf::CommitArchive, release
      assert_equal COMMIT, release.commit
      assert_equal "https://codeload.github.com/lexibank/kaufmanpmed/zip/#{COMMIT}", release.url
      assert_equal "71c3808a6b90749dbc8efac50165bd4256f310293a69b51bfc6924d817918073", release.sha256
      assert_equal :http_zip, KLASS.remote_probe_strategy
    end

    # --- discover → parse ------------------------------------------------------------

    def test_one_bundle_one_shelf_one_entry_per_judged_set
      assert_equal ["kaufman-pmed:cldf"], adapter.discover(FIXTURES).map(&:id)
      assert_equal "kaufman-pmed", document.slug
      assert_equal "myn", document.language
      assert_equal %w[153 426 2064], document.map(&:entry_id)
      assert_equal ["*xiib'", "*jool.oom", "*7alVj"], document.map(&:headword)
      # 426 judges CHJ-cabeza-1 and QEQe-cabeza-1 twice each — upstream's
      # cognates.csv verbatim, one reflex per judgment.
      assert_equal(7 + 29 + 2, document.sum { |e| e.reflexes.size })
      assert(document.all? { |e| e.body.unicode_normalized?(:nfc) })
    end

    def test_the_proto_mayan_set_carries_its_reconstruction_and_semantic_field
      male = entry("153")
      assert_equal "male//", male.gloss
      assert_includes male.body, "reconstruction: proto-Mayan *xiib'"
      assert_includes male.body, "semantic field: KINSHIP & SOCIAL ORGANIZATION"
      assert_equal %w[YUK EpM pCh MCH TUZ TZO TZE].size, male.reflexes.size
    end

    # The varieties the lect registry holds land on their nodes; the rest
    # stay display-only (Glottocode, or the namespaced proto code).
    def test_registry_varieties_carry_their_codes_and_the_rest_stay_display_only
      male = entry("153")
      epm = male.reflexes.find { |r| r.lang_name == "Epigraphic Mayan" }
      assert_equal %w[emy emy], [epm.lang_code, epm.language]
      yuk = male.reflexes.find { |r| r.lang_name.start_with?("Yukateko") }
      assert_equal ["yuca1254", nil, "xiib' (+m)"], [yuk.lang_code, yuk.language, yuk.word]
      pch = male.reflexes.find { |r| r.lang_name == "proto-Ch\\'olan" }
      assert_equal ["kaufman-pmed-pCh", nil], [pch.lang_code, pch.language],
                   "a reconstructed variety never wears its family's Glottocode"
      qeq = entry("426").reflexes.select { |r| r.lang_code == "kek" }
      assert_equal ["Eastern (Lanqui*n and Cahabo*n)", "Q'eqchi7",
                    "Western (Coba*n, Chamelco)"], qeq.map(&:lang_name).uniq.sort,
                   "Q'eqchi' and its dialects all land on kek"
    end

    def test_the_varieties_map_names_only_registry_nodes
      assert_equal({ "EpM" => "emy", "EpMCh" => "emy", "EpMYu" => "emy", "CHT" => "myn-chl",
                     "QEQ" => "kek", "QEQcah" => "kek", "QEQcha" => "kek", "QEQe" => "kek",
                     "QEQlan" => "kek", "QEQw" => "kek" }, KLASS.dataset.varieties)
      registry = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      (KLASS.dataset.varieties.values.uniq + [KLASS.dataset.language]).each do |code|
        assert registry.lect(registry.resolve(code)), "#{code} resolves to a registry node"
      end
    end

    def test_the_comment_and_the_level_label_ride_the_body
      head = entry("426")
      assert_includes head.body, "comment: not found in either Y or Ch"
      assert_includes head.body, "set: Hue+pEM[EM+Hue]\t*jool.oom"
      assert_includes head.body, "reconstruction: HuepEM *jool.oom"
    end

    def test_entry_ids_are_stable_across_two_parses
      again = adapter.parse(adapter.discover(FIXTURES).first).map(&:entry_id)
      assert_equal document.map(&:entry_id), again
    end

    # --- grains ---------------------------------------------------------------------------

    def test_the_raw_plaintext_is_a_rejected_grain_skipped_by_rule
      skips = adapter.discovery_skips(FIXTURES)
      assert_equal 1, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
      assert_equal 1, skips.notes.size
      assert_match(%r{not ingested: raw/\z}, skips.notes.first)
    end

    def test_the_census_counts_the_set_without_judgments
      census = adapter.census(adapter.discover(FIXTURES).first)
      assert_equal 3, census[:sets_minted]
      assert_equal 1, census[:sets_without_judgments]
    end

    # --- loader -----------------------------------------------------------------------------

    def test_loads_through_the_dictionary_loader_idempotently
      Dir.mktmpdir do |canonical_root|
        db = store_test_db
        source = Nabu::Store::Source.create(
          slug: "kaufman-pmed", name: "kaufman-pmed", adapter_class: KLASS.name, license: "CC BY 4.0",
          license_class: "attribution", upstream_url: KLASS.manifest.upstream_url, enabled: false
        )
        loader = Nabu::Store::DictionaryLoader.new(
          db: db, source: source, ledger: ledger_test_db,
          language_shelf_dir: File.join(canonical_root, Nabu::LanguageShelf::SLUG)
        )
        report = loader.load_from(adapter, workdir: FIXTURES)
        assert_equal 3, report.added
        assert_equal 0, report.errored
        assert_equal "urn:nabu:dict:kaufman-pmed:153", db[:dictionary_entries].where(entry_id: "153").get(:urn)
        reflexes = db[:dictionary_reflexes].count
        second = loader.load_from(adapter, workdir: FIXTURES)
        assert_equal 0, second.added + second.updated + second.withdrawn
        assert_equal reflexes, db[:dictionary_reflexes].count
      end
    end

    # --- fetch (WebMock only) ----------------------------------------------------------------

    def zip_body
      Dir.mktmpdir do |dir|
        top = File.join(dir, "kaufmanpmed-#{COMMIT}")
        FileUtils.mkdir_p(top)
        FileUtils.cp_r(File.join(FIXTURES, "cldf"), top)
        FileUtils.cp_r(File.join(FIXTURES, "raw"), top)
        zip = File.join(dir, "archive.zip")
        Dir.chdir(dir) { Nabu::Shell.run("zip", "-q", "-r", zip, File.basename(top)) }
        File.binread(zip)
      end
    end

    def test_fetch_refuses_an_archive_that_misses_the_pin_and_lands_one_that_matches
      body = zip_body
      stub_request(:get, KLASS.dataset.release.url).to_return(status: 200, body: body)
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
        assert_match(/sha256 pin/, error.message)
        assert_empty(Dir.children(workdir).reject { |child| child.start_with?(".") })
      end
      Dir.mktmpdir do |workdir|
        adapter(pin: Digest::SHA256.hexdigest(body)).fetch(workdir)
        assert File.file?(File.join(workdir, "cldf", "forms.csv")), "the archive's single top dir flattens"
        assert_equal 1, adapter.discovery_skips(workdir).skipped_by_rule
      end
    end

    # --- registry -----------------------------------------------------------------------------

    def test_registered_live_and_manual_on_the_etym_and_americas_desks
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["kaufman-pmed"]
      refute_nil entry
      assert_equal KLASS, entry.adapter_class
      assert entry.wired, "live since the verified first sync of 2026-12-11"
      assert_equal "manual", entry.sync_policy
      assert_equal %w[americas etym], entry.axes.sort
    end
  end
end
