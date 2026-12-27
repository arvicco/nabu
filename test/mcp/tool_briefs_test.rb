# frozen_string_literal: true

require "test_helper"

module MCP
  # What `tools/list` makes an assistant read before its first call: each
  # tool's description and every parameter description, held to a budget,
  # with the full text one help call away (`help: true` on any tool).
  class ToolBriefsTest < Minitest::Test
    BRIEFS = Nabu::MCP::ToolBriefs

    def tools = Nabu::MCP::Tools.new(catalog: nil, fulltext: nil)
    def definitions = tools.definitions

    def described(node, out = [])
      case node
      when Hash
        node.each do |key, value|
          out << value if key.to_s == "description" && value.is_a?(String)
          described(value, out)
        end
      when Array then node.each { |value| described(value, out) }
      end
      out
    end

    # The characters one served definition makes the assistant read.
    def size_of(definition)
      definition.fetch(:description).length + described(definition.fetch(:inputSchema)).sum(&:length)
    end

    def test_the_served_text_keeps_to_the_budget
      sizes = definitions.to_h { |definition| [definition[:name], size_of(definition)] }
      sizes.each do |name, size|
        assert_operator size, :<=, BRIEFS::TOOL_BUDGET, "#{name}: #{size} characters over the per-tool budget"
      end
      assert_operator sizes.values.sum, :<=, BRIEFS::TOTAL_BUDGET, "all tools: #{sizes.values.sum} characters"
    end

    def test_every_tool_has_a_brief_and_every_brief_names_a_real_parameter
      assert_equal Nabu::MCP::Tools::TOOLS.keys.sort, BRIEFS::BRIEFS.keys.sort
      BRIEFS::BRIEFS.each do |name, brief|
        known = Nabu::MCP::Tools::TOOLS.fetch(name).fetch(:input_schema).fetch(:properties).keys
        brief.fetch(:params).each_key { |key| assert_includes known, key, "#{name}: brief for a parameter it lacks" }
      end
    end

    # The routing line: the served description opens as the full one does,
    # so nothing an assistant needs to choose the tool is lost.
    def test_each_description_opens_with_the_full_descriptions_routing_line
      definitions.each do |definition|
        full = Nabu::MCP::Tools::TOOLS.fetch(definition[:name]).fetch(:description)
        served = definition.fetch(:description)
        shared = served.each_char.zip(full.each_char).take_while { |a, b| a == b }.size
        assert_operator shared, :>=, [full.index(". ") || full.length, 100].min,
                        "#{definition[:name]} keeps the opening of its full description"
        assert_operator served.length, :<, full.length, "#{definition[:name]} is shorter than its full text" unless
          definition[:name] == "nabu_status"
        assert_includes served, "help", "#{definition[:name]} names the help call"
      end
    end

    def test_every_tool_takes_help_and_every_parameter_keeps_a_description
      definitions.each do |definition|
        properties = definition.dig(:inputSchema, :properties)
        assert_equal "boolean", properties.dig(:help, :type), "#{definition[:name]} takes help"
        properties.each do |key, property|
          refute_empty property[:description].to_s.strip, "#{definition[:name]}.#{key} is described"
        end
      end
    end

    # The long text is not lost: help answers it whole.
    def test_help_answers_the_full_description_and_every_parameters_full_text
      Nabu::MCP::Tools::TOOLS.each do |name, tool|
        result = tools.call(name, { "help" => true })
        refute result[:isError], name
        text = result[:content].first[:text]
        assert_includes text, tool.fetch(:description), "#{name}: the full description"
        tool.fetch(:input_schema).fetch(:properties).each do |key, property|
          assert_includes text, "- #{key} (", "#{name}: #{key} listed"
          assert_includes text, property[:description].to_s, "#{name}: #{key}'s full text"
        end
      end
    end

    def test_help_ignores_other_arguments_and_names_bounds_and_choices
      text = tools.call("nabu_search", { "help" => true, "query" => "x", "nonsense" => 1 })[:content].first[:text]
      assert_match(/^- limit \(integer, 1–50, default 10\): /, text)
      assert_match(/^- license \(string, one of open, /, text)
      assert_match(/^- urn \(string, required\): /, tools.call("nabu_show", { "help" => true })[:content].first[:text])
    end

    def test_help_false_runs_the_tool_as_usual
      result = tools.call("nabu_status", { "help" => false })
      refute_includes result[:content].first[:text], "Parameters:"
    end
  end
end
