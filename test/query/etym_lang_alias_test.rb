# frozen_string_literal: true

require "test_helper"

module Query
  # The language scope of Nabu::Query::Etym takes a language under any of
  # its codes: Latin typed "la" reaches reflex rows stored as "lat", and
  # "lat" reaches rows stored as "la" — the alias table every other
  # language filter expands through (Query::LanguageAliases). The Descent
  # page and the command line share this one query.
  class EtymLangAliasTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = class_template_db do |db|
        recon = Nabu::Store::Source.create(
          slug: "wiktionary-recon", name: "Wiktionary reconstructions (kaikki.org)",
          adapter_class: "Nabu::Adapters::WiktionaryRecon",
          license: "CC-BY-SA + GFDL", license_class: "attribution"
        )
        Nabu::Store::DictionaryLoader.new(db: db, source: recon)
                                     .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                                workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    def etym(lemma, **)
      Nabu::Query::Etym.new(catalog: @catalog, fulltext: @fulltext, lects: nil).run(lemma, **)
    end

    # A Latin reflex row the walk reaches with no language named.
    def latin_reflex
      @catalog[:dictionary_reflexes].where(language: "lat").order(:id).all.find do |row|
        etym(row.fetch(:word)).any? { |result| result.matched_reflex&.language == "lat" }
      end or flunk("the fixture holds a Latin reflex row the walk reaches")
    end

    def test_a_row_stored_under_lat_is_reached_by_lat_and_by_la
      word = latin_reflex.fetch(:word)

      refute_empty etym(word, lang: "lat"), "the stored code reaches its row"
      refute_empty etym(word, lang: "la"), "Latin typed la reaches a row stored as lat"
    end

    def test_a_row_stored_under_la_is_reached_by_lat
      row = latin_reflex
      @catalog[:dictionary_reflexes].where(id: row.fetch(:id)).update(language: "la")

      refute_empty etym(row.fetch(:word), lang: "lat"), "Latin typed lat reaches a row stored as la"
    end

    def test_another_language_still_scopes_the_match_out
      assert_empty etym(latin_reflex.fetch(:word), lang: "grc")
    end

    # -- the widening lets in more rows, never a different line ------------------

    # An English reflex of a reconstruction shelf (stored "en"), the walk's
    # own answer for it.
    def english_reflex
      @catalog[:dictionary_reflexes].where(language: "en", borrowed: [false, nil]).order(:id).all.find do |row|
        etym(row.fetch(:word), lang: "en").first&.language.to_s.end_with?("-pro")
      end or flunk("the fixture holds an English reflex of a reconstruction")
    end

    # A shelf that is no etymological dictionary carrying the same English
    # word as a reflex: a Swadesh-style word list (stored under "eng", the
    # other code) and another language's dictionary (stored under "en"),
    # both sorting before the reconstruction shelves by slug.
    def shelf_with(slug, language, reflex_language, word)
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                          license_class: "attribution")
      dictionary = @catalog[:dictionaries].insert(source_id: source.id, slug: slug, title: slug, language: language)
      entry = @catalog[:dictionary_entries].insert(
        dictionary_id: dictionary, urn: "urn:nabu:dict:#{slug}:1", entry_id: "1", key_raw: word.upcase,
        headword: word.upcase, headword_folded: word.downcase, body: word, content_sha256: "x"
      )
      @catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry, seq: 0, lang_code: reflex_language,
                                            language: reflex_language, word: word,
                                            word_folded: Nabu::Normalize.query_forms(word).first)
      "urn:nabu:dict:#{slug}:1"
    end

    def test_either_code_answers_the_same_line_the_reconstruction_first
      word = english_reflex.fetch(:word)
      before = etym(word, lang: "en").map(&:urn)
      word_list = shelf_with("aaa-wordlist", "ine", "eng", word)
      other_language = shelf_with("aab-latin", "lat", "en", word)

      by_two = etym(word, lang: "en", limit: 50).map(&:urn)
      by_three = etym(word, lang: "eng", limit: 50).map(&:urn)
      assert_equal by_two, by_three, "either code of English yields the same entries in the same order"
      assert_equal before, by_two.first(before.size), "the reconstruction shelves' line still leads"
      assert_equal [other_language, word_list].sort, by_two.drop(before.size).sort,
                   "a word list and another language's dictionary follow it"
    end
  end
end
