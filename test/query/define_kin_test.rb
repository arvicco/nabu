# frozen_string_literal: true

require "test_helper"

module Query
  # A define lookup by language also answers from the nearest ancestor's
  # and the descendants' shelves (Query::LanguageKin), each such answer
  # labelled with the language whose shelf it is, the direct shelf's
  # entries first: `define abalo- --lang xtg` reaches the Gaulish shelf
  # (cel-gau), the language Transalpine Gaulish descends from.
  class DefineKinTest < Minitest::Test
    include StoreTestDB

    PARENT = "from the Gaulish dictionaries — the language Transalpine Gaulish descends from"
    DAUGHTER = "from the Transalpine Gaulish dictionaries — a language descended from Gaulish"

    def setup
      @catalog = store_test_db
      source = @catalog[:sources].insert(slug: "shelves", name: "Shelves", adapter_class: "Fixture",
                                         license_class: "attribution")
      shelf("wiktionary-cel-gau", "cel-gau", source, "abalo-" => "apple", "alauda" => "lark")
      shelf("riig-glossary", "xtg", source, "alauda" => "crested lark")
    end

    def shelf(slug, language, source, entries)
      dict = @catalog[:dictionaries].insert(source_id: source, slug: slug, title: slug, language: language)
      entries.each do |headword, gloss|
        @catalog[:dictionary_entries].insert(
          dictionary_id: dict, urn: "urn:nabu:dict:#{slug}:#{headword}", entry_id: headword,
          key_raw: headword, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: language),
          gloss: gloss, body: "#{headword} — #{gloss}", content_sha256: "x", revision: 1, withdrawn: false
        )
      end
    end

    def define
      Nabu::Query::Define.new(catalog: @catalog, lects: nil, lila: nil, verb_lemma: nil, form_lemma: nil,
                              form_tables: nil)
    end

    def test_the_parents_shelf_answers_a_lookup_by_the_daughter_language_labelled
      results = define.run("abalo-", lang: "xtg")
      assert_equal ["urn:nabu:dict:wiktionary-cel-gau:abalo-"], results.map(&:urn)
      assert_equal PARENT, results.first.kin
    end

    def test_the_direct_shelf_comes_first_and_carries_no_label
      results = define.run("alauda", lang: "xtg")
      assert_equal %w[urn:nabu:dict:riig-glossary:alauda urn:nabu:dict:wiktionary-cel-gau:alauda],
                   results.map(&:urn)
      assert_equal [nil, PARENT], results.map(&:kin)
    end

    def test_the_daughters_shelf_answers_a_lookup_by_the_parent_language
      results = define.run("alauda", lang: "cel-gau")
      assert_equal [nil, DAUGHTER], results.map(&:kin)
    end

    def test_with_no_language_named_nothing_is_kin
      assert(define.run("alauda").all? { |result| result.kin.nil? })
    end

    def test_the_overview_labels_the_kin_language_and_sets_it_after_the_direct_one
      lookup = define.lookup("alauda", lang: "xtg", limit: nil)
      languages = Nabu::Query::DefineGroups.new(labels: nil).build(lookup).words.first.languages
      assert_equal %w[xtg cel-gau], languages.map(&:language)
      assert_equal [nil, PARENT], languages.map(&:kin)
    end

    def test_the_gloss_batch_falls_back_to_kin_labelled
      glosses = define.glosses([["abalo-", "xtg"], ["alauda", "xtg"]])
      assert_equal "apple (#{PARENT})", glosses.fetch(["abalo-", "xtg"])
      assert_equal "crested lark", glosses.fetch(%w[alauda xtg]), "the direct shelf's gloss, unlabelled"
    end
  end
end
