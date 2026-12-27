# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu char ᚠ` / `nabu char ᚁ`: the generic sign card prints the library's
# own notes on the sign — the Translingual Wiktionary entry (name, value,
# descent, with the shelf named) and the held texts about the script (the
# Old English Rune Poem at the rune's stanza, In Lebor Ogaim for ogham) —
# and --json carries them under "unicode". Built on the real wiktionary-mul
# and UCD fixtures and two store rows carrying the texts' real URNs.
class CharCommandNotesTest < Minitest::Test
  def test_a_rune_card_prints_its_translingual_entry_and_its_rune_poem_stanza
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[char ᚠ --long]) }
      assert_match(/RUNIC LETTER FEHU FEOH FE F/, out)
      assert_match(/Wiktionary \(Translingual\): A letter of the Runic alphabet/, out)
      assert_match(/name: \*fehu \(“cattle”\)/, out)
      assert_match(%r{value: /ɸ/ or /f/}, out)
      assert_match(/descent: Probably from the Etruscan 𐌅/, out)
      assert_match(/English Wiktionary, Translingual section \(wiktionary-mul\)/, out)
      assert_match(/The Rune Poem \(Old English\)/, out)
      assert_match(/read: nabu show urn:nabu:aspr:A12:1 \(its stanza\)/, out)
    end
  end

  def test_an_ogham_card_links_in_lebor_ogaim
    with_rig do |config|
      out, = with_config(config) { run_cli(%w[char ᚁ]) }
      assert_match(/value: Latin letter B/, out)
      assert_match(/In Lebor Ogaim/, out)
      assert_match(/read: nabu show urn:nabu:celt:G502003:1\.3\.1/, out)
    end
  end

  def test_the_json_card_carries_the_notes
    with_rig do |config|
      payload = JSON.parse(with_config(config) { run_cli(%w[char ᚠ --json]) }.first)
      assert_equal ["*fehu (“cattle”)"], payload.dig("unicode", "translingual", 0, "names")
      assert_equal "urn:nabu:aspr:A12:1", payload.dig("unicode", "texts", 0, "passage")
    end
  end

  private

  def with_rig
    Dir.mktmpdir("nabu-char-notes") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: "(test)"
      )
      FileUtils.mkdir_p(config.db_dir)
      db = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(db)
      Nabu::Store.setup!(db)
      seed_catalog(db)
      db.disconnect
      seed_ucd(config)
      yield config
    ensure
      Nabu::Ucd.reset!
    end
  end

  def seed_catalog(db)
    shelf = Nabu::Store::Source.create(slug: "wiktionary-mul", name: "wiktionary-mul",
                                       adapter_class: "Nabu::Adapters::WiktionaryMul", license_class: "attribution")
    Nabu::Store::DictionaryLoader.new(db: db, source: shelf)
                                 .load_from(Nabu::Adapters::WiktionaryMul.new,
                                            workdir: Nabu::TestSupport.fixtures("wiktionary-mul"))
    store_text(db, "aspr", "urn:nabu:aspr:A12", "urn:nabu:aspr:A12:1", "F byþ frofur fira gehwylcum.")
    store_text(db, "celt", "urn:nabu:celt:G502003", "urn:nabu:celt:G502003:1.3.1", "OGAM")
  end

  def store_text(db, slug, document, passage, text)
    source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: "attribution")
    id = db[:documents].insert(source_id: source.id, urn: document, title: document, content_sha256: "x")
    db[:passages].insert(document_id: id, urn: passage, sequence: 1, text: text, text_normalized: text.downcase,
                         content_sha_raw: "x")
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
