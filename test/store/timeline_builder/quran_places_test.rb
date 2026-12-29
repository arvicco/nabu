# frozen_string_literal: true

require "test_helper"
require "json"

# The two Quran texts place each sura by its traditional revelation class
# (metadata revelation_type, Tanzil's sura metadata): a Meccan sura at
# Mecca, a Medinan one at Medina — the attributed composition place,
# riding the work-era composition row with the class named in date_raw.
class QuranPlacesTest < Minitest::Test
  DATES = Nabu::Store::TimelineBuilder::MetadataDates

  def row(slug, revelation_type)
    meta = { "sura" => 2, "work" => "Quran", "revelation_type" => revelation_type }.compact
    DATES.axis_row({ id: 1, metadata_json: JSON.generate(meta) }, DATES::SHAPES.fetch(slug),
                   place_key: DATES::PLACE_KEYS.fetch(slug, "place"), slug: slug)
  end

  def test_a_meccan_sura_is_placed_at_mecca_on_its_composition_row
    %w[quranic-corpus tanzil].each do |slug|
      axis = row(slug, "Meccan")
      assert_equal [610, 632, "composition", "Mecca", "pleiades:29652"],
                   axis.values_at(:not_before, :not_after, :date_class, :place_name, :place_ref), slug
      assert_includes axis[:date_raw], "Meccan sura", "the place's basis is named beside the era"
    end
  end

  def test_a_medinan_sura_is_placed_at_medina
    %w[quranic-corpus tanzil].each do |slug|
      axis = row(slug, "Medinan")
      assert_equal %w[Medina pleiades:814688], axis.values_at(:place_name, :place_ref), slug
      assert_includes axis[:date_raw], "Medinan sura"
    end
  end

  def test_a_sura_without_the_class_keeps_its_date_and_no_place
    axis = row("tanzil", nil)
    assert_equal [610, 632, nil, nil], axis.values_at(:not_before, :not_after, :place_name, :place_ref)
    assert_equal "Quran — attributed composition era c. 610–632 CE", axis[:date_raw]
  end

  def test_the_fixture_suras_carry_the_class_the_rule_reads
    adapter = Nabu::Adapters::Tanzil.new
    workdir = Nabu::TestSupport.fixtures("tanzil")
    doc = adapter.parse(adapter.discover(workdir).find { |ref| ref.id == "urn:nabu:tanzil:1" })
    axis = DATES.axis_row({ id: 1, metadata_json: JSON.generate(doc.metadata) }, :work_era, slug: "tanzil")
    assert_equal "Mecca", axis[:place_name], "Al-Faatiha is a Meccan sura in the Tanzil metadata"
  end

  def test_both_postures_declare_the_places_linked
    postures = Nabu::Postures.load(File.join(Nabu::Config::PROJECT_ROOT, "config", "postures"))
    %w[quranic-corpus tanzil].each do |slug|
      assert_equal "linked", postures.declared(slug, layer: "places").posture, slug
    end
  end
end
