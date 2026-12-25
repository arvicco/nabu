# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::DpdForms — the Digital Pāḷi Dictionary's form table (the lookup of
# every inflected and sandhi form DPD lists), cut from the release's SQLite
# database into one compact table, and the exact-match lookup over it. The
# fixture is a REAL cut of the pinned release database: every lookup row the
# Sinhala-script words of thirteen held tipitaka-lk fixture passages spell,
# the rows their compound splits name, and the headwords those rows cite
# (test/fixtures/dpd-forms/README.md).
class DpdFormsTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("dpd-forms"), "dpd.db.tar.xz")
  FIXTURE_SHA = "c4eb0c244566d3cd39cf1048e478dcfb9a00137a9c3dc94287672d39003940d2"

  def self.built_table
    @built_table ||= begin
      dir = Dir.mktmpdir("dpd-forms-test")
      Minitest.after_run { FileUtils.remove_entry(dir) }
      path = File.join(dir, Nabu::DpdForms::TABLE_FILE)
      census = Nabu::DpdForms.build_from_archive!(archive: FIXTURE, out_path: path, archive_sha256: FIXTURE_SHA)
      [path, census]
    end
  end

  def table_path = self.class.built_table.first
  def census = self.class.built_table.last
  def table = @table ||= Nabu::DpdForms::Table.load(table_path)

  # -- the build ----------------------------------------------------------------

  def test_the_build_keeps_every_lookup_row_with_a_headword_or_a_split
    assert_equal 65, census.rows
    assert_equal 63, census.form_rows
    assert_equal 2, census.split_rows
    assert_equal "v0.4.20261124", census.release
  end

  def test_the_table_header_names_the_release_and_the_archive_pin
    header = Nabu::DpdForms.header(table_path)
    assert_equal "v0.4.20261124", header.fetch("release")
    assert_equal FIXTURE_SHA, header.fetch("archive_sha256")
  end

  def test_the_build_is_byte_stable
    Dir.mktmpdir do |dir|
      again = File.join(dir, "again.tsv.gz")
      Nabu::DpdForms.build_from_archive!(archive: FIXTURE, out_path: again, archive_sha256: FIXTURE_SHA)
      assert_equal File.binread(table_path), File.binread(again)
    end
  end

  # -- the lookup ---------------------------------------------------------------

  def test_a_sinhala_form_resolves_to_its_headword_without_the_homonym_number
    # ධම්මං = dhammaṃ: seventeen DPD headwords, sixteen of them "dhamma n.nn"
    # and one "dhammā" — two distinct lemmas once the numbers go.
    resolution = table.candidates("ධම්මං")
    assert_equal :form, resolution.kind
    assert_equal %w[dhamma dhammā], resolution.lemmas
  end

  def test_a_spelling_with_zero_width_joiners_is_the_same_form
    assert_equal table.candidates("ධම්මං"), table.candidates("ධම‍්මං")
  end

  def test_a_roman_form_resolves_through_the_same_table
    assert_equal %w[gacchati], table.candidates("gacchāmi").lemmas
    assert_equal table.candidates("dhammaṃ"), table.candidates("dhammaṁ"), "ṁ reads as DPD's ṃ"
  end

  def test_an_ambiguous_form_keeps_every_candidate
    # අත්ථෙන = atthena: attha (several homonyms) or the adverb atthena.
    assert_equal %w[attha atthena], table.candidates("අත්ථෙන").lemmas
  end

  def test_a_form_dpd_lists_only_as_a_compound_resolves_to_its_parts
    # සුත්තාදිවණ්ණනා has no headword of its own; its five listed splits
    # (su + tādi + vaṇṇanā, sutta + ādi + vaṇṇanā, …) give every part's
    # headwords, every split kept.
    resolution = table.candidates("සුත්තාදිවණ්ණනා")
    assert_equal :split, resolution.kind
    %w[sutta ādi ādī vaṇṇanā].each { |lemma| assert_includes resolution.lemmas, lemma }
  end

  def test_a_form_dpd_does_not_list_gets_no_lemma
    resolution = table.candidates("තීහාධිකදියඩ්ඪසතප්පමාණමිති")
    assert_equal :none, resolution.kind
    assert_empty resolution.lemmas
  end

  def test_resolve_walks_a_held_passage_in_text_order
    # urn:nabu:tipitaka-lk:kn-khp:2.8, verbatim.
    resolved = table.resolve("ධම්මං සරණං ගච්ඡාමි.")
    assert_equal %w[ධම්මං සරණං ගච්ඡාමි], resolved.map(&:first)
    assert_equal([%w[dhamma dhammā], %w[saraṇa], %w[gacchati]], resolved.map { |_, r| r.lemmas })
  end

  def test_digits_and_punctuation_are_not_words
    assert_equal %w[කිමත්ථිය සුත්තාදිවණ්ණනා], table.resolve("1-6. කිමත්ථිය සුත්තාදිවණ්ණනා").map(&:first)
  end

  def test_a_missing_table_says_how_to_get_it
    error = assert_raises(Nabu::Error) { Nabu::DpdForms::Table.load("/nonexistent/dpd-forms.tsv.gz") }
    assert_match(/sync dpd/, error.message)
  end
end
