# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # Nabu::Store::FacetBuilder (P17-2): document_facets projected from the
  # loaded documents' metadata_json — skinny rows, `?`-certainty surviving in
  # raw, drop-and-rebuild idempotent, withdrawn documents excluded.
  class FacetBuilderTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    def setup
      @db = store_test_db
      @source = Nabu::Store::Source.create(
        slug: "edh", name: "EDH", adapter_class: "T", license_class: "attribution"
      )
    end

    def make_document(urn, metadata: {}, withdrawn: false)
      Nabu::Store::Document.create(
        source_id: @source.id, urn: urn, title: urn, language: "lat",
        content_sha256: urn, revision: 1, withdrawn: withdrawn,
        metadata_json: JSON.generate(metadata)
      )
    end

    FACETS = {
      "facets" => {
        "genre" => { "value" => "epitaph", "raw" => "titsep?" },
        "province" => { "value" => "Pannonia inferior", "raw" => "PaI" }
      }
    }.freeze

    def test_projects_facet_rows_with_raw_certainty_surviving
      doc = make_document("urn:nabu:edh:hd000001", metadata: FACETS)
      summary = Nabu::Store::FacetBuilder.rebuild!(catalog: @db)

      assert_equal 1, summary.documents
      assert_equal 2, summary.rows
      rows = @db[:document_facets].where(document_id: doc.id).order(:facet).all
      assert_equal(%w[genre province], rows.map { |row| row[:facet] })
      assert_equal(["epitaph", "Pannonia inferior"], rows.map { |row| row[:value] })
      assert_equal "titsep?", rows.first[:raw], "the ? certainty survives in raw"
    end

    # P47-r3 (the lane-drift audit's health check caught it live): IIP
    # mints PLURAL "values" arrays ({"genre" => {"raw" => "#dedicatory",
    # "values" => ["dedicatory"]}}) — the singular-"value" reader skipped
    # every IIP facet and the source stayed dark through a full rebuild.
    # One row per value; both spellings first-class.
    def test_plural_values_arrays_project_one_row_per_value
      doc = make_document("urn:nabu:iip:zoor0001",
                          metadata: { "facets" => {
                            "genre" => { "raw" => "#dedicatory", "values" => ["dedicatory"] },
                            "religion" => { "values" => %w[jewish samaritan] }
                          } })
      summary = Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      assert_equal 1, summary.documents
      assert_equal 3, summary.rows
      rows = @db[:document_facets].where(document_id: doc.id).order(:facet, :value).all
      assert_equal([%w[genre dedicatory], %w[religion jewish], %w[religion samaritan]],
                   rows.map { |row| [row[:facet], row[:value]] })
      assert_equal "#dedicatory", rows.first[:raw]
    end

    def test_documents_without_facets_contribute_nothing
      make_document("urn:nabu:edh:hd000002", metadata: { "tm_nr" => "9" })
      summary = Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      assert_equal 0, summary.documents
      assert_equal 0, @db[:document_facets].count
    end

    def test_withdrawn_documents_are_excluded
      make_document("urn:nabu:edh:hd000003", metadata: FACETS, withdrawn: true)
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      assert_equal 0, @db[:document_facets].count
    end

    def test_rebuild_is_idempotent
      make_document("urn:nabu:edh:hd000004", metadata: FACETS)
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      first = @db[:document_facets].order(:id).all.map { |row| row.except(:id) }
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      second = @db[:document_facets].order(:id).all.map { |row| row.except(:id) }
      assert_equal first, second
      assert_equal 2, second.size, "drop-and-rebuild never accumulates"
    end

    def test_raw_less_facet_value_stands_alone
      make_document("urn:nabu:edh:hd000005",
                    metadata: { "facets" => { "material" => { "value" => "Marmor" } } })
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      row = @db[:document_facets].first
      assert_equal "Marmor", row[:value]
      assert_nil row[:raw]
    end

    # -- the P104-1 metadata-field projection (Nabu::FacetMap) -------------

    def facet_map(fields)
      Nabu::FacetMap.new("sources" => { "edh" => { "fields" => fields } })
    end

    def test_facet_map_projects_declared_metadata_fields
      doc = make_document("urn:nabu:edh:hd000010",
                          metadata: { "corpus" => "Gaksadeungnok", "period" => "Old Babylonian" })
      summary = Nabu::Store::FacetBuilder.rebuild!(
        catalog: @db, facet_map: facet_map("corpus" => "collection", "period" => "period")
      )
      assert_equal 1, summary.documents
      assert_equal 2, summary.rows
      rows = @db[:document_facets].where(document_id: doc.id).order(:facet).all
      assert_equal(%w[collection period], rows.map { |row| row[:facet] })
      assert_equal(["Gaksadeungnok", "Old Babylonian"], rows.map { |row| row[:value] })
      assert_nil rows.first[:raw], "the value IS the upstream claim — nothing was normalized"
    end

    def test_facet_map_array_field_projects_one_row_per_value
      doc = make_document("urn:nabu:edh:hd000011",
                          metadata: { "languages" => %w[Egyptian Ugaritic] })
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: facet_map("languages" => "language"))
      values = @db[:document_facets].where(document_id: doc.id).order(:value).select_map(:value)
      assert_equal %w[Egyptian Ugaritic], values
    end

    # A dotted field reads one level into a nested metadata hash (a
    # labeled cross-source record such as honkoku's "ndl_catalog").
    def test_facet_map_dotted_field_reads_a_nested_hash
      doc = make_document("urn:nabu:edh:hd000014",
                          metadata: { "ndl_catalog" => { "author_names" => %w[夷福山人 広重] } })
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: facet_map("ndl_catalog.author_names" => "author"))
      assert_equal %w[夷福山人 広重],
                   @db[:document_facets].where(document_id: doc.id, facet: "author").order(:value).select_map(:value)
      plain = make_document("urn:nabu:edh:hd000015", metadata: { "ndl_catalog" => "a bare string" })
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: facet_map("ndl_catalog.author_names" => "author"))
      assert_empty @db[:document_facets].where(document_id: plain.id).all, "a non-hash parent mints nothing"
    end

    def test_facet_map_skips_absent_empty_and_duplicate_values
      doc = make_document("urn:nabu:edh:hd000012",
                          metadata: { "corpus" => "", "languages" => ["Egyptian", "Egyptian", nil] })
      summary = Nabu::Store::FacetBuilder.rebuild!(
        catalog: @db, facet_map: facet_map("corpus" => "collection", "languages" => "language",
                                           "findspot" => "findspot")
      )
      assert_equal 1, summary.rows
      assert_equal [%w[language Egyptian]],
                   @db[:document_facets].where(document_id: doc.id).select_map(%i[facet value])
    end

    def test_facet_map_rides_beside_adapter_facets_without_double_counting_documents
      make_document("urn:nabu:edh:hd000013", metadata: FACETS.merge("corpus" => "Ilseongnok"))
      summary = Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: facet_map("corpus" => "collection"))
      assert_equal 1, summary.documents, "one document, both lanes"
      assert_equal 3, summary.rows
    end

    def test_facet_map_excludes_withdrawn_documents
      make_document("urn:nabu:edh:hd000014", metadata: { "corpus" => "Ilseongnok" }, withdrawn: true)
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: facet_map("corpus" => "collection"))
      assert_equal 0, @db[:document_facets].count
    end

    def test_refresh_source_projects_the_facet_map_lane_too
      doc = make_document("urn:nabu:edh:hd000015", metadata: { "corpus" => "Ilseongnok" })
      rows = Nabu::Store::FacetBuilder.refresh_source!(
        catalog: @db, slug: "edh", facet_map: facet_map("corpus" => "collection")
      )
      assert_equal 1, rows
      assert_equal [%w[collection Ilseongnok]],
                   @db[:document_facets].where(document_id: doc.id).select_map(%i[facet value])
      # Idempotent per source: a second refresh never accumulates.
      Nabu::Store::FacetBuilder.refresh_source!(
        catalog: @db, slug: "edh", facet_map: facet_map("corpus" => "collection")
      )
      assert_equal 1, @db[:document_facets].count
    end

    def test_facet_map_rebuild_is_idempotent
      make_document("urn:nabu:edh:hd000016", metadata: { "corpus" => "Ilseongnok" })
      map = facet_map("corpus" => "collection")
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: map)
      first = @db[:document_facets].order(:id).all.map { |row| row.except(:id) }
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: map)
      assert_equal(first, @db[:document_facets].order(:id).all.map { |row| row.except(:id) })
    end

    # -- foreign facet owners (the 2026-11-12 lect-stats drift class) --------
    # The "lect" facet is Store::LectFacets' alone (with lect_stats derived
    # in the same breath): a sync's per-source facet refresh dropped every
    # facet row of the source's documents, lect included, so the synced
    # source's lect axis went dark while lect_stats kept counting it.

    def lect_staged_document
      doc = make_document("urn:nabu:edh:hd000020", metadata: FACETS)
      @db[:document_facets].insert(document_id: doc.id, facet: Nabu::Store::LectFacets::FACET,
                                   value: "lat:late", raw: "rule:date-band")
      Nabu::Store::LectFacets.derive_stats!(@db)
      doc
    end

    def lect_census_matches_facet?
      facet = @db[:document_facets].where(facet: Nabu::Store::LectFacets::FACET).group_and_count(:value)
                                   .to_hash(:value, :count)
      @db[:lect_stats].where(kind: "lect").to_hash(:key, :documents) == facet
    end

    def test_refresh_source_keeps_the_lect_facet_and_its_census
      doc = lect_staged_document
      Nabu::Store::FacetBuilder.refresh_source!(catalog: @db, slug: "edh")

      assert_equal ["lat:late"],
                   @db[:document_facets].where(document_id: doc.id, facet: "lect").select_map(:value),
                   "a facet refresh must never drop LectFacets' rows"
      assert lect_census_matches_facet?, "lect_stats must still describe the facet"
      assert_equal %w[genre lect province],
                   @db[:document_facets].where(document_id: doc.id).order(:facet).select_map(:facet)
    end

    def test_rebuild_keeps_the_lect_facet
      doc = lect_staged_document
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)

      assert_equal ["lat:late"],
                   @db[:document_facets].where(document_id: doc.id, facet: "lect").select_map(:value)
      assert lect_census_matches_facet?
      assert_equal 3, @db[:document_facets].where(document_id: doc.id).count, "adapter rows re-projected once"
    end

    # -- the batched write path ----------------------------------------------
    # The adapter-facet lane streams documents in id order (keyset paging,
    # never the whole facet-bearing set in memory) and writes its rows as
    # multi-row INSERTs in one transaction. Row ids follow document order,
    # then facet-entry order — exactly the row-at-a-time output.

    def facet_inserts
      io = StringIO.new
      @db.loggers << Logger.new(io)
      yield
      @db.loggers.clear
      io.string.lines.count { |line| line.include?("INSERT INTO `document_facets`") }
    end

    def three_faceted_documents
      [
        make_document("urn:nabu:edh:hd000101", metadata: FACETS),
        make_document("urn:nabu:edh:hd000102", metadata: { "facets" => { "religion" => { "values" => %w[a b] } } }),
        make_document("urn:nabu:edh:hd000103", metadata: { "facets" => { "genre" => { "value" => "votive" } } })
      ]
    end

    def ordered_rows = @db[:document_facets].order(:id).select_map(%i[document_id facet value raw])

    def expected_rows(docs)
      [[docs[0].id, "genre", "epitaph", "titsep?"], [docs[0].id, "province", "Pannonia inferior", "PaI"],
       [docs[1].id, "religion", "a", nil], [docs[1].id, "religion", "b", nil],
       [docs[2].id, "genre", "votive", nil]]
    end

    def test_rebuild_writes_rows_in_document_then_entry_order_as_one_statement
      docs = three_faceted_documents

      statements = facet_inserts { assert_equal 5, Nabu::Store::FacetBuilder.rebuild!(catalog: @db).rows }

      assert_equal 1, statements
      assert_equal expected_rows(docs), ordered_rows
    end

    def test_refresh_source_writes_rows_in_order_as_one_statement
      docs = three_faceted_documents

      statements = facet_inserts { assert_equal 5, Nabu::Store::FacetBuilder.refresh_source!(catalog: @db, slug: "edh") }

      assert_equal 1, statements
      assert_equal expected_rows(docs), ordered_rows
    end

    # Keyset paging crosses page boundaries without dropping or repeating
    # a document.
    def test_rebuild_streams_across_pages
      docs = three_faceted_documents

      assert_equal 3, Nabu::Store::FacetBuilder.rebuild!(catalog: @db, page: 2).documents
      assert_equal expected_rows(docs), ordered_rows
    end

    def builder_law_catalog
      make_document("urn:nabu:edh:law", metadata: FACETS)
      @db
    end

    def builder_law_build!(db) = Nabu::Store::FacetBuilder.rebuild!(catalog: db)

    def builder_law_starve!(db) = db[:documents].update(withdrawn: true)

    def builder_law_rows(db) = db[:document_facets]

    def test_a_bare_string_facet_entry_projects_as_a_single_value_row
      doc = make_document("urn:nabu:edh:hd000009",
                          metadata: { "facets" => { "shelf" => "mishneh-torah" } })
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      rows = @db[:document_facets].where(document_id: doc.id, facet: "shelf").all
      assert_equal ["mishneh-torah"], rows.map { |r| r[:value] },
                   "a bare string is an honest single-value facet claim"
      assert_nil rows.first[:raw]
    end

    # The DIGAR books emit {"genre" => ["kavad", "teatmikud"]}: a bare array
    # of values (the ERB record's genre headings). The reader took only a
    # string or a {raw, value(s)} hash, so the whole source served no facet.
    def test_a_bare_array_facet_entry_projects_one_row_per_value
      doc = make_document("urn:nabu:edh:hd000010",
                          metadata: { "facets" => { "genre" => ["kavad", "teatmikud", "", nil, "kavad"] } })
      Nabu::Store::FacetBuilder.rebuild!(catalog: @db)
      values = @db[:document_facets].where(document_id: doc.id, facet: "genre").select_order_map(:value)
      assert_equal %w[kavad teatmikud], values
    end
  end
end
