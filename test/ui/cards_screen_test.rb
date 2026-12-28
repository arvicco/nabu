# frozen_string_literal: true

require "test_helper"
require "json"
require "open3"
require "tmpdir"

module UI
  # The card screens of Nabu Server — a place, a name's passages, a
  # language, a source and the holdings — drawn by app.js (under the
  # minimal document of test/ui/cards_harness.js) from the REAL answers of
  # the tools the routes call, and the links that join them to the other
  # screens: a place card into Search kept to the place, a language card
  # into Search and Dictionary kept to the language and to each stage, a
  # source card's languages into their cards, and on Read the findspot,
  # the language and the source into theirs.
  class CardsScreenTest < Minitest::Test
    include StoreTestDB

    HARNESS = File.expand_path("cards_harness.js", __dir__)
    APP_JS = File.join(Nabu::UI::App::PUBLIC_DIR, "app.js")
    STONE = "urn:nabu:isicily:ISic000001"
    Request = Nabu::MCP::HttpTransport::Request

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      isicily = Nabu::Store::Source.create(slug: "isicily", name: "I.Sicily", adapter_class: "TestAdapter",
                                           license_class: "attribution", enabled: true)
      stone = document(isicily, STONE, "lat", "Dis manibus Croeso sacrum")
      place = JSON.generate({ "place" => { "pleiades" => "462281" } })
      @catalog[:documents].where(id: stone).update(metadata_json: place)
      @catalog[:document_axes].insert(document_id: stone, not_before: 101, not_after: 250, precision: "range",
                                      axis_source: "isicily")
      texts = Nabu::Store::Source.create(slug: "texts", name: "Texts", adapter_class: "TestAdapter",
                                         license_class: "open", enabled: true)
      document(texts, "urn:nabu:texts:lat:1", "lat", "Croesus rex Lydorum")
      document(texts, "urn:nabu:texts:lamed:1", "la-med", "Croesus in chronicis")
      document(texts, "urn:nabu:texts:grc:1", "grc", "Κροῖσος")
      Nabu::Store::SourceStats.derive!(@catalog, note: "test")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      lilybaeum = Nabu::Pleiades.from_entries([{ "id" => "462281", "title" => "Lilybaeum",
                                                 "reprPoint" => [12.43, 37.80], "placeTypes" => ["settlement"],
                                                 "names" => [] }])
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, pleiades: lilybaeum,
                                    lects: Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects")))
    end

    def teardown
      @fulltext.disconnect
    end

    def document(source, urn, language, text)
      id = @catalog[:documents].insert(source_id: source.id, urn: urn, title: urn.split(":").last, language: language,
                                       content_sha256: "x", revision: 1, withdrawn: false)
      @catalog[:passages].insert(document_id: id, urn: "#{urn}:1", sequence: 0, language: language, text: text,
                                 text_normalized: Nabu::Normalize.search_form(text, language: language),
                                 annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
      id
    end

    def answer(tool, args)
      result = @tools.call(tool, args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def drawn
      @drawn ||= begin
        answers = {
          place: answer("nabu_place", { "query" => "462281" }).fetch("cards").first,
          entity: answer("nabu_entity", { "name" => "Croesus" }),
          language: answer("nabu_language", { "code" => "lat" }),
          source: answer("nabu_list", { "browse" => "card", "source" => "texts" }),
          holdings: answer("nabu_list", { "browse" => "sources" }).fetch("rows"),
          panel: answer("nabu_show", { "urn" => "#{STONE}:1" })
        }
        Dir.mktmpdir("nabu-cards") do |dir|
          path = File.join(dir, "answers.json")
          File.write(path, JSON.generate(answers))
          out, err, status = Open3.capture3("node", HARNESS, APP_JS, path)
          assert status.success?, "the harness ran app.js: #{err}"
          JSON.parse(out)
        end
      end
    end

    def hrefs(card) = drawn.fetch(card).fetch("links").map { |link| link.fetch("href") }

    def test_the_place_card_counts_by_source_and_century_and_searches_the_place
      place = drawn.fetch("place")

      assert_includes place.fetch("text"), "Lilybaeum"
      assert_includes place.fetch("text"), "pleiades:462281"
      assert_includes place.fetch("captions"), "Documents by century (each at its earliest date)"
      assert_includes place.fetch("text"), "2nd c. CE1"
      assert_includes hrefs("place"), "#search?place=pleiades%3A462281"
      assert_includes hrefs("place"), "#source?slug=isicily"
    end

    def test_the_name_card_counts_and_opens_each_passage
      entity = drawn.fetch("entity")

      assert_match(/\d+ passages in \d+ documents/, entity.fetch("text"))
      assert_includes hrefs("entity"), "#read?urn=#{CGI.escape('urn:nabu:texts:lat:1:1')}"
      assert_includes hrefs("entity"), "#source?slug=texts"
    end

    def test_the_language_card_links_its_descent_stages_search_and_dictionary
      language = drawn.fetch("language")

      assert_includes language.fetch("text"), "Latin"
      assert_includes language.fetch("captions"),
                      "Stages, oldest first, with their dates and the documents filed under each"
      assert_includes language.fetch("text"), "Medieval Latin600 CE – 1350 CE1"
      %w[#language?code=itc%3Apro #search?lang=lat #define?lang=lat #search?lang=lat%3Amed].each do |href|
        assert_includes hrefs("language"), href
      end
    end

    def test_the_source_card_names_its_languages_and_links_their_cards
      source = drawn.fetch("source")

      assert_includes source.fetch("text"), "3 documents"
      assert_includes hrefs("source"), "#language?code=lat"
    end

    def test_the_holdings_list_opens_each_source_card
      rows = drawn.fetch("holdings")

      assert(rows.any? { |row| row.fetch("links").any? { |link| link["href"] == "#source?slug=texts" } })
    end

    def test_read_links_the_findspot_the_language_and_the_source_to_their_cards
      assert_includes hrefs("panel"), "#place?q=462281"
      assert_includes hrefs("panel"), "#language?code=lat"
      assert_includes hrefs("panel"), "#source?slug=isicily"
    end

    def test_a_language_label_opens_the_language_card
      label = drawn.fetch("entity").fetch("links").find { |link| link["classes"].to_s.include?("lab lang") }

      refute_nil label, "the label strip's language label is a link"
      assert_match(/\A#language\?code=/, label.fetch("href"))
    end

    # -- the routes -------------------------------------------------------------------

    def post(path, payload)
      Request.new(verb: "POST", path: path, body: JSON.generate(payload),
                  headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
    end

    def test_the_card_routes_call_their_tools_with_the_readers_words_only
      app = Nabu::UI::App.new(tools: @tools, port: 8790)
      {
        "/api/place" => { "query" => "462281" },
        "/api/entity" => { "name" => "Croesus", "also" => ["Κροῖσος"] },
        "/api/language" => { "code" => "lat" },
        "/api/list" => { "browse" => "sources" }
      }.each do |path, args|
        body = JSON.parse(app.call(post(path, args)).body)

        assert body.fetch("ok"), "#{path}: #{body}"
        assert_match(/\Anabu /, body.dig("data", "command"), "#{path} carries its command")
      end
      refused = app.call(post("/api/language", { "code" => "lat", "include_restricted" => true }))

      assert_equal 400, refused.status
    end
  end
end
