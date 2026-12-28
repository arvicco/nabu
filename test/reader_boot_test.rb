# frozen_string_literal: true

require "test_helper"
require "open3"
require "tmpdir"
require "fileutils"

# The reader boot: bin/nabu loads lib/nabu_core.rb alone for a reader
# command (Nabu::CLI.reader_command?) and leaves the adapter tree
# (lib/nabu/adapters/all.rb, over a thousand files) unloaded — loading it
# cost every search, show and define about a second before it began. The
# guard is the LOAD SET, never a timing: a reader command run in a child
# process may load only the few adapter files the core itself names, and
# a core file that names an adapter class the lean boot does not load must
# be code only an operator command runs.
class ReaderBootTest < Minitest::Test
  include StoreTestDB

  ROOT = File.expand_path("..", __dir__)
  LIB = File.join(ROOT, "lib", "nabu")
  ADAPTERS = File.join(LIB, "adapters")

  # Adapter files the core loads by name: parser helpers the reader code
  # calls (the sign list's ASL parser, the IDS and Buckwalter tables, the
  # Pali lemma layer) and the families the date and title builders under
  # store/ require. Adding one is a deliberate act: each costs every
  # reader command its load time.
  LEAN_ADAPTERS = %w[
    aes asl_parser bu_ajami_item_parser buckwalter cantigas_html_parser cantus_source_index ceipom
    conllu_parser coptic_tt_parser corph corph_sql_parser damaskini e84000 e84000_glossary_lane
    e84000_tei_parser esukhia_text_parser flat_csv_parser glt_html_parser gretil_lemma_layer
    ids_txt_parser jis0213 load local_library ndl_kotenseki ndl_search_bib ochre_json_parser
    open_etruscan openiti openiti_markdown_parser openiti_sidecar osl pali_lemma_layer rundata
    rundata_sqlite_parser sabellic_loans source_read streaming_tei_parser tibetan_verbs tla_hf
    tla_jsonl_parser unihan unihan_txt_parser vienna_wiki wiki_template_parser
  ].freeze

  # Core files that name an adapter class the lean boot leaves unloaded,
  # each with why no reader command reaches that line.
  OPERATOR_ONLY = {
    "coptic_witnesses.rb" => "the Coptic witness links builder",
    "data_build/cantigas_builder.rb" => "nabu data build",
    "fetch/titus_fetch.rb" => "the TITUS fetcher (sync)",
    "ingest.rb" => "nabu ingest",
    "persons/aozora_persons.rb" => "the person-index builder",
    "persons/kokubunken_persons.rb" => "the person-index builder",
    "persons/nikh_persons.rb" => "the person-index builder",
    "store/timeline_builder/cdli_dates.rb" => "the timeline builder (rebuild, builder refresh)",
    "query/catalog_join.rb" => "names the Perseus classes as strings matched against the catalogue",
    "query/list.rb" => "names the local-shelf classes as strings matched against the catalogue",
    "sign_lists/sigla.rb" => "decodes the SigLA asset only when the sign search index is built; the sign card " \
                             "reads the filed table"
  }.freeze

  def test_reader_commands_boot_without_the_adapter_tree
    Dir.mktmpdir do |dir|
      config_path = build_corpus(dir)
      [%w[version], %w[search μῆνιν], %w[show urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1],
       %w[define μῆνις --lang grc], %w[search --help]].each do |args|
        out, loaded = run_traced(dir, config_path, args)
        adapters = loaded.grep(%r{\A#{Regexp.escape(ADAPTERS)}/}).map { |path| File.basename(path, ".rb") }
        refute_includes adapters, "all", "bin/nabu #{args.join(' ')} loaded the whole adapter tree"
        assert_empty adapters - LEAN_ADAPTERS,
                     "bin/nabu #{args.join(' ')} loaded adapter files outside the lean set " \
                     "(load them on demand, or add them to LEAN_ADAPTERS deliberately)"
        assert_match(/μῆνιν/, out) if args.first == "search" && args.size == 2
      end
    end
  end

  def test_operator_commands_boot_the_whole_library
    Dir.mktmpdir do |dir|
      _out, loaded = run_traced(dir, File.join(dir, "absent.yml"), %w[status])
      assert_includes loaded, File.join(ADAPTERS, "all.rb")
    end
  end

  def test_the_reader_command_list
    %w[search show define concord char signs cite links lemma etym cognates align parallels language list
       info version help].each do |command|
      assert Nabu::CLI.reader_command?([command, "x"]), command
    end
    %w[sync rebuild enable mcp server status index data ingest crawl].each do |command|
      refute Nabu::CLI.reader_command?([command]), command
    end
    assert Nabu::CLI.reader_command?([]), "bare nabu prints help"
    assert Nabu::CLI.reader_command?(%w[sync --help]), "help never needs an adapter"
    refute Nabu::CLI.reader_command?(%w[parallels --batch]), "a writing flag boots the whole library"
    refute Nabu::CLI.reader_command?(%w[language --export-dossiers]), "a writing flag boots the whole library"
  end

  def test_every_command_is_known_to_the_lean_boot
    assert_empty Nabu::CLI::READER_COMMANDS - Nabu::CLI.all_commands.keys, "READER_COMMANDS names a missing command"
  end

  def test_core_files_name_only_adapters_the_lean_boot_loads
    loaded = lean_load_set
    lean_names = adapter_definitions.select { |_, files| files.intersect?(loaded) }.keys
    offenders = loaded.reject { |path| path.start_with?("#{ADAPTERS}/") }.filter_map do |path|
      rel = path.delete_prefix("#{LIB}/")
      next if OPERATOR_ONLY.key?(rel)

      code = File.readlines(path, encoding: "UTF-8").grep_v(/\A\s*#/).join
      missing = code.scan(/\bAdapters::([A-Z]\w*)/).flatten.uniq - lean_names
      "#{rel}: #{missing.join(', ')}" unless missing.empty?
    end
    assert_empty offenders, "core files name adapter classes a reader boot never loads — require the adapter " \
                            "file, load the tree on demand (Nabu::Adapters.load_all!), or list the file in " \
                            "OPERATOR_ONLY with the reason no reader command runs it"
  end

  private

  def run_traced(dir, config_path, args)
    trace = File.join(dir, "loaded-#{args.first.delete('-')}.txt")
    tracer = File.join(dir, "tracer.rb")
    File.write(tracer, "at_exit { File.write(ENV.fetch('NABU_TRACE_OUT'), $LOADED_FEATURES.join(\"\\n\")) }\n")
    env = { "NABU_CONFIG" => config_path, "NABU_TRACE_OUT" => trace, "NABU_RUN_BY" => "loop",
            "RUBYOPT" => "-r#{tracer} #{ENV.fetch('RUBYOPT', '')}".strip }
    out, _status = Open3.capture2e(env, File.join(ROOT, "bin", "nabu"), *args, chdir: dir)
    [out, File.exist?(trace) ? File.read(trace).split("\n") : []]
  end

  def lean_load_set
    script = "require 'bundler/setup'; require #{File.join(ROOT, 'lib', 'nabu_core.rb').dump}; puts $LOADED_FEATURES"
    out, status = Open3.capture2e("ruby", "-e", script, chdir: ROOT)
    assert_predicate status, :success?, out
    out.split("\n").select { |path| path.start_with?("#{LIB}/") }
  end

  def adapter_definitions
    Dir[File.join(ADAPTERS, "*.rb")].each_with_object({}) do |file, map|
      File.read(file).scan(/^ {0,4}(?:class|module)\s+([A-Z]\w*)/).flatten.uniq.each do |name|
        (map[name] ||= []) << file
      end
    end
  end

  def build_corpus(dir)
    db_dir = File.join(dir, "db")
    FileUtils.mkdir_p(db_dir)
    catalog = Nabu::Store.connect(File.join(db_dir, "catalog.sqlite3"))
    Nabu::Store.migrate!(catalog)
    Nabu::Store.setup!(catalog)
    source = Nabu::Store::Source.create(slug: "perseus", name: "Perseus", adapter_class: "TestAdapter",
                                        license_class: "open", enabled: true, last_sync_at: Time.utc(2026, 7, 1))
    doc = Nabu::Store::Document.create(source_id: source.id, urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2",
                                       title: "Iliad", language: "grc", content_sha256: "x", revision: 1)
    Nabu::Store::Passage.create(document_id: doc.id, urn: "#{doc.urn}:1.1", sequence: 0, language: "grc",
                                text: "μῆνιν ἄειδε θεά",
                                text_normalized: Nabu::Normalize.search_form("μῆνιν ἄειδε θεά", language: "grc"),
                                content_sha_raw: "x", revision: 1)
    fulltext = Nabu::Store.connect_fulltext(File.join(db_dir, "fulltext.sqlite3"))
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)
    Nabu::Store::SourceStats.derive!(catalog, note: "test")
    catalog.disconnect
    fulltext.disconnect
    config_path = File.join(dir, "nabu.yml")
    File.write(config_path, "paths:\n  db: #{db_dir}\n")
    config_path
  end
end
