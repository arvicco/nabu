# frozen_string_literal: true

require "json"
require "test_helper"
require "tmpdir"

# The two reader tasks behind the colonial-spelling reading, run as the
# reader runs them: the Popol Wuj's opening typed as printed transcriptions
# give it, and the Huarochirí manuscript's opening typed in its own
# spelling, on an on-disk catalog and a built index. The passages are the
# held texts verbatim.
class ColonialSpellingCliTest < Minitest::Test
  POPOL_WUJ_OPENING = "ARE V XE OHER Ꜩih varal Quiche vbi."
  HUAROCHIRI_2 = "Runa Indio ñiŝqap machunkuna ñawpa pacha qillqakta yaĉanman karqan chayqa, hinantin " \
                 "kawsaŝqankunapaŝ manam kanankamapaŝ chinkaykuq hinachu kanman."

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

  def with_library
    Dir.mktmpdir("nabu-colonial") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      seed(catalog)
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext, alignments: nil)
      fulltext.disconnect
      catalog.disconnect
      with_config(config) { yield root }
    end
  end

  def seed(catalog)
    add(catalog, "popolwuj", "urn:nabu:popolwuj:ximenez", "quc", POPOL_WUJ_OPENING, "p01", {})
    add(catalog, "langas", "urn:nabu:langas:59", "qwc", HUAROCHIRI_2, "2",
        { "text_layer" => "transliteration" })
  end

  def add(catalog, slug, doc_urn, language, text, suffix, metadata)
    source = catalog[:sources].insert(slug: slug, name: slug, adapter_class: "X", license_class: "open")
    document = catalog[:documents].insert(source_id: source, urn: doc_urn, title: slug, language: language,
                                          content_sha256: "x", revision: 1, withdrawn: false,
                                          metadata_json: JSON.generate(metadata))
    catalog[:passages].insert(
      document_id: document, urn: "#{doc_urn}:#{suffix}", sequence: 0, language: language, text: text,
      text_normalized: Nabu::Normalize.search_form(text, language: language),
      content_sha_raw: "x", revision: 1, withdrawn: false, annotations_json: "{}"
    )
  end

  def test_the_popol_wuj_opening_answers_with_its_reading_in_the_standard_letters
    with_library do
      out, _err, status = run_cli(["search", "oher tzih", "--source", "popolwuj", "--limit", "20"])
      assert_nil status
      assert_match(/^urn:nabu:popolwuj:ximenez:p01 \[quc\]  · open$/, out)
      # Each matched word carries its own mark, the Parra-letter word too.
      assert_match(/^  in standard letters: ARE V XE ⟪OHER⟫ ⟪Tzih⟫ varal Quiche vbi\.$/, out,
                   "the hit spells the Parra letters out")
      assert_match(/(?i)are\W*[uv]\W*xe\W*oher\W*tzih/, out)
    end
  end

  def test_a_hit_without_parra_letters_carries_no_reading_line
    with_library do
      out, = run_cli(["search", "machoncuna ñaupa pacha", "--source", "langas"])
      assert_match(/^urn:nabu:langas:59:2 \[qwc\]  · open$/, out,
                   "the manuscript's spelling reaches the transliteration")
      refute_match(/in standard letters/, out)
    end
  end

  def test_the_card_says_which_spelling_is_held
    with_library do
      out, = run_cli(["show", "urn:nabu:langas:59"])
      assert_match(/^  spelling: the editors' normalised transliteration — the document's own spelling is not held$/,
                   out)
      out, = run_cli(["show", "urn:nabu:popolwuj:ximenez"])
      refute_match(/spelling:/, out, "a document held in its own spelling says nothing")
    end
  end
end
