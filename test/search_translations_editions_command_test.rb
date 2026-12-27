# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# `nabu search --translations QUERY` over SIBLING translation editions: the
# English Perseus editions beside the Greek (registry `translations: true`)
# answer the query, and each hit is the ORIGINAL passage the matching
# English line is aligned to — the pairing `show --parallel` draws. An
# on-disk catalog loaded from the real Perseus fixture, the reference
# index rebuild over it, then the rendered output.
class SearchTranslationsEditionsCommandTest < Minitest::Test
  ILIAD_GRC = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
  ILIAD_ENG = "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4"

  REGISTRY = <<~YAML
    perseus-greek:
      adapter: Nabu::Adapters::Perseus
      siblings: cts
      translations: true
  YAML

  def test_an_english_word_finds_the_greek_line_with_its_english
    with_editions_corpus do |config|
      out, _err, status = with_config(config) { run_cli(%w[search anger --translations --lang grc]) }
      assert_nil status
      assert_match(/^#{Regexp.escape(ILIAD_GRC)}:1\.1 \[grc\]/, out, "the hit names the ORIGINAL passage")
      assert_match(/^  eng: Sing, O goddess, the \[anger\]/, out, "the matching English rides under it")
      assert_match(/^  from: #{Regexp.escape(ILIAD_ENG)}:1\.1 \(Samuel Butler\) · covers 1\.1–2\.19$/, out)
      assert_match(/^  original: μῆνιν ἄειδε/, out)
      assert_match(/1 hit in sibling translation editions/, out)
      assert_match(/--parallel/, out, "the footer says how to see the two side by side")
      assert_match(/^sibling translation editions searched: perseus-greek 3$/, out)
      refute_match(/no matches/, out)
    end
  end

  def test_both_lanes_name_their_scope_on_a_miss
    with_editions_corpus do |config|
      out, = with_config(config) { run_cli(%w[search zzzz --translations --lang grc]) }
      assert_match(/^no matches$/, out)
      assert_match(/^translations index covers:/, out)
      assert_match(/^sibling translation editions searched: perseus-greek 3$/, out)
    end
  end

  def test_the_lang_filter_is_the_originals_language
    with_editions_corpus do |config|
      out, = with_config(config) { run_cli(%w[search anger --translations --lang lat]) }
      assert_match(/^no matches$/, out)
      assert_match(/^sibling translation editions searched: none for this language$/, out)
    end
  end

  # The annotation-held lane absent, the editions lane still answers: the
  # missing lane is a note naming its build command, never a scan and
  # never the whole command's failure.
  def test_an_absent_annotation_lane_is_a_note_beside_the_editions
    with_editions_corpus(lane: false) do |config|
      out, _err, status = with_config(config) { run_cli(%w[search anger --translations --lang grc]) }
      assert_nil status
      assert_match(/^#{Regexp.escape(ILIAD_GRC)}:1\.1 \[grc\]/, out)
      assert_match(/^note: no translations index .* rake index:translations/, out)
    end
  end

  # Murray's Iliad loaded beside Butler's (the versions fixtures' pair):
  # "wrath" is Murray's word, and his card 1.1 answers with the Greek
  # line 1.1; show --parallel names the translator of the English shown
  # and the other translation of the work.
  def test_murrays_wrath_finds_iliad_one_one_and_the_parallel_names_both_translators
    with_editions_corpus(murray: true) do |config|
      out, _err, status = with_config(config) { run_cli(%w[search wrath --translations --lang grc]) }
      assert_nil status
      assert_match(/^#{Regexp.escape(ILIAD_GRC)}:1\.1 \[grc\]/, out)
      assert_match(/^  from: urn:cts:greekLit:tlg0012\.tlg001\.perseus-eng3:1\.1 \(Augustus Taber Murray\)/, out)
      assert_match(/^note: works come by how often their translation uses the term/, out)

      out, = with_config(config) { run_cli(["show", "#{ILIAD_GRC}:1.1", "--parallel", "eng"]) }
      assert_match(/^  parallel: #{Regexp.escape(ILIAD_ENG)} — Iliad \[eng\], translated by Samuel Butler$/, out)
      assert_match(/^  \(also translated: urn:cts:greekLit:tlg0012\.tlg001\.perseus-eng3 by Augustus Taber Murray\)$/,
                   out)

      out, = with_config(config) { run_cli(%w[show urn:cts:greekLit:tlg0012.tlg001.perseus-eng3:1.1]) }
      assert_match(/^  translator: Augustus Taber Murray$/, out)
    end
  end

  private

  def with_editions_corpus(lane: true, murray: false)
    Dir.mktmpdir("nabu-translation-editions") do |root|
      config = Nabu::Config.new(
        canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
        sources_path: File.join(root, "sources.yml"), config_path: File.join(root, "config", "nabu.yml")
      )
      File.write(config.sources_path, REGISTRY)
      FileUtils.mkdir_p(config.db_dir)
      catalog = Nabu::Store.connect(config.catalog_path)
      Nabu::Store.migrate!(catalog)
      Nabu::Store.setup!(catalog)
      source = Nabu::Store::Source.create(slug: "perseus-greek", name: "Perseus Greek",
                                          adapter_class: "Nabu::Adapters::Perseus", license_class: "attribution")
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(Nabu::Adapters::Perseus.new(translations: true),
                                    workdir: File.join(Nabu::TestSupport.fixtures("perseus"), "greekLit"), full: true)
      load_murray(catalog, source) if murray
      fulltext = Nabu::Store.connect_fulltext(config.fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
      unless lane
        fulltext.drop_table(Nabu::Store::TranslationIndex::TABLE)
        fulltext.drop_table(Nabu::Store::TranslationIndex::SCOPE_TABLE)
      end
      fulltext.disconnect
      catalog.disconnect
      yield config
    end
  end

  # The versions fixtures' Murray translation (eng3), loaded beside the
  # main fixtures' Iliad.
  def load_murray(catalog, source)
    adapter = Nabu::Adapters::Perseus.new(translations: true)
    workdir = File.join(Nabu::TestSupport.fixtures("perseus"), "versions", "greekLit")
    murray = adapter.discover(workdir).find { |ref| ref.id.end_with?("tlg0012.tlg001.perseus-eng3") }
    Nabu::Store::Loader.new(db: catalog, source: source).load([adapter.parse(murray)], full: false)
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
