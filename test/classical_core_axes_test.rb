# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The classical core's kind and date axes, end to end over the real
# fixtures: the five sources (perseus-greek, perseus-latin, glaux,
# diorisis, corpus-corporum) and the witness cllg-freed are parsed by their
# adapters, loaded, faceted, and projected through the SHIPPED
# config/kind_map.yml — so a fold rule that misses a fixture's real label
# fails here, not on the live library. Two extra real Diorisis files
# (test/fixtures/classical-core/diorisis, see its README) ride beside the
# diorisis fixtures as the witnesses of two perseus-greek fixture editions.
class ClassicalCoreAxesTest < Minitest::Test
  include StoreTestDB

  FIVE = %w[perseus-greek perseus-latin glaux diorisis corpus-corporum].freeze

  SOURCES = {
    "perseus-greek" => [Nabu::Adapters::Perseus, File.join("perseus", "greekLit")],
    "perseus-latin" => [Nabu::Adapters::PerseusLatin, File.join("perseus", "latinLit")],
    "glaux" => [Nabu::Adapters::Glaux, "glaux"],
    "diorisis" => [Nabu::Adapters::Diorisis, "diorisis"],
    "corpus-corporum" => [Nabu::Adapters::CorpusCorporum, "corpus-corporum"],
    "cllg-freed" => [Nabu::Adapters::CllgFreed, "cllg-freed"]
  }.freeze

  def setup
    @db = store_test_db
    Dir.mktmpdir("nabu-classical-core") do |tmp|
      diorisis = File.join(tmp, "diorisis")
      FileUtils.mkdir_p(diorisis)
      [Nabu::TestSupport.fixtures("diorisis"), Nabu::TestSupport.fixtures(File.join("classical-core", "diorisis"))]
        .each { |dir| FileUtils.cp(Dir.glob(File.join(dir, "*.xml")), diorisis) }
      SOURCES.each { |slug, (adapter, dir)| load!(slug, adapter, slug == "diorisis" ? diorisis : fixtures(dir)) }
    end
    config = Nabu::Config.load
    Nabu::Store::FacetBuilder.rebuild!(catalog: @db, facet_map: Nabu::FacetMap.load_default(config: config))
    Nabu::Store::KindBuilder.rebuild!(catalog: @db, kinds: Nabu::Kinds.load_default(config: config))
  end

  def fixtures(dir) = Nabu::TestSupport.fixtures(dir)

  def load!(slug, adapter, workdir)
    source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: adapter.name,
                                        license_class: "attribution")
    Nabu::Store::Loader.new(db: @db, source: source).load_from(adapter.new, workdir: workdir, full: true)
  end

  def live(slug)
    @db[:documents].where(source_id: @db[:sources].where(slug: slug).select(:id), withdrawn: false)
  end

  def kinded(slug)
    @db[:document_facets].where(facet: "kind", document_id: live(slug).select(:id))
                         .exclude(value: Nabu::Kinds::UNMAPPED).select(:document_id).distinct.count
  end

  def test_kind_coverage_over_the_five_sources_fixtures_is_above_ninety_percent
    total = FIVE.sum { |slug| live(slug).count }
    covered = FIVE.sum { |slug| kinded(slug) }
    detail = FIVE.map { |slug| "#{slug} #{kinded(slug)}/#{live(slug).count}" }.join(", ")
    assert_operator total, :>, 0
    assert_operator covered.fdiv(total), :>, 0.9, "kind coverage #{covered}/#{total} (#{detail})"
  end

  def test_every_source_of_the_five_carries_kinds
    FIVE.each { |slug| assert_operator kinded(slug), :>, 0, "#{slug} carries no kind" }
  end

  def test_the_iliad_is_epic_by_the_tlg_canons_epithet
    iliad = live("perseus-greek").where(urn: "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2").get(:id)
    kinds = @db[:document_facets].where(facet: "kind", document_id: iliad).select_map(%i[value raw])
    assert_equal [["literary/narrative/epic", "cllg-freed tlg0012.tlg001: Epic."]], kinds
  end

  # The date side over the same fixtures: the Iliad's primary date is the
  # composition envelope the TLG canon gives the work (via cllg-freed), not
  # its edition's print year.
  def test_the_iliad_dates_by_its_composition_not_its_print
    Nabu::Store::TimelineBuilder.rebuild!(catalog: @db, canonical_dir: Dir.pwd)
    timeline = Nabu::Query::Show.new(catalog: @db).run("urn:cts:greekLit:tlg0012.tlg001.perseus-grc2").timeline
    assert_equal [-800, -701, "composition"], [timeline.not_before, timeline.not_after, timeline.date_class]
  end

  def test_livy_is_historiography_by_his_author_prefix
    livy = live("perseus-latin").where(urn: "urn:cts:latinLit:phi0914.phi0011.perseus-lat3").get(:id)
    assert_equal ["historiography"],
                 @db[:document_facets].where(facet: "kind", document_id: livy).select_map(:value)
  end
end
