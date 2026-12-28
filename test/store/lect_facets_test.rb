# frozen_string_literal: true

require "test_helper"

module Store
  # Store::LectFacets (P58-4): the materialized resolution — one
  # document_facets row (facet "lect") per document whose lect resolution
  # differs from its bare stored code (D58-e: identity documents carry no
  # row; "no row" MEANS "resolves to itself", which is what makes the facet
  # the query path). f(catalog, registry, journal) — recomputed wholesale,
  # rebuild-safe by construction.
  class LectFacetsTest < Minitest::Test
    include BuilderWriteLaw

    FIXTURES = Nabu::TestSupport.fixtures("nabu-lects")
    LECT_OVERRIDES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml")

    def setup
      @catalog = Nabu::Store.connect("sqlite::memory:")
      Nabu::Store.migrate!(@catalog)
      derom = @catalog[:sources].insert(slug: "derom", name: "D", adapter_class: "X", license_class: "nc")
      plain = @catalog[:sources].insert(slug: "plain", name: "P", adapter_class: "X", license_class: "open")
      @docs = {}
      { ["urn:m:codemap", plain] => "la-med",   # codemap: -> lat:med
        ["urn:m:override", derom] => "la-vul",  # derom override: -> roa:pro
        ["urn:m:identity", plain] => "lat",     # identity: no row
        ["urn:m:journal", plain] => "grc" }.each do |(urn, source_id), language|
        @docs[urn] = @catalog[:documents].insert(source_id: source_id, urn: urn, language: language,
                                                 content_sha256: "x")
      end
    end

    def teardown
      @catalog.disconnect
    end

    def registry(overlay: {})
      Nabu::Lects.load(FIXTURES, overrides_path: LECT_OVERRIDES_PATH, overlay: overlay)
    end

    def lect_rows
      @catalog[:document_facets].where(facet: "lect").order(:document_id)
                                .select_hash(:document_id, :value)
    end

    def test_rebuild_materializes_every_non_identity_resolution_and_only_those
      count = Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      assert_equal 2, count
      assert_equal({ @docs["urn:m:codemap"] => "lat:med", @docs["urn:m:override"] => "roa:pro" },
                   lect_rows)
    end

    def test_rebuild_carries_the_per_document_overlay_through
      overlay = { "urn:m:journal" => { "grc" => "grc:koi" } }
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry(overlay: overlay))
      assert_equal "grc:koi", lect_rows[@docs["urn:m:journal"]]
    end

    def test_rebuild_replaces_stale_rows_wholesale
      @catalog[:document_facets].insert(document_id: @docs["urn:m:identity"], facet: "lect",
                                        value: "stale:row")
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      refute_includes lect_rows.values, "stale:row"
    end

    def test_rebuild_without_a_registry_drops_all_rows_and_writes_none
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      count = Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: nil)
      assert_equal 0, count
      assert_empty lect_rows
    end

    def test_refresh_document_updates_exactly_one_document
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      overlay = { "urn:m:journal" => { "grc" => "grc:koi" } }
      Nabu::Store::LectFacets.refresh_document!(catalog: @catalog, registry: registry(overlay: overlay),
                                                urn: "urn:m:journal")
      rows = lect_rows
      assert_equal "grc:koi", rows[@docs["urn:m:journal"]]
      assert_equal "lat:med", rows[@docs["urn:m:codemap"]], "other documents untouched"

      # And a refresh back to identity REMOVES the row.
      Nabu::Store::LectFacets.refresh_document!(catalog: @catalog, registry: registry,
                                                urn: "urn:m:journal")
      refute_includes lect_rows.keys, @docs["urn:m:journal"]
    end

    # P81 U-5: the facet row's raw column records WHERE each resolution
    # came from (Lects#resolution's basis) — the render side joins it back
    # to the ruling's stated tier without re-resolving.
    def test_rebuild_records_the_provenance_basis_in_raw
      overlay = { "urn:m:journal" => { "grc" => "grc:koi" } }
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry(overlay: overlay))
      raws = @catalog[:document_facets].where(facet: "lect").select_hash(:document_id, :raw)
      assert_equal "codemap", raws[@docs["urn:m:codemap"]]
      assert_equal "override:derom", raws[@docs["urn:m:override"]]
      assert_equal "overlay", raws[@docs["urn:m:journal"]],
                   "a plain-hash overlay has no journal basis — the generic word"
    end

    def test_refresh_document_records_the_basis_too
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      overlay = { "urn:m:journal" => { "grc" => "grc:koi" } }
      Nabu::Store::LectFacets.refresh_document!(catalog: @catalog, registry: registry(overlay: overlay),
                                                urn: "urn:m:journal")
      row = @catalog[:document_facets].first(document_id: @docs["urn:m:journal"], facet: "lect")
      assert_equal ["grc:koi", "overlay"], row.values_at(:value, :raw)
    end

    # P106-7 (the 2026-09-26 incident): the killed P104 rebuild
    # committed the wholesale DELETE but died before the rewrite, zeroing
    # the live lect axis corpus-wide for a day. The delete + rewrite (and
    # the census derived in the same breath) are ONE transaction now: a
    # failure anywhere leaves the prior materialization intact.
    def test_rebuild_is_atomic_a_mid_rewrite_failure_keeps_the_prior_rows
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      before_rows = lect_rows
      before_stats = @catalog[:lect_stats].order(:kind, :key).all

      exploding = Object.new
      def exploding.resolution(*) = raise "boom mid-rewrite"
      assert_raises(RuntimeError) do
        Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: exploding)
      end
      assert_equal before_rows, lect_rows, "the wholesale DELETE must roll back with the failure"
      assert_equal before_stats, @catalog[:lect_stats].order(:kind, :key).all,
                   "the census rolls back with the facet it summarizes"
    end

    def test_materialized_predicate
      refute Nabu::Store::LectFacets.materialized?(@catalog)
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      assert Nabu::Store::LectFacets.materialized?(@catalog)
    end

    # -- the precompiled census (lect_stats, owner ruling: never aggregate
    # -- the facet at read time) ----------------------------------------------

    def stats_rows
      @catalog[:lect_stats].order(:kind, :key).all.map { |row| row.values_at(:kind, :key, :documents) }
    end

    def test_rebuild_derives_the_census_in_the_same_breath
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      assert_equal [["bare", "grc", 1], ["bare", "lat", 1],
                    ["lect", "lat:med", 1], ["lect", "roa:pro", 1]], stats_rows,
                   "lect kinds count facet rows; bare kinds count identity documents per code"
    end

    def test_refresh_recounts_exactly_the_affected_keys
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      overlay = { "urn:m:journal" => { "grc" => "grc:koi" } }
      Nabu::Store::LectFacets.refresh_document!(catalog: @catalog, registry: registry(overlay: overlay),
                                                urn: "urn:m:journal")
      assert_includes stats_rows, ["lect", "grc:koi", 1]
      refute_includes stats_rows.map { |kind, key, _| [kind, key] }, %w[bare grc],
                      "the last bare grc document moved into a lect — its zero row is dropped, never kept"

      Nabu::Store::LectFacets.refresh_document!(catalog: @catalog, registry: registry,
                                                urn: "urn:m:journal")
      assert_includes stats_rows, ["bare", "grc", 1], "withdrawing the ruling restores the bare count"
      refute_includes stats_rows.map { |kind, key, _| [kind, key] }, %w[lect grc:koi]
    end

    # A sync lands new documents of one source: its slice is recomputed
    # (the new codemap document gains its row, a stale row goes), other
    # sources stay untouched, and the census keys it moves are re-counted.
    def test_refresh_source_recomputes_one_sources_slice_and_its_census_keys
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      plain = @catalog[:sources].where(slug: "plain").get(:id)
      fresh = @catalog[:documents].insert(source_id: plain, urn: "urn:m:fresh", language: "la-med",
                                          content_sha256: "x")
      @catalog[:document_facets].insert(document_id: @docs["urn:m:identity"], facet: "lect", value: "stale:row")
      @catalog[:document_facets].insert(document_id: @docs["urn:m:override"], facet: "lect", value: "other:row")
      @catalog[:document_facets].where(document_id: @docs["urn:m:override"], value: "roa:pro").delete

      count = Nabu::Store::LectFacets.refresh_source!(catalog: @catalog, registry: registry, slug: "plain")

      assert_equal 2, count
      rows = lect_rows
      assert_equal "lat:med", rows[fresh], "the newly loaded document is staged"
      refute_includes rows.keys, @docs["urn:m:identity"], "a stale row of the source goes"
      assert_equal "other:row", rows[@docs["urn:m:override"]], "another source's rows stay as they were"
      assert_includes stats_rows, ["lect", "lat:med", 2]
      assert_includes stats_rows, ["bare", "lat", 1]
    end

    def test_stats_match_a_live_aggregation_after_any_sequence
      Nabu::Store::LectFacets.rebuild!(catalog: @catalog, registry: registry)
      live = @catalog[:document_facets]
             .join(:documents, id: :document_id)
             .where(Sequel[:document_facets][:facet] => "lect", Sequel[:documents][:withdrawn] => false)
             .group_and_count(Sequel[:document_facets][:value])
             .to_h { |row| [row[:value], row[:count]] }
      stored = @catalog[:lect_stats].where(kind: "lect").select_hash(:key, :documents)
      assert_equal live, stored
    end

    def builder_law_catalog = @catalog

    def builder_law_build!(db) = Nabu::Store::LectFacets.rebuild!(catalog: db, registry: registry)

    def builder_law_starve!(db) = db[:documents].update(withdrawn: true)

    def builder_law_rows(db) = db[:document_facets].where(facet: "lect")
  end
end
