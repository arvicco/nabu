# frozen_string_literal: true

require "test_helper"
require "yaml"

module Site
  # The Tools page opens on one screen: a table of the reader's tasks, each
  # row the command, the assistant tool that answers the same question and an
  # example run on the live library. The operator's commands (sync, rebuild,
  # backup, the long runs, the run requests) live on their own page, "Running
  # a library". The guard keeps the two pages honest against the CLI itself:
  # every command `nabu --help` lists is named on one of them, every
  # assistant tool stands in the table, and the table names no command the
  # CLI does not have — so a new command cannot go undocumented silently.
  class ToolsPageTest < Minitest::Test
    ROOT = Nabu::Config::PROJECT_ROOT
    SITE = File.join(ROOT, "site")
    HEADER = "| Task | Command | Assistant tool | Example |"

    # The reader's commands the table must carry by name (the December 2026
    # review of the site: the tasks a newcomer comes for).
    READER = %w[search show define etym cognates concord align parallels cite lemma entity sense
                signs char place list status export server].freeze

    # Commands the table may name before they reach this branch's CLI: the
    # browser front end is built beside this page.
    FORTHCOMING = %w[server].freeze

    # Thor's own commands, listed by every help.
    BUILT_INS = %w[help tree].freeze

    def read(name) = File.read(File.join(SITE, name))
    def body(name) = read(name).sub(/\A---\n.*?\n---\n/m, "")

    def front_matter(name)
      YAML.safe_load(read(name)[/\A---\n(.*?)\n---\n/m, 1])
    end

    def table_rows
      lines = body("tools.md").lines.map(&:chomp)
      start = lines.index(HEADER)
      refute_nil start, "the Tools page carries the task table (#{HEADER})"
      # Liquid renders before Markdown, so a `relative_url` filter's pipe
      # never reaches the table: drop the tags before cutting the cells.
      lines.drop(start + 2).take_while { |line| line.start_with?("|") }
                           .map do |line|
        line.gsub(/\{\{.*?\}\}/,
                  "").split("|").map(&:strip).drop(1)
      end
    end

    def table_commands
      table_rows.flat_map { |row| row[1].scan(/`nabu ([a-z][a-z-]*)/).flatten }.uniq
    end

    def table_tools
      table_rows.flat_map { |row| row[2].scan(/`(nabu_[a-z_]+)`/).flatten }.uniq
    end

    # The root commands as `nabu --help` lists them, typed with dashes.
    def help_commands
      Nabu::CLI.all_commands.reject { |_, command| command.hidden? }
                            .keys.map { |name| name.tr("_", "-") } - BUILT_INS
    end

    def test_the_table_opens_the_page
      page = body("tools.md")
      assert_operator page.index(HEADER), :<, page.index("\n## "), "the table stands before the first section"
      assert_operator table_rows.size, :<=, 32, "one screen: the table stays short"
      table_rows.each do |row|
        assert_equal 4, row.size, "four cells: #{row.inspect}"
        assert_match(/`nabu /, row[3], "every row carries an example command: #{row.first}")
      end
    end

    def test_the_table_carries_every_reader_command
      missing = READER - table_commands
      assert_empty missing, "reader commands missing from the Tools table: #{missing.join(', ')}"
    end

    def test_every_command_of_the_help_is_on_tools_or_running
      running = body("running.md")
      unplaced = help_commands.reject do |name|
        table_commands.include?(name) || running.match?(%r{`(?:bin/)?nabu #{Regexp.escape(name)}\b})
      end
      assert_empty unplaced, "commands `nabu --help` lists that neither the Tools table nor the " \
                             "Running page names: #{unplaced.join(', ')}"
    end

    def test_the_table_names_only_real_commands
      unknown = table_commands - help_commands - FORTHCOMING
      assert_empty unknown, "the Tools table names commands the CLI does not have: #{unknown.join(', ')}"
    end

    def test_every_assistant_tool_stands_in_the_table
      tools = Nabu::MCP::Tools::TOOLS.keys
      assert_empty tools - table_tools, "assistant tools missing from the Tools table"
      assert_empty table_tools - tools, "the Tools table names assistant tools the server does not serve"
    end

    def test_the_browser_front_end_row
      row = table_rows.find { |cells| cells[1].include?("`nabu server") }
      refute_nil row, "the table carries the browser front end"
      assert_includes row.join(" "), "Nabu Server"
      assert_match(/local install/i, row.join(" "))
    end

    def test_the_operator_sections_moved_to_their_own_page
      tools = body("tools.md")
      refute_match(/^## (Maintenance|Stewardship)$/, tools)
      assert_equal "Running a library", front_matter("running.md").fetch("title")
      assert_equal "/running/", front_matter("running.md").fetch("permalink")
      running = body("running.md")
      %w[sync rebuild backup reconstruct runs requests health verify embed lemma-enrich].each do |command|
        assert_match(%r{`(?:bin/)?nabu #{command}\b}, running, "the Running page covers nabu #{command}")
      end
      assert_includes running, "docs/ops.md", "it points at the operations runbook"
    end

    def test_tools_quickstart_and_navigation_link_the_running_page
      link = "'/running/' | relative_url"
      assert_includes body("tools.md"), link
      assert_includes body("quickstart.md"), link
      nav = YAML.safe_load_file(File.join(SITE, "_config.yml")).fetch("nav")
      assert(nav.any? { |item| item.fetch("url") == "/running/" }, "the navigation links the Running page")
    end
  end
end
