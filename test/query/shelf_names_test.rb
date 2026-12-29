# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Query
  # Nabu::Query::ShelfNames: the names a reader types for a shelf — a
  # source slug, a dictionary slug, either up to case/accents/punctuation,
  # or a declared alias (config/dictionary_aliases.yml) — resolved to the
  # catalog's (source, dictionary) pair; an unknown name is answered with
  # its three nearest real names, never the whole library.
  class ShelfNamesTest < Minitest::Test
    include StoreTestDB

    ALIASES = { "L&S" => "lewis-short", "Liddell-Scott" => "lsj", "Gone" => "not-held" }.freeze

    def setup
      @catalog = store_test_db
      lexica = make_source("lexica")
      make_dictionary(lexica, "lsj", title: "A Greek-English Lexicon (Liddell-Scott-Jones)")
      make_dictionary(lexica, "lewis-short", title: "A Latin Dictionary (Lewis & Short)")
      bailly = make_source("bailly")
      make_dictionary(bailly, "bailly")
      pdl = make_source("pdlrefwk")
      make_dictionary(pdl, "middle-liddell")
      make_source("perseus")
      make_source("papyri")
    end

    def make_source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                 license_class: "open", enabled: true)
    end

    def make_dictionary(source, slug, title: slug)
      @catalog[:dictionaries].insert(source_id: source.id, slug: slug, title: title, language: "grc")
    end

    def names(aliases: ALIASES)
      Nabu::Query::ShelfNames.new(catalog: @catalog, aliases: Nabu::Query::ShelfNames.alias_table(aliases),
                                  overrides: {})
    end

    # -- resolution -----------------------------------------------------------

    def test_a_source_slug_resolves_to_itself
      found = names.resolve("perseus")
      assert_equal ["perseus", nil], [found.source, found.dictionary]
    end

    def test_a_dictionary_slug_resolves_to_its_source_and_itself
      found = names.resolve("lsj")
      assert_equal %w[lexica lsj], [found.source, found.dictionary]
      assert_equal "A Greek-English Lexicon (Liddell-Scott-Jones)", found.title
    end

    def test_case_accents_and_punctuation_fold
      assert_equal "lsj", names.resolve("LSJ").dictionary
      assert_equal "lewis-short", names.resolve("Lewis & Short").dictionary
      assert_equal "middle-liddell", names.resolve("Middle Liddell").dictionary
      assert_equal "perseus", names.resolve(" Perseus ").source
    end

    def test_a_declared_alias_resolves_to_its_target
      found = names.resolve("L&S")
      assert_equal %w[lexica lewis-short], [found.source, found.dictionary]
      assert_equal "lsj", names.resolve("liddell scott").dictionary
    end

    def test_an_alias_whose_target_is_not_held_resolves_to_nothing
      assert_nil names.resolve("Gone")
    end

    def test_a_source_and_its_own_same_named_dictionary_resolve_as_the_source
      found = names.resolve("BAILLY")
      assert_equal ["bailly", nil], [found.source, found.dictionary]
    end

    def test_an_unknown_or_blank_name_resolves_to_nothing
      assert_nil names.resolve("nope")
      assert_nil names.resolve("  ")
    end

    # -- overrides: a name that should win over a held name it folds to ---------

    def test_a_declared_override_wins_over_the_held_name_it_folds_to
      pdl = Nabu::Store::Source.find(slug: "pdlrefwk")
      make_dictionary(pdl, "bdb", title: "Brown-Driver-Briggs (outline)")
      make_dictionary(pdl, "bdb-full", title: "Brown-Driver-Briggs Hebrew and English Lexicon")
      plain = names
      assert_equal "bdb", plain.resolve("BDB").dictionary, "without the override the folded name wins"

      overridden = Nabu::Query::ShelfNames.new(
        catalog: @catalog, aliases: Nabu::Query::ShelfNames.alias_table(ALIASES),
        overrides: Nabu::Query::ShelfNames.alias_table({ "BDB" => "bdb-full" })
      )
      assert_equal "bdb-full", overridden.resolve("BDB").dictionary
      assert_equal "bdb-full", overridden.resolve("B.D.B.").dictionary
      assert_equal "bdb", overridden.resolve("bdb").dictionary,
                   "the exact slug of the entry urns still names the outline"
    end

    def test_an_override_whose_target_is_not_held_falls_back_to_the_held_name
      pdl = Nabu::Store::Source.find(slug: "pdlrefwk")
      make_dictionary(pdl, "bdb", title: "Brown-Driver-Briggs (outline)")
      overridden = Nabu::Query::ShelfNames.new(
        catalog: @catalog, aliases: {}, overrides: Nabu::Query::ShelfNames.alias_table({ "BDB" => "bdb-full" })
      )
      assert_equal "bdb", overridden.resolve("BDB").dictionary
    end

    def test_the_project_override_sends_bdb_to_the_full_lexicon
      overrides = Nabu::Query::ShelfNames.load_overrides
      assert_equal "bdb-full", overrides.fetch(Nabu::Query::ShelfNames.fold("BDB"))
      assert_empty overrides.keys & Nabu::Query::ShelfNames.load_aliases.keys,
                   "a name is an alias or an override, not both"
    end

    # -- the unknown-name answer ----------------------------------------------

    def test_nearest_names_are_real_names_closest_first
      nearest = names.nearest("liddel")
      assert_equal 3, nearest.size
      assert_equal %w[lsj middle-liddell], nearest.first(2), "a prefix of a name beats a name containing it"
      assert_equal "papyri", names.nearest("papyrus").first
    end

    def test_nearest_can_be_limited_to_sources
      nearest = names.nearest("lsjj", kinds: [:source])
      refute_includes nearest, "lsj", "a source-only surface suggests sources only"
      assert_equal 3, nearest.size
    end

    def test_the_unknown_message_names_three_nearest_and_stays_short
      message = names.unknown_message("lexicaa")
      assert_match(/\Aunknown source "lexicaa" — nearest: lexica, /, message)
      assert_equal 3, message[/nearest: ([^(]+)/, 1].split(", ").size
      assert_match(/nabu list names all 5 sources/, message)
      assert_operator message.length, :<, 200
    end

    def test_scope_slug_is_the_name_a_dictionary_filter_takes
      assert_equal "lsj", names.scope_slug!("LSJ")
      assert_equal "lexica", names.scope_slug!("Lexica")
      error = assert_raises(Nabu::ValidationError) { names.scope_slug!("lsjx") }
      assert_match(/\Aunknown dictionary "lsjx" — nearest: lsj, /, error.message)
    end

    # -- the alias table --------------------------------------------------------

    def test_the_project_alias_file_loads_and_every_line_folds_to_a_distinct_key
      table = Nabu::Query::ShelfNames.load_aliases
      raw = YAML.safe_load_file(Nabu::Query::ShelfNames::DEFAULT_ALIASES_PATH).fetch("aliases")
      assert_equal raw.size, table.size, "no two aliases fold to one key"
      assert_equal "lewis-short", table.fetch(Nabu::Query::ShelfNames.fold("L&S"))
      assert_equal "lsj", table.fetch(Nabu::Query::ShelfNames.fold("Liddell-Scott-Jones"))
    end

    def test_an_alias_without_a_target_is_a_load_error
      Dir.mktmpdir do |dir|
        path = File.join(dir, "aliases.yml")
        File.write(path, "aliases:\n  \"L&S\": \n")
        assert_raises(Nabu::ValidationError) { Nabu::Query::ShelfNames.load_aliases(path) }
      end
    end

    def test_two_aliases_folding_to_one_key_are_a_load_error
      assert_raises(Nabu::ValidationError) do
        Nabu::Query::ShelfNames.alias_table({ "L&S" => "lewis-short", "LS" => "lsj" })
      end
    end
  end
end
