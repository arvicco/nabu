# frozen_string_literal: true

require "test_helper"

module Query
  # Copies of one passage (Query::PassageCopies) and the precedence rule
  # (Query::Precedence) on the two surfaces that read them. The rows are
  # trimmed from the live catalogue (2026-12-20): Matthew 4:4 as SBLGNT,
  # the STEPBible TAGNT, the CNTR transcription of Sinaiticus, GLAUx and
  # the CLLG Thesaurus edition hold it; Deuteronomy 8:3 as First1KGreek
  # and GLAUx; Origen quoting the verse; Iliad 1.1 and three later texts
  # that quote its opening words.
  class PassageCopiesTest < Minitest::Test
    include StoreTestDB

    MATT = "urn:nabu:sblgnt:matt:4.4"
    TAGNT = "urn:nabu:stepbible-tagnt:matt:4.4"
    SINAITICUS = "urn:nabu:cntr:01:matt.4.4"
    GLAUX_MATT = "urn:nabu:glaux:0031-001:515744"
    CLLG_MATT = "urn:cts:greekLit:tlg0031.tlg001.cllg-grc1:4.4"
    DEUT = "urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1:8.3"
    GLAUX_DEUT = "urn:nabu:glaux:0527-005:285255"
    ORIGEN = "urn:cts:greekLit:tlg2042.tlg017.cllg-grc1:96"
    VERSE = "ὁ δὲ ἀποκριθεὶς εἶπεν· Γέγραπται· Οὐκ ἐπʼ ἄρτῳ μόνῳ ζήσεται ὁ ἄνθρωπος, " \
            "ἀλλʼ ἐπὶ παντὶ ῥήματι ἐκπορευομένῳ διὰ στόματος θεοῦ."

    ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1"
    EPIGRAM = "urn:cts:greekLit:tlg7052.tlg003.cllg-grc1:145.1"
    LEXICON = "urn:nabu:glaux:1168-001:1027791"
    GALEN = "urn:nabu:glaux:0057-032:552986"
    ILIAD_CLLG = "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1:1.1"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @sources = {}
      @documents = {}
      seed_matthew
      seed_deuteronomy
      seed_iliad
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
    end

    def teardown
      @fulltext.disconnect
    end

    # -- rig -----------------------------------------------------------------

    def document(slug, urn, title:, metadata: {})
      source = @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                             license_class: "open")
      @documents[urn] ||= Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: "grc",
                                                       content_sha256: "x", revision: 1,
                                                       metadata_json: JSON.generate(metadata))
    end

    def passage(slug, document_urn, urn, text, title: "t", annotations: {})
      doc = document(slug, document_urn, title: title)
      @catalog[:passages].insert(document_id: doc.id, urn: urn, sequence: @catalog[:passages].count,
                                 language: "grc", text: text,
                                 text_normalized: Nabu::Normalize.search_form(text, language: "grc"),
                                 content_sha_raw: "x", revision: 1, withdrawn: false,
                                 annotations_json: JSON.generate(annotations))
    end

    def dated(document_urn, from, to, date_class: "composition")
      @catalog[:document_axes].insert(document_id: @documents.fetch(document_urn).id, not_before: from,
                                      not_after: to, axis_source: "test", date_class: date_class)
    end

    def aligned(urn, document_urn, ref, work: "nt")
      Nabu::Store::AlignmentIndexer.create_table(@fulltext) unless @fulltext.table_exists?(:alignment_refs)
      id = @catalog[:passages].where(urn: urn).get(:id)
      @fulltext[:alignment_refs].insert(work: work, ref: ref, document_urn: document_urn, passage_id: id,
                                        passage_urn: urn, seq: 0)
    end

    def same_sentence(urn, group_key)
      row = @catalog[:passages].join(:documents, id: :document_id).where(Sequel[:passages][:urn] => urn)
                               .select(Sequel[:passages][:id], Sequel[:documents][:source_id]).first
      @catalog[:same_sentence_links].insert(passage_id: row[:id], source_id: row[:source_id], language: "grc",
                                            group_key: group_key, words: 20, gold_lemmas: 20, linked: true,
                                            counted: true)
    end

    def seed_matthew
      passage("sblgnt", "urn:nabu:sblgnt:matt", MATT, VERSE, title: "ΚΑΤΑ ΜΑΘΘΑΙΟΝ")
      passage("stepbible-tagnt", "urn:nabu:stepbible-tagnt:matt", TAGNT, VERSE)
      passage("cntr", "urn:nabu:cntr:01", SINAITICUS, "αποκριθεισ ειπεν γεγραπται ουκ επ αρτω μονω ζησεται ο")
      first_token = { "tokens" => [{ "form" => "ὁ", "line" => "4.4" }] }
      passage("glaux", "urn:nabu:glaux:0031-001", GLAUX_MATT, VERSE, title: "Matthew", annotations: first_token)
      passage("cllg-freed", "urn:cts:greekLit:tlg0031.tlg001.cllg-grc1", CLLG_MATT, VERSE, title: "Matthew")
      aligned(MATT, "urn:nabu:sblgnt:matt", "MATT 4.4")
      aligned(TAGNT, "urn:nabu:stepbible-tagnt:matt", "MATT 4.4")
      aligned(SINAITICUS, "urn:nabu:cntr:01", "MATT 4.4")
      same_sentence(TAGNT, "699fa63264ac2068a6246cca7a5438fa")
      same_sentence(GLAUX_MATT, "699fa63264ac2068a6246cca7a5438fa")
      dated("urn:nabu:glaux:0031-001", 1, 100)
      dated("urn:cts:greekLit:tlg0031.tlg001.cllg-grc1", 1, 100)
      passage("cllg-freed", "urn:cts:greekLit:tlg2042.tlg017.cllg-grc1", ORIGEN,
              "ὁ δὲ ἀποκριθεὶς εἶπε· γέγραπται· οὐκ ἐπ’ ἄρτῳ μόνῳ ζήσεται")
      dated("urn:cts:greekLit:tlg2042.tlg017.cllg-grc1", 101, 300)
    end

    def seed_deuteronomy
      line = "οὐκ ἐπ’ ἄρτῳ μόνῳ ζήσεται ὁ ἄνθρωπος, ἀλλ’ ἐπὶ παντὶ ῥήματι τῷ ἐκπορευομένῳ διὰ στόματος θεοῦ"
      passage("first1k-greek", "urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1", DEUT, line, title: "Deuteronomium")
      passage("glaux", "urn:nabu:glaux:0527-005", GLAUX_DEUT, line,
              annotations: { "tokens" => [{ "form" => "καὶ", "line" => "8.3" }] })
      dated("urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1", 1901, 1901, date_class: "edition")
      dated("urn:nabu:glaux:0527-005", -300, -201)
    end

    def seed_iliad
      passage("perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", ILIAD,
              "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος", title: "Iliad")
      dated("urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", 1908, 1920, date_class: "edition")
      dated("urn:cts:greekLit:tlg0012.tlg001.perseus-grc2", -800, -701)
      passage("cllg-freed", "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1", ILIAD_CLLG,
              "Μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος", title: "Ilias")
      dated("urn:cts:greekLit:tlg0012.tlg001.cllg-grc1", 1902, 1902, date_class: "edition")
      passage("cllg-freed", "urn:cts:greekLit:tlg7052.tlg003.cllg-grc1", EPIGRAM,
              "Μῆνιν ἄειδε μαθὼν καὶ Μῆνιν ἄειδε διδάξας,")
      dated("urn:cts:greekLit:tlg7052.tlg003.cllg-grc1", 1890, 1890, date_class: "edition")
      passage("glaux", "urn:nabu:glaux:1168-001", LEXICON, "\" μῆνιν ἄειδε θεά\".")
      dated("urn:nabu:glaux:1168-001", 1, 200)
      passage("glaux", "urn:nabu:glaux:0057-032", GALEN,
              "οὔσης γάρ τινος συνθέτου τοιᾶσδε, Μῆνιν ἄειδε, θεὰ, Πηληϊάδεω Ἀχιλῆος")
      dated("urn:nabu:glaux:0057-032", 101, 200)
    end

    def copies = Nabu::Query::PassageCopies.new(catalog: @catalog, fulltext: @fulltext)

    def hit(urn, score = 0.5)
      Nabu::Query::Parallels::Hit.new(urn: urn, language: "grc", document_title: nil, license_class: "open",
                                      score: score, shared_gram_count: 9, loci: 1, evidence: [])
    end

    def result(urn)
      Nabu::Query::Search::Result.new(urn: urn, language: "grc", text: "", snippet: "",
                                      document_title: nil, license_class: "open")
    end

    # -- copies ----------------------------------------------------------------

    def test_the_three_identities_join_every_copy_of_the_verse
      roots = copies.components([MATT, TAGNT, SINAITICUS, GLAUX_MATT, CLLG_MATT, ORIGEN, DEUT])

      assert_equal [roots[MATT]], roots.values_at(TAGNT, SINAITICUS, GLAUX_MATT, CLLG_MATT).uniq,
                   "the hub joins SBLGNT, the TAGNT and Sinaiticus; the same-sentence link the TAGNT and " \
                   "GLAUx; the registry GLAUx and the CLLG edition"
      refute_equal roots[MATT], roots[ORIGEN], "a quotation is never a copy"
      refute_equal roots[MATT], roots[DEUT]
    end

    def test_the_registry_alone_joins_sblgnt_and_the_cts_edition_at_one_verse
      @fulltext[:alignment_refs].delete
      @catalog[:same_sentence_links].delete
      roots = copies.components([MATT, CLLG_MATT, ORIGEN])

      assert_equal roots[MATT], roots[CLLG_MATT], "SBLGNT's book code files it under tlg0031.tlg001, verse 4.4"
      refute_equal roots[MATT], roots[ORIGEN]
    end

    def test_an_identical_sentence_of_another_text_is_not_a_copy
      passage("glaux", "urn:nabu:glaux:0012-002", "urn:nabu:glaux:0012-002:1", VERSE)
      same_sentence("urn:nabu:glaux:0012-002:1", "699fa63264ac2068a6246cca7a5438fa")
      roots = copies.components([TAGNT, "urn:nabu:glaux:0012-002:1"])

      refute_equal roots[TAGNT], roots["urn:nabu:glaux:0012-002:1"],
                   "one key group, two texts (no shared identity token)"
    end

    def test_search_hits_group_one_per_passage_held
      groups = copies.group([result(CLLG_MATT), result(ORIGEN), result(GLAUX_MATT), result(TAGNT), result(DEUT),
                             result(GLAUX_DEUT)])

      assert_equal([CLLG_MATT, ORIGEN, DEUT], groups.map { |group| group.hit.urn })
      assert_equal [GLAUX_MATT, TAGNT], groups.first.others.map(&:urn)
      assert_equal %w[Matthew 4.4], [groups.first.title, groups.first.citation]
      assert_empty groups[1].others
    end

    def test_a_manuscript_in_no_registry_work_is_labelled_by_its_aligned_reference
      group = copies.group([result(SINAITICUS), result(MATT)]).first

      assert_nil group.title
      assert_equal "MATT 4.4", group.citation
    end

    # -- parallels -------------------------------------------------------------

    def test_parallels_fold_the_anchors_copies_and_lead_with_the_earlier_source
      hits = [hit(CLLG_MATT, 0.51), hit(GLAUX_MATT, 0.51), hit(TAGNT, 0.51), hit(SINAITICUS, 0.28),
              hit(ORIGEN, 0.27), hit(DEUT, 0.21), hit(GLAUX_DEUT, 0.21)]
      parallels = Nabu::Query::Parallels::Result.new(anchor_urn: MATT, anchor_title: "ΚΑΤΑ ΜΑΘΘΑΙΟΝ", gram_count: 17,
                                                     hits: hits, lemma_echoes: [])
      folded = copies.fold_parallels(parallels)

      assert_equal [CLLG_MATT, GLAUX_MATT, TAGNT, SINAITICUS], folded.anchor_copies.map(&:urn)
      assert_equal [DEUT, ORIGEN], folded.groups.map { |group| group.hit.urn },
                   "Deuteronomy (composed −300) precedes Matthew and leads; Origen quotes Matthew"
      assert_equal [GLAUX_DEUT], folded.groups.first.others.map(&:urn)
      assert_equal [DEUT], folded.earlier
    end

    def test_an_undated_anchor_reorders_nothing
      @catalog[:document_axes].delete
      parallels = Nabu::Query::Parallels::Result.new(anchor_urn: MATT, anchor_title: nil, gram_count: 17,
                                                     hits: [hit(ORIGEN, 0.27), hit(DEUT, 0.21)], lemma_echoes: [])
      folded = copies.fold_parallels(parallels)

      assert_equal([ORIGEN, DEUT], folded.groups.map { |group| group.hit.urn })
      assert_empty folded.earlier
    end

    # -- search ----------------------------------------------------------------

    def order(urns, query)
      Nabu::Query::Precedence.search_order(urns.map { |urn| result(urn) }, query: query, lang: nil,
                                                                           catalog: @catalog, copies: copies)
                             .map(&:urn)
    end

    def test_the_work_itself_leads_the_passages_that_quote_it
      assert_equal [ILIAD, EPIGRAM, LEXICON, GALEN], order([EPIGRAM, LEXICON, GALEN, ILIAD], "μῆνιν ἄειδε")
    end

    # The live fault: the quoted phrase ranked the Anthology's quotation and
    # a lexicon's above the Iliad's own line; the quotation marks only
    # bind the words together, so the same rule orders the page.
    def test_a_quoted_phrase_leads_with_the_work_itself
      ranked = [EPIGRAM, LEXICON, ILIAD_CLLG, GALEN, ILIAD]

      assert_equal [ILIAD_CLLG, ILIAD, EPIGRAM, LEXICON, GALEN], order(ranked, '"μῆνιν ἄειδε"'),
                   "the undated second edition dates with its work and leads beside it"
      assert_equal order(ranked, "μῆνιν ἄειδε"), order(ranked, '"μῆνιν ἄειδε"'),
                   "quoted and unquoted share one ordering rule"
    end

    # "Catilina, patientia nostra": punctuation inside the quotes is not
    # FTS syntax (the index drops it), so the phrase still orders the page.
    def test_punctuation_inside_the_quotes_is_part_of_the_phrase
      assert_equal [ILIAD, GALEN], order([GALEN, ILIAD], '"ἄειδε θεὰ, Πηληϊάδεω"'),
                   "Galen's 'ἄειδε, θεὰ, Πηληϊάδεω' holds the words as one phrase too, later"
    end

    # The same words typed without the quotes keep their comma (a reader
    # pasting a line from an edition): a comma, a full stop or a question
    # mark between plain words is no search syntax, so the page is ordered
    # as for the quoted phrase.
    def test_sentence_punctuation_between_unquoted_words_still_orders_the_page
      assert_equal [ILIAD, GALEN], order([GALEN, ILIAD], "ἄειδε θεὰ, Πηληϊάδεω"),
                   "Catilina, patientia nostra: the comma does not turn the rule off"
      assert_equal [ILIAD, GALEN], order([GALEN, ILIAD], "ἄειδε θεὰ; Πηληϊάδεω")
    end

    # The Greek fold stores final sigma as σ; the generic query form keeps
    # ς. Any fold of the query that the index reads counts as the phrase
    # ("Ἐν ἀρχῇ ἦν ὁ λόγος" found no holder and reordered nothing).
    def test_the_languages_own_fold_of_the_query_finds_the_holders
      assert_equal [GLAUX_DEUT, CLLG_MATT], order([CLLG_MATT, GLAUX_DEUT], '"ὁ ἄνθρωπος"'),
                   "Deuteronomy (−300) holds ὁ ἄνθρωπος before Matthew"
    end

    # Genesis 1:1 in the Leningrad codex carries no date; the Septuagint's
    # Genesis 1:1, aligned at the same verse, does. A text cannot be
    # translated before it exists, so the verse dates by its dated copy
    # though that copy is not on the page.
    def test_an_undated_verse_dates_by_its_aligned_copy_off_the_page
      passage("oshb", "urn:nabu:oshb:gen", "urn:nabu:oshb:gen:1.1", "בְּרֵאשִׁית בָּרָא אֱלֹהִים אֵת הַשָּׁמַיִם")
      passage("first1k-greek", "urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1",
              "urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1:1.1", "ἐν ἀρχῇ ἐποίησεν ὁ θεὸς τὸν οὐρανὸν")
      dated("urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1", -300, -101)
      passage("ben-yehuda", "urn:nabu:ben-yehuda:m1", "urn:nabu:ben-yehuda:m1:2",
              "וְאֶקְרָא / בְּרֵאשִׁית בָּרָא אֱלֹהִים.")
      dated("urn:nabu:ben-yehuda:m1", 900, 1700)
      aligned("urn:nabu:oshb:gen:1.1", "urn:nabu:oshb:gen", "GEN 1.1", work: "ot")
      aligned("urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1:1.1", "urn:cts:greekLit:tlg0527.tlg001.1st1K-grc1",
              "GEN 1.1", work: "ot")

      assert_equal %w[urn:nabu:oshb:gen:1.1 urn:nabu:ben-yehuda:m1:2],
                   order(%w[urn:nabu:ben-yehuda:m1:2 urn:nabu:oshb:gen:1.1], '"בראשית ברא אלהים"')
    end

    # Copies of one verse share its date; the one that leads is the work's
    # own line, whatever the engine's rank: an edition of the work before
    # a holder the registry does not file as one (a manuscript
    # transcription), and among editions the one the hub places at its
    # verse before a treebank's sentence.
    def test_the_edition_at_its_verse_leads_its_copies
      assert_equal [MATT, GLAUX_MATT, CLLG_MATT], order([GLAUX_MATT, CLLG_MATT, MATT], '"ἀποκριθεὶς εἶπεν"'),
                   "SBLGNT is the work's edition and stands at MATT 4.4; the rest keep their rank"
      assert_equal [CLLG_MATT, SINAITICUS], order([SINAITICUS, CLLG_MATT], '"ἀποκριθεὶς εἶπεν"'),
                   "the edition before Sinaiticus's transcription of the verse"
    end

    def test_fts_syntax_beyond_phrase_quotes_keeps_the_rank_order
      ranked = [EPIGRAM, LEXICON, ILIAD]

      assert_equal ranked, order(ranked, "μῆνιν* ἄειδε"), "a prefix star is the reader's own request"
      assert_equal ranked, order(ranked, '"μῆνιν ἄειδε'), "an unbalanced quote is not a phrase"
      assert_equal ranked, order(ranked, '"μῆνιν"'), "one quoted word is not a quotation"
    end

    def test_a_single_word_keeps_the_rank_order
      assert_equal [EPIGRAM, LEXICON, ILIAD], order([EPIGRAM, LEXICON, ILIAD], "μῆνιν")
    end

    def test_words_that_stand_apart_are_not_shared_text
      assert_equal [EPIGRAM, LEXICON, ILIAD], order([EPIGRAM, LEXICON, ILIAD], "μῆνιν θεὰ"),
                   "μῆνιν … θεὰ is co-occurrence in Iliad 1.1, not the phrase"
    end

    def test_an_edition_year_never_dates_the_text
      assert_equal({}, Nabu::Query::Precedence.points(@catalog, [@documents.fetch(EPIGRAM.sub(/:145\.1\z/, "")).id]))
      assert_equal(-800, Nabu::Query::Precedence.points(@catalog, [@documents.fetch(ILIAD.sub(/:1\.1\z/, "")).id])
                                               .values.first)
    end

    def test_an_undated_edition_takes_its_works_composition_date
      id = @documents.fetch("urn:cts:greekLit:tlg0527.tlg005.1st1K-grc1").id

      assert_equal({ id => -300 }, Nabu::Query::Precedence.points(@catalog, [id]),
                   "First1KGreek's Deuteronomy carries only its print year; GLAUx dates the work")
    end

    # -- a work's own date against an author-era span ---------------------------
    # The live fault behind "arma virumque cano": MQDQ's copy of the Aeneid
    # carried only an era span (44 BCE – 37 CE, class composition) and led
    # the Perseus edition dated by the work itself (29–19 BCE). A span that
    # overlaps the work's own date is not earlier than it; one that ends
    # before the work's date still is.
    AENEID_LINE = "ἄρμα ἄνδρα ἀείδω Τροίης"
    PERSEUS_AEN = "urn:cts:greekLit:tlg9990.tlg003.perseus-grc2:1.1"
    MQDQ_AEN = "urn:nabu:mqdq:VERG-aene:1.1"
    ENNIUS = "urn:nabu:mqdq:ENN-ann:1.1"

    def work_dated(document_urn, from, to)
      @catalog[:document_axes].insert(document_id: @documents.fetch(document_urn).id, not_before: from,
                                      not_after: to, axis_source: "work-dates", date_class: "composition")
    end

    def seed_aeneid(mqdq_work_date: false)
      passage("perseus-greek", "urn:cts:greekLit:tlg9990.tlg003.perseus-grc2", PERSEUS_AEN, AENEID_LINE,
              title: "Aeneid")
      dated("urn:cts:greekLit:tlg9990.tlg003.perseus-grc2", -70, -19)
      work_dated("urn:cts:greekLit:tlg9990.tlg003.perseus-grc2", -29, -19)
      passage("mqdq", "urn:nabu:mqdq:VERG-aene", MQDQ_AEN, AENEID_LINE, title: "Aeneis")
      dated("urn:nabu:mqdq:VERG-aene", -44, 37)
      work_dated("urn:nabu:mqdq:VERG-aene", -29, -19) if mqdq_work_date
      # a second CTS holding, so the registry files the work and its edition
      document("perseus-greek", "urn:cts:greekLit:tlg9990.tlg003.perseus-grc1", title: "Aeneid")
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
    end

    def test_a_works_own_date_leads_an_overlapping_author_era_span
      seed_aeneid
      assert_equal [PERSEUS_AEN, MQDQ_AEN], order([MQDQ_AEN, PERSEUS_AEN], "ἄρμα ἄνδρα")
    end

    def test_a_span_ending_before_the_works_date_still_leads
      seed_aeneid
      passage("mqdq", "urn:nabu:mqdq:ENN-ann", ENNIUS, AENEID_LINE, title: "Annales")
      dated("urn:nabu:mqdq:ENN-ann", -239, -169)
      assert_equal ENNIUS, order([MQDQ_AEN, PERSEUS_AEN, ENNIUS], "ἄρμα ἄνδρα").first
    end

    def test_copies_of_one_work_tied_on_its_date_lead_with_the_registry_edition
      seed_aeneid(mqdq_work_date: true)
      assert_equal [PERSEUS_AEN, MQDQ_AEN], order([MQDQ_AEN, PERSEUS_AEN], "ἄρμα ἄνδρα")
    end
  end
end
