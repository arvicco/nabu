# frozen_string_literal: true

require "test_helper"
require "csv"
require "tmpdir"

# `nabu concord` — the total, the sort, the sample, the file taken away and
# the filters, on an on-disk catalog and a built index. The lines are real:
# the Vulgate's John 1.1 and Genesis 1.1, Caesar's Gallic War 1.1.1 and
# Sallust's Catiline 1.1, cut to a clause.
class ConcordCliTest < Minitest::Test
  LINES = [
    ["urn:d:vulg:gen:1", "in principio creavit Deus caelum et terram"],
    ["urn:d:vulg:jn:1", "in principio erat Verbum et Verbum erat apud Deum"],
    ["urn:d:caes:1", "Gallia est omnis divisa in partes tres"],
    ["urn:d:sall:1", "omnis homines qui sese student praestare ceteris animalibus"]
  ].freeze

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
    Dir.mktmpdir("nabu-concord") do |root|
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
    source = catalog[:sources].insert(slug: "latin", name: "Latin", adapter_class: "X", license_class: "open")
    LINES.each_with_index do |(urn, text), index|
      document = catalog[:documents].insert(source_id: source, urn: urn.sub(/:\d+\z/, ""), title: urn,
                                            language: "lat", content_sha256: "x", revision: 1, withdrawn: false)
      catalog[:passages].insert(document_id: document, urn: urn, sequence: index, language: "lat", text: text,
                                text_normalized: Nabu::Normalize.search_form(text, language: "lat"),
                                annotations_json: "{}", content_sha_raw: "x", revision: 1, withdrawn: false)
    end
  end

  def test_unquoted_words_are_one_query_and_the_phrase_fills_the_keyword_column
    with_library do
      out, _err, status = run_cli(%w[concord in principio erat --lang lat])
      assert_nil status
      line = out.lines.find { |each| each.include?("urn:d:vulg:jn:1") }
      assert_match(/^ {40}in principio erat Verbum/, line)
      assert_match(/^1 line of 1 matching passage \(KWIC; keyword in pristine text; corpus order\)$/, out)
    end
  end

  def test_the_footer_prints_the_total_past_the_limit
    with_library do
      out, _err, status = run_cli(%w[concord principio --limit 1])
      assert_nil status
      assert_equal(1, out.lines.count { |line| line.include?("urn:d:") })
      assert_match(/^1 line of 2 matching passages /, out)
    end
  end

  def test_sort_right1_orders_by_the_word_after_the_keyword
    with_library do
      out, _err, status = run_cli(%w[concord principio --sort right1])
      assert_nil status
      urns = out.scan(/urn:d:\S+/)
      assert_equal %w[urn:d:vulg:gen:1 urn:d:vulg:jn:1], urns, "creavit before erat"
      assert_match(/sorted by right1 \(after the keyword\)/, out)
    end
  end

  def test_the_same_seed_prints_the_same_sample
    with_library do
      first, _err, status = run_cli(%w[concord omnis --sample 1 --seed 3])
      again, = run_cli(%w[concord omnis --sample 1 --seed 3])
      assert_nil status
      assert_equal first, again
      assert_match(/^1 line sampled \(seed 3\) of 2 matching passages/, first)
    end
  end

  def test_out_writes_every_line_and_a_manifest_beside_it
    with_library do |root|
      path = File.join(root, "principio.csv")
      out, _err, status = run_cli(["concord", "principio", "--limit", "1", "--sort", "right1", "--out", path])
      assert_nil status
      assert_match(%r{^wrote 2 lines to .*/principio\.csv \(csv; manifest .*/principio\.csv\.manifest\.json\) — },
                   out)
      assert_match(/ — of 2 matching passages$/, out)
      rows = CSV.read(path, headers: true)
      assert_equal 2, rows.size, "the file's row count equals the printed total, past --limit"
      assert_equal(%w[urn:d:vulg:gen:1 urn:d:vulg:jn:1], rows.map { |row| row["urn"] })
      manifest = JSON.parse(File.read("#{path}.manifest.json"))
      assert_equal "principio", manifest["query"]
      assert_equal 2, manifest["total"]
      assert_equal 2, manifest["rows"]
      assert_equal "right1", manifest["sort"]
      assert_equal({ "open" => 2 }, manifest["licences"])
      assert_equal Date.today.iso8601, manifest["date"]
      assert manifest.key?("library_state"), "the state the file was read from"
    end
  end

  def test_out_jsonl_by_extension
    with_library do |root|
      path = File.join(root, "omnis.jsonl")
      _out, _err, status = run_cli(["concord", "omnis", "--out", path])
      assert_nil status
      assert_equal 2, File.readlines(path).size
      assert_equal "omnis", JSON.parse(File.readlines(path).first)["keyword"]
    end
  end

  def test_the_source_filter_scopes_and_an_unknown_source_is_refused
    with_library do
      out, _err, status = run_cli(%w[concord omnis --source latin])
      assert_nil status
      assert_match(/of 2 matching passages/, out)
      _out, err, status = run_cli(%w[concord omnis --source nowhere])
      assert_equal 1, status
      assert_match(/nowhere/, err)
    end
  end

  def test_a_lemma_with_a_date_filter_is_refused_by_name
    with_library do
      _out, err, status = run_cli(%w[concord --lemma sum --from -100])
      assert_equal 1, status
      assert_match(/lemma concordance does not yet compose with from/, err)
    end
  end

  def test_usage_errors_name_the_missing_partner
    with_library do
      _out, err, status = run_cli(%w[concord omnis --seed 3])
      assert_equal 1, status
      assert_match(/--seed draws a sample/, err)
      _out, err, status = run_cli(%w[concord omnis --format csv])
      assert_equal 1, status
      assert_match(/--format names the --out file's format/, err)
      _out, err, status = run_cli(%w[concord omnis --sort middle])
      assert_equal 1, status
      assert_match(/unknown sort "middle"/, err)
    end
  end
end
