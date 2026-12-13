# frozen_string_literal: true

require "test_helper"

# Nabu::Ligre — the pure read seam over the LiGre Lemma Bank Turtle dump
# (the Greek twin of Nabu::Lila): a folded Greek lemma → its LiGre
# record(s) {IRI, citation form, POS, gender, spellings, related lemmas}.
# Exercised against the real trimmed ttl/ligre_lemmabank.ttl fixture
# (test/fixtures/ligre/README.md).
class LigreTest < Minitest::Test
  DUMP = File.join(Nabu::TestSupport.fixtures("ligre"), "ttl", "ligre_lemmabank.ttl")
  IRI = Nabu::Ligre::LEMMA_IRI

  def resolver
    @resolver ||= Nabu::Ligre.load(DUMP)
  end

  def one(form)
    records = resolver.lookup(form)
    assert_equal 1, records.size, "expected exactly one LiGre record for #{form.inspect}"
    records.first
  end

  def test_resolves_a_lemma_to_its_record
    rec = one("αὐτοκράτωρ")
    assert_equal "#{IRI}15308", rec.ligre_id
    assert_equal "αὐτοκράτωρ", rec.form
    assert_equal "noun", rec.pos
    assert_equal "masculine", rec.gender
    assert_equal ["αὐτοκράτωρ"], rec.variants
    refute rec.deprecated?
  end

  def test_a_verb_carries_no_gender_and_a_proper_noun_its_pos
    assert_nil one("ἀπενέπω").gender
    assert_equal "proper_noun", one("Λυσίμαχος").pos
  end

  def test_a_spelling_variant_reaches_the_one_lemma
    via_variant = one("ἀπεννέπω")
    assert_equal "ἀπενέπω", via_variant.form
    assert_equal %w[ἀπενέπω ἀπεννέπω], via_variant.variants
  end

  def test_homographs_both_answer
    assert_equal %W[#{IRI}1 #{IRI}100049], resolver.lookup("α").map(&:ligre_id).sort
    assert_equal %w[noun numeral], resolver.lookup("α").map(&:pos).sort
  end

  def test_lemma_variants_point_both_ways
    assert_equal ["#{IRI}20474"], one("δέομαι").lemma_variants
    assert_equal ["#{IRI}100152"], one("δέω").lemma_variants
  end

  def test_a_retired_lemma_is_found_by_id_but_never_by_form
    retired = resolver.find("23459")
    assert retired.deprecated?
    assert_equal "#{IRI}23458", retired.replaced_by
    assert_equal ["#{IRI}23458"], resolver.lookup("δίχα").map(&:ligre_id)
  end

  def test_lookup_folds_case_and_accents_like_the_house_greek_fold
    assert_equal one("λόγος").ligre_id, one("ΛΟΓΟΣ").ligre_id
    assert_equal one("λόγος").ligre_id, one("λογος").ligre_id
  end

  def test_the_dataset_block_is_not_a_lemma_and_misses_are_empty
    assert_equal 10, resolver.size, "9 live lemmas + 1 retired; the LemmaBank block is skipped"
    assert_equal 9, resolver.live_count
    assert_empty resolver.lookup("οὐδαμῶςλέξις")
    assert_nil resolver.find("LemmaBank")
  end

  def test_load_default_is_nil_without_the_canonical_tree
    Dir.mktmpdir do |dir|
      config = Struct.new(:canonical_dir).new(dir)
      assert_nil Nabu::Ligre.load_default(config: config)
    end
  end
end
