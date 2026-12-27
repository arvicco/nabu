# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu char` reads an input through every lens that answers (the shared
# Query::SignLookup the sign tool and the sign screen use): "qi" is a value
# of the cuneiform sign KIN (the kin-excerpt osl fixture) AND the Mandarin
# reading of 棄 (the unihan fixture), so both groups print, each under a
# one-line header, and the answer says how to narrow. --as names one lens.
class CharQualifiersCommandTest < Minitest::Test
  def test_qi_prints_both_groups_and_says_how_to_narrow
    with_kin_and_unihan do |config|
      out, _err, status = with_config(config) { run_cli(%w[char qi]) }
      assert_nil status
      lines = out.lines.map(&:chomp)
      assert_match(/\Aqi answers in 2 ways: cuneiform value · Han reading/, lines.first)
      assert_match(/--as cuneiform-value/, out)
      assert_match(/--as han-reading/, out)
      assert_includes lines, "== cuneiform value: KIN =="
      assert_includes lines, "== Han reading: 1 Han character read qi =="
      assert_match(/𒆥  KIN  ·  U\+121A5/, out, "the cuneiform group carries its card")
      assert_match(/棄 qì/, out, "the reading group lists its characters")
    end
  end

  def test_as_han_reading_shows_the_characters_and_no_cuneiform
    with_kin_and_unihan do |config|
      out, = with_config(config) { run_cli(%w[char qi --as han-reading]) }
      assert_match(/棄 qì/, out)
      refute_match(/KIN|𒆥/, out)
      old, = with_config(config) { run_cli(%w[char qi --as reading]) }
      assert_equal out, old, "the older word names the same lens"
    end
  end

  def test_as_cuneiform_value_shows_kin_only
    with_kin_and_unihan do |config|
      out, = with_config(config) { run_cli(%w[char qi --as cuneiform-value]) }
      assert_match(/\A𒆥  KIN  ·  U\+121A5/, out)
      refute_match(/棄/, out)
    end
  end

  def test_as_sign_name_reads_no_value
    with_kin_and_unihan do |config|
      out, = with_config(config) { run_cli(%w[char qi --as sign-name]) }
      assert_match(/No cuneiform sign name or sign-list number "qi" is held/, out)
      assert_match(/\A𒆥  KIN/, with_config(config) { run_cli(%w[char KIN --as sign-name]) }.first)
    end
  end

  def test_the_grouped_json_keeps_the_first_lens_keys_and_adds_the_groups
    with_kin_and_unihan do |config|
      out, = with_config(config) { run_cli(%w[char qi --json]) }
      payload = JSON.parse(out)
      assert_equal "KIN", payload.dig("card", "name")
      assert_equal(%w[cuneiform-value han-reading], payload.fetch("groups").map { |g| g["as"] })
    end
  end

  def test_a_tone_digit_narrows_the_reading
    with_kin_and_unihan do |config|
      out, = with_config(config) { run_cli(%w[char qi4 --as han-reading]) }
      assert_match(/棄 qì/, out)
    end
  end

  def test_an_unknown_qualifier_names_the_vocabulary
    with_kin_and_unihan do |config|
      _out, err, status = with_config(config) { run_cli(%w[char qi --as klingon]) }
      assert_equal 1, status
      assert_match(/cuneiform-value · sign-name · hieroglyph · han · han-reading · identity/, err)
    end
  end

  def test_help_lists_the_qualifiers
    out, = run_cli(%w[help char])
    Nabu::Query::SignLookup::QUALIFIERS.each_key { |word| assert_includes out, word }
  end

  private

  def with_kin_and_unihan
    Nabu::SignList.reset!
    Dir.mktmpdir("nabu-qualifiers") do |root|
      canonical = File.join(root, "canonical")
      FileUtils.mkdir_p(File.join(canonical, "osl", "00lib"))
      FileUtils.cp(File.join(Nabu::TestSupport.fixtures("osl"), "kin-excerpt.asl"),
                   File.join(canonical, "osl", "00lib", "osl.asl"))
      config = Nabu::Config.new(canonical_dir: canonical, db_dir: File.join(root, "db"),
                                sources_path: File.join(root, "sources.yml"), config_path: "(test)")
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = Nabu::Store::Source.create(slug: "unihan", name: "unihan", adapter_class: "Nabu::Adapters::Unihan",
                                          license_class: "open")
      Nabu::Store::DictionaryLoader.new(db: db, source: source)
                                   .load_from(Nabu::Adapters::Unihan.new, workdir: Nabu::TestSupport.fixtures("unihan"))
      db.disconnect
      yield config
    end
  ensure
    Nabu::SignList.reset!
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
