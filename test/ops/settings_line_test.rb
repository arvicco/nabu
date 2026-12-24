# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/settings_line"

# The write-through of one two-level key of the settings overlay
# (Nabu::Ops::SettingsLine — `bin/nabu requests board PATH`): every other
# line stays byte for byte, the file keeps its mode, nothing of its
# content leaves in an error. The fixture file stands in for the overlay
# (which holds a secret token): the real one is never read here.
class SettingsLineTest < Minitest::Test
  L = Nabu::Ops::SettingsLine
  KEYS = %w[boards run_requests].freeze
  BODY = <<~YAML
    # the box's overlay
    email:
      download_token: "fixture-not-a-secret"   # kept verbatim
    alarm:
      command: [afplay, /System/Library/Sounds/Glass.aiff]
    boards:
      other: x
    tail: 1
  YAML

  def setup
    @tmp = Dir.mktmpdir("settings-line")
    @path = File.join(@tmp, "settings.yml")
  end

  def teardown
    FileUtils.rm_rf(@tmp)
  end

  def set(value) = L.new(path: @path).set!(keys: KEYS, value: value)

  def test_a_child_is_added_under_an_existing_parent_and_nothing_else_moves
    File.write(@path, BODY)
    File.chmod(0o600, @path)
    assert_equal :added, set(".docs/run-requests.md")
    lines = File.read(@path).lines
    assert_equal BODY.lines.size + 1, lines.size
    assert_equal ["boards:\n", "  run_requests: \".docs/run-requests.md\"\n", "  other: x\n"], lines[5, 3],
                 "inserted right under its parent, at the children's indent"
    assert_equal BODY.lines, lines.reject { |line| line.start_with?("  run_requests:") }, "every other line kept"
    assert_equal ".docs/run-requests.md", YAML.safe_load_file(@path).dig(*KEYS)
    assert_equal 0o600, File.stat(@path).mode & 0o777, "the file keeps its mode"
  end

  def test_an_existing_value_is_replaced_in_place
    File.write(@path, BODY.sub("  other: x\n", "  other: x\n  run_requests: old.md   \n"))
    before = File.read(@path).lines
    assert_equal :replaced, set("/abs/new.md")
    after = File.read(@path).lines
    changed = before.each_index.reject { |i| before[i] == after[i] }
    assert_equal [7], changed, "only the one line"
    assert_equal "/abs/new.md", YAML.safe_load_file(@path).dig(*KEYS)
  end

  def test_a_missing_parent_is_appended_and_a_missing_file_made
    File.write(@path, "tail: 1")
    assert_equal :added, set("board.md")
    assert_equal "tail: 1\nboards:\n  run_requests: board.md\n", File.read(@path)
    fresh = File.join(@tmp, "new", "settings.yml")
    L.new(path: fresh).set!(keys: KEYS, value: "board.md")
    assert_equal({ "boards" => { "run_requests" => "board.md" } }, YAML.safe_load_file(fresh))
    assert_equal 0o600, File.stat(fresh).mode & 0o777
  end

  def test_a_scalar_parent_or_an_unreadable_file_is_refused_without_its_content
    File.write(@path, "boards: a-secret-scalar\n")
    error = assert_raises(L::Error) { set("x.md") }
    refute_includes error.message, "a-secret-scalar"
    assert_equal "boards: a-secret-scalar\n", File.read(@path), "nothing written"
    File.write(@path, "token: [unclosed-secret\n")
    error = assert_raises(L::Error) { set("x.md") }
    refute_includes error.message, "unclosed-secret"
    assert_equal "the settings overlay does not read as a mapping now — nothing written", error.message
  end
end
