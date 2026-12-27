# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `nabu define`'s stage section: after the entries, the word joined to the
# dictionaries of its other stages (Query::WordStages), each joined entry
# in the define header format with the edge that joined it. Real
# wiktionary-ang and wiktionary-enm fixtures: Old English *word* lists
# Middle English *word* among its descendants, and the Middle English
# entry states it is inherited from the Old English word.
class DefineStagesTest < Minitest::Test
  def run_cli(argv)
    status = nil
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  # Old High German kuning as the live shelf holds it: its descendant list
  # names Middle High German künic/künec and German König; König sits on a
  # shelf filed under deu; no Middle High German entry for the word.
  def seed_german_king(catalog)
    source = catalog[:sources].get(:id)
    entry = lambda do |slug, language, headword, folded|
      dict = catalog[:dictionaries].where(slug: slug).get(:id) ||
             catalog[:dictionaries].insert(source_id: source, slug: slug, title: "Test #{language}", language: language)
      catalog[:dictionary_entries].insert(dictionary_id: dict, entry_id: headword,
                                          urn: "urn:nabu:dict:#{slug}:#{headword}", key_raw: headword,
                                          headword: headword, headword_folded: folded, body: headword,
                                          gloss: "king", content_sha256: "x", withdrawn: false)
    end
    kuning = entry.call("test-goh", "goh", "kuning", "kuning")
    entry.call("test-deu", "deu", "König", "konig")
    [%w[gmh künic kunic], %w[de König konig], %w[gmh künec kunec]].each_with_index do |(language, word, folded), seq|
      catalog[:dictionary_reflexes].insert(dictionary_entry_id: kuning, seq: seq, lang_code: language,
                                           language: language, word: word, word_folded: folded)
    end
  end

  def test_an_entryless_rung_prints_in_line_between_held_stages
    with_library(german: true) do
      out, _err, _status = run_cli(%w[define kuning --lang goh])
      section = out[/^the same word in its other stages.*\z/m] || flunk("no stage section:\n#{out}")
      rung = section.index("künic, künec [gmh] — no entry held") || flunk("no rung line:\n#{section}")
      german = section.index("König [deu] — ") || flunk("no German entry:\n#{section}")
      assert_operator rung, :<, german, "the line reads OHG → MHG → NHG"
      assert_includes section, "later stage: künic, künec [gmh] are listed among the descendants of kuning [goh]"
    end
  end

  def with_library(registry: true, german: false)
    Dir.mktmpdir("nabu-define-stages") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      FileUtils.mkdir_p(config.canonical_dir)
      if registry
        FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(config.canonical_dir, "nabu-lects"))
      end
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      { "ang" => Nabu::Adapters::WiktionaryAng, "enm" => Nabu::Adapters::WiktionaryEnm }.each do |code, adapter|
        source = Nabu::Store::Source.create(slug: "wiktionary-#{code}", name: "Wiktionary #{code}",
                                            adapter_class: adapter.name, license: "CC-BY-SA + GFDL",
                                            license_class: "attribution")
        Nabu::Store::DictionaryLoader.new(db: catalog, source: source)
                                     .load_from(adapter.new, workdir: Nabu::TestSupport.fixtures("wiktionary-#{code}"))
      end
      seed_german_king(catalog) if german
      catalog.disconnect
      with_config(config) { yield config }
    end
  end

  def test_an_old_english_word_prints_its_middle_english_entry_joined
    with_library do
      out, _err, status = run_cli(%w[define word --lang ang])
      assert_nil status
      section = out[/^the same word in its other stages.*\z/m] || flunk("no stage section:\n#{out}")
      assert_match(/^word \[enm\] — .*  urn:nabu:dict:wiktionary-enm:word:noun:1$/, section)
      assert_includes section, "later stage: word [enm] is inherited from word [ang] (a stated etymology)"
    end
  end

  def test_a_middle_english_word_prints_its_old_english_entries_joined
    with_library do
      out, _err, _status = run_cli(%w[define word --lang enm])
      section = out[/^the same word in its other stages.*\z/m] || flunk("no stage section:\n#{out}")
      assert_match(/^word \[ang\] — .*  urn:nabu:dict:wiktionary-ang:word:noun:1$/, section)
      assert_match(/earlier stage: word \[enm\] is inherited from word \[ang\]/, section)
    end
  end

  def test_without_the_registry_the_stated_edges_still_join
    with_library(registry: false) do
      out, _err, _status = run_cli(%w[define word --lang ang])
      assert_match(/^word \[enm\] — /, out)
    end
  end

  def test_one_dictionary_scope_prints_no_stage_section
    with_library do
      out, _err, _status = run_cli(%w[define word --dictionary wiktionary-ang])
      refute_match(/other stages/, out)
    end
  end
end
