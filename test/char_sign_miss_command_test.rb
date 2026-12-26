# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# `nabu char NAME` for a sign name no held list carries: the miss is said
# the way the sign screen and the assistants' sign tool say it — the same
# note, the sign names nearest a mistyped one, and what the lookup takes —
# built by the one shared code (Query::SignCard.miss_payload). The tree
# carries the trimmed-real OSL fixture.
class CharSignMissCommandTest < Minitest::Test
  def test_a_mistyped_sign_name_is_answered_plainly_with_the_nearest_names
    with_sign_tree do |config|
      out, _err, status = with_config(config) { run_cli(%w[char MINN]) }
      assert_nil status
      assert_match(/^No sign is held under "MINN"\.$/, out)
      assert_match(/^Nearest sign names: .*MIN 𒈫/, out)
      assert_match(/cuneiform sign/, out, "what the lookup takes")
      refute_match(/resolved neither|OSL|Unikemet/, out, "no internal wording")
    end
  end

  def test_a_name_with_nothing_near_names_no_nearest_line
    with_sign_tree do |config|
      out, = with_config(config) { run_cli(%w[char qqqqqqqq]) }
      assert_match(/^No sign is held under "qqqqqqqq"\.$/, out)
      refute_match(/Nearest sign names/, out)
    end
  end

  def test_the_json_miss_carries_the_tools_keys
    with_sign_tree do |config|
      out, = with_config(config) { run_cli(%w[char MINN --json]) }
      body = JSON.parse(out)
      assert_nil body["card"]
      assert_equal [], body["candidates"], "the frozen keys are unchanged"
      assert_equal 'No sign is held under "MINN".', body.fetch("note")
      assert_includes body.fetch("nearest").map { |row| row.fetch("name") }, "MIN"
      assert_equal Nabu::Query::SignCard::TAKES, body.fetch("takes")
    end
  end

  # One code path: the sign tool answers the same miss record.
  def test_the_sign_tool_reads_the_same_wording
    assert_equal Nabu::Query::SignCard::NO_SIGN, Nabu::MCP::Tools::NO_SIGN_NOTE
    assert_equal Nabu::Query::SignCard::TAKES, Nabu::MCP::Tools::CHAR_TAKES
  end

  private

  def with_sign_tree
    Nabu::SignList.reset!
    Nabu::Hieroglyphs.reset!
    Dir.mktmpdir("nabu-sign-miss") do |root|
      canonical = File.join(root, "canonical")
      FileUtils.mkdir_p(File.join(canonical, "osl", "00lib"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl"),
                   File.join(canonical, "osl", "00lib", "osl.asl"))
      config = Nabu::Config.new(
        canonical_dir: canonical, db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: "(test)"
      )
      yield config
    end
  ensure
    Nabu::SignList.reset!
    Nabu::Hieroglyphs.reset!
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      exc = begin
        Nabu::CLI.start(argv)
        nil
      rescue SystemExit => e
        e
      end
      status = exc&.status
    end
    [out, err, status]
  end
end
