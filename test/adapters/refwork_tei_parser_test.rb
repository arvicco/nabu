# frozen_string_literal: true

require "test_helper"

# The refwork-tei family: Smith's encyclopaedic dictionaries from
# canonical-pdlrefwk, one article per entry <div>, exercised against the
# real trimmed fixtures.
class RefworkTeiParserTest < Minitest::Test
  DATA = File.join(Nabu::TestSupport.fixtures("pdlrefwk"), "data/viaf88890045")
  ANTIQUITIES = File.join(DATA, "001/viaf88890045.001.xml")
  GEOGRAPHY = File.join(DATA, "002/viaf88890045.002.xml")
  BIOGRAPHY = File.join(DATA, "003/viaf88890045.003.perseus-eng1.xml")

  def parse(path, nested:) = Nabu::Adapters::RefworkTeiParser.new(language: "eng", nested: nested).entries(path)

  def antiquities = @antiquities ||= parse(ANTIQUITIES, nested: :fold)
  def biography = @biography ||= parse(BIOGRAPHY, nested: :split)

  # The Antiquities file opens with <!ENTITY> declarations outside any
  # DOCTYPE and uses HTML entity names — it parses all the same.
  def test_the_antiquities_parse_despite_the_stray_declarations
    assert_equal %w[abactores-cn abaculus-cn aediles-cn arena-cn], antiquities.map(&:entry_id)
  end

  def test_headwords_keep_the_print_and_fold_without_the_stress_marks
    aediles = antiquities.find { |e| e.entry_id == "aediles-cn" }
    assert_equal "AEDI´LES", aediles.headword
    assert_equal "aediles", aediles.headword_folded
    assert_nil aediles.gloss
    assert_includes aediles.body, "I. AEDILES PLEBIS. In the year B.C. 494"
    assert_equal "antipater", biography.find { |e| e.entry_id == "antipater-bio-13" }.headword_folded
  end

  def test_betacode_greek_is_decoded_and_unicode_greek_left_alone
    abaculus = antiquities.find { |e| e.entry_id == "abaculus-cn" }
    assert_includes abaculus.body, "ἀβακίσκος"
    assert_includes biography.find { |e| e.entry_id == "abaeus-bio-1" }.body, "Ἀβαῖος"
    geography = parse(GEOGRAPHY, nested: :split)
    assert_includes geography.find { |e| e.entry_id == "abacaenum-geo" }.body, "Ἀβάκαινον"
  end

  def test_see_pointers_become_id_keyed_crossrefs
    abactores = antiquities.find { |e| e.entry_id == "abactores-cn" }
    assert_equal([%w[see ABIGEI abigei-cn]], abactores.crossrefs.map { |x| [x.kind, x.target, x.target_id] })
    assert_equal ["W.W"], antiquities.find { |e| e.entry_id == "abaculus-cn" }.annotations["authors"]
  end

  def test_fold_keeps_numbered_sense_divs_inside_their_article
    arena = antiquities.find { |e| e.entry_id == "arena-cn" }
    assert_includes arena.body, "1. Sand."
    refute(antiquities.any? { |e| e.entry_id == "arena-cn-1" })
  end

  def test_split_emits_nested_persons_and_strips_them_from_the_outer_article
    ids = biography.map(&:entry_id)
    assert_equal %w[abaeus-bio-1 abantidas-bio-1 abdias-bio-1 antipater-bio-13 antipater-bio-13a antipater-bio-14], ids
    outer = biography.find { |e| e.entry_id == "antipater-bio-13" }
    assert_includes outer.body, "the name of at least two PHYSICIANS."
    refute_includes outer.body, "Περὶ Ψυχῆς"
    assert_includes biography.find { |e| e.entry_id == "antipater-bio-13a" }.body, "Περὶ Ψυχῆς"
  end

  def test_biography_dates_become_years
    assert_equal [-264], biography.find { |e| e.entry_id == "abantidas-bio-1" }.annotations["years"]
  end

  def test_output_is_nfc
    (antiquities + biography).each do |entry|
      assert entry.headword.unicode_normalized?(:nfc)
      assert entry.body.unicode_normalized?(:nfc)
    end
  end
end
