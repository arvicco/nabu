# frozen_string_literal: true

require "test_helper"
require "json"

module MCP
  # nabu_entity — the assistant's half of `nabu entity NAME`: every passage
  # naming a person across the name's forms (Query::NameForms), the exact
  # total, the lanes, what the answer covers and cannot, and the
  # restricted-exclusion gate.
  class ToolsEntityTest < Minitest::Test
    include StoreTestDB

    HERODOTUS = "urn:cts:greekLit:tlg0016.tlg001.perseus-grc2"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      perseus = source("perseus-greek", "open")
      glaux = source("glaux", "open")
      english = source("perseus-english", "open")
      private_source = source("adhoc", "research_private")
      herodotus = document(perseus, HERODOTUS)
      passage(herodotus, 1, "πρὸ δὲ τῆς Κροίσου ἀρχῆς")
      passage(herodotus, 2, "Κῦρος δὲ ἐστρατεύετο")
      lemmatized = document(glaux, "urn:nabu:glaux:0016-001")
      passage(lemmatized, 1, "ὦ Κροῖσε", tokens: [%w[Κροῖσος Κροῖσε]])
      passage(lemmatized, 2, "τῆς Κροίσου ἀρχῆς", tokens: [%w[Κροῖσος Κροίσου]])
      passage(document(english, "urn:cts:greekLit:tlg0016.tlg001.perseus-eng2"), 1,
              "Croesus was a Lydian by birth", language: "en")
      passage(document(private_source, "urn:x:adhoc"), 1, "Κροῖσος βασιλεύς")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def source(slug, license_class)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: license_class)
    end

    def document(source, urn)
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: "Histories", language: "grc",
                                   content_sha256: "x", revision: 1)
    end

    def passage(document, sequence, text, tokens: [], language: "grc")
      Nabu::Store::Passage.create(
        document_id: document.id, urn: "#{document.urn}:#{sequence}", sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: JSON.generate("tokens" => tokens.map { |lemma, form| { "lemma" => lemma, "form" => form } }),
        content_sha_raw: "x", revision: 1
      )
    end

    def call(arguments)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext).call("nabu_entity", arguments)
    end

    def payload(arguments)
      result = call(arguments)
      refute result[:isError], result[:content].first[:text]
      JSON.parse(result[:content].first[:text])
    end

    def test_a_greek_name_answers_by_lemma_and_form_with_an_exact_total
      body = payload("name" => "Κροῖσος")

      assert_equal 3, body["total"], "two lemmatized passages + the unlemmatized Herodotus genitive"
      assert_equal 1, body["withheld"], "the research_private passage is withheld and counted apart"
      assert_equal 2, body.dig("lanes", "lemma")
      assert_includes body["forms"], "κροισου"
      assert_match(/form no lemma layer attests/, body["cannot_cover"])
      assert_includes body["documents"].map { |doc| doc["urn"] }, HERODOTUS
      assert(body["documents"].all? { |doc| doc["other_documents"].zero? }, "no copies folded: each its own")
      assert_nil body["texts_total"], "the texts are counted only when the copies are folded"
      hit = body["passages"].find { |row| row["urn"] == "#{HERODOTUS}:1" }
      assert_equal %w[form], hit["lanes"]
      assert_equal "open", hit["license_class"]
      assert_equal "perseus-greek", hit["source"]
    end

    def test_also_unions_the_name_in_another_language
      body = payload("name" => "Κροῖσος", "also" => ["croesus"])

      assert_equal 4, body["total"]
      assert_includes body["passages"].map { |row| row["urn"] }, "urn:cts:greekLit:tlg0016.tlg001.perseus-eng2:1"
    end

    # The people the held person data names so, with their life dates
    # (the person index, as `nabu person` reads it): only those whose data
    # carries a year; a namesake without one adds nothing.
    def test_the_people_so_named_come_with_their_life_dates
      person = lambda do |id, name, birth, death|
        Nabu::Store::PersonIndex::Person.new(
          authority: "aozora", person_id: id, name: name, name_han: nil, birth_year: birth, death_year: death,
          index_year: nil, dynasty: nil, dynasty_han: nil, female: false, name_keys: [Nabu::Pleiades.name_key(name)]
        )
      end
      Nabu::Store::PersonIndex.derive!(@catalog, authority: "aozora",
                                                 persons: [person.call("000001", "Croesus", -595, -546),
                                                           person.call("000002", "Croesus", nil, nil)])
      body = payload("name" => "Κροῖσος", "also" => ["Croesus"])
      assert_equal [{ "name" => "Croesus", "authority" => "aozora", "person_id" => "000001",
                      "birth_year" => -595, "death_year" => -546 }], body["people"]
      refute payload("name" => "Κροῖσος").key?("people"), "no held person of that name: the key is absent"
    end

    def test_include_restricted_serves_the_withheld_passage
      body = payload("name" => "Κροῖσος", "include_restricted" => true)

      assert_equal 4, body["total"]
      assert_equal 0, body["withheld"]
    end

    def test_a_key_or_a_short_substring_is_refused_with_the_cli_desk_named
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("name" => "tgn,7002681") }
      assert_match(/nabu entity/, error.message)
    end

    def test_an_unknown_source_is_refused
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { call("name" => "Κροῖσος", "source" => "nope") }
    end

    def test_no_corpus_is_a_state_note
      result = Nabu::MCP::Tools.new(catalog: nil, fulltext: nil).call("nabu_entity", "name" => "Κροῖσος")
      refute result[:isError]
      assert_match(/no corpus/, result[:content].first[:text])
    end
  end
end
