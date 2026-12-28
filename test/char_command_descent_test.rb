# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "support/letter_descent_shelf"

# `nabu char LETTER --descent`: a letter's descent across scripts — the
# chain up and the tree down, by script, each step with the entry it was
# read from, and the limits; --json prints the record the sign tool
# serves. Built on real records of the held Translingual extraction and
# the UCD fixture.
class CharCommandDescentTest < Minitest::Test
  include LetterDescentShelf

  def test_the_command_prints_the_chain_up_the_tree_down_and_the_limits
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[char 𐤀 --descent]) }
      assert_match(/\A𐤀  U\+10900  ·  Phoenician  ·  PHOENICIAN LETTER ALF/, out)
      assert_match(/up — to the earliest letter the entries name:/, out)
      assert_match(/^  𐤀 ← from 𓃾 \[Egyptian Hieroglyphs\] — A entry, etymology$/, out)
      assert_match(/^down — \d+ letters \(.*Old Italic 1.*\):$/, out)
      assert_match(/^  Α \(A, “alpha”\) ← derived from 𐤀 — 𐤀 entry \(wiktionary-phn\), descendants list; A entry/,
                   out, "the Phoenician entry's Descendants list and the Translingual A entry both state the step")
      assert_match(/^    𐌰 \[Gothic\] ← descendant Α — 𐤀 entry \(wiktionary-phn\), descendants list$/, out)
      assert_match(/^    א \[Hebrew\] ← /, out)
      assert_match(/— English Wiktionary's character entries: wiktionary-mul, wiktionary-phn \(attribution\)/, out)
      assert_match(/^    𐌀 \(a\) \[Old Italic\] ← from Α — /, out, "the tree is drawn by depth under each letter")
      assert_match(/not a ruling of the library/, out)
    end
  end

  def test_a_code_point_names_the_same_letter
    with_rig do |config|
      by_glyph, = with_config(config) { run_cli(%w[char 𐤀 --descent]) }
      by_code, = with_config(config) { run_cli(%w[char U+10900 --descent]) }
      assert_equal by_glyph, by_code
    end
  end

  def test_json_is_the_tools_record
    with_rig do |config|
      payload = JSON.parse(with_config(config) { run_cli(%w[char 𐌀 --descent --json]) }.first)
      assert_equal "letter-descent", payload["kind"]
      assert_equal(%w[Α 𐤀 𓃾], payload["up"].map { |edge| edge["parent"] })
      assert_equal "letter", payload.dig("descent", "kind")
      db = Nabu::Store.connect(config.catalog_path)
      tool = Nabu::MCP::Tools.new(catalog: db, fulltext: nil, ucd: Nabu::Ucd.load_default(config: config))
                             .call("nabu_char", { "query" => "𐌀", "descent" => true })
      served = JSON.parse(tool[:content].fetch(0).fetch(:text))
      assert_equal "nabu char 𐌀 --descent", served.delete("command"), "the tool names the command line's own words"
      assert_equal payload, served
      db.disconnect
    end
  end

  def test_a_letter_the_entries_say_nothing_of_says_so
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[char Ⱀ --descent]) }
      assert_match(/The held entries name no parent or child letter for Ⱀ\./, out)
    end
  end

  private

  def with_rig
    Dir.mktmpdir("nabu-char-descent") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: "(test)"
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      with_letter_descent_library(db)
      db.disconnect
      seed_ucd(config)
      yield config
    ensure
      Nabu::Ucd.reset!
    end
  end

  def seed_ucd(config)
    dir = File.join(config.canonical_dir, "ucd")
    FileUtils.mkdir_p(File.join(dir, "security"))
    fixture_dir = File.expand_path("fixtures/ucd", __dir__)
    FileUtils.cp_r(Dir[File.join(fixture_dir, "*.txt")], dir)
    FileUtils.mv(File.join(dir, "confusables.txt"), File.join(dir, "security", "confusables.txt"))
    Nabu::Ucd.reset!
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
