# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# A stage typed in a --lang option (`--lang lat:med`): search and the
# concordance filter by it, every other command refuses it in a sentence
# before it reads anything — never the bare language in silence. One test
# per command that takes --lang, so a new command cannot slip past.
class LanguageStageCliTest < Minitest::Test
  STAGE = "lat:med"

  THOR_CLASSES = [Nabu::CLI, Nabu::ExportCLI, Nabu::ReuseCLI, Nabu::LectCLI].freeze

  # [class, command name] for every command with a --lang option.
  LANG_COMMANDS = THOR_CLASSES.flat_map do |klass|
    klass.commands.values.select { |command| command.options.key?(:lang) }.map { |command| [klass, command.name] }
  end.freeze

  def test_every_command_with_a_lang_option_is_covered
    assert_operator LANG_COMMANDS.size, :>=, 10, "the census of --lang commands found too few"
    assert_includes LANG_COMMANDS, [Nabu::CLI, "concord"]
    assert_includes LANG_COMMANDS, [Nabu::CLI, "define"]
  end

  LANG_COMMANDS.each do |klass, name|
    next if Nabu::LanguageStageGuard::HONOURED.fetch(klass.name, []).include?(name)

    define_method("test_#{klass.name.split('::').last.downcase}_#{name.tr('-', '_')}_refuses_a_stage_in_lang") do
      instance = klass.new([], { "lang" => STAGE })
      error = assert_raises(Thor::Error) { instance.invoke_command(klass.commands.fetch(name)) }
      assert_match(/\A#{Regexp.escape(name)}: the language "lat:med" names a stage/, error.message)
      assert_match(/give "lat"/, error.message)
    end
  end

  def test_a_bare_code_and_a_script_claim_pass_the_gate
    instance = Nabu::CLI.new([], { "lang" => "san~latn" })
    called = false
    instance.define_singleton_method(:version) { called = true }
    instance.invoke_command(Nabu::CLI.commands.fetch("version"))
    assert called
  end

  # -- the honouring commands, on an on-disk library --------------------------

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

  LINES = [
    ["urn:t:med", "lat:med", "urbem igne concremavit"],
    ["urn:t:late", "lat:late", "templum concremauit"],
    ["urn:t:cla", nil, "castra concremauit"]
  ].freeze

  def with_library
    Dir.mktmpdir("nabu-stage") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, "# none\n")
      config = Nabu::Config.new(canonical_dir: File.join(root, "canonical"), db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: File.join(root, "config", "nabu.yml"))
      FileUtils.mkdir_p([config.db_dir, config.canonical_dir])
      FileUtils.cp_r(Nabu::TestSupport.fixtures("nabu-lects"), File.join(config.canonical_dir, "nabu-lects"))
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
    source = catalog[:sources].insert(slug: "latin", name: "Latin", adapter_class: "X", license_class: "open")
    LINES.each_with_index do |(urn, stage, text), index|
      document = catalog[:documents].insert(source_id: source, urn: urn, title: urn, language: "lat",
                                            content_sha256: "x", revision: 1, withdrawn: false)
      catalog[:document_facets].insert(document_id: document, facet: "lect", value: stage) if stage
      catalog[:passages].insert(document_id: document, urn: "#{urn}:1", sequence: index, language: "lat", text: text,
                                text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
    end
  end

  def test_concord_filters_by_the_stage_and_names_it
    with_library do
      out, err, status = run_cli(["concord", "'concremavit'", "--lang", STAGE])
      assert_nil status, err
      assert_equal(1, out.lines.count { |line| line.include?("urn:t:") })
      assert_match(/^ +urbem igne concremavit +urn:t:med:1 \[lat\]$/, out)
      assert_match(/1 line of 1 matching passage in Medieval Latin \(lat:med\)/, out)
    end
  end

  def test_concord_refuses_a_stage_the_registry_does_not_hold
    with_library do
      _out, err, status = run_cli(%w[concord concremavit --lang lat:cls])
      assert_equal 1, status
      assert_match(/holds no "lat:cls" — the stages it holds are .*lat:cla \(Classical Latin\)/, err)
    end
  end

  def test_search_and_its_count_filter_by_the_stage
    with_library do
      out, err, status = run_cli(["search", "concremavit", "--lang", STAGE])
      assert_nil status, err
      assert_equal ["urn:t:med:1"], out.scan(/urn:t:\w+:1/).uniq
      out, err, status = run_cli(["search", "concremavit", "--lang", STAGE, "--count"])
      assert_nil status, err
      assert_match(/^1 passage matches in Medieval Latin \(lat:med\) \(every match counted/, out)
    end
  end

  def test_search_lanes_that_read_the_language_alone_refuse_the_stage
    with_library do
      _out, err, status = run_cli(["search", "concrem", "--fuzzy", "--lang", STAGE])
      assert_equal 1, status
      assert_match(/names a stage.*\(--fuzzy reads the language alone\)/, err)
    end
  end
end
