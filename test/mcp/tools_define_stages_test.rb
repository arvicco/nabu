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

    # Old High German kuning → German König (a shelf filed under deu), with
    # Middle High German künic/künec named by the descendant list but held
    # by no entry: the rung rides between them, entry_held false.
    def test_an_entryless_rung_rides_in_line_with_its_statement
      source = @catalog[:sources].where(slug: "wiktionary-ang").get(:id)
      ids = { "goh" => %w[kuning kuning], "deu" => %w[König konig] }.to_h do |language, (headword, folded)|
        dict = @catalog[:dictionaries].insert(source_id: source, slug: "test-#{language}", title: "Test",
                                              language: language)
        [language, @catalog[:dictionary_entries].insert(
          dictionary_id: dict, entry_id: headword, urn: "urn:nabu:dict:test-#{language}:#{headword}",
          key_raw: headword, headword: headword, headword_folded: folded,
          body: headword, gloss: "king", content_sha256: "x", withdrawn: false
        )]
      end
      [%w[gmh künic kunic], %w[de König konig], %w[gmh künec kunec]].each_with_index do |(language, word, folded), seq|
        @catalog[:dictionary_reflexes].insert(dictionary_entry_id: ids["goh"], seq: seq, lang_code: language,
                                              language: language, word: word, word_folded: folded)
      end
      stages = define({ "lemma" => "kuning", "lang" => "goh" }).fetch("stages")
      assert_equal(%w[gmh de], stages.map { |stage| stage.fetch("language") })
      rung = stages.first
      assert_equal [false, [], %w[künic künec]], rung.values_at("entry_held", "entries", "spellings")
      assert_equal({ "joined_by" => "descendant", "from" => { "language" => "goh", "word" => "kuning" } },
                   rung.fetch("named_by"))
      refute stages.last.key?("entry_held")
    end

    def test_one_dictionary_scope_leaves_the_stages_out
      refute define({ "lemma" => "word", "dictionary" => "wiktionary-ang" }).key?("stages")
    end
  end
end
