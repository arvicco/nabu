# frozen_string_literal: true

require "test_helper"

module Query
  # `list SOURCE --entries --lang X` also lists the source's shelves of
  # X's kin (Query::LanguageKin: the nearest ancestor and the
  # descendants), each such row labelled with the language whose shelf it
  # is, the shelves of X itself first.
  class ListKinTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      source = @catalog[:sources].insert(slug: "gaulish", name: "Gaulish shelves", adapter_class: "Fixture",
                                         license_class: "attribution")
      shelf("a-gaulish", "cel-gau", source, "abalo-" => "apple")
      shelf("z-transalpine", "xtg", source, "alauda" => "crested lark")
    end

    def shelf(slug, language, source, entries)
      dict = @catalog[:dictionaries].insert(source_id: source, slug: slug, title: slug, language: language)
      entries.each do |headword, gloss|
        @catalog[:dictionary_entries].insert(
          dictionary_id: dict, urn: "urn:nabu:dict:#{slug}:#{headword}", entry_id: headword,
          key_raw: headword, headword: headword,
          headword_folded: Nabu::Normalize.search_form(headword, language: language),
          gloss: gloss, body: gloss, content_sha256: "x", revision: 1, withdrawn: false
        )
      end
    end

    def entries(**) = Nabu::Query::List.new(catalog: @catalog).entries("gaulish", **)

    def test_the_languages_own_shelf_first_then_its_parents_labelled
      page = entries(lang: "xtg")
      assert_equal %w[alauda abalo-], page.rows.map(&:headword)
      assert_equal [nil, "from the Gaulish dictionaries — the language Transalpine Gaulish descends from"],
                   page.rows.map(&:kin)
      assert_equal 2, page.total
    end

    def test_with_no_language_nothing_is_kin
      assert(entries.rows.all? { |row| row.kin.nil? })
    end
  end
end
