# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::TokenSearch — the token query over the stored treebank
  # annotations, on REAL fixture treebanks parsed by their own parsers into
  # an in-memory store: UD Gothic-PROIEL (upos/xpos/feats; Matthew 7–8),
  # the PROIEL Cicero (part_of_speech + positional morphology) and GLAUx
  # (the AGDT postag). The Gothic answers below were read off
  # test/fixtures/ud/gothic-proiel by hand.
  class TokenSearchTest < Minitest::Test
    include StoreTestDB

    GOTHIC = "urn:nabu:ud:got-proiel"
    CICERO = "urn:nabu:proiel:cic-off"
    GLAUX = "urn:nabu:glaux:0004-002"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      load_fixture("ud", "open", "got", GOTHIC,
                   Nabu::Adapters::ConlluParser.new,
                   fixture("ud/gothic-proiel/got_proiel-ud-test-head50.conllu"))
      load_fixture("proiel", "attribution", "lat", CICERO,
                   Nabu::Adapters::ProielParser.new, fixture("proiel/cic-off-head15.xml"))
      load_fixture("glaux", "attribution", "grc", GLAUX,
                   Nabu::Adapters::GlauxParser.new, fixture("glaux/xml/0004-002.xml"))
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def fixture(path) = File.expand_path("../fixtures/#{path}", __dir__)

    def load_fixture(slug, license_class, language, urn, parser, path)
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                          license_class: license_class)
      parsed = parser.parse(path, urn: urn, language: language, title: slug)
      document = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: slug, language: language,
                                              content_sha256: "x", revision: 1)
      parsed.passages.each do |passage|
        Nabu::Store::Passage.create(
          document_id: document.id, urn: passage.urn, sequence: passage.sequence, language: language,
          text: passage.text, text_normalized: passage.text_normalized,
          annotations_json: JSON.generate(passage.annotations), content_sha_raw: "x", revision: 1
        )
      end
    end

    def searcher(**) = Nabu::Query::TokenSearch.new(catalog: @catalog, fulltext: @fulltext, **)

    def run_query(pattern, lang: "got", **) = searcher.run(pattern, lang: lang, **)

    def matched(hits) = hits.map(&:match)

    # -- one token by each key ----------------------------------------------

    def test_one_token_by_its_word
      hits = run_query('[word="akranam"]')

      assert_equal %W[#{GOTHIC}:46932 #{GOTHIC}:46937], hits.map(&:urn)
      assert_equal %w[akranam akranam], matched(hits)
    end

    def test_one_token_by_its_lemma
      hits = run_query('[lemma="liugnapraufetus"]')

      assert_equal ["#{GOTHIC}:46931"], hits.map(&:urn)
      assert_equal "liugnapraufetum", hits.first.match
      assert_equal "sweþauh faura", hits.first.left.split.last(2).join(" "), "the words before, as written"
    end

    def test_one_token_by_its_part_of_speech_and_its_tag
      assert_equal %w[þairh in þairh], matched(run_query('[pos="ADP"]', limit: 3))
      assert_equal matched(run_query('[pos="ADP"]', limit: 3)), matched(run_query('[tag="R-"]', limit: 3))
    end

    # Every dative plural of the scope, whatever its lemma — the queue's
    # Gothic question — in passage order, one line per word.
    def test_bare_morphology
      hits = run_query('[case="dat" & number="pl"]', limit: 6)

      assert_equal %w[liugnapraufetum þaim izwis wastjom akranam þaurnum], matched(hits)
      assert_match(/case=dat/, hits.first.words.first.morph)
      assert_equal "liugnapraufetus", hits.first.words.first.lemma
      assert_equal "NOUN", hits.first.words.first.pos
    end

    def test_combinations
      assert_equal %w[þaim þaim], matched(run_query('[pos="DET" & case="dat" & number="pl"]'))
      assert_equal %w[izwis im im izwis izwis],
                   matched(run_query('[(lemma="jus" | lemma="is") & case="dat" & number="pl"]'))
    end

    # -- sequences ----------------------------------------------------------

    def test_a_two_token_sequence
      hits = run_query('[pos="ADP"] [case="dat" & number="pl"]', limit: 5)

      assert_equal ["faura liugnapraufetum", "at izwis", "in wastjom", "bi akranam", "af þaurnum"], matched(hits)
      assert_equal 2, hits.first.words.size
    end

    # "inngaggaiþ þairh aggwu daur" ends one sentence and "unte braid daur"
    # opens the next: daur and unte stand side by side in the book, never
    # in one sentence, so the pattern finds nothing; braid daur, inside the
    # second sentence, is found.
    def test_a_sequence_never_crosses_a_sentence_boundary
      assert_empty run_query('[lemma="daur"] [lemma="unte"]')
      assert_equal ["braid daur"], matched(run_query('[word="braid"] [lemma="daur"]'))
    end

    # -- the other families -------------------------------------------------

    def test_proiel_tags_answer_the_same_names
      hits = run_query('[pos="PRON" & case="acc" & person="2"]', lang: "lat", limit: 1)

      assert_equal ["te"], matched(hits)
      assert_equal "tu", hits.first.words.first.lemma
    end

    def test_agdt_postags_answer_the_same_names
      hits = run_query('[pos="VERB" & tense="aor" & mood="ind"]', lang: "grc", limit: 2)

      refute_empty hits
      hits.each { |hit| assert_match(/tense=aor/, hit.words.first.morph) }
    end

    # -- the walk -------------------------------------------------------------

    # A plain lemma in a bracket reads only the passages the lemma index
    # lists; the answer is the walk's.
    def test_the_lemma_index_anchors_the_walk
      anchored = searcher(token_slice: 2)
      hits = anchored.run('[lemma="sa" & case="dat"] [case="dat"]', lang: "got")

      # þamma razna (46947), þaim afarlaistjandam (46972), þamma hundafada (46977)
      assert_equal ["þamma razna", "þaim afarlaistjandam", "þamma hundafada"], matched(hits)
      assert_equal :lemma, anchored.read_by
      walked = searcher(token_slice: 2)
      walked.run('[pos="DET" & case="dat"] [case="dat"]', lang: "got")
      assert_equal :scope, walked.read_by
    end

    def test_the_scope_is_required_and_a_stage_refused
      error = assert_raises(Nabu::Error) { searcher.run('[case="dat"]') }
      assert_match(/needs a language or a source/, error.message)
      error = assert_raises(Nabu::Error) { searcher.run('[case="dat"]', lang: "lat:med") }
      assert_match(/stage/, error.message)
    end

    def test_a_source_scopes_the_walk
      assert_equal %w[te], matched(searcher.run('[lemma="tu" & case="acc"]', source: "proiel", limit: 1))
      assert_empty searcher.run('[lemma="tu"]', source: "ud")
    end

    def test_unknown_feature_names_are_answered_with_the_known_ones
      error = assert_raises(Nabu::Query::TokenPattern::Error) { run_query('[cas="dat"]') }

      assert_match(/unknown attribute "cas".*\bcase\b/, error.message)
    end

    def test_held_out_licences_are_dropped
      assert_empty searcher.run('[lemma="tu"]', lang: "lat", exclude: %w[attribution])
    end

    # -- a common lemma in a narrow scope (the live fault of 2026-12-30) -----

    # The same Herodotus treebank (UD Ancient Greek PROIEL) held twice: a
    # large source first in passage order, the asked one after it. A
    # pattern whose first plain lemma is the common ὁ / ἐν once read that
    # lemma's passages across EVERY source, spent the walk's ceiling on the
    # first source and answered "no matches" for the second.
    HERODOTUS = "ud/greek-proiel/grc_proiel-ud-test-head50.conllu"

    def load_herodotus_twice
      load_fixture("first", "open", "grc", "urn:nabu:first:hdt", Nabu::Adapters::ConlluParser.new,
                   fixture(HERODOTUS))
      load_fixture("second", "open", "grc", "urn:nabu:second:hdt", Nabu::Adapters::ConlluParser.new,
                   fixture(HERODOTUS))
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    # 64491: τὸν Κυψέλου; 64495: ἐν τῷ ἄστεϊ (ἐν ὁ ἄστυ).
    def test_a_common_lemma_answers_in_a_narrow_source_under_the_ceiling
      load_herodotus_twice

      hits = searcher.run('[lemma="ὁ"] [lemma="Κύψελος"]', source: "second", lang: "grc", ceiling: 3)
      assert_equal ["τὸν Κυψέλου"], matched(hits), "the rarer lemma reads the index"
      hits = searcher.run('[lemma="ἐν"] [lemma="ὁ"]', source: "second", lang: "grc", ceiling: 3, limit: 1)
      assert_equal ["ἐν τῷ"], matched(hits), "the walk reads the asked source's passages only"
      assert_equal "urn:nabu:second:hdt:64495", hits.first.urn
    end

    # Every lemma the analysis line prints can be asked: ἐν, καί, ὁ, Latin
    # in, Gothic in.
    def test_common_lemmas_are_found
      load_herodotus_twice
      { "ἐν" => "grc", "καί" => "grc", "ὁ" => "grc", "in" => "lat" }.each do |lemma, lang|
        refute_empty searcher.run("[lemma=\"#{lemma}\"]", lang: lang, limit: 1), "#{lemma} (#{lang})"
      end
      refute_empty run_query('[lemma="in"] [pos="NOUN"]', limit: 1), "Gothic in"
    end

    # The index anchors on the rarest plain lemma; a lemma it lists nowhere
    # is walked for, never answered from an empty index read.
    def test_the_rarest_lemma_anchors_and_an_unlisted_one_is_walked
      query = searcher
      assert_equal ["þamma razna"], matched(query.run('[lemma="sa"] [lemma="razn"]', lang: "got", limit: 1))
      assert_equal :lemma, query.read_by
      assert_empty query.run('[lemma="nosuchword"] [pos="NOUN"]', lang: "got")
      assert_equal :scope, query.read_by
    end

    # PROIEL writes a homograph number on the lemma (volo#1): the bare
    # lemma asks it, and so does the lemma as printed.
    def test_a_homograph_number_on_the_lemma
      hits = run_query('[lemma="volo"]', lang: "lat", limit: 1)
      assert_equal(["volo#1"], hits.map { |hit| hit.words.first.lemma })
      refute_empty run_query('[lemma="volo#1"]', lang: "lat", limit: 1)
      assert_empty run_query('[lemma="volo#2"]', lang: "lat", limit: 1)
    end

    # The plan probe: every lemma-index read of the walk goes through the
    # postings index (lemma_folded first), never the language index — the
    # homograph range OR-ed beside the key list once sent the planner down
    # the language index, a scan of a language's every row (1.7 s per read
    # on Ancient Greek, three reads a query).
    def test_every_lemma_index_read_uses_the_postings_index
      statements = []
      logger = Object.new
      logger.define_singleton_method(:info) { |msg| statements << msg }
      %i[debug warn error].each { |level| logger.define_singleton_method(level) { |_| nil } }
      @fulltext.loggers << logger
      searcher.run('[lemma="sa"] [lemma="razn"]', lang: "got", source: "ud")
      searcher.run('[lemma="volo"]', lang: "lat")
      @fulltext.loggers.delete(logger)

      reads = statements.filter_map { |line| line[/SELECT .* FROM `passage_lemmas` WHERE .*lemma_folded.*/] }
      refute_empty reads
      reads.each do |sql|
        plan = @fulltext["EXPLAIN QUERY PLAN #{sql}"].map { |row| row[:detail] }.join(" | ")
        assert_match(/passage_lemmas_postings_index/, plan, sql)
        refute_match(/language_index/, plan, sql)
      end
    end

    # A page reads only the passages it needs. A source holding a Gothic
    # document before a Latin one, asked for Latin: the walk once read the
    # Gothic passages in slices and dropped them one by one (the live
    # PROIEL source holds Greek, Gothic and more before its Latin, a 3 s
    # page); now the source's passages are read in the asked language
    # only, and the page stops at its first hit.
    def test_a_full_page_reads_only_the_passages_it_needs
      mixed = Nabu::Store::Source.create(slug: "mixed", name: "mixed", adapter_class: "TestAdapter",
                                         license_class: "open")
      [["got", GOTHIC, Nabu::Adapters::ConlluParser.new, "ud/gothic-proiel/got_proiel-ud-test-head50.conllu"],
       ["lat", CICERO, Nabu::Adapters::ProielParser.new,
        "proiel/cic-off-head15.xml"]].each do |language, urn, parser, path|
        mixed_urn = "urn:nabu:mixed:#{urn.split(':').last}"
        parsed = parser.parse(fixture(path), urn: mixed_urn, language: language, title: "mixed")
        document = Nabu::Store::Document.create(source_id: mixed.id, urn: mixed_urn, title: "mixed",
                                                language: language, content_sha256: "x", revision: 1)
        parsed.passages.each do |passage|
          Nabu::Store::Passage.create(document_id: document.id, urn: passage.urn, sequence: passage.sequence,
                                      language: language, text: passage.text, text_normalized: passage.text_normalized,
                                      annotations_json: JSON.generate(passage.annotations), content_sha_raw: "x",
                                      revision: 1)
        end
      end
      query = searcher(token_slice: 10)
      hits = query.run('[pos="PRON" & case="acc"]', source: "mixed", lang: "lat", limit: 1)

      assert_equal %w[te], matched(hits)
      assert_equal 1, query.passages_read, "the first Latin sentence holds the hit; nothing else is read"
    end

    # -- the citation ---------------------------------------------------------

    # A hit names its reference as the treebank stores it: PROIEL's
    # citation-part on the matched word ("1.1" in Cicero), UD's Ref= in
    # MISC (MATT_7.13 in the Gothic Bible).
    def test_a_hit_names_its_reference
      assert_equal "MATT_7.13", run_query('[word="aggwu"]').first.ref
      assert_equal "1.1", run_query('[lemma="tu"]', lang: "lat", limit: 1).first.ref
    end

    # -- the total ----------------------------------------------------------

    def test_the_count_reads_the_whole_scope
      total = searcher.count('[case="dat" & number="pl"]', lang: "got")

      assert_equal 15, total.matches
      assert_equal 10, total.passages
      assert total.complete
    end

    # A walk the ceiling cuts says so, on the page and in the total.
    def test_a_ceiling_cut_is_announced
      query = searcher
      hits = query.run('[case="dat" & number="pl"]', lang: "got", limit: 50, ceiling: 5)

      assert_equal %w[liugnapraufetum þaim izwis wastjom], matched(hits)
      assert_match(/read the first 5 passages/, query.incomplete_hint)
      total = searcher.count('[case="dat" & number="pl"]', lang: "got", ceiling: 5)
      refute total.complete
      assert_equal 5, total.read
      assert_equal 4, total.matches
    end
  end
end
