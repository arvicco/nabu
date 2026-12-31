# frozen_string_literal: true

require "test_helper"

# Nabu::TextQuality: the closed vocabulary, the hit tag, and the reader's
# --quality / --min-quality turned into a source-set filter.
class TextQualityTest < Minitest::Test
  QUALITIES = { "perseus" => "edited", "tcp" => "transcribed", "wellcome" => "raw-ocr",
                "scans" => "machine-read", "bare" => nil }.freeze

  def test_the_tag_is_silent_on_edited_text_and_on_no_label
    assert_nil Nabu::TextQuality.tag("edited")
    assert_nil Nabu::TextQuality.tag(nil)
    assert_equal "raw-ocr", Nabu::TextQuality.tag("raw-ocr")
  end

  def test_a_list_names_the_values_wanted
    assert_equal %w[edited transcribed], Nabu::TextQuality.wanted(quality: "edited, transcribed")
    assert_nil Nabu::TextQuality.wanted
    assert_nil Nabu::TextQuality.wanted(quality: " ")
  end

  def test_min_quality_reads_the_ladder
    assert_equal %w[edited transcribed corrected-ocr], Nabu::TextQuality.wanted(min: "corrected-ocr")
    assert_equal %w[edited], Nabu::TextQuality.wanted(quality: "edited,raw-ocr", min: "transcribed")
  end

  def test_an_unknown_value_is_refused_naming_the_set
    error = assert_raises(Nabu::Error) { Nabu::TextQuality.wanted(quality: "ocr") }
    assert_match(/quality must be one of edited, transcribed, corrected-ocr/, error.message)
    assert_raises(Nabu::Error) { Nabu::TextQuality.wanted(min: "good") }
  end

  def test_the_filter_leaves_out_the_labelled_sources_not_wanted
    assert_equal({ exclude_quality: %w[scans wellcome] },
                 Nabu::TextQuality.filter(%w[edited transcribed], QUALITIES))
    assert_equal({}, Nabu::TextQuality.filter(nil, QUALITIES))
    assert_equal({}, Nabu::TextQuality.filter(Nabu::TextQuality::VALUES, QUALITIES))
  end
end
