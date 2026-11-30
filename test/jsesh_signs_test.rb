# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "digest"

# Nabu::JseshSigns + Adapters::JseshSigns: JSesh's sign description file
# (CC BY 4.0) as a feature module — the unikemet shape, zero document
# rows — read into a pure seam keyed by JSesh code: variant-of relations
# (and their inverse), contained parts (and their inverse), MdC
# transliteration values, tags with en/fr labels, sign notes. Trimmed-real
# fixture (test/fixtures/jsesh-signs/README.md).
class JseshSignsTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("jsesh-signs")
  FIXTURE = File.join(FIXTURES, "signs_description.xml")

  def signs
    @signs ||= Nabu::JseshSigns.load(FIXTURE)
  end

  # --- registry / module shape ---------------------------------------------

  def test_registry_carries_the_module_row_wired_manual_requiring_unikemet
    registry = Nabu::SourceRegistry.load(File.expand_path("../config/sources", __dir__))
    entry = registry["jsesh-signs"]
    refute_nil entry, "jsesh-signs must be registered in config/sources/"
    assert entry.feature_module?
    assert_equal "manual", entry.sync_policy
    assert_equal %w[unikemet], entry.requires
    assert entry.wired
  end

  def test_manifest_records_the_readme_license_sentence_verbatim
    manifest = Nabu::Adapters::JseshSigns.manifest
    assert_equal "jsesh-signs", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "signs_description.xml` is licensed under " \
                                      "[CC-BY](https://creativecommons.org/licenses/by/4.0/)."
  end

  def test_discover_yields_no_documents_and_parse_is_unreachable
    adapter = Nabu::Adapters::JseshSigns.new
    assert_empty adapter.discover(FIXTURES).to_a
    ref = Nabu::DocumentRef.new(source_id: "jsesh-signs", id: "urn:nabu:jsesh-signs:x",
                                path: FIXTURES, metadata: {})
    assert_raises(Nabu::ParseError) { adapter.parse(ref) }
  end

  # --- fetch: one pinned raw file, sha256 verified before the tree moves ----

  def test_fetch_lands_the_file_and_verifies_the_pin
    body = File.binread(FIXTURE)
    stub_request(:get, Nabu::Adapters::JseshSigns::FILE_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      report = Nabu::Adapters::JseshSigns.new(file_sha256: Digest::SHA256.hexdigest(body)).fetch(dir)
      assert_equal body, File.binread(File.join(dir, "signs_description.xml"))
      refute_nil report.sha
    end
  end

  def test_fetch_aborts_on_sha_drift_with_the_tree_untouched
    body = File.binread(FIXTURE)
    stub_request(:get, Nabu::Adapters::JseshSigns::FILE_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |dir|
      error = assert_raises(Nabu::FetchError) do
        Nabu::Adapters::JseshSigns.new(file_sha256: "0" * 64).fetch(dir)
      end
      assert_match(/re-pin/, error.message)
      refute File.exist?(File.join(dir, "signs_description.xml"))
    end
  end

  def test_the_pin_is_a_commit_raw_url_never_a_branch
    assert_match(%r{\Ahttps://raw\.githubusercontent\.com/rosmord/jsesh/\h{40}/jsesh/src/main/resources/},
                 Nabu::Adapters::JseshSigns::FILE_URL)
    assert_match(/\A\h{64}\z/, Nabu::Adapters::JseshSigns::FILE_SHA256)
  end

  # --- the seam -------------------------------------------------------------

  def test_every_sign_record_of_the_fixture_is_held
    assert_equal 17, signs.sign_count
    assert_equal %w[A1 A1A A1B A5 A77 Aa13VARA G1000 G43 G43A G5 N35 N46 N46A US1Z100EXT Z7 nTrw nn],
                 signs.codes.sort
  end

  # The 45 extended codes of the pin (US-prefixed proposals, VARA/EXTU
  # suffixes, four-digit numbers, lower-case MdC words) are held and
  # answer the exact-key membership check like any Gardiner code; a code
  # the file does not carry, however code-like, is not a member.
  def test_extended_codes_are_held_and_answer_the_membership_check
    %w[US1Z100EXT Aa13VARA G1000 nTrw nn].each do |code|
      assert signs.code?(code), "#{code} is a sign code of the file"
      assert_equal code, signs.sign_for_code(code).code
    end
    assert signs.code?("A1")
    %w[US1Z999EXT nTr NN amor].each { |text| refute signs.code?(text), "#{text} is not a held code" }
    values = signs.sign_for_code("US1Z100EXT").values.map { |v| [v.value, v.use] }
    assert_equal [%w[n palette], %w[z palette]], values
  end

  def test_transliteration_values_stay_verbatim_mdc_with_type_and_use
    values = signs.sign_for_code("A1").values
    triples = values.map { |v| [v.value, v.type, v.use] }
    assert_equal [%w[i ideogram keyboard], %w[z ideogram palette]], triples
    assert_equal ["Hr"], signs.sign_for_code("G5").values.map(&:value)
  end

  def test_variant_of_carries_similarity_and_the_linguistic_degree
    variant = signs.sign_for_code("G43").variant_of.first
    assert_equal "Z7", variant.code
    assert variant.similar
    assert_equal "full", variant.linguistic
    assert_equal "partial", signs.sign_for_code("A1A").variant_of.first.linguistic
  end

  def test_the_inverse_variant_relation_lists_the_variants_of_a_sign
    assert_equal %w[A1A A1B], signs.sign_for_code("A1").variants
    assert_equal %w[G43], signs.sign_for_code("Z7").variants
    assert_equal %w[N46A], signs.sign_for_code("N46").variants
  end

  def test_contains_and_its_inverse
    assert_equal %w[Aa5 O38], signs.sign_for_code("A5").contains
    assert_empty signs.sign_for_code("A1").contains
    # Aa5/O38 are not fixture signs: part_of answers only on held records.
    assert_nil signs.sign_for_code("Aa5")
    assert_empty signs.sign_for_code("A5").part_of
    assert_equal %w[H6 A1], signs.sign_for_code("A77").contains
    assert_equal %w[A77], signs.sign_for_code("A1").part_of
  end

  def test_tags_and_their_labels
    assert_equal ["seated", "holding nothing"], signs.sign_for_code("A1").tags
    assert_equal({ "en" => "falcon", "fr" => "faucon" }, signs.tag_labels["falcon"])
  end

  def test_descriptions_keep_jsesh_markup_verbatim_by_language
    description = signs.sign_for_code("A1").descriptions.fetch("en")
    assert description.start_with?("A1-+l has various values")
    assert_includes description, "+iJEA +s-+l60, p. 247-249."
    assert_empty signs.sign_for_code("G5").descriptions
  end

  def test_always_display_is_upstream_flag
    assert signs.sign_for_code("A1").always_display
    refute signs.sign_for_code("A1A").always_display
  end

  def test_unknown_code_is_nil
    assert_nil signs.sign_for_code("Z99")
  end

  def test_load_default_is_nil_without_the_canonical_file
    Dir.mktmpdir do |dir|
      config = Struct.new(:canonical_dir).new(dir)
      Nabu::JseshSigns.reset!
      assert_nil Nabu::JseshSigns.load_default(config: config)
    end
  end
end
