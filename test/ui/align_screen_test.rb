# frozen_string_literal: true

require "test_helper"
require "json"

module UI
  # The Witnesses screen of Nabu Server: one reference of an aligned work
  # (MARK 4.14, a psalm, an Avesta or Kokinshū reference) as a synopsis
  # table — one row per witness with its language label, date and text,
  # the absent witnesses counted, never listed — and on it the verse's
  # cognates and the renderings of a lemma across the witnesses. Read-only
  # and argument-whitelisted like every screen; each key the page draws is
  # read under the name the real tool emits.
  class AlignScreenTest < Minitest::Test
    include StoreTestDB
    include AlignmentExportRig

    Request = Nabu::MCP::HttpTransport::Request
    PUBLIC = Nabu::UI::App::PUBLIC_DIR
    APP_JS = File.read(File.join(PUBLIC, "app.js"), encoding: Encoding::UTF_8)
    APP_CSS = File.read(File.join(PUBLIC, "app.css"), encoding: Encoding::UTF_8)
    INDEX = File.read(File.join(PUBLIC, "index.html"), encoding: Encoding::UTF_8)

    # A tool table that records every call.
    class RecordingTools
      attr_reader :calls

      def initialize = @calls = []

      def call(name, arguments)
        @calls << [name, arguments]
        { content: [{ type: "text", text: JSON.generate({ "ok" => 1 }) }], isError: false }
      end
    end

    def setup = rig_setup
    def teardown = rig_teardown

    def post(app, endpoint, args)
      app.call(Request.new(verb: "POST", path: "/api/#{endpoint}", body: JSON.generate(args),
                           headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" }))
    end

    def answer(endpoint, args, registry)
      tools = Nabu::MCP::Tools.new(catalog: @catalog, fulltext: @fulltext, alignments: registry,
                                   lects: LabelRegistry.lects)
      response = post(Nabu::UI::App.new(tools: tools, port: 8790), endpoint, args)
      assert_equal 200, response.status
      JSON.parse(response.body).fetch("data")
    end

    def section(function)
      start = APP_JS.index(/  (?:async )?function #{function}\(/) or flunk("app.js defines #{function}")
      APP_JS[start...APP_JS.index(/\n  (?:async )?function /, start + 1)]
    end

    # -- the route -------------------------------------------------------------------

    def test_the_screen_is_in_the_navigation_and_routed
      assert_includes INDEX, '<a href="#align" data-screen="align">Witnesses</a>'
      assert_includes APP_JS, 'case "align": return alignScreen(params);'
      assert_includes APP_JS, 'api("align"'
      assert_includes APP_JS, 'api("cognates"'
    end

    def test_align_and_cognates_pass_the_readers_arguments_and_refuse_the_rest
      tools = RecordingTools.new
      app = Nabu::UI::App.new(tools: tools, port: 8790)
      verse = { "ref" => "MARK 4.14", "work" => "nt", "long" => false }
      renderings = { "renderings" => "λόγος", "work" => "nt", "base" => "greek-nt", "witnesses" => ["marianus"] }
      cognates = { "target" => "MARK 4.14", "work" => "nt", "langs" => %w[got ang], "all" => true, "limit" => 20 }
      assert_equal 200, post(app, "align", verse).status
      assert_equal 200, post(app, "align", renderings).status
      assert_equal 200, post(app, "cognates", cognates).status
      %w[include_restricted collate orthography].each do |switch|
        response = post(app, "align", { "ref" => "MARK 4.14", switch => true })
        assert_equal 400, response.status, switch
        assert_match(/#{switch}/, JSON.parse(response.body).fetch("error"))
      end
      %w[include_restricted lect].each do |switch|
        assert_equal 400, post(app, "cognates", { "target" => "nt", switch => "x" }).status, switch
      end
      assert_equal [["nabu_align", verse], ["nabu_align", renderings], ["nabu_cognates", cognates]], tools.calls
    end

    # -- the synopsis ----------------------------------------------------------------

    def test_the_synopsis_reads_the_keys_the_align_tool_emits
      registry = seed_logos
      id = @catalog[:documents].where(urn: "urn:nabu:proiel:greek-nt").get(:id)
      @catalog[:document_axes].insert(document_id: id, not_before: 50, not_after: 100, date_class: "composition",
                                      axis_source: "test")
      data = answer("align", { "ref" => "MARK 4.14", "work" => "nt" }, registry)
      %w[ref title work witnesses absent_counts command].each do |key|
        assert data.key?(key), "the align record carries #{key}"
        assert_includes APP_JS, "data.#{key}", "app.js reads the record's #{key}"
      end
      assert_equal 1, data.dig("absent_counts", "total")
      assert_includes APP_JS, "data.absent_counts.total", "the absent witnesses are counted"
      witness = data.fetch("witnesses").find { |w| w["label"] == "greek-nt" }
      %w[label title status sentences language_name date].each do |key|
        assert witness.key?(key), "a witness carries #{key}"
      end
      %w[witness.label witness.title witness.status witness.sentences].each do |expression|
        assert_includes APP_JS, expression
      end
      assert_includes APP_JS, "labelStrip(witness)", "the row's label strip reads its language and date"
      assert_includes APP_JS, "sentence.text"
      assert_includes APP_JS, "sentence.urn"
    end

    # A table a screen reader can read: a caption, column headers with
    # their scope, each witness's name as its row header; library text set
    # as text in its own language and direction.
    def test_the_synopsis_is_a_real_table
      body = section("alnSynopsis")
      assert_includes body, 'el("table"'
      assert_includes body, 'el("caption"'
      assert_includes body, 'scope: "col"'
      assert_includes body, 'scope: "row"'
      assert_includes body, "libText(", "the text is set as text, in its language"
      refute_match(/innerHTML/, APP_JS)
    end

    # -- the verse's cognates and the renderings ----------------------------------------

    def test_the_cognates_view_reads_the_keys_the_cognates_tool_emits
      registry = seed_cognate_verse
      data = answer("cognates", { "target" => "MARK 1.1", "work" => "nt" }, registry)
      group = data.fetch("groups").first || flunk("the verse holds a cognate set")
      %w[headword shelf shelf_name gloss].each do |key|
        assert group.fetch("root").key?(key), "a root carries #{key}"
        assert_includes APP_JS, "root.#{key}", "app.js reads the root's #{key}"
      end
      word = group.fetch("witnesses").find { |w| w["language"] == "grc" } || flunk("the Greek word is drawn")
      %w[language language_name lemma surfaces borrowed].each do |key|
        assert word.key?(key), "a witness word carries #{key}"
      end
      %w[word.lemma word.surfaces word.borrowed].each { |expression| assert_includes APP_JS, expression }
      assert_includes APP_JS, "data.groups"
      assert_includes APP_JS, "data.suppressed_common_word_hits"
    end

    def test_the_renderings_view_reads_the_keys_the_renderings_answer_emits
      registry = seed_logos
      data = answer("align", { "renderings" => "λόγος", "work" => "nt" }, registry)
      %w[lemma base base_language_name verses witnesses absent_counts].each do |key|
        assert data.key?(key), "the renderings record carries #{key}"
        assert_includes APP_JS, "data.#{key}", "app.js reads the record's #{key}"
      end
      witness = data.fetch("witnesses").first
      %w[shared renderings].each { |key| assert witness.key?(key) }
      row = witness.fetch("renderings").first
      %w[lemma verses dice].each { |key| assert_includes APP_JS, "row.#{key}", "app.js reads a rendering's #{key}" }
      assert row.key?("dice")
      assert_includes section("alnRenderings"), 'el("table"'
    end

    # -- the look --------------------------------------------------------------------------

    def test_the_styles_use_the_theme_tokens_only
      block = APP_CSS[%r{/\* Witnesses .*?(?=/\* |\z)}m] or flunk("app.css has a Witnesses block")
      assert_includes block, "table.syn"
      refute_match(/#[0-9a-f]{3,6}\b/i, block, "colours come from the theme's tokens (light and dark)")
      assert_match(/var\(--line\)/, block)
    end

    private

    def seed_cognate_verse
      recon = Nabu::Store::Source.create(slug: "wiktionary-recon", name: "Wiktionary reconstructions",
                                         license: "CC-BY-SA + GFDL", adapter_class: "Nabu::Adapters::WiktionaryRecon",
                                         license_class: "attribution")
      Nabu::Store::DictionaryLoader.new(db: @catalog, source: recon)
                                   .load_from(Nabu::Adapters::WiktionaryRecon.new,
                                              workdir: Nabu::TestSupport.fixtures("wiktionary-recon"))
      [["urn:nabu:test:grc-nt", "grc", "ἔφᾰγον", "ἔφαγεν"],
       ["urn:nabu:test:marianus", "chu", "богъ", "ба"]].each do |urn, language, lemma, form|
        seed_witness(urn, slug: "proiel", license: "nc", language: language, ref: "MARK 1.1", text: form,
                          tokens: [{ "lemma" => lemma, "form" => form }])
      end
      registry = rig_registry([["urn:nabu:test:grc-nt", "grc-nt"], ["urn:nabu:test:marianus", "marianus"]])
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext, alignments: registry)
      registry
    end
  end
end
