# frozen_string_literal: true

require "test_helper"

module CLI
  # `nabu server` — the help screen, the loopback default and the explicit
  # flag a network bind needs (Nabu::UI::Launch holds the decisions, so
  # they are tested without binding a port or opening a browser).
  class ServerCommandTest < Minitest::Test
    def run_cli(argv)
      status = nil
      out, err = capture_io do
        Nabu::CLI.start(argv)
      rescue SystemExit => e
        status = e.status
      end
      [out, err, status]
    end

    def test_help_names_the_page_title_the_loopback_default_and_the_flags
      out, = run_cli(%w[help server])

      assert_match(/Nabu Server/, out)
      assert_match(/127\.0\.0\.1/, out)
      assert_match(/--port/, out)
      assert_match(/--no-browser/, out)
      assert_match(/--bind/, out)
      assert_match(/--open-to-network/, out)
      assert_match(/read-only/i, out)
    end

    def test_the_command_is_listed_in_the_main_help
      out, = run_cli(["help"])
      assert_match(/\bserver\b/, out)
    end

    def test_a_network_bind_without_the_flag_is_refused_before_anything_listens
      _out, err, status = run_cli(%w[server --bind 0.0.0.0 --no-browser])

      assert_equal 1, status
      assert_match(/--open-to-network/, err)
    end

    def test_loopback_is_the_default_bind
      assert_equal "127.0.0.1", Nabu::UI::Launch.bind_address(bind: nil, open_to_network: false)
      assert_equal "::1", Nabu::UI::Launch.bind_address(bind: "::1", open_to_network: false)
      assert_equal "localhost", Nabu::UI::Launch.bind_address(bind: "localhost", open_to_network: false)
    end

    def test_the_mcp_host_setting_does_not_carry_over
      ENV["NABU_MCP_HOST"] = "0.0.0.0"
      assert_equal "127.0.0.1", Nabu::UI::Launch.bind_address(bind: nil, open_to_network: false)
    ensure
      ENV.delete("NABU_MCP_HOST")
    end

    def test_a_network_bind_needs_the_explicit_flag
      assert_raises(Nabu::Error) { Nabu::UI::Launch.bind_address(bind: "0.0.0.0", open_to_network: false) }
      assert_raises(Nabu::Error) { Nabu::UI::Launch.bind_address(bind: "192.168.1.5", open_to_network: false) }
      assert_equal "0.0.0.0", Nabu::UI::Launch.bind_address(bind: "0.0.0.0", open_to_network: true)
    end

    def test_the_loopback_check_lists_the_host_names_and_the_open_bind_lifts_it
      assert_equal Nabu::MCP::HttpTransport::LOOPBACK_HOSTS, Nabu::UI::Launch.allowed_hosts("127.0.0.1")
      assert_nil Nabu::UI::Launch.allowed_hosts("0.0.0.0")
    end

    def test_a_network_bind_states_the_risk_first
      line = Nabu::UI::Launch.risk_line("0.0.0.0")
      assert_match(/0\.0\.0\.0/, line)
      assert_match(/other machines/, line)
      assert_nil Nabu::UI::Launch.risk_line("127.0.0.1")
    end

    def test_the_browser_is_opened_with_each_systems_own_command
      url = "http://127.0.0.1:8790/"
      assert_equal ["open", url], Nabu::UI::Launch.browser_command(url, host_os: "darwin23")
      assert_equal ["xdg-open", url], Nabu::UI::Launch.browser_command(url, host_os: "linux-gnu")
      assert_equal ["cmd", "/c", "start", "", url], Nabu::UI::Launch.browser_command(url, host_os: "mingw32")
    end

    def test_the_address_names_the_loopback_host_a_browser_can_reach
      assert_equal "http://127.0.0.1:8790/", Nabu::UI::Launch.address("127.0.0.1", 8790)
      assert_equal "http://[::1]:8790/", Nabu::UI::Launch.address("::1", 8790)
      assert_equal "http://127.0.0.1:8790/", Nabu::UI::Launch.address("0.0.0.0", 8790)
    end
  end
end
