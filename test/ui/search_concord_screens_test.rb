# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"
require "uri"

module UI
  # The Search and Concordance screens (searchScreen, concordScreen in
  # app.js): the part of the library, the lemma, the count and the count by
  # century offered as controls, the concordance's filters beside a lemma,
  # and a click on a result's label as that filter. The pages' script runs
  # under a stand-in for the browser's document (search_screen_harness.js);
  # each call it makes is answered by the REAL route over a seeded library,
  # and the test checks the call the page made as well as what it drew.
  class SearchConcordScreensTest < Minitest::Test
    include StoreTestDB

    Request = Nabu::MCP::HttpTransport::Request
    HARNESS = File.expand_path("search_screen_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    LETTER = "urn:nabu:oracc:letter"
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
    LATER = "urn:cts:latinLit:test.later.perseus-lat2"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      seed
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: LabelRegistry.lects,
                                   lect_override_tiers: { "oracc" => { "akk" => "approximation" } })
      @app = Nabu::UI::App.new(tools: tools, port: 8790)
    end

    def teardown
      @fulltext.disconnect
    end

    def seed
      oracc = source("oracc", "open")
      perseus = source("perseus-latin", "attribution")
      letter = document(oracc, LETTER, "akk", "ana belija qibima")
      @catalog[:document_facets].insert(document_id: letter.id, facet: "lect", value: "akk:ob", raw: "override:oracc")
      @catalog[:document_facets].insert(document_id: letter.id, facet: "kind", value: "letter")
      @catalog[:document_axes].insert(document_id: letter.id, not_before: -1800, not_after: -1750,
                                      date_class: "artifact", axis_source: "test", place_name: "Sippar")
      aeneid = document(perseus, AENEID, "lat", "arma virumque cano")
      @catalog[:document_axes].insert(document_id: aeneid.id, not_before: -29, not_after: -19,
                                      date_class: "composition", axis_source: "test")
      later = document(perseus, LATER, "lat", "arma tenent")
      @catalog[:document_axes].insert(document_id: later.id, not_before: 50, not_after: 150,
                                      date_class: "composition", axis_source: "test")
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

    # The real route's answer to +args+ (the envelope the page reads).
    def answer(route, args)
      request = Request.new(verb: "POST", path: "/api/#{route}", body: JSON.generate(args),
                            headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
      JSON.parse(@app.call(request).body)
    end

    # +scenarios+: name → [address, the calls the page is expected to make
    # in order — { route => arguments }, or [[route, arguments], …] when a
    # route is called twice]. Each expected call is answered by the real
    # route.
    def drawn(scenarios)
      skip "node is not installed" unless system("node", "--version", out: File::NULL, err: File::NULL)
      prepared = scenarios.transform_values do |(address, expected)|
        answers = Hash.new { |hash, route| hash[route] = [] }
        expected.each { |route, args| answers[route] << answer(route, args) }
        { address: address, answers: answers }
      end
      Dir.mktmpdir("nabu-search-screen") do |dir|
        path = File.join(dir, "scenarios.json")
        File.write(path, JSON.generate(prepared))
        out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
        assert status.success?, "the harness ran app.js: #{err}"
        result = JSON.parse(out)
        scenarios.each do |name, (_, expected)|
          calls = result.fetch(name).fetch("calls").map { |call| [call.fetch("route"), call.fetch("body")] }
          assert_equal expected.to_a, calls, "#{name}: the calls the page made"
        end
        result
      end
    end

    def params(href)
      URI.decode_www_form(href.split("?", 2).last.to_s).to_h
    end

    def link(screen, text)
      screen.fetch("links").find { |l| l.fetch("text") == text } or flunk "no link #{text.inspect} on the screen"
    end

    def selected(screen, name)
      screen.fetch("choices").fetch(name).find { |o| o.fetch("selected") }&.fetch("value")
    end

    def test_search_offers_the_part_of_the_library_the_lemma_and_the_counts
      screen = drawn("hits" => ["search?q=virumque&tier=all&lang=lat",
                                { "search" => { "query" => "virumque", "lang" => "lat", "tier" => "all",
                                                "limit" => 20 } }]).fetch("hits")

      assert_equal(["", "print", "all"], screen.fetch("choices").fetch("tier").map { |o| o.fetch("value") })
      assert_equal "all", selected(screen, "tier")
      assert_equal(["", "lemma", "tokens"], screen.fetch("choices").fetch("mode").map { |o| o.fetch("value") })
      assert_equal(["", "count", "century"], screen.fetch("choices").fetch("show").map { |o| o.fetch("value") })
      assert_includes screen.fetch("fields"), "century"
      assert_includes screen.fetch("fields"), "kind"
      assert_includes screen.fetch("text"), "arma virumque cano"
    end

    # The text-quality control on both screens, sent as the tools'
    # `quality`, and the label chip on a result whose text is not edited.
    def test_the_quality_control_and_the_label_chip
      Dir.mktmpdir do |dir|
        path = File.join(dir, "sources.yml")
        File.write(path, <<~YAML)
          oracc:
            adapter: TestAdapter
            text_quality: edited
          perseus-latin:
            adapter: TestAdapter
            text_quality: raw-ocr
        YAML
        tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: LabelRegistry.lects,
                                     registry: Nabu::SourceRegistry.load(path))
        @app = Nabu::UI::App.new(tools: tools, port: 8790)
      end
      out = drawn(
        "labelled" => ["search?q=arma", { "search" => { "query" => "arma", "limit" => 20 } }],
        "kept" => ["search?q=arma&quality=edited", { "search" => { "query" => "arma", "quality" => "edited",
                                                                   "limit" => 20 } }],
        "lines" => ["concord?q=arma&quality=edited", { "concord" => { "query" => "arma", "limit" => 25,
                                                                      "quality" => "edited" } }]
      )
      labelled = out.fetch("labelled")
      assert_equal(["", "edited", "edited,transcribed", "edited,transcribed,corrected-ocr,machine-read"],
                   labelled.fetch("choices").fetch("quality").map { |o| o.fetch("value") })
      assert_includes labelled.fetch("text"), "raw-ocr"
      kept = out.fetch("kept")
      assert_equal "edited", selected(kept, "quality")
      # The real routes answer the choice (a refused argument is no answer).
      assert answer("search", { "query" => "arma", "quality" => "edited", "limit" => 20 }).fetch("ok")
      assert answer("concord", { "query" => "arma", "quality" => "edited", "limit" => 25 }).fetch("ok")
      refute_includes kept.fetch("text"), "arma virumque cano"
      assert_equal "edited", selected(out.fetch("lines"), "quality")
    end

    def test_search_counts_and_counts_by_century
      out = drawn(
        "count" => ["search?q=arma&show=count",
                    { "search" => { "query" => "arma", "count" => true, "limit" => 20 } }],
        "by century" => ["search?q=arma&show=century&lang=lat",
                         { "concord" => { "query" => "arma", "lang" => "lat", "by_century" => true, "limit" => 1 } }],
        "lemma by century" => ["search?q=pietas&mode=lemma&show=century&lang=lat:cla", {}],
        "lemma" => ["search?q=cano&mode=lemma&kind=literary&century=-1",
                    { "search" => { "lemma" => "cano", "kind" => "literary", "century" => -1, "limit" => 20 } }]
      )

      count = out.fetch("count").fetch("text")
      assert_includes count, "2 matching passages"
      assert_includes count, "nabu search arma --count", "the command line's own count"
      refute_includes count, "--limit", "a count has no page size"
      assert_equal({ "q" => "arma" }, params(link(out.fetch("count"), "Read the passages →").fetch("href")))
      century = out.fetch("by century").fetch("text")
      assert_includes century, "Documents holding the words, by century"
      assert_includes century, "1st c. BCE"
      assert_includes century, "2 dated documents hold the words"
      lemma = link(out.fetch("lemma by century"), "pietas →").fetch("href")
      assert_equal "#lemma?w=pietas&lang=lat", lemma, "a lemma's centuries are the Lemma screen's"
    end

    # The UD Gothic fixture treebank, parsed by its own parser, beside the
    # seeded library: the word pattern's ground.
    def seed_gothic
      ud = source("ud", "open")
      urn = "urn:nabu:ud:got-proiel"
      parsed = Nabu::Adapters::ConlluParser.new.parse(
        File.expand_path("../fixtures/ud/gothic-proiel/got_proiel-ud-test-head50.conllu", __dir__),
        urn: urn, language: "got"
      )
      doc = Nabu::Store::Document.create(source_id: ud.id, urn: urn, title: "Gothic Bible", language: "got",
                                         content_sha256: "x", revision: 1)
      parsed.passages.each do |passage|
        Nabu::Store::Passage.create(document_id: doc.id, urn: passage.urn, sequence: passage.sequence,
                                    language: "got", text: passage.text, text_normalized: passage.text_normalized,
                                    annotations_json: JSON.generate(passage.annotations), content_sha_raw: "x",
                                    revision: 1)
      end
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    # A word pattern (the command line's search --tokens) takes the language
    # and the source; each match shows the matched words marked and their
    # analyses; how many counts the matches; without a scope the page asks
    # for one and calls nothing.
    def test_search_takes_a_word_pattern
      seed_gothic
      pattern = '[pos="ADP"] [case="dat" & number="pl"]'
      out = drawn(
        "page" => ["search?q=#{URI.encode_www_form_component(pattern)}&mode=tokens&lang=got&century=4",
                   { "search" => { "tokens" => pattern, "lang" => "got", "limit" => 20 } }],
        "count" => ["search?q=#{URI.encode_www_form_component(pattern)}&mode=tokens&lang=got&show=count",
                    { "search" => { "tokens" => pattern, "lang" => "got", "count" => true } }],
        "no scope" => ["search?q=#{URI.encode_www_form_component(pattern)}&mode=tokens", {}]
      )

      page = out.fetch("page")
      assert_equal "tokens", selected(page, "mode")
      assert_includes page.fetch("text"), "faura liugnapraufetum"
      assert_includes page.fetch("text"), "MATT_7.15 — faura: faura ADP; liugnapraufetum: liugnapraufetus NOUN"
      assert_includes page.fetch("text"), "not applied: century"
      assert_includes page.fetch("text"), "nabu search --tokens"
      assert_includes out.fetch("count").fetch("text"), " matches"
      assert_includes out.fetch("no scope").fetch("text"), "give a language"
    end

    # A click on a hit's language, date, kind or place keeps only the hits
    # that share it; the arrow beside the language and the place opens the
    # card. The other filters of the search stay.
    def test_a_hits_labels_narrow_the_search
      expected = { "search" => { "query" => "belija", "tier" => "all", "limit" => 20 } }
      screen = drawn("letter" => ["search?q=belija&tier=all", expected]).fetch("letter")

      language = params(link(screen, "Old Babylonian Akkadian").fetch("href"))
      assert_equal({ "q" => "belija", "tier" => "all", "lang" => "akk:ob" }, language)
      date = screen.fetch("links").find { |l| l.fetch("text").start_with?("1800") } or flunk "no date link"
      assert_equal "-18", params(date.fetch("href")).fetch("century")
      assert_equal "letter", params(link(screen, "letter").fetch("href")).fetch("kind")
      assert_equal "Sippar", params(link(screen, "Sippar").fetch("href")).fetch("place")
      arrows = screen.fetch("links").select { |l| l.fetch("classes") == "lab-card" }.map { |l| l.fetch("href") }
      assert_equal ["#language?code=akk", "#place?q=Sippar"], arrows
    end

    # A date spanning two centuries narrows by its years, never a century.
    def test_a_date_over_two_centuries_narrows_by_its_years
      screen = drawn("later" => ["search?q=tenent", { "search" => { "query" => "tenent", "limit" => 20 } }])
               .fetch("later")
      date = screen.fetch("links").find { |l| l.fetch("text").start_with?("50") } or flunk "no date link"
      narrowed = params(date.fetch("href"))
      assert_equal %w[50 150], narrowed.values_at("from", "to")
      refute narrowed.key?("century")
    end

    def test_the_concordance_takes_a_lemma_with_its_filters_and_its_lines_narrow
      out = drawn(
        "lemma" => ["concord?q=cano&mode=lemma&lang=lat&source=perseus-latin&century=-1&place=Roma&kind=literary" \
                    "&tier=all",
                    { "concord" => { "lemma" => "cano", "limit" => 25, "lang" => "lat", "source" => "perseus-latin",
                                     "place" => "Roma", "kind" => "literary", "tier" => "all", "century" => -1 } }],
        "lines" => ["concord?q=belija&page=2&sort=right1",
                    { "concord" => { "query" => "belija", "limit" => 25, "offset" => 25, "sort" => "right1" } }],
        "first page" => ["concord?q=belija", { "concord" => { "query" => "belija", "limit" => 25 } }]
      )

      lemma = out.fetch("lemma")
      assert_equal "lemma", selected(lemma, "mode")
      assert_equal "all", selected(lemma, "tier")
      assert_includes lemma.fetch("fields"), "place"
      assert_includes lemma.fetch("fields"), "kind"
      line = out.fetch("first page")
      language = params(link(line, "Old Babylonian Akkadian").fetch("href"))
      assert_equal({ "q" => "belija", "lang" => "akk:ob" }, language, "a narrowed concordance starts at its first page")
    end

    # The source card (Holdings) carries the source's status line from the
    # status route: when it was last read and what the last upstream check
    # found.
    def test_the_source_card_carries_its_status_line
      @catalog[:sources].where(slug: "perseus-latin").update(last_sync_at: Time.utc(2026, 12, 20, 10))
      calls = [["list", { "browse" => "card", "source" => "perseus-latin" }],
               ["status", { "source" => "perseus-latin" }]]
      text = drawn("card" => ["source?slug=perseus-latin", calls]).fetch("card").fetch("text")

      assert_includes text, "Last read from upstream 2026-12-20"
      assert_includes text, "Upstream not checked yet"
    end

    # The People card lists the works the library holds by an author of
    # that name, from the works route.
    def test_the_people_card_lists_the_authors_works
      aeneid = @catalog[:documents].where(urn: AENEID).get(:id)
      @catalog[:document_facets].insert(document_id: aeneid, facet: "author", value: "Vergil")
      Nabu::Store::WorkRegistry.rebuild!(catalog: @catalog,
                                         declared: Nabu::Store::WorkRegistry::Declared.new(holders: []))
      calls = { "entity" => { "name" => "Vergil", "limit" => 30 }, "person" => { "name" => "Vergil", "limit" => 10 },
                "works" => { "author" => "Vergil", "limit" => 20 } }
      screen = drawn("person" => ["entity?name=Vergil", calls]).fetch("person")

      assert_includes screen.fetch("text"), "Works by Vergil held"
      read = screen.fetch("links").find { |l| l.fetch("href").to_s.start_with?("#read?") } or flunk "no Read link"
      assert_equal AENEID, params(read.fetch("href")).fetch("urn"), "a work held once opens in Read"
    end

    # The People screen draws the person records of the name (the person
    # route, `nabu person NAME`): the authority's card with its fields and
    # the texts it cites, a held one opening in Read; and the catalogue's
    # values naming it, each source a link to its card.
    def test_the_people_screen_draws_the_person_records_of_the_name
      @catalog[:document_facets].insert(document_id: @catalog[:documents].where(urn: LETTER).get(:id),
                                        facet: "ruler", value: "Esarhaddon")
      texts = [Nabu::Store::PersonIndex::Text.new(publication: "SAA 16 1", urn: LETTER),
               Nabu::Store::PersonIndex::Text.new(publication: "ABL 1239", urn: nil)]
      person = Nabu::Store::PersonIndex::Person.new(
        authority: "pna", person_id: "Aššur-ahu-iddina_1", name: "Esarhaddon", name_han: nil, birth_year: nil,
        death_year: nil, index_year: nil, dynasty: nil, dynasty_han: nil, female: false,
        name_keys: [Nabu::Pleiades.name_key("Esarhaddon")], texts: texts,
        attributes: { "profession" => "king of Assyria" }
      )
      Nabu::Store::PersonIndex.derive!(@catalog, authority: "pna", persons: [person])
      calls = { "entity" => { "name" => "Esarhaddon", "limit" => 30 },
                "person" => { "name" => "Esarhaddon", "limit" => 10 },
                "works" => { "author" => "Esarhaddon", "limit" => 20 } }
      screen = drawn("records" => ["entity?name=Esarhaddon", calls]).fetch("records")
      text = screen.fetch("text")

      assert_includes text, "Person records of Esarhaddon"
      assert_includes text, "pna:Aššur-ahu-iddina_1"
      assert_includes text, "profession: king of Assyria"
      assert_includes text, "Texts it cites: 2, 1 held"
      assert_includes text, "ABL 1239"
      assert_equal LETTER, params(link(screen, "letter").fetch("href")).fetch("urn"), "a held text opens in Read"
      assert_includes text, "In the catalogue"
      assert_includes screen.fetch("links").map { |l| l.fetch("href") }, "#source?slug=oracc"
      refute_includes text, "People of this name in the held person records", "the records stand in for the short list"
    end

    # The Kinds of text screen (the kind route, `nabu kind census`): every
    # class with its documents and sources, each opening its sources and a
    # search of its texts; a class's sources open their cards.
    def test_the_kinds_screen_draws_the_census_and_a_class
      oracc = @catalog[:sources].where(slug: "oracc").get(:id)
      perseus = @catalog[:sources].where(slug: "perseus-latin").get(:id)
      @catalog[:kind_stats].insert(source_id: oracc, head: "letter", documents: 1)
      @catalog[:kind_stats].insert(source_id: perseus, head: "literary/narrative", documents: 2)
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      out = drawn("census" => ["kinds", { "kind" => {} }],
                  "class" => ["kinds?class=letter", { "kind" => { "class" => "letter" } }])
      census = out.fetch("census")
      hrefs = census.fetch("links").map { |l| l.fetch("href") }

      assert_includes census.fetch("text"), "Kinds of text"
      assert_includes hrefs, "#kinds?class=letter"
      assert_includes hrefs, "#search?kind=letter"
      klass = out.fetch("class")

      assert_includes klass.fetch("text"), "Kind: letter"
      assert_includes klass.fetch("links").map { |l| l.fetch("href") }, "#source?slug=oracc"
    end

    # A document dated across more than two centuries is counted in none:
    # both tables by century close on its row, as the Statistics screen's
    # does, and say why.
    def test_the_tables_by_century_draw_the_row_not_placed
      perseus = Nabu::Store::Source.first(slug: "perseus-latin")
      wide = document(perseus, "urn:nabu:perseus-latin:wide", "lat", "arma per saecula")
      @catalog[:document_axes].insert(document_id: wide.id, not_before: -100, not_after: 300,
                                      date_class: "composition", axis_source: "test")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      out = drawn("search" => ["search?q=arma&show=century&lang=lat",
                               { "concord" => { "query" => "arma", "lang" => "lat", "by_century" => true,
                                                "limit" => 1 } }],
                  "vocab" => ["vocab?mode=century&q=arma&lang=lat",
                              { "dated" => { "lang" => "lat", "query" => "arma" } }])

      %w[search vocab].each do |screen|
        text = out.fetch(screen).fetch("text")
        assert_includes text, "not placed in a century", "#{screen}: the row of documents counted in no century"
        assert_includes text, "Not placed in a century: a range over two centuries", "#{screen}: and why"
      end
    end

    # The Vocabulary screen's By century tab: `nabu vocab --by-century`
    # through the dated route, the dated library with no word, a word
    # across it with one; the command shown is the vocabulary command's.
    def test_the_vocabulary_screen_counts_by_century
      out = drawn("dated" => ["vocab?mode=century&go=1", { "dated" => {} }],
                  "word" => ["vocab?mode=century&q=arma&lang=lat&license=attribution",
                             { "dated" => { "lang" => "lat", "license" => "attribution", "query" => "arma" } }],
                  "empty" => ["vocab?mode=century", {}])

      assert_includes out.fetch("dated").fetch("text"), "Dated documents, by century"
      assert_includes out.fetch("dated").fetch("text"), "nabu vocab --by-century"
      word = out.fetch("word").fetch("text")

      assert_includes word, "Documents holding arma, by century"
      assert_includes word, "nabu vocab arma --by-century --lang lat --license attribution"
      assert_includes out.fetch("word").fetch("fields"), "license"
      assert_includes out.fetch("empty").fetch("text"), "Press Count with the box empty"
    end
  end
end
