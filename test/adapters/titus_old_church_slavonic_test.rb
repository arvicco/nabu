# frozen_string_literal: true

require "test_helper"

# TITUS Old Church Slavonic adapter tests: the titus_levels family over
# Schaeken's diplomatic editions of the Kiev Folia and the Prague Fragments
# (one page per leaf, one unit per manuscript line; the Cyrillic lane is the
# text, the Glagolitic rides an annotation). Fixtures are FULL real pages
# (Kiev fol. 1, both Prague leaves) plus the framesets + index frames, and
# one specimen of a rejected twin edition (the Codex Assemanianus page 1 —
# the held ccmh data entry), which discovery never sees.
#
# The bytes are gated (no redistribution): gitignored
# local/fixtures/titus-old-church-slavonic/ (README: re-cut recipe +
# sha256); every data-bearing case SKIPs when absent — StrictSkips fails it
# on this box.
class TitusOldChurchSlavonicTest < Minitest::Test
  include AdapterConformance

  SLUG = "titus-old-church-slavonic"
  FIXTURES = Nabu::TestSupport.local_fixtures(SLUG)
  URN = "urn:nabu:titus-old-church-slavonic"
  ADAPTER = Nabu::Adapters::TitusOldChurchSlavonic

  def conformance_adapter = ADAPTER.new

  def conformance_workdir
    require_fixtures!
    FIXTURES
  end

  def conformance_expected_source_id = SLUG

  def setup
    @adapter = ADAPTER.new
  end

  def documents
    require_fixtures!
    @documents ||= @adapter.discover(FIXTURES).to_h { |ref| [ref.id.split(":").last, @adapter.parse(ref)] }
  end

  def passage(urn)
    documents.values.flat_map(&:passages).find { |p| p.urn == urn }
  end

  def test_manifest_carries_the_credit_duty
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "nc", manifest.license_class
    assert_includes manifest.credit, "Schaeken"
    assert_equal "https://titus.uni-frankfurt.de/texte/etcs/slav/aksl/kievfol/kievf.htm", manifest.upstream_url
  end

  def test_only_the_two_untwinned_editions_are_walked
    assert_equal %w[kievfol praglist], ADAPTER::EDITIONS.keys
  end

  def test_discover_yields_one_document_per_page_and_never_the_twin_edition
    require_fixtures!
    assert_path_exists File.join(FIXTURES, "asseman/assem001.htm"), "the rejected twin specimen is pinned"
    assert_equal %w[kievfol.kievf001 praglist.pragl001 praglist.pragl002],
                 @adapter.discover(FIXTURES).map { |ref| ref.id.split(":").last }.sort
    assert_equal 0, @adapter.discovery_skips(FIXTURES).skipped_by_rule
  end

  def test_one_passage_per_manuscript_line
    assert_equal 22, documents.fetch("kievfol.kievf001").passages.size
    assert_equal 56, documents.fetch("praglist.pragl001").passages.size
    assert_equal 48, documents.fetch("praglist.pragl002").passages.size
    assert(documents.values.all? { |d| d.language == "chu" })
  end

  # The edition id rides metadata, projects as the edition facet, and the
  # titus-ocs-edition rule puts the Prague leaves on the Czech recension the
  # registry names them the witness of; the Kiev Folia stay bare chu.
  def test_the_prague_edition_stages_onto_the_czech_recension
    assert_equal "praglist", documents.fetch("praglist.pragl001").metadata["edition"]
    map = Nabu::FacetMap.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "facet_map.yml"))
    assert_equal({ "edition" => "edition" }, map.fields_for("titus-old-church-slavonic"))
    rule = Nabu::LectRules.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_facet_rules.yml"))
                          .find("titus-ocs-edition")
    assert_equal [%w[titus-old-church-slavonic], "chu", "edition"], [rule.sources, rule.code, rule.facet]
    assert_equal({ "praglist" => "chu/cze" }, rule.map)
  end

  def test_the_kiev_line_keeps_its_cyrillic_text_and_glagolitic_rendering
    first = passage("#{URN}:kievfol.kievf001:Fol.Kiev._1_b_1")
    assert_equal "ВЪ И҃В ДЬНЬ КЛІМЕНТА", first.text
    assert_equal "ⰂⰟ Ⰻ҃Ⰲ ⰄⰠⰐⰠ ⰍⰎⰉⰏⰅⰐⰕⰀ", first.annotations["glagolitic"]
    assert_equal "Line", first.annotations["unit"]
    assert_equal "1", first.annotations["folio"]

    broken = passage("#{URN}:kievfol.kievf001:Fol.Kiev._1_b_3")
    assert_equal "блаженаго кл/имента мѫ-", broken.text, "the hyphen-broken fragment lane stays in the line"
  end

  def test_the_prague_leaf_lines_and_their_headers
    document = documents.fetch("praglist.pragl001")
    assert_equal "Old Church Slavonic — The Prague Fragments (pragl001)", document.title
    assert_equal "praglist", document.metadata["work"]
    assert_equal "J. Schaeken (Leiden)", document.metadata["editors"]
    assert_match(/Grunskij/, document.metadata["bibliography"])
    refute document.metadata.key?("date"), "the header names only the facsimile editions' years — no claim"
    first = passage("#{URN}:praglist.pragl001:Frg.Prag._1_a_1")
    assert_equal "В/ СВѢТІЛЪНѢ ·", first.text
    assert passage("#{URN}:praglist.pragl002:Frg.Prag._2_b_1"), "the second leaf's verso opens a line"
  end

  private

  def require_fixtures!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} local fixtures absent (no redistribution — bytes live in local/fixtures/, never in git)"
  end
end
