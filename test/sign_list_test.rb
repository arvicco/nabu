# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::SignList (P53-1): the pure READ seam over the OSL sign list
# (canonical/osl/00lib/osl.asl via Nabu::Adapters::AslParser) — the
# CldfSpine/Lila feature-module posture. P53-2's `nabu signs` query surface
# builds on exactly this API: value → candidate sign records, name/alias →
# record. Values are looked up as OSL spells them (the C-ATF ASCII fold is
# the P53-2 tokenizer's concern, not this seam's).
class SignListTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("osl"), "osl.asl")

  def list
    @list ||= Nabu::SignList.load(FIXTURE)
  end

  # --- nearest: a mistyped name → the signs it was meant to be ---------------

  def test_nearest_answers_the_signs_spelled_closest_to_a_mistyped_name
    assert_equal ["MIN"], list.nearest("MINN").map(&:name)
    assert_includes list.nearest("šešš").map(&:name), "ŠEŠ"
    assert_empty list.nearest("v"), "nothing near is nothing"
  end

  # --- lookup: value → candidates -------------------------------------------

  def test_lookup_is_a_deterministic_single_hit_for_an_unambiguous_value
    candidates = list.lookup("šeš")
    assert_equal 1, candidates.size
    assert_equal "ŠEŠ", candidates.first.name
    assert_equal ["U+122C0"], candidates.first.codepoints
    assert_equal "𒋀", candidates.first.ucun
    assert_equal "o0002834", candidates.first.oid
  end

  def test_lookup_resolves_the_uri5_compound_to_its_useq
    candidates = list.lookup("uri₅")
    assert_equal ["|ŠEŠ.AB|"], candidates.map(&:name)
    assert_equal %w[U+122C0 U+1200A], candidates.first.codepoints, "uri₅ → 𒋀𒀊"
    assert_equal "𒋀𒀊", candidates.first.ucun
  end

  def test_an_ambiguous_value_returns_all_candidates_never_one_silently
    candidates = list.lookup("idₓ")
    assert_equal ["|A.BARA₂|", "|UD.ŠEŠ.KI|"], candidates.map(&:name),
                 "idₓ lives on two fixture signs (six upstream) — the caller disambiguates"
  end

  def test_lookup_reaches_values_on_variant_forms
    candidates = list.lookup("nannaₓ")
    assert_equal ["|ŠEŠ.NA|"], candidates.map(&:name),
                 "the form record itself is the candidate — it has its own encoding"
    assert_equal %w[U+122C0 U+1223E], candidates.first.codepoints
    # The kunga₃ incident (owner, 2026-07-29): a value can live on BOTH an
    # independent sign and a same-named form of ANOTHER sign — without the
    # parent, the two candidates render identically and look like a bug.
    assert_equal "|ŠEŠ.KI|", candidates.first.parent_name,
                 "a form candidate names the sign it is a variant of"
  end

  def test_top_level_records_carry_no_parent
    assert_nil list.sign("ŠEŠ").parent_name
  end

  def test_lookup_of_a_deprecated_value_still_resolves
    assert_equal ["AK"], list.lookup("aŋ").map(&:name),
                 "OSL deprecated the reading, but texts transliterated with it must resolve"
  end

  def test_lookup_of_an_unknown_value_is_empty
    assert_empty list.lookup("nosuchvalue₉₉")
  end

  # --- the language filter --------------------------------------------------

  def test_language_qualified_values_are_filtered_by_language
    assert_equal ["|AN.SAG@g|"], list.lookup("ṣillu").map(&:name),
                 "no language filter → every candidate"
    assert_equal ["|AN.SAG@g|"], list.lookup("ṣillu", language: "akk").map(&:name)
    assert_empty list.lookup("ṣillu", language: "sux"),
                 "an %akk-qualified value is not a Sumerian reading"
  end

  def test_unqualified_values_pass_every_language_filter
    assert_equal ["ŠEŠ"], list.lookup("šeš", language: "akk").map(&:name)
    assert_equal ["ŠEŠ"], list.lookup("šeš", language: "sux").map(&:name)
  end

  # --- sign: name / alias → record ------------------------------------------

  def test_sign_resolves_by_name
    assert_equal "o0002834", list.sign("ŠEŠ").oid
    assert_equal "U+1222B", list.sign("MIN").codepoint
  end

  def test_sign_resolves_by_aka_alias
    assert_equal "|A.BARA₂|", list.sign("|A.BARAG|").name,
                 "@aka |A.BARAG| points at |A.BARA₂|"
  end

  def test_sign_resolves_a_variant_form_name
    assert_equal "|AB.ŠEŠ|", list.sign("|AB.ŠEŠ|").name
    assert_equal %w[U+1200A U+122C0], list.sign("|AB.ŠEŠ|").codepoints
  end

  def test_sign_of_an_unknown_name_is_nil
    assert_nil list.sign("NOSUCHSIGN")
  end

  # --- sign_for_glyph: rendered glyph → record (P65-1, the char-card lane) --

  def test_sign_for_glyph_resolves_a_single_sign
    assert_equal "ŠEŠ", list.sign_for_glyph("𒋀").name
  end

  def test_sign_for_glyph_resolves_a_compound_by_its_rendered_sequence
    assert_equal "|ŠEŠ.AB|", list.sign_for_glyph("𒋀𒀊").name
  end

  def test_sign_for_glyph_of_an_unknown_glyph_is_nil
    assert_nil list.sign_for_glyph("𒀸")
  end

  # --- signs_for_list_number: the @list concordance lane (P65 gate) ---------

  def test_a_qualified_list_token_resolves_to_its_sign
    pairs = list.signs_for_list_number("MZL535")
    assert_equal([%w[ŠEŠ MZL535]], pairs.map { |record, token| [record.name, token] })
    assert_equal ["AK"], list.signs_for_list_number("mzl 127").map { |r, _| r.name },
                 "case and spaces are input noise"
  end

  def test_a_bare_number_matches_across_every_held_list
    assert_equal(["ŠEŠ"], list.signs_for_list_number("535").map { |r, _| r.name })
    names = list.signs_for_list_number("70").map { |r, _| r.name }
    assert_equal ["AK", "|IGI.DIB|"], names,
                 "70 lives on two DIFFERENT signs (AK ASY070, |IGI.DIB| RSP070) — both returned"
  end

  def test_leading_zeros_and_suffix_marks_are_upstream_notation_not_identity
    assert_equal(["ŠEŠ"], list.signs_for_list_number("021b").map { |r, _| r.name })
    assert_equal ["ŠEŠ"], list.signs_for_list_number("21b").map { |r, _| r.name },
                 "ABZL021b answers with and without its leading zero"
    assert_equal ["MIN"], list.signs_for_list_number("39b").map { |r, _| r.name },
                 "RSP039^b: the ^ variant mark is notation"
  end

  def test_an_unknown_list_number_is_empty
    assert_empty list.signs_for_list_number("999999")
    assert_empty list.signs_for_list_number("not-a-number")
  end

  # --- honesty: unencoded signs ---------------------------------------------

  def test_a_codepoint_less_sign_reports_nil_codepoints
    record = list.sign("|A×AN|")
    refute_nil record
    assert_nil record.codepoints, "no Unicode encoding upstream — nil, not an error"
    assert_nil record.ucun
  end

  # --- census ---------------------------------------------------------------

  def test_sign_count_counts_top_level_signs
    assert_equal 13, list.sign_count
  end

  # --- load_default: the lane-off posture -----------------------------------

  def test_load_default_is_nil_when_the_canonical_asset_is_absent
    Dir.mktmpdir do |dir|
      config = Nabu::Config.load(root: dir)
      assert_nil Nabu::SignList.load_default(config: config),
                 "no canonical/osl/00lib/osl.asl → lane off, byte-identical behavior"
    end
  end

  def test_load_default_reads_the_canonical_asset_and_memoizes
    Nabu::SignList.reset!
    Dir.mktmpdir do |dir|
      asl = File.join(dir, "canonical", "osl", "00lib")
      FileUtils.mkdir_p(asl)
      FileUtils.cp(FIXTURE, File.join(asl, "osl.asl"))
      config = Nabu::Config.load(root: dir)
      loaded = Nabu::SignList.load_default(config: config)
      refute_nil loaded
      assert_equal 13, loaded.sign_count
      assert_same loaded, Nabu::SignList.load_default(config: config), "the load is memoized"
    end
  ensure
    Nabu::SignList.reset!
  end
end
