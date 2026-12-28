# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::SilverLemmaIndexer (P84-1): projects the local-lemmas
  # shelf (the silver-lemma enricher's non-derivable model output) into
  # passage_lemmas as tier-silver rows. Insert-if-absent — a urn with ANY
  # existing lemma rows is skipped, so gold (and upstream silver) is never
  # overwritten and re-applies are idempotent; the pass is a pure function
  # of shelf + catalog, so it survives `nabu rebuild` by construction.
  class SilverLemmaIndexerTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(
        slug: "edr", name: "EDR", adapter_class: "TestAdapter", license_class: "open"
      )
      @tmpdir = Dir.mktmpdir("nabu-silver-lemma")
      @shelf = Nabu::LemmaShelf.new(dir: File.join(@tmpdir, "local-lemmas"))
    end

    def teardown
      @fulltext.disconnect
      FileUtils.remove_entry(@tmpdir)
    end

    def make_document(urn: "urn:d:1", withdrawn: false, source: @source)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: "t", language: "lat",
        content_sha256: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def make_passage(document, urn:, sequence: 0, language: "lat", withdrawn: false,
                     text: "In fronte pedes", annotations: nil)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: text, content_sha_raw: "x", revision: 1,
        withdrawn: withdrawn, annotations_json: annotations ? JSON.generate(annotations) : "{}"
      )
    end

    def shelve(urn:, tokens:, language: "lat", source: "edr")
      @shelf.append_batch!(language: language, records: [
                             Nabu::LemmaShelf::Record.new(
                               urn: urn, language: language, source: source,
                               model: "stanza", model_version: "1.14.0", package: "la:ittb",
                               tokens: tokens, generated_at: "2026-08-27T00:00:00Z"
                             )
                           ])
    end

    def seed_dictionary!(*headwords)
      dict = Nabu::Store::Dictionary.create(source_id: @source.id, slug: "lewis-short",
                                            title: "LS", language: "lat")
      headwords.each do |headword|
        @catalog[:dictionary_entries].insert(
          dictionary_id: dict.id, urn: "urn:dict:ls:#{headword}", entry_id: headword,
          key_raw: headword, headword: headword, headword_folded: headword,
          body: "b", content_sha256: "x"
        )
      end
    end

    def rebuild_gold! = Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)

    def apply!(**)
      Nabu::Store::SilverLemmaIndexer.apply!(
        catalog: @catalog, fulltext: @fulltext, shelf: @shelf, **
      )
    end

    def lemmas = @fulltext[:passage_lemmas]

    # A passage's lemma rows by urn, resolved through the catalog (the
    # lemma table keys passages by id only); and the reverse map.
    def lemmas_of(urn) = lemmas.where(passage_id: @catalog[:passages].where(urn: urn).select_map(:id))

    def urns_of(ids) = @catalog[:passages].where(id: ids).select_map(:urn).sort

    def test_applies_shelf_records_as_tier_silver_rows_grouped_by_folded_lemma
      doc = make_document
      passage = make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1",
             tokens: [%w[In in ADP], %w[Fronte frons NOUN], %w[fronte frons NOUN]])

      result = apply!
      assert_equal 1, result.passages_indexed
      rows = lemmas_of("urn:d:1:1").order(:lemma_folded).all
      assert_equal(%w[frons in], rows.map { |r| r[:lemma_folded] })
      frons = rows.first
      assert_equal "silver", frons[:tier]
      assert_equal "lat", frons[:language]
      assert_equal passage.id, frons[:passage_id]
      assert_equal "Fronte, fronte", frons[:surface_forms], "distinct surface forms, first-seen order"
      assert_equal [2, 1], rows.map { |r| r[:tokens] }, "every token of the lemma is a running word"
    end

    def test_never_touches_a_passage_that_already_has_lemma_rows
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1",
                        annotations: { "tokens" => [{ "lemma" => "frons", "form" => "fronte" }] })
      rebuild_gold!
      assert_equal %w[gold], lemmas_of("urn:d:1:1").select_map(:tier)

      shelve(urn: "urn:d:1:1", tokens: [%w[fronte WRONG NOUN]])
      result = apply!
      assert_equal 0, result.passages_indexed
      assert_equal 1, result.skipped_covered
      assert_equal %w[gold], lemmas_of("urn:d:1:1").select_map(:tier),
                   "gold rows stand untouched; no silver row lands beside them"
    end

    def test_apply_is_idempotent
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])

      apply!
      second = apply!
      assert_equal 0, second.passages_indexed
      assert_equal 1, second.skipped_covered
      assert_equal 1, lemmas_of("urn:d:1:1").count
    end

    def test_skips_missing_withdrawn_and_language_drifted_passages
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", withdrawn: true)
      make_passage(doc, urn: "urn:d:1:2", sequence: 1, language: "grc")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[a a X]])
      shelve(urn: "urn:d:1:2", tokens: [%w[b b X]])
      shelve(urn: "urn:d:1:gone", tokens: [%w[c c X]])

      result = apply!
      assert_equal 0, result.passages_indexed
      assert_equal 2, result.skipped_missing, "withdrawn and absent urns alike are not live"
      assert_equal 1, result.skipped_mismatch, "a language-drifted passage is skipped honestly"
      assert_equal 0, lemmas.count
    end

    def test_tokens_without_a_lemma_contribute_no_rows
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [["fronte", "frons", "NOUN"], ["·", "", "PUNCT"]])

      apply!
      assert_equal %w[frons], lemmas_of("urn:d:1:1").select_map(:lemma_folded)
    end

    def test_dictionary_filter_drops_unattested_non_identity_lemmas_for_flagged_sources
      dict = Nabu::Store::Dictionary.create(source_id: @source.id, slug: "lewis-short",
                                            title: "LS", language: "lat")
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict.id, urn: "urn:dict:ls:frons", entry_id: "frons", key_raw: "frons",
        headword: "frons", headword_folded: "frons", body: "b", content_sha256: "x"
      )
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [
               %w[fronte frons NOUN], # attested — kept
               %w[Aureliae Aurelius PROPN], # unattested, non-identity — dropped
               %w[ipsius ipsius X]          # identity — harmless, kept
             ])

      result = apply!(dictionary_filter_slugs: %w[edr])
      folded = lemmas_of("urn:d:1:1").select_map(:lemma_folded).sort
      assert_equal %w[frons ipsius], folded
      assert_equal 1, result.filtered_lemmas
    end

    def test_dictionary_filter_without_dictionary_rows_filters_nothing
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[Aureliae Aurelius PROPN]])

      apply!(dictionary_filter_slugs: %w[edr])
      assert_equal %w[aurelius], lemmas_of("urn:d:1:1").select_map(:lemma_folded),
                   "no dictionary to confirm against — dropping everything would be dishonest"
    end

    def test_update_frequencies_upserts_the_silver_counts
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      make_passage(doc, urn: "urn:d:1:2", sequence: 1)
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])
      shelve(urn: "urn:d:1:2", tokens: [%w[frontibus frons NOUN]])

      apply!(update_frequencies: true)
      row = @fulltext[:lemma_frequencies].where(lemma_folded: "frons", tier: "silver").first
      assert_equal 2, row[:passage_count]
      assert_equal 2, @fulltext[:lemma_frequency_totals].where(tier: "silver").sum(:passage_count),
                   "the silver upserts move the totals too"
    end

    # The surface-form table (Store::LemmaForms) rides the same switch:
    # both apply paths leave it equal to a wholesale derivation.
    def test_update_frequencies_adds_the_silver_surface_forms
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      make_passage(doc, urn: "urn:d:1:2", sequence: 1)
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN], %w[Fronte frons NOUN]])
      shelve(urn: "urn:d:1:2", tokens: [%w[frontibus frons NOUN]])
      table = @fulltext[:lemma_forms]
      forms = -> { table.order(:lemma_folded, :form_folded).select_map(%i[form_folded passage_count]) }

      apply!(update_frequencies: true)
      assert_equal [["fronte", 1], ["frontibus", 1]], forms.call
      incremental = forms.call
      Nabu::Store::LemmaForms.rebuild!(@fulltext)
      assert_equal forms.call, incremental

      lemmas.where(tier: "silver").delete
      Nabu::Store::LemmaForms.rebuild!(@fulltext)
      cache = Nabu::Store::SilverLemmaCache.new(path: File.join(@tmpdir, "cache.sqlite3"))
      cache.build!(shelf: @shelf)
      Nabu::Store::SilverLemmaIndexer.apply_cached!(catalog: @catalog, fulltext: @fulltext, cache: cache,
                                                    update_frequencies: true)
      assert_equal incremental, forms.call
    end

    def test_urns_scope_restricts_the_pass
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      make_passage(doc, urn: "urn:d:1:2", sequence: 1)
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[a ab X]])
      shelve(urn: "urn:d:1:2", tokens: [%w[b bc X]])

      result = apply!(urns: Set.new(%w[urn:d:1:2]))
      assert_equal 1, result.passages_indexed
      assert_equal %w[urn:d:1:2], urns_of(lemmas.select_map(:passage_id))
    end

    # Owner-ruled 2026-08-29 (flipping the P84-1 pin DELIBERATELY): a full
    # rebuild never projects the shelf — the projection is an owner-fired
    # act (`nabu lemma-enrich --index-only`), so the 99-minute replay tax
    # died with this test's old expectation.
    def test_full_rebuild_leaves_the_shelf_unprojected
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])

      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_shelf: @shelf)
      assert_empty lemmas_of("urn:d:1:1").where(tier: "silver").all,
                   "the shelf stays unprojected until the owner fires the apply"
      assert_empty @fulltext[:lemma_frequencies].where(tier: "silver").all
    end

    # P87-2: the cached apply lands rows IDENTICAL to the direct apply —
    # the cache moves the fold/group work, never the semantics.
    def test_cached_apply_is_row_identical_to_the_direct_apply
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      make_passage(doc, urn: "urn:d:1:2", sequence: 1)
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[Fronte frons NOUN], %w[fronte frons NOUN]])
      shelve(urn: "urn:d:1:2", tokens: [%w[et et CCONJ], ["x", nil, "X"]])

      direct = apply!(update_frequencies: true)
      reference = lemmas.where(tier: "silver")
                        .select_map(%i[passage_id lemma_folded lemma_raw surface_forms language tokens]).sort
      lemmas.where(tier: "silver").delete
      @fulltext[:lemma_frequencies].where(tier: "silver").delete

      cache = Nabu::Store::SilverLemmaCache.new(path: File.join(@tmpdir, "cache.sqlite3"))
      cache.build!(shelf: @shelf)
      cached = Nabu::Store::SilverLemmaIndexer.apply_cached!(
        catalog: @catalog, fulltext: @fulltext, cache: cache, update_frequencies: true
      )
      assert_equal direct.rows_inserted, cached.rows_inserted
      assert_equal direct.passages_indexed, cached.passages_indexed
      assert_equal reference,
                   lemmas.where(tier: "silver")
                         .select_map(%i[passage_id lemma_folded lemma_raw surface_forms language tokens]).sort
      assert_equal [1, 2], reference.map(&:last).sort
    end

    def test_cached_apply_honors_coverage_and_the_dictionary_filter
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", annotations: { "tokens" => [
                     { "form" => "In", "lemma" => "in" }
                   ] })
      make_passage(doc, urn: "urn:d:1:2", sequence: 1)
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])
      shelve(urn: "urn:d:1:2", tokens: [%w[fronte frons NOUN], %w[Aureliae Aurelius PROPN]])
      seed_dictionary!("frons")

      cache = Nabu::Store::SilverLemmaCache.new(path: File.join(@tmpdir, "cache.sqlite3"))
      cache.build!(shelf: @shelf)
      result = Nabu::Store::SilverLemmaIndexer.apply_cached!(
        catalog: @catalog, fulltext: @fulltext, cache: cache,
        dictionary_filter_slugs: %w[edr]
      )
      assert_equal 1, result.skipped_covered, "gold-covered urn skipped whole"
      assert_equal 1, result.filtered_lemmas, "unattested non-identity Aurelius dropped"
      assert_equal %w[frons], lemmas_of("urn:d:1:2").where(tier: "silver").select_map(:lemma_raw),
                   "attested frons lands; identity check rides the precomputed bit"
    end

    # P87-2: the bulk-apply window always restores the indexes — even
    # when the block raises (the ensure arm).
    def test_cycle_lemma_indexes_restores_indexes_even_on_raise
      rebuild_gold!
      index_names = -> { @fulltext.indexes(:passage_lemmas).keys.sort }
      before = index_names.call
      refute_empty before

      assert_raises(RuntimeError) do
        Nabu::Store::Indexer.cycle_lemma_indexes(@fulltext) do
          assert_empty index_names.call, "the window is bare"
          raise "boom"
        end
      end
      assert_equal before, index_names.call, "indexes restored by ensure"
    end

    # A file built before the postings index still carries the single
    # lemma_folded index: the bulk-apply window leaves it in the new shape.
    def test_cycle_lemma_indexes_moves_a_legacy_file_to_the_postings_index
      rebuild_gold!
      @fulltext.drop_index(:passage_lemmas, Nabu::Store::Indexer::LEMMA_POSTINGS_COLUMNS,
                           name: Nabu::Store::Indexer::LEMMA_POSTINGS_INDEX)
      @fulltext.add_index(:passage_lemmas, :lemma_folded)
      refute Nabu::Store::Indexer.lemma_postings_index?(@fulltext)

      Nabu::Store::Indexer.cycle_lemma_indexes(@fulltext) { nil }
      assert Nabu::Store::Indexer.lemma_postings_index?(@fulltext)
      refute_includes @fulltext.indexes(:passage_lemmas).keys, Nabu::Store::Indexer::LEGACY_LEMMA_INDEX
    end

    # The v1 lemma shape is retired: the projection refuses a pre-v2 lemma
    # table with the rebuild hint instead of writing its urn column.
    def test_a_v1_lemma_table_refuses_the_projection_with_the_rebuild_hint
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", annotations: { "tokens" => [{ "form" => "In", "lemma" => "in" }] })
      rebuild_gold!
      LegacyLemmaTable.widen!(@fulltext, @catalog)
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])

      error = assert_raises(Nabu::Store::Indexer::LegacyLemmaShape) { apply! }
      assert_match(/predates the v2 lemma shape.*full rebuild/, error.message)
    end

    # The arm-gate's other half: an index the owner never armed stays
    # silver-free through routine source refreshes — the projection can
    # never sneak back without an owner act.
    def test_refresh_source_stays_silver_free_when_unarmed
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_shelf: @shelf)

      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "edr",
                                           lemma_shelf: @shelf)
      assert_empty lemmas.where(tier: "silver").all,
                   "unarmed → the sync-refresh must NOT re-introduce silver"
    end

    def test_refresh_source_reapplies_the_silver_slice
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1")
      rebuild_gold!
      shelve(urn: "urn:d:1:1", tokens: [%w[fronte frons NOUN]])
      apply!(update_frequencies: true)
      assert_equal %w[silver], lemmas_of("urn:d:1:1").select_map(:tier)

      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "edr",
                                           lemma_shelf: @shelf)
      assert_equal %w[silver], lemmas_of("urn:d:1:1").select_map(:tier),
                   "a source re-sync must not silently strip its shelf-covered silver rows"
      assert_equal 1, @fulltext[:lemma_frequencies].where(lemma_folded: "frons", tier: "silver")
                                                   .get(:passage_count)
    end

    # -- licensed shelf records: the row names its asserting source --------
    # The Classical Syriac lane matches forms against SEDRA (CC BY-NC 4.0)
    # and stamps its records license_class "nc". Projected onto an open
    # passage, each row names SEDRA as the source that asserted it
    # (layer_source_id, the lemma layers' column) and SEDRA is recorded
    # among the index's layers, so every licence-aware reader reads the
    # row as nc — never as the open passage's own.

    def sedra!
      Nabu::Store::Source.create(slug: "sedra", name: "SEDRA", adapter_class: "TestAdapter", license_class: "nc")
    end

    def shelve_licensed(urn:, tokens:, model: "sedra", license_class: "nc", language: "syc")
      @shelf.append_batch!(language: language, records: [
                             Nabu::LemmaShelf::Record.new(
                               urn: urn, language: language, source: "edr", model: model,
                               model_version: "5.0", package: "syc:consonantal-exact-all", tokens: tokens,
                               generated_at: "2026-12-24T00:00:00Z", license_class: license_class
                             )
                           ])
    end

    SYRIAC = "ܘܡܠܟܐ ܕܘܝܕ"

    def seed_syriac
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", language: "syc", text: SYRIAC)
      make_passage(doc, urn: "urn:d:1:2", sequence: 1, language: "syc", text: SYRIAC)
      rebuild_gold!
    end

    def layer_column(urn) = lemmas_of(urn).select_map(:layer_source_id).uniq

    def test_a_licensed_record_names_its_asserting_source_on_every_row
      sedra = sedra!
      seed_syriac
      shelve_licensed(urn: "urn:d:1:1", tokens: [%w[ܘܡܠܟܐ ܡܠܟܐ X], %w[ܕܘܝܕ ܕܘܝܕ X]])
      shelve(urn: "urn:d:1:2", language: "syc", tokens: [%w[ܕܘܝܕ ܕܘܝܕ X]])

      result = apply!
      assert_equal 2, result.passages_indexed
      assert_equal [sedra.id], layer_column("urn:d:1:1"), "the nc lane's rows name SEDRA"
      assert_equal [nil], layer_column("urn:d:1:2"), "a record with no class stays the passage's own row"
      assert_equal [sedra.id], Nabu::Store::LemmaLayers.layer_ids(@fulltext),
                   "the index records SEDRA among its layers, so readers screen its rows"
      layers = Nabu::Query::LemmaLayers.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal "nc", layers.row_class("open", layer_column("urn:d:1:1").first)
    end

    def test_the_cached_apply_names_the_asserting_source_too
      sedra = sedra!
      seed_syriac
      shelve_licensed(urn: "urn:d:1:1", tokens: [%w[ܘܡܠܟܐ ܡܠܟܐ X]])
      shelve(urn: "urn:d:1:2", language: "syc", tokens: [%w[ܕܘܝܕ ܕܘܝܕ X]])
      cache = Nabu::Store::SilverLemmaCache.new(path: File.join(@tmpdir, "cache.sqlite3"))
      cache.build!(shelf: @shelf)

      result = Nabu::Store::SilverLemmaIndexer.apply_cached!(catalog: @catalog, fulltext: @fulltext, cache: cache)
      assert_equal 2, result.passages_indexed
      assert_equal [sedra.id], layer_column("urn:d:1:1")
      assert_equal [nil], layer_column("urn:d:1:2")
      assert_equal [sedra.id], Nabu::Store::LemmaLayers.layer_ids(@fulltext)
    end

    # Nothing to name the rows by — the asserting source has no catalog
    # row, the worker maps to no source, or the source's class is looser
    # than the record's: the record is not projected (an unnamed row would
    # read as the open passage's own).
    def test_a_licensed_record_whose_asserting_source_cannot_carry_its_class_is_not_projected
      seed_syriac
      shelve_licensed(urn: "urn:d:1:1", tokens: [%w[ܘܡܠܟܐ ܡܠܟܐ X]])
      shelve_licensed(urn: "urn:d:1:2", tokens: [%w[ܕܘܝܕ ܕܘܝܕ X]], model: "mystery")

      result = apply!
      assert_equal 0, result.passages_indexed, "SEDRA is not in the catalog; mystery names no source"
      assert_equal 2, result.skipped_licence
      assert_empty lemmas.where(tier: "silver").all

      Nabu::Store::Source.create(slug: "sedra", name: "SEDRA", adapter_class: "TestAdapter", license_class: "open")
      assert_equal 0, apply!.passages_indexed, "a source looser than the record's class cannot carry it"
    end

    # A lemma table built before the column (the live file until the full
    # rebuild) cannot name the asserting source: a licensed record is not
    # projected there, an unlicensed one is, exactly as before.
    def test_a_table_without_the_column_takes_no_licensed_rows
      sedra!
      seed_syriac
      OldLemmaShape.downgrade!(@fulltext)
      shelve_licensed(urn: "urn:d:1:1", tokens: [%w[ܘܡܠܟܐ ܡܠܟܐ X]])
      shelve(urn: "urn:d:1:2", language: "syc", tokens: [%w[ܕܘܝܕ ܕܘܝܕ X]])

      result = apply!
      assert_equal 1, result.passages_indexed
      assert_equal 1, result.skipped_licence
      assert_empty lemmas_of("urn:d:1:1").all
      assert_equal %w[silver], lemmas_of("urn:d:1:2").select_map(:tier)

      cache = Nabu::Store::SilverLemmaCache.new(path: File.join(@tmpdir, "cache.sqlite3"))
      cache.build!(shelf: @shelf)
      lemmas.where(tier: "silver").delete
      cached = Nabu::Store::SilverLemmaIndexer.apply_cached!(catalog: @catalog, fulltext: @fulltext, cache: cache)
      assert_equal [1, 1], [cached.passages_indexed, cached.skipped_licence]
      assert_empty lemmas_of("urn:d:1:1").all
    end

    # The live file before the full rebuild: a licensed lane projected
    # there by code that predated the licence rule left unnamed rows. A
    # re-projection on that old-shape table never removes them — the
    # passage reads covered and is skipped whole, as every covered passage.
    def test_an_old_shape_table_keeps_the_licensed_rows_already_projected
      sedra!
      seed_syriac
      OldLemmaShape.downgrade!(@fulltext)
      passage_id = @catalog[:passages].where(urn: "urn:d:1:1").get(:id)
      lemmas.insert(lemma_folded: "ܡܠܟܐ", lemma_raw: "ܡܠܟܐ", passage_id: passage_id, language: "syc",
                    surface_forms: "ܘܡܠܟܐ", tier: "silver")
      shelve_licensed(urn: "urn:d:1:1", tokens: [%w[ܘܡܠܟܐ ܡܠܟܐ X]])
      cache = Nabu::Store::SilverLemmaCache.new(path: File.join(@tmpdir, "cache.sqlite3"))
      cache.build!(shelf: @shelf)

      [apply!, Nabu::Store::SilverLemmaIndexer.apply_cached!(catalog: @catalog, fulltext: @fulltext, cache: cache)]
        .each do |result|
          assert_equal [0, 1, 0], [result.passages_indexed, result.skipped_covered, result.skipped_licence]
          assert_equal %w[ܡܠܟܐ], lemmas_of("urn:d:1:1").select_map(:lemma_raw), "the live row stays"
        end
    end
  end
end
