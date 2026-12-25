# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::DictionaryPointers: a language with no dictionary of its
  # own whose reader is served by one filed under another code
  # (config/dictionary_pointers.yml) — the Ebla glossary, which Oracc tags
  # Early Akkadian, answers an Eblaite reader.
  class DictionaryPointersTest < Minitest::Test
    include StoreTestDB

    EBLA = "oracc-dcclt-ebla-akk-x-earakk"

    def setup
      @catalog = store_test_db
      oracc = Nabu::Store::Source.create(slug: "oracc", name: "Oracc", adapter_class: "TestAdapter",
                                         license_class: "open", enabled: true)
      id = @catalog[:dictionaries].insert(source_id: oracc.id, slug: EBLA, language: "akk-x-earakk",
                                          title: "DCCLT Ebla glossary (akk-x-earakk)")
      2.times do |n|
        @catalog[:dictionary_entries].insert(dictionary_id: id, urn: "urn:e:#{n}", entry_id: "e#{n}",
                                             key_raw: "k", headword: "h", headword_folded: "h",
                                             body: "b", content_sha256: "x")
      end
    end

    def pointers = Nabu::Query::DictionaryPointers.default

    def test_the_project_file_points_eblaite_to_the_ebla_glossary
      pointer = pointers.for("xeb") || flunk("xeb has no pointer")
      assert_equal "Eblaite", pointer.name
      assert_equal [EBLA], pointer.dictionaries
      assert_match(/Early Akkadian \(akk-x-earakk\), as Oracc tags it/, pointer.note)
      assert_nil pointers.for("akk"), "a language with its own shelves carries no pointer"
    end

    def test_targets_are_the_held_dictionaries_with_their_counts
      targets = pointers.targets(@catalog, "xeb")
      assert_equal([[EBLA, "akk-x-earakk", 2]], targets.map { |t| [t.slug, t.language, t.entries] })
    end

    def test_the_reader_line_names_the_dictionary_and_how_to_open_it
      line = pointers.line(@catalog, "xeb")
      assert_includes line, "no Eblaite (xeb) dictionary of its own"
      assert_includes line, "#{EBLA} (2 entries)"
      assert_includes line, "--dictionary #{EBLA}"
    end

    def test_a_target_the_catalog_does_not_hold_says_nothing
      empty = Nabu::Query::DictionaryPointers.new(
        "xeb" => { "name" => "Eblaite", "dictionaries" => ["not-held"], "note" => "n" }
      )
      assert_empty empty.targets(@catalog, "xeb")
      assert_nil empty.line(@catalog, "xeb")
    end

    def test_a_pointer_without_dictionaries_is_a_load_error
      assert_raises(Nabu::ValidationError) { Nabu::Query::DictionaryPointers.new("xeb" => { "note" => "n" }) }
    end
  end
end
