# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# The text-quality label and filter on the command line (architecture §5,
# "Text quality"): a hit from a source whose text is not edited carries
# its label on the hit line; --quality / --min-quality keep the sources
# asked for, as a source-set restriction with no index change; a lane
# that does not read it refuses it in a sentence.
class SearchQualityCliTest < Minitest::Test
  def run_cli(argv)
    out, err = capture_io do
      Nabu::CLI.start(argv)
    rescue SystemExit
      nil
    end
    [out, err]
  end

  def stub_load(config)
    original = Nabu::Config.method(:load)
    Nabu::Config.define_singleton_method(:load) { |*, **| config }
    yield
  ensure
    Nabu::Config.define_singleton_method(:load, original)
  end

  def with_library(&)
    Dir.mktmpdir("nabu-quality-search") do |root|
      sources = File.join(root, "sources.yml")
      File.write(sources, <<~YAML)
        poems:
          adapter: TestAdapter
          text_quality: edited
        scans:
          adapter: TestAdapter
          text_quality: raw-ocr
        letters:
          adapter: TestAdapter
          text_quality: transcribed
      YAML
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
      stub_load(config, &)
    end
  end

  def seed(catalog)
    { "poems" => ["arma virumque cano"], "scans" => ["arma virumque cano reprinted"],
      "letters" => ["arma virumque scripsi"] }.each do |slug, texts|
      source = catalog[:sources].insert(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
      document = catalog[:documents].insert(source_id: source, urn: "urn:nabu:#{slug}:d", title: slug,
                                            language: "lat", content_sha256: slug, revision: 1, withdrawn: false)
      texts.each_with_index do |text, i|
        catalog[:passages].insert(document_id: document, urn: "urn:nabu:#{slug}:d:#{i + 1}", sequence: i,
                                  language: "lat", text: text, text_normalized: text, content_sha_raw: "#{slug}#{i}",
                                  revision: 1, withdrawn: false, annotations_json: "{}")
      end
    end
  end

  def hit_line(out, slug)
    out.lines.find { |line| line.start_with?("urn:nabu:#{slug}:") }
  end

  def test_a_hit_line_carries_the_label_unless_the_text_is_edited
    with_library do
      out, = run_cli(%w[search virumque])
      assert_match(/· raw-ocr$/, hit_line(out, "scans"))
      assert_match(/· transcribed$/, hit_line(out, "letters"))
      refute_match(/edited/, hit_line(out, "poems"), "ordinary output does not grow")
    end
  end

  def test_quality_keeps_the_sources_asked_for
    with_library do
      out, = run_cli(%w[search virumque --quality edited,transcribed])
      assert hit_line(out, "poems")
      assert hit_line(out, "letters")
      assert_nil hit_line(out, "scans")
      assert_match(/^text quality: edited, transcribed$/, out)
    end
  end

  def test_min_quality_reads_the_ladder
    with_library do
      out, = run_cli(%w[search virumque --min-quality edited])
      assert hit_line(out, "poems")
      assert_nil hit_line(out, "letters")
      assert_nil hit_line(out, "scans")
    end
  end

  def test_the_count_honours_the_restriction
    with_library do
      out, = run_cli(%w[search virumque --count --quality raw-ocr])
      assert_match(/^1 passage matches/, out)
    end
  end

  def test_an_unknown_quality_is_refused_naming_the_set
    with_library do
      _, err = run_cli(%w[search virumque --quality ocr])
      assert_match(/--quality: quality must be one of edited, transcribed/, err)
    end
  end

  def test_the_concordance_labels_its_lines_and_honours_the_restriction
    with_library do
      out, = run_cli(%w[concord virumque])
      assert_match(/urn:nabu:scans:d:1 \[lat\] \[raw-ocr\]$/, out)
      assert_match(/urn:nabu:poems:d:1 \[lat\]$/, out)

      out, = run_cli(%w[concord virumque --quality edited])
      assert_match(/urn:nabu:poems:d:1/, out)
      refute_match(/urn:nabu:scans:/, out)
      refute_match(/urn:nabu:letters:/, out)
      assert_match(/^text quality: edited$/, out)
    end
  end

  def test_the_show_header_states_the_label
    with_library do
      out, = run_cli(%w[show urn:nabu:scans:d:1])
      assert_match(/^  source: scans   text: raw-ocr   license: open/, out)
      out, = run_cli(%w[show urn:nabu:poems:d])
      assert_match(/^  source: poems   text: edited   license: open/, out, "a card states every label")
    end
  end

  def test_the_census_marks_a_source_not_edited
    with_library do
      out, = run_cli(%w[list])
      assert_match(/^scans .*text=raw-ocr/, out)
      refute_match(/^poems .*text=/, out)
    end
  end

  def test_a_lane_that_does_not_read_it_refuses_it
    with_library do
      _, err = run_cli(%w[search virumque --fuzzy --quality edited])
      assert_match(/--fuzzy reads a lane of its own — drop them/, err)
    end
  end
end
