# frozen_string_literal: true

require "test_helper"

module MCP
  # An error no tool expected is answered as a plain tool error at the
  # one dispatch every surface goes through (Tools#call): the stdio
  # server, the HTTP transport and the pages all get a message, never a
  # crash, a dead server or a stack trace.
  class ToolsDispatchRescueTest < Minitest::Test
    def broken_tools
      Nabu::MCP::Tools.new(catalog: -> { raise NoMethodError, "undefined method 'fetch' for nil" }, fulltext: nil)
    end

    def test_an_unexpected_error_is_a_plain_tool_error
      result = broken_tools.call("nabu_list", { "browse" => "authors" })

      assert result[:isError]
      text = result.dig(:content, 0, :text)

      assert_equal "nabu_list failed: undefined method 'fetch' for nil", text
      refute_match(/\.rb:\d+/, text, "no stack trace")
    end

    def test_every_tool_is_covered_by_the_one_rescue
      tools = broken_tools
      Nabu::MCP::Tools::TOOLS.each_key do |name|
        result = tools.call(name, {})
      rescue Nabu::MCP::Tools::InvalidArguments
        next # a refusal before any store is touched: the self-correction path, as before
      else
        refute_match(/\.rb:\d+/, result.dig(:content, 0, :text).to_s, name)
      end
    end

    def test_argument_refusals_still_travel_as_refusals
      assert_raises(Nabu::MCP::Tools::InvalidArguments) { broken_tools.call("nabu_list", { "zeta" => 1 }) }
      assert_raises(Nabu::MCP::Tools::UnknownTool) { broken_tools.call("nabu_nothing", {}) }
    end

    def test_the_server_answers_and_lives_on
      server = Nabu::MCP::Server.new(tools: broken_tools)
      server.handle_line(JSON.generate({ jsonrpc: "2.0", id: 1, method: "initialize",
                                         params: { protocolVersion: "2025-11-25" } }))
      reply = JSON.parse(server.handle_line(JSON.generate({ jsonrpc: "2.0", id: 2, method: "tools/call",
                                                            params: { name: "nabu_status", arguments: {} } })))

      assert reply.dig("result", "isError")
      assert_match(/\Anabu_status failed: /, reply.dig("result", "content", 0, "text"))
      ping = JSON.parse(server.handle_line(JSON.generate({ jsonrpc: "2.0", id: 3, method: "ping" })))

      assert_equal({}, ping["result"])
    end
  end
end
