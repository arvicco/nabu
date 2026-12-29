# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# `--json` on search, concord, lemma, define and etym: the record the
# assistant tool gives for the same request — one shape for both — and
# nothing else on stdout. The texts are real lines cut short (Aeneid 1.1,
# Iliad 1.1–1.2); the dictionary rows quote LSJ and Lewis & Short heads;
# the reconstruction is Wiktionary's Proto-Italic *patēr.
class ToolJsonCliTest < Minitest::Test
  AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
  ILIAD = "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"
  TEXTS = [
    [AENEID, "lat", [["1.1", "Arma virumque cano, Troiae qui primus ab oris"],
                     ["1.2", "Italiam, fato profugus, Laviniaque venit"]]],
    [ILIAD, "grc", [["1.1", "μῆνιν ἄειδε θεὰ Πηληϊάδεω Ἀχιλῆος"],
                    ["1.2", "οὐλομένην, ἣ μυρί᾽ Ἀχαιοῖς ἄλγε᾽ ἔθηκε,"]]]
  ].freeze
  DICTIONARIES = {
    %w[lsj grc] => [["n1", "λόγος", "computation, reckoning"], ["n2", "ἀρετή", "goodness, excellence"]],
    %w[ls lat] => [["n10", "arma", "arms, weapons"], ["n11", "pater", "a father"]]
  }.freeze

  class << self
    def library
      @library ||= build_library
    end

    private

    def build_library
      root = Dir.mktmpdir("nabu-tool-json")
      Minitest.after_run { FileUtils.rm_rf(root) }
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
      config
    end

    def seed(catalog)
      source = catalog[:sources].insert(slug: "texts", name: "Texts", adapter_class: "X", license_class: "open")
      TEXTS.each do |urn, language, lines|
        document = catalog[:documents].insert(source_id: source, urn: urn, title: urn.split(":").last,
                                              language: language, content_sha256: "x", revision: 1,
                                              withdrawn: false)
        lines.each_with_index do |(suffix, text), index|
          catalog[:passages].insert(document_id: document, urn: "#{urn}:#{suffix}", sequence: index,
                                    language: language, text: text,
                                    text_normalized: Nabu::Normalize.search_form(text, language: language),
                                    annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
        end
      end
      DICTIONARIES.each do |(slug, language), rows|
        dictionary = catalog[:dictionaries].insert(source_id: source, slug: slug, title: slug.upcase,
                                                   language: language)
        rows.each do |id, headword, gloss|
          catalog[:dictionary_entries].insert(
            dictionary_id: dictionary, entry_id: id, urn: "urn:nabu:dict:#{slug}:#{id}", key_raw: headword,
            headword: headword, headword_folded: Nabu::Normalize.search_form(headword, language: language),
            gloss: gloss, body: "#{headword}, #{gloss}", content_sha256: "x", withdrawn: false
          )
        end
      end
      seed_descent(catalog)
    end

    def seed_descent(catalog)
      source = catalog[:sources].insert(slug: "wiktionary-recon", name: "Wiktionary", adapter_class: "X",
                                        license_class: "attribution")
      dictionary = catalog[:dictionaries].insert(source_id: source, slug: "wiktionary-itc-pro",
                                                 title: "Wiktionary — Proto-Italic", language: "itc-pro")
      entry = catalog[:dictionary_entries].insert(dictionary_id: dictionary, urn: "urn:nabu:dict:itc:pater",
                                                  entry_id: "patēr", key_raw: "patēr", headword: "patēr",
                                                  headword_folded: "pater", gloss: "father", body: "father",
                                                  content_sha256: "x", withdrawn: false)
      catalog[:dictionary_reflexes].insert(dictionary_entry_id: entry, seq: 0, lang_code: "la", language: "lat",
                                           word: "pater", word_folded: "pater", borrowed: false, uncertain: false)
    end
  end

  def setup
    @config = self.class.library
  end

  # -- one record, two surfaces ------------------------------------------------------

  def test_search_prints_the_search_tools_record
    out = json_of(%w[search arma --lang lat --json])
    assert_equal tool_record("nabu_search", "query" => "arma", "lang" => "lat", "limit" => 20, "total" => true,
                                            "include_restricted" => true), out
    assert_equal(["#{AENEID}:1.1"], out.fetch("matches").map { |hit| hit.fetch("urn") })
    assert_equal 1, out.fetch("total"), "the page carries its exact total, as the front end's does"
  end

  # The total goes only where the tool counts one: a count, a near search
  # or a lane answers without it, never with a refusal.
  def test_search_asks_for_the_total_only_where_it_is_counted
    refute json_of(%w[search arma --near cano --json]).key?("total")
    assert_equal 1, json_of(%w[search arma --count --json]).fetch("count")
  end

  def test_search_carries_its_filters_and_flags_into_the_tools_arguments
    out = json_of(["search", "μηνιν", "--source", "texts", "--limit", "5", "--by-work", "--json"])
    assert_equal tool_record("nabu_search", "query" => "μηνιν", "source" => "texts", "limit" => 5,
                                            "by_work" => true, "total" => true, "include_restricted" => true), out
  end

  def test_concord_prints_the_concord_tools_record
    out = json_of(%w[concord μῆνιν --lang grc --limit 5 --json])
    assert_equal tool_record("nabu_concord", "query" => "μῆνιν", "lang" => "grc", "limit" => 5,
                                             "include_restricted" => true), out
    assert_equal(["#{ILIAD}:1.1"], out.fetch("rows").map { |row| row.fetch("urn") })
    assert_equal 1, out.fetch("total")
  end

  def test_define_prints_the_define_tools_record
    out = json_of(%w[define λόγος --lang grc --json])
    assert_equal tool_record("nabu_define", "lemma" => "λόγος", "lang" => "grc", "limit" => 5,
                                            "include_restricted" => true), out
    assert_equal(["λόγος"], out.fetch("entries").map { |entry| entry.fetch("headword") })
  end

  def test_etym_prints_the_etym_tools_record
    out = json_of(%w[etym pater --lang lat --json])
    assert_equal tool_record("nabu_etym", "lemma" => "pater", "lang" => "lat", "limit" => 5,
                                          "include_restricted" => true), out
    assert_equal(["urn:nabu:dict:itc:pater"], out.fetch("entries").map { |entry| entry.fetch("urn") })
  end

  def test_lemma_prints_the_lemma_tools_record
    out = json_of(%w[lemma λόγος --lang grc --json])
    assert_equal tool_record("nabu_lemma", "lemma" => "λόγος", "language" => "grc"), out
  end

  # -- stdout is the JSON and nothing else ---------------------------------------------

  def test_stdout_is_one_json_document_with_the_script_unescaped
    out, err, status = run_cli(%w[concord μῆνιν --json])
    assert_nil status, err
    assert_equal "{", out.lstrip[0]
    assert_equal "}", out.rstrip[-1]
    assert_kind_of Hash, JSON.parse(out)
    assert_includes out, "μῆνιν", "non-ASCII is written as itself, never \\u-escaped"
    refute_match(/\\u03/, out)
  end

  def test_presentation_switches_are_ignored
    assert_equal json_of(%w[define λόγος --json]), json_of(%w[define λόγος --long --json])
  end

  # --exact is a tool argument now: its record carries it (no total beside
  # an exact page, as the tool counts none there).
  def test_a_search_filter_the_tool_takes_is_carried
    out, err, status = run_cli(%w[search arma --exact --json])
    assert_nil status, err
    refute JSON.parse(out).key?("total")
  end

  def test_an_option_the_record_cannot_carry_is_refused_on_stderr
    out, err, status = run_cli(%w[search arma --withdrawn --json])
    assert_equal 1, status
    assert_empty out
    assert_match(/--withdrawn/, err)
    assert_match(/--json/, err)
    _out, err, status = run_cli(%w[lemma λόγος --earliest 3 --json])
    assert_equal 1, status
    assert_match(/--earliest/, err)
  end

  def test_a_refused_request_is_an_error_on_stderr
    out, err, status = run_cli(%w[search --json])
    assert_equal 1, status
    assert_empty out
    refute_empty err
  end

  def test_an_answer_in_words_is_a_json_note
    assert_equal({ "note" => "x" }, Nabu::CLI::ToolJson.record({ content: [{ type: "text", text: "x" }] }))
    assert_equal({ "a" => 1 }, Nabu::CLI::ToolJson.record({ content: [{ type: "text", text: '{"a":1}' }] }))
  end

  def test_each_command_documents_its_json_switch
    %w[search concord lemma define etym].each do |command|
      option = Nabu::CLI.all_commands.fetch(command).options[:json]
      refute_nil option, "#{command} takes --json"
      assert_match(/assistant/i, option.description, "#{command}'s help says whose record it prints")
    end
  end

  private

  def json_of(argv)
    out, err, status = run_cli(argv)
    assert_nil status, "#{argv.join(' ')}: #{err}"
    JSON.parse(out)
  end

  def tool_record(tool, args)
    with_config do
      catalog = Nabu::Store.connect(@config.catalog_path, readonly: true)
      fulltext = Nabu::Store.connect_fulltext(@config.fulltext_path, readonly: true)
      text = Nabu::MCP::Tools.new(catalog: catalog, fulltext: fulltext).call(tool, args)[:content].first[:text]
      JSON.parse(text)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end
  end

  def run_cli(argv)
    status = nil
    out, err = capture_io do
      with_config { Nabu::CLI.start(argv) }
    rescue SystemExit => e
      status = e.status
    end
    [out, err, status]
  end

  def with_config
    original = Nabu::Config.method(:load)
    config = @config
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end
end
