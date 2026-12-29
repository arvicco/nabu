# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_person: the `nabu person NAME|REF` card as a record — the derived
  # person index's cards (here a PNA person with two texts, one held) and
  # the catalogue values naming the person (document facets). The names
  # are PNA's and the Oracc catalogue's own.
  class ToolsPersonTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @oracc = Nabu::Store::Source.create(slug: "oracc", name: "ORACC", adapter_class: "T",
                                          license_class: "attribution")
      @private = Nabu::Store::Source.create(slug: "private", name: "Private", adapter_class: "T",
                                            license_class: "research_private")
      @letter = document(@oracc, "urn:nabu:oracc:saao:P313427", facets: { "ruler" => "Esarhaddon" })
      document(@oracc, "urn:nabu:oracc:saao:P313428", facets: { "ruler" => "Esarhaddon" })
      document(@private, "urn:nabu:private:1")
      texts = [Nabu::Store::PersonIndex::Text.new(publication: "SAA 16 1", urn: "urn:nabu:oracc:saao:P313427"),
               Nabu::Store::PersonIndex::Text.new(publication: "SAA 16 2", urn: "urn:nabu:private:1"),
               Nabu::Store::PersonIndex::Text.new(publication: "ABL 1239", urn: nil)]
      person = Nabu::Store::PersonIndex::Person.new(
        authority: "pna", person_id: "Aššur-ahu-iddina_1", name: "Esarhaddon", name_han: nil, birth_year: nil,
        death_year: nil, index_year: nil, dynasty: nil, dynasty_han: nil, female: false,
        name_keys: [Nabu::Pleiades.name_key("Esarhaddon")], texts: texts,
        attributes: { "profession" => "king of Assyria" }
      )
      Nabu::Store::PersonIndex.derive!(@catalog, authority: "pna", persons: [person])
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil)
    end

    def document(source, urn, facets: {})
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn.split(":").last,
                                         language: "akk", content_sha256: "x", revision: 1, withdrawn: false)
      facets.each { |facet, value| @catalog[:document_facets].insert(document_id: doc.id, facet: facet, value: value) }
      doc
    end

    def call(args)
      result = @tools.call("nabu_person", args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def test_a_ref_gives_the_card_with_its_texts_and_their_licences
      card = call({ "name" => "pna:Aššur-ahu-iddina_1" })

      assert_equal "person", card["type"]
      assert_equal 1, card["total"]
      person = card["cards"].first

      assert_equal "pna:Aššur-ahu-iddina_1", person["ref"]
      assert_equal "Esarhaddon", person["name"]
      assert_equal({ "profession" => "king of Assyria" }, person["attributes"])
      assert_equal 3, person["texts_total"]
      assert_equal 2, person["texts_held"]
      held = person["texts"].first

      assert_equal "urn:nabu:oracc:saao:P313427", held["urn"]
      assert_equal "attribution", held["license_class"]
      assert_equal "oracc", held["source"]
      assert_equal({ "publication" => "ABL 1239" }, person["texts"].last)
      assert_equal "nabu person pna:Aššur-ahu-iddina_1", card["command"]
    end

    # Syriaca's Ephrem cites 245 texts in the authority's order, the
    # held Hymns on Nisibis at position 133: the card lists the texts a
    # reader can open first, then the rest, each part in the authority's
    # order — and the counts stay the whole list's.
    def test_the_held_texts_are_listed_first
      texts = Array.new(11) { |i| Nabu::Store::PersonIndex::Text.new(publication: "Mēmrā #{i}", urn: nil) }
      texts << Nabu::Store::PersonIndex::Text.new(publication: "Hymn 1 on Nisibis", urn: "urn:nabu:oracc:saao:P313428")
      person = Nabu::Store::PersonIndex::Person.new(
        authority: "syriaca", person_id: "13", name: "Ephrem", name_han: nil, birth_year: nil,
        death_year: 373, index_year: nil, dynasty: nil, dynasty_han: nil, female: false,
        name_keys: [Nabu::Pleiades.name_key("Ephrem")], texts: texts
      )
      Nabu::Store::PersonIndex.derive!(@catalog, authority: "syriaca", persons: [person])
      card = call({ "name" => "syriaca:13" })["cards"].first

      assert_equal 12, card["texts_total"]
      assert_equal 1, card["texts_held"]
      assert_equal "Hymn 1 on Nisibis", card["texts"].first["publication"]
      assert_equal "urn:nabu:oracc:saao:P313428", card["texts"].first["urn"]
      assert_equal(["Mēmrā 0", "Mēmrā 8"], [card["texts"][1], card["texts"].last].map { |text| text["publication"] })
    end

    def test_a_restricted_text_is_named_as_withheld
      texts = call({ "name" => "pna:Aššur-ahu-iddina_1" })["cards"].first["texts"]

      assert_equal({ "publication" => "SAA 16 2", "withheld" => "research_private" }, texts[1])
      opened = call({ "name" => "pna:Aššur-ahu-iddina_1", "include_restricted" => true })["cards"].first["texts"]

      assert_equal "urn:nabu:private:1", opened[1]["urn"]
    end

    def test_a_name_lists_the_catalogue_values_naming_it
      record = call({ "name" => "Esarhaddon" })

      assert_equal(["Esarhaddon"], record["cards"].map { |card| card["name"] })
      mention = record["mentions"].first

      assert_equal "ruler", mention["facet"]
      assert_equal [{ "source" => "oracc", "documents" => 2 }], mention["sources"]
    end

    def test_no_such_person_is_said_in_words
      text = call({ "name" => "Nabonidus" })

      assert_match(/no person named "Nabonidus"/, text)
    end

    def test_a_name_is_asked
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { @tools.call("nabu_person", {}) }
      error = assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_person", { "name" => "mine kanripo" })
      end
      assert_match(/command line/, error.message)
    end
  end
end
