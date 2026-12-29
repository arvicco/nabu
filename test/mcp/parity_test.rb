# frozen_string_literal: true

require "test_helper"
require "nabu/mcp/parity"

module MCP
  # The parity of the command line and the assistant's tools, generated
  # from the two option lists (Nabu::MCP::Parity): every option one side
  # has and the other lacks carries a reason in config/mcp_parity.yml, or
  # this test names it.
  class ParityTest < Minitest::Test
    def parity = @parity ||= Nabu::MCP::Parity.load

    def test_every_gap_is_declared_with_its_reason
      missing = parity.undeclared.map { |cell| "#{cell.tool} #{cell.side}-only #{cell.name}" }

      assert_empty missing, "declare each gap in config/mcp_parity.yml with its reason (or close it)"
    end

    def test_no_declared_gap_outlives_the_option_lists
      stale = parity.stale.map { |gap| "#{gap.tool} #{gap.side}-only #{gap.name}" }

      assert_empty stale, "a gap declared in config/mcp_parity.yml that both sides now share: remove it"
    end

    def test_every_tool_is_paired_with_a_real_command
      assert_empty parity.unpaired, "pair each tool with its command in config/mcp_parity.yml"
    end

    def test_every_reader_command_is_answered_by_a_tool_or_says_why_not
      assert_empty parity.commands_without_reason(Nabu::ReaderCommands::NAMES)
    end

    def test_the_closed_page_gaps_are_shared_options_now
      both = parity.cells.select { |cell| cell.side == :both }.map { |cell| [cell.tool, cell.name] }

      [%w[nabu_concord offset], %w[nabu_show max_passages], %w[nabu_char limit], %w[nabu_char offset],
       %w[nabu_etym entry], %w[nabu_etym expand], %w[nabu_list offset], %w[nabu_list author]].each do |pair|
        assert_includes both, pair
      end
    end

    # The law itself: a tool argument the command lacks, with no reason
    # given, is named.
    def test_an_undeclared_argument_is_caught
      tools = Nabu::MCP::Tools::TOOLS.merge(
        "nabu_place" => Nabu::MCP::Tools::TOOLS.fetch("nabu_place").merge(
          input_schema: { properties: { query: {}, radius_km: {} } }
        )
      )
      fresh = Nabu::MCP::Parity.load(tools: tools)

      assert_equal([%w[nabu_place radius_km tool]],
                   fresh.undeclared.map { |cell| [cell.tool, cell.name, cell.side.to_s] })
    end

    def test_the_table_is_markdown_with_every_tool_and_reason
      table = parity.markdown(reader_commands: Nabu::ReaderCommands::NAMES)

      Nabu::MCP::Tools::TOOLS.each_key { |tool| assert_includes table, "| `#{tool}` |" }
      assert_includes table, "| `nabu vocab` |"
      refute_includes table, "**undeclared**"
    end
  end
end
