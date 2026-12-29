# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Concord (P8-3) — the KWIC formatter over Search/LemmaSearch.
  # Same rig as SearchTest: an in-memory catalog + a separate in-memory
  # fulltext rebuilt with the real Indexer, so the fold-both-sides fold that
  # the keyword-location relies on is exercised end to end.
  class ConcordTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @open = Nabu::Store::Source.create(
        slug: "open", name: "Open", adapter_class: "TestAdapter", license_class: "open"
      )
    end

    def teardown
      @fulltext.disconnect
    end

    # -- helpers -------------------------------------------------------------

    def make_document(source: @open, urn: "urn:d:1", title: "Iliad", language: "grc",
                      license_override: nil)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: title, language: language,
        license_override: license_override, content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    def make_passage(document, urn:, text:, sequence:, language: "grc", lemmas: nil)
      annotations = if lemmas
                      JSON.generate({ "tokens" => lemmas.map { |l, f| { "lemma" => l, "form" => f } } })
                    else
                      "{}"
                    end
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: annotations, content_sha_raw: "x", revision: 1
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def concord(query = nil, **)
      Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext).run(query, **)
    end

    # -- text mode: keyword located in pristine text -------------------------

    # THE mapping test: an UNACCENTED query locates the keyword inside a Greek
    # passage carrying combining marks, and the row shows the PRISTINE accented
    # spelling — not the folded form.
    def test_text_mode_locates_the_pristine_accented_keyword
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "θεὰ μῆνιν ἄειδε", sequence: 0)
      rebuild!

      rows = concord("μηνιν", width: 6)
      assert_equal 1, rows.size
      row = rows.first
      assert_equal "μῆνιν", row.keyword, "the pristine accented keyword, not the folded μηνιν"
      assert_equal "θεὰ ".rjust(6), row.left
      assert_equal " ἄειδε".ljust(6), row.right
    end

    def test_text_mode_carries_urn_language_and_license
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν ἄειδε", sequence: 0)
      rebuild!

      row = concord("μηνιν").first
      assert_equal "urn:d:1:1", row.urn
      assert_equal "grc", row.language
      assert_equal "open", row.license_class
    end

    # -- width trimming + ellipses -------------------------------------------

    def test_width_trims_both_sides_with_ellipses
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1",
                        text: "ααααααααα ββββββββββ μῆνιν γγγγγγγγγγ δδδδδδδδδ", sequence: 0)
      rebuild!

      row = concord("μηνιν", width: 8).first
      assert_equal 8, row.left.length, "left trimmed to width"
      assert_equal 8, row.right.length, "right trimmed to width"
      assert row.left.start_with?("…"), "clipped left context marked with a leading ellipsis"
      assert row.right.end_with?("…"), "clipped right context marked with a trailing ellipsis"
    end

    def test_short_context_is_padded_not_ellipsized
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "θεὰ μῆνιν ἄειδε", sequence: 0)
      rebuild!

      row = concord("μηνιν", width: 20).first
      assert_equal 20, row.left.length
      refute_includes row.left, "…"
      assert row.left.end_with?("θεὰ ")
    end

    # -- alignment: keyword column identical across rows ---------------------

    def test_keyword_column_is_aligned_across_varying_length_matches
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "alpha μῆνιν beta", sequence: 0)
      make_passage(doc, urn: "urn:d:1:2", text: "gamma μῆνις delta epsilon", sequence: 1)
      rebuild!

      # Two different pristine keywords (μῆνιν vs μῆνις): a prefix query hits both.
      rows = concord("μηνι*", width: 12)
      assert_equal 2, rows.size
      assert_equal [12], rows.map { |r| r.left.length }.uniq,
                   "every left context is exactly width chars → the keyword column lines up"
      assert_equal %w[μῆνιν μῆνις], rows.map(&:keyword)
    end

    # -- unquoted words: the keyword is a whole word, not a substring --------
    #
    # Three unquoted words are an implicit AND; the index matches whole
    # tokens, so the keyword must too. Real lines (2026-12-20): the ITTB
    # John 1:1 and a Latin passage whose "sint" and "intellectum" carry
    # "in" inside them but hold the word itself only later.
    def test_unquoted_words_locate_a_whole_word_not_a_substring
      doc = make_document(language: "lat")
      make_passage(doc, urn: "urn:d:1:1", language: "lat", sequence: 0,
                        text: "digesta sint, per consequentiae magis intellectum quam in principio erat")
      make_passage(doc, urn: "urn:d:1:2", language: "lat", sequence: 1,
                        text: "in principio erat uerbum, et uerbum erat apud deum")
      rebuild!

      rows = concord("in principio erat", width: 20)
      assert_equal 2, rows.size
      assert_equal ["in principio erat"] * 2, rows.map(&:keyword),
                   "the words where they stand together, never the in of sint or intellectum"
      assert rows.first.left.end_with?("intellectum quam "), rows.first.left
    end

    # Scattered words (an AND whose words do not stand together): the
    # earliest whole word is the keyword, still never a substring.
    def test_scattered_unquoted_words_locate_the_earliest_whole_word
      doc = make_document(language: "lat")
      make_passage(doc, urn: "urn:d:1:1", language: "lat", sequence: 0,
                        text: "digesta sint, erat in illo principio")
      rebuild!

      row = concord("in principio erat", width: 20).first
      assert_equal "erat", row.keyword
      assert row.left.end_with?("digesta sint, "), row.left
    end

    def test_a_prefix_term_still_matches_inside_its_word_from_the_start
      doc = make_document(language: "lat")
      make_passage(doc, urn: "urn:d:1:1", language: "lat", sequence: 0,
                        text: "sint principia rerum")
      rebuild!

      assert_equal "principia", concord("princip*", width: 10).first.keyword
    end

    # -- East-Asian display width (P35-7) ------------------------------------
    #
    # Real Han (kanripo KR1h0004 Lunyu vocabulary): under char-count math a
    # padded left context of ideographs is width CHARS but 2×width display
    # cells, so the keyword column drifts right on Han lines. The alignment
    # authority is display cells (Nabu::Display.width), not String#length.
    # The keyword "道之本" is a punctuation-bounded FTS token so unicode61
    # returns all three passages; concord then locates it in pristine text.
    def test_kwic_left_context_aligns_by_display_cells_on_lzh_han
      doc = make_document(urn: "urn:d:lzh", title: "論語", language: "lzh")
      make_passage(doc, urn: "urn:d:lzh:1", text: "人，道之本。", sequence: 0, language: "lzh")
      make_passage(doc, urn: "urn:d:lzh:2", text: "天地人，道之本。", sequence: 1, language: "lzh")
      make_passage(doc, urn: "urn:d:lzh:3", text: "上，道之本。", sequence: 2, language: "lzh")
      rebuild!

      rows = concord("道之本", width: 12)
      assert_equal 3, rows.size, "the punctuation-bounded Han token matches every passage"
      assert_equal ["道之本"], rows.map(&:keyword).uniq
      assert_equal [12], rows.map { |r| Nabu::Display.width(r.left) }.uniq,
                   "every left context is exactly width DISPLAY CELLS → the keyword column lines up"
    end

    def test_kwic_clips_wide_context_by_display_cells_not_char_count
      doc = make_document(urn: "urn:d:lzh", title: "論語", language: "lzh")
      # 8 ideographs of left context (16 cells) must clip to fit width 8.
      make_passage(doc, urn: "urn:d:lzh:1", text: "天地人也孝弟忠信，道之本。",
                        sequence: 0, language: "lzh")
      rebuild!

      row = concord("道之本", width: 8).first
      assert row.left.start_with?("…"), "clipped wide context is marked with a leading ellipsis"
      assert_operator Nabu::Display.width(row.left), :<=, 8,
                      "the clipped-plus-ellipsis left context never exceeds width cells"
    end

    # -- occurrence policy: first occurrence per passage ---------------------

    def test_multiple_occurrences_in_one_passage_yield_one_row_at_the_first
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "μῆνιν πρώτη καὶ μῆνιν δευτέρα", sequence: 0)
      rebuild!

      rows = concord("μηνιν", width: 40)
      assert_equal 1, rows.size, "one row per passage, not one per occurrence"
      assert rows.first.left.strip.empty?, "the keyword is located at the FIRST occurrence"
    end

    # -- corpus order, not rank order ----------------------------------------

    def test_rows_come_in_corpus_urn_order_not_rank_order
      doc = make_document
      # A denser match would rank first in Search; concord must not use that order.
      make_passage(doc, urn: "urn:d:1:a", text: "μῆνιν once", sequence: 0)
      make_passage(doc, urn: "urn:d:1:b", text: "μῆνιν μῆνιν μῆνιν thrice", sequence: 1)
      rebuild!

      assert_equal %w[urn:d:1:a urn:d:1:b], concord("μηνιν").map(&:urn)
    end

    # -- lemma mode: surface form located ------------------------------------

    def test_lemma_mode_locates_the_matched_surface_form
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας τάδε", sequence: 0,
                        lemmas: [%w[λέγω εἶπας]])
      rebuild!

      rows = concord(nil, lemma: "λέγω", width: 6)
      assert_equal 1, rows.size
      assert_equal "εἶπας", rows.first.keyword, "the inflected surface form is the located keyword"
      assert_equal "σὺ δὲ ".rjust(6), rows.first.left
    end

    # A lemma layer's token can be the word as resolved (λέγει) where the
    # line as written carries editorial marks inside it (λέγ(ει), an
    # abbreviation expanded in brackets). The verse is real: a Byzantine
    # book epigram (DBBE occurrence 17332, verse 1). The keyword is the
    # written word, marks and all, in the keyword column.
    def test_lemma_mode_locates_a_form_written_with_editorial_marks_inside_it
      doc = make_document(urn: "urn:d:dbbe", title: "Epigram")
      make_passage(doc, urn: "urn:d:dbbe:1", text: "- ὀ ἀπό(στολος) λέγ(ει) -", sequence: 0,
                        lemmas: [%w[ὁ ὀ], %w[ἀπόστολος ἀπόστολος], %w[λέγω λέγει]])
      rebuild!

      row = concord(nil, lemma: "λέγω", width: 16).first
      assert_equal "λέγ(ει)", row.keyword, "the written word, its expansion brackets kept"
      assert_equal "- ὀ ἀπό(στολος) ".rjust(16), row.left
      assert_equal " -".ljust(16), row.right
    end

    # The same with a mark of a different kind: a verse divider inside a
    # word (DBBE occurrence 17034, verse 5: ἰσχύ|ος).
    def test_lemma_mode_locates_a_form_split_by_a_divider_mark
      doc = make_document(urn: "urn:d:dbbe", title: "Epigram")
      make_passage(doc, urn: "urn:d:dbbe:5", text: "ἢ μᾶλλον εἰπεῖν ἰσχύ|ος θείας ῥάβδον· |", sequence: 0,
                        lemmas: [%w[ἰσχύς ἰσχύος]])
      rebuild!

      row = concord(nil, lemma: "ἰσχύς", width: 16).first
      assert_equal "ἰσχύ|ος", row.keyword
      assert_equal "ἢ μᾶλλον εἰπεῖν ", row.left
    end

    # A mark that only follows the word is not part of it.
    def test_lemma_mode_keyword_does_not_swallow_a_trailing_mark
      doc = make_document(urn: "urn:d:dbbe", title: "Epigram")
      make_passage(doc, urn: "urn:d:dbbe:6", text: "κ(αὶ) τοῦ ἡλίου) φέρει", sequence: 0,
                        lemmas: [%w[ἥλιος ἡλίου]])
      rebuild!

      assert_equal "ἡλίου", concord(nil, lemma: "ἥλιος", width: 16).first.keyword
    end

    # -- P26-4: the lemma tier rides the row (concord is a formatter over
    # LemmaSearch, so it inherits the label; text mode claims no tier) -------

    def test_lemma_mode_passes_the_tier_through_for_silver_hits
      silver = Nabu::Store::Source.create(
        slug: "diorisis", name: "Diorisis", adapter_class: "TestAdapter",
        license_class: "attribution"
      )
      doc = make_document(source: silver, urn: "urn:d:silver", title: "Silver")
      make_passage(doc, urn: "urn:d:silver:1", text: "σὺ δὲ εἶπας τάδε", sequence: 0,
                        lemmas: [%w[λέγω εἶπας]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "diorisis" => "silver" })

      rows = concord(nil, lemma: "λέγω", width: 6)
      assert_equal ["silver"], rows.map(&:tier), "the renderer needs the tier to tag the row"
    end

    def test_gold_lemma_mode_and_text_mode_rows_stay_unlabeled
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας τάδε", sequence: 0,
                        lemmas: [%w[λέγω εἶπας]])
      rebuild!

      assert_equal ["gold"], concord(nil, lemma: "λέγω").map(&:tier),
                   "a gold hit carries its tier (renderers leave gold untagged)"
      assert_equal [nil], concord("ειπασ").map(&:tier),
                   "an FTS hit makes no annotation claim — tier stays nil"
    end

    # -- filters --------------------------------------------------------------

    def test_lang_filter_scopes_the_concordance
      grc = make_document(urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "aurora surgit", sequence: 0, language: "grc")
      lat = make_document(urn: "urn:d:lat", language: "lat")
      make_passage(lat, urn: "urn:d:lat:1", text: "aurora venit", sequence: 0, language: "lat")
      rebuild!

      assert_equal %w[urn:d:lat:1], concord("aurora", lang: "lat").map(&:urn)
    end

    def test_license_filter_is_exact_class
      doc = make_document(urn: "urn:d:1", license_override: "nc")
      make_passage(doc, urn: "urn:d:1:1", text: "libertas μῆνιν", sequence: 0)
      rebuild!

      assert_empty concord("μηνιν", license: "open")
      assert_equal %w[urn:d:1:1], concord("μηνιν", license: "nc").map(&:urn)
    end

    def test_limit_caps_the_row_count
      doc = make_document
      5.times { |i| make_passage(doc, urn: "urn:d:1:#{i}", text: "aurora #{i}", sequence: i) }
      rebuild!

      assert_equal 3, concord("aurora", limit: 3).size
    end

    def test_no_match_returns_empty
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "aurora", sequence: 0)
      rebuild!

      assert_empty concord("nonexistentword")
    end

    # -- diplomatic line-break rejoining (P14-5, conventions §9) --------------
    #
    # A ccmh-txt hyphen line indexes the COMPLETED word (text_normalized is
    # the fold of the rejoined derivation) while the pristine display keeps
    # the fragment + hyphen. Concord must highlight HONESTLY: the keyword is
    # the visible "mOdrova-" up to the line end — the appended tail maps to
    # the hyphen/EOL position — never fabricated display text.

    def make_hyphen_line(doc, urn:, text:, join:, sequence:)
      source = Nabu::Adapters::CcmhTxtParser.search_source(text, { "hyphen_join" => join })
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: urn, sequence: sequence, language: "chu",
        text: text,
        text_normalized: Nabu::Normalize.search_form(source, language: "chu"),
        annotations_json: JSON.generate({ "hyphen_join" => join }),
        content_sha_raw: "x", revision: 1
      )
    end

    def test_hyphen_split_keyword_highlights_the_visible_fragment_to_eol
      doc = make_document(title: "Suprasliensis", language: "chu")
      make_hyphen_line(doc, urn: "urn:d:1:1", text: ")i do s&mr)$ti . ne dobr@ mOdrova-",
                            join: { "tail" => "ti" }, sequence: 0)
      rebuild!

      rows = concord("mOdrovati", width: 10)
      assert_equal 1, rows.size, "the split word must be findable"
      row = rows.first
      assert_equal "mOdrova-", row.keyword,
                   "the keyword is what the line actually shows — fragment + hyphen, tail mapped to EOL"
      assert_equal "…ne dobr@ ", row.left
      assert_equal " " * 10, row.right, "nothing follows the hyphen on the pristine line"
    end

    def test_hyphen_continuation_line_locates_its_real_words_normally
      doc = make_document(title: "Suprasliensis", language: "chu")
      make_hyphen_line(doc, urn: "urn:d:1:2", text: "ti na c@lomOdrovanije k& bogu .",
                            join: { "orphan" => "ti" }, sequence: 0)
      rebuild!

      row = concord("bogu", width: 8).first
      refute_nil row
      assert_equal "bogu", row.keyword, "words on the continuation line locate via the normal path"
    end

    def test_hyphen_line_without_a_tail_annotation_falls_back_to_the_whole_line
      # A display ending in "-" whose passage carries NO hyphen_join tail
      # (e.g. a document-final fragment) keeps the defensive empty-keyword
      # fallback: the line renders, nothing is invented.
      doc = make_document(title: "Suprasliensis", language: "chu")
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "urn:d:1:3", sequence: 0, language: "chu",
        text: "kon)$C$no slo- mOdrovati", # a real word makes it findable; the "-" is mid-line
        text_normalized: Nabu::Normalize.search_form("kon)$C$no slo- mOdrovati", language: "chu"),
        annotations_json: "{}", content_sha_raw: "x", revision: 1
      )
      rebuild!

      row = concord("mOdrovati").first
      assert_equal "mOdrovati", row.keyword
    end

    # -- the page: total, sort, sample, filters ---------------------------------
    #
    # Real lines: the opening of the Iliad (1.1), of the Gospel of John in
    # the Vulgate (1.1) and of Caesar's Gallic War (1.1.1), cut to the
    # clause the tests need.

    def page(query = nil, **)
      Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext).page(query, **)
    end

    def latin_lines
      doc = make_document(urn: "urn:d:lat", title: "Lines", language: "lat")
      [["urn:d:lat:1", "Gallia est omnis divisa in partes tres"],
       ["urn:d:lat:2", "in principio erat uerbum et uerbum erat apud deum"],
       ["urn:d:lat:3", "quarum unam incolunt Belgae, aliam Aquitani, tertiam qui ipsorum lingua Celtae"],
       ["urn:d:lat:4", "hi omnes lingua, institutis, legibus inter se differunt"]].each_with_index do |(urn, text), i|
        make_passage(doc, urn: urn, text: text, sequence: i, language: "lat")
      end
      doc
    end

    def test_the_page_counts_every_match_when_the_pool_holds_them_all
      latin_lines
      rebuild!

      result = page("lingua", limit: 1)
      assert_equal 1, result.rows.size, "the limit cuts the lines shown"
      assert_equal 2, result.total, "the total counts every match, not the lines shown"
      refute result.bounded, "every match was read — the total is exact"
    end

    def test_a_pool_cut_without_catalog_filters_is_counted_exactly_by_the_index
      latin_lines
      rebuild!

      result = page("in", pool: 1)
      assert_equal 2, result.total, "in is a whole token: Gallia's and John's lines, never incolunt or inter"
      refute result.bounded, "one index count gives the exact total past the pool"
    end

    # A term read through the Han character index has no index count: its
    # exact total checks every posting through the catalogue (millions for
    # a common character, past a minute on the live library). Past the
    # pool it is a floor, and the page says why.
    def test_a_han_term_past_the_pool_is_a_floor_never_a_walk_of_every_posting
      doc = make_document(urn: "urn:d:han", language: "lzh")
      make_passage(doc, urn: "urn:d:han:1", text: "王曰叟不遠千里而來", sequence: 0, language: "lzh")
      make_passage(doc, urn: "urn:d:han:2", text: "孟子見梁惠王", sequence: 1, language: "lzh")
      make_passage(doc, urn: "urn:d:han:3", text: "王何必曰利", sequence: 2, language: "lzh")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, cjk_slugs: %w[open])
      concord = Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext)
      walked = false
      concord.instance_variable_get(:@search).define_singleton_method(:counted_walk) do |*args, **opts|
        walked = true
        super(*args, **opts)
      end
      result = concord.page("王", pool: 1)
      refute walked, "no walk of every posting for the total"
      assert result.bounded
      assert result.uncounted, "the page says the total was not counted"
      assert_equal 2, result.total, "the matches read: one past the pool"
      assert(result.notes.any? { |note| note.include?("not counted") }, result.notes.inspect)
      full = page("王")
      assert_equal 3, full.total, "within the pool every match is read and the total is exact"
      refute full.uncounted
    end

    def test_a_pool_cut_under_a_catalog_filter_is_a_bounded_total
      latin_lines
      rebuild!

      # No source stats are derived here, so the licence cannot be read
      # per source (the licensed totals below).
      result = page("lingua", pool: 1, license: "open")
      assert_equal 2, result.total, "the matches read: one past the pool"
      assert result.bounded, "the walk stopped at the pool: the total is a floor and says so"
      assert_equal 1, result.rows.size, "the lines come from the pool"
    end

    # -- a text total past the pool under a licence --------------------------------
    #
    # The full-text index has no licence column: the licence is read per
    # source off the source stats (Query::LicenseMix). A second source of
    # class nc holds two more lingua lines, one of them overridden to open;
    # a third, restricted, one more.

    def licensed_lines
      latin_lines
      nc = Nabu::Store::Source.create(slug: "nc-src", name: "NC", adapter_class: "TestAdapter", license_class: "nc")
      plain = make_document(source: nc, urn: "urn:n:1", language: "lat")
      make_passage(plain, urn: "urn:n:1:1", text: "lingua tertia", sequence: 0, language: "lat")
      freed = make_document(source: nc, urn: "urn:n:2", language: "lat", license_override: "open")
      make_passage(freed, urn: "urn:n:2:1", text: "lingua quarta", sequence: 0, language: "lat")
      held = Nabu::Store::Source.create(slug: "held-src", name: "Held", adapter_class: "TestAdapter",
                                        license_class: "restricted")
      kept = make_document(source: held, urn: "urn:h:1", language: "lat")
      make_passage(kept, urn: "urn:h:1:1", text: "lingua quinta", sequence: 0, language: "lat")
      rebuild!
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
    end

    def test_a_pool_cut_under_a_licence_is_counted_exactly
      licensed_lines
      { "open" => 3, "nc" => 1, "restricted" => 1, "attribution" => 0 }.each do |klass, expected|
        result = page("lingua", pool: 1, license: klass)
        assert_equal expected, result.total, klass
        refute result.bounded, "#{klass}: counted per source, never a floor"
      end
      assert_equal 3, page("lingua", pool: 1, license: "open", lang: "lat").total, "under the language too"
      assert_equal 1, page("lingua", pool: 1, license: "open", filters: { source: "nc-src" }).total
      assert_equal 2, page("lingua", pool: 1, license: "open", filters: { sources: %w[open] }).total
    end

    def test_the_held_out_classes_come_off_a_text_total_past_the_pool
      licensed_lines
      result = page("lingua", pool: 1, hold_out: %w[restricted research_private])
      assert_equal 4, result.total
      refute result.bounded
      assert_equal 5, page("lingua", pool: 1).total
      assert_equal 0, page("lingua", pool: 1, license: "restricted", hold_out: %w[restricted]).total
    end

    # Pure sources outnumbering the others are counted as the scope less
    # the others: the same total.
    def test_many_pure_sources_are_counted_as_the_rest_taken_off
      licensed_lines
      %w[a b c d].each do |name|
        source = Nabu::Store::Source.create(slug: "nc-#{name}", name: name, adapter_class: "TestAdapter",
                                            license_class: "nc")
        doc = make_document(source: source, urn: "urn:#{name}:1", language: "lat")
        make_passage(doc, urn: "urn:#{name}:1:1", text: "lingua #{name}", sequence: 0, language: "lat")
      end
      rebuild!
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      result = page("lingua", pool: 1, license: "nc")
      assert_equal 5, result.total, "four pure nc sources and the nc line of the mixed one"
      refute result.bounded
    end

    def test_a_mixed_source_past_the_count_ceiling_keeps_the_floor
      licensed_lines
      result = page("lingua", pool: 1, license: "open", count_ceiling: 1)
      assert result.bounded, "two matches in the mixed source, more than the one the ceiling lets be judged"
      refute page("lingua", pool: 1, license: "restricted", count_ceiling: 1).bounded,
             "the restricted lines are in a pure source: no judging"
    end

    def test_without_the_passage_grain_of_the_overrides_a_licensed_total_stays_a_floor
      licensed_lines
      @catalog[Nabu::Store::SourceStats::TABLE].update(license_override_passages_json: nil)
      assert page("lingua", pool: 1, license: "open").bounded, "rows not derived yet: not known"
      @catalog.alter_table(Nabu::Store::SourceStats::TABLE) { drop_column :license_override_passages_json }
      assert page("lingua", pool: 1, license: "open").bounded, "a catalog predating the column"
    end

    # The posting walk's ceiling stops a filtered walk: the page says so
    # (cut, a note) and its total is a floor, never a count.
    def test_a_walk_the_ceiling_stops_is_noted_and_its_total_is_a_floor
      closed = make_document(urn: "urn:d:0", language: "lat", license_override: "nc")
      make_passage(closed, urn: "urn:d:0:1", text: "lingua prima", sequence: 0, language: "lat")
      latin_lines
      rebuild!

      result = page("lingua", license: "open", walk_ceiling: 1)
      assert result.cut
      assert result.bounded
      assert_empty result.rows, "the one occurrence walked was filtered out"
      assert_match(/the walk read the term's first 1 occurrences in corpus order and stopped/, result.notes.first)
    end

    def test_sort_right1_orders_by_the_first_word_after_the_keyword
      latin_lines
      rebuild!

      rows = page("lingua", sort: "right1").rows
      assert_equal(%w[Celtae institutis], rows.map { |row| row.right.strip.split(/[ ,]/).reject(&:empty?).first })
    end

    def test_sort_left1_orders_by_the_word_before_the_keyword_case_and_accent_blind
      doc = make_document
      make_passage(doc, urn: "urn:d:1:1", text: "Ζεὺς μῆνιν ἔχει", sequence: 0)
      make_passage(doc, urn: "urn:d:1:2", text: "θεὰ μῆνιν ἄειδε", sequence: 1)
      make_passage(doc, urn: "urn:d:1:3", text: "ἄλγεα μῆνιν πολλά", sequence: 2)
      make_passage(doc, urn: "urn:d:1:4", text: "μῆνιν ἄειδε", sequence: 3)
      rebuild!

      rows = page("μηνιν", sort: "left1").rows
      assert_equal %w[urn:d:1:4 urn:d:1:3 urn:d:1:1 urn:d:1:2], rows.map(&:urn),
                   "nothing before the keyword first, then ἄλγεα < Ζεύς < θεά in Greek alphabetical order"
    end

    def test_sort_left2_and_right2_read_the_second_word_out
      doc = make_document(language: "lat")
      make_passage(doc, urn: "urn:d:1:1", text: "zeta alpha lingua beta zeta", sequence: 0, language: "lat")
      make_passage(doc, urn: "urn:d:1:2", text: "alpha zeta lingua zeta alpha", sequence: 1, language: "lat")
      rebuild!

      assert_equal %w[urn:d:1:2 urn:d:1:1], page("lingua", sort: "left2").rows.map(&:urn)
      assert_equal %w[urn:d:1:2 urn:d:1:1], page("lingua", sort: "right2").rows.map(&:urn)
      assert_equal %w[urn:d:1:1 urn:d:1:2], page("lingua", sort: "left1").rows.map(&:urn)
    end

    def test_sort_left_and_right_are_the_first_position
      latin_lines
      rebuild!

      assert_equal page("lingua", sort: "right1").rows.map(&:urn), page("lingua", sort: "right").rows.map(&:urn)
      assert_equal page("lingua", sort: "left1").rows.map(&:urn), page("lingua", sort: "left").rows.map(&:urn)
    end

    def test_an_unknown_sort_is_refused_naming_the_choices
      error = assert_raises(Nabu::Error) { page("lingua", sort: "middle") }
      assert_match(/left1, left2, right1, right2, date, source/, error.message)
    end

    def test_sort_date_puts_the_earliest_document_first_and_the_undated_last
      late = make_document(urn: "urn:d:late", title: "Late", language: "lat")
      make_passage(late, urn: "urn:d:late:1", text: "in principio erat uerbum", sequence: 0, language: "lat")
      early = make_document(urn: "urn:d:early", title: "Early", language: "lat")
      make_passage(early, urn: "urn:d:early:1", text: "Gallia est omnis divisa in partes tres", sequence: 0,
                          language: "lat")
      undated = make_document(urn: "urn:d:a-undated", title: "Undated", language: "lat")
      make_passage(undated, urn: "urn:d:a-undated:1", text: "hi in lingua differunt", sequence: 0, language: "lat")
      @catalog[:document_axes].insert(document_id: late.id, not_before: 382, not_after: 405,
                                      axis_source: "test", date_class: "composition")
      @catalog[:document_axes].insert(document_id: early.id, not_before: -58, not_after: -49,
                                      axis_source: "test", date_class: "composition")
      rebuild!

      rows = page("in", sort: "date").rows
      assert_equal %w[urn:d:early:1 urn:d:late:1 urn:d:a-undated:1], rows.map(&:urn)
      assert_equal [-58, 382, nil], rows.map(&:date_from)
    end

    # counts: true tallies every match read (not the lines shown) by
    # language, century of the document's primary date, and source; the
    # held-out classes are off the tally as they are off the lines.
    def test_counts_tally_the_matches_read_by_language_century_and_source
      closed = Nabu::Store::Source.create(slug: "closed", name: "C", adapter_class: "TestAdapter",
                                          license_class: "research_private")
      late = make_document(urn: "urn:d:late", title: "Late", language: "lat")
      make_passage(late, urn: "urn:d:late:1", text: "in principio erat uerbum", sequence: 0, language: "lat")
      early = make_document(urn: "urn:d:early", title: "Early", language: "lat")
      make_passage(early, urn: "urn:d:early:1", text: "Gallia est omnis divisa in partes tres", sequence: 0,
                          language: "lat")
      greek = make_document(urn: "urn:d:greek", title: "Greek", language: "grc")
      make_passage(greek, urn: "urn:d:greek:1", text: "in", sequence: 0)
      secret = make_document(source: closed, urn: "urn:d:secret", language: "lat")
      make_passage(secret, urn: "urn:d:secret:1", text: "in secreto", sequence: 0, language: "lat")
      @catalog[:document_axes].insert(document_id: late.id, not_before: 382, not_after: 405,
                                      axis_source: "test", date_class: "composition")
      @catalog[:document_axes].insert(document_id: early.id, not_before: -58, not_after: -49,
                                      axis_source: "test", date_class: "composition")
      rebuild!

      result = page("in", limit: 1, counts: true, hold_out: %w[research_private])
      assert_equal 1, result.rows.size
      assert_equal({ "lat" => 2, "grc" => 1 }, result.counts[:language])
      assert_equal({ "open" => 3 }, result.counts[:source])
      assert_equal({ -1 => 1, 4 => 1, nil => 1 }, result.counts[:century])
      assert_equal 3, result.counts[:over]
      assert_nil page("in").counts, "no tally unless asked"
    end

    def test_sort_source_groups_by_source_slug
      other = Nabu::Store::Source.create(slug: "aaa", name: "A", adapter_class: "TestAdapter", license_class: "open")
      latin_lines
      doc = make_document(source: other, urn: "urn:d:zzz", language: "lat")
      make_passage(doc, urn: "urn:d:zzz:1", text: "lingua Latina", sequence: 0, language: "lat")
      rebuild!

      rows = page("lingua", sort: "source").rows
      assert_equal %w[aaa open open], rows.map(&:source)
      assert_equal "urn:d:zzz:1", rows.first.urn
    end

    def test_the_same_seed_draws_the_same_sample
      doc = make_document(language: "lat")
      12.times do |i|
        make_passage(doc, urn: "urn:d:1:#{i.to_s.rjust(2, '0')}", text: "lingua #{i}", sequence: i, language: "lat")
      end
      rebuild!

      first = page("lingua", sample: 4, seed: 7)
      again = page("lingua", sample: 4, seed: 7)
      other = page("lingua", sample: 4, seed: 8)
      assert_equal 4, first.rows.size
      assert_equal first.rows.map(&:urn), again.rows.map(&:urn), "the same seed gives the same sample"
      refute_equal first.rows.map(&:urn), other.rows.map(&:urn), "another seed draws another sample"
      assert_equal 12, first.total, "the total stays the whole match set"
      assert_equal 7, first.seed
      assert_equal first.rows.map(&:urn).sort, first.rows.map(&:urn), "a sample shows in corpus order"
    end

    def test_a_sample_without_a_seed_names_the_seed_it_drew_with
      latin_lines
      rebuild!

      result = page("lingua", sample: 1)
      refute_nil result.seed
      assert_equal result.rows.map(&:urn), page("lingua", sample: 1, seed: result.seed).rows.map(&:urn)
    end

    def test_all_returns_every_match_past_the_limit
      latin_lines
      rebuild!

      result = page("in", limit: 1, all: true)
      assert_equal result.total, result.rows.size
    end

    def test_the_source_filter_scopes_the_concordance
      other = Nabu::Store::Source.create(slug: "aaa", name: "A", adapter_class: "TestAdapter", license_class: "open")
      latin_lines
      doc = make_document(source: other, urn: "urn:d:zzz", language: "lat")
      make_passage(doc, urn: "urn:d:zzz:1", text: "lingua Latina", sequence: 0, language: "lat")
      rebuild!

      assert_equal %w[urn:d:zzz:1], page("lingua", filters: { source: "aaa" }).rows.map(&:urn)
    end

    def test_the_date_window_filter_scopes_the_concordance
      early = make_document(urn: "urn:d:early", title: "Early", language: "lat")
      make_passage(early, urn: "urn:d:early:1", text: "in partes tres", sequence: 0, language: "lat")
      late = make_document(urn: "urn:d:late", title: "Late", language: "lat")
      make_passage(late, urn: "urn:d:late:1", text: "in principio", sequence: 0, language: "lat")
      @catalog[:document_axes].insert(document_id: early.id, not_before: -58, not_after: -49,
                                      axis_source: "test", date_class: "composition")
      @catalog[:document_axes].insert(document_id: late.id, not_before: 382, not_after: 405,
                                      axis_source: "test", date_class: "composition")
      rebuild!

      assert_equal %w[urn:d:early:1], page("in", filters: { to: 1 }).rows.map(&:urn)
    end

    def test_a_held_out_license_class_leaves_both_the_lines_and_the_total
      open_doc = make_document(urn: "urn:d:1", language: "lat")
      make_passage(open_doc, urn: "urn:d:1:1", text: "lingua prima", sequence: 0, language: "lat")
      closed = make_document(urn: "urn:d:2", language: "lat", license_override: "restricted")
      make_passage(closed, urn: "urn:d:2:1", text: "lingua secunda", sequence: 0, language: "lat")
      rebuild!

      result = page("lingua", hold_out: %w[restricted])
      assert_equal %w[urn:d:1:1], result.rows.map(&:urn)
      assert_equal 1, result.total
    end

    # The lemma path takes the document filters LemmaSearch honours and
    # refuses the rest (the metre filters) by name, never dropping one
    # silently.
    def test_lemma_mode_refuses_the_metre_filters_by_name
      error = assert_raises(Nabu::Error) { page(nil, lemma: "λέγω", filters: { meter: "hexameter" }) }
      assert_match(/does not yet compose with meter/, error.message)
      error = assert_raises(Nabu::Error) { page(nil, lemma: "λέγω", filters: { meter_pattern: "-uu" }) }
      assert_match(/meter-pattern/, error.message)
    end

    # -- lemma mode under the document filters -----------------------------------
    #
    # The UD Ancient Greek PROIEL lemma/form pairs (λέγω: εἶπας, λέγειν,
    # εἰπεῖν), on four documents created LATE FIRST, so passage order
    # (the lemma's default order) is the reverse of the date order:
    #
    #   late     101–200 CE, artifact, place Oxyrhynchus, lect grc:koi
    #   undated  no date
    #   classic  350–300 BCE, artifact, kind literary/poetry, facet genre
    #            epigram, lect grc:cla/att, artifact script grek
    #   old      450–400 BCE, composition, place Athenae, lect grc:cla/att

    def dated_lemma_corpus
      @late = lemma_document("urn:t:late", -> { [101, 200, "artifact", "Oxyrhynchus"] }, lect: "grc:koi")
      make_passage(@late, urn: "urn:t:late:1", text: "εἰπεῖν τάδε", sequence: 1, lemmas: [%w[λέγω εἰπεῖν]])
      @undated = lemma_document("urn:t:undated", nil)
      make_passage(@undated, urn: "urn:t:undated:1", text: "λέγειν οὐκ", sequence: 1, lemmas: [%w[λέγω λέγειν]])
      @classic = lemma_document("urn:t:classic", -> { [-350, -300, "artifact", nil] }, lect: "grc:cla/att")
      @catalog[:document_facets].insert(document_id: @classic.id, facet: "kind", value: "literary/poetry")
      @catalog[:document_facets].insert(document_id: @classic.id, facet: "genre", value: "epigram")
      @catalog[:document_axes].insert(document_id: @classic.id, axis_source: "artifact-script",
                                      artifact_script: "grek")
      make_passage(@classic, urn: "urn:t:classic:1", text: "λέγειν ἢ εἰπεῖν", sequence: 1,
                             lemmas: [%w[λέγω λέγειν], %w[λέγω εἰπεῖν]])
      @old = lemma_document("urn:t:old", -> { [-450, -400, "composition", "Athenae"] }, lect: "grc:cla/att")
      make_passage(@old, urn: "urn:t:old:1", text: "σὺ δὲ εἶπας.", sequence: 1, lemmas: [%w[σύ σὺ], %w[λέγω εἶπας]])
      make_passage(@old, urn: "urn:t:old:2", text: "λέγειν μέν", sequence: 2, lemmas: [%w[λέγω λέγειν]])
      rebuild!
    end

    def lemma_document(urn, dating, lect: nil)
      doc = make_document(urn: urn, title: urn)
      if dating
        not_before, not_after, date_class, place = dating.call
        @catalog[:document_axes].insert(document_id: doc.id, not_before: not_before, not_after: not_after,
                                        date_class: date_class, place_name: place, axis_source: "test")
      end
      @catalog[:document_facets].insert(document_id: doc.id, facet: "lect", value: lect) if lect
      doc
    end

    def lemma_urns(**filters)
      page(nil, lemma: "λέγω", filters: filters).rows.map(&:urn)
    end

    def test_lemma_mode_composes_with_a_date_window
      dated_lemma_corpus
      result = page(nil, lemma: "λέγω", filters: { from: -500, to: -300 })
      assert_equal %w[urn:t:classic:1 urn:t:old:1 urn:t:old:2], result.rows.map(&:urn),
                   "the two classical documents, in corpus order; the late and undated ones fall out"
      assert_equal 3, result.total
      refute result.bounded
      assert_equal "εἶπας", result.rows[1].keyword, "the keyword is still the attested surface form"
      assert_equal %w[urn:t:late:1], lemma_urns(from: 101, to: 200)
    end

    def test_lemma_mode_composes_with_the_date_basis
      dated_lemma_corpus
      assert_equal %w[urn:t:old:1 urn:t:old:2], lemma_urns(date_basis: "composition")
    end

    def test_lemma_mode_composes_with_the_place_filter
      dated_lemma_corpus
      assert_equal %w[urn:t:late:1], lemma_urns(place: "oxyrhynch%")
      assert_equal %w[urn:t:old:1 urn:t:old:2], lemma_urns(place: "Athenae")
    end

    def test_lemma_mode_composes_with_the_kind_and_a_facet
      dated_lemma_corpus
      assert_equal %w[urn:t:classic:1], lemma_urns(facets: { "kind" => "literary" }),
                   "the kind family: literary/poetry is under literary"
      assert_equal %w[urn:t:classic:1], lemma_urns(facets: { "genre" => "epigr%" })
      assert_empty lemma_urns(facets: { "kind" => "legal" })
    end

    def test_lemma_mode_composes_with_the_lect_filter
      dated_lemma_corpus
      lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      run = lambda do |lect|
        Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext, lects: lects)
                            .page(nil, lemma: "λέγω", filters: { lect: lect }).rows.map(&:urn)
      end
      assert_equal %w[urn:t:late:1], run.call("grc:koi")
      assert_equal %w[urn:t:classic:1 urn:t:old:1 urn:t:old:2], run.call("grc:cla")
    end

    def test_lemma_mode_composes_with_the_script_filter
      dated_lemma_corpus
      assert_equal %w[urn:t:classic:1], lemma_urns(script: "grek")
    end

    # Sorted by date, the lemma concordance reads the lemma's OWN date
    # order, so a pool smaller than the matches holds the oldest
    # attestations — not the first ones in passage order sorted after.
    def test_a_lemma_concordance_sorted_by_date_pools_the_oldest_attestations
      dated_lemma_corpus
      result = page(nil, lemma: "λέγω", sort: "date", pool: 2)
      assert_equal %w[urn:t:old:1 urn:t:old:2], result.rows.map(&:urn),
                   "the two oldest, though the late document comes first in passage order"
      assert_equal 5, result.total, "two of five read, every one counted"
      refute result.bounded
      assert_equal [-450, -400], [result.rows.first.date_from, result.rows.first.date_to]

      whole = page(nil, lemma: "λέγω", sort: "date")
      assert_equal %w[urn:t:old:1 urn:t:old:2 urn:t:classic:1 urn:t:late:1 urn:t:undated:1], whole.rows.map(&:urn),
                   "oldest first, undated last"
      assert_equal 5, whole.total
      refute whole.bounded
    end

    def test_a_lemma_concordance_sorted_by_date_takes_the_filters
      dated_lemma_corpus
      result = page(nil, lemma: "λέγω", sort: "date", filters: { from: -400 })
      assert_equal %w[urn:t:old:1 urn:t:old:2 urn:t:classic:1 urn:t:late:1], result.rows.map(&:urn)
    end

    # The text path is untouched by the lemma wiring: it still takes every
    # document filter, the metre ones among them, and pools in corpus order.
    def test_the_text_path_is_unchanged
      dated_lemma_corpus
      result = page("λεγειν", filters: { from: -500, to: -300 })
      assert_equal %w[urn:t:classic:1 urn:t:old:2], result.rows.map(&:urn)
      assert_equal 2, result.total
      assert_equal %w[urn:t:classic:1], page("λεγειν", filters: { facets: { "kind" => "literary" } }).rows.map(&:urn)
      assert_empty page("λεγειν", filters: { meter: "hexameter" }).rows, "the metre filter composes, unrefused"
      sorted = page("λεγειν", sort: "date", pool: 2)
      assert_equal %w[urn:t:classic:1 urn:t:undated:1], sorted.rows.map(&:urn),
                   "a text pool is still the first matches in index order (undated, classic), sorted after"
    end

    def test_lemma_mode_takes_the_source_filter
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας τάδε", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      rebuild!

      assert_equal 1, page(nil, lemma: "λέγω", filters: { source: "open" }).total
      assert_equal 0, page(nil, lemma: "λέγω", filters: { source: "elsewhere" }).total
    end

    # -- a lemma's total past the pool -------------------------------------------
    #
    # A common lemma overflows the pool; its total is still exact — off the
    # postings index with no filter but the language, through the catalog
    # under a filter while the candidates fit the count ceiling — and a
    # floor only past that ceiling.

    def test_a_lemma_pool_cut_is_counted_exactly_off_the_index
      dated_lemma_corpus
      result = page(nil, lemma: "λέγω", pool: 2)
      assert_equal 2, result.rows.size, "the lines come from the pool"
      assert_equal 5, result.total, "every attesting passage, though two were read"
      refute result.bounded
      refute result.complete, "the page still says its lines are the pool's"
      assert_equal 5, page(nil, lemma: "λέγω", lang: "grc", pool: 1).total, "the language rides the index count"
      assert_equal 0, page(nil, lemma: "λέγω", lang: "lat", pool: 1).total
    end

    def test_a_lemma_pool_cut_under_a_document_filter_is_counted_exactly
      dated_lemma_corpus
      result = page(nil, lemma: "λέγω", pool: 1, filters: { from: -500, to: -300 })
      assert_equal 3, result.total, "the two classical documents' three attesting passages"
      refute result.bounded
      assert_equal 5, page(nil, lemma: "λέγω", pool: 1, license: "open").total
      assert_equal 4, page(nil, lemma: "λέγω", pool: 1, filters: { from: -500 }).total,
                   "every dated document from 500 BCE on; the undated one falls out"
    end

    def test_a_lemma_count_past_the_count_ceiling_stays_a_floor
      dated_lemma_corpus
      result = page(nil, lemma: "λέγω", pool: 1, count_ceiling: 2, filters: { from: -500, to: -300 })
      assert result.bounded, "three candidates past a ceiling of two: the count is not paid"
      assert_equal 2, result.total, "the floor: the matches read, one past the pool"
      refute page(nil, lemma: "λέγω", pool: 1, count_ceiling: 2).bounded,
             "the index count reads no candidate through the catalog, so no ceiling binds it"
    end

    def test_a_held_out_class_is_taken_off_a_lemma_total_past_the_pool
      dated_lemma_corpus
      closed = make_document(urn: "urn:t:closed", title: "Closed", license_override: "restricted")
      make_passage(closed, urn: "urn:t:closed:1", text: "λέγειν δέ", sequence: 1, lemmas: [%w[λέγω λέγειν]])
      rebuild!

      result = page(nil, lemma: "λέγω", pool: 1, hold_out: %w[restricted research_private])
      assert_equal 5, result.total, "six attesting passages, the restricted one held out"
      refute result.bounded
      assert_equal 6, page(nil, lemma: "λέγω", pool: 1).total
      assert_equal 0, page(nil, lemma: "λέγω", pool: 1, license: "restricted", hold_out: %w[restricted]).total
    end

    def test_a_cut_walk_counted_past_says_the_total_is_whole
      undated = make_document(urn: "urn:d:0", title: "Undated")
      make_passage(undated, urn: "urn:d:0:1", text: "εἶπας", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      doc = make_document(urn: "urn:d:tb", title: "Treebank")
      make_passage(doc, urn: "urn:d:tb:1", text: "σὺ δὲ εἶπας", sequence: 0, lemmas: [%w[λέγω εἶπας]])
      @catalog[:document_axes].insert(document_id: doc.id, not_before: -450, not_after: -400,
                                      date_class: "composition", axis_source: "test")
      rebuild!

      result = page(nil, lemma: "λέγω", filters: { from: -500 }, walk_ceiling: 1)
      assert result.cut, "the walk read the undated attestation only"
      assert_empty result.rows
      refute result.bounded
      assert_equal 1, result.total
      assert_match(/the total counts every match/, result.notes.first)
      refute_match(/floor/, result.notes.first)
    end

    # -- the keyword: phrases and long passages ---------------------------------

    def test_a_quoted_phrase_fills_the_keyword_column
      latin_lines
      rebuild!

      row = page('"in principio erat"').rows.first
      assert_equal "in principio erat", row.keyword
    end

    def test_unquoted_words_standing_together_fill_the_keyword_column
      latin_lines
      rebuild!

      row = page("in principio erat").rows.first
      assert_equal "in principio erat", row.keyword, "the words stand together in the line: all three are the keyword"
    end

    # A long passage (a whole speech held as one passage): the keyword far
    # into it is located and the context around it is the real one.
    def test_a_keyword_deep_in_a_long_passage_is_located
      doc = make_document(language: "lat")
      filler = "Gallia est omnis divisa in partes tres " * 60
      make_passage(doc, urn: "urn:d:1:1", text: "#{filler}quarum unam incolunt Belgae", sequence: 0, language: "lat")
      rebuild!

      row = page("Belgae", width: 20).rows.first
      assert_equal "Belgae", row.keyword
      assert row.left.end_with?("unam incolunt "), row.left
    end

    # The memoized fold must be Normalize.fold_with_map exactly — string
    # and map — on every script it serves, marks and final sigma included.
    def test_the_memoized_fold_is_the_normalize_fold
      concord = Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext)
      {
        "grc" => "Μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος οὐλομένην, ἣ μυρί᾽ Ἀχαιοῖς ἄλγε᾽ ἔθηκε",
        "lat" => "Gallia est omnis divisa in partes tres, quarum unam incolunt Belgae",
        "got" => "hlaif unsarana þana sinteinan gif uns himma daga",
        "lzh" => "學而時習之，不亦說乎",
        "chu" => "въ началѣ бѣ слово"
      }.each do |language, text|
        assert_equal Nabu::Normalize.fold_with_map(text, language: language),
                     concord.send(:fold_map, text, language), language
      end
    end

    def test_a_long_passage_across_lines_locates_the_keyword_and_flattens_its_context
      doc = make_document(language: "lat")
      filler = "Gallia est omnis divisa\nin partes tres\n" * 60
      make_passage(doc, urn: "urn:d:1:1", text: "#{filler}quarum unam\nincolunt Belgae", sequence: 0, language: "lat")
      rebuild!

      row = page('"incolunt Belgae"', width: 20).rows.first
      assert_equal "incolunt Belgae", row.keyword, "a phrase across a line break is the keyword"
      assert row.left.end_with?("tres quarum unam "), row.left
      refute_includes row.left, "\n"
    end

    def test_a_long_passage_keeps_the_first_occurrence
      doc = make_document(language: "lat")
      filler = "Gallia est omnis divisa in partes tres " * 60
      make_passage(doc, urn: "urn:d:1:1", text: "hic Belgae #{filler} illic Belgae", sequence: 0, language: "lat")
      rebuild!

      row = page("Belgae", width: 10).rows.first
      assert row.left.end_with?("hic "), "the first occurrence, near the start: #{row.left.inspect}"
    end

    # A non-commercial lemma layer's row on an open passage (Store::LemmaLayers):
    # the concordance labels it by the ROW's licence, keeps it out of the
    # open view and out of a page that holds nc back.
    def test_a_layer_row_carries_its_own_licence_into_the_concordance
      nc = Nabu::Store::Source.create(slug: "layer", name: "Layer", adapter_class: "TestAdapter",
                                      license_class: "nc")
      doc = make_document(urn: "urn:sc:dhp", title: "Dhammapada", language: "pli")
      passage = make_passage(doc, urn: "urn:sc:dhp21:1", text: "Appamādo amatapadaṁ,", sequence: 0,
                                  language: "pli")
      rebuild!
      LemmaLayerRows.plant(@fulltext, passage, lemma: "appamāda", form: "Appamādo", layer: nc)

      rows = concord(lemma: "appamāda")
      assert_equal([%w[urn:sc:dhp21:1 nc]], rows.map { |row| [row.urn, row.license_class] })
      assert_equal "Appamādo", rows.first.keyword
      assert_empty concord(lemma: "appamāda", license: "open")
      held = Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext)
                                 .page(lemma: "appamāda", hold_out: ["nc"])
      assert_empty held.rows
    end

    # -- one word, one answer however it is typed ----------------------------

    # The wrappings a reader types around a word: quotes of every kind,
    # guillemets, backticks, brackets and trailing punctuation. The index's
    # tokenizer drops them all, so the match is the bare word's — and the
    # located keyword and both contexts must be the bare word's too.
    WRAPPINGS = ["'%s'", '"%s"', "‘%s’", "“%s”", "„%s“", "«%s»", "‹%s›", "»%s«", "`%s`", "(%s)", "[%s]",
                 "%s.", "%s,", "%s;", "¿%s?", "¡%s!", "'%s", "%s'", "«%s", "'\"%s\"'"].freeze

    def concremavit_lines
      doc = make_document(urn: "urn:d:1", language: "lat")
      make_passage(doc, urn: "urn:d:1:1", sequence: 0, language: "lat",
                        text: "qui dum rebellantes eos inuenisset, omnem urbem igne concremauit et templum")
      make_passage(doc, urn: "urn:d:1:2", sequence: 1, language: "lat",
                        text: "Hierosolymis «concremauit» cunctumque generis")
      rebuild!
    end

    def test_a_word_in_any_wrapping_locates_exactly_as_the_bare_word
      concremavit_lines
      bare = concord("concremavit", width: 20).map(&:to_h)
      assert_equal 2, bare.size
      assert(bare.all? { |row| row[:keyword] == "concremauit" && row[:located] })

      WRAPPINGS.each do |wrapping|
        typed = format(wrapping, "concremavit")
        assert_equal bare, concord(typed, width: 20).map(&:to_h), "#{typed} must locate as the bare word"
      end
    end

    def test_a_wrapped_phrase_locates_as_the_bare_phrase
      concremavit_lines
      bare = concord("igne concremavit", width: 20).map(&:to_h)
      assert_equal "igne concremauit", bare.first[:keyword]
      ["“igne concremavit”", "'igne concremavit'", "«igne concremavit»", "\"igne concremavit.\""].each do |typed|
        assert_equal bare, concord(typed, width: 20).map(&:to_h), "#{typed} must locate as the bare phrase"
      end
    end

    # A word with a mark inside it is looked for as typed, then as its
    # pieces — the tokenizer's own split.
    def test_a_word_with_an_inner_mark_falls_back_to_its_pieces
      doc = make_document(urn: "urn:d:1", language: "lat")
      make_passage(doc, urn: "urn:d:1:1", sequence: 0, language: "lat", text: "hic est homo bonus")
      rebuild!

      row = concord("hic-homo").first
      assert row.located
      assert_equal "hic", row.keyword
    end

    # A hit whose keyword cannot be found in the line as written (the index
    # holds a form the line cannot be mapped back to) is marked, carries no
    # context, and never passes the passage's opening off as the words
    # after the keyword.
    def test_a_keyword_that_cannot_be_mapped_back_is_marked_unlocated
      doc = make_document(urn: "urn:d:1", language: "lat")
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "urn:d:1:1", sequence: 0, language: "lat",
        text: "qui dum rebellantes eos inuenisset", text_normalized: "ignotum verbum",
        annotations_json: "{}", content_sha_raw: "x", revision: 1
      )
      make_passage(doc, urn: "urn:d:1:2", sequence: 1, language: "lat", text: "ignotum verbum hic")
      rebuild!

      rows = concord("ignotum")
      assert_equal %w[urn:d:1:1 urn:d:1:2], rows.map(&:urn)
      lost, found = rows
      refute lost.located
      assert_equal ["", "", ""], [lost.left, lost.keyword, lost.right]
      assert found.located
      assert_equal "ignotum", found.keyword
    end

    # -- a stage in the language filter ---------------------------------------

    def staged_latin
      @lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      medieval = make_document(urn: "urn:t:med", title: "Chronicon", language: "lat")
      @catalog[:document_facets].insert(document_id: medieval.id, facet: "lect", value: "lat:med")
      make_passage(medieval, urn: "urn:t:med:1", sequence: 0, language: "lat", text: "urbem igne concremavit")
      make_passage(medieval, urn: "urn:t:med:2", sequence: 1, language: "grc", text: "concremavit graece")
      late = make_document(urn: "urn:t:late", title: "Historia", language: "lat")
      @catalog[:document_facets].insert(document_id: late.id, facet: "lect", value: "lat:late")
      make_passage(late, urn: "urn:t:late:1", sequence: 0, language: "lat", text: "templum concremauit")
      classical = make_document(urn: "urn:t:cla", title: "Ab urbe condita", language: "lat")
      make_passage(classical, urn: "urn:t:cla:1", sequence: 0, language: "lat", text: "castra concremauit")
      rebuild!
    end

    def staged_page(query, **)
      Nabu::Query::Concord.new(catalog: @catalog, fulltext: @fulltext, lects: @lects).page(query, **)
    end

    # lat:med in the language filter is the stage filter (the lect rule)
    # over Latin passages: the Late and Classical lines, and the Greek
    # passage of the medieval document, stay out.
    def test_a_stage_in_the_language_filter_is_honoured
      staged_latin
      page = staged_page("concremavit", lang: "lat:med")
      assert_equal %w[urn:t:med:1], page.rows.map(&:urn)
      assert_equal 1, page.total
      assert_equal "lat:med", page.stage.lect
      assert_equal "Medieval Latin", page.stage.name
      by_lect = staged_page("concremavit", lang: "lat", filters: { lect: "lat:med" })
      assert_equal %w[urn:t:med:1], by_lect.rows.map(&:urn), "the same rule as the lect filter over Latin"
      assert_equal 3, staged_page("concremavit", lang: "lat").total, "the bare code keeps every period"
      assert_nil staged_page("concremavit", lang: "lat").stage
    end

    def test_a_stage_in_the_language_filter_composes_with_a_lemma
      staged_latin
      page = staged_page(nil, lemma: "concremo", lang: "lat:med")
      assert_equal "lat:med", page.stage.lect
    end

    def test_an_unknown_stage_is_refused_naming_the_stages_held
      staged_latin
      error = assert_raises(Nabu::Error) { staged_page("concremavit", lang: "lat:xyz") }
      assert_match(/holds no "lat:xyz"/, error.message)
      assert_match(/lat:med \(Medieval Latin\)/, error.message)
    end

    def test_a_stage_given_twice_is_refused
      staged_latin
      error = assert_raises(Nabu::Error) do
        staged_page("concremavit", lang: "lat:med", filters: { lect: "lat:late" })
      end
      assert_match(/give the stage once/, error.message)
    end

    # The classes held out leave the lines and the total; the page says how
    # many it is not showing.
    def test_the_page_counts_the_matches_the_held_out_classes_leave_out
      open_doc = make_document(urn: "urn:d:1", language: "lat")
      make_passage(open_doc, urn: "urn:d:1:1", text: "lingua prima", sequence: 0, language: "lat")
      closed = make_document(urn: "urn:d:2", language: "lat", license_override: "restricted")
      make_passage(closed, urn: "urn:d:2:1", text: "lingua secunda", sequence: 0, language: "lat")
      make_passage(closed, urn: "urn:d:2:2", text: "lingua tertia", sequence: 1, language: "lat")
      rebuild!

      assert_equal 2, page("lingua", hold_out: %w[restricted]).withheld
      assert_equal 0, page("lingua").withheld
      floor = page("lingua", hold_out: %w[restricted], pool: 1)
      assert floor.bounded
      assert_equal 1, floor.withheld, "a floor total: those among the matches read"
    end

    def test_past_the_pool_the_matches_held_out_are_counted_exactly
      licensed_lines
      result = page("lingua", pool: 1, hold_out: %w[restricted research_private])
      refute result.bounded
      assert_equal 1, result.withheld, "the restricted source's one line, counted per source"
    end
  end
end
