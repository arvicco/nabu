# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # Nabu::Store::LoanIndex: the loans posting — the per-passage
  # "loans" annotation ({code => token count}, CopticTtParser) projected
  # into one row per (code, passage) so a library-wide loans browse reads
  # a primary-key range. Codes project verbatim with a downcased key;
  # wholesale per source, idempotent, roster-scoped, withdrawn passages
  # and documents excluded.
  class LoanIndexTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    INDEX = Nabu::Store::LoanIndex

    def setup
      @db = store_test_db
      @coptic = make_source("coptic-scriptorium")
      @other = make_source("perseus-greek")
      @sequence = 0
    end

    def make_source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: "attribution")
    end

    def make_document(source, urn, withdrawn: false)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: urn, language: "cop",
        content_sha256: urn, revision: 1, withdrawn: withdrawn
      )
    end

    def make_passage(document, loans, withdrawn: false)
      @sequence += 1
      annotations = { "tokens" => [] }
      annotations["loans"] = loans if loans
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{document.urn}:#{@sequence}", sequence: @sequence,
        language: "cop", text: "t", text_normalized: "t", content_sha_raw: "x", revision: 1,
        withdrawn: withdrawn, annotations_json: JSON.generate(annotations)
      )
    end

    def rows
      @db[INDEX::TABLE].order(:code_key, :passage_id).select_map(%i[code_key code passage_id tokens])
    end

    # The stored shape (CopticTtParser: "loans" => {"grc" => 2, …}; verbatim
    # upstream names beyond the five mapped codes).
    def test_projects_one_row_per_code_and_passage_with_a_folded_key
      doc = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      one = make_passage(doc, { "grc" => 2, "Akkadian" => 1 })
      two = make_passage(doc, { "grc" => 1 })
      make_passage(doc, nil) # loan-free

      summary = INDEX.rebuild!(catalog: @db)

      assert_equal 2, summary.passages
      assert_equal 3, summary.rows
      assert_equal [["akkadian", "Akkadian", one.id, 1], ["grc", "grc", one.id, 2], ["grc", "grc", two.id, 1]],
                   rows
      assert_equal [doc.id], @db[INDEX::TABLE].distinct.select_map(:document_id)
      assert_equal [@coptic.id], @db[INDEX::TABLE].distinct.select_map(:source_id)
    end

    def test_withdrawn_passages_and_documents_and_unrostered_sources_contribute_nothing
      live = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      make_passage(live, { "grc" => 1 }, withdrawn: true)
      gone = make_document(@coptic, "urn:nabu:coptic-scriptorium:w", withdrawn: true)
      make_passage(gone, { "grc" => 4 })
      elsewhere = make_document(@other, "urn:cts:greekLit:x")
      make_passage(elsewhere, { "grc" => 9 })

      INDEX.rebuild!(catalog: @db)
      assert_empty rows
    end

    def test_malformed_counts_mint_nothing
      doc = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      make_passage(doc, { "grc" => 0, "hbo" => "x", "" => 2 })
      INDEX.rebuild!(catalog: @db)
      assert_empty rows
    end

    def test_rebuild_is_idempotent
      doc = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      make_passage(doc, { "grc" => 2, "hbo" => 1 })
      INDEX.rebuild!(catalog: @db)
      first = rows
      INDEX.rebuild!(catalog: @db)
      assert_equal first, rows
    end

    def test_refresh_source_replaces_only_that_slice
      doc = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      passage = make_passage(doc, { "grc" => 2 })
      INDEX.rebuild!(catalog: @db, sources: %w[coptic-scriptorium perseus-greek])
      other_doc = make_document(@other, "urn:cts:greekLit:x")
      make_passage(other_doc, { "lat" => 1 })
      INDEX.refresh_source!(catalog: @db, slug: "perseus-greek", sources: %w[coptic-scriptorium perseus-greek])
      assert_equal %w[grc lat], rows.map(&:first)

      passage.update(annotations_json: JSON.generate("loans" => { "hbo" => 3 }))
      written = INDEX.refresh_source!(catalog: @db, slug: "coptic-scriptorium",
                                      sources: %w[coptic-scriptorium perseus-greek])
      assert_equal 1, written
      assert_equal %w[hbo lat], rows.map(&:first)
    end

    def test_refresh_of_an_unrostered_source_drops_its_stale_slice
      doc = make_document(@other, "urn:cts:greekLit:x")
      passage = make_passage(doc, { "grc" => 1 })
      @db[INDEX::TABLE].insert(code_key: "grc", code: "grc", passage_id: passage.id, document_id: doc.id,
                               source_id: @other.id, tokens: 1)
      assert_equal 0, INDEX.refresh_source!(catalog: @db, slug: "perseus-greek")
      assert_empty rows
      assert_equal 0, INDEX.refresh_source!(catalog: @db, slug: "unknown")
    end

    def test_passage_ids_reads_a_code_in_passage_order_case_insensitively
      doc = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      ids = Array.new(5) { make_passage(doc, { "grc" => 1, "GRC" => 1 }).id }
      INDEX.rebuild!(catalog: @db)

      assert_equal ids.first(2), INDEX.passage_ids(@db, code: "Grc", limit: 2), "distinct ids, ascending"
      assert_equal ids.last(3), INDEX.passage_ids(@db, code: "grc", after: ids[1], limit: 10)
      assert_empty INDEX.passage_ids(@db, code: "xyz")
    end

    def test_gates_read_the_table_state
      refute INDEX.populated?(@db), "a migrated but unbuilt table is not populated"
      refute INDEX.covers_source?(@db, @coptic.id)
      doc = make_document(@coptic, "urn:nabu:coptic-scriptorium:a")
      make_passage(doc, { "grc" => 1 })
      INDEX.rebuild!(catalog: @db)
      assert INDEX.populated?(@db)
      assert INDEX.covers_source?(@db, @coptic.id)
      refute INDEX.covers_source?(@db, @other.id)
    end

    def test_a_catalog_predating_the_table_is_a_no_op
      @db.drop_table(INDEX::TABLE)
      assert_nil INDEX.rebuild!(catalog: @db)
      assert_equal 0, INDEX.refresh_source!(catalog: @db, slug: "coptic-scriptorium")
      refute INDEX.populated?(@db)
      refute INDEX.covers_source?(@db, @coptic.id)
      refute INDEX.available?(nil)
    end

    def builder_law_catalog
      make_passage(make_document(@coptic, "urn:nabu:coptic-scriptorium:law"), { "grc" => 2 })
      @db
    end

    def builder_law_build!(db) = INDEX.rebuild!(catalog: db)

    def builder_law_starve!(db) = db[:passages].update(withdrawn: true)

    def builder_law_rows(db) = db[INDEX::TABLE]
  end
end
