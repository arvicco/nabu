# frozen_string_literal: true

require "test_helper"
require "json"

module Query
  # Nabu::Query::Etym (P14-1): the reconstruction crosswalk walk — attested
  # lemma → proto entry (reflex fold match) → cognate reflexes with corpus
  # attestation counts → proto-to-proto ascent (bounded, one hop up). The
  # shelves load end-to-end from the real wiktionary-recon fixtures; the
  # attested side is the real Indexer over store-level passages with gold
  # token annotations (the LemmaSearch rig).
  class EtymTest < Minitest::Test
    include StoreTestDB

    # The shelf load is identical for every test: replayed once per class
    # into a template, each test gets its own fresh copy (StoreTestDB).
    def setup
      @catalog = class_template_db do |db|
        recon = Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions (kaikki.org)",
          adapter_class: "Nabu::Adapters::WiktionaryRecon",
          license: "CC-BY-SA + GFDL", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: recon)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
        Nabu::Store::Source.create(
          slug: "texts", name: "Texts", adapter_class: "TestAdapter", license_class: "open"
        )
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @recon = Nabu::Store::Source.first!(slug: "wiktionary-recon")
      @texts = Nabu::Store::Source.first!(slug: "texts")
    end

    def teardown
      @fulltext.disconnect
    end

    def make_gold_passages(language:, lemma:, form:, count: 1, urn_stem: nil)
      urn_stem ||= "urn:nabu:test:#{language}"
      document = Nabu::Store::Document.create(
        source_id: @texts.id, urn: urn_stem, title: "T", language: language,
        content_sha256: "x", revision: 1, withdrawn: false
      )
      count.times do |i|
        Nabu::Store::Passage.create(
          document_id: document.id, urn: "#{urn_stem}:#{i + 1}", sequence: i,
          language: language, text: form, text_normalized: form,
          annotations_json: JSON.generate({ "tokens" => [{ "lemma" => lemma, "form" => form }] }),
          content_sha_raw: "x", revision: 1
        )
      end
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    # lects: nil, EXPLICITLY — this helper is the absent-module lane (the old
    # -pro string test), and the default (:auto) would make every assertion
    # below depend on whether THIS BOX has canonical/nabu-lects synced (the
    # P57-4 hermeticity lesson). The lects-aware lane is #etym_with_lects.
    def etym(lemma, **)
      Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil).run(lemma, **)
    end

    # -- the walk: attested → proto ------------------------------------------------

    def test_walks_an_attested_ocs_lemma_to_its_proto_slavic_entry
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба", count: 2)
      rebuild!
      results = etym("богъ", lang: "chu")
      assert_equal 1, results.size
      bog = results.first
      assert_equal "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2", bog.urn
      assert_equal "*bogъ", bog.headword, "display prefixes the reconstruction asterisk"
      assert_equal "god", bog.gloss
      assert_equal "sla-pro", bog.language
      assert_equal "attribution", bog.license_class
      assert_equal "chu", bog.matched_reflex.language
      assert_equal "богъ", bog.matched_reflex.word
    end

    # A gloss laid cut inside the entry's leading note (Query::GlossMend)
    # reads as define shows it: the first sense after the note.
    def test_a_gloss_cut_inside_its_note_is_mended
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба", count: 2)
      rebuild!
      @catalog[:dictionary_entries].where(urn: "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2")
                                   .update(gloss: "(masc. o-stem; cf", body: "(masc. o-stem; cf. Iranian) god\nmore")
      assert_equal "god", etym("богъ", lang: "chu").first.gloss
    end

    def test_cognates_carry_attestation_counts_for_in_catalog_lemmas
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба", count: 2)
      make_gold_passages(language: "orv", lemma: "богъ", form: "богъ", count: 3)
      rebuild!
      bog = etym("богъ", lang: "chu").first
      chu = bog.cognates.find { |c| c.language == "chu" && c.word == "богъ" }
      assert_equal 2, chu.attested_count
      orv = bog.cognates.find { |c| c.language == "orv" && c.word == "богъ" }
      assert_equal 3, orv.attested_count
      ru = bog.cognates.find { |c| c.language == "ru" }
      assert_nil ru.attested_count, "not in the catalog — an honest nil, not a zero claim"
    end

    def test_duplicate_reflex_rows_render_one_view_with_merged_loan_flag
      # One word can descend from a root through several subtrees of the
      # upstream descendants data — each mints its own crosswalk row
      # (honest provenance), but the DISPLAY groups them (owner defect
      # 2026-07-13: prīmus ×3 under *per-). The loan flag merges by the
      # closure's own rule: true > false > nil.
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба", count: 2)
      rebuild!
      chu_row = @catalog[:dictionary_reflexes].where(language: "chu", word: "богъ").first
      refute_nil chu_row, "fixture must hold a chu богъ reflex row"
      dupe = chu_row.dup
      dupe.delete(:id)
      dupe[:seq] = 9_999
      dupe[:borrowed] = true if @catalog[:dictionary_reflexes].columns.include?(:borrowed)
      @catalog[:dictionary_reflexes].insert(dupe)

      bog = etym("богъ", lang: "chu").first
      chu_views = bog.cognates.select { |c| c.language == "chu" && c.word == chu_row[:word] }
      assert_equal 1, chu_views.size, "duplicate crosswalk rows must render as one view"
      assert_equal true, chu_views.first.borrowed, "loan flag merges true > false > nil"
    end

    # P76 U-6: the kaikki doubt flag reaches both render carriers — the
    # matched-via edge and the cognate view (the WOLD " (uncertain)" idiom
    # renders from these).
    def test_uncertain_flag_rides_the_matched_edge_and_the_cognate_view
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба", count: 2)
      rebuild!
      @catalog[:dictionary_reflexes].where(language: "chu", word: "богъ").update(uncertain: true)

      bog = etym("богъ", lang: "chu").first
      assert_equal true, bog.matched_reflex.uncertain, "the entering edge carries the flag"
      chu = bog.cognates.find { |c| c.language == "chu" && c.word == "богъ" }
      assert_equal true, chu.uncertain, "the cognate view carries it too"
    end

    def test_gothic_walks_via_the_roman_fold_the_script_bridge
      make_gold_passages(language: "got", lemma: "guþ", form: "guþ")
      rebuild!
      results = etym("guþ", lang: "got")
      gud = results.find { |r| r.urn == "urn:nabu:dict:wiktionary-gem-pro:gudą:noun" } ||
            flunk("guþ must reach *gudą through the 𐌲𐌿𐌸 roman")
      assert_equal "*gudą", gud.headword
      got = gud.cognates.find { |c| c.language == "got" }
      assert_equal "𐌲𐌿𐌸", got.word
      assert_equal "guþ", got.roman
      assert_equal 1, got.attested_count, "counted via the roman fold"
    end

    # A modern borrowing that names the queried word (JMdict's パーテル
    # under Latin pater, 2026-12-13) is not its ancestry: the loan entry
    # follows every inherited one, whatever its dictionary's slug.
    def test_a_loan_entry_follows_the_inherited_entries
      make_gold_passages(language: "got", lemma: "guþ", form: "guþ")
      rebuild!
      loan_id = make_dictionary_entry(source_slug: "aaa-loans", language: "ja", headword: "グト")
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: loan_id, seq: 0, lang_code: "got", language: "got",
        word: "guþ", word_folded: "guþ", borrowed: true, uncertain: false
      )

      urns = etym("guþ", lang: "got").map(&:urn)
      assert_includes urns, "urn:nabu:dict:wiktionary-gem-pro:gudą:noun"
      assert_equal "urn:nabu:dict:aaa-loans:グト", urns.last, "the loan entry comes after the cognates"
    end

    # A word typed in Tibetan script is folded to its Wylie spelling too
    # (ཆོས → chos). That spelling names the Tibetan word only: a Kiranti
    # chös- in a Sino-Tibetan list is a look-alike, not the word asked
    # (the live StarLing Kiranti shelf, 2026-12-28) — while a Tibetan
    # reflex the list writes in Wylie is still reached.
    def test_a_transliterated_spelling_matches_only_its_own_language
      kiranti = make_dictionary_entry(source_slug: "starling-kiret", language: "sit-kir-pro", headword: "chò")
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: kiranti, seq: 0, lang_code: "tdh", language: "tdh",
        word: "chös-", word_folded: "chos", borrowed: false, uncertain: false
      )
      assert_empty etym("ཆོས"), "a Kiranti look-alike is not the Tibetan word"

      tibetan = make_dictionary_entry(source_slug: "stedt", language: "sit-pro", headword: "dzyas")
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: tibetan, seq: 0, lang_code: "bo", language: "bo",
        word: "chos", word_folded: "chos", borrowed: false, uncertain: false
      )
      assert_equal ["urn:nabu:dict:stedt:dzyas"], etym("ཆོས").map(&:urn)
      assert_equal ["urn:nabu:dict:starling-kiret:chò", "urn:nabu:dict:stedt:dzyas"], etym("chos").map(&:urn).sort,
                   "typed in Latin letters, every spelling chos is asked"
    end

    # Migration 046's direction rule: an ETYMON row (the owning entry's
    # own ancestor/donor — an UP edge) must never read as a descendant.
    # The same row with no relation is an ordinary reflex edge.
    def add_reflex_row(urn:, language:, word:, relation:)
      entry_id = @catalog[:dictionary_entries].where(urn: urn).get(:id) || flunk("#{urn} not loaded")
      @catalog[:dictionary_reflexes].insert(
        dictionary_entry_id: entry_id, seq: 999, lang_code: language, language: language,
        word: word, word_folded: word, borrowed: false, uncertain: false, relation: relation
      )
    end

    def test_an_etymon_row_never_reads_as_a_descendant_edge
      bog = "urn:nabu:dict:wiktionary-sla-pro:bogъ:noun:2"
      add_reflex_row(urn: bog, language: "chu", word: "етумонъ", relation: "inherited")
      assert_empty etym("етумонъ", lang: "chu"), "an UP edge is not a descendant match"
      add_reflex_row(urn: bog, language: "chu", word: "родъ", relation: nil)
      assert_equal [bog], etym("родъ", lang: "chu").map(&:urn), "an unstated relation walks as before"
    end

    def test_an_etymon_row_never_surfaces_its_entry_as_an_ancestor
      # An entry naming *bogъ as its OWN etymon (an UP edge) must not
      # appear among *bogъ's ancestors — the descendants edge still does.
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      gem = "urn:nabu:dict:wiktionary-gem-pro:gudą:noun"
      add_reflex_row(urn: gem, language: "sla-pro", word: "bogъ", relation: "borrowed")
      bog = etym("богъ", lang: "chu").first
      assert_equal ["*bʰeh₂g-"], bog.ancestors.map(&:headword)
    end

    # -- the ascent: the shelf-visited chain (P17-3) -----------------------------------

    def test_ascends_to_the_pie_ancestor_with_its_own_cognates
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      bog = etym("богъ", lang: "chu").first
      pie = bog.ancestors.find { |a| a.headword == "*bʰeh₂g-" } ||
            flunk("PIE *bʰeh₂g- names sla-pro *bogъ in its descendants — the fixture demo chain")
      assert_equal "ine-pro", pie.language
      assert(pie.cognates.any? { |c| c.language == "grc" && c.word == "ἔφᾰγον" },
             "the PIE ancestor brings the cross-family cognates")
      assert_empty pie.ancestors,
                   "no shelf names a PIE headword — the chain ends exactly where one-hop did"
    end

    # THE multi-hop golden (P17-3): прьстъ → *pьrstъ ← *pírštan ← *per- —
    # the Proto-Balto-Slavic intermediate shelf carries the chain the old
    # one-hop cut could not render.
    def test_ascends_the_multi_hop_chain_through_proto_balto_slavic
      make_gold_passages(language: "chu", lemma: "прьстъ", form: "прьстъ")
      rebuild!
      results = etym("прьстъ", lang: "chu")
      pers = results.find { |r| r.headword == "*pьrstъ" } || flunk("*pьrstъ missing")
      pbs = pers.ancestors.find { |a| a.headword == "*pírštan" } ||
            flunk("ine-bsl-pro *pírštan names sla-pro *pь̃rstъ — the accented fold must join")
      assert_equal "ine-bsl-pro", pbs.language
      assert_equal false, pbs.edge_borrowed, "an inherited edge parsed unflagged"
      pie = pbs.ancestors.find { |a| a.headword == "*per-" } ||
            flunk("PIE *per- names ine-bsl-pro *pírštan — the chain's top")
      assert_equal "ine-pro", pie.language
      assert_empty pie.ancestors
    end

    # The loan edge (P17-3): the *hlaibaz ancestor is reached over the
    # borrowed-flagged gem→sla proto edge — edge_borrowed labels it; the
    # direct chu → *xlěbъ edge is honestly false on the matched reflex.
    def test_ancestor_reached_over_a_flagged_edge_carries_edge_borrowed
      make_gold_passages(language: "chu", lemma: "хлѣбъ", form: "хлѣбъ")
      rebuild!
      xleb = etym("хлѣбъ", lang: "chu").find { |r| r.headword == "*xlěbъ" } ||
             flunk("*xlěbъ missing")
      assert_equal false, xleb.matched_reflex.borrowed
      hlaibaz = xleb.ancestors.find { |a| a.headword == "*hlaibaz" } ||
                flunk("gem-pro *hlaibaz names sla-pro *xlěbъ (flagged) — the ascent must find it")
      assert_equal true, hlaibaz.edge_borrowed, "the loan flag rides the connecting edge"
      assert_nil xleb.edge_borrowed, "a top-level result has no connecting edge"
    end

    # P18-3: the class doc claims duplicate naming edges from ONE ancestor
    # collapse with flags merged — verify. Two reflex rows of the same
    # ancestor naming the same (language, word_folded) child (a repeated
    # node across descendant subtrees) must render ONE ancestor whose
    # edge_borrowed merges true > false > nil.
    def test_duplicate_ancestor_naming_edges_collapse_with_merged_edge_borrowed
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      pie_id = @catalog[:dictionary_entries]
               .where(urn: "urn:nabu:dict:wiktionary-ine-pro:bʰeh₂g-:root").get(:id)
      edge = @catalog[:dictionary_reflexes]
             .where(dictionary_entry_id: pie_id, language: "sla-pro", word_folded: "bogъ").first
      refute_nil edge, "the PIE fixture entry must name sla-pro *bogъ as a descendant"
      dupe = edge.dup
      dupe.delete(:id)
      dupe[:seq] = 9_999
      dupe[:borrowed] = true if @catalog[:dictionary_reflexes].columns.include?(:borrowed)
      @catalog[:dictionary_reflexes].insert(dupe)

      ancestors = etym("богъ", lang: "chu").first.ancestors
      pies = ancestors.select { |a| a.headword == "*bʰeh₂g-" }
      assert_equal 1, pies.size, "duplicate naming edges from one ancestor collapse"
      assert_equal true, pies.first.edge_borrowed, "edge flags merge true > false > nil"
    end

    def test_gothic_ascends_to_the_pie_ancestors_of_guda
      make_gold_passages(language: "got", lemma: "guþ", form: "guþ")
      rebuild!
      gud = etym("guþ", lang: "got").find { |r| r.headword == "*gudą" }
      assert_includes gud.ancestors.map(&:headword), "*ǵʰutós"
    end

    # -- direct reconstruction lookup -------------------------------------------------

    def test_an_asterisk_query_looks_the_proto_headword_up_directly
      rebuild!
      results = etym("*bogъ")
      # (dictionary, entry_id) order: the adjective homograph sorts first
      assert_equal(%w[bogъ:adj:3 bogъ:noun:1 bogъ:noun:2],
                   results.map { |r| r.urn.split(":").last(3).join(":") })
      assert_nil results.first.matched_reflex, "no attested starting point — a direct lookup"
      assert(results.all? { |r| r.headword.start_with?("*") })
    end

    # A starred form typed WITH its hyphen answers the root that is spelled
    # so first: *kalb- is Proto-Semitic "dog", before the Proto-West
    # Germanic *kalb "calf" the stripped variant also reaches.
    def test_the_form_as_typed_outranks_its_hyphen_variant
      sem = add_proto_entry(slug: "wiktionary-sem-pro", language: "sem-pro", headword: "kalb-", gloss: "dog")
      add_proto_entry(slug: "wiktionary-gmw-pro", language: "gmw-pro", headword: "kalb", gloss: "calf")
      assert_equal sem, etym("*kalb-").first.urn
      assert_equal "gmw-pro", etym("*kalb").first.language, "the bare form keeps its own exact match first"
    end

    def add_proto_entry(slug:, language:, headword:, gloss:)
      dictionary = @catalog[:dictionaries].where(slug: slug).get(:id) ||
                   @catalog[:dictionaries].insert(source_id: @recon.id, slug: slug, title: slug, language: language)
      urn = "urn:nabu:dict:#{slug}:#{headword}:test"
      @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: urn, entry_id: "#{headword}:test",
                                           key_raw: headword, headword: headword, headword_folded: headword,
                                           gloss: gloss, body: gloss, content_sha256: "x")
      urn
    end

    # -- bare-form fallback: the proto form typed directly (P14-10) --------------------

    def test_bare_proto_form_falls_back_to_headword_lookup_when_the_reflex_path_misses
      rebuild!
      # *gʷʰew- names no attested reflex in the catalog, so the reflex path
      # misses; unstarred input then falls back to the reconstruction shelves'
      # own headwords (the asterisk is optional — zsh globs a bare *).
      results = etym("gʷʰew-")
      assert_equal 1, results.size
      root = results.first
      assert_equal "urn:nabu:dict:wiktionary-ine-pro:gʷʰew-:root", root.urn
      assert_equal "*gʷʰew-", root.headword
      assert_nil root.matched_reflex, "a direct headword hit, not a reflex walk"
    end

    def test_bare_fallback_is_trailing_hyphen_tolerant
      rebuild!
      # Root entries store a trailing hyphen (*gʷʰew-); a bare form typed
      # without it must still reach the entry.
      assert_equal "*gʷʰew-", etym("gʷʰew").first.headword
    end

    def test_bare_fallback_resolves_a_pure_ascii_proto_form_via_the_modifier_letter_fold
      rebuild!
      # P14-10 fold: ʷ→w, ʰ→h — an ASCII typist reaches *gʷʰew- by "gwhew".
      root = etym("gwhew").first
      assert_equal "*gʷʰew-", root.headword
      assert_equal "ine-pro", root.language
    end

    def test_the_reflex_path_is_preferred_over_the_bare_fallback
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      # богъ is an attested reflex, so the walk enters via the reflex and the
      # matched_via is preserved — the fallback fires only when reflexes miss.
      assert_equal "богъ", etym("богъ", lang: "chu").first.matched_reflex.word
    end

    def test_a_starred_query_is_still_hyphen_and_fold_tolerant
      rebuild!
      # define/etym `*` parity: the direct path folds ASCII and tolerates the
      # missing root hyphen just like the bare fallback.
      assert_equal "*gʷʰew-", etym("*gwhew").first.headword
    end

    # -- filters, bounds, graceful states ---------------------------------------------

    def test_lang_filter_scopes_the_reflex_match
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      assert_empty etym("богъ", lang: "got")
      # P27-2: the cross-script fold lets the Cyrillic spelling reach the
      # Latin *bogъ headword directly — but an explicit --lang suppresses the
      # unfiltered bare-form fallback, so the scoped miss stays honest.
      assert_empty etym("bogъ", lang: "got")
      refute_empty etym("богъ", lang: "chu"), "the honored filter still matches its own language"
    end

    def test_without_a_fulltext_db_counts_are_nil_but_the_walk_works
      results = Nabu::Query::Etym.new(catalog: @catalog).run("богъ", lang: "chu")
      refute_empty results
      assert(results.first.cognates.all? { |c| c.attested_count.nil? })
    end

    def test_limit_caps_the_proto_entries
      rebuild!
      assert_equal 1, etym("богъ", limit: 1).size
    end

    def test_a_catalog_without_the_reflex_table_returns_empty
      bare = Sequel.sqlite
      assert_empty Nabu::Query::Etym.new(catalog: bare).run("богъ")
    end

    def test_blank_and_unknown_lemmas_return_empty
      rebuild!
      assert_empty etym("   ")
      assert_empty etym("зззз")
    end

    # -- P24-2: the crosswalk shelf census (define/etym coordination) --------------

    # The miss message's shelf enumeration is DB-DRIVEN (the P11/P18
    # hardcoded-list lesson): distinct dictionary languages actually
    # holding reflex rows. A shelf added to the catalog appears with zero
    # code change; a prose-only dictionary (vasmer: no reflex rows) never
    # claims crosswalk membership.
    def test_crosswalk_shelves_are_db_derived_and_pick_up_a_new_shelf_without_code_change
      query = Nabu::Query::Etym.new(catalog: @catalog)
      shelves = query.crosswalk_shelves
      assert_includes shelves, "sla-pro"
      assert_includes shelves, "ine-pro"
      assert_includes shelves, "ine-bsl-pro"
      assert_equal shelves.sort, shelves, "deterministic order"

      dict_id = @catalog[:dictionaries].insert(source_id: @recon.id, slug: "new-shelf",
                                               title: "New shelf", language: "xx-pro")
      entry_id = @catalog[:dictionary_entries].insert(
        dictionary_id: dict_id, urn: "urn:nabu:dict:new-shelf:1", entry_id: "1",
        key_raw: "x", headword: "x", headword_folded: "x", body: "b",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 0,
                                            lang_code: "yy", language: "yy",
                                            word: "y", word_folded: "y")
      assert_includes query.crosswalk_shelves, "xx-pro",
                      "a new shelf with reflex rows enumerates itself — no code change"
    end

    # A shelf whose only reflex-stating entry is withdrawn states none.
    def test_crosswalk_shelves_leave_out_a_shelf_whose_stating_entries_are_withdrawn
      dict_id = @catalog[:dictionaries].insert(source_id: @recon.id, slug: "gone-shelf",
                                               title: "Gone shelf", language: "zz-pro")
      entry_id = @catalog[:dictionary_entries].insert(
        dictionary_id: dict_id, urn: "urn:nabu:dict:gone-shelf:1", entry_id: "1",
        key_raw: "z", headword: "z", headword_folded: "z", body: "b",
        content_sha256: "z", revision: 1, withdrawn: true
      )
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry_id, seq: 0,
                                            lang_code: "yy", language: "yy",
                                            word: "y", word_folded: "y")
      refute_includes Nabu::Query::Etym.new(catalog: @catalog).crosswalk_shelves, "zz-pro"
    end

    def test_crosswalk_shelves_are_empty_without_the_reflex_table
      assert_empty Nabu::Query::Etym.new(catalog: Sequel.sqlite).crosswalk_shelves
    end

    # -- P16-5 (a): attested wiktionary-cu entries enter the walk ------------------

    # The descendants backfill lets an sl lemma reach its ATTESTED OCS
    # ancestor entry (стопа carries no recon-fixture chain, so the cu entry
    # is the only hit) — rendered WITHOUT the reconstruction asterisk, which
    # only the -pro shelves earn.
    def test_walks_an_sl_lemma_to_its_attested_ocs_entry_without_an_asterisk
      cu = Nabu::Store::Source.create(
        slug: "wiktionary-cu", name: "Wiktionary OCS (kaikki.org)",
        adapter_class: "Nabu::Adapters::WiktionaryCu",
        license: "CC-BY-SA + GFDL", license_class: "attribution"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: cu)
                                   .load_from(Nabu::Adapters::WiktionaryCu.new,
                                              workdir: Nabu::TestSupport.fixtures("wiktionary-cu"))
      make_gold_passages(language: "sl", lemma: "stopa", form: "stopa")
      rebuild!
      results = etym("stopa", lang: "sl")
      assert_equal 1, results.size
      stopa = results.first
      assert_equal "urn:nabu:dict:wiktionary-cu:стопа:noun", stopa.urn
      assert_equal "стопа", stopa.headword, "attested OCS is not a reconstruction — no asterisk"
      assert_equal "chu", stopa.language
      assert_equal "sl", stopa.matched_reflex.language
    end

    # -- P17-4: MW's own cognate notes enter the walk as a SECOND witness ----------

    # The dictionary-native comparanda (mw-survey §4): a Greek lemma cited
    # by MW s.v. aṃsa reaches the MW entry through the same reflex fold the
    # kaikki crosswalk uses — a 19th-century comparativist witness with MW
    # provenance (the owning entry's dictionary is mw), no asterisk (san is
    # attested), zero schema change.
    def test_walks_a_greek_lemma_to_the_mw_entry_that_names_it_as_comparandum
      mw = Nabu::Store::Source.create(
        slug: "mw", name: "Monier-Williams", adapter_class: "Nabu::Adapters::Mw",
        license: "CC BY-NC-SA 3.0", license_class: "nc"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: mw)
                                   .load_from(Nabu::Adapters::Mw.new,
                                              workdir: Nabu::TestSupport.fixtures("mw"))
      results = etym("ὦμος", lang: "grc")
      assert_equal 1, results.size
      amsa = results.first
      assert_equal "urn:nabu:dict:mw:88", amsa.urn
      assert_equal "mw", amsa.dictionary_slug, "MW provenance — distinct from the kaikki shelves"
      assert_equal "aṃsa", amsa.headword, "attested Sanskrit — no reconstruction asterisk"
      assert_equal "nc", amsa.license_class
      assert_equal "ὦμος", amsa.matched_reflex.word
      cognates = amsa.cognates.map { |view| [view.lang_code, view.word] }
      assert_includes cognates, %w[got amsa], "P57-5: lang_code is the resolved catalog tag, not `Goth.`"
      assert_includes cognates, %w[lat humerus]
    end

    # P18-3: MW comparanda duplicated WITHIN one entry (a 19th-century
    # entry can cite the same comparandum in several senses) ride the same
    # ReflexViews grouped render as the kaikki subtree duplicates — one
    # entry (the matched-reflex uniq), one cognate view. (MW and kaikki
    # naming the same (language, word) under DIFFERENT entries stays two
    # honest witnesses — two entries, never merged.)
    def test_duplicated_mw_comparanda_render_one_entry_with_one_cognate_view
      mw = Nabu::Store::Source.create(
        slug: "mw", name: "Monier-Williams", adapter_class: "Nabu::Adapters::Mw",
        license: "CC BY-NC-SA 3.0", license_class: "nc"
      )
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: mw)
                                   .load_from(Nabu::Adapters::Mw.new,
                                              workdir: Nabu::TestSupport.fixtures("mw"))
      amsa_id = @catalog[:dictionary_entries].where(urn: "urn:nabu:dict:mw:88").get(:id)
      omos = @catalog[:dictionary_reflexes]
             .where(dictionary_entry_id: amsa_id, word: "ὦμος").first
      refute_nil omos, "the MW fixture entry must carry the ὦμος comparandum"
      dupe = omos.dup
      dupe.delete(:id)
      dupe[:seq] = 9_999
      @catalog[:dictionary_reflexes].insert(dupe)

      results = etym("ὦμος", lang: "grc")
      assert_equal 1, results.size, "the doubled matched comparandum resolves to ONE entry"
      views = results.first.cognates.select { |view| view.word == "ὦμος" }
      assert_equal 1, views.size, "duplicated comparanda render as one view"
    end

    # -- P57-4: the recon predicate by mode + the etym display mapping ------------
    #
    # When Nabu::Lects is present, the "-pro suffix" string test that decides
    # both the display asterisk and the reconstruction-shelf scope for direct
    # `*headword` lookups is replaced by resolving the dictionary's (language,
    # source) through the registry and asking #reconstructed? — the class doc's
    # "the derom la-vul / rundata gmq-pro" pin, now exercised through Etym
    # itself. Absent Lects, the old string test stays exactly as it was
    # (every test above this section pins that fallback).
    def lects
      @lects ||= Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                                  overrides_path: File.join(Nabu::TestSupport.fixtures("nabu-lects"),
                                                            "lect_overrides.yml"))
    end

    def etym_with_lects(lemma, **)
      Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: lects).run(lemma, **)
    end

    # A dictionary entry filed under one dictionary language + one source —
    # the shape the recon predicate resolves (dictionaries.language,
    # sources.slug), independent of the reflex crosswalk machinery.
    def make_dictionary_entry(source_slug:, language:, headword:)
      source = Nabu::Store::Source.find(slug: source_slug) ||
               Nabu::Store::Source.create(slug: source_slug, name: source_slug, adapter_class: "X",
                                          license_class: "attribution")
      dict_id = @catalog[:dictionaries].insert(source_id: source.id, slug: source_slug,
                                               title: source_slug, language: language)
      folded = Nabu::Normalize.query_forms(headword).first
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict_id, urn: "urn:nabu:dict:#{source_slug}:#{headword}", entry_id: headword,
        key_raw: headword, headword: headword, headword_folded: folded, body: "b",
        content_sha256: "x", revision: 1, withdrawn: false
      )
    end

    # DÉRom's la-vul resolves via the seeded override (config/lect_overrides.yml)
    # to roa:pro — a genuinely RECONSTRUCTED lect (lects.yml: roa stage pro,
    # mode: reconstructed) — so, with Lects present, a bare `*headword` lookup
    # now REACHES it (the old SQL "%-pro" scope never would: la-vul carries no
    # -pro suffix) and it earns the display asterisk.
    def test_derom_la_vul_resolves_to_roa_pro_reconstructed_asterisked_and_closure_eligible
      make_dictionary_entry(source_slug: "derom", language: "la-vul", headword: "lakteu")
      rebuild!
      results = etym_with_lects("*lakteu")
      assert_equal 1, results.size, "derom la-vul -> roa:pro is now in the reconstruction-shelf scope"
      assert_equal "*lakteu", results.first.headword, "roa:pro is mode: reconstructed -> the display asterisk"
    end

    # Rundata's gmq-pro resolves via the seeded override to gmq:run — an
    # ATTESTED stage (real runic epigraphy filed under a proto-looking tag,
    # lects.yml's own pin) — so, with Lects present, it drops OUT of the
    # reconstruction-shelf scope even though the code carries the -pro
    # suffix the old string test would have keyed on.
    def test_rundata_gmq_pro_resolves_to_gmq_run_attested_not_asterisked_or_closure_eligible
      make_dictionary_entry(source_slug: "rundata", language: "gmq-pro", headword: "kaupaz")
      rebuild!
      assert_empty etym_with_lects("*kaupaz"),
                   "rundata gmq-pro -> gmq:run is ATTESTED — no longer a reconstruction-shelf headword lookup"
    end

    # A plain -pro code with NO per-source override (the wiktionary-recon
    # shelves the whole file already exercises) resolves through the
    # UNIVERSAL codemap default to its own :pro stage — still reconstructed,
    # still asterisked: the new path reproduces the old behavior for the
    # common case, it only corrects the two ratified exceptions above.
    def test_plain_pro_codes_stay_reconstructed_through_the_lects_path
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      bog = etym_with_lects("богъ", lang: "chu").first
      assert_equal "*bogъ", bog.headword, "sla-pro (no override) resolves via codemap to sla:pro — reconstructed"
    end

    # Without Lects (the default, and every catalog until the module syncs),
    # behavior is BYTE-IDENTICAL to before this packet — the old string test,
    # unchanged, is what every other test in this file already exercises;
    # this pins the fact explicitly against the SAME two dictionary shapes
    # the lects-aware tests above use, so the fallback is proven on the same
    # fixtures, not just asserted by omission.
    def test_without_lects_the_old_suffix_test_stays_the_fallback
      make_dictionary_entry(source_slug: "derom", language: "la-vul", headword: "lakteu")
      make_dictionary_entry(source_slug: "rundata", language: "gmq-pro", headword: "kaupaz")
      rebuild!
      assert_empty etym("*lakteu"), "la-vul carries no -pro suffix — the old string test never scopes it in"
      assert_equal ["*kaupaz"], etym("*kaupaz").map(&:headword),
                   "gmq-pro carries the -pro suffix — the old string test asterisks it regardless of mode"
    end

    # -- P57-4: etym display through the mapping -----------------------------------
    #
    # Display-only: when Lects is present, a Result/MatchedVia carries the
    # resolved lect id + composed registry name alongside the raw stored
    # code, for renderers to prefer; absent Lects, both ride nil and a
    # renderer falls back to the bare code — unchanged.
    def test_result_carries_the_resolved_lect_id_and_name_when_lects_is_present
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      bog = etym_with_lects("богъ", lang: "chu").first
      assert_equal "sla:pro", bog.lect_id
      assert_equal "Proto-Slavic", bog.lect_name
      assert_equal "chu", bog.matched_reflex.language, "the raw stored code is untouched"
    end

    def test_result_lect_fields_are_nil_without_lects
      make_gold_passages(language: "chu", lemma: "богъ", form: "ба")
      rebuild!
      bog = etym("богъ", lang: "chu").first
      assert_nil bog.lect_id
      assert_nil bog.lect_name
    end

    # A resolved code with no corresponding registry entry (an honest miss —
    # an attested reflex language never minted as a lects.yml anchor) rides
    # nil, exactly like the absent-Lects case — never a raised error, never
    # a half-composed name. (The original exemplar was got — minted by the
    # P59 ISO-parentage wave; fi stood in next and was minted by the
    # Baltic–Finnic–Basque package (fixture re-cut 2026-10-22); se
    # (Northern Sami), the *raidō borrowing ráidu, stood in until the Sami
    # anchors were minted (it resolves to sme). gmq-ogt (Old Gutnish) raiþ,
    # in the same gem-pro fixture entry, is the one code there the registry
    # mirror still lacks and now stands in. If a future wave mints it too,
    # pick the next honest miss from the entry.)
    def test_result_lect_fields_are_nil_when_the_resolved_code_has_no_registry_entry
      make_gold_passages(language: "gmq-ogt", lemma: "raiþ", form: "raiþ")
      rebuild!
      raith = etym_with_lects("raiþ", lang: "gmq-ogt").first
      refute_nil raith, "the gem-pro fixture entry names gmq-ogt raiþ as a reflex of *raidō"
      assert_nil raith.matched_reflex.lect_id, "gmq-ogt is not a minted lects.yml anchor — an honest miss"
      assert_nil raith.matched_reflex.lect_name
    end
  end
end
