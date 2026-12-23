# frozen_string_literal: true

require "test_helper"
require "json"

module MCP
  # nabu_define's `stages`: the word joined to the dictionaries of its
  # other stages (Query::WordStages), on the real wiktionary-ang and
  # wiktionary-enm fixtures — Old English *word* reaches Middle English
  # *word*. The same join as the CLI card, restricted classes left out.
  class ToolsDefineStagesTest < Minitest::Test
    include StoreTestDB

    ENM_WORD = "urn:nabu:dict:wiktionary-enm:word:noun:1"

    def setup
      @catalog = class_template_db do |db|
        { "ang" => Nabu::Adapters::WiktionaryAng, "enm" => Nabu::Adapters::WiktionaryEnm }.each do |code, adapter|
          source = Nabu::Store::Source.create(slug: "wiktionary-#{code}", name: "Wiktionary #{code}",
                                              adapter_class: adapter.name, license: "CC-BY-SA + GFDL",
                                              license_class: "attribution", enabled: true)
          Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                       .load_from(adapter.new, workdir: Nabu::TestSupport.fixtures("wiktionary-#{code}"))
        end
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      @lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
    end

    def teardown
      @fulltext.disconnect
    end

    def define(args)
      result = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, lects: @lects).call("nabu_define", args)
      JSON.parse(result[:content].fetch(0).fetch(:text))
    end

    def test_an_old_english_word_carries_its_middle_english_stage
      stages = define({ "lemma" => "word", "lang" => "ang" }).fetch("stages")
      enm = stages.find { |stage| stage.fetch("language") == "enm" } || flunk("no enm stage: #{stages}")
      assert_equal "later", enm.fetch("direction")
      entry = enm.fetch("entries").find { |e| e.fetch("urn") == ENM_WORD }
      assert_equal "wiktionary-enm", entry.fetch("dictionary")
      assert_equal({ "language" => "ang", "word" => "word" }, entry.fetch("from"))
    end

    def test_a_restricted_stage_dictionary_is_left_out_unless_asked
      @catalog[:sources].where(slug: "wiktionary-enm").update(license_class: "restricted")
      refute define({ "lemma" => "word", "lang" => "ang" }).key?("stages")
      assert define({ "lemma" => "word", "lang" => "ang", "include_restricted" => true }).key?("stages")
    end

    def test_one_dictionary_scope_leaves_the_stages_out
      refute define({ "lemma" => "word", "dictionary" => "wiktionary-ang" }).key?("stages")
    end
  end
end
