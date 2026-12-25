# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The dictionary pointer where a reader meets "no dictionary for this
# language": `define --lang xeb` and the `language xeb` card name the Ebla
# glossary, which the library files under Early Akkadian as Oracc tags it
# (config/dictionary_pointers.yml).
class DictionaryPointerCommandTest < Minitest::Test
  EBLA = "oracc-dcclt-ebla-akk-x-earakk"

  def test_define_lang_without_a_shelf_points_to_the_glossary
    with_ebla_shelf do |config|
      _out, err, status = with_config(config) { run_cli(%w[define en --lang xeb]) }
      assert_equal 1, status
      assert_match(/no Eblaite \(xeb\) dictionary of its own — the Ebla lexical lists' glossary is filed under /, err)
      assert_match(/#{EBLA} \(1 entries\); open it with --dictionary #{EBLA}/, err)
    end
  end

  def test_define_lang_without_a_pointer_keeps_the_shelf_list
    with_ebla_shelf do |config|
      _out, err, status = with_config(config) { run_cli(%w[define en --lang hit]) }
      assert_equal 1, status
      assert_match(/--lang must name a language the shelf can answer \(akk-x-earakk;/, err)
    end
  end

  def test_the_language_card_names_the_pointer
    with_ebla_shelf do |config|
      out, _err, status = with_config(config) { run_cli(%w[language xeb]) }
      assert_nil status
      line = out.lines.drop_while { |l| !l.start_with?("  dictionary:") }.join.gsub(/\s+/, " ")
      assert_match(/\A dictionary: no Eblaite \(xeb\) dictionary of its own — .*#{EBLA} \(1 entries\)/, line)
    end
  end

  private

  def with_ebla_shelf
    Dir.mktmpdir("nabu-pointer") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      FileUtils.mkdir_p([config.db_dir, config.config_dir])
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      source = db[:sources].insert(slug: "oracc", name: "Oracc", adapter_class: "X", license_class: "open")
      id = db[:dictionaries].insert(source_id: source, slug: EBLA, language: "akk-x-earakk",
                                    title: "DCCLT Ebla glossary")
      db[:dictionary_entries].insert(dictionary_id: id, urn: "urn:nabu:dict:#{EBLA}:en", entry_id: "en",
                                     key_raw: "en", headword: "en", headword_folded: "en",
                                     gloss: "lord", body: "lord", content_sha256: "x")
      cdli = db[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "X", license_class: "open")
      db[:source_stats_languages].insert(source_id: cdli, language: "xeb", documents: 1, passages: 3)
      db.disconnect
      yield config
    end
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
