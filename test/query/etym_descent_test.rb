# frozen_string_literal: true

require "test_helper"
require "json"

module Query
  # Nabu::Query::EtymDescent: the etymology walk as one drawable tree —
  # nodes, the edges a source states with the relation it states, the
  # walked line from the root to the word asked, capped sisters with
  # counts. The rows are the shapes the real shelves carry: a Wiktionary
  # descendants list (no relation, the loan flag), a stated etymon
  # (relation "inherited"), a donor-edge loan shelf (JMdict: the listed
  # word is the DONOR), a cognate class (a Swadesh class).
  class EtymDescentTest < Minitest::Test
    include StoreTestDB

    ANCHORS = {
      "ine" => { "name" => "Indo-European", "kind" => "family",
                 "stages" => { "pro" => { "name" => "Proto-Indo-European", "mode" => "reconstructed" } } },
      "gem" => { "name" => "Germanic", "kind" => "family", "parent" => "ine",
                 "stages" => { "pro" => { "name" => "Proto-Germanic", "mode" => "reconstructed" } } },
      "gmw" => { "name" => "West Germanic", "kind" => "family", "parent" => "gem",
                 "stages" => { "pro" => { "name" => "Proto-West Germanic", "mode" => "reconstructed" } } },
      "ang" => { "name" => "Old English", "parent" => "gmw:pro", "band" => [450, 1100] },
      "lat" => { "name" => "Latin", "parent" => "ine",
                 "stages" => { "arch" => { "name" => "Old Latin", "band" => [-700, -75], "ord" => 10 },
                               "cla" => { "name" => "Classical Latin", "band" => [-75, 200], "ord" => 20 } } },
      "fro" => { "name" => "Old French", "parent" => "lat", "band" => [842, 1330] }
    }.freeze
    CODEMAP = { "ine-pro" => "ine:pro", "gem-pro" => "gem:pro", "gmw-pro" => "gmw:pro" }.freeze

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @lects = Nabu::Lects.new(anchors: ANCHORS, codemap: CODEMAP)
      wikt = source("wiktionary-recon", "attribution")
      @ine = entry(dictionary(wikt, "wiktionary-ine-pro", "ine-pro"), "ph₂tḗr", "father",
                   [["gem-pro", "*fadēr"], %w[lat pater], %w[xcl հայր], %w[grc πατήρ], %w[san पितृ],
                    %w[sga athair], %w[txb pācer], %w[xpg πατερης]])
      @gem = entry(dictionary(wikt, "wiktionary-gem-pro", "gem-pro"), "fadēr", "father",
                   [["gmw-pro", "*fader"], %w[ang fæder], %w[non faðir], ["fi", "vaari", true], %w[got 𐍆𐌰𐌳𐌰𐍂]])
      @gmw = entry(dictionary(wikt, "wiktionary-gmw-pro", "gmw-pro"), "fader", "father",
                   [%w[ang fæder], %w[goh fater], ["gem-pro", "*fadēr", false, "inherited"]])
      @la = entry(dictionary(source("wiktionary-la", "attribution"), "wiktionary-la", "lat"), "pater", "father",
                  [%w[fro pere]])
      @jmdict = entry(dictionary(source("edrdg", "attribution"), "jmdict", "jpn"), "パーテル", "God the Father",
                      [["lat", "pater", true]])
      @class = entry(dictionary(source("dyenindoeuropean", "attribution"), "dyenindoeuropean", "ine"), "FATHER",
                     "FATHER", [%w[lat pater], %w[ang fæder]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class,
                                 license: "test licence")
    end

    def dictionary(source, slug, language)
      @catalog[:dictionaries].insert(source_id: source.id, slug: slug, title: "#{slug} title", language: language)
    end

    def fold(word, language) = Nabu::Normalize.search_form(word.delete_prefix("*"), language: language)

    # reflexes: [language, word, borrowed = false, relation = nil]
    def entry(dictionary, headword, gloss, reflexes)
      language = @catalog[:dictionaries].where(id: dictionary).get(:language)
      slug = @catalog[:dictionaries].where(id: dictionary).get(:slug)
      urn = "urn:nabu:dict:#{slug}:#{headword}"
      id = @catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: urn, entry_id: headword,
                                                key_raw: headword, headword: headword,
                                                headword_folded: fold(headword, language), gloss: gloss,
                                                body: gloss, content_sha256: "x")
      reflexes.each_with_index do |(lang, word, borrowed, relation), seq|
        @catalog[:dictionary_reflexes].insert(dictionary_entry_id: id, seq: seq, lang_code: lang, language: lang,
                                              word: word, word_folded: fold(word, lang), borrowed: borrowed == true,
                                              uncertain: false, relation: relation)
      end
      urn
    end

    def descent(lemma, lang: nil, **)
      results = Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil)
                                 .run(lemma, lang: lang, limit: 10)
      Nabu::Query::EtymDescent.new(catalog: @catalog, fulltext: @fulltext, lects: @lects).build(results, **)
    end

    def node(tree, form)
      tree.fetch(:nodes).find { |n| n[:form] == form } || flunk("no node #{form}")
    end

    def edge(tree, from, to)
      tree.fetch(:edges).find { |e| e[:from] == node(tree, from)[:id] && e[:to] == node(tree, to)[:id] }
    end

    # Old English fæder: the walked line runs from the PIE root through
    # both Germanic stages, and fæder hangs under the NEARER of the two
    # shelves listing it (Proto-West Germanic), the other listing kept as
    # an edge off the tree.
    def test_the_walked_line_runs_from_the_root_to_the_word_asked
      tree = descent("fæder", lang: "ang")
      forms = tree.fetch(:walked).map { |id| tree[:nodes].find { |n| n[:id] == id }[:form] }
      assert_equal %w[*ph₂tḗr *fadēr *fader fæder], forms
      assert_equal tree[:walked].first, tree[:root]
      assert_equal node(tree, "fæder")[:id], tree[:query]
      assert_equal node(tree, "*fader")[:id], node(tree, "fæder")[:parent]
      refute edge(tree, "*fadēr", "fæder")[:tree], "the farther listing stays off the tree"
      assert edge(tree, "*fader", "fæder")[:tree]
    end

    def test_each_edge_carries_the_relation_its_source_states_and_the_source
      tree = descent("fæder", lang: "ang")
      assert_equal "borrowed", edge(tree, "*fadēr", "vaari")[:relation], "the loan mark of the list row"
      assert_equal "inherited", edge(tree, "*fadēr", "faðir")[:relation]
      stated = edge(tree, "*fadēr", "*fader")
      assert_equal "inherited", stated[:relation]
      assert_equal "wiktionary-gmw-pro", stated.dig(:stated_by, :slug), "Proto-West Germanic states its own etymon"
      assert_equal "attribution", stated.dig(:stated_by, :license_class)
      tree[:edges].each do |e|
        assert_includes %w[inherited borrowed derived learned-borrowing descendant cognate], e[:relation]
        refute_nil e.dig(:stated_by, :slug), "no edge without the dictionary that states it"
      end
    end

    def test_nodes_carry_names_the_registry_band_and_whether_reconstructed
      tree = descent("fæder", lang: "ang")
      ang = node(tree, "fæder")
      assert_equal "Old English", ang[:language_name]
      assert_equal({ from: 450, to: 1100, basis: "language" }, ang[:band])
      assert_equal false, ang[:reconstructed]
      root = node(tree, "*ph₂tḗr")
      assert_equal true, root[:reconstructed]
      assert_equal "Proto-Indo-European", root[:language_name]
      refute root.key?(:band), "a reconstructed stage carries no date"
      assert_equal "wiktionary-ine-pro", root.dig(:dictionary, :slug)
      assert_equal @ine, root[:entry]
      assert_equal({ from: -700, to: 200, basis: "stages of the language" }, node(tree, "pater")[:band])
    end

    # The root's seven listed descendants off the line: five drawn, the rest a count;
    # opening the node draws them all.
    def test_sisters_are_capped_with_a_count_and_a_node_opens
      tree = descent("fæder", lang: "ang")
      root = node(tree, "*ph₂tḗr")
      drawn = tree[:nodes].count { |n| n[:parent] == root[:id] && !n[:walked] }
      assert_equal Nabu::Query::EtymDescent::SISTERS, drawn
      assert_equal 7 - Nabu::Query::EtymDescent::SISTERS, root[:children_hidden]
      assert_operator tree.dig(:not_drawn, :nodes), :>=, root[:children_hidden]

      opened = descent("fæder", lang: "ang", expand: root[:id])
      assert_equal 0, node(opened, "*ph₂tḗr")[:children_hidden]
      assert_equal root[:id], opened[:expanded]
    end

    # The word asked keeps its OWN descendants drawn past the sisters' cap
    # (up to DESCENDANTS), counted first, then by language name.
    def test_the_asked_words_own_descendants_are_drawn_past_the_sisters_cap
      tree = descent("*ph₂tḗr")
      root = node(tree, "*ph₂tḗr")
      assert root[:query]
      drawn = tree[:nodes].select { |n| n[:parent] == root[:id] }
      assert_equal 8, drawn.size, "all eight listed descendants, above the cap of #{Nabu::Query::EtymDescent::SISTERS}"
      assert_equal 0, root[:children_hidden]
      names = drawn.map { |n| (n[:language_name] || n[:language]).downcase }
      assert_equal names.sort, names, "uncounted descendants follow in language-name order"
    end

    # The asked word's own descendants are read even when another shelf
    # already names the word as an entry (a comparanda article on pater).
    def test_the_asked_words_descendants_are_read_when_it_is_already_an_entry
      entry(dictionary(source("lexica", "attribution"), "lewis-short", "lat"), "pater", "father",
            [["lat", "pater", false, "cognate"], ["grc", "πατήρ", false, "cognate"]])
      tree = descent("pater", lang: "lat")
      assert_equal node(tree, "pater")[:id], node(tree, "pere")[:parent]
    end

    # A loan shelf names the DONOR: Latin pater is the donor of the
    # Japanese loan, which is drawn as a loan out of pater — never as
    # pater's ancestor, never on the line. A cognate class states kinship
    # without direction and stays off the line too.
    def test_a_donor_shelf_is_drawn_as_a_loan_out_never_as_an_ancestor
      tree = descent("pere", lang: "fro")
      forms = tree.fetch(:walked).map { |id| tree[:nodes].find { |n| n[:id] == id }[:form] }
      assert_equal %w[*ph₂tḗr pater pere], forms
      loan = edge(tree, "pater", "パーテル")
      refute_nil loan, "the loan runs from the donor pater"
      assert_equal "borrowed", loan[:relation]
      assert_equal "jmdict", loan.dig(:stated_by, :slug)
      refute node(tree, "パーテル")[:walked]
      assert_nil edge(tree, "パーテル", "pater"), "never drawn as pater's ancestor"
    end

    def test_the_queried_word_asked_directly_keeps_its_loans_and_cognate_class_apart
      tree = descent("pater", lang: "lat")
      assert_equal "borrowed", edge(tree, "pater", "パーテル")[:relation]
      refute(tree[:nodes].any? { |n| n[:form] == "FATHER" && n[:walked] }, "a cognate class is not an ancestor")
      assert_equal node(tree, "*ph₂tḗr")[:id], node(tree, "pater")[:parent], "descent outranks a cognate class"
    end

    # An entry joining none of the line's nodes is offered, not drawn.
    def test_an_entry_off_the_line_is_listed_to_draw_from_instead
      entry(dictionary(source("acd", "attribution"), "acd", "map"), "*mata", "eye", [%w[bug fæder]])
      tree = descent("fæder")
      assert_equal(["*mata"], tree[:other_entries].map { |o| o[:headword] })
      assert_equal 1, tree.dig(:not_drawn, :entries)
      other = descent("fæder", entry: tree[:other_entries].first[:urn])
      assert_equal "*mata", tree_root_form(other)
    end

    def tree_root_form(tree) = tree[:nodes].find { |n| n[:id] == tree[:root] }[:form]

    def test_a_held_dictionary_entry_is_named_per_node
      tree = descent("pere", lang: "fro")
      assert_equal @la, node(tree, "pater")[:held_entry]
      assert_nil node(tree, "pere")[:held_entry], "no shelf holds Old French pere here"
    end

    # The count and the search it links to use one spelling: Gothic counts
    # by its romanization, so the search asks for that.
    def test_a_counted_node_names_the_lemma_its_count_was_found_under
      gem_id = @catalog[:dictionary_entries].where(urn: @gem).get(:id)
      @catalog[:dictionary_reflexes].where(dictionary_entry_id: gem_id, language: "got")
                                    .update(roman: "fadar", roman_folded: "fadar")
      texts = source("texts", "open")
      document = Nabu::Store::Document.create(source_id: texts.id, urn: "urn:nabu:test:got", title: "T",
                                              language: "got", content_sha256: "x", revision: 1, withdrawn: false)
      tokens = JSON.generate({ "tokens" => [{ "lemma" => "fadar", "form" => "fadar" }] })
      Nabu::Store::Passage.create(document_id: document.id, urn: "urn:nabu:test:got:1", sequence: 0, language: "got",
                                  text: "fadar", text_normalized: "fadar", content_sha_raw: "x", revision: 1,
                                  annotations_json: tokens)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      gothic = node(descent("fæder", lang: "ang"), "𐍆𐌰𐌳𐌰𐍂")
      assert_equal 1, gothic[:attested_count]
      assert_equal "fadar", gothic[:search_lemma]
    end

    # A reconstruction typed directly is drawn from the entry spelled so,
    # not from a longer line a homograph reaches.
    def test_a_starred_form_typed_directly_is_drawn_from_its_own_entry
      entry(dictionary(source("wiktionary-sem", "attribution"), "wiktionary-sem-pro", "sem-pro"), "fader-", "x",
            [%w[hbo x]])
      assert_equal "*fader-", tree_root_form(descent("*fader-"))
    end

    # Akkadian kalbu, as a cognate class lists it, and 𒌨 (kalbum), as the
    # Proto-Semitic root's descendants list writes it — with mimation, in
    # cuneiform — are one word: one node, reached from both.
    def test_an_akkadian_word_with_and_without_mimation_is_one_node
      wikt = @catalog[:sources].where(slug: "wiktionary-recon").get(:id)
      sem = @catalog[:dictionaries].insert(source_id: wikt, slug: "wiktionary-sem-pro", title: "sem-pro title",
                                           language: "sem-pro")
      root = @catalog[:dictionary_entries].insert(dictionary_id: sem, urn: "urn:nabu:dict:wiktionary-sem-pro:kalb-",
                                                  entry_id: "kalb-", key_raw: "kalb-", headword: "kalb-",
                                                  headword_folded: "kalb-", gloss: "dog", body: "dog",
                                                  content_sha256: "x")
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: root, seq: 0, lang_code: "akk", language: "akk",
                                            word: "𒌨", roman: "kalbum", word_folded: fold("𒌨", "akk"),
                                            roman_folded: "kalbum", borrowed: false, uncertain: false)
      kitchen = @catalog[:dictionaries].insert(source_id: source("kitchensemitic", "nc").id, slug: "kitchensemitic",
                                               title: "Kitchen", language: "sem")
      klass = @catalog[:dictionary_entries].insert(dictionary_id: kitchen, urn: "urn:nabu:dict:kitchensemitic:dog",
                                                   entry_id: "dog", key_raw: "Dog", headword: "Dog",
                                                   headword_folded: "dog", gloss: "Dog", body: "Dog",
                                                   content_sha256: "x")
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: klass, seq: 0, lang_code: "akk", language: "akk",
                                            word: "kalbu", word_folded: "kalbu", borrowed: false, uncertain: false,
                                            relation: "cognate")

      tree = descent("kalbu", lang: "akk")
      akkadian = tree.fetch(:nodes).select { |n| n[:language] == "akk" }
      assert_equal 1, akkadian.size, "kalbu and 𒌨 (kalbum) are one node"
      id = akkadian.first[:id]
      assert(tree.fetch(:edges).any? { |e| e[:to] == id && e[:from] == node(tree, "*kalb-")[:id] })
      assert_empty tree.fetch(:other_entries), "the class listing kalbu joins the tree, not set beside it"
    end

    def test_nothing_to_draw_is_nil
      assert_nil Nabu::Query::EtymDescent.new(catalog: @catalog, lects: @lects).build([])
    end

    def test_a_held_out_licence_class_never_enters_the_tree
      @catalog[:sources].where(slug: "edrdg").update(license_class: "restricted")
      results = Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil).run("pere", lang: "fro")
      tree = Nabu::Query::EtymDescent.new(catalog: @catalog, fulltext: @fulltext, lects: @lects,
                                          excluded: %w[restricted]).build(results)
      refute(tree[:nodes].any? { |n| n[:form] == "パーテル" })
    end
  end
end
