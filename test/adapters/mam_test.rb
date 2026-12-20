# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Adapters
  # Nabu::Adapters::Mam — Miqra according to the Masorah, the Aleppo-based
  # Masoretic edition, a second Masoretic text beside oshb/bhsa. Fixtures
  # are a byte-verbatim trim of bdenckla/MAM-basics@66e86d98
  # MAM-morphhb/MAPM.xml (Gen 1, Exod 20, Ps 23, Ruth 1+3, Isa 66, Jer 10,
  # Dan 2 — the README says why each). The NFC-exemption seam is exercised
  # by the conformance suite over these genuinely non-NFC verses.
  class MamTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("mam")
    MAPM = File.join(FIXTURES, "MAM-morphhb", "MAPM.xml")

    def conformance_adapter
      Nabu::Adapters::Mam.new
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "mam"
    end

    # -- registry -------------------------------------------------------------

    def test_registry_resolves_mam_unwired_and_manual
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["mam"]
      refute_nil entry, "mam must be registered in config/sources/"
      refute entry.wired, "wired: false until the first real sync is verified"
      assert_equal "manual", entry.sync_policy
      assert_equal "mam", entry.adapter_class.manifest.id
    end

    def test_manifest_carries_the_cc_by_sa_grant_and_the_attribution
      manifest = Nabu::Adapters::Mam.manifest
      assert_equal "attribution", manifest.license_class
      assert_includes manifest.license, "CC-BY-SA 4.0"
      assert_includes manifest.license, "Hebrew Wikisource"
      assert_includes manifest.license,
                      "https://en.wikisource.org/wiki/User:Dovi/Miqra_according_to_the_Masorah#beginning"
      assert_equal "mam-osis", manifest.parser_family
    end

    # -- discover -------------------------------------------------------------

    def test_discover_yields_one_ref_per_book_div_sorted_all_on_the_one_file
      refs = conformance_adapter.discover(FIXTURES).to_a
      assert_equal %w[
        urn:nabu:mam:dan urn:nabu:mam:exod urn:nabu:mam:gen urn:nabu:mam:isa
        urn:nabu:mam:jer urn:nabu:mam:ps urn:nabu:mam:ruth
      ], refs.map(&:id)
      assert_equal(%w[Dan Exod Gen Isa Jer Ps Ruth], refs.map { |ref| ref.metadata["book"] })
      assert_equal [File.expand_path(MAPM)], refs.map(&:path).uniq
    end

    def test_discover_yields_nothing_without_the_book_file
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    def test_fixture_verse_count_matches_the_trim
      total = conformance_adapter.discover(FIXTURES).sum { |ref| conformance_adapter.parse(ref).passages.size }
      assert_equal File.read(MAPM).scan('<verse osisID="').size, total, "one passage per verse milestone"
      assert_equal 201, total
    end

    # -- byte-verbatim storage + folded findability, end to end ---------------

    def test_exod_20_2_survives_the_load_byte_identical
      catalog = store_test_db
      Nabu::Store::Loader.new(db: catalog, source: mam_source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)

      stored = catalog[:passages].where(urn: "urn:nabu:mam:exod:20.2").first
      refute_nil stored
      refute stored[:text].unicode_normalized?(:nfc),
             "the stored bytes keep MAM's mark order (dual cantillation, CGJ) that NFC would rewrite"
      parsed = parse_urn("urn:nabu:mam:exod").passages.find { |p| p.urn == "urn:nabu:mam:exod:20.2" }
      assert_equal parsed.text.bytes, stored[:text].bytes, "storage is byte-transparent"
    end

    def test_folded_hebrew_lookup_finds_the_pointed_verse
      catalog = store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::Store::Loader.new(db: catalog, source: mam_source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)

      hits = Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext).run("בראשית")
      assert_includes hits.map(&:urn), "urn:nabu:mam:gen:1.1"
    ensure
      fulltext&.disconnect
    end

    # -- idempotency ----------------------------------------------------------

    def test_double_load_is_idempotent
      catalog = store_test_db
      source = mam_source
      first = Nabu::Store::Loader.new(db: catalog, source: source)
                                 .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal 7, first.added
      assert_equal 0, first.errored

      counts = [catalog[:documents].count, catalog[:passages].count]
      revisions = catalog[:documents].select_hash(:urn, :revision)
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
      assert_equal revisions, catalog[:documents].select_hash(:urn, :revision),
                   "unchanged books must not fake content revisions"
    end

    # -- documents ------------------------------------------------------------

    def test_documents_carry_the_book_code_title_and_hebrew_metadata
      document = parse_urn("urn:nabu:mam:ruth")
      assert_equal "hbo", document.language
      assert_equal "Ruth", document.title
      assert_equal({ "book" => "Ruth", "hebrew_title" => "רות", "book_groups" => ["כתובים"] }, document.metadata)
    end

    def test_daniel_is_aramaic_by_its_verse_majority
      assert_equal "arc", parse_urn("urn:nabu:mam:dan").language
    end

    private

    def parse_urn(urn)
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id == urn }
      adapter.parse(ref)
    end

    def mam_source
      Nabu::Store::Source.create(
        slug: "mam", name: "Miqra according to the Masorah",
        adapter_class: "Nabu::Adapters::Mam", license_class: "attribution"
      )
    end
  end
end
