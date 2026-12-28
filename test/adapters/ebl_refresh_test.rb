# frozen_string_literal: true

require "test_helper"
require "support/adapter_conformance"
require "support/paced_crawl_conformance"
require "digest"
require "fileutils"
require "json"
require "tmpdir"

module Adapters
  # The eBL refresh (Nabu::Adapters::Ebl's "batches" lane): the snapshot
  # beside the live API's retrieve-all batches, over the refreshed workdir
  # fixture (test/fixtures/ebl/refreshed/: two snapshot members and one
  # trimmed real batch; see test/fixtures/ebl/README.md). Conformance over
  # the two-shape workdir; the paced-crawl conformance through the lane's
  # real wiring (WebMock); the held snapshot pinned to parse exactly as the
  # adapter parsed it before the refresh existed.
  class EblRefreshTest < Minitest::Test
    include AdapterConformance
    include PacedCrawlConformance

    ADAPTER = Nabu::Adapters::Ebl
    SNAPSHOT = Nabu::TestSupport.fixtures("ebl")
    REFRESHED = File.join(SNAPSHOT, "refreshed")
    BATCH = File.join(REFRESHED, "refresh", "batches", "skip-000000.json")
    URL = %r{\Ahttps://ebl\.badw\.de/api/fragments/retrieve-all\?skip=\d+\z}

    def conformance_adapter = ADAPTER.new

    def conformance_workdir = REFRESHED

    def conformance_expected_source_id = "ebl"

    def adapter = ADAPTER.new

    def refs(workdir = REFRESHED) = adapter.discover(workdir).to_a

    def parse(urn, workdir = REFRESHED)
      ref = refs(workdir).find { |candidate| candidate.id == urn }
      refute_nil ref, "no ref #{urn}"
      adapter.parse(ref)
    end

    def batch_body = File.binread(BATCH)

    # A workdir holding the snapshot fixture plus +batches+ ({skip =>
    # body}).
    def workdir_with(dir, batches)
      FileUtils.cp(File.join(REFRESHED, "fragments.json"), File.join(dir, "fragments.json"))
      batches.each do |skip, body|
        path = adapter.batch_path(dir, skip)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, body)
      end
      dir
    end

    # -- the held snapshot parses exactly as before -----------------------------

    # The digest of every document the snapshot fixture parses to (urn,
    # title, language, metadata, every passage), taken through the adapter
    # as it stood before the refresh lane: with no batch held, the
    # snapshot keeps parsing byte for byte as it did.
    HELD_DIGEST = "0c5f28c8a0bcd117e9792d21acc5e9520e2d40c37648c4eb91a9a0bb939ea1bb"

    def test_the_held_snapshot_parses_exactly_as_before_the_refresh
      engine = adapter
      all = Digest::SHA256.new
      engine.discover(SNAPSHOT).each do |ref|
        doc = engine.parse(ref)
        parts = [doc.urn, doc.title, doc.language, JSON.generate(doc.metadata)]
        doc.passages.each { |p| parts << JSON.generate([p.urn, p.text, p.language, p.sequence, p.annotations]) }
        all << Digest::SHA256.hexdigest(parts.join("\u0000"))
      end
      assert_equal HELD_DIGEST, all.hexdigest
      assert_empty adapter.discovery_skips(SNAPSHOT).notes, "no batch held: no refresh line"
    end

    # -- both shapes, one urn ---------------------------------------------------

    def test_a_fragment_keeps_its_urn_from_snapshot_to_refresh
      snapshot = refs(Dir.mktmpdir.tap { |dir| workdir_with(dir, {}) })
      refreshed = refs
      urn = "urn:nabu:ebl:bm.47103"
      assert_includes snapshot.map(&:id), urn
      ref = refreshed.find { |candidate| candidate.id == urn }
      assert_equal File.expand_path(BATCH), ref.path, "a fragment held in a batch is read from the batch"
      assert_equal 1, refreshed.count { |candidate| candidate.id == urn }, "one document, never two"
      kept = refreshed.find { |candidate| candidate.id == "urn:nabu:ebl:k.11360" }
      assert kept.path.end_with?("fragments.json"), "a snapshot fragment no batch holds is kept from the snapshot"
      assert_equal 13, refreshed.size, "12 batch fragments + the one snapshot-only"
    end

    def test_the_refreshed_copy_keeps_the_held_facets_and_strings
      held = parse("urn:nabu:ebl:bm.47103", Dir.mktmpdir.tap { |dir| workdir_with(dir, {}) })
      fresh = parse("urn:nabu:ebl:bm.47103")
      assert_equal "The British Museum", fresh.metadata["museum"], "the code THE_BRITISH_MUSEUM reads as the held name"
      %w[museum collection period].each do |facet|
        assert_equal held.metadata.dig("facets", facet), fresh.metadata.dig("facets", facet), facet
      end
      assert_equal held.metadata["accession"], fresh.metadata["accession"], "accessionLegacy is the held string"
      assert_equal "1881,0830.624", fresh.metadata["accession"]
      assert_includes fresh.metadata["related"], "urn:nabu:cdli:p570792", "the refreshed cdliNumber mints its edge"
    end

    # -- the live API's shapes ---------------------------------------------------

    def test_an_accession_object_without_its_legacy_string_is_joined_as_a_museum_number
      assert_equal "1914,0406.57", parse("urn:nabu:ebl:bm.109154").metadata["accession"]
      document = parse("urn:nabu:ebl:bm.40586.a")
      assert_equal "1881,0428.131", document.metadata["accession"]
      refute_includes document.metadata.to_s, "prefix", "never a printed Hash"
    end

    def test_the_find_site_rides_as_findspot_and_the_excavation_date_never
      eponym = parse("urn:nabu:ebl:1882,0522.533")
      assert_equal "Nineveh", eponym.metadata["findspot"]
      assert_equal "Uruk", parse("urn:nabu:ebl:bm.30119").metadata["findspot"]
      numbered = parse("urn:nabu:ebl:bm.123443")
      assert_equal({ "prefix" => "Nineveh", "number" => "73", "suffix" => "" }, numbered.metadata["excavation_number"])
      refute_includes eponym.metadata.keys, "archaeology"
      refute_includes JSON.generate(eponym.metadata), '"year":1878', "the excavation's own dates are not the tablet's"
      assert_equal "648", eponym.metadata.dig("date", "eponym", "date"), "the eponym date rides for the timeline"
    end

    def test_the_new_fields_without_an_axis_are_not_carried
      metadata = refs.map { |ref| adapter.parse(ref).metadata }
      keys = metadata.flat_map(&:keys).uniq
      %w[dateLegacy date_legacy colophon namedEntities ocredSigns hasPhoto acquisitions traditionalReferences
         fincke realia realiaInfo mediaSummary cdliImages isInteresting museumLegacy accessionLegacy].each do |key|
        refute_includes keys, key
      end
    end

    # eBL-ATF's control line ("&" or "=:" and free text, ebl_atf_control_line
    # in the eBL grammar) — met on the live API as a table-row marker:
    # never a passage, kept verbatim as the next line's state.
    def test_an_ampersand_control_line_is_a_state_never_a_quarantine
      document = parse("urn:nabu:ebl:bm.36893")
      first = document.passages.first
      assert_equal "urn:nabu:ebl:bm.36893:obverse:1':1'", first.urn
      assert_includes first.annotations["states"], "& row 1'"
    end

    def test_museum_codes_read_as_the_names_the_snapshot_used
      museums = Nabu::Adapters::EblMuseums
      assert_equal "The Iraq Museum, Baghdad", museums.name("THE_IRAQ_MUSEUM"), "the snapshot's majority spelling"
      assert_equal "Topkapı Sarayı Müzesi", museums.name("TOPKAPI_SARAYI"), "a museum the snapshot never named"
      assert_equal "Hyperuranion", museums.name("Hyperuranion"), "a snapshot name stays verbatim"
      assert_nil museums.name("UNKNOWN")
      assert_nil museums.name("")
      assert_equal "A_MUSEUM_ADDED_LATER", museums.name("A_MUSEUM_ADDED_LATER"), "an unknown code is kept verbatim"
      assert_empty museums::HELD.keys & museums::UPSTREAM.keys
    end

    # The snapshot's minority spellings fold onto the majority one, so a held
    # fragment and its refreshed copy carry one museum facet value.
    def test_the_snapshots_minority_museum_spellings_fold_onto_the_majority
      museums = Nabu::Adapters::EblMuseums
      assert_equal "The Iraq Museum, Baghdad", museums.name("National Museum of Iraq")
      assert_equal "The Iraq Museum, Baghdad", museums.name("The Iraq Museum")
      assert_equal museums.name("THE_IRAQ_MUSEUM"), museums.name("National Museum of Iraq")
    end

    # -- reconciliation ------------------------------------------------------------

    def test_a_partial_read_says_how_far_it_is
      notes = adapter.discovery_skips(REFRESHED).notes
      assert_equal ["refresh read: 1 of 40 batch(es) held; 12 fragment(s) read, 0 met again, 12 unique; " \
                    "census totalCount 39884; read in progress (39 batch(es) not held)"], notes
    end

    def test_a_fragment_met_again_in_a_later_batch_is_skipped_by_rule_and_named
      Dir.mktmpdir do |dir|
        workdir_with(dir, "000000" => batch_body, "001000" => batch_body)
        skips = adapter.discovery_skips(dir)
        assert_equal 12, skips.skipped_by_rule
        assert_includes skips.notes, "BM.47103: met again in skip-001000 (first in skip-000000)"
        assert_equal 13, refs(dir).size
      end
    end

    def test_a_whole_read_is_reconciled_against_its_census
      fragments = JSON.parse(batch_body)["fragments"]
      Dir.mktmpdir do |dir|
        census = JSON.generate("totalCount" => 1_013, "fragments" => fragments.first(6))
        later = JSON.generate("totalCount" => 1_013, "fragments" => fragments.drop(5))
        workdir_with(dir, "000000" => census, "001000" => later)
        notes = adapter.discovery_skips(dir).notes
        assert_includes notes, "BM.32648: met again in skip-001000 (first in skip-000000)"
        assert_equal "refresh read: 2 of 2 batch(es) held; 13 fragment(s) read, 1 met again, 12 unique; " \
                     "census totalCount 1013 — 1001 fragment(s) the read did not return (upstream serves no sort)",
                     notes.last
      end
    end

    # -- the batches lane -----------------------------------------------------------

    def test_the_lane_keeps_the_committed_etiquette
      lane = ADAPTER::BATCH_CRAWL
      assert_equal ["batches", 10.0, 190.0, 5, 2], [lane.name, lane.delay, lane.answer_seconds, lane.slice,
                                                    lane.timeout_attempts]
      assert_equal [[:timeout], 2], [lane.outage_statuses, lane.outage_run]
      assert_nil lane.schedule.periodic_load, "the read loads at its end"
      assert_operator ADAPTER::READ_TIMEOUT, :>=, 15 * 60, "a batch answers in minutes"
      assert_equal ["refresh", ".ebl-batches-crawl.json"], ADAPTER.materialized_paths
    end

    def test_the_census_is_the_first_batch_fetched_once
      stub = stub_request(:get, "https://ebl.badw.de/api/fragments/retrieve-all?skip=0")
             .to_return(status: 200, body: batch_body)
      Dir.mktmpdir do |dir|
        assert_empty adapter.paced_crawls(dir)["batches"].selectable, "no census, no cone"
        note = adapter.ensure_crawl_census!(dir)
        assert_equal "census: totalCount 39884 → 40 batch(es)", note
        assert_equal batch_body, File.binread(adapter.batch_path(dir, "000000")), "upstream's body byte-verbatim"
        assert_nil adapter.ensure_crawl_census!(dir), "a held census is left as it is"
        assert_requested stub, times: 1
        selectable = adapter.paced_crawls(dir)["batches"].selectable
        assert_equal 39, selectable.size
        assert_equal %w[001000 002000], selectable.first(2)
        assert_equal "039000", selectable.last
      end
    end

    def test_a_dropped_answer_is_a_timeout_and_a_batch_with_no_fragments_is_empty
      Dir.mktmpdir do |dir|
        lane = ADAPTER.new(delay: 0.0, timeout_backoff: 0.0).batch_crawl(dir).rewire(universe: -> { %w[001000] })
        stub_request(:get, URL).to_raise(Faraday::ConnectionFailed.new("end of file reached"))
        assert_equal :timeout, lane.ask_one("001000").status
        stub_request(:get, URL).to_return(status: 200, body: '{"totalCount": 39884, "fragments": []}')
        assert_equal :empty, lane.ask_one("001000").status
        stub_request(:get, URL).to_return(status: 200, body: "<html>Service Unavailable</html>")
        outcome = lane.ask_one("001000")
        assert_equal [:unserved, 200], [outcome.status, outcome.http_status]
        refute File.exist?(adapter.batch_path(dir, "001000"))
      end
    end

    def test_the_snapshot_fetch_never_takes_the_refresh_tree_for_an_upstream_deletion
      body = File.binread(File.join(REFRESHED, "fragments.json"))
      stub_request(:get, ADAPTER::SNAPSHOT_URL).to_return(status: 200, body: body)
      Dir.mktmpdir do |dir|
        workdir_with(dir, "000000" => batch_body)
        FileUtils.rm(File.join(dir, "fragments.json"))
        ADAPTER.new(pin: Digest::SHA256.hexdigest(body)).fetch(dir)
        assert File.file?(adapter.batch_path(dir, "000000")), "the batch is kept"
        refute Dir.exist?(File.join(dir, ".attic")), "nothing atticked"
      end
    end

    # -- the paced-crawl conformance through the real wiring ---------------------

    def paced_crawl_engine(dir:, ids:, slice:, script:)
      empty = '{"totalCount": 39884, "fragments": []}'
      stub_request(:get, URL).to_return do |request|
        case script.call(request.uri.query[/skip=(\d+)/, 1])
        when :ok then { status: 200, body: batch_body }
        when :denied then { status: 403, body: PacedCrawlConformance::PC_REFUSAL_BODY }
        when :empty then { status: 200, body: empty }
        when :timeout then raise Net::ReadTimeout
        when :unserved then { status: 500, body: "Internal Server Error" }
        when :fatal then raise OpenSSL::SSL::SSLError, PacedCrawlDroppedWireLaw::PCD_CERT
        end
      end
      ADAPTER.new(delay: 0.0, slice: slice, timeout_backoff: 0.0).batch_crawl(dir).rewire(universe: -> { ids })
    end

    def paced_crawl_hold!(dir, id)
      path = adapter.batch_path(dir, id)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, batch_body)
    end
  end
end
