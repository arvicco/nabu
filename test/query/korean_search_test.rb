# frozen_string_literal: true

require "test_helper"

module Query
  # The Korean fold end to end (Normalize's ko/okm/oko rule): the opening of
  # the Hunmin chŏngŭm ŏnhae as ko-wikisource-mk stores it (the 1459 print,
  # verbatim) is found by its vernacular with or without the side-dot tone
  # marks, and by the Chinese phrase the print joins its particle to.
  class KoreanSearchTest < Minitest::Test
    include StoreTestDB

    HUNMIN_OPENING = "世宗御製訓民正音\n國之語音이〮\n나랏〮말〯ᄊᆞ미〮\n異乎中國ᄒᆞ〮야〮"
    URN = "urn:nabu:ko-wikisource-mk:hunmin-jeongeum-eonhae:3"

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(slug: "ko-wikisource-mk", name: "ko-wikisource-mk",
                                          adapter_class: "TestAdapter", license_class: "open")
      document = Nabu::Store::Document.create(source_id: source.id, title: "훈민정음언해", language: "okm",
                                              urn: "urn:nabu:ko-wikisource-mk:hunmin-jeongeum-eonhae",
                                              content_sha256: "x", revision: 1, withdrawn: false)
      Nabu::Store::Passage.create(
        document_id: document.id, urn: URN, sequence: 0, language: "okm", text: HUNMIN_OPENING,
        text_normalized: Nabu::Normalize.passage_form(HUNMIN_OPENING, language: "okm", urn: URN),
        content_sha_raw: "x", revision: 1, withdrawn: false
      )
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def test_the_vernacular_is_found_with_and_without_the_tone_marks
      assert_equal [URN], urns("나랏〮말〯ᄊᆞ미〮"), "as the print writes it"
      assert_equal [URN], urns("나랏말ᄊᆞ미"), "as running text quotes it"
      hit = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run("나랏말ᄊᆞ미").first
      assert_includes hit.snippet, "⟪나랏〮말〯ᄊᆞ미〮⟫", "the snippet marks the word as printed"
      assert_empty hit.elsewhere
    end

    def test_the_chinese_phrase_is_found_apart_from_its_particle
      assert_equal [URN], urns("國之語音")
      assert_equal [URN], urns("異乎中國")
      assert_equal [URN], urns('"國之語音이"'), "the phrase typed as printed"
      assert_equal [URN], urns('"國之語音이〮"'), "and with its dot"
    end

    private

    def urns(query) = Nabu::Query::Search.new(catalog: @catalog, fulltext: @fulltext).run(query).map(&:urn)
  end
end
