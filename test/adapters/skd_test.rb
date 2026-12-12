# frozen_string_literal: true

require "test_helper"

# The Śabdakalpadruma (SKD) on the CdslDictionary base. Trimmed-real
# fixture: 4 records of xml/skd.xml (a · akāraṇaṃ, with a correction
# inside its Sanskrit · kāśmīraḥ · the sarvvatobhadraḥ table) + the licence
# header specimen.
class SkdTest < Minitest::Test
  include StoreTestDB
  include CdslDictionaryChecks

  def cdsl_adapter_class = Nabu::Adapters::Skd
  def cdsl_slug = "skd"
  def cdsl_code = "skd"
  def cdsl_entry_ids = %w[1 59 7588 38367]
  def cdsl_meta_language = "Sanskrit"

  def test_the_sanskrit_body_transcodes_line_by_print_line
    lines = cdsl_entry("1").body.lines(chomp: true)
    assert_equal "a , akāraḥ . ādyasvaravarṇaḥ . asyoccāraṇasthānaṃ", lines.first
    assert_equal "kaṇṭhaḥ . sa tu hrasvo dīrghaḥ plutaśca bhavati . iti", lines[1]
  end

  def test_no_gloss_and_no_citation_is_guessed
    cdsl_document.each do |entry|
      assert_nil entry.gloss, "a Sanskrit–Sanskrit opening clause is not taken as a gloss"
      assert_empty entry.citations, "the sources are named in the prose; SKD carries no <ls>"
    end
  end

  # The awkward one for the transcode: a <chg> INSIDE an <s>.
  def test_a_correction_inside_sanskrit_renders_its_new_text
    body = cdsl_entry("59").body
    assert_includes body, "na cārpitaṃ karmma yadapyakāraṇam"
    refute_includes body, "kamma "
  end

  def test_table_column_marks_are_skipped_and_the_cells_kept
    body = cdsl_entry("38367").body
    assert_includes body, "sa kā ra nā nā ra kā sa"
    refute_includes body, "<C"
  end
end
