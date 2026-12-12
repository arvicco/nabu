# frozen_string_literal: true

require "test_helper"

# The Vācaspatyam (VCP) on the CdslDictionary base. Trimmed-real fixture:
# 3 records of xml/vcp.xml (a · agredidhiṣu, its headword echo corrected
# inside the first <s> · ahvala, the a-volume's last entry) + the licence
# header specimen.
class VcpTest < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  def cdsl_adapter_class = Nabu::Adapters::Vcp
  def cdsl_slug = "vcp"
  def cdsl_code = "vcp"
  def cdsl_entry_ids = %w[1 427 6211]
  def cdsl_meta_language = "Sanskrit"

  def test_the_corrected_headword_echo_opens_the_body
    entry = cdsl_entry("427")
    assert_equal "agredidhiṣu", entry.headword
    assert entry.body.start_with?("agredidhiṣu(ṣū) pu0 didhiṃ dhairyyaṃ"), entry.body
    refute_includes entry.body, "agrediṣiṣu"
  end

  def test_no_gloss_and_no_citation_is_guessed
    cdsl_document.each do |entry|
      assert_nil entry.gloss
      assert_empty entry.citations
    end
  end

  def test_the_volume_colophon_rides_the_last_entry_as_printed
    assert_match(/vācaspatye vṛhadabhidhāne akārādikaśabdasamūhaḥ samāptaḥ \.\z/, cdsl_entry("6211").body)
  end
end
