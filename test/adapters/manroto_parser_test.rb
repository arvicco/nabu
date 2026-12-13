# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Adapters::ManrotoParser — the manroto-lines family over the real
# three-fascicle trim of MANROTO.txt (see the fixture README).
class ManrotoParserTest < Minitest::Test
  PATH = File.join(Nabu::TestSupport.fixtures("manroto"), "MANROTO.txt")

  def fascicles = Nabu::Adapters::ManrotoParser.new.parse_file(PATH)

  def test_fascicles_are_keyed_by_reign_and_number_in_file_order
    assert_equal %w[101 243 311], fascicles.keys
    assert_equal([[1, 1], [2, 43], [3, 11]], fascicles.values.map { |f| [f.reign, f.number] })
  end

  def test_every_line_is_counted_overflow_lines_included
    assert_equal [193, 225, 132], fascicles.values.map(&:lines)
  end

  def test_records_split_on_the_record_mark_and_keep_their_first_locator
    taizu = fascicles.fetch("101")
    assert_equal %w[101000101 101000102], taizu.records.first(2).map(&:locator)
    assert_equal [true, false], taizu.records.first(2).map(&:heading)
    refute(taizu.records.any? { |record| record.text.start_with?("# ") }, "the record mark is markup")
  end

  def test_a_file_without_locators_is_a_parse_error
    Dir.mktmpdir do |dir|
      path = File.join(dir, "MANROTO.txt")
      File.binwrite(path, "no locator here\r\n")
      assert_raises(Nabu::ParseError) { Nabu::Adapters::ManrotoParser.new.parse_file(path) }
    end
  end
end
