# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::Hieroglyphs + Adapters::Unikemet (P65-2): the Egyptian sign spine as
# a feature module — Unicode 18's Unikemet.txt (5,067 signs, the normative
# UCD data file, the Egyptian analogue of Unihan) read into a pure seam:
# glyph/codepoint → sign record, Gardiner-style (kEH_JSesh) code → sign.
# Trimmed-real fixture (test/fixtures/unikemet/README.md).
class HieroglyphsTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("unikemet"), "Unikemet.txt")

  def signs
    @signs ||= Nabu::Hieroglyphs.load(FIXTURE)
  end

  # --- registry / module shape ---------------------------------------------

  def test_registry_carries_the_module_row_manual
    registry = Nabu::SourceRegistry.load(File.expand_path("../config/sources", __dir__))
    entry = registry["unikemet"]
    refute_nil entry, "unikemet must be registered in config/sources/"
    assert entry.feature_module?
    assert_equal "manual", entry.sync_policy
  end

  # The pin is a VERSIONED release URL (immutable), never /latest/: a new
  # Unicode release is a new pin.
  def test_the_pin_is_the_versioned_unicode_18_release
    assert_equal "https://www.unicode.org/Public/18.0.0/ucd/Unikemet.txt",
                 Nabu::Adapters::Unikemet::DUMP_URL
    assert_equal Nabu::Adapters::Unikemet::DUMP_URL, Nabu::Adapters::Unikemet.manifest.upstream_url
  end

  def test_the_fixture_is_cut_from_the_pinned_release
    assert_equal "# Unikemet-18.0.0.txt", File.foreach(FIXTURE).first.chomp
    assert_equal "N046", signs.sign_for_codepoint("U+13EC7").unik,
                 "18.0 dropped the \"HJ \" prefix from kEH_UniK"
  end

  def test_manifest_records_the_unicode_license_verbatim
    manifest = Nabu::Adapters::Unikemet.manifest
    assert_equal "unikemet", manifest.id
    assert_equal "open", manifest.license_class
    assert_includes manifest.license, "UNICODE LICENSE V3"
  end

  def test_discover_yields_no_documents_and_parse_is_unreachable
    adapter = Nabu::Adapters::Unikemet.new
    assert_empty adapter.discover(Nabu::TestSupport.fixtures("unikemet")).to_a
    ref = Nabu::DocumentRef.new(source_id: "unikemet", id: "urn:nabu:unikemet:x",
                                path: Nabu::TestSupport.fixtures("unikemet"), metadata: {})
    assert_raises(Nabu::ParseError) { adapter.parse(ref) }
  end

  # --- the seam -------------------------------------------------------------

  def test_a_glyph_resolves_to_its_full_record
    falcon = signs.sign_for_glyph("𓅃")
    assert_equal "U+13143", falcon.codepoint
    assert_equal "G-12-002", falcon.cat
    assert_equal "G005", falcon.unik
    assert_equal "C", falcon.core
    assert_equal "A falcon.", falcon.desc
    assert_equal "Logogram (Horus)", falcon.func
    assert_equal "ḥr", falcon.fval
    assert_equal "G5", falcon.jsesh
    assert_equal "G5", falcon.hg
    assert_equal "184,14", falcon.ifao
  end

  def test_a_gardiner_style_code_resolves_via_the_jsesh_field
    assert_equal "U+13171", signs.sign_for_code("G43").codepoint
    assert_equal "U+13216", signs.sign_for_code("N35").codepoint
    assert_nil signs.sign_for_code("Z99")
  end

  # kEH_JSesh is space-delimited and multi-valued (UAX #57): U+130C8
  # carries "D66 D245" and U+131AF "M1E M48" at 18.0 (and at 17.0). Every
  # token is a code of the sign; the field itself stays verbatim.
  def test_every_token_of_a_multi_valued_jsesh_field_resolves
    { "D66" => "U+130C8", "D245" => "U+130C8", "M1E" => "U+131AF", "M48" => "U+131AF" }.each do |code, cp|
      assert_equal cp, signs.sign_for_code(code)&.codepoint, code
      assert signs.code?(code), code
    end
    stylus = signs.sign_for_codepoint("U+130C8")
    assert_equal "D66 D245", stylus.jsesh, "the field value stays verbatim"
    assert_equal %w[D66 D245], stylus.jsesh_codes
    assert_equal %w[G5], signs.sign_for_code("G5").jsesh_codes
    assert_empty signs.sign_for_codepoint("U+1305D").jsesh_codes
    assert_nil signs.sign_for_code("D66 D245"), "the joined value is no code"
  end

  # Upstream pads some values with a space (230 values at 18.0: 189
  # trailing, 42 leading — mostly kEH_Desc, also kEH_FVal "sꜣ "): the
  # padding is no part of the value.
  def test_values_are_stripped_of_outer_whitespace
    assert_equal "sꜣ", signs.sign_for_codepoint("U+1316D").fval
    assert_equal "A sandy hill slope.", signs.sign_for_codepoint("U+1320E").desc
  end

  def test_absent_fields_are_nil_never_placeholders
    legacy = signs.sign_for_codepoint("U+1305D")
    assert_equal "L", legacy.core
    assert_nil legacy.desc, "U+1305D carries no kEH_Desc upstream"
    assert_nil legacy.jsesh
    assert_equal "1305C 13440", legacy.alt_seq
  end

  def test_extended_a_signs_ride_with_default_core
    ext = signs.sign_for_codepoint("U+13460")
    assert_equal "A001F", ext.unik
    assert_nil ext.core, "kEH_Core absent = the upstream default N — stored as absent"
  end

  def test_sign_count_and_glyph_rendering
    assert_equal 14, signs.sign_count,
                 "six original signs + N46 (the <g>-escape lane) + two multi-coded and two padded-value " \
                 "signs + the three code-history signs (U+13057, U+13108, U+13B83)"
    assert_equal "𓈖", signs.sign_for_code("N35").glyph
  end

  def test_load_default_is_nil_without_the_held_file
    Dir.mktmpdir do |dir|
      config = Nabu::Config.load(root: dir)
      assert_nil Nabu::Hieroglyphs.load_default(config: config)
    end
  end
end
