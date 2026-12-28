# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "support/sign_search_shelves"

# `nabu char --as component|sense|<language>`: signs searched, printed from
# the same lookup the sign tool and the sign screen use — one counted list
# grouped by script, each sign named as its card is opened.
class CharSearchCommandTest < Minitest::Test
  include SignSearchShelves

  def test_component_lists_every_character_containing_it
    with_sign_library do |config|
      out, _err, status = with_config(config) { run_cli(%w[char 木亠 --as component]) }
      assert_nil status
      lines = out.lines.map(&:chomp)
      assert_equal "2 Han characters contain 木 and 亠", lines.first
      assert_includes lines, "Han characters (2):"
      assert_match(/棄 ⿳亠厶⿻廿木/, out, "each character beside its decomposition")
      assert_match(/nabu char SIGN/, out)
    end
  end

  def test_sense_is_one_list_grouped_by_script
    with_sign_library do |config|
      out, = with_config(config) { run_cli(%w[char water --as sense]) }
      assert_match(/\A2 signs mean water — Egyptian hieroglyphs 1 · Han characters 1$/, out)
      assert_match(/^Egyptian hieroglyphs \(1\):$/, out)
      assert_match(/瀾  Baxter–Sagart gloss: water in which rice has been washed/, out)
    end
  end

  def test_a_word_no_lens_holds_is_searched_by_sense_under_any
    with_sign_library do |config|
      out, = with_config(config) { run_cli(%w[char brother]) }
      assert_match(/\A1 cuneiform sign means brother$/, out)
    end
  end

  def test_a_cantonese_reading_and_its_json
    with_sign_library do |config|
      out, = with_config(config) { run_cli(%w[char jat1 --as cantonese --json]) }
      body = JSON.parse(out)
      assert_equal "sign-search", body["kind"]
      assert_equal "cantonese", body["language"]
      assert_equal(["一"], body["scripts"].first["hits"].map { |hit| hit["sign"] })
    end
  end

  def test_a_search_finding_nothing_says_so
    with_sign_library do |config|
      out, = with_config(config) { run_cli(%w[char zzzz --as sense]) }
      assert_equal "No held sign has a gloss meaning zzzz.", out.strip
    end
  end

  private

  def with_sign_library
    with_sign_canonical do |canonical|
      Dir.mktmpdir("nabu-sign-search") do |root|
        config = Nabu::Config.new(canonical_dir: canonical, db_dir: File.join(root, "db"),
                                  sources_path: File.join(root, "sources.yml"), config_path: "(test)")
        FileUtils.mkdir_p(config.db_dir)
        db = Nabu::Store.connect(config.catalog_path)
        Nabu::Store.migrate!(db)
        Nabu::Store.setup!(db)
        load_sign_shelves(db)
        Nabu::Store::SignSearch.rebuild!(catalog: db, canonical_dir: canonical)
        db.disconnect
        yield config
      end
    end
  ensure
    Nabu::SignList.reset!
    Nabu::CdliSignReadings.reset!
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
