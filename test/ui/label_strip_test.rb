# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The label strip (labelStrip in app.js) on every card of text and of
  # dictionary entry: the pages' script is run under a minimal stand-in
  # for the browser's document (test/ui/label_strip_harness.js) and draws
  # each card from REAL tool answers — a search hit, the read screen's
  # head, a document, both sides of the translation view, the other copies
  # of a work, a dictionary entry and an overview row. No card renders
  # without a language label carrying words; the parts keep their order.
  class LabelStripTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("label_strip_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    LETTER = "urn:nabu:oracc:letter"
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
    AENEID_ENG = "urn:cts:latinLit:phi0690.phi003.perseus-eng1"
    AUSONIUS = "urn:cts:latinLit:stoa0045.stoa021.perseus-lat2"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      seed
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
    end

    def teardown
      @fulltext.disconnect
    end

    def seed
      oracc = source("oracc", "open")
      perseus = source("perseus-latin", "attribution")
      letter = document(oracc, LETTER, "akk", "ana belija qibima")
      @catalog[:document_facets].insert(document_id: letter.id, facet: "lect", value: "akk:ob",
                                        raw: "override:oracc")
      @catalog[:document_facets].insert(document_id: letter.id, facet: "kind", value: "letter")
      @catalog[:document_axes].insert(document_id: letter.id, not_before: -1800, not_after: -1750,
                                      date_class: "artifact", axis_source: "test", place_name: "Sippar")
      aeneid = document(perseus, AENEID, "lat", "arma virumque cano")
      document(perseus, AENEID_ENG, "eng", "Arms and the man I sing")
      @catalog[:document_axes].insert(document_id: aeneid.id, not_before: -29, not_after: -19,
                                      date_class: "composition", axis_source: "test")
      ausonius = document(perseus, AUSONIUS, "lat", "tantae molis erat")
      @catalog[:document_axes].insert(document_id: ausonius.id, not_before: 310, not_after: 394,
                                      date_class: "lifetime", axis_source: "phi-concordance")
      shelf(oracc, "sem-pro-lex", "sem-pro", "sem:pro", "*kalb-", "dog")
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class,
                                 enabled: true)
    end

    def document(source, urn, language, line)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn.split(":").last,
                                         language: language, content_sha256: "x", revision: 1)
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1.1", sequence: 1, language: language,
                                  text: line, text_normalized: Nabu::Normalize.search_form(line, language: language),
                                  annotations_json: "{}", content_sha_raw: "x", revision: 1)
      doc
    end

    def shelf(source, slug, language, lect, headword, gloss)
      dictionary = Nabu::Store::Dictionary.create(source_id: source.id, slug: slug, title: slug, language: language)
      Nabu::Store::DictionaryEntry.create(
        dictionary_id: dictionary.id, urn: "urn:nabu:dict:#{slug}:1", entry_id: "1", key_raw: headword,
        headword: headword, headword_folded: headword.delete("*"), gloss: gloss, body: "#{headword} #{gloss}",
        content_sha256: "x", revision: 1, withdrawn: false
      )
      @catalog[:dictionary_stats].insert(dictionary_id: dictionary.id, slug: slug, source_id: source.id,
                                         language: language, lect: lect, entries: 1)
    end

    def call(tool, args)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: LabelRegistry.lects,
                                   lect_override_tiers: { "oracc" => { "akk" => "approximation" } })
      JSON.parse(tools.call(tool, args)[:content][0][:text])
    end

    def answers
      define = call("nabu_define", { "lemma" => "kalb-" })
      passage = call("nabu_show", { "urn" => "#{AENEID}:1.1", "context" => 2 })
      { hits: call("nabu_search", { "query" => "belija" })["matches"] +
        call("nabu_search", { "query" => "virumque" })["matches"] +
        call("nabu_search", { "query" => "molis" })["matches"],
        passage: passage, document: call("nabu_show", { "urn" => LETTER }),
        parallel: call("nabu_show", { "urn" => "#{AENEID}:1.1", "parallel" => true }),
        works: passage.fetch("works"), entries: define.fetch("entries"), overview: define.fetch("overview"),
        define: define, panel: call("nabu_show", { "urn" => "#{LETTER}:1.1" }) }
    end

    def rendered
      skip "node is not installed" unless system("node", "--version", out: File::NULL, err: File::NULL)
      Dir.mktmpdir("nabu-labels") do |dir|
        path = File.join(dir, "answers.json")
        File.write(path, JSON.generate(answers))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        JSON.parse(out)
      end
    end

    def language_labels(card)
      card.fetch("labels").select { |label| label.fetch("classes").include?("lang") }
    end

    def test_no_card_of_text_or_entry_renders_without_a_language_label
      cards = rendered.reject { |card| card["panel"] }
      assert_operator cards.size, :>=, 9
      cards.each do |card|
        labels = language_labels(card)
        refute_empty labels, "#{card.fetch('card')} carries a language label"
        labels.each { |label| refute_empty label.fetch("text").strip, "#{card.fetch('card')}: the label has words" }
      end
      translation = cards.find { |card| card.fetch("card") == "translation view" }
      assert_equal 2, language_labels(translation).size, "both sides of the translation view are labelled"
    end

    # The read screen's side panel names the language and its stage, never
    # the bare codes ("akk (akk:ob — approximation)").
    def test_the_side_panel_names_the_language_and_its_stage
      panel = rendered.find { |card| card["panel"] }.fetch("text")
      assert_match(/Language Akkadian — Old Babylonian Akkadian \(\w+\)/, panel.sub("Language", "Language "))
      refute_includes panel, "akk:ob"
    end

    # A place the document holds in another role (the sender's place of a
    # letter) is named with its role on the side panel and the hit's strip,
    # never as where the text was written or found.
    def test_a_role_place_is_named_with_its_role
      letter = @catalog[:documents].where(urn: LETTER).get(:id)
      @catalog[:document_axes].where(document_id: letter).delete
      @catalog[:document_axes].insert(document_id: letter, place_name: "Kalhu", axis_source: "oracc-sender")
      cards = rendered
      assert_includes cards.find { |card| card["panel"] }.fetch("text"), "Kalhu (the sender's place)"
      texts = cards.find { |card| card.fetch("card") == "search hit 0" }.fetch("labels").map { |l| l.fetch("text") }
      assert_includes texts, "Kalhu (the sender's place)"
    end

    def test_the_labels_name_the_lect_and_keep_their_order
      letter = rendered.find { |card| card.fetch("card") == "search hit 0" }
      texts = letter.fetch("labels").map { |label| label.fetch("text") }

      assert_equal "Old Babylonian Akkadian", texts.first
      assert_match(/artifact\z/, texts[1], "the date with its basis")
      assert_equal %w[letter Sippar open], texts[2..], "kind · place · licence"
      language = letter.fetch("labels").first
      assert_includes language.fetch("classes"), "uncertain", "an approximate lect gets the dashed outline"
      assert_match(/akk:ob/, language.fetch("title"), "the code is in the tooltip")
      assert_equal "var(--fam-39)", language.fetch("fill"), "no branch given: Afro-Asiatic's fixed hue"
    end

    # An author's life span is labelled as the author's lifetime on the
    # card, never as the work's composition.
    def test_a_lifetime_date_is_labelled_as_the_authors_lifetime
      hit = rendered.find { |card| card.fetch("card") == "search hit 2" }
      texts = hit.fetch("labels").map { |label| label.fetch("text") }
      date = texts.find { |text| text.include?("394") }
      assert_match(/author's lifetime\z/, date)
      refute(texts.any? { |text| text.include?("composition") })
    end

    def test_a_reconstruction_entry_is_labelled_with_its_proto_language
      cards = rendered
      entry = cards.find { |card| card.fetch("card") == "entry 0" }
      assert_equal "Proto-Semitic", language_labels(entry).first.fetch("text")
      row = cards.find { |card| card.fetch("card") == "overview row 0" }
      assert_equal "Proto-Semitic", language_labels(row).first.fetch("text")
    end

    def test_a_language_nobody_names_is_labelled_by_its_code_never_unknown
      bare = rendered.find { |card| card.fetch("card") == "strip of a bare record" }
      assert_equal(%w[xyz open], bare.fetch("labels").map { |label| label.fetch("text") })
      assert_nil language_labels(bare).first.fetch("fill"), "no family, the neutral fill"
    end

    # The Dictionary screen's grouped overview (the define tool's groups):
    # every language block carries its label, and every sense row names
    # the headword it matched and the dictionary giving it.
    def test_the_grouped_overview_labels_each_language_and_names_each_rows_word
      cards = rendered
      languages = cards.select { |card| card.fetch("card").start_with?("grouped language") }
      refute_empty languages
      languages.each { |card| refute_empty language_labels(card), "#{card.fetch('card')} carries a language label" }
      assert_equal "Proto-Semitic", language_labels(languages.first).first.fetch("text")
      text = cards.find { |card| card.fetch("card") == "grouped overview" }.fetch("text")
      assert_match(/Your word: \*kalb-Proto-Semitic/, text, "a reconstruction keeps its one asterisk")
      assert_match(/dog — \*kalb- · sem-pro-lex/, text, "the sense, its headword, its dictionary")
      refute_match(/\*\*kalb/, text)
      refute_match(/--\w/, text, "no command-line option on the page")
    end

    def test_the_hue_keys_on_the_branch_else_the_family_and_an_isolate_is_neutral
      fills = rendered.to_h { |card| [card.fetch("card"), language_labels(card).first&.fetch("fill")] }

      assert_equal "var(--fam-0)", fills.fetch("latin by branch")
      assert_equal "var(--fam-1)", fills.fetch("greek by branch"), "Greek and Latin part"
      assert_equal "var(--fam-1)", fills.fetch("mycenaean beside greek")
      assert_equal "var(--fam-4)", fills.fetch("hebrew by branch")
      assert_equal "var(--fam-24)", fills.fetch("mayan by family")
      assert_nil fills.fetch("sumerian isolate"), "an isolate takes the neutral fill"
    end
  end
end
