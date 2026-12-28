# frozen_string_literal: true

require "test_helper"
require "shellwords"
require "tmpdir"
require "fileutils"

module MCP
  # The law of the command line shown under every answer: for each reading
  # tool the pages call, the `command` its record carries, split as a shell
  # splits it and run through the real command table against the same
  # fixture library, answers with the same records in the same order —
  # the same hits, lines, passages, entries, signs or reconstructions.
  # Where the record carries a `command_note` (an argument the command line
  # has no option for), the command answers what the tool gives without
  # that argument, and the law checks exactly that.
  #
  # The texts are real lines cut short: Virgil, Aeneid 1.1 and 1.33; Iliad
  # 1.1–1.3; Genesis 1.1; Mark 1.1 (SBLGNT). The dictionary rows quote LSJ
  # and Lewis & Short heads.
  class EquivalentCommandLawTest < Minitest::Test
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
    ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
    TEXTS = [
      [AENEID, "lat", [["1.1", "Arma virumque cano, Troiae qui primus ab oris"],
                       ["1.2", "Italiam, fato profugus, Laviniaque venit"],
                       ["1.33", "Tantae molis erat Romanam condere gentem."]]],
      [ILIAD, "grc", [["1.1", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"],
                      ["1.2", "οὐλομένην, ἣ μυρί᾽ Ἀχαιοῖς ἄλγε᾽ ἔθηκε,"],
                      ["1.3", "πολλὰς δ᾽ ἰφθίμους ψυχὰς Ἄϊδι προΐαψεν"]]],
      ["urn:nabu:wlc:gen", "hbo", [["1.1", "בְּרֵאשִׁית בָּרָא אֱלֹהִים אֵת הַשָּׁמַיִם וְאֵת הָאָרֶץ"],
                                   ["1.2", "וְהָאָרֶץ הָיְתָה תֹהוּ וָבֹהוּ"]]],
      ["urn:nabu:sblgnt:mark", "grc", [["1.1", "Ἀρχὴ τοῦ εὐαγγελίου Ἰησοῦ Χριστοῦ υἱοῦ θεοῦ."]]],
      ["urn:nabu:notes:rome", "eng", [["1", "the walls of Rome's founding, arma and the man"],
                                      ["2", "Rome's walls"]]],
      ["urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", "eng",
       [["1.1", "Sing, goddess, the wrath of Achilles"], ["1.2", "the accursed wrath"], ["1.3", "many souls"]]],
      ["urn:cts:greekLit:tlg0012.tlg001.perseus-ita1", "ita",
       [["1.1", "Cantami, o Diva, del Pelide Achille"], ["1.2", "l'ira funesta"]]],
      # A work held with no English: the bare switch picks the one counterpart.
      ["urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", "grc", [["1.1", "ἄνδρα μοι ἔννεπε, μοῦσα, πολύτροπον"]]],
      ["urn:cts:greekLit:tlg0012.tlg002.perseus-ita1", "ita", [["1.1", "Musa, quell'uom di multiforme ingegno"]]]
    ].freeze

    DICTIONARIES = {
      %w[lsj grc] => [["n1", "ἀρετή", "goodness, excellence"], ["n2", "ἄρετος", "fit for a task"],
                      ["n3", "ἀρετάω", "to be fit"]],
      %w[ls lat] => [["n10", "arma", "arms, weapons"], ["n11", "armo", "to arm"], ["n12", "virtus", "manliness"]],
      %w[bdb hbo] => [["n20", "בָּרָא", "to create"]]
    }.freeze

    class << self
      # One library for the whole file (built on first use, removed at exit).
      def library
        @library ||= build_library
      end

      private

      def build_library
        root = Dir.mktmpdir("nabu-equivalent-command")
        Minitest.after_run { FileUtils.rm_rf(root) }
        canonical = File.join(root, "canonical")
        FileUtils.mkdir_p(File.join(canonical, "osl", "00lib"))
        FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "kin-excerpt.asl"),
                     File.join(canonical, "osl", "00lib", "osl.asl"))
        sources = File.join(root, "sources.yml")
        File.write(sources, "# none\n")
        config = Nabu::Config.new(canonical_dir: canonical, db_dir: File.join(root, "db"),
                                  sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
        FileUtils.mkdir_p(config.db_dir)
        catalog = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.migrate!(catalog)
        Nabu::Store.setup!(catalog)
        seed(catalog)
        fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
        Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
        fulltext.disconnect
        catalog.disconnect
        config
      end

      def seed(catalog)
        source = catalog[:sources].insert(slug: "texts", name: "Texts", adapter_class: "X", license_class: "open")
        TEXTS.each { |urn, language, lines| seed_document(catalog, source, urn, language, lines) }
        DICTIONARIES.each do |(slug, language), rows|
          dictionary = catalog[:dictionaries].insert(source_id: source, slug: slug, title: slug.upcase,
                                                     language: language)
          rows.each do |id, headword, gloss|
            catalog[:dictionary_entries].insert(
              dictionary_id: dictionary, entry_id: id, urn: "urn:nabu:dict:#{slug}:#{id}", key_raw: headword,
              headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
              gloss: gloss, body: "#{headword}, #{gloss}", content_sha256: "x", withdrawn: false
            )
          end
        end
        seed_descent(catalog)
        seed_unihan(catalog)
      end

      def seed_document(catalog, source, urn, language, lines)
        document = catalog[:documents].insert(source_id: source, urn: urn, title: urn.split(":").last,
                                              language: language, content_sha256: "x", revision: 1,
                                              withdrawn: false)
        lines.each_with_index do |(suffix, text), index|
          catalog[:passages].insert(document_id: document, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: language),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
        end
      end

      # Wiktionary's Proto-Italic *patēr with its Latin reflex pater.
      def seed_descent(catalog)
        source = catalog[:sources].insert(slug: "wiktionary-recon", name: "Wiktionary", adapter_class: "X",
                                          license_class: "attribution")
        dictionary = catalog[:dictionaries].insert(source_id: source, slug: "wiktionary-itc-pro",
                                                   title: "Wiktionary — Proto-Italic", language: "itc-pro")
        entry = catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:dict:itc:pater",
                                                    entry_id: "patēr", key_raw: "patēr", headword: "patēr",
                                                    headword_folded: "pater", gloss: "father", body: "father",
                                                    content_sha256: "x", withdrawn: false)
        catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry, seq: 0, lang_code: "la", language: "lat",
                                             word: "pater", word_folded: "pater", borrowed: false, uncertain: false)
      end

      def seed_unihan(catalog)
        source = Nabu::Store::Source.create(slug: "unihan", name: "unihan", adapter_class: "Nabu::Adapters::Unihan",
                                            license_class: "open")
        Nabu::Store::DictionaryLoader.new(db: catalog, source: source)
                                     .load_from(Nabu::Adapters::Unihan.new, workdir: Nabu::TestSupport.fixtures("unihan"))
      end
    end

    def setup
      @config = self.class.library
      Nabu::SignList.reset!
    end

    def teardown
      Nabu::SignList.reset!
    end

    # -- the routes -----------------------------------------------------------------

    def test_search_commands_find_the_same_hits
      [
        { "query" => "\"Tantae molis erat\"", "limit" => 3 },
        { "query" => "arma", "lang" => "lat", "limit" => 20 },
        { "query" => "arma" },
        { "query" => "Rome's" },
        { "query" => "μῆνιν", "source" => "texts", "limit" => 5 },
        { "query" => "בָּרָא" },
        { "query" => "cano", "lang" => "lat", "source" => "texts" }
      ].each { |args| assert_law("nabu_search", args, :hit_urns) }
    end

    def test_concord_commands_draw_the_same_lines
      [
        { "query" => "arma", "sort" => "right1", "limit" => 20 },
        { "query" => "cano", "lang" => "lat", "limit" => 25 },
        { "query" => "\"Tantae molis\"" },
        { "query" => "Ἀρχὴ", "source" => "texts", "sort" => "left1" },
        { "query" => "Rome's", "limit" => 1, "offset" => 1 }
      ].each { |args| assert_law("nabu_concord", args, :line_urns) }
    end

    def test_show_commands_open_the_same_lines
      [
        { "urn" => "#{ILIAD}:1.1" },
        { "urn" => "#{ILIAD}:1.2", "context" => 12 },
        { "urn" => "urn:nabu:wlc:gen:1.1", "context" => 1 },
        { "urn" => AENEID },
        { "urn" => "#{ILIAD}:1.2", "parallel" => true },
        { "urn" => "#{ILIAD}:1.2", "parallel" => true, "parallel_lang" => "ita" },
        { "urn" => "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2:1.1", "parallel" => true },
        { "urn" => AENEID, "max_passages" => 2 }
      ].each { |args| assert_law("nabu_show", args, :show_urns) }
    end

    def test_define_commands_print_the_same_entries
      [
        { "lemma" => "ἀρετή", "lang" => "grc" },
        { "lemma" => "arma", "limit" => 10 },
        { "lemma" => "αρετη", "lang" => "grc", "limit" => 1 },
        { "lemma" => "בָּרָא" },
        { "lemma" => "virtus", "lang" => "lat", "dictionary" => "ls" }
      ].each { |args| assert_law("nabu_define", args, :entry_urns) }
    end

    def test_char_commands_answer_with_the_same_signs
      [
        { "query" => "KIN", "as" => "sign-name" },
        { "query" => "qi" },
        { "query" => "qi", "as" => "han-reading", "tone" => 4 },
        { "query" => "𒆥" },
        { "query" => "qi", "as" => "han-reading", "limit" => 1, "offset" => 1 }
      ].each { |args| assert_law("nabu_char", args, :sign_ids) }
    end

    def test_list_commands_enumerate_the_same_rows
      [
        { "source" => "texts" },
        { "source" => "texts", "lang" => "grc", "limit" => 2, "offset" => 1 },
        { "browse" => "documents", "source" => "texts", "limit" => 3 }
      ].each { |args| assert_law("nabu_list", args, :list_urns) }
    end

    # The cards of Nabu Server (language, holdings, place, entity): the
    # command each record carries runs and prints the same card.
    def test_card_commands_print_the_same_cards
      language = card_law("nabu_language", { "code" => "lat" })

      assert_match(/^lat — /, language[:out])
      language[:record].dig("holdings", "dictionaries").each do |shelf|
        assert_includes language[:out], "#{shelf.fetch('title')} (#{shelf.fetch('entries')} entries)"
      end
      assert_match(/etymology: #{language[:record].dig('holdings', 'etymology_edges')} reflex edge/, language[:out])
      languages = card_law("nabu_language", { "list" => true })
      languages[:record].fetch("rows").each do |row|
        assert_match(/^  #{Regexp.escape(row['code'])}\s/, languages[:out])
      end
      # This library registers no source, so no source is enabled: the tool
      # here (given no enabled set) shows every catalogued source, which
      # the command shows with --all; on a box the two read the same set.
      census = card_law("nabu_list", { "browse" => "sources" }, extra: ["--all"])
      census[:record].fetch("rows").each do |row|
        line = census[:out][/^#{Regexp.escape(row['source'])}\s.*$/] or flunk("nabu list prints #{row['source']}")
        # The command suppresses a zero count (the house rule).
        %w[documents docs entries entries].each_slice(2) do |field, word|
          if row[field].to_i.positive?
            assert_match(/\b#{word}=#{row[field]}\b/, line)
          else
            refute_match(/\b#{word}=/, line)
          end
        end
      end
      card = card_law("nabu_list", { "browse" => "card", "source" => "texts" })

      assert_includes card[:out], "texts"
      place = card_law("nabu_place", { "query" => "462281" })

      assert_match(/Pleiades 462281/, place[:out])
      entity = card_law("nabu_entity", { "name" => "arma", "limit" => 5 })

      assert_equal "nabu entity arma --limit 5", entity[:record]["command"]
      refute_empty entity[:record].fetch("passages")
      entity[:record].fetch("passages").each { |hit| assert_includes entity[:out], hit.fetch("urn") }
    end

    def test_a_later_search_page_is_the_first_page_named_in_its_note
      record = tool_record("nabu_search", { "query" => "arma", "limit" => 1, "offset" => 1 })

      assert_match(/starts at hit 2/, record.fetch("command_note"))
    end

    def test_etym_commands_walk_the_same_reconstructions
      [
        { "lemma" => "pater", "lang" => "lat", "limit" => 10 },
        { "lemma" => "pater" },
        { "lemma" => "*patēr", "limit" => 1 },
        { "lemma" => "pater", "lang" => "lat", "expand" => "n0" }
      ].each { |args| assert_law("nabu_etym", args, :etym_urns) }
    end

    # The page-size defaults the builder writes against are the command
    # table's own.
    def test_the_builder_knows_the_commands_own_defaults
      table = Nabu::CLI.all_commands
      builder = Nabu::MCP::EquivalentCommand
      assert_equal builder::SEARCH_CLI_LIMIT, table["search"].options[:limit].default
      assert_equal builder::SEARCH_CLI_WINDOW, table["search"].options[:window].default
      assert_equal builder::CONCORD_CLI_LIMIT, table["concord"].options[:limit].default
      assert_equal builder::CONCORD_CLI_WIDTH, table["concord"].options[:width].default
      assert_equal builder::DEFINE_CLI_LIMIT, table["define"].options[:limit].default
      assert_equal builder::ETYM_CLI_LIMIT, table["etym"].options[:limit].default
      assert_equal builder::COLLOCATES_CLI_LIMIT, table["collocates"].options[:limit].default
      assert_equal builder::KEYWORDS_CLI_LIMIT, table["keywords"].options[:limit].default
      assert_equal builder::CLARIFY_CLI_LIMIT, table["clarify"].options[:limit].default
    end

    # Every switch the builder writes is one the command defines.
    def test_every_switch_the_builder_writes_is_the_commands_own
      Nabu::MCP::EquivalentCommand::SPECS.each_value do |spec|
        known = Nabu::CLI.all_commands.fetch(spec[:command]).options.values.map(&:switch_name)
        spec[:options].each do |opt|
          assert_includes known, opt[:switch], "#{spec[:command]} defines #{opt[:switch]}"
        end
      end
    end

    # The arguments a command_note stands for, per tool.
    NOTED_ARGUMENTS = {
      "nabu_concord" => %w[by_century], "nabu_show" => [], "nabu_char" => %w[tone],
      "nabu_etym" => [], "nabu_search" => %w[sense sense_gloss offset total], "nabu_define" => [],
      "nabu_list" => []
    }.freeze

    # The pages' arguments the command line once lacked (a later line of
    # concordance, show's line cap, a page of a Han reading list, the
    # line of descent's entry and opened node) are written as options now:
    # the record carries no note for them.
    def test_the_page_arguments_need_no_note
      [
        ["nabu_concord", { "query" => "Rome's", "limit" => 1, "offset" => 1 }],
        ["nabu_show", { "urn" => AENEID, "max_passages" => 2 }],
        ["nabu_char", { "query" => "qi", "as" => "han-reading", "limit" => 1, "offset" => 1 }],
        ["nabu_etym", { "lemma" => "pater", "lang" => "lat", "expand" => "n0" }]
      ].each do |tool, args|
        record = tool_record(tool, args)

        assert_nil record["command_note"], "#{tool} #{args}: #{record['command_note']}"
      end
    end

    def test_etym_descent_prints_the_line_the_tool_draws
      record = tool_record("nabu_etym", { "lemma" => "pater", "lang" => "lat" })
      out, err, status = run_cli(%w[etym pater --lang lat --descent])

      assert_nil status, err
      assert_match(/^  line of descent:$/, out)
      refute_empty record.dig("descent", "nodes")
      record.dig("descent", "nodes").each do |node|
        assert_includes out, "id #{node.fetch('id')}", "the drawn node #{node['form']} is printed"
      end
    end

    private

    # -- the law ----------------------------------------------------------------------

    def assert_law(tool, args, ids)
      record = tool_record(tool, args)
      command = record.fetch("command") { flunk("#{tool} #{args} carries no command: #{record}") }
      argv = Shellwords.split(command)
      assert_equal "nabu", argv.shift
      # The sign card is compared on its machine form; --json changes the
      # printing, never the answer.
      argv << "--json" if tool == "nabu_char"
      out, err, status = run_cli(argv)
      assert_nil status, "#{command} runs (#{err})"
      if args["parallel"] == true && !args.key?("parallel_lang")
        assert_match(/ --parallel\z/, command, "no language asked: the bare switch, no language written")
      end
      expected = record
      if record["command_note"]
        expected = tool_record(tool, args.except(*NOTED_ARGUMENTS.fetch(tool)))
        refute_includes expected.fetch("command"), "--offset"
      end
      want = send(ids, expected, tool)
      refute_empty want, "#{tool} #{args} answers records"
      assert_equal want, send(:"cli_#{ids}", out, expected), "#{command}\n#{out}"
    end

    # A card's record and what its command prints: { record:, out: }.
    def card_law(tool, args, extra: [])
      record = tool_record(tool, args)
      argv = Shellwords.split(record.fetch("command") { flunk("#{tool} #{args} carries no command") }) + extra
      assert_equal "nabu", argv.shift
      out, err, status = run_cli(argv)
      assert_nil status, "#{record['command']} runs (#{err})"
      { record: record, out: out }
    end

    def tool_record(tool, args)
      with_config do
        catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
        fulltext = Nabu::Store.connect_fulltext(@config.fulltext_path, readonly: true)
        tools = Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext,
                                     sign_list: Nabu::SignList.load_default(config: @config))
        text = tools.call(tool, args)[:content].first[:text]
        JSON.parse(text)
      rescue JSON::ParserError
        flunk("#{tool} #{args} answered in words: #{text}")
      ensure
        catalog&.disconnect
        fulltext&.disconnect
      end
    end

    def run_cli(argv)
      status = nil
      out, err = capture_io do
        with_config { Nabu::CLI.start(argv) }
      rescue SystemExit => e
        status = e.status
      end
      [out, err, status]
    end

    def with_config
      original = Nabu::Config.method(:load)
      config = @config
      Nabu::Config.define_singleton_method(:load) { |*, **| config }
      yield
    ensure
      Nabu::Config.define_singleton_method(:load, original)
    end

    # -- what each side answered ---------------------------------------------------------

    def list_urns(record, _tool)
      record.fetch("rows").map { |row| row.fetch("urn") }
    end

    def cli_list_urns(out, _record)
      out.lines.filter_map { |line| line[/\A(urn:\S+) — /, 1] }
    end

    def hit_urns(record, _tool)
      record.fetch("matches").map { |hit| hit.fetch("urn") }
    end

    def cli_hit_urns(out, _record)
      out.lines.filter_map { |line| line[/\A(urn:\S+) \[/, 1] }
    end

    def line_urns(record, _tool)
      record.fetch("rows").map { |row| row.fetch("urn") }
    end

    def cli_line_urns(out, _record)
      out.lines.filter_map { |line| line[/(urn:\S+) \[[^\]]*\]\s*\z/, 1] }
    end

    def show_urns(record, _tool)
      case record["type"]
      when "passage" then (record.dig("window", "passages") || [record]).map { |line| line.fetch("urn") }
      when "parallel"
        [record.dig("left", "urn"), record.dig("right", "urn")] +
          record.fetch("rows").map { |row| [row.dig("left", "urn"), row.dig("right", "urn")] }.flatten.compact
      else record.fetch("passages").map { |line| line.fetch("urn") }
      end
    end

    def cli_show_urns(out, record)
      case record["type"]
      when "passage"
        return [out[/\A(urn:\S+)/, 1]] unless record["window"]

        document = record.fetch("document_urn")
        suffixes = out.split(/^  context:.*\n/, 2).last.lines.filter_map { |line| line[/\A\s+(?:» )?:(\S+)/, 1] }
        suffixes.map { |suffix| "#{document}:#{suffix}" }
      when "parallel" then cli_parallel_urns(out, record)
      else
        out.lines.filter_map { |line| line[/\A\s+:(\S+)\s/, 1] }.map { |suffix| "#{record.fetch('urn')}:#{suffix}" }
      end
    end

    def cli_parallel_urns(out, record)
      left = record.dig("left", "urn")
      right = record.dig("right", "urn")
      sides = [out[/\A(urn:\S+)/, 1], out[/^  parallel: (urn:\S+)/, 1]]
      languages = { record.dig("left", "language") => left, record.dig("right", "language") => right }
      suffix = nil
      rows = out.lines.filter_map do |line|
        if (heading = line[/\A  :(\S+)\s*\z/, 1])
          suffix = heading
          next
        end

        # A translation block covering several lines: "  ita [:1.2 — covers …]".
        block = line.match(/\A  (\S+) \[:(\S+) — covers/)
        next "#{languages[block[1]]}:#{block[2]}" if block && languages.key?(block[1])

        language = line[/\A    (\S+)  /, 1]
        "#{languages[language]}:#{suffix}" if suffix && languages.key?(language)
      end
      sides + rows
    end

    def entry_urns(record, _tool)
      record.fetch("entries").map { |entry| entry.fetch("urn") }
    end

    def cli_entry_urns(out, _record)
      out.lines.filter_map { |line| line[/\]\s+(urn:nabu:dict:\S+)\s*\z/, 1] }
    end

    def etym_urns(record, _tool)
      record.fetch("entries").map { |entry| entry.fetch("urn") }
    end

    def cli_etym_urns(out, _record)
      out.lines.filter_map { |line| line[/\A\S.*?(urn:nabu:dict:\S+)/, 1] }
    end

    # A sign answer's identity: each group's lens and what it names — the
    # card's name or glyph, or a reading list's characters.
    def sign_ids(record, _tool)
      groups = record["groups"] || [{ "as" => record["as"], "answer" => record }]
      groups.map { |group| [group["as"], sign_names(group["answer"] || record)] }
    end

    def sign_names(answer)
      return answer.fetch("matches").map { |m| m.fetch("glyph") } if answer["kind"] == "han-reading"

      card = answer["card"] || {}
      [card["name"] || card["glyph"] || answer["glyph"]]
    end

    def cli_sign_ids(out, record)
      sign_ids(JSON.parse(out), record)
    end
  end
end
