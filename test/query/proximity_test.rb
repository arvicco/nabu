# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Proximity (P14-8). Same rig as SearchTest/LemmaSearchTest:
  # fresh in-memory catalog, separate in-memory fulltext, index rebuilt with
  # the real Indexer — so the FTS5 NEAR runs over the true fold-both-sides
  # search forms, and the lemma-expansion path exercises the real
  # passage_lemmas index end to end.
  class ProximityTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(
        slug: "open", name: "Open", adapter_class: "TestAdapter", license_class: "open"
      )
      @nc = Nabu::Store::Source.create(
        slug: "nc", name: "NC", adapter_class: "TestAdapter", license_class: "nc"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    # -- helpers -------------------------------------------------------------

    def make_document(urn:, source: @open, title: "Corpus", language: "grc", withdrawn: false)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: title, language: language,
        content_sha256: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def make_passage(document, urn:, text:, sequence:, language: "grc", lemmas: [], withdrawn: false)
      tokens = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } }
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: JSON.generate({ "tokens" => tokens }),
        content_sha_raw: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def prox(**)
      Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext).run(**)
    end

    # -- text near text, Greek (John 1:1 shape) ------------------------------

    def test_greek_terms_within_window_hit_further_apart_miss
      doc = make_document(urn: "urn:d:grc")
      # λόγος and θεός two words apart (gap 1: "θεὸς ἦν ὁ λόγος").
      make_passage(doc, urn: "urn:d:grc:1", text: "καὶ θεὸς ἦν ὁ λόγος", sequence: 0)
      # far apart: seven words between them.
      make_passage(doc, urn: "urn:d:grc:2",
                        text: "λόγος μὲν οὖν ἐστιν ἀρχὴ πάντων καὶ τέλος ὁ θεός", sequence: 1)
      rebuild!

      near = prox(query: "λόγος", near: "θεός", window: 3)
      assert_equal %w[urn:d:grc:1], near.map(&:urn),
                   "only the passage where the terms sit within 3 tokens matches"
    end

    def test_window_widens_to_admit_the_far_passage
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:2",
                        text: "λόγος μὲν οὖν ἐστιν ἀρχὴ πάντων καὶ τέλος ὁ θεός", sequence: 0)
      rebuild!

      assert_empty prox(query: "λόγος", near: "θεός", window: 5)
      assert_equal %w[urn:d:grc:2], prox(query: "λόγος", near: "θεός", window: 9).map(&:urn)
    end

    # The fold-both-sides proof carried into NEAR: an UNACCENTED, final-sigma
    # -insensitive query finds the polytonic passage, and the SNIPPET brackets
    # BOTH terms — on the STORED (accented) text (P40-w: proximity left the
    # folded FTS snippet, which bracketed the θεοσ/λογοσ search skeleton, for the
    # pristine glyphs, exactly as plain/--exact search already did).
    def test_unaccented_query_matches_and_both_terms_are_highlighted
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "θεὸς ἦν ὁ λόγος", sequence: 0)
      rebuild!

      results = prox(query: "λογοσ", near: "θεος", window: 5)
      assert_equal 1, results.size
      assert_equal "θεὸς ἦν ὁ λόγος", results.first.text, "pristine text for display"
      snippet = results.first.snippet
      assert_includes snippet, "⟪θεὸς⟫", "the near term is bracketed in its stored spelling"
      assert_includes snippet, "⟪λόγος⟫", "the anchor term is bracketed too, as stored"
      refute_includes snippet, "θεοσ", "the folded search skeleton is never shown"
    end

    def test_near_is_order_independent
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "θεὸς ὁ λόγος", sequence: 0) # θεός before λόγος
      rebuild!

      assert_equal %w[urn:d:grc:1], prox(query: "λόγος", near: "θεός", window: 2).map(&:urn),
                   "NEAR matches regardless of which term comes first"
    end

    # -- text near text, Latin (v/u, j/i fold) -------------------------------

    def test_latin_fold_applies_on_both_near_terms
      doc = make_document(urn: "urn:d:lat", language: "lat", title: "Ovid")
      # stored with u/i spelling; queried with v/j spelling — the lat fold must
      # apply inside NEAR on both sides.
      make_passage(doc, urn: "urn:d:lat:1", text: "pacis amor deus est", sequence: 0, language: "lat")
      make_passage(doc, urn: "urn:d:lat:2", text: "amor longe positus a deo manet", sequence: 1, language: "lat")
      rebuild!

      hits = prox(query: "amor", near: "deus", window: 2)
      assert_equal %w[urn:d:lat:1], hits.map(&:urn), "only the close pair, folded u/i-insensitively"
    end

    # -- lemma-expanded anchor (the required lemma case) ---------------------

    def test_lemma_anchor_expands_to_surface_forms_before_near
      doc = make_document(urn: "urn:d:grc")
      # λέγω attested by the SUPPLETIVE aorist εἶπε — no shared surface with the
      # dictionary form; proximity must still find it near κύριος.
      make_passage(doc, urn: "urn:d:grc:1", text: "τάδε λέγει κύριος ὁ θεός", sequence: 0,
                        lemmas: [%w[λέγω λέγει], %w[κύριος κύριος]])
      make_passage(doc, urn: "urn:d:grc:2", text: "καὶ εἶπε κύριος πρὸς Μωυσῆν", sequence: 1,
                        lemmas: [%w[λέγω εἶπε], %w[κύριος κύριος]])
      # a passage attesting κύριος but NOT λέγω anywhere near — must not hit.
      make_passage(doc, urn: "urn:d:grc:3", text: "κύριος ποιμαίνει με", sequence: 2,
                        lemmas: [%w[κύριος κύριος]])
      rebuild!

      hits = prox(lemma: "λέγω", near: "κύριος", window: 3)
      assert_equal %w[urn:d:grc:1 urn:d:grc:2], hits.map(&:urn).sort,
                   "both the present λέγει and the suppletive aorist εἶπε count as λέγω near κύριος"
    end

    # A lemma anchor is an exact-lemma retrieval like `search --lemma`, which
    # has no relevance rank: its hits come in corpus order (passage id), the
    # FTS walk stops at the page, and no bm25 is computed over the expanded
    # OR of NEAR clauses (λόγος near θεός: 177 forms, 15 s of ranking live,
    # 2026-12-21). The long passage loaded first leads although bm25 would
    # rank the short one above it. A text anchor keeps its bm25 order.
    def test_lemma_anchor_hits_come_in_corpus_order
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1",
                        text: "καὶ ἐγένετο μετὰ ταῦτα πολλὰ καὶ ἄλλα ἐν τῇ πόλει καὶ λέγει κύριος ὁ θεὸς πάλιν",
                        sequence: 0, lemmas: [%w[λέγω λέγει], %w[κύριος κύριος]])
      make_passage(doc, urn: "urn:d:grc:2", text: "εἶπε κύριος ὁ θεός", sequence: 1,
                        lemmas: [%w[λέγω εἶπε], %w[κύριος κύριος]])
      rebuild!

      assert_equal %w[urn:d:grc:1 urn:d:grc:2], prox(lemma: "λέγω", near: "κύριος", window: 3).map(&:urn)
      assert_equal %w[urn:d:grc:1], prox(lemma: "λέγω", near: "κύριος", window: 3, limit: 1).map(&:urn),
                   "the page is the first hit in corpus order"
      assert_equal %w[urn:d:grc:2 urn:d:grc:1], prox(query: "κύριος", near: "θεός", window: 2).map(&:urn),
                   "a text anchor stays bm25-ranked: the short passage leads"
    end

    def test_lemma_anchor_with_no_attestations_is_empty
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "θεὸς ὁ λόγος", sequence: 0,
                        lemmas: [%w[θεός θεὸς]])
      rebuild!

      assert_empty prox(lemma: "ἀνύπαρκτος", near: "θεός", window: 5),
                   "a lemma with no surface forms in the corpus yields no proximity anchor"
    end

    # P26-4 (the P26-0 journaled decision, pinned): the lemma anchor is a
    # RETRIEVAL EXPANSION, so it deliberately reads BOTH tiers — a surface
    # form attested only by the silver (automatic) layer still expands the
    # anchor, mirroring search --lemma's inclusive stance. The hit itself is
    # real text the reader judges from its snippet; no per-hit annotation
    # claim is rendered that a tier label could attach to.
    def test_lemma_anchor_expands_through_silver_attested_forms
      silver = Nabu::Store::Source.create(
        slug: "diorisis", name: "Diorisis", adapter_class: "TestAdapter",
        license_class: "attribution"
      )
      doc = make_document(urn: "urn:d:silver", source: silver)
      make_passage(doc, urn: "urn:d:silver:1", text: "καὶ εἶπε κύριος πρὸς Μωυσῆν", sequence: 0,
                        lemmas: [%w[λέγω εἶπε], %w[κύριος κύριος]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "diorisis" => "silver" })

      hits = prox(lemma: "λέγω", near: "κύριος", window: 3)
      assert_equal %w[urn:d:silver:1], hits.map(&:urn),
                   "the silver-attested suppletive εἶπε expands the λέγω anchor"
    end

    # The expansion reads the precompiled surface-form table
    # (Store::LemmaForms); a file without it takes the live read of every
    # lemma row. Both give the same forms and the same hits. A table
    # flagged stale is still read — never the live scan, seconds over a
    # common lemma — and the answer says the table lags (#stale_forms_note).
    def test_lemma_expansion_from_the_forms_table_matches_the_live_read
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "τάδε λέγει κύριος ὁ θεός", sequence: 0,
                        lemmas: [%w[λέγω λέγει], %w[κύριος κύριος]])
      make_passage(doc, urn: "urn:d:grc:2", text: "καὶ εἶπε κύριος πρὸς Μωυσῆν", sequence: 1,
                        lemmas: [%w[λέγω εἶπε], %w[κύριος κύριος]])
      make_passage(doc, urn: "urn:d:grc:3", text: "λέγει δὲ αὐτοῖς", sequence: 2, lemmas: [%w[λέγω λέγει]])
      rebuild!
      query = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext)
      table_forms = query.send(:lemma_surface_forms, "λέγω")
      table_hits = prox(lemma: "λέγω", near: "κύριος", window: 3).map(&:urn)
      assert_equal %w[λεγει ειπε], table_forms, "the commonest form first"

      Nabu::Store::StaleAggregates.mark!(@fulltext, aggregate: Nabu::Store::LemmaForms::AGGREGATE,
                                                    scope: "corpus", reason: "test")
      assert_nil query.incomplete_hint, "a fresh table says nothing"
      @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].delete # a stale table is read, not the live rows
      assert_equal table_forms, query.send(:lemma_surface_forms, "λέγω")
      stale = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext)
      stale.run(lemma: "λέγω", near: "κύριος", window: 3)
      assert_match(/surface-form table is out of date.*nabu index maintain/, stale.incomplete_hint.to_s)
      rebuild!

      @fulltext.drop_table(Nabu::Store::LemmaForms::TABLE)
      assert_equal table_forms.sort, query.send(:lemma_surface_forms, "λέγω").sort
      assert_equal table_hits, prox(lemma: "λέγω", near: "κύριος", window: 3).map(&:urn)
    end

    # -- filters compose (catalog side, shared with Search) ------------------

    def test_language_and_license_filter_compose
      grc = make_document(urn: "urn:d:grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "θεὸς ὁ λόγος", sequence: 0)
      lat = make_document(urn: "urn:d:lat", source: @nc, language: "lat")
      make_passage(lat, urn: "urn:d:lat:1", text: "deus est amor", sequence: 0, language: "lat")
      rebuild!

      assert_equal %w[urn:d:grc:1], prox(query: "λόγος", near: "θεός", window: 3, lang: "grc").map(&:urn)
      assert_empty prox(query: "λόγος", near: "θεός", window: 3, license: "nc"),
                   "the grc hit is open-licensed, so an nc filter excludes it"
    end

    # -- honest boundaries ---------------------------------------------------

    def test_cross_passage_adjacency_is_not_a_hit
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "ὁ λόγος", sequence: 0)
      make_passage(doc, urn: "urn:d:grc:2", text: "ὁ θεός", sequence: 1)
      rebuild!

      assert_empty prox(query: "λόγος", near: "θεός", window: 10),
                   "the passage is the unit — terms in adjacent passages are not near"
    end

    def test_both_missing_or_both_given_anchors_raise
      assert_raises(ArgumentError) { prox(near: "θεός", window: 5) }
      assert_raises(ArgumentError) { prox(query: "λόγος", lemma: "λέγω", near: "θεός", window: 5) }
    end
    # -- the exhausted-inner-window honesty hint (P35-6, dev-loop §6b) --------
    # Ten short NEAR hits outrank (bm25) the one grc-labeled longer row;
    # limit 1 makes the inner window exactly 10 (Search::INNER_LIMIT_FACTOR),
    # so the lang filter empties the page while a match exists beyond it.

    def seed_window_exhausting_pairs(lat_rows: 10)
      doc = make_document(urn: "urn:d:lat", language: "lat")
      lat_rows.times do |i|
        make_passage(doc, urn: "urn:d:lat:#{i}", text: "arma virumque cano", sequence: i, language: "lat")
      end
      grc = make_document(urn: "urn:d:grc", language: "grc")
      long_text = "arma sits before cano yet far down the rank because this passage carries many more words"
      make_passage(grc, urn: "urn:d:grc:1", sequence: 0, language: "grc", text: long_text)
      rebuild!
    end

    # L5 (P35-6): the MAX_LEMMA_FORMS guard used to clip silently — a
    # pathological lemma's expansion lost rare inflections with no trace.
    # The clip now rides the same announcement channel.
    def test_lemma_expansion_clip_is_announced
      cap = Nabu::Query::Proximity::MAX_LEMMA_FORMS
      doc = make_document(urn: "urn:d:grc")
      pairs = (0..cap).map { |i| ["λέγω", "form#{i}"] }
      make_passage(doc, urn: "urn:d:grc:1", text: "λέγει ὁ θεός", sequence: 0, lemmas: pairs)
      rebuild!

      query = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext)
      query.run(lemma: "λέγω", near: "θεός", limit: 5)
      assert_match(/lemma expansion clipped at #{cap} surface forms/, query.incomplete_hint.to_s,
                   "a clipped expansion must never pose as the whole paradigm")

      query.run(query: "λέγει", near: "θεός", limit: 5)
      assert_nil query.incomplete_hint, "a text anchor never clips — and the flag resets per run"
    end

    # The completed walk (CatalogJoin#walked_page): the ranked window the
    # filter thinned is read on, so the pair beyond it is found, and a page
    # left short after every match was read says these are all.
    def test_exhausted_inner_window_under_filters_is_completed_by_the_walk
      seed_window_exhausting_pairs

      query = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext)
      results = query.run(query: "arma", near: "cano", lang: "grc", limit: 1)
      assert_equal %w[urn:d:grc:1], results.map(&:urn), "the walk reads past the filter-rejected rows"
      assert_nil query.incomplete_hint

      assert_equal %w[urn:d:grc:1], query.run(query: "arma", near: "cano", lang: "grc", limit: 5).map(&:urn)
      assert_equal Nabu::Query::CatalogJoin::WALK_COMPLETE_NOTE, query.incomplete_hint
    end

    def test_unexhausted_window_or_full_page_carries_no_hint
      seed_window_exhausting_pairs(lat_rows: 3)

      query = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:d:grc:1], query.run(query: "arma", near: "cano", lang: "grc", limit: 1).map(&:urn)
      assert_nil query.incomplete_hint, "the window reached the grc row — the page is honest"

      refute_empty query.run(query: "arma", near: "cano", limit: 1)
      assert_nil query.incomplete_hint, "no catalog-side filter was active"
    end

    # -- the document filters compose with proximity -------------------------

    # +undated+ undated passages of λέγω (εἶπε) near κύριε first in corpus
    # order, then one in a document dated 450–400 BCE (the real UD grc
    # PROIEL form εἶπας).
    def seed_dated_proximity(undated: 1)
      plain = make_document(urn: "urn:d:plain")
      undated.times do |index|
        make_passage(plain, urn: "urn:d:plain:#{index}", text: "εἶπε κύριε", sequence: index,
                            lemmas: [%w[λέγω εἶπε]])
      end
      dated = make_document(urn: "urn:d:dated")
      make_passage(dated, urn: "urn:d:dated:1", text: "εἶπας κύριε", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      @catalog[:document_axes].insert(document_id: dated.id, not_before: -450, not_after: -400,
                                      date_class: "composition", axis_source: "test")
      rebuild!
    end

    def test_a_date_window_composes_with_both_anchors
      seed_dated_proximity
      assert_equal %w[urn:d:dated:1], prox(lemma: "λέγω", near: "κύριε", from: -500, to: -300).map(&:urn)
      assert_equal %w[urn:d:dated:1], prox(query: "εἶπας", near: "κύριε", from: -500).map(&:urn)
      assert_empty prox(lemma: "λέγω", near: "κύριε", from: 1)
      assert_equal %w[urn:d:dated:1], prox(lemma: "λέγω", near: "κύριε", date_basis: "composition").map(&:urn)
    end

    # A lemma anchor whose first window is all undated: the filtered walk
    # reads on in corpus order and finds the dated match.
    def test_a_lemma_anchor_walks_past_a_window_the_filters_emptied
      seed_dated_proximity(undated: 12)
      query = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext, walk_page: 5)
      assert_equal %w[urn:d:dated:1], query.run(lemma: "λέγω", near: "κύριε", to: -1, limit: 1).map(&:urn)
      assert_nil query.incomplete_hint

      capped = Nabu::Query::Proximity.new(catalog: @catalog, fulltext: @fulltext, walk_page: 5, walk_ceiling: 5)
      assert_empty capped.run(lemma: "λέγω", near: "κύριε", to: -1, limit: 1)
      assert_match(/filtered walk read the first 5 matches/, capped.incomplete_hint.to_s,
                   "a cut walk says so, never a clean-looking empty page")
    end
  end
end
