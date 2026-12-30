# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The Vocabulary and Saved sets screens of Nabu Server, drawn by app.js
  # (under the minimal document of test/ui/vocab_harness.js) from the REAL
  # answers of the routes they call — UI::Desk over an in-memory library,
  # and the search tool's sense desk over the DCS fixtures — and the box
  # that saves a set under the command a page showed.
  class VocabScreenTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("vocab_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @dir = Dir.mktmpdir("nabu-vocab-screen")
      source = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "TestAdapter",
                                          license_class: "attribution")
      background = document(source, "urn:d:bg")
      20.times { |i| passage(background, "urn:d:bg:#{i}", i, %w[et sum]) }
      bellum = document(source, "urn:d:bellum")
      3.times { |i| passage(bellum, "urn:d:bellum:#{i + 1}", i, %w[hostis et] + ["rarus#{i}"]) }
      plain = document(source, "urn:d:plain")
      @catalog[:passages].insert(document_id: plain.id, urn: "urn:d:plain:1", sequence: 0, language: "lat",
                                 text: "arma virumque cano", text_normalized: "arma virumque cano",
                                 annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
      verse = document(source, "urn:d:verse")
      4.times { |i| passage(verse, "urn:d:verse:#{i}", i, %W[hwaet we gardena in geardagum#{i}]) }
      @catalog[:urn_notes].insert(urn: "urn:d:bellum:1", note: "Collate first.", topic: "notes", added: "2026-12-01",
                                  tags: JSON.generate(["collation"]), provenance: "local-notes/notes.yml")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      Nabu::SavedSetShelf.new(dir: @dir).write(
        Nabu::Query::SavedSet::Record.new(
          name: "pietas", command: "concord", arguments: [], options: { "lemma" => "pietas", "lang" => "lat" },
          command_line: "nabu concord --lemma pietas --lang lat", saved_on: "2026-12-28", nabu_version: "1.10.0",
          state_id: "abc123", state_since: "2026-12-27", total: 332, addresses: ["urn:d:bellum:1"]
        )
      )
    end

    def teardown
      @fulltext.disconnect
      FileUtils.rm_rf(@dir)
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn.split(":").last, language: "lat",
                                   content_sha256: "x", revision: 1, withdrawn: false)
    end

    def passage(doc, urn, sequence, lemmas)
      text = lemmas.join(" ")
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: urn, sequence: sequence, language: "lat", text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
        annotations_json: JSON.generate({ "tokens" => lemmas.map { |l| { "lemma" => l, "form" => l } } }),
        content_sha_raw: "x", revision: 1, withdrawn: false
      )
    end

    def desk_answer(name, args)
      desk = Nabu::UI::Desk.new(catalog: @catalog, fulltext: @fulltext, sets_dir: @dir)
      result = desk.call(name, args)
      JSON.parse(result.dig(:content, 0, :text))
    end

    # The search tool's sense desk over the real DCS fixtures.
    def sense_answer
      catalog = store_test_db
      map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
      source = Nabu::Store::Source.create(slug: "dcs", name: "DCS", adapter_class: "Nabu::Adapters::Dcs",
                                          license_class: "attribution")
      fixtures = Nabu::TestSupport.fixtures("dcs")
      Nabu::Store::Loader.new(db: catalog, source: source, ledger: nil).load_from(Nabu::Adapters::Dcs.new,
                                                                                  workdir: fixtures)
      Nabu::Store::DictionaryLoader.new(db: catalog, source: source)
                                   .load_from(Nabu::Adapters::DcsLexiconLane.new, workdir: fixtures)
      Nabu::Store::PassageFacetBuilder.rebuild!(catalog: catalog, facet_map: map)
      tools = Nabu::MCP::Tools.new(catalog: catalog, fulltext: nil, facet_map: map)
      JSON.parse(tools.call("nabu_search", { "sense" => "finger" }).dig(:content, 0, :text))
    end

    def drawn
      @drawn ||= begin
        answers = {
          vocab: desk_answer("vocab", { "urn" => "urn:d:bellum" }),
          bare: desk_answer("vocab", { "urn" => "urn:d:plain" }),
          formulas: desk_answer("formulas", { "scope" => "urn:d:verse" }),
          notes: desk_answer("notes", {}),
          sets: desk_answer("sets", {}).fetch("sets"),
          sense: sense_answer
        }
        Dir.mktmpdir("nabu-vocab") do |dir|
          path = File.join(dir, "answers.json")
          File.write(path, JSON.generate(answers))
          out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
          assert status.success?, "the harness ran app.js: #{err}"
          JSON.parse(out)
        end
      end
    end

    def hrefs(part) = part.fetch("links").map { |link| link.fetch("href") }

    def test_a_texts_words_lead_with_the_distinctive_lemma_each_opening_the_lemma_screen
      vocab = drawn.fetch("vocab")

      assert_includes vocab.fetch("captions"), "The most distinctive lemmas: used here far more than in the library"
      assert_match(/hostis/, vocab.fetch("text"))
      assert_match(/Used once: rarus\d, rarus\d, rarus\d/, vocab.fetch("text"))
      assert_includes hrefs(vocab), "#lemma?w=hostis&lang=lat"
      assert_includes hrefs(vocab), "#read?urn=urn%3Ad%3Abellum"
    end

    def test_a_text_without_lemmas_says_so_and_names_the_languages_that_have_them
      bare = drawn.fetch("bare")

      assert_match(/carries no lemmas/, bare.fetch("text"))
      assert_includes hrefs(bare), "#language?code=lat"
    end

    def test_the_formulas_are_listed_with_their_places
      formulas = drawn.fetch("formulas")

      assert_match(/hwaet we gardena in4/, formulas.fetch("text"))
      assert(hrefs(formulas).any? { |href| href.start_with?("#read?urn=urn%3Ad%3Averse%3A") })
    end

    def test_the_notes_open_what_they_are_written_on
      notes = drawn.fetch("notes")

      assert_match(/Collate first\./, notes.fetch("text"))
      assert_match(/collation/, notes.fetch("text"))
      assert_includes hrefs(notes), "#read?urn=urn%3Ad%3Abellum%3A1"
    end

    def test_the_sense_desk_lists_the_sense_and_the_passages_with_their_tokens
      sense = drawn.fetch("sense")

      assert_match(/finger/, sense.fetch("text"))
      assert_match(/Annotated: /, sense.fetch("text"))
      assert(hrefs(sense).any? { |href| href.start_with?("#read?urn=urn%3Anabu%3Adcs%3A") })
    end

    def test_a_saved_set_shows_its_command_and_citation_and_opens_on_its_screen
      card = drawn.fetch("sets").first

      assert_match(/pietas/, card.fetch("text"))
      assert_match(/nabu concord --lemma pietas --lang lat/, card.fetch("text"))
      assert_match(/332 matching passages/, card.fetch("text"))
      assert_match(/Cite: Nabu result set "pietas"/, card.fetch("text"))
      assert_equal "#concord?q=pietas&mode=lemma&lang=lat", card.fetch("open")
    end

    def test_the_tabs_mark_the_one_shown
      assert_equal(["#vocab?mode=text", "#vocab?mode=century", "#vocab?mode=sense", "#vocab?mode=formulas",
                    "#vocab?mode=notes"],
                   hrefs(drawn.fetch("tabs")))
    end

    # The box under a command saves only what Search, Concordance or Lemma
    # asked for, by the request the page made.
    def test_the_save_box_sits_under_a_search_command_only
      save = drawn.fetch("save")

      assert_equal ["save-set"], save.fetch("search").fetch("forms")
      assert_match(/Save as a set/, save.fetch("search").fetch("text"))
      assert save.fetch("define"), "no box under the Dictionary's command"
      assert save.fetch("unasked"), "no box under a command the page did not ask for"
    end
  end
end
