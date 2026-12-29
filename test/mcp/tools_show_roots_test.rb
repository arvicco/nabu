# frozen_string_literal: true

require "test_helper"

module MCP
  # nabu_show `roots` — the command line's `show --roots`: each Quranic
  # token's root stepped to Lane's Lexicon (Query::RootLink). The real
  # fixtures, as test/query/root_link_test.rb loads them: Lane's sample
  # through its adapter and the entry-facet builder under the shipped
  # facet map, the Quranic Arabic Corpus sample through its adapter. One
  # stored root of al-Fatiha 1:1 is set to ytm, a root Lane's sample files
  # (under يتم), so one token reaches a dictionary.
  class ToolsShowRootsTest < Minitest::Test
    include StoreTestDB

    FATIHA = "urn:nabu:quranic-corpus:1:1"

    def self.facet_map
      @facet_map ||= Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    end

    def setup
      @catalog = class_template_db do |db|
        lane = Nabu::Store::Source.create(slug: "lane-lexicon", name: "Lane",
                                          adapter_class: "Nabu::Adapters::LaneLexicon", license_class: "attribution")
        Nabu::Store::DictionaryLoader.new(db: db, source: lane)
                                     .load_from(Nabu::Adapters::LaneLexicon.new,
                                                workdir: Nabu::TestSupport.fixtures("lane-lexicon"))
        qac = Nabu::Store::Source.create(slug: "quranic-corpus", name: "QAC",
                                         adapter_class: "Nabu::Adapters::QuranicCorpus", license_class: "attribution")
        Nabu::Store::Loader.new(db: db, source: qac, ledger: nil)
                           .load_from(Nabu::Adapters::QuranicCorpus.new,
                                      workdir: Nabu::TestSupport.fixtures("quranic-corpus"))
        Nabu::Store::EntryFacetBuilder.rebuild!(catalog: db, facet_map: self.class.facet_map)
      end
      row = @catalog[:passages].where(urn: FATIHA)
      annotations = JSON.parse(row.get(:annotations_json))
      annotations["tokens"].find { |token| token["root"] == "smw" }["root"] = "ytm"
      row.update(annotations_json: JSON.generate(annotations))
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: nil)
    end

    def call(args)
      result = @tools.call("nabu_show", args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def test_a_passage_lists_its_root_bearing_tokens
      record = call({ "urn" => FATIHA, "roots" => true })
      roots = record.fetch("roots")

      assert_equal(%w[ytm Alh rHm rHm], roots.map { |row| row["root"] })
      held = roots.first

      assert_equal "يتم", held["arabic"]
      assert_equal ["يتم"], held["headings"]
      assert_equal 1, held["entries"]
      assert_equal "strict", held["tier"]
      assert held["first_entry"].start_with?("urn:nabu:dict:lane:")
      assert_equal({ "form" => roots.last["form"], "root" => "rHm", "arabic" => "رحم" }, roots.last)
      assert_equal "nabu show #{FATIHA} --roots", record["command"]
    end

    def test_a_document_carries_the_roots_on_each_passage
      record = call({ "urn" => "urn:nabu:quranic-corpus:1", "roots" => true })

      assert(record["passages"].any? { |line| line["roots"]&.any? })
    end

    def test_a_source_without_a_root_scheme_answers_a_note
      entry = @catalog[:dictionary_entries].get(:urn)

      assert_match(/no token root scheme/, call({ "urn" => entry, "roots" => true })["roots_note"])
    end

    def test_roots_and_parallel_are_refused_together
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_show", { "urn" => FATIHA, "roots" => true, "parallel" => true })
      end
    end
  end
end
