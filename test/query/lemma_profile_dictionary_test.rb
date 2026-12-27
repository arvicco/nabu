# frozen_string_literal: true

require "test_helper"

module Query
  # The lemma card's dictionary line beyond the headword match: the kin
  # shelves of the language asked for (Query::LanguageKin), labelled.
  class LemmaProfileDictionaryTest < Minitest::Test
    include StoreTestDB

    # The TAMILEX lexicon's entry (y)ākkai[DEDR5149] as the live shelf
    # stores it, its listed forms cut to the first three.
    YAKKAI = {
      "dedr" => [5149], "grammar" => ["n."], "reference" => "DEDR5149",
      "forms" => [{ "form" => "yākkaikku", "grammar" => ["dat."] }, { "form" => "yā", "grammar" => ["v.11."] },
                  { "form" => "yākka", "grammar" => ["inf."] }]
    }.freeze

    def setup
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(slug: "shelves", name: "s", adapter_class: "X", license_class: "open")
    end

    def entry(slug, language, headword, gloss, annotations: nil)
      dict = @catalog[:dictionaries].where(slug: slug).get(:id) ||
             @catalog[:dictionaries].insert(source_id: @source.id, slug: slug, title: slug, language: language)
      @catalog[:dictionary_entries].insert(
        dictionary_id: dict, urn: "urn:nabu:dict:#{slug}:#{headword}", entry_id: headword, key_raw: headword,
        headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
        gloss: gloss, body: gloss, content_sha256: "x", revision: 1, withdrawn: false,
        annotations_json: annotations && JSON.generate(annotations)
      )
    end

    def attested(lemma, language)
      @catalog[:lemma_rollup].insert(lemma: Nabu::Normalize.search_form(lemma, language: language),
                                     language: language, century: nil, basis: nil, stage: nil, grade: "gold",
                                     source_id: @source.id, occurrences: 1, documents: 1, tokens: nil)
    end

    def profile(form, language: nil) = Nabu::Query::LemmaProfile.new(catalog: @catalog).run(form, language: language)

    def test_the_kin_shelf_answers_labelled_after_the_direct_one
      attested("alauda", "xtg")
      entry("riig-glossary", "xtg", "alauda", "crested lark")
      entry("wiktionary-cel-gau", "cel-gau", "alauda", "lark")
      links = profile("alauda", language: "xtg").dictionary
      assert_equal %w[riig-glossary wiktionary-cel-gau], links.map(&:slug)
      assert_equal [nil, "from the Gaulish dictionaries — the language Transalpine Gaulish descends from"],
                   links.map(&:note)
    end
  end
end
