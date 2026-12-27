# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu char` on a name that is BOTH a cuneiform sign name and an Egyptian
# sign code. F10 is the OSL sign F₁₀ (its name folds from the ASCII "F10")
# and the Gardiner/JSesh code F10 (U+13B83 at Unicode 18.0). Every lens
# that answers is shown (the sign lookup's grouped answer): the cuneiform
# card first, then the hieroglyph's, each under its header — this replaced
# the single line that once named the hieroglyph under the cuneiform card.
# Canonical trees are built from the trimmed-real osl F₁₀ excerpt and
# unikemet fixtures.
class CharNameCollisionTest < Minitest::Test
  def test_both_readings_of_the_name_are_shown_as_groups
    with_sign_tree do |config|
      out, _err, status = with_config(config) { run_cli(%w[char F10]) }
      assert_nil status
      lines = out.lines.map(&:chomp)
      assert_match(/\AF10 answers in 2 ways: cuneiform sign name · hieroglyph/, lines.first)
      cuneiform = lines.index("== cuneiform sign name: F₁₀ ==")
      hieroglyph = lines.index("== hieroglyph (Gardiner code): \u{13B83} F10 ==")
      assert cuneiform && hieroglyph && cuneiform < hieroglyph, "the cuneiform card first, then the hieroglyph"
      assert_equal "F₁₀  ·  unencoded", lines[cuneiform + 1]
      assert_match(%r{U\+13B83  ·  F10 \(Gardiner/JSesh\)}, lines[hieroglyph + 1])
    end
  end

  def test_each_qualifier_narrows_to_its_card
    with_sign_tree do |config|
      out, = with_config(config) { run_cli(%w[char F10 --as sign-name]) }
      assert_match(/\AF₁₀  ·  unencoded$/, out)
      refute_match(/U\+13B83/, out)
      glyph, = with_config(config) { run_cli(%w[char F10 --as hieroglyph]) }
      assert_match(%r{\A\u{13B83}  U\+13B83  ·  F10 \(Gardiner/JSesh\)}, glyph)
    end
  end

  def test_the_glyph_named_on_the_line_reaches_the_hieroglyph_card
    with_sign_tree do |config|
      out, _err, status = with_config(config) { run_cli(%w[char 𓮃]) }
      assert_nil status
      assert_match(%r{U\+13B83  ·  F10 \(Gardiner/JSesh\)}, out)
    end
  end

  def test_the_json_contract_is_unchanged
    with_sign_tree do |config|
      out, = with_config(config) { run_cli(%w[char F10 --json]) }
      payload = JSON.parse(out)
      assert_equal "F₁₀", payload.dig("card", "name"), "the first lens's card keys keep their shape"
      assert_equal(%w[sign-name hieroglyph], payload.fetch("groups").map { |g| g["as"] }, "the groups are additive")
    end
  end

  def test_a_code_with_no_cuneiform_namesake_carries_no_line
    with_sign_tree do |config|
      out, _err, status = with_config(config) { run_cli(%w[char G5]) }
      assert_nil status
      refute_match(/also an Egyptian hieroglyph code/, out)
      assert_match(%r{G5 \(Gardiner/JSesh\)}, out)
    end
  end

  private

  def with_sign_tree
    reset_seams!
    Dir.mktmpdir("nabu-collision") do |root|
      canonical = File.join(root, "canonical")
      FileUtils.mkdir_p(File.join(canonical, "osl", "00lib"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "f10-excerpt.asl"),
                   File.join(canonical, "osl", "00lib", "osl.asl"))
      FileUtils.mkdir_p(File.join(canonical, "unikemet"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt"),
                   File.join(canonical, "unikemet", "Unikemet.txt"))
      config = Nabu::Config.new(
        canonical_dir: canonical, db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: "(test)"
      )
      yield config
    end
  ensure
    reset_seams!
  end

  def reset_seams!
    Nabu::SignList.reset!
    Nabu::Hieroglyphs.reset!
    Nabu::JseshSigns.reset!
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
