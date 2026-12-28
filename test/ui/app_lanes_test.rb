# frozen_string_literal: true

require "test_helper"
require "json"

module UI
  # One long tool call must not stop the local web server. A tool table
  # keeps per-call working state in itself (the search tool's counter and
  # total note), so two calls never share one table at the same time; the
  # parallels call runs on a table of its own (`slow_tools:`, its own read
  # handles), so every other screen answers while it runs. Pinned by
  # structure: the parallels call is held open inside its tool until the
  # test lets it go, and a search answers meanwhile.
  class AppLanesTest < Minitest::Test
    Request = Nabu::MCP::HttpTransport::Request

    OK = { content: [{ type: "text", text: JSON.generate({ "ok" => 1 }) }], isError: false }.freeze

    # A tool table whose parallels call waits for the test's word.
    class HeldTools
      attr_reader :entered

      def initialize
        @entered = Queue.new
        @release = Queue.new
      end

      def call(name, _arguments)
        if name == "nabu_parallels"
          @entered << true
          @release.pop
        end
        OK
      end

      def release! = @release << true
    end

    def post(path, payload)
      Request.new(verb: "POST", path: path, body: JSON.generate(payload),
                  headers: { "host" => "127.0.0.1:8790", "content-type" => "application/json" })
    end

    def test_a_search_answers_while_a_parallels_call_runs
      slow = HeldTools.new
      app = Nabu::UI::App.new(tools: HeldTools.new, slow_tools: slow, port: 8790)
      long = Thread.new { app.call(post("/api/parallels", { "urn" => "urn:a:1" })) }
      slow.entered.pop # the parallels call is inside its tool now

      quick = Thread.new { app.call(post("/api/search", { "query" => "arma" })) }
      assert_equal 200, quick.value.status, "the search answered while the parallels call was still running"
      assert long.alive?, "the parallels call is still held"

      slow.release!
      assert_equal 200, long.value.status
    end

    def test_with_one_table_calls_still_take_turns
      tools = HeldTools.new
      app = Nabu::UI::App.new(tools: tools, port: 8790)
      long = Thread.new { app.call(post("/api/parallels", { "urn" => "urn:a:1" })) }
      tools.entered.pop

      quick = Thread.new { app.call(post("/api/search", { "query" => "arma" })) }
      refute quick.join(0.2), "one table: the search waits its turn"
      tools.release!
      assert_equal 200, long.value.status
      assert_equal 200, quick.value.status
    end
  end
end
