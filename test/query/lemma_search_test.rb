# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::LemmaSearch (P7-5). Same rig as SearchTest: fresh in-memory
  # catalog, separate in-memory fulltext connection, index rebuilt with the
  # real Indexer — so the lemma fold-both-sides contract is exercised end to
  # end (annotations_json → Indexer extraction/fold → query_forms lookup).
  # Lemma/form pairs are REAL fixture data (UD Ancient Greek PROIEL, PROIEL
  # Cicero) — see the attestations named per test.
  class LemmaSearchTest < Minitest::Test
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

    def make_document(urn:, source: @open, title: "Herodotus", language: "grc", withdrawn: false)
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: title, language: language,
        content_sha256: "x", revision: 1, withdrawn: withdrawn
      )
    end

    # +lemmas+ is [[lemma, form], …] — stored in the annotation shape both
    # treebank parser families emit (tokens with "lemma"/"form"). +tokens+ (for
    # the P13-6 morph tests) passes FULL token hashes verbatim — the real
    # fixture shapes with UD `feats` or PROIEL `morphology` — and is merged
    # after the lemma pairs.
    def make_passage(document, urn:, text:, sequence:, language: "grc", lemmas: [], tokens: [])
      token_hashes = lemmas.map { |lemma, form| { "lemma" => lemma, "form" => form } } + tokens
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: JSON.generate({ "tokens" => token_hashes }),
        content_sha_raw: "x", revision: 1
      )
    end

    def rebuild!
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def search(lemma, **)
      Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext).run(lemma, **)
    end

    # The real λέγω attestations from the UD grc PROIEL fixture: sentence
    # 64498 attests the suppletive aorist εἶπας, 64531 both λέγειν and εἰπεῖν.
    def seed_lego_corpus
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:64498", text: "σὺ δὲ εἶπας.", sequence: 0,
                        lemmas: [%w[σύ σὺ], %w[δέ δὲ], %w[λέγω εἶπας]])
      make_passage(doc, urn: "urn:d:grc:64531", text: "λέγειν ἢ εἰπεῖν", sequence: 1,
                        lemmas: [%w[λέγω λέγειν], %w[ἤ ἢ], %w[λέγω εἰπεῖν]])
      make_passage(doc, urn: "urn:d:grc:64490", text: "Δελφῶν οἶδα ἐγὼ", sequence: 2,
                        lemmas: [%w[Δελφοί Δελφῶν], %w[οἶδα οἶδα], %w[ἐγώ ἐγὼ]])
      rebuild!
      doc
    end

    # -- exact lookup with inflected attestations -----------------------------

    def test_lemma_finds_every_inflected_attestation
      seed_lego_corpus

      results = search("λέγω")
      assert_equal %w[urn:d:grc:64498 urn:d:grc:64531], results.map(&:urn),
                   "the suppletive aorist and the presents are all attestations of λέγω"
      assert_equal "εἶπας", results[0].surface_forms
      assert_equal "λέγειν, εἰπεῖν", results[1].surface_forms, "one hit per passage, forms aggregated"
      assert_equal "λέγω", results[0].lemma
      assert_equal "σὺ δὲ εἶπας.", results[0].text, "the pristine text rides along for display"
    end

    def test_no_match_returns_empty
      seed_lego_corpus
      assert_empty search("τίθημι")
      assert_empty search(""), "an empty lemma matches nothing"
    end

    # -- the loans facet composes with lemma search (P34-2) --------------------

    # The loans corpus (Coptic Scriptorium) is gold-lemmatized (P17-1 language
    # #15), so unlike the document facets the loans filter DOES compose with
    # --lemma: both read the same stored passage row, no reparse.
    def test_lemma_search_composes_with_the_loans_filter
      doc = make_document(urn: "urn:d:cop", language: "cop", title: "Mark")
      [["urn:d:cop:1", { "grc" => 1 }], ["urn:d:cop:2", nil]].each_with_index do |(urn, loans), seq|
        annotations = { "tokens" => [{ "lemma" => "ⲛⲟⲩⲧⲉ", "form" => "ⲛⲟⲩⲧⲉ" }] }
        annotations["loans"] = loans if loans
        Nabu::Store::Passage.create(
          document_id: doc.id, urn: urn, sequence: seq, language: "cop",
          text: "ⲡⲛⲟⲩⲧⲉ #{seq}", text_normalized: Nabu::Normalize.search_form("ⲡⲛⲟⲩⲧⲉ", language: "cop"),
          annotations_json: Nabu::Store::ContentHash.canonical_json(annotations),
          content_sha_raw: "x", revision: 1
        )
      end
      rebuild!

      assert_equal %w[urn:d:cop:1 urn:d:cop:2], search("ⲛⲟⲩⲧⲉ").map(&:urn)
      assert_equal %w[urn:d:cop:1], search("ⲛⲟⲩⲧⲉ", loans: "grc").map(&:urn),
                   "the loans conjunct narrows the lemma hits to Greek-loan-bearing passages"
    end

    # -- dictionary gloss integration (P11-4) ----------------------------------

    # A lemma hit carries its dictionary shelf gloss when a dictionary of the
    # passage's language holds the folded headword (the real L&S officium /
    # PROIEL Cicero pair); hits without a shelf entry read nil.
    def test_lemma_hits_carry_their_dictionary_gloss
      doc = make_document(urn: "urn:d:lat", language: "lat", title: "De Officiis")
      make_passage(doc, urn: "urn:d:lat:1", text: "vacare officio", sequence: 0, language: "lat",
                        lemmas: [%w[vaco vacare], %w[officium officio]])
      rebuild!
      dictionary = Nabu::Store::Dictionary.create(
        source_id: @open.id, slug: "lewis-short", title: "A Latin Dictionary", language: "lat"
      )
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: dictionary.id, urn: "urn:nabu:dict:lewis-short:n32391",
        entry_id: "n32391", key_raw: "officium", headword: "offĭcĭum",
        headword_folded: "officium", gloss: "a service", body: "a service …",
        content_sha256: "x", revision: 1, withdrawn: false
      )

      assert_equal ["a service"], search("officium").map(&:gloss)
      assert_equal [nil], search("vaco").map(&:gloss), "no shelf entry: nil gloss, honest absence"
    end

    def test_gloss_requires_the_dictionary_language_to_match_the_lemma
      seed_lego_corpus
      dictionary = Nabu::Store::Dictionary.create(
        source_id: @open.id, slug: "lewis-short", title: "A Latin Dictionary", language: "lat"
      )
      # A Latin homograph must not gloss a Greek lemma.
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: dictionary.id, urn: "urn:nabu:dict:lewis-short:x1",
        entry_id: "x1", key_raw: "lego2", headword: "lēgo", headword_folded: "λεγω",
        gloss: "wrong", body: "…", content_sha256: "x", revision: 1, withdrawn: false
      )

      assert_equal [nil, nil], search("λέγω").map(&:gloss)
    end

    # -- fold both sides (P6-4 applied to lemmas) ------------------------------

    # A lemma is a dictionary form: Greek lemmas routinely END in ς (λόγος).
    # Index side stores search_form(λόγος, grc) = λογοσ; every query spelling —
    # accented, bare, internal-sigma — folds onto it via the query_forms union.
    def test_final_sigma_and_accent_query_spellings_all_hit
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:75552", text: "τὸν λόγον", sequence: 0,
                        lemmas: [%w[ὁ τὸν], %w[λόγος λόγον]])
      rebuild!

      %w[λόγος λογος λογοσ ΛΟΓΟΣ].each do |spelling|
        assert_equal %w[urn:d:grc:75552], search(spelling).map(&:urn),
                     "spelling #{spelling.inspect} must find the λόγος attestation"
      end
    end

    # PROIEL Cicero reality: sentence 86001 attests video as "videmur"; the
    # lat fold maps v→u on BOTH sides, so u- and v-spellings both hit.
    def test_latin_lemma_v_u_spellings_both_hit
      doc = make_document(urn: "urn:d:lat", language: "lat")
      make_passage(doc, urn: "urn:d:lat:86001", text: "abundare debemus, videmur", sequence: 0,
                        language: "lat", lemmas: [%w[abundo abundare], %w[video videmur]])
      rebuild!

      assert_equal %w[urn:d:lat:86001], search("video").map(&:urn), "v spelling"
      assert_equal %w[urn:d:lat:86001], search("uideo").map(&:urn), "u spelling"
    end

    # THE union invariant, asserted for lemmas: for every language rule, the
    # index side search_form(lemma, L) is always among the query-side
    # query_forms(lemma) variants — which is exactly why no per-language pick
    # is needed at query time (same argument as P6-4 for text).
    def test_query_forms_union_covers_every_language_fold_of_a_lemma
      { "λόγος" => "grc", "λέγω" => "grc", "video" => "lat", "jah" => "got",
        "крьстити" => "chu", "оуже" => "orv" }.each do |lemma, language|
        indexed = Nabu::Normalize.search_form(lemma, language: language)
        assert_includes Nabu::Normalize.query_forms(lemma), indexed,
                        "query_forms(#{lemma.inspect}) must contain the #{language} index form"
      end
    end

    # -- filters, limit, urn probe --------------------------------------------

    def test_lang_filter_excludes_other_languages
      grc = make_document(urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "ναι", sequence: 0, lemmas: [%w[ναι ναι]])
      got = make_document(urn: "urn:d:got", language: "got")
      make_passage(got, urn: "urn:d:got:1", text: "nai", sequence: 0,
                        language: "got", lemmas: [%w[ναι nai]])
      rebuild!

      assert_equal %w[urn:d:grc:1 urn:d:got:1], search("ναι").map(&:urn),
                   "unfiltered: both, in passage order (the lemma table stores no urn to sort by)"
      assert_equal %w[urn:d:got:1], search("ναι", lang: "got").map(&:urn)
    end

    # The v1 lemma shape is retired: a pre-v2 index refuses with the
    # rebuild hint instead of answering in its old urn order.
    def test_a_v1_lemma_table_refuses_with_the_rebuild_hint
      grc = make_document(urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "ναι", sequence: 0, lemmas: [%w[ναι ναι]])
      rebuild!
      LegacyLemmaTable.widen!(@fulltext, @catalog)

      error = assert_raises(Nabu::Store::Indexer::LegacyLemmaShape) { search("ναι") }
      assert_match(/predates the v2 lemma shape.*full rebuild/, error.message)
    end

    def test_the_one_passage_probe_resolves_its_urn_through_the_catalog
      grc = make_document(urn: "urn:d:grc", language: "grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "ναι", sequence: 0, lemmas: [%w[ναι ναι]])
      make_passage(grc, urn: "urn:d:grc:2", text: "ναι", sequence: 1, lemmas: [%w[ναι ναι]])
      rebuild!

      assert_equal %w[urn:d:grc:2], search("ναι", urn: "urn:d:grc:2").map(&:urn)
      assert_empty search("ναι", urn: "urn:d:grc:absent")
    end

    def test_license_filter_is_exact_class
      open_doc = make_document(urn: "urn:d:open")
      make_passage(open_doc, urn: "urn:d:open:1", text: "x", sequence: 0, lemmas: [%w[λέγω λέγει]])
      nc_doc = make_document(source: @nc, urn: "urn:d:nc")
      make_passage(nc_doc, urn: "urn:d:nc:1", text: "x", sequence: 0, lemmas: [%w[λέγω λέγει]])
      rebuild!

      assert_equal %w[urn:d:nc:1], search("λέγω", license: "nc").map(&:urn)
      assert_equal %w[urn:d:open:1], search("λέγω", license: "open").map(&:urn)
    end

    # The catalog-side re-check: a passage withdrawn AFTER the index was built
    # must not surface, even though its lemma rows are still in the index.
    def test_passage_withdrawn_after_index_build_is_excluded
      seed_lego_corpus
      Nabu::Store::Passage.first(urn: "urn:d:grc:64498").update(withdrawn: true)

      assert_equal %w[urn:d:grc:64531], search("λέγω").map(&:urn)
    end

    def test_limit_caps_the_result_count
      doc = make_document(urn: "urn:d:grc")
      5.times do |i|
        make_passage(doc, urn: "urn:d:grc:#{i}", text: "λέγει", sequence: i, lemmas: [%w[λέγω λέγει]])
      end
      rebuild!

      assert_equal 3, search("λέγω", limit: 3).size
    end

    # The health golden replay probe: urn-targeted, ranking-independent.
    def test_urn_filter_probes_one_passage
      seed_lego_corpus

      assert_equal %w[urn:d:grc:64498], search("λέγω", urn: "urn:d:grc:64498", limit: 1).map(&:urn)
      assert_empty search("οἶδα", urn: "urn:d:grc:64498"),
                   "the urn filter still requires the lemma to match"
    end

    # -- morph facets (P13-6) --------------------------------------------------

    # UD (CoNLL-U) grc: λόγος inflects; --morph case=dat,number=pl keeps only
    # the dative-plural attestation and shows it with the matching form + the
    # decoded morph evidence — a passage attesting λόγος in TWO cases must
    # surface only its dative-plural token, never the nominative one.
    def test_morph_dative_plural_filters_ud_greek
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "τοῖς λόγοις", sequence: 0, tokens: [
                     { "lemma" => "ὁ", "form" => "τοῖς", "feats" => "Case=Dat|Number=Plur", "upos" => "DET" },
                     { "lemma" => "λόγος", "form" => "λόγοις",
                       "feats" => "Case=Dat|Gender=Masc|Number=Plur", "upos" => "NOUN" }
                   ])
      make_passage(doc, urn: "urn:d:grc:2", text: "ὁ λόγος", sequence: 1, tokens: [
                     { "lemma" => "ὁ", "form" => "ὁ", "feats" => "Case=Nom|Number=Sing", "upos" => "DET" },
                     { "lemma" => "λόγος", "form" => "λόγος",
                       "feats" => "Case=Nom|Gender=Masc|Number=Sing", "upos" => "NOUN" }
                   ])
      rebuild!

      results = search("λόγος", morph: "case=dat,number=pl")
      assert_equal %w[urn:d:grc:1], results.map(&:urn), "only the dative-plural passage"
      assert_equal "λόγοις", results[0].surface_forms, "only the matching token's form"
      assert_equal "number=plur|gender=masc|case=dat", results[0].morph, "evidence shown per hit"
    end

    # PROIEL (positional morphology) Old Russian: the same façade over a
    # different tagset — "-p---mda--i" decodes to dative plural. Proves the
    # unified vocabulary spans conllu + proiel (the two families the spec names).
    def test_morph_dative_plural_filters_proiel
      doc = make_document(urn: "urn:d:orv", language: "orv", title: "PVL")
      make_passage(doc, urn: "urn:d:orv:1", text: "богомъ", sequence: 0, language: "orv", tokens: [
                     { "lemma" => "богъ", "form" => "богомъ", "morphology" => "-p---mda--i",
                       "part_of_speech" => "Nb" }
                   ])
      make_passage(doc, urn: "urn:d:orv:2", text: "богъ", sequence: 1, language: "orv", tokens: [
                     { "lemma" => "богъ", "form" => "богъ", "morphology" => "-s---mn---i",
                       "part_of_speech" => "Nb" }
                   ])
      rebuild!

      results = search("богъ", morph: "case=dat,number=pl")
      assert_equal %w[urn:d:orv:1], results.map(&:urn)
      assert_equal "богомъ", results[0].surface_forms
      assert_equal "number=plur|gender=masc|case=dat", results[0].morph
    end

    # A morph filter matching no token in any attesting passage is honest empty,
    # not an error — and ORACC-style pos-only tokens never satisfy an
    # inflectional facet (no case on a cuneiform pos tag).
    def test_morph_no_match_is_empty
      doc = make_document(urn: "urn:d:grc")
      make_passage(doc, urn: "urn:d:grc:1", text: "λόγος", sequence: 0, tokens: [
                     { "lemma" => "λόγος", "form" => "λόγος", "feats" => "Case=Nom|Number=Sing" }
                   ])
      akk = make_document(urn: "urn:d:akk", language: "akk", title: "OB")
      make_passage(akk, urn: "urn:d:akk:1", text: "awilum", sequence: 0, language: "akk", tokens: [
                     { "lemma" => "awīlu", "form" => "LU₂", "pos" => "N", "norm" => "awīl" }
                   ])
      rebuild!

      assert_empty search("λόγος", morph: "case=dat"), "no dative attestation"
      assert_empty search("awīlu", morph: "case=dat"), "ORACC pos-only: no inflectional match"
    end

    # Morph composes with the lang filter and honours the limit over the
    # post-filtered hits (not the pre-filter candidate slice).
    def test_morph_composes_with_lang_and_limit
      doc = make_document(urn: "urn:d:grc")
      3.times do |i|
        make_passage(doc, urn: "urn:d:grc:#{i}", text: "λόγοις", sequence: i, tokens: [
                       { "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }
                     ])
      end
      got = make_document(urn: "urn:d:got", language: "got")
      make_passage(got, urn: "urn:d:got:1", text: "waurdam", sequence: 0, language: "got", tokens: [
                     { "lemma" => "λόγος", "form" => "waurdam", "feats" => "Case=Dat|Number=Plur" }
                   ])
      rebuild!

      assert_equal 2, search("λόγος", morph: "case=dat,number=pl", limit: 2).size, "limit caps post-filter hits"
      assert_equal %w[urn:d:grc:0 urn:d:grc:1 urn:d:grc:2],
                   search("λόγος", morph: "case=dat", lang: "grc").map(&:urn), "lang filter composes"
    end

    # -- morphology without a lemma ------------------------------------------

    # Every dative plural of ONE language, whatever the lemma: the walk reads
    # that language's annotated passages in passage order and keeps those
    # holding a token with the morphology — the matching tokens' forms and
    # evidence only. Another language's dative plural is never read.
    def seed_bare_morph
      got = make_document(urn: "urn:d:got", language: "got", title: "Gothic Bible")
      make_passage(got, urn: "urn:d:got:1", text: "du þaim siponjam", sequence: 0, language: "got", tokens: [
                     { "lemma" => "du", "form" => "du", "morphology" => "---------n", "part_of_speech" => "R-" },
                     { "lemma" => "sa", "form" => "þaim", "morphology" => "-p---mda--i", "part_of_speech" => "S-" },
                     { "lemma" => "siponeis", "form" => "siponjam", "morphology" => "-p---mda--i",
                       "part_of_speech" => "Nb" }
                   ])
      make_passage(got, urn: "urn:d:got:2", text: "jah qaþ", sequence: 1, language: "got", tokens: [
                     { "lemma" => "jah", "form" => "jah", "morphology" => "---------n", "part_of_speech" => "C-" },
                     { "lemma" => "qiþan", "form" => "qaþ", "morphology" => "3sria----i", "part_of_speech" => "V-" }
                   ])
      make_passage(got, urn: "urn:d:got:3", text: "mannam", sequence: 2, language: "got", tokens: [
                     { "lemma" => "manna", "form" => "mannam", "morphology" => "-p---mda--i", "part_of_speech" => "Nb" }
                   ])
      grc = make_document(urn: "urn:d:grc")
      make_passage(grc, urn: "urn:d:grc:1", text: "λόγοις", sequence: 0, tokens: [
                     { "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }
                   ])
      rebuild!
    end

    def morph_walk(morph, **)
      Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext).morph_scan(morph, **)
    end

    def test_bare_morphology_walks_one_language_for_every_lemma
      seed_bare_morph
      results = morph_walk("case=dat,number=pl", lang: "got")

      assert_equal %w[urn:d:got:1 urn:d:got:3], results.map(&:urn)
      assert_equal "þaim, siponjam", results[0].surface_forms, "the matching tokens only, never du"
      assert_match(/case=dat/, results[0].morph)
    end

    def test_bare_morphology_needs_a_language_or_a_source
      seed_bare_morph
      error = assert_raises(Nabu::Error) { morph_walk("case=dat") }
      assert_match(/language or a source/, error.message)
    end

    def test_bare_morphology_honours_the_limit_and_counts_every_match
      seed_bare_morph
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[urn:d:got:1], query.morph_scan("case=dat", lang: "got", limit: 1).map(&:urn)
      assert_equal 2, query.morph_scan_count("case=dat", lang: "got")
      assert_equal 1, query.morph_scan_count("case=dat", source: "open", lang: "grc")
    end

    # A walk the ceiling cuts says so: the page is not the whole answer.
    def test_bare_morphology_announces_a_ceiling_cut
      seed_bare_morph
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      results = query.morph_scan("case=dat", lang: "got", limit: 5, ceiling: 1)

      assert_equal %w[urn:d:got:1], results.map(&:urn)
      assert_match(/read the first 1 annotated passage/, query.incomplete_hint)
    end

    # The token pass is proportional to the PAGE, not to the lemma's
    # attestation count: candidates are decoded a slice at a time in hit
    # order and the pass stops once the page is full (`search --lemma λέγω
    # --morph tense=aor,mood=opt --limit 4` decoded all 175k attesting
    # passages' annotations live, 2026-12-21). --count still reads them all.
    def seed_dative_run(count)
      doc = make_document(urn: "urn:d:grc")
      count.times do |i|
        make_passage(doc, urn: "urn:d:grc:#{i}", text: "λόγοις", sequence: i, tokens: [
                       { "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }
                     ])
      end
      rebuild!
    end

    # How many passages' stored annotations the block read from the catalog
    # (the passage ids of every annotations-carrying passages probe).
    def annotations_read
      ids = 0
      logger = Object.new
      logger.define_singleton_method(:info) do |message|
        next unless message.include?("`passages`.`annotations_json`")

        ids += message[/`passages`\.`id` IN \(([^)]*)\)/, 1].to_s.split(",").size
      end
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |*| nil } }
      @catalog.loggers << logger
      yield
      ids
    ensure
      @catalog.loggers.delete(logger)
    end

    def test_morph_pass_stops_once_the_page_is_full
      seed_dative_run(6)
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, token_slice: 2)

      hits = nil
      read = annotations_read { hits = query.run("λόγος", morph: "case=dat", limit: 1) }
      assert_equal %w[urn:d:grc:0], hits.map(&:urn), "the first hit in hit order"
      assert_equal 2, read, "one slice of two candidates fills a one-hit page — the other four stay unread"

      read = annotations_read { hits = query.run("λόγος", morph: "case=dat", limit: 3) }
      assert_equal %w[urn:d:grc:0 urn:d:grc:1 urn:d:grc:2], hits.map(&:urn), "slices keep the hit order"
      assert_equal 4, read, "three hits need two slices of two"

      total = nil
      read = annotations_read { total = query.count("λόγος", morph: "case=dat") }
      assert_equal 6, total, "the count still reads every candidate"
      assert_equal 6, read
    end

    # A slice with no surviving token does not end the pass: the walk goes on
    # until the page fills or the candidates run out.
    def test_morph_pass_walks_past_slices_without_a_match
      doc = make_document(urn: "urn:d:grc")
      4.times do |i|
        make_passage(doc, urn: "urn:d:grc:#{i}", text: "λόγος", sequence: i, tokens: [
                       { "lemma" => "λόγος", "form" => "λόγος", "feats" => "Case=Nom|Number=Sing" }
                     ])
      end
      make_passage(doc, urn: "urn:d:grc:4", text: "λόγοις", sequence: 4, tokens: [
                     { "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }
                   ])
      rebuild!
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, token_slice: 2)

      assert_equal %w[urn:d:grc:4], query.run("λόγος", morph: "case=dat", limit: 4).map(&:urn)
    end

    # The tier order survives the slicing: a verified hit in a later-loaded
    # passage still leads an automatic one loaded first.
    def test_morph_slices_keep_gold_before_silver
      silver_source = Nabu::Store::Source.create(
        slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
      )
      silver_doc = make_document(urn: "urn:d:silver", source: silver_source)
      make_passage(silver_doc, urn: "urn:d:silver:1", text: "λόγοις", sequence: 0,
                               tokens: [{ "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }])
      gold_doc = make_document(urn: "urn:d:gold")
      make_passage(gold_doc, urn: "urn:d:gold:1", text: "τοῖς λόγοις", sequence: 0,
                             tokens: [{ "lemma" => "λόγος", "form" => "λόγοις", "feats" => "Case=Dat|Number=Plur" }])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, lemma_tiers: { "auto" => "silver" })
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, token_slice: 1)

      assert_equal %w[urn:d:gold:1], query.run("λόγος", morph: "case=dat", limit: 1).map(&:urn)
      assert_equal %w[gold silver], query.run("λόγος", morph: "case=dat", limit: 2).map(&:tier)
    end

    def test_malformed_morph_raises
      seed_lego_corpus
      assert_raises(Nabu::Query::MorphFacets::Error) { search("λέγω", morph: "case") }
    end

    # -- the lemma tier (P26-0) ------------------------------------------------
    # Silver (automatic) lemmatization joins the index labeled per row; lemma
    # search INCLUDES silver hits, each carrying its tier, and --gold-only
    # restores the gold-treebank-only scope.

    def seed_tiered_corpus
      gold_doc = make_document(urn: "urn:d:gold")
      make_passage(gold_doc, urn: "urn:d:gold:1", text: "σὺ δὲ εἶπας.", sequence: 0,
                             lemmas: [%w[λέγω εἶπας]])
      silver_source = Nabu::Store::Source.create(
        slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
      )
      silver_doc = make_document(urn: "urn:d:silver", source: silver_source)
      make_passage(silver_doc, urn: "urn:d:silver:1", text: "λέγειν ἢ εἰπεῖν", sequence: 0,
                               lemmas: [%w[λέγω λέγειν]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "auto" => "silver" })
    end

    def test_silver_hits_are_included_with_per_hit_tier
      seed_tiered_corpus

      results = search("λέγω")
      assert_equal %w[urn:d:gold:1 urn:d:silver:1], results.map(&:urn)
      assert_equal %w[gold silver], results.map(&:tier),
                   "every hit says which tier attests it — silver is never mistakable for gold"
    end

    # Verified annotation leads, automatic follows, cross-language
    # equivalence closes — whatever order the sources loaded in (`search
    # --lemma dico --lang lat` opened with three CEIPoM equivalence hits
    # from Italic inscriptions, 2026-12-13). The CEIPoM token is real
    # (Lex Osca Tabulae Bantinae, deicum → dico).
    def test_hits_lead_with_gold_then_silver_then_equivalence
      ceipom = Nabu::Store::Source.create(slug: "ceipom", name: "CEIPoM", adapter_class: "TestAdapter",
                                          license_class: "open")
      osc = make_document(urn: "urn:d:osc", source: ceipom, language: "osc")
      make_passage(osc, urn: "urn:d:osc:1", text: "deicum", sequence: 0, language: "osc",
                        tokens: [{ "form" => "deicum", "latin_equivalent" => "dico" }])
      auto = Nabu::Store::Source.create(slug: "auto", name: "Auto", adapter_class: "TestAdapter",
                                        license_class: "open")
      silver = make_document(urn: "urn:d:silver", source: auto, language: "lat")
      make_passage(silver, urn: "urn:d:silver:1", text: "dicit", sequence: 0, language: "lat",
                           lemmas: [%w[dico dicit]])
      gold = make_document(urn: "urn:d:gold", language: "lat")
      make_passage(gold, urn: "urn:d:gold:1", text: "dixit", sequence: 0, language: "lat",
                         lemmas: [%w[dico dixit]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "auto" => "silver", "ceipom" => "equivalence" })

      results = search("dico")
      assert_equal %w[gold silver equivalence], results.map(&:tier)
      assert_equal %w[urn:d:gold:1 urn:d:silver:1 urn:d:osc:1], results.map(&:urn)
    end

    def test_gold_only_excludes_silver_hits
      seed_tiered_corpus

      results = search("λέγω", gold_only: true)
      assert_equal %w[urn:d:gold:1], results.map(&:urn)
      assert_equal %w[gold], results.map(&:tier)
    end

    def test_morph_hits_carry_the_tier_and_respect_gold_only
      gold_doc = make_document(urn: "urn:d:gold")
      make_passage(gold_doc, urn: "urn:d:gold:1", text: "τοῖς λόγοις", sequence: 0,
                             lemmas: [],
                             tokens: [{ "lemma" => "λόγος", "form" => "λόγοις",
                                        "feats" => "Case=Dat|Number=Plur" }])
      silver_source = Nabu::Store::Source.create(
        slug: "auto", name: "Auto", adapter_class: "TestAdapter", license_class: "open"
      )
      silver_doc = make_document(urn: "urn:d:silver", source: silver_source)
      make_passage(silver_doc, urn: "urn:d:silver:1", text: "λόγοις", sequence: 0,
                               lemmas: [],
                               tokens: [{ "lemma" => "λόγος", "form" => "λόγοις",
                                          "feats" => "Case=Dat|Number=Plur" }])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "auto" => "silver" })

      results = search("λόγος", morph: "case=dat,number=pl")
      assert_equal %w[gold silver], results.map(&:tier), "morph hits are tier-labeled too"
      gold = search("λόγος", morph: "case=dat,number=pl", gold_only: true)
      assert_equal %w[urn:d:gold:1], gold.map(&:urn)
    end

    # GLAUx-shaped tokens (lemma + AGDT `postag`, NO feats/morphology) from a
    # `lemma_tier: silver` source: the default lemma search reaches them
    # through the AGDT decoder; --gold-only (the existing tier flag) drops
    # them; a facet the postag contradicts excludes the passage.
    def test_morph_reaches_silver_agdt_postag_tokens
      glaux = Nabu::Store::Source.create(
        slug: "glaux", name: "GLAUx", adapter_class: "TestAdapter", license_class: "attribution"
      )
      doc = make_document(urn: "urn:nabu:glaux:0004-002", source: glaux)
      make_passage(doc, urn: "urn:nabu:glaux:0004-002:1", text: "ἔφυ Δημόκριτος ·", sequence: 0,
                        lemmas: [],
                        tokens: [{ "id" => "122737018", "form" => "ἔφυ", "lemma" => "φύω",
                                   "postag" => "v3saia---" },
                                 { "id" => "122737031", "form" => "Δημόκριτος",
                                   "lemma" => "Δημόκριτος", "postag" => "n-s---mn-" },
                                 { "id" => "100477571", "form" => "·", "lemma" => "·",
                                   "postag" => "u--------" }])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "glaux" => "silver" })

      hits = search("φύω", morph: "tense=aor,mood=ind,person=3")
      assert_equal %w[urn:nabu:glaux:0004-002:1], hits.map(&:urn)
      assert_equal "silver", hits.first.tier
      assert_equal "person=3|number=sing|tense=aor|mood=ind|voice=act", hits.first.morph
      assert_equal %w[urn:nabu:glaux:0004-002:1],
                   search("Δημόκριτος", morph: "case=nom,number=sg,gender=masc").map(&:urn)

      assert_empty search("φύω", morph: "tense=pres"), "a contradicting facet excludes the passage"
      assert_empty search("Δημόκριτος", morph: "case=gen")
      assert_empty search("φύω", morph: "tense=aor", gold_only: true), "silver stays behind --gold-only"
    end

    # A pre-tier fulltext index (built before the column existed) still
    # serves: every row reads gold — the current, correct semantics of an
    # index that predates silver sources (the ReflexViews pre-migration
    # tolerance precedent).
    def test_pre_tier_lemma_index_reads_all_gold
      seed_lego_corpus
      @fulltext.alter_table(Nabu::Store::Indexer::LEMMA_TABLE) { drop_column :tier }

      results = search("λέγω", gold_only: true)
      assert_equal %w[urn:d:grc:64498 urn:d:grc:64531], results.map(&:urn),
                   "gold_only on a pre-tier index is a no-op, never a crash"
      assert_equal %w[gold gold], results.map(&:tier)
    end

    # -- the postings index (lemma_folded, tier, passage_id, language) ---------

    # Three tiers, two languages, several sources, interleaved load order —
    # what the per-(tier, variant) reads must merge back into hit order.
    def seed_postings_corpus
      auto = Nabu::Store::Source.create(slug: "auto", name: "Auto", adapter_class: "TestAdapter",
                                        license_class: "open")
      ceipom = Nabu::Store::Source.create(slug: "ceipom", name: "CEIPoM", adapter_class: "TestAdapter",
                                          license_class: "open")
      4.times do |i|
        silver = make_document(urn: "urn:d:s#{i}", source: auto, language: "lat")
        make_passage(silver, urn: "urn:d:s#{i}:1", text: "dicit", sequence: 0, language: "lat",
                             lemmas: [%w[dico dicit]])
        gold = make_document(urn: "urn:d:g#{i}", source: i.even? ? @open : @nc, language: "lat")
        make_passage(gold, urn: "urn:d:g#{i}:1", text: "dixit", sequence: 0, language: "lat",
                           lemmas: [%w[dico dixit]])
        osc = make_document(urn: "urn:d:o#{i}", source: ceipom, language: "osc")
        make_passage(osc, urn: "urn:d:o#{i}:1", text: "deicum", sequence: 0, language: "osc",
                          tokens: [{ "form" => "deicum", "latin_equivalent" => "dico" }])
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: { "auto" => "silver", "ceipom" => "equivalence" })
    end

    def postings_answers
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, token_slice: 2)
      urns = ->(**opts) { query.run("dico", **opts).map { |r| [r.urn, r.tier, r.surface_forms] } }
      {
        all: urns.call(limit: 20), page: urns.call(limit: 3), one: urns.call(limit: 1),
        gold: urns.call(gold_only: true), lat: urns.call(lang: "lat", limit: 5),
        osc: urns.call(lang: "osc", limit: 2), nc: urns.call(license: "nc", limit: 1),
        source: urns.call(source: "nc", limit: 1), urn: urns.call(urn: "urn:d:s2:1"),
        count: query.count("dico"), count_lat: query.count("dico", lang: "lat"),
        count_gold: query.count("dico", gold_only: true)
      }
    end

    def to_legacy_index!
      @fulltext.drop_index(:passage_lemmas, Nabu::Store::Indexer::LEMMA_POSTINGS_COLUMNS,
                           name: Nabu::Store::Indexer::LEMMA_POSTINGS_INDEX)
      @fulltext.add_index(:passage_lemmas, :lemma_folded)
    end

    def test_a_rebuild_builds_the_postings_index_in_place_of_the_lemma_index
      seed_postings_corpus
      indexes = @fulltext.indexes(:passage_lemmas)
      assert_equal %i[lemma_folded tier passage_id language layer_source_id],
                   indexes.fetch(Nabu::Store::Indexer::LEMMA_POSTINGS_INDEX)[:columns]
      refute indexes.key?(Nabu::Store::Indexer::LEGACY_LEMMA_INDEX)
    end

    # Before the rebuild the live file carries only the old index: every
    # answer must be the same on both shapes.
    def test_the_postings_index_and_the_old_index_answer_identically
      seed_postings_corpus
      postings = postings_answers
      to_legacy_index!
      refute Nabu::Store::Indexer.lemma_postings_index?(@fulltext)

      assert_equal postings, postings_answers
      assert_equal(%w[gold gold gold gold silver silver silver silver equivalence equivalence equivalence
                      equivalence], postings[:all].map { |row| row[1] })
      assert_equal 12, postings[:count]
    end

    # A tier outside the three known ones sorts after them (TIER_RANK) on
    # both shapes.
    def test_an_unknown_tier_sorts_last_on_both_index_shapes
      seed_postings_corpus
      first_gold = @fulltext[:passage_lemmas].where(tier: "gold").order(:passage_id).first
      @fulltext[:passage_lemmas].insert(first_gold.merge(tier: "zzz", passage_id: first_gold[:passage_id]))
      @fulltext[:passage_lemmas].where(tier: "gold", passage_id: first_gold[:passage_id]).delete
      postings = search("dico", limit: 20).map(&:tier)
      to_legacy_index!

      assert_equal "zzz", postings.last
      assert_equal postings, search("dico", limit: 20).map(&:tier)
    end

    # The date order's tier map finds a tier outside the three known ones
    # wherever it sorts among them — below, between, above — and keeps a
    # passage under its best tier.
    def test_the_date_orders_tier_map_finds_unknown_tiers_at_every_rank
      seed_postings_corpus
      rows = @fulltext[:passage_lemmas].where(tier: "silver").order(:passage_id).all
      %w[aaa fff hhh zzz].zip(rows).each do |tier, row|
        @fulltext[:passage_lemmas].insert(row.merge(tier: tier))
        @fulltext[:passage_lemmas].where(tier: "silver", passage_id: row[:passage_id]).delete
      end
      gold = @fulltext[:passage_lemmas].where(tier: "gold").order(:passage_id).first
      @fulltext[:passage_lemmas].insert(gold.merge(tier: "zzz"))
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      tiers = query.send(:posting_tiers, %w[dico], gold_only: false, languages: nil)

      assert_equal(%w[aaa fff hhh zzz], rows.map { |row| tiers.fetch(row[:passage_id]) })
      assert_equal "gold", tiers.fetch(gold[:passage_id]), "a passage keeps its best tier"
      assert_equal 12, tiers.size
    end

    # The read the packet exists for: every lemma-range statement runs on
    # the postings index without a sort, and the candidate read (passage
    # id + tier) never touches the table.
    def test_lemma_reads_ride_the_postings_index_without_a_sort
      seed_postings_corpus
      statements = []
      logger = Object.new
      logger.define_singleton_method(:info) { |msg| statements << msg }
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_| nil } }
      @fulltext.loggers << logger
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      query.run("dico", lang: "lat", limit: 2)
      query.count("dico")
      @fulltext.loggers.delete(logger)

      reads = statements.filter_map { |line| line[/SELECT .* FROM `passage_lemmas` WHERE .*lemma_folded.*/] }
      assert(reads.any? { |sql| sql.start_with?("SELECT DISTINCT `passage_id`, `tier`") }, "the count's read is seen")
      reads.each do |sql|
        plan = @fulltext["EXPLAIN QUERY PLAN #{sql}"].map { |row| row[:detail] }.join(" | ")
        assert_match(/passage_lemmas_postings_index/, plan, sql)
        # The unknown-tier residue (read only when the known tiers leave
        # the page short, or for a total) sorts the rows it finds — none
        # on a library that writes only the three tiers.
        refute_match(/TEMP B-TREE/, plan, sql) unless sql.include?("`tier` NOT IN")
        if sql.start_with?("SELECT DISTINCT `passage_id`, `tier`")
          assert_match(/COVERING INDEX passage_lemmas_postings_index/, plan, "the candidate read is index-only")
        end
      end
    end

    # -- cross-script lemma lookup (P27-2) -----------------------------------

    # OWNER REPRO (2026-07-18a), the --lemma half: nabu's reflex render
    # prints the Devanagari form beside a "nabu search --lemma" hint — the
    # pasted form must find the passages the DCS-style IAST lemma indexes
    # (the render/query round-trip contract).
    def test_devanagari_lemma_paste_finds_the_iast_indexed_attestations
      doc = make_document(urn: "urn:d:dcs", title: "DCS", language: "san")
      make_passage(doc, urn: "urn:d:dcs:1", text: "dharman iti", sequence: 0, language: "san",
                        lemmas: [%w[dharman dharman]])
      rebuild!

      assert_equal %w[urn:d:dcs:1], search("धर्मन्").map(&:urn),
                   "the reflex-render Devanagari form folds to the indexed lemma skeleton"
      assert_equal %w[urn:d:dcs:1], search("dharman").map(&:urn)
    end

    def test_cyrillic_and_diplomatic_lemma_spellings_meet
      doc = make_document(urn: "urn:d:zogr", title: "Zographensis", language: "chu")
      make_passage(doc, urn: "urn:d:zogr:1", text: "и въста мариꙗ", sequence: 0, language: "chu",
                        lemmas: [%w[въстати въста]])
      rebuild!

      assert_equal %w[urn:d:zogr:1], search("въстати").map(&:urn)
      assert_equal %w[urn:d:zogr:1], search("vъstati").map(&:urn),
                   "the damaskini-style Latin-diplomatic spelling reaches the Cyrillic gold lemma"
    end
    # -- the exhausted-inner-window honesty hint (P35-6, dev-loop §6b) --------
    # Ten open-licensed rows fill the urn-ordered inner window (limit 1 ×
    # factor 10); the one nc attestation sorts after them, so the license
    # filter empties the page while a match exists beyond the window.

    def seed_window_exhausting_lemmas(open_rows: 10)
      doc = make_document(urn: "urn:d:a")
      open_rows.times do |i|
        make_passage(doc, urn: "urn:d:a:#{i}", text: "λέγειν", sequence: i,
                          lemmas: [%w[λέγω λέγειν]])
      end
      nc_doc = make_document(urn: "urn:d:z", source: @nc)
      make_passage(nc_doc, urn: "urn:d:z:1", text: "εἶπας", sequence: 0,
                           lemmas: [%w[λέγω εἶπας]])
      rebuild!
    end

    def test_exhausted_inner_window_under_filters_reports_the_incomplete_page
      seed_window_exhausting_lemmas

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      results = query.run("λέγω", license: "nc", limit: 1)
      assert_equal %w[urn:d:z:1], results.map(&:urn),
                   "the inner window holds only filter-rejected rows (the P34 gate repro); the walk " \
                   "of the lemma's attestations reaches the match beyond it"
      assert_nil query.incomplete_hint, "every attestation was walked — the page is complete"
    end

    # The live failure: `search --lemma dico --source perseus-latin-treebank`
    # printed "no matches" — the common lemma's first window of attestations
    # (passage order) lay in other sources. A source filter now walks the
    # lemma's attestations until the page fills or the list ends.
    def test_source_filter_walks_past_the_window_of_a_common_lemma
      seed_window_exhausting_lemmas(open_rows: 25)

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:d:z:1], query.run("λέγω", source: "nc", limit: 2).map(&:urn)
      assert_nil query.incomplete_hint
      assert_equal "εἶπας", query.run("λέγω", source: "nc", limit: 2).first.surface_forms,
                   "the walked hit carries its index row (surface forms) like any other"
      assert_empty query.run("λέγω", source: "nc", license: "open", limit: 2)
      assert_nil query.incomplete_hint, "no nc row is open-licensed — after a whole walk, an honest empty"
    end

    def test_a_bounded_lemma_walk_says_so_and_names_the_flag_that_walks_everything
      seed_window_exhausting_lemmas(open_rows: 25)

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_empty query.run("λέγω", source: "nc", limit: 1, walk_ceiling: 12)
      assert_match(/first 12 attestations/, query.incomplete_hint)
      assert_match(/--scan/, query.incomplete_hint)

      assert_equal %w[urn:d:z:1], query.run("λέγω", source: "nc", limit: 1, walk_ceiling: nil).map(&:urn),
                   "no ceiling (--scan): every attestation is walked"
      assert_nil query.incomplete_hint
    end

    # -- the scan walks a per-book edition in its canonical book order ------

    # The Peshitta is minted one document per book, addressed by sigla, and
    # its documents load in siglum order (am before gn), so passage order
    # reads Amos 1:2 before Genesis 1:3. Both verses are the held text.
    def seed_peshitta_books
      source = Nabu::Store::Source.create(slug: "peshitta", name: "Peshitta", adapter_class: "TestAdapter",
                                          license_class: "open")
      amos = make_document(urn: "urn:nabu:peshitta:am", source: source, title: "Amos", language: "syc")
      genesis = make_document(urn: "urn:nabu:peshitta:gn", source: source, title: "Genesis", language: "syc")
      kings = make_document(urn: "urn:nabu:peshitta:rg1", source: source, title: "Kings_1", language: "syc")
      make_passage(amos, urn: "urn:nabu:peshitta:am:1.2", text: "ܘܐܡܪ ܡܪܝܐ ܡܢ ܨܗܝܘܢ ܢܢܗܡ", sequence: 0,
                         language: "syc", lemmas: [%w[ܐܡܪ ܘܐܡܪ]])
      make_passage(genesis, urn: "urn:nabu:peshitta:gn:1.3", text: "ܘܐܡܪ ܐܠܗܐ ܢܗܘܐ ܢܘܗܪܐ", sequence: 0,
                            language: "syc", lemmas: [%w[ܐܡܪ ܘܐܡܪ]])
      make_passage(genesis, urn: "urn:nabu:peshitta:gn:1.6", text: "ܘܐܡܪ ܐܠܗܐ ܢܗܘܐ ܪܩܝܥܐ", sequence: 1,
                            language: "syc", lemmas: [%w[ܐܡܪ ܘܐܡܪ]])
      make_passage(kings, urn: "urn:nabu:peshitta:rg1:1.1", text: "ܘܐܡܪܘ ܠܗ ܥܒܕܘܗܝ", sequence: 0,
                          language: "syc", lemmas: [%w[ܐܡܪ ܘܐܡܪܘ]])
      rebuild!
    end

    def peshitta_book_order
      Nabu::Query::BookOrder.new({ "urn:nabu:peshitta:gn" => 0, "urn:nabu:peshitta:am" => 1 })
    end

    def test_the_scan_walks_a_per_book_edition_in_its_canonical_book_order
      seed_peshitta_books
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, book_order: peshitta_book_order)

      assert_equal %w[urn:nabu:peshitta:gn:1.3 urn:nabu:peshitta:gn:1.6 urn:nabu:peshitta:am:1.2
                      urn:nabu:peshitta:rg1:1.1],
                   query.run("ܐܡܪ", source: "peshitta", limit: 10, walk_ceiling: nil).map(&:urn),
                   "Genesis before Amos; a book the hub does not name follows the ranked books"
      assert_equal %w[urn:nabu:peshitta:gn:1.3],
                   query.run("ܐܡܪ", source: "peshitta", limit: 1, walk_ceiling: nil).map(&:urn),
                   "the first attestation in the scan is the first of Genesis"
    end

    def test_without_a_book_order_the_scan_keeps_passage_order
      seed_peshitta_books
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)

      assert_equal "urn:nabu:peshitta:am:1.2",
                   query.run("ܐܡܪ", source: "peshitta", limit: 1, walk_ceiling: nil).first.urn
    end

    def test_the_book_order_rides_only_the_scan
      seed_peshitta_books
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext, book_order: peshitta_book_order)

      assert_equal "urn:nabu:peshitta:am:1.2", query.run("ܐܡܪ", source: "peshitta", limit: 1).first.urn,
                   "a plain page keeps hit order (the scan is the walk that promises an order)"
    end

    # -- the Tibetan citation form (LemmaKeys.query_variants) ----------------

    # The Classical Tibetan Corpus's own sentence (mila:011a): སོང་བ་ is
    # lemmatized འགྲོ་, the closing tsheg included.
    def seed_tibetan_going
      source = Nabu::Store::Source.create(slug: "classical-tibetan", name: "CTC", adapter_class: "TestAdapter",
                                          license_class: "attribution")
      doc = make_document(urn: "urn:d:xct", source: source, title: "mila", language: "xct")
      make_passage(doc, urn: "urn:d:xct:011a:T1", text: "ཕག་ཏུ་སོག་གིན་ཡོད་པ་ཡང་མང་རབ་ཏུ་སོང་བ་ལ་", sequence: 0,
                        language: "xct", lemmas: [%w[འགྲོ་ སོང་བ་]])
      rebuild!
    end

    # PROIEL's numbered homograph (Cicero, De officiis 1.2: voles, lemma
    # volo#1 — the real fixture token): the bare lemma reaches the token,
    # and so does the number as typed.
    def test_a_numbered_lemma_is_found_by_its_bare_form
      source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                          license_class: "attribution")
      doc = make_document(urn: "urn:nabu:proiel:cic-off", source: source, title: "De officiis", language: "lat")
      make_passage(doc, urn: "urn:nabu:proiel:cic-off:1.2", text: "voles", sequence: 0, language: "lat",
                        tokens: [{ "form" => "voles", "lemma" => "volo#1" }])
      rebuild!

      %w[volo volo#1].each do |typed|
        assert_equal %w[urn:nabu:proiel:cic-off:1.2], search(typed).map(&:urn), typed
      end
    end

    # ReA's joined lemma (Notker's Psalter 40.139.15, the Latin est read
    # as edere or esse — the real catalogue token): each reading reaches
    # the token, and so does the join as typed.
    def test_each_reading_of_a_reas_joined_lemma_finds_the_token
      source = Nabu::Store::Source.create(slug: "rea", name: "ReA", adapter_class: "TestAdapter", license_class: "nc")
      doc = make_document(urn: "urn:nabu:rea:Z-Notker-Psalmen", source: source, title: "Notker", language: "goh")
      make_passage(doc, urn: "urn:nabu:rea:Z-Notker-Psalmen:N_Ps_040.139.15", text: "est cor eorum", sequence: 0,
                        language: "goh", tokens: [{ "form" => "est", "lemma" => "edere¦esse", "pos" => "VVFIN¦VAFIN",
                                                    "lang" => "lat" }])
      rebuild!

      %w[esse edere edere¦esse].each do |typed|
        assert_equal %w[urn:nabu:rea:Z-Notker-Psalmen:N_Ps_040.139.15], search(typed).map(&:urn), typed
      end
    end

    def test_a_tibetan_lemma_is_found_typed_with_or_without_its_tsheg
      seed_tibetan_going

      %w[འགྲོ འགྲོ་].each do |typed|
        assert_equal %w[urn:d:xct:011a:T1], search(typed).map(&:urn), "#{typed} finds the past stem's line"
        assert_equal 1, Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext).count(typed)
      end
    end

    # The live index was built before the key fold: its Tibetan keys keep
    # the tsheg. A query typed without it must reach them until the next
    # rebuild re-keys them.
    def test_a_bare_tibetan_lemma_reaches_an_index_keyed_with_the_tsheg
      seed_tibetan_going
      @fulltext[Nabu::Store::Indexer::LEMMA_TABLE]
        .update(lemma_folded: Nabu::Normalize.search_form("འགྲོ་", language: "xct"))

      assert_equal %w[urn:d:xct:011a:T1], search("འགྲོ").map(&:urn)
      assert_equal %w[urn:d:xct:011a:T1], search("འགྲོ", source: "classical-tibetan", walk_ceiling: nil).map(&:urn)
    end

    # The lemma card's key scope (Query::LemmaKeyScope), on the search: ཆོས
    # folds, through the EWTS transcode the Tibetan index uses, to the
    # "chos" a Latin "Chos" folds to (the live digiliblt row). Typed in
    # Tibetan script it is a Tibetan lemma, the tsheg-closed key included;
    # typed in Latin letters it makes no script claim.
    def seed_chos
      source = Nabu::Store::Source.create(slug: "derge-kangyur", name: "Derge", adapter_class: "TestAdapter",
                                          license_class: "open")
      tibetan = make_document(urn: "urn:d:toh1", source: source, title: "Toh 1", language: "xct")
      make_passage(tibetan, urn: "urn:d:toh1:7a.1", text: "ཆོས་དང་ལྡན་པ་", sequence: 0, language: "xct",
                            lemmas: [%w[ཆོས ཆོས་]])
      make_passage(tibetan, urn: "urn:d:toh1:7a.2", text: "ཆོས་ཀྱི་རྒྱལ་པོ་", sequence: 1, language: "xct",
                            lemmas: [%w[ཆོས་ ཆོས་]])
      latin = make_document(urn: "urn:d:dlt", title: "Glossae", language: "lat")
      make_passage(latin, urn: "urn:d:dlt:380", text: "Choum, naturam uniuersam, a chao.", sequence: 0,
                          language: "lat", lemmas: [%w[Chos Choum]])
      rebuild!
      # The live index keys the dated layer's ཆོས་ with its tsheg ("chos ").
      closed = Nabu::Store::Passage.first(urn: "urn:d:toh1:7a.2").id
      key = Nabu::Normalize.search_form("ཆོས་", language: "xct")
      @fulltext[Nabu::Store::Indexer::LEMMA_TABLE].where(passage_id: closed).update(lemma_folded: key)
    end

    def test_a_tibetan_script_lemma_keeps_to_tibetan
      seed_chos
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)

      assert_equal %w[urn:d:toh1:7a.1 urn:d:toh1:7a.2], search("ཆོས").map(&:urn).sort
      assert_equal 2, query.count("ཆོས")
      assert_equal 2, query.bounded_count("ཆོས", ceiling: 10)
      assert_empty search("ཆོས", lang: "lat"), "an explicit --lang still decides, as on the card"
      assert_equal %w[urn:d:dlt:380 urn:d:toh1:7a.1], search("chos").map(&:urn).sort,
                   "typed in Latin letters, the key is no script claim"
    end

    def test_count_totals_the_attestations_under_the_filters
      seed_window_exhausting_lemmas(open_rows: 25)

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal 26, query.count("λέγω")
      assert_equal 1, query.count("λέγω", source: "nc")
      assert_equal 25, query.count("λέγω", license: "open")
      assert_equal 0, query.count("τίθημι")
    end

    # The priced count: #count's total where the catalog would judge at
    # most +ceiling+ candidates, nil past it — except the unfiltered total,
    # read off the index alone, which no ceiling binds.
    def test_bounded_count_is_count_within_its_ceiling
      seed_window_exhausting_lemmas(open_rows: 25)

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal 26, query.bounded_count("λέγω", ceiling: 1), "the index count judges no candidate"
      assert_equal 26, query.bounded_count("λέγω", ceiling: 1, lang: "grc")
      assert_equal 1, query.bounded_count("λέγω", ceiling: 26, source: "nc")
      assert_equal 25, query.bounded_count("λέγω", ceiling: 26, license: "open")
      assert_nil query.bounded_count("λέγω", ceiling: 25, license: "open"), "26 candidates past a ceiling of 25"
      assert_equal 0, query.bounded_count("τίθημι", ceiling: 1)
    end

    # P40-r2 (live gate-runbook catch): cross-language homographs must not
    # starve the window when --lang is given. The lemma index carries the
    # language, so the lang filter applies INDEX-side — unlike license,
    # which stays a catalog-side visibility check behind the honesty hint.
    # (The live case: Sanskrit latā's hundreds of rows sort before every
    # Icelandic láta row; a windowed catalog-side lang filter returned an
    # empty page at any realistic --limit.)
    def test_lang_filter_applies_index_side_so_homographs_cannot_starve_the_window
      doc = make_document(urn: "urn:d:a")
      12.times do |i|
        make_passage(doc, urn: "urn:d:a:#{i}", text: "lata", sequence: i,
                          lemmas: [%w[latā latā]])
      end
      ice = make_document(urn: "urn:d:z", language: "is")
      make_passage(ice, urn: "urn:d:z:1", text: "lét hann", sequence: 0,
                        language: "is", lemmas: [%w[láta lét]])
      rebuild!

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      results = query.run("láta", lang: "is", limit: 1)
      assert_equal %w[urn:d:z:1], results.map(&:urn),
                   "the is row beyond the 10-row window must be reached when lang narrows the index"
      assert_nil query.incomplete_hint
    end

    # The registry alias fold reaches the lemma index too: Danish lemma
    # rows stored under da answer --lang dan.
    def test_lang_filter_reaches_every_stored_code_of_the_registry_language
      doc = make_document(urn: "urn:d:da", language: "da")
      make_passage(doc, urn: "urn:d:da:1", text: "kongen", sequence: 0, language: "da",
                        lemmas: [%w[konge kongen]])
      rebuild!

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:d:da:1], query.run("konge", lang: "dan", limit: 5).map(&:urn)
    end

    def test_unexhausted_window_or_full_page_carries_no_hint
      seed_window_exhausting_lemmas(open_rows: 3)

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:d:z:1], query.run("λέγω", license: "nc", limit: 1).map(&:urn)
      assert_nil query.incomplete_hint, "the window reached the nc row — the page is honest"

      refute_empty query.run("λέγω", limit: 1)
      assert_nil query.incomplete_hint, "no catalog-side filter was active"
    end

    # -- lemma layers: every row carries its own licence ----------------------
    # A non-commercial layer's lemma (Store::LemmaLayers — the lemmatized
    # Pāli canon on the open SuttaCentral text) laid on an open passage: the
    # open view never shows it; the full view does, labeled nc.

    def seed_layered_pali
      doc = make_document(urn: "urn:sc:dhp", title: "Dhammapada", language: "pli")
      layered = make_passage(doc, urn: "urn:sc:dhp21:1", text: "Appamādo amatapadaṁ,", sequence: 0,
                                  language: "pli")
      make_passage(doc, urn: "urn:sc:dhp21:2", text: "appamādo", sequence: 1, language: "pli",
                        lemmas: [%w[appamāda appamādo]])
      rebuild!
      LemmaLayerRows.plant(@fulltext, layered, lemma: "appamāda", form: "Appamādo", layer: @nc, tier: "gold")
    end

    def test_an_nc_layer_row_on_an_open_passage_is_shown_only_by_the_full_view
      seed_layered_pali
      full = search("appamāda")
      assert_equal %w[urn:sc:dhp21:1 urn:sc:dhp21:2], full.map(&:urn).sort
      assert_equal "nc", full.find { |hit| hit.urn == "urn:sc:dhp21:1" }.license_class,
                   "the row's licence is the layer's, not the passage's"
      assert_equal "open", full.find { |hit| hit.urn == "urn:sc:dhp21:1" }.passage_license_class,
                   "the passage's own class rides beside the stricter row's"
      assert_equal "open", full.find { |hit| hit.urn == "urn:sc:dhp21:2" }.license_class
      assert_nil full.find { |hit| hit.urn == "urn:sc:dhp21:2" }.passage_license_class, "named only where it differs"
      assert_equal %w[urn:sc:dhp21:2], search("appamāda", license: "open").map(&:urn),
                   "the open view keeps the passage's own open row and never the nc layer's"
      assert_equal %w[urn:sc:dhp21:2], search("appamāda", license: "open", gold_only: true).map(&:urn)
    end

    def test_counts_under_a_licence_screen_the_layer_rows
      seed_layered_pali
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal 2, query.count("appamāda")
      assert_equal 1, query.count("appamāda", license: "open")
      assert_equal 1, query.bounded_count("appamāda", ceiling: 100, license: "open")
    end

    # `--license K` keeps the hits whose licence IS K, a layer row's
    # licence being the stricter of its layer's and its passage's: the nc
    # layer's lemma on the open passage is an nc hit, and the passage's own
    # open row is not.
    def test_the_licence_view_of_a_layer_class_reaches_its_rows_on_less_restricted_passages
      seed_layered_pali
      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)

      hits = query.run("appamāda", license: "nc")
      assert_equal %w[urn:sc:dhp21:1], hits.map(&:urn)
      assert_equal %w[nc], hits.map(&:license_class)
      assert_equal %w[urn:sc:dhp21:1], query.run("appamāda", license: "nc", source: "open", walk_ceiling: nil)
                                            .map(&:urn), "the walk reaches it too"
      assert_equal %w[urn:sc:dhp21:1], query.run("appamāda", license: "nc", sort: :date).map(&:urn),
                   "and the date order"
      assert_equal 1, query.count("appamāda", license: "nc")
      assert_equal 1, query.bounded_count("appamāda", ceiling: 100, license: "nc")
      assert_empty query.run("appamāda", license: "attribution"), "no row of this lemma is attribution"
    end

    # A passage of the layer's own class is admitted by its own class, and
    # a passage stricter than the layer never becomes less strict.
    def test_the_licence_view_never_lifts_a_passage_above_its_own_class
      seed_layered_pali
      restricted = Nabu::Store::Source.create(slug: "rs", name: "RS", adapter_class: "TestAdapter",
                                              license_class: "restricted")
      doc = make_document(urn: "urn:rs:1", source: restricted, language: "pli")
      held = make_passage(doc, urn: "urn:rs:1:1", text: "appamādo", sequence: 0, language: "pli")
      LemmaLayerRows.plant(@fulltext, held, lemma: "appamāda", form: "appamādo", layer: @nc, tier: "gold")

      query = Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext)
      assert_equal %w[urn:sc:dhp21:1], query.run("appamāda", license: "nc").map(&:urn)
      assert_equal %w[urn:rs:1:1], query.run("appamāda", license: "restricted").map(&:urn)
    end
  end
end
