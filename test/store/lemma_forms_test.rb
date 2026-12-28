# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # Nabu::Store::LemmaForms: the lemma surface-form table — per folded
  # lemma, its folded surface forms with passage counts — built by the
  # Indexer beside passage_lemmas and kept exact by the sync slice's
  # before/after delta. Same rig as LemmaFrequenciesTest; the
  # incremental-equals-wholesale test is the load-bearing one.
  class LemmaFormsTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    Forms = Nabu::Store::LemmaForms

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @source = Nabu::Store::Source.create(
        slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter", license_class: "open"
      )
      @silver = Nabu::Store::Source.create(
        slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    # -- helpers -------------------------------------------------------------

    def make_document(urn:, source: @source, language: "grc")
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: "T", language: language,
        content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    # +pairs+ is [[lemma, form], …].
    def make_passage(document, urn:, sequence:, pairs:, language: "grc")
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: pairs.map(&:last).join(" "), text_normalized: pairs.map(&:last).join(" "),
        annotations_json: JSON.generate({ "tokens" => pairs.map { |l, f| { "lemma" => l, "form" => f } } }),
        content_sha_raw: "x#{urn}#{pairs.join}", revision: 1, withdrawn: false
      )
    end

    def revise(urn, pairs)
      Nabu::Store::Passage.first(urn: urn).update(
        text: pairs.map(&:last).join(" "), text_normalized: pairs.map(&:last).join(" "),
        annotations_json: JSON.generate({ "tokens" => pairs.map { |l, f| { "lemma" => l, "form" => f } } })
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_tiers: { "auto" => "silver" })
    end

    def refresh!(**)
      Nabu::Store::Indexer.refresh_source!(catalog: @catalog, fulltext: @fulltext, slug: "proiel",
                                           lemma_tiers: { "auto" => "silver" }, **)
    end

    def form_rows
      @fulltext[Forms::TABLE].order(:lemma_folded, :form_folded)
                             .select(:lemma_folded, :form_folded, :passage_count).all
                             .map { |row| [row[:lemma_folded], row[:form_folded], row[:passage_count]] }
    end

    # The real λέγω attestations of the UD grc PROIEL fixture (εἶπας,
    # λέγειν, εἰπεῖν), plus a silver passage repeating λέγει.
    def seed
      doc = make_document(urn: "urn:d")
      make_passage(doc, urn: "urn:d:1", sequence: 0, pairs: [%w[σύ σὺ], %w[λέγω εἶπας]])
      make_passage(doc, urn: "urn:d:2", sequence: 1, pairs: [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
      make_passage(doc, urn: "urn:d:3", sequence: 2, pairs: [%w[λέγω λέγει]])
      auto = make_document(urn: "urn:a", source: @silver)
      make_passage(auto, urn: "urn:a:1", sequence: 0, pairs: [%w[λέγω λέγει], %w[λέγω Λέγει]])
    end

    # -- derivation ----------------------------------------------------------

    def test_rebuild_counts_each_folded_form_once_per_lemma_row
      seed
      rebuild!

      lego = form_rows.select { |row| row[0] == "λεγω" }
      # λέγει: urn:d:3 (gold) + urn:a:1 (silver, where λέγει and Λέγει fold
      # to one form — counted once for that row).
      assert_equal [["λεγω", "ειπασ", 1], ["λεγω", "ειπειν", 1], ["λεγω", "λεγει", 2], ["λεγω", "λεγειν", 1]],
                   lego
      assert Forms.usable?(@fulltext)
    end

    def test_the_folded_forms_equal_the_live_read_of_the_lemma_rows
      seed
      rebuild!

      live = @fulltext[:passage_lemmas].where(lemma_folded: "λεγω").all.flat_map do |row|
        row[:surface_forms].split(", ").map { |form| Nabu::Normalize.search_form(form, language: row[:language]) }
      end.uniq.sort
      assert_equal live, Forms.forms(@fulltext, ["λεγω"]).sort
      assert_equal "λεγει", Forms.forms(@fulltext, ["λεγω"]).first, "most-attested form first"
    end

    # The rows are keyed by the lemma row's language too, so a reader can
    # count a spelling in one language (`nabu lemma tulit --lang lat`);
    # #forms still unions every language.
    def test_rows_are_keyed_by_the_language_of_the_lemma_row
      seed
      lat = make_document(urn: "urn:l", language: "lat")
      make_passage(lat, urn: "urn:l:1", sequence: 0, pairs: [%w[λέγω λέγει]], language: "lat")
      rebuild!

      assert Forms.language_keyed?(@fulltext)
      rows = @fulltext[Forms::TABLE].where(lemma_folded: "λεγω", form_folded: "λεγει")
                                    .select_map(%i[language passage_count]).sort
      assert_equal [["grc", 2], ["lat", 1]], rows
      assert_equal "λεγει", Forms.forms(@fulltext, ["λεγω"]).first
    end

    # A fulltext built before the language key (the live file until its
    # rebuild) keeps taking the sync slice's deltas in its own shape, and
    # stays row-identical to a wholesale derivation of that shape.
    def test_a_table_without_the_language_key_takes_deltas_in_its_own_shape
      seed
      rebuild!
      old_shape = lambda do
        @fulltext.drop_table(Forms::TABLE)
        @fulltext.create_table(Forms::TABLE, without_rowid: true) do
          String :lemma_folded, null: false
          String :form_folded, null: false
          Integer :passage_count, null: false
          primary_key %i[lemma_folded form_folded]
        end
        Forms.derive!(@fulltext)
      end
      old_shape.call
      refute Forms.language_keyed?(@fulltext)

      revise("urn:d:1", [%w[σύ σὺ], %w[λέγω ἔλεγε]])
      refresh!
      incremental = form_rows
      old_shape.call
      assert_equal form_rows, incremental
      assert_equal([["λεγω", "λεγει", 2]], form_rows.select { |row| row[1] == "λεγει" })
    end

    def test_paged_derivation_with_small_flushes_equals_one_pass
      seed
      rebuild!
      reference = form_rows

      @fulltext[Forms::TABLE].delete
      Forms.derive!(@fulltext, page_rows: 1, flush_keys: 1)
      assert_equal reference, form_rows, "additive flushes over rowid pages sum to the one-pass table"
    end

    # -- incremental == wholesale --------------------------------------------

    def test_refresh_source_leaves_the_forms_identical_to_a_wholesale_rebuild
      seed
      rebuild!
      before = form_rows

      revise("urn:d:1", [%w[σύ σὺ], %w[λέγω ἔλεγε]]) # εἶπας leaves, ἔλεγε arrives
      revise("urn:d:3", [%w[λέγω λέγει], %w[λέγω λέγουσι]])
      refresh!
      incremental = form_rows

      rebuild!
      reference = form_rows
      refute_equal before, reference, "the revision must actually change the table"
      assert_equal reference, incremental, "refresh_source! must match a full rebuild exactly"
      refute(incremental.any? { |row| row[1] == "ειπασ" }, "a form whose last attestation left is pruned")
    end

    def test_a_whole_contribution_slice_flags_the_table_stale_and_maintain_heals_it
      seed
      rebuild!
      revise("urn:d:1", [%w[σύ σὺ], %w[λέγω ἔλεγε]])
      refresh!(bulk_threshold: 1)

      refute Forms.usable?(@fulltext), "no forms baseline on the bulk grain: flagged, never guessed"
      Nabu::Store::IndexMaintenance.run!(catalog: @catalog, fulltext: @fulltext)
      assert Forms.usable?(@fulltext)
      healed = form_rows
      rebuild!
      assert_equal form_rows, healed
    end

    def test_a_fulltext_without_the_table_syncs_without_creating_it
      seed
      rebuild!
      @fulltext.drop_table(Forms::TABLE)
      revise("urn:d:1", [%w[σύ σὺ], %w[λέγω ἔλεγε]])
      refresh!

      refute Forms.available?(@fulltext), "a missing table is never minted by a sync (nor does it force a rebuild)"
      refute Forms.usable?(@fulltext)
    end

    def test_a_stale_table_takes_no_delta
      seed
      rebuild!
      Nabu::Store::StaleAggregates.mark!(@fulltext, aggregate: Forms::AGGREGATE, scope: "corpus", reason: "test")
      frozen = form_rows
      revise("urn:d:1", [%w[σύ σὺ], %w[λέγω ἔλεγε]])
      refresh!

      assert_equal frozen, form_rows, "a delta never applies over a stale base"
    end

    def builder_law_catalog
      seed
      rebuild!
      @fulltext
    end

    def builder_law_build!(db) = Forms.rebuild!(db)

    def builder_law_starve!(db) = db.drop_table(Nabu::Store::Indexer::LEMMA_TABLE)

    def builder_law_rows(db) = db[Forms::TABLE]
  end
end
