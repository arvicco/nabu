# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_vocab: the `nabu vocab` answers as records — a lemmatized text's
  # profile (distinctive lemmas against the library, hapax), a Han-script
  # document's character profile, and the dated library by century, with
  # the text's licence on every profile and restricted texts withheld.
  # The same rig as test/query/vocab_test.rb: a real index rebuilt over
  # an in-memory catalogue.
  class ToolsVocabTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @proiel = Nabu::Store::Source.create(slug: "proiel", name: "PROIEL", adapter_class: "T", license_class: "nc")
      @private = Nabu::Store::Source.create(slug: "private", name: "Private", adapter_class: "T",
                                            license_class: "research_private")
      background = document(@proiel, "urn:d:bg")
      20.times { |i| passage(background, "urn:d:bg:#{i}", i, %w[et sum]) }
      bellum = document(@proiel, "urn:d:lat", dated: [-50, -50])
      passage(bellum, "urn:d:lat:1", 1, %w[hostis et unicus])
      passage(bellum, "urn:d:lat:2", 2, %w[hostis et])
      passage(bellum, "urn:d:lat:3", 3, %w[hostis])
      han = document(@proiel, "urn:d:han", language: "lzh")
      passage(han, "urn:d:han:1", 1, [], text: "學而時習之")
      passage(document(@private, "urn:d:private"), "urn:d:private:1", 1, %w[hostis])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext)
    end

    def teardown
      @fulltext.disconnect
    end

    def document(source, urn, language: "lat", dated: nil)
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn.split(":").last,
                                         language: language, content_sha256: "x", revision: 1, withdrawn: false)
      if dated
        @catalog[:document_axes].insert(document_id: doc.id, not_before: dated[0], not_after: dated[1],
                                        precision: "x", axis_source: "test")
      end
      doc
    end

    def passage(document, urn, sequence, lemmas, text: nil)
      text ||= lemmas.join(" ")
      tokens = lemmas.map { |lemma| { "lemma" => lemma, "form" => lemma } }
      Nabu::Store::Passage.create(
        document_id: document.id, urn: urn, sequence: sequence, language: document.language, text: text,
        text_normalized: Nabu::Normalize.search_form(text, language: document.language),
        annotations_json: JSON.generate({ "tokens" => tokens }), content_sha_raw: "x", revision: 1,
        withdrawn: false
      )
    end

    def call(args)
      result = @tools.call("nabu_vocab", args)
      refute result[:isError], result.dig(:content, 0, :text)
      text = result.dig(:content, 0, :text)
      text.start_with?("{") ? JSON.parse(text) : text
    end

    def test_a_document_profiles_its_distinctive_lemmas_and_hapax
      profile = call({ "urn" => "urn:d:lat" })

      assert_equal "vocab", profile["type"]
      assert_equal "document", profile["scope"]
      assert_equal 6, profile["lemma_count"]
      assert_equal 3, profile["distinct_lemmas"]
      assert_equal "hostis", profile["distinctive"].first["lemma"]
      assert_equal 3, profile["distinctive"].first["here"]
      assert_equal ["unicus"], profile["hapax"]
      assert_equal "nc", profile["license_class"]
      assert_equal "proiel", profile["source"]
      assert_equal "nabu vocab urn:d:lat", profile["command"]
    end

    def test_a_passage_and_a_range_profile_too
      assert_equal "passage", call({ "urn" => "urn:d:lat:1" })["scope"]
      range = call({ "urn" => "urn:d:lat:1-2" })

      assert_equal "range", range["scope"]
      assert_equal "nc", range["license_class"]
    end

    def test_a_restricted_text_is_withheld_unless_asked
      assert_match(/excludes by default/, call({ "urn" => "urn:d:private" }))
      assert_equal "research_private",
                   call({ "urn" => "urn:d:private", "include_restricted" => true })["license_class"]
    end

    def test_a_text_without_lemmas_says_so_and_names_where_a_profile_works
      profile = call({ "urn" => "urn:d:han" })

      assert_equal 0, profile["lemma_count"]
      assert_includes profile["gold_languages"].map { |row| row["language"] }, "lat"
    end

    def test_chars_profiles_a_han_document
      profile = call({ "urn" => "urn:d:han", "chars" => true, "coverage" => "學習" })

      assert_equal "vocab_chars", profile["type"]
      assert_equal 5, profile["characters"]
      assert_equal 2, profile.dig("coverage", "distinct_inside")
      assert_equal "nabu vocab urn:d:han --chars --coverage 學習", profile["command"]
    end

    def test_by_century_counts_the_dated_library
      table = call({ "by_century" => true })

      assert_equal "vocab_by_century", table["type"]
      assert_equal [{ "century" => "1st c. BCE", "documents" => 1 }], table["centuries"]
      assert_equal "nabu vocab --by-century", table["command"]
    end

    def test_an_unknown_urn_is_said_in_words
      assert_match(/urn not found/, call({ "urn" => "urn:d:none" }))
    end

    def test_the_arguments_of_one_answer_are_not_mixed_with_the_other
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { @tools.call("nabu_vocab", {}) }
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_vocab", { "urn" => "urn:d:lat", "lang" => "lat" })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_vocab", { "by_century" => true, "urn" => "urn:d:lat" })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_vocab", { "urn" => "urn:d:lat", "coverage" => "學" })
      end
    end
  end
end
