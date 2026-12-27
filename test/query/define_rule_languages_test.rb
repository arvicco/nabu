# frozen_string_literal: true

require "test_helper"

module Query
  # A table of one language answers for that language only: the Sanskrit
  # stem rule and the Sanskrit form table reach Sanskrit shelves, never the
  # same letters in another language (the look-alikes they used to bring:
  # arhat → Slovene and Sumerian arha). The same letters typed as such still
  # answer in every language.
  class DefineRuleLanguagesTest < Minitest::Test
    include StoreTestDB

    # The form table's answer for the forms used here (the lemmas the
    # annotated Sanskrit texts read them as).
    FormTable = Struct.new(:lemmas) do
      def lookup(term) = lemmas.fetch(term.to_s.downcase, []).map { |lemma| Struct.new(:lemma).new(lemma) }
    end
    FORMS = FormTable.new({ "tapasā" => %w[tapas] })

    def setup
      @catalog = store_test_db
      source = @catalog[:sources].insert(slug: "shelves", name: "Shelves", adapter_class: "Fixture",
                                         license_class: "attribution")
      shelf("san-stems", "san", source, "tapas" => "religious austerity", "tapaḥ" => "heat (nominative)")
      shelf("fr-words", "fra", source, "tapas" => "a Spanish appetizer")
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

    def lookup(term, **)
      Nabu::Query::Define.new(catalog: @catalog, lects: nil, lila: nil, verb_lemma: nil, form_tables: nil,
                              form_lemma: FORMS).lookup(term, limit: nil, **)
    end

    def urns(term, **) = lookup(term, **).matches.map { |row| row.fetch(:urn) }.sort

    def test_the_form_table_reaches_sanskrit_shelves_only
      assert_equal ["urn:nabu:dict:san-stems:tapas"], urns("tapasā"),
                   "tapasā → tapas in Sanskrit; the French tapas is not a form of it"
    end

    def test_the_stem_rule_reaches_sanskrit_shelves_only
      assert_equal %w[urn:nabu:dict:san-stems:tapas urn:nabu:dict:san-stems:tapaḥ], urns("tapaḥ")
    end

    def test_the_same_letters_typed_as_such_answer_in_every_language
      assert_includes urns("tapas"), "urn:nabu:dict:fr-words:tapas"
    end

    # The similar-word note names Sanskrit only where Sanskrit answers.
    def test_the_similar_word_note_never_calls_another_languages_word_sanskrit
      groups = Nabu::Query::DefineGroups.new(labels: nil).build(lookup("tapaḥ"))
      similar = groups.words.reject { |word| word.match == "exact" }
      refute_empty similar
      similar.each do |word|
        assert_match(/Sanskrit/, word.rule)
        assert_equal ["san"], word.languages.map(&:language).uniq, word.rule
      end
    end

    # Should a row of another language ever reach a group under a Sanskrit
    # rule, the group's note says only that the letters are the same.
    def test_a_word_with_no_sanskrit_row_is_not_called_the_same_sanskrit_word
      row = { urn: "urn:nabu:dict:fr-words:tapas", dictionary_slug: "fr-words", source_slug: "shelves",
              language: "fra", headword: "tapas", headword_folded: "tapas", gloss: "a Spanish appetizer",
              body: "tapas", match_rule: :stem }
      lookup = Nabu::Query::Define::Lookup.new(entries: [], overview: [], total: 1, capped: {}, matches: [row],
                                               term: "tapaḥ")
      word = Nabu::Query::DefineGroups.new(labels: nil).build(lookup).words.first
      refute_match(/Sanskrit/, word.rule)
      assert_match(/same letters/, word.rule)
    end
  end
end
