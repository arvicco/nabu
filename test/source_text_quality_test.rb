# frozen_string_literal: true

require "test_helper"
require "yaml"
require "tmpdir"

# The shipped declaration of the text-quality labels (architecture §5,
# "Text quality"): every row that puts text in front of a reader — each
# corpus, each dictionary, the library shelf — declares `text_quality:`
# from the closed set in config/sources/<slug>.yml. A missing key is red
# here, naming the slugs, never a silent unlabelled source. Modules hold
# no catalogue rows and the notes/dossier shelves hold the owner's own
# writing, so those rows carry no label (Nabu::TextQuality::EXEMPT_*).
class SourceTextQualityTest < Minitest::Test
  SOURCES_DIR = File.expand_path("../config/sources", __dir__)

  def rows
    @rows ||= Nabu::RegistryTree.slug_files(SOURCES_DIR).to_h do |slug, file|
      [slug, YAML.safe_load_file(file, aliases: true).fetch(slug)]
    end
  end

  def self.exempt?(slug, row)
    Nabu::TextQuality::EXEMPT_KINDS.include?(row["kind"]) || Nabu::TextQuality::EXEMPT_SHELVES.include?(slug)
  end

  def test_every_text_bearing_source_declares_a_known_label
    missing = rows.reject { |slug, row| self.class.exempt?(slug, row) || row.key?("text_quality") }.keys
    assert_empty missing,
                 "#{missing.size} source(s) without a `text_quality:` key in config/sources/<slug>.yml — " \
                 "add one of #{Nabu::TextQuality::VALUES.join(' | ')} to each (architecture §5, Text quality): " \
                 "#{missing.join(', ')}"
    unknown = rows.select { |_slug, row| row.key?("text_quality") }
                  .reject { |_slug, row| Nabu::TextQuality::VALUES.include?(row["text_quality"]) }
                  .map { |slug, row| "#{slug}: #{row['text_quality'].inspect}" }
    assert_empty unknown, "text_quality must be one of #{Nabu::TextQuality::VALUES.join(', ')}"
  end

  def test_exempt_rows_carry_no_label
    labelled = rows.select { |slug, row| self.class.exempt?(slug, row) && row.key?("text_quality") }.keys
    assert_empty labelled, "modules and the notes/dossier shelves carry no text_quality (they hold no witness text)"
  end

  # The audit's two named cases: uncorrected OCR of early printed books.
  def test_the_uncorrected_ocr_shelves_are_labelled_raw_ocr
    %w[wellcome e-rara].each { |slug| assert_equal "raw-ocr", rows.fetch(slug)["text_quality"], slug }
  end

  def test_the_registry_reads_the_label_and_refuses_an_unknown_value
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sources.yml")
      File.write(path, <<~YAML)
        books:
          adapter: TestAdapter
          text_quality: raw-ocr
        poems:
          adapter: TestAdapter
      YAML
      registry = Nabu::SourceRegistry.load(path, provenance_path: false)
      assert_equal "raw-ocr", registry["books"].text_quality
      assert_nil registry["poems"].text_quality
      assert_equal({ "books" => "raw-ocr", "poems" => nil }, registry.text_qualities)

      File.write(path, "books:\n  adapter: TestAdapter\n  text_quality: ocr\n")
      error = assert_raises(Nabu::ValidationError) do
        Nabu::SourceRegistry.load(path, provenance_path: false)
      end
      assert_match(/text_quality must be one of edited, transcribed/, error.message)
    end
  end
end
