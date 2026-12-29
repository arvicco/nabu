# frozen_string_literal: true

require "test_helper"

module MCP
  # Two command-line options as tool arguments: `fold` on nabu_search and
  # nabu_concord (Ugaritic consonants kept apart unless folded —
  # Query::ConsonantExact; lines are CUC's own, KTU 1.179 I.35, 1.2 IV.21,
  # 1.6 III.10) and `sense` on nabu_concord (the concordance by word
  # sense, Query::SenseConcord, over the real dcs fixtures under the
  # shipped facet map).
  class ToolsFoldSenseTest < Minitest::Test
    include StoreTestDB

    DREAM = "xxxnh . w ḫlm aṯt . iṯt . k yṯnyn . bn . ʿnm"
    STRIKE = "bd bʿl . km . nšr b uṣbʿth . hlm . qdq"
    HLM = "b ḥlm . lṭpn . il d pid"
    ANGULA = "urn:nabu:dcs:5:3363:2612"

    def facet_map
      @facet_map ||= Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    end

    def setup
      @catalog = class_template_db do |db|
        dcs = Nabu::Store::Source.create(slug: "dcs", name: "DCS", adapter_class: "Nabu::Adapters::Dcs",
                                         license_class: "attribution")
        Nabu::Store::Loader.new(db: db, source: dcs, ledger: nil)
                           .load_from(Nabu::Adapters::Dcs.new, workdir: Nabu::TestSupport.fixtures("dcs"))
        Nabu::Store::DictionaryLoader.new(db: db, source: dcs)
                                     .load_from(Nabu::Adapters::DcsLexiconLane.new,
                                                workdir: Nabu::TestSupport.fixtures("dcs"))
        Nabu::Store::PassageFacetBuilder.rebuild!(catalog: db, facet_map: facet_map)
        cuc = Nabu::Store::Source.create(slug: "cuc", name: "CUC", adapter_class: "T", license_class: "open")
        [["1.179", DREAM], ["1.2", STRIKE], ["1.6", HLM]].each do |ktu, text|
          doc = Nabu::Store::Document.create(source_id: cuc.id, urn: "urn:nabu:cuc:#{ktu}", title: ktu,
                                             language: "uga", content_sha256: "x", revision: 1, withdrawn: false)
          Nabu::Store::Passage.create(document_id: doc.id, urn: "urn:nabu:cuc:#{ktu}:1", sequence: 0, language: "uga",
                                      text: text, text_normalized: Nabu::Normalize.search_form(text, language: "uga"),
                                      content_sha_raw: "x", revision: 1, withdrawn: false)
        end
      end
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext)
      @tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, facet_map: facet_map)
    end

    def teardown
      @fulltext.disconnect
    end

    def call(tool, args)
      result = @tools.call(tool, args)
      refute result[:isError], result.dig(:content, 0, :text)
      JSON.parse(result.dig(:content, 0, :text))
    end

    def urns(rows) = rows.map { |row| row["urn"] }.sort

    def test_fold_lets_the_consonant_marks_go
      assert_equal ["urn:nabu:cuc:1.179:1"], urns(call("nabu_search", { "query" => "ḫlm" })["matches"])
      folded = call("nabu_search", { "query" => "ḫlm", "fold" => true })

      assert_equal 3, folded["matches"].size
      assert_equal "nabu search ḫlm --fold --limit 10", folded["command"]
    end

    def test_fold_on_the_concordance
      assert_equal 1, call("nabu_concord", { "query" => "ḫlm" })["rows"].size
      assert_equal 3, call("nabu_concord", { "query" => "ḫlm", "fold" => true })["rows"].size
    end

    def test_fold_is_refused_off_a_text_query
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_search", { "lemma" => "ḫlm", "fold" => true })
      end
    end

    def test_the_concordance_by_sense
      page = call("nabu_concord", { "sense" => "finger" })

      assert_equal "sense_concordance", page["type"]
      assert_equal(["59344"], page["senses"].map { |sense| sense["id"] })
      row = page["rows"].first

      assert_equal ANGULA, row["urn"]
      assert_equal "aṅgula", row["lemma"]
      assert_equal "attribution", row["license_class"]
      assert_equal "dcs", row["source"]
      assert_equal "nabu concord --sense finger --limit 10", page["command"]
      lemma = call("nabu_concord", { "sense" => "25349", "lemma" => "parimāṇa" })

      assert_match(/\Aparimāṇau/, lemma["rows"].first["keyword"])
    end

    def test_sense_composes_only_with_its_own_arguments
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_concord", { "sense" => "finger", "lang" => "san" })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        @tools.call("nabu_concord", { "sense" => "finger", "query" => "x" })
      end
    end
  end
end
