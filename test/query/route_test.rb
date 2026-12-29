# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::Route — the one box's decision: whatever a reader typed →
  # the screen that answers it, what it was taken for, the other readings
  # offered, never one chosen silently. Rig: an in-memory catalogue and
  # full-text index with the real indexer, the fixture lect registry, the
  # fixture sign list and a one-work alignment registry.
  class RouteTest < Minitest::Test
    include StoreTestDB

    ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    ILIAD_ENG = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"
    GENESIS = "urn:nabu:oshb:gen"
    LEXICON = File.join(Nabu::TestSupport.fixtures("nabu-lects"))
    SIGNS = File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl")
    REGISTRY_YAML = <<~YAML
      nt:
        title: "New Testament (parallel witnesses)"
        witnesses:
          - document: urn:nabu:proiel:greek-nt
          - document: urn:nabu:proiel:latin-nt
    YAML

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @perseus = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek", adapter_class: "TestAdapter",
                                            license_class: "open")
      @proiel = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                           license_class: "nc")
      seed
      @alignments = registry
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Store::AlignmentIndexer.rebuild!(catalog: @catalog, fulltext: @fulltext, registry: @alignments)
    end

    def teardown
      @fulltext.disconnect
    end

    def registry
      Dir.mktmpdir do |dir|
        path = File.join(dir, "alignments.yml")
        File.write(path, REGISTRY_YAML)
        return Nabu::AlignmentRegistry.load(path)
      end
    end

    def document(urn, title:, citations:, source: @perseus, language: "grc", annotations: nil)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                         content_sha256: "x", revision: 1)
      citations.each_with_index do |citation, i|
        Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:#{citation}", sequence: i,
                                    language: language, text: "t", text_normalized: "t",
                                    annotations_json: annotations ? JSON.generate(annotations.call(citation)) : "{}",
                                    content_sha_raw: "x", revision: 1)
      end
      doc
    end

    def seed
      document(ILIAD, title: "Iliad", citations: %w[1.1 1.2])
      document(ILIAD_ENG, title: "Iliad", citations: %w[1.1 1.2], language: "eng")
      document(GENESIS, title: "Genesis", citations: %w[1.1], language: "hbo")
      %w[greek-nt latin-nt].each do |tail|
        document("urn:nabu:proiel:#{tail}", title: tail, citations: %w[1], source: @proiel,
                                            annotations: ->(_) { { "tokens" => [{ "citation_part" => "MARK 2.3" }] } })
      end
      shelf = @catalog[:dictionaries].insert(source_id: @perseus.id, slug: "lsj", title: "LSJ", language: "grc")
      menis = entry(shelf, "menis", "μῆνις")
      entry(shelf, "grc", "grč")
      latin = @catalog[:dictionaries].insert(source_id: @perseus.id, slug: "ls", title: "L&S", language: "lat")
      entry(latin, "oxyrhynchus", "oxyrhynchus")
      entry(latin, "roma", "Roma")
      entry(latin, "got", "got")
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: menis, seq: 0, lang_code: "grc", language: "grc",
                                            word: "μῆνις", word_folded: "μηνισ")
      @catalog[:lemma_rollup].insert(lemma: "μηνισ", language: "grc", century: -8, grade: "gold",
                                     source_id: @perseus.id, occurrences: 3, documents: 1)
      place("736983", "Oxyrhynchus")
      place("423025", "Roma")
      place("579885", "Athenae")
    end

    def entry(shelf, id, headword)
      @catalog[:dictionary_entries].insert(dictionary_id: shelf, urn: "urn:nabu:dict:x:#{id}", entry_id: id,
                                           key_raw: headword, headword: headword,
                                           headword_folded: Nabu::Normalize.fold_diacritics(headword.downcase),
                                           body: "b", content_sha256: "x")
    end

    def place(id, title)
      @catalog[:place_index].insert(gazetteer: "pleiades", place_id: id, title: title, place_types_json: "[]",
                                    time_periods_json: "[]", position: 0)
    end

    def route(input, include_restricted: false)
      clarify = Nabu::Query::Clarify.new(catalog: @catalog, fulltext: @fulltext).run(input)
      Nabu::Query::Route.new(catalog: @catalog, fulltext: @fulltext, lects: Nabu::Lects.load(LEXICON),
                             sign_list: -> { Nabu::SignList.load(SIGNS) }, alignments: @alignments)
                        .run(input, clarify: clarify, include_restricted: include_restricted)
    end

    def screens(decision) = decision.also.map(&:screen)

    # -- each kind of input --------------------------------------------------

    def test_an_address_the_library_holds_opens_read
      decision = route("#{ILIAD}:1.1")
      assert_equal ["read", { "urn" => "#{ILIAD}:1.1" }, "address"], [decision.screen, decision.args, decision.rule]
      assert_match(/passage address in Iliad/, decision.took_as)
    end

    def test_an_address_the_library_does_not_hold_chooses_nothing_and_offers_what_it_starts
      decision = route("urn:cts:greekLit:tlg0012")
      assert_nil decision.screen
      assert_equal [ILIAD_ENG, ILIAD].sort, decision.also.map { |c| c.args["urn"] }.sort
      assert_nil route("urn:nabu:nothing:here").screen
    end

    def test_a_code_point_and_a_single_character_open_the_sign_card
      assert_equal(["sign", { "q" => "U+1202D" }], route("U+1202D").then { |d| [d.screen, d.args] })
      assert_equal(["sign", { "q" => "𒀭" }, "character"], route("𒀭").then { |d| [d.screen, d.args, d.rule] })
      assert_equal "sign", route("水").screen
    end

    def test_a_single_latin_letter_is_a_word_with_the_character_offered
      decision = route("a")
      assert_equal "search", decision.screen
      assert_includes screens(decision), "sign"
    end

    def test_sign_codes_and_names_the_sign_list_holds_open_the_sign_card
      assert_equal %w[sign sign], [route("MIN").screen, route("G5").screen]
      assert_equal "sign", route("|ŠEŠ.AB|").screen
      refute_equal "sign", route("NOPE").screen, "capitals the sign list does not hold are not a sign"
    end

    def test_a_reconstruction_opens_the_descent
      assert_equal(["descent", { "w" => "*bʰer-" }], route("*bʰer-").then { |d| [d.screen, d.args] })
    end

    def test_a_source_slug_opens_the_source_card
      decision = route("perseus-greek")
      assert_equal ["source", { "slug" => "perseus-greek" }], [decision.screen, decision.args]
      assert_match(/Perseus Greek/, decision.took_as)
    end

    def test_a_language_name_and_a_language_code_open_the_language_card
      named = route("Ancient Greek")
      assert_equal ["language", { "code" => "grc" }], [named.screen, named.args]
      assert_match(/Ancient Greek/, named.took_as)
      code = route("grc")
      assert_equal ["language", { "code" => "grc" }, "language_code"], [code.screen, code.args, code.rule]
      assert_match(/Ancient Greek/, code.took_as, "a code is never shown bare")
    end

    def test_a_code_a_dictionary_holds_as_a_word_is_the_word_with_the_language_offered
      decision = route("got")
      assert_equal "define", decision.screen
      assert_includes decision.also.map { |c| [c.screen, c.args] }, ["language", { "code" => "got" }]
    end

    def test_a_citation_one_document_holds_opens_read_and_several_choose_nothing
      held = route("Genesis 1.1")
      assert_equal ["read", { "urn" => "#{GENESIS}:1.1" }, "citation"], [held.screen, held.args, held.rule]
      several = route("Iliad 1.1")
      assert_nil several.screen, "two editions hold it: never a silent pick"
      assert_equal ["#{ILIAD_ENG}:1.1", "#{ILIAD}:1.1"].sort, several.also.map { |c| c.args["urn"] }.sort
    end

    def test_a_column_and_line_citation_opens_its_line
      document("urn:nabu:cuc:ktu-1.4", title: "KTU 1.4", citations: %w[IV.27 IV.41], language: "uga")
      document("urn:nabu:cuc:ktu-1.41", title: "KTU 1.41", citations: %w[I.41], language: "uga")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      ["KTU 1.4 IV 41", "KTU 1.4 IV.41"].each do |input|
        decision = route(input)
        assert_equal ["read", { "urn" => "urn:nabu:cuc:ktu-1.4:IV.41" }, "citation"],
                     [decision.screen, decision.args, decision.rule], input
      end
    end

    def test_a_citation_an_aligned_work_holds_opens_the_witnesses
      decision = route("Mark 2:3")
      assert_equal ["align", { "ref" => "Mark 2:3", "work" => "nt" }, "aligned"],
                   [decision.screen, decision.args, decision.rule]
    end

    def test_the_title_of_one_held_text_opens_read_and_a_shared_title_offers_each
      assert_equal(["read", { "urn" => GENESIS }], route("Genesis").then { |d| [d.screen, d.args] })
      shared = route("Iliad")
      assert_equal "search", shared.screen
      assert_equal [ILIAD, ILIAD_ENG].sort, shared.also.select { |c| c.screen == "read" }.map { |c| c.args["urn"] }.sort
    end

    def test_a_place_typed_as_a_name_opens_the_place_card_with_the_word_offered
      decision = route("Oxyrhynchus")
      assert_equal ["place", { "q" => "Oxyrhynchus" }, "place"], [decision.screen, decision.args, decision.rule]
      assert_includes screens(decision), "define", "the Latin adjective is offered"
      assert_equal "place", route("Athenae").screen
    end

    def test_a_place_that_is_also_an_ordinary_word_is_offered_not_forced
      roma = route("Roma")
      assert_equal "define", roma.screen, "a dictionary spells Roma so: the word wins"
      assert_includes screens(roma), "place"
      lower = route("oxyrhynchus")
      assert_equal "define", lower.screen
      assert_includes screens(lower), "place"
    end

    def test_a_dictionary_word_opens_the_dictionary_with_search_lemma_and_descent_offered
      decision = route("μῆνις")
      assert_equal ["define", { "w" => "μῆνις" }, "headword"], [decision.screen, decision.args, decision.rule]
      assert_equal %w[search lemma descent], screens(decision)
      assert_equal ["as a search", "as a lemma", "its descent"], decision.also.map(&:label)
    end

    def test_a_word_no_dictionary_holds_and_a_phrase_open_search
      word = route("zzyzx")
      assert_equal ["search", { "q" => "zzyzx" }, "word"], [word.screen, word.args, word.rule]
      assert_empty word.also, "nothing else would answer, so nothing is offered"
      phrase = route("μῆνιν ἄειδε")
      assert_equal %w[search phrase], [phrase.screen, phrase.rule]
    end

    # Cuneiform transliteration (a determinative in braces, or syllables
    # joined by hyphens with a sign index) is searched, and read sign by
    # sign is offered; an ordinary phrase or hyphenated word is not.
    def test_transliteration_is_offered_sign_by_sign
      decision = route("lugal-e {d}en-lil2-ra")
      assert_equal "search", decision.screen
      offer = decision.also.find { |c| c.screen == "signs" }
      refute_nil offer, "sign by sign is offered"
      assert_equal [{ "q" => "lugal-e {d}en-lil2-ra" }, "sign by sign"], [offer.args, offer.label]
      assert_includes screens(route("szu-nu-tag4")), "signs"
      refute_includes screens(route("μῆνιν ἄειδε")), "signs"
      refute_includes screens(route("well-known")), "signs"
      refute_includes screens(route("covid-19")), "signs"
      refute_includes screens(route("mp3")), "signs"
    end

    def test_a_misspelled_title_searches_and_offers_the_near_title
      decision = route("Ilaid")
      assert_equal "search", decision.screen
      near = decision.also.select { |c| c.screen == "read" }
      refute_empty near
      assert(near.all? { |c| c.label.end_with?("(a near title)") && c.label.start_with?("Iliad") })
    end

    def test_two_readings_of_one_name_carry_the_part_of_their_addresses_that_differs
      document("#{ILIAD_ENG.delete_suffix('4')}3", title: "Iliad", citations: %w[1.1], language: "eng")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      labels = route("Iliad 1.1").also.map(&:label)
      assert_includes labels, "Iliad · eng · perseus-greek · perseus-eng3:1.1"
      assert_includes labels, "Iliad · eng · perseus-greek · perseus-eng4:1.1"
      assert_includes labels, "Iliad · grc · perseus-greek"
    end

    def test_an_empty_input_is_refused
      assert_raises(ArgumentError) { route("  ") }
    end

    def test_the_decision_is_deterministic
      assert_equal route("Oxyrhynchus"), route("Oxyrhynchus")
    end
  end
end
