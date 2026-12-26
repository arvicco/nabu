# frozen_string_literal: true

require "test_helper"

module MCP
  # The words the tool layer hands out. A note can reach a reader through
  # the page as well as an assistant, so it carries no development-phase
  # code, no talk of the protocol or of frozen contracts, and no tool name;
  # a tool's description (for assistants) may name tools but carries no
  # phase code either.
  class ToolsWordingTest < Minitest::Test
    PHASE_CODE = /\bP\d+(?:-\d+)?\b/
    TOOLS = Nabu::MCP::Tools

    def constants_ending(suffix)
      TOOLS.constants.select { |name| name.to_s.end_with?(suffix) }
                     .to_h { |name| [name, TOOLS.const_get(name)] }
                     .select { |_, value| value.is_a?(String) }
    end

    def schema_descriptions(node, out = [])
      case node
      when Hash
        node.each do |key, value|
          out << value if key.to_s == "description" && value.is_a?(String)
          schema_descriptions(value, out)
        end
      when Array then node.each { |value| schema_descriptions(value, out) }
      end
      out
    end

    def test_the_tool_layer_has_notes_to_check
      assert_operator constants_ending("_NOTE").size, :>=, 15
    end

    def test_no_note_carries_a_phase_code_or_internal_wording
      constants_ending("_NOTE").each do |name, text|
        refute_match PHASE_CODE, text, "#{name} carries a phase code"
        refute_match(/\bMCP\b/, text, "#{name} names the protocol")
        refute_match(/contract/i, text, "#{name} talks of contracts")
        refute_match(/\bnabu_[a-z]+/, text, "#{name} names a tool")
        refute_match(/the owner/, text, "#{name} speaks of the reader in the third person")
      end
    end

    def test_no_tool_description_carries_a_phase_code
      TOOLS.new(catalog: nil, fulltext: nil).definitions.each do |definition|
        texts = [definition.fetch(:description)] + schema_descriptions(definition.fetch(:inputSchema))
        texts.each { |text| refute_match PHASE_CODE, text, "#{definition[:name]}: #{text[0, 80]}" }
      end
    end
  end
end
