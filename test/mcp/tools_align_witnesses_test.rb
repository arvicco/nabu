# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "shellwords"

module MCP
  # The aligned-witnesses screen of Nabu Server reads three answers from
  # the assistants' tools, so the page and an assistant share one path:
  #
  # - nabu_align on a verse — each witness with its language by name, its
  #   date and its text (the label fields are additive);
  # - nabu_align with `renderings` — `nabu align --renderings LEMMA`: how
  #   every witness of the work renders one lemma of the base, with the
  #   verses each lemma shares and its Dice score; a witness held under a
  #   restricted licence is withheld;
  # - nabu_cognates on the verse — each witness word with its language by
  #   name, the root with its shelf's name.
  #
  # Each record carries the `nabu` command that gives the same answer, and
  # the command run through the real command table prints the same rows.
  # The seeds are the stored PROIEL tokens of Mark 4.14, 4.33 and John
  # 6.60–61 (AlignmentExportRig).
  class ToolsAlignWitnessesTest < Minitest::Test
    include StoreTestDB
    include AlignmentExportRig

    def setup = rig_setup
    def teardown = rig_teardown

    def tools(registry)
      Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, alignments: registry, lects: LabelRegistry.lects)
    end

    def record(result)
      refute result[:isError], result[:content].inspect
      JSON.parse(result[:content].first[:text])
    end

    def date_greek_nt
      id = @catalog[:documents].where(urn: "urn:nabu:proiel:greek-nt").get(:id)
      @catalog[:document_axes].insert(document_id: id, not_before: 50, not_after: 100, date_class: "composition",
                                      axis_source: "test")
    end

    # -- one verse ----------------------------------------------------------------

    def test_each_witness_of_a_verse_carries_its_language_by_name_and_its_date
      registry = seed_logos
      date_greek_nt
      data = record(tools(registry).call("nabu_align", { "ref" => "MARK 4.14", "work" => "nt" }))
      greek = data.fetch("witnesses").find { |w| w["label"] == "greek-nt" } || flunk("greek-nt attests")
      assert_equal "Ancient Greek", greek.fetch("language_name")
      assert_equal "ine", greek.fetch("family")
      assert_equal "50–100 CE", greek.dig("date", "span")
      assert_equal "composition", greek.dig("date", "basis")
      assert_equal "ὁ σπείρων τὸν λόγον σπείρει", greek.dig("sentences", 0, "text")
      gothic = data.fetch("witnesses").find { |w| w["label"] == "gothic-nt" }
      refute gothic.key?("date"), "an undated witness carries no date"
      assert_equal 1, data.dig("absent_counts", "total"), "the Armenian witness is counted, not drawn"
      assert_equal "nabu align 'MARK 4.14' --work nt", data.fetch("command")
    end

    # -- renderings ---------------------------------------------------------------

    def test_renderings_name_each_witness_lemma_with_its_verses_and_dice
      registry = seed_logos
      data = record(tools(registry).call("nabu_align", { "renderings" => "λόγος", "work" => "nt" }))
      assert_equal "renderings", data.fetch("type")
      assert_equal "λόγος", data.fetch("lemma")
      assert_equal "greek-nt", data.fetch("base")
      assert_equal "Ancient Greek", data.fetch("base_language_name")
      assert_equal 3, data.fetch("verses")
      gothic = data.fetch("witnesses").find { |w| w["label"] == "gothic-nt" } || flunk("gothic-nt renders")
      assert_equal 3, gothic.fetch("shared")
      first = gothic.fetch("renderings").first
      assert_equal({ "lemma" => "waurd", "verses" => 3, "dice" => 1.0 }, first)
      assert_equal(%w[gothic-nt marianus], data.fetch("witnesses").map { |w| w["label"] })
      assert_equal 1, data.dig("absent_counts", "no_lemmas")
      assert_equal 1, data.dig("absent_counts", "not_synced")
      assert_equal 2, data.dig("absent_counts", "total")
      assert_equal "nabu align --renderings λόγος --work nt", data.fetch("command")
      refute_match(/--|nabu_|long: true/, data.fetch("note"), "the note a reader sees names no switch")
    end

    def test_renderings_take_a_base_named_witnesses_and_the_long_rows
      registry = seed_logos
      data = record(tools(registry).call("nabu_align", { "renderings" => "waurd", "work" => "nt",
                                                         "base" => "gothic-nt", "witnesses" => %w[greek-nt],
                                                         "long" => true }))
      assert_equal(%w[greek-nt], data.fetch("witnesses").map { |w| w["label"] })
      assert_equal "λόγος", data.dig("witnesses", 0, "renderings", 0, "lemma")
      assert_equal "nabu align --renderings waurd --work nt --base gothic-nt --witness greek-nt --long",
                   data.fetch("command")
    end

    def test_a_restricted_witness_is_withheld_from_the_renderings
      registry = seed_logos
      @catalog[:sources].where(slug: "proiel").update(license_class: "restricted")
      @catalog[:documents].where(urn: "urn:nabu:proiel:greek-nt").update(license_override: "nc")
      data = record(tools(registry).call("nabu_align", { "renderings" => "λόγος", "work" => "nt" }))
      gothic = data.fetch("witnesses").find { |w| w["label"] == "gothic-nt" }
      assert_equal "withheld", gothic.fetch("status")
      assert_empty gothic.fetch("renderings")
      refute_includes JSON.generate(data), "waurd"
    end

    def test_renderings_refuse_a_ref_and_a_lemma_no_witness_holds
      registry = seed_logos
      tool = tools(registry)
      assert_raises(Nabu::MCP::Tools::InvalidArguments) do
        tool.call("nabu_align", { "renderings" => "λόγος", "ref" => "MARK 4.14" })
      end
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { tool.call("nabu_align", {}) }
      result = tool.call("nabu_align", { "renderings" => "ῥῆμα", "work" => "nt" })
      assert result[:isError]
      assert_match(/no token of greek-nt carries the lemma ῥῆμα/, result[:content].first[:text])
    end

    def test_the_schema_offers_renderings_and_no_longer_requires_a_ref
      schema = Nabu::MCP::Tools::ALIGN_SCHEMA
      assert_equal "string", schema.dig(:properties, :renderings, :type)
      assert_equal "array", schema.dig(:properties, :witnesses, :type)
      refute_includes Array(schema[:required]), "ref", "a renderings question has no ref"
    end

    # A reference two works hold is refused in words a page can show: the
    # works named, no command-line switch.
    def test_a_reference_several_works_hold_names_them_without_a_switch
      seed_logos
      registry = Dir.mktmpdir do |dir|
        path = File.join(dir, "alignments.yml")
        File.write(path, "nt:\n  title: \"New Testament\"\n  witnesses:\n    - document: urn:nabu:proiel:greek-nt\n" \
                         "gospels:\n  title: \"Gospels\"\n  witnesses:\n    - document: urn:nabu:proiel:gothic-nt\n")
        Nabu::AlignmentRegistry.load(path)
      end
      Nabu::Store::AlignmentIndexer.rebuild!(catalog: @catalog, fulltext: @fulltext, registry: registry)
      tool = tools(registry)
      [["nabu_align", { "ref" => "MARK 4.14" }], ["nabu_cognates", { "target" => "MARK 4.14" }]].each do |name, args|
        result = tool.call(name, args)
        next unless result[:isError]

        text = result[:content].first[:text]
        assert_match(/gospels/, text, "#{name} names the works")
        refute_match(/--/, text, "#{name} names no switch")
      end
      assert tool.call("nabu_align", { "ref" => "MARK 4.14" })[:isError], "the align refusal is checked"
    end

    # -- the command, run ------------------------------------------------------------

    def test_the_renderings_command_prints_the_same_rows
      with_logos_library do |config, registry|
        data = with_tools(config, registry) do |tool|
          record(tool.call("nabu_align", { "renderings" => "λόγος", "work" => "nt" }))
        end
        out = run_command(config, data.fetch("command"))
        data.fetch("witnesses").each do |witness|
          witness.fetch("renderings").each do |row|
            dice = format("%.2f", row["dice"])
            assert_match(/^    #{Regexp.escape(row['lemma'])}\s+#{row['verses']}\s+#{dice}$/, out)
          end
        end
      end
    end

    def test_the_verse_command_prints_the_same_witnesses
      with_logos_library do |config, registry|
        data = with_tools(config, registry) do |tool|
          record(tool.call("nabu_align", { "ref" => "MARK 4.14", "work" => "nt" }))
        end
        out = run_command(config, data.fetch("command"))
        data.fetch("witnesses").each do |witness|
          witness.fetch("sentences").each { |sentence| assert_includes out, sentence.fetch("urn") }
        end
      end
    end

    # -- cognates -------------------------------------------------------------------

    def test_cognate_words_carry_their_language_by_name_and_the_root_its_shelf
      registry = seed_cognates
      data = record(tools(registry).call("nabu_cognates", { "target" => "MARK 1.1", "work" => "nt" }))
      group = data.fetch("groups").first
      assert_equal "Proto-Indo-European", group.dig("root", "shelf_name")
      greek = group.fetch("witnesses").find { |w| w["language"] == "grc" }
      assert_equal "Ancient Greek", greek.fetch("language_name")
      assert_equal "nabu cognates 'MARK 1.1' --work nt", data.fetch("command")
    end

    def test_the_cognates_command_names_the_languages_and_says_what_the_page_cut
      registry = seed_cognates
      data = record(tools(registry).call("nabu_cognates", { "target" => "nt", "langs" => %w[grc chu],
                                                            "limit" => 1 }))
      assert_equal "nabu cognates nt --langs grc,chu", data.fetch("command")
      refute data.key?("command_note"), "one group held, one shown: nothing cut"
      all = record(tools(registry).call("nabu_cognates", { "target" => "nt", "limit" => 1 }))
      assert_match(/first 1/, all.fetch("command_note"))
      refute_match(/--/, all.fetch("command_note"))
    end

    private

    def seed_cognates
      recon = Nabu::Store::Source.create(slug: "wiktionary-recon", name: "Wiktionary reconstructions",
                                         license: "CC-BY-SA + GFDL", adapter_class: "Nabu::Adapters::WiktionaryRecon",
                                         license_class: "attribution")
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: recon)
                                   .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                              workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
      [["urn:nabu:test:grc-nt", "grc", "MARK 1.1", "ἔφᾰγον", "ἔφαγεν"],
       ["urn:nabu:test:marianus", "chu", "MARK 1.1", "богъ", "ба"],
       ["urn:nabu:test:marianus", "chu", "MARK 2.1", "цѣсар҄ь", "цѣсар҄ь"],
       ["urn:nabu:test:oe-mark", "ang", "MARK 2.1", "cāsere", "cāsere"]].each do |urn, language, ref, lemma, form|
        seed_witness(urn, slug: "proiel", license: "nc", language: language, ref: ref, text: form,
                          tokens: [{ "lemma" => lemma, "form" => form }])
      end
      registry = rig_registry([["urn:nabu:test:grc-nt", "grc-nt"], ["urn:nabu:test:marianus", "marianus"],
                               ["urn:nabu:test:oe-mark", "oe-mark"]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
      registry
    end

    def with_logos_library
      Dir.mktmpdir("nabu-align-witnesses") do |root|
        config = Nabu::Config.new(
          canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
          sources_path: File.join(root, "sources.yml"), alignments_path: File.join(root, "alignments.yml"),
          config_path: File.join(root, "config", "nabu.yml")
        )
        File.write(config.sources_path, "# none\n")
        FileUtils.mkdir_p(config.db_dir)
        memory = [@catalog, @fulltext]
        @catalog = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.migrate!(@catalog)
        Nabu::Store.setup!(@catalog)
        @fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        @sources = {}
        registry = seed_logos(path: config.alignments_path)
        Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
        @catalog.disconnect
        @fulltext.disconnect
        @catalog, @fulltext = memory
        yield config, registry
      end
    end

    def with_tools(config, registry)
      catalog = Nabu::Store.connect(config.catalog_path, readonly: true)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path, readonly: true)
      yield Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext, alignments: registry)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    def run_command(config, command)
      argv = Shellwords.split(command)
      assert_equal "nabu", argv.shift
      status = nil
      original = Nabu::Config.method(:load)
      Nabu::Config.define_singleton_method(:load) { |*, **| config }
      out, err = capture_io do
        Nabu::CLI.start(argv)
      rescue SystemExit => e
        status = e.status
      end
      assert_nil status, "#{command} runs (#{err})"
      out
    ensure
      Nabu::Config.define_singleton_method(:load, original)
    end
  end
end
