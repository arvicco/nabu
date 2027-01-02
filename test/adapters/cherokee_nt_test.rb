# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "yaml"
require "support/adapter_conformance"

module Adapters
  # cherokee-nt — the Cherokee New Testament of 1860 in Sequoyah's
  # syllabary, from getBible's whole-translation JSON (che1860: the
  # CherokeeNewTestament.org electronic text as CrossWire SWORD module 2.0,
  # KJV versification). The getbible-json family: one document per book
  # (urn …:<OSIS code downcased>), passages <chapter>.<verse>. Fixture: the
  # real envelope trimmed at book boundaries (Matthew ch. 1, John ch. 1,
  # 3 John whole).
  class CherokeeNtTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB

    FIXTURES = Nabu::TestSupport.fixtures("cherokee-nt")
    URN = "urn:nabu:cherokee-nt"
    URL = "https://api.getbible.net/v2/che1860.json"
    ADAPTER = Nabu::Adapters::CherokeeNt

    # The outside copy: the source text of CherokeeNewTestament.org
    # (github.com/CherokeeLanguage/CherokeeNewTestament.org,
    # reference/chr/cnt-chr-case-marked.txt, read 2026-12-30), whose
    # capitals are marked with U+0332 under the letter — with the marks
    # removed, its John 1:1 and Matthew 1:1 are these strings.
    JOHN_1_1 = "ᏗᏓᎴᏂᏍᎬ ᎧᏃᎮᏛ ᎡᎮᎢ, ᎠᎴ ᎾᏍᎩ ᎧᏃᎮᏛ ᎤᏁᎳᏅᎯ ᎢᏧᎳᎭ ᎠᏁᎮᎢ, ᎠᎴ ᎾᏍᎩ ᎧᏃᎮᏛ ᎤᏁᎳᏅᎯ ᎨᏎᎢ."
    MATTHEW_1_1 = "ᎯᎠ ᎪᏪᎵ ᎧᏃᎮᎭ ᏧᏁᏢᏔᏅᏒ ᏥᏌ ᎦᎶᏁᏛ, ᏕᏫ ᎤᏪᏥ, ᎡᏆᎭᎻ ᎤᏪᏥ."

    def conformance_adapter = ADAPTER.new
    def conformance_workdir = FIXTURES
    def conformance_expected_source_id = "cherokee-nt"

    def documents
      @documents ||= conformance_adapter.discover(FIXTURES).map { |ref| conformance_adapter.parse(ref) }
    end

    def doc(code) = documents.find { |d| d.urn == "#{URN}:#{code}" } || flunk("#{code} missing")

    def verse(code, ref) = doc(code).find { |p| p.urn == "#{URN}:#{code}:#{ref}" } || flunk("#{code} #{ref} missing")

    # --- discover ---------------------------------------------------------------

    def test_discovers_one_document_per_book_in_upstream_order
      refs = conformance_adapter.discover(FIXTURES).to_a
      assert_equal %W[#{URN}:matt #{URN}:john #{URN}:3john], refs.map(&:id)
      assert_equal([40, 43, 64], refs.map { |r| r.metadata["book_nr"] })
    end

    def test_discover_of_an_unfetched_workdir_yields_nothing
      Dir.mktmpdir { |dir| assert_empty conformance_adapter.discover(dir).to_a }
    end

    # getBible's per-book and per-chapter endpoints are rejected delivery
    # grains — pinned as real specimens, counted by rule, never parsed.
    def test_rejected_getbible_grains_are_skipped_by_rule
      skips = conformance_adapter.discovery_skips(FIXTURES)
      assert_equal 2, skips.skipped_by_rule
      assert_equal 0, skips.unrecognized
    end

    # --- parse ------------------------------------------------------------------

    def test_john_and_matthew_open_with_the_verses_of_the_outside_copy
      assert_equal JOHN_1_1, verse("john", "1.1").text
      assert_equal MATTHEW_1_1, verse("matt", "1.1").text
      assert_equal "chr", doc("john").language
      assert_equal "ᎣᏍᏛ ᎧᏃᎮᏛ ᏣᏂ ᎤᏬᏪᎳᏅᎯ", doc("john").title, "the book's own syllabary title, verbatim"
    end

    def test_verse_counts_per_fixture_book
      assert_equal({ "matt" => 25, "john" => 51, "3john" => 14 },
                   documents.to_h { |d| [d.urn.delete_prefix("#{URN}:"), d.size] })
    end

    # The text is the syllabary alone: every letter in the Cherokee block,
    # none from the Cherokee Supplement's small letters (the 1860 print has
    # no case; the file writes every letter with the block's first range).
    def test_the_text_is_syllabary_without_small_letters
      text = documents.flat_map { |d| d.map(&:text) }.join
      letters = text.scan(/\p{L}/)
      assert_operator letters.size, :>, 4_000
      assert_empty letters.grep_v(/[Ꭰ-Ᏼ]/), "every letter in the Cherokee block's first range"
      assert_empty text.scan(/[ᏸ-ᏽꭰ-ꮿ]/)
      assert_empty text.scan(/\p{Latin}/), "the Sequoyah transliteration is not in the getBible text"
    end

    # The script posture's claim, checked on the bytes: the held text
    # classifies as the registry's cher, whole.
    def test_the_byte_check_classifies_the_text_cherokee
      texts = documents.flat_map { |d| d.map(&:text) }
      assert_equal ["cher", 1.0], Nabu::ScriptCheck.dominant(texts)
    end

    # Square brackets are the print's supplied words; they stay as typeset.
    def test_supplied_words_keep_their_brackets
      assert_includes verse("john", "1.4").text, "[ᎧᏃᎮᏛ]"
    end

    def test_leading_trailing_and_doubled_spaces_collapse
      last = verse("3john", "1.14")
      refute_match(/\A\s|\s\z|\s{2}/, last.text)
      refute_match(/\A\s/, verse("matt", "1.1").text)
    end

    def test_script_versification_and_edition_ride_metadata
      meta = doc("john").metadata
      assert_equal "John", meta["book"]
      assert_equal "nt", meta["testament"]
      assert_equal "Cher", meta["script"]
      assert_equal "KJV", meta["versification"]
      assert_includes meta["base_edition"], "originally published in 1860 by the American Bible Society"
      assert_equal({ "not_before" => 1860, "not_after" => 1860, "class" => "edition" },
                   meta["date"].slice("not_before", "not_after", "class"))
      refute meta.key?("rendering"), "the syllabary text is the print's own, not a respelling"
    end

    def test_the_edition_year_rides_the_structured_lane
      assert_equal :structured, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES["cherokee-nt"]
      refute_includes Nabu::Store::TimelineBuilder::MetadataDates::COMPOSITION, "cherokee-nt"
    end

    def test_a_malformed_file_quarantines
      Dir.mktmpdir do |dir|
        FileUtils.cp(File.join(FIXTURES, "che1860.json"), dir)
        ref = conformance_adapter.discover(dir).first
        File.write(File.join(dir, "che1860.json"), "{ not json")
        assert_raises(Nabu::ParseError) { ADAPTER.new.parse(ref) }
      end
    end

    # --- the fold and the index: the Cherokee block and its case pairs ---------

    # Unicode 8 made the old Cherokee letters capitals with small partners
    # (Ꭰ U+13A0 ↔ ꭰ U+AB70). The generic fold lowercases, so the text and a
    # typed word meet on the small letters whichever case the reader types.
    def test_the_fold_meets_capital_and_small_syllabary
      capital = Nabu::Normalize.search_form("ᎧᏃᎮᏛ", language: "chr")
      small = Nabu::Normalize.search_form("ꭷꮓꭾꮫ", language: "chr")
      assert_equal capital, small
      assert_equal "ꭷꮓꭾꮫ", capital
    end

    def test_search_finds_a_syllabary_word_typed_in_either_case
      catalog = store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "cherokee-nt", name: "Cherokee NT", adapter_class: ADAPTER.name,
                                          license_class: "open")
      Nabu::Store::Loader.new(db: catalog, source: source).load_from(ADAPTER.new, workdir: FIXTURES)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      search = Nabu::Query::Search.new(catalog: catalog, fulltext: fulltext)

      # ᏗᏓᎴᏂᏍᎬ "in the beginning" stands as a whole word in John 1:1 alone
      # in the fixture (1:2 writes ᏗᏓᎴᏂᏍᎬᎢ, another word to the index).
      assert_equal ["#{URN}:john:1.1"], search.run("ᏗᏓᎴᏂᏍᎬ").map(&:urn)
      assert_equal ["#{URN}:john:1.1"], search.run("ꮧꮣꮄꮒꮝꭼ").map(&:urn)
      assert_includes search.run("ᎧᏃᎮᏛ", limit: 100).map(&:urn), "#{URN}:john:1.14"
    ensure
      fulltext&.disconnect
    end

    # --- postures + registry --------------------------------------------------------

    def test_manifest_records_the_verbatim_distribution_license_and_open_class
      manifest = ADAPTER.manifest
      assert_equal "open", manifest.license_class
      assert_includes manifest.license, "distribution_license: \"Public Domain\""
      assert_equal URL, manifest.upstream_url
      assert_equal "getbible-json", manifest.parser_family
    end

    def test_scripture_is_the_whole_source_kind
      kind_map = YAML.safe_load_file(File.expand_path("../../config/kind_map.yml", __dir__))
      assert_equal "scripture", kind_map.dig("sources", "cherokee-nt", "source_kind")
    end

    def test_registry_row_resolves_the_adapter_wired_on_a_manual_policy
      registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
      entry = registry["cherokee-nt"]
      refute_nil entry, "cherokee-nt must be registered in config/sources/"
      assert_equal ADAPTER, entry.adapter_class
      assert_equal "manual", entry.sync_policy
      assert entry.wired, "wired after the verified first sync of 2026-12-30"
    end

    # --- idempotency ------------------------------------------------------------------

    def test_load_twice_is_idempotent
      db = store_test_db
      source = Nabu::Store::Source.create(slug: "cherokee-nt", name: "Cherokee NT", adapter_class: ADAPTER.name,
                                          license_class: "open")
      first = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 3, first.added
      assert_equal 90, db[:passages].count
      second = Nabu::Store::Loader.new(db: db, source: source).load_from(conformance_adapter, workdir: FIXTURES)
      assert_equal 3, second.skipped
      assert_equal 90, db[:passages].count
    ensure
      db&.disconnect
    end

    # --- fetch (WebMock only, no network) ---------------------------------------------

    def test_fetch_downloads_the_translation_file_and_a_304_keeps_the_pin
      body = File.binread(File.join(FIXTURES, "che1860.json"))
      stub_request(:get, URL).to_return(status: 200, body: body,
                                        headers: { "Last-Modified" => "Fri, 11 Dec 2026 15:05:00 GMT" })
      Dir.mktmpdir do |workdir|
        adapter = conformance_adapter
        report = adapter.fetch(workdir)
        assert_equal 3, adapter.discover(workdir).count, "the fetched file is discoverable in place"

        stub_request(:get, URL).to_return(status: 304)
        assert_equal report.sha, adapter.fetch(workdir).sha
      end
    end

    def test_fetch_wraps_http_failure_in_fetch_error
      stub_request(:get, URL).to_return(status: 500)
      Dir.mktmpdir do |workdir|
        error = assert_raises(Nabu::FetchError) { conformance_adapter.fetch(workdir) }
        assert_match(/cherokee-nt/, error.message)
      end
    end

    def test_the_remote_probe_heads_the_translation_file
      target = ADAPTER.http_probe_targets.first
      assert_equal URL, target.zip_url
      assert_equal "che1860.json", target.label
    end
  end
end
