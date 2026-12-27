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
  end
end
