# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # The :gregory_aland shape of MetadataDates: the IGNTP Ephesians
  # transcriptions and CNTR's class-1 witnesses carry a Gregory–Aland
  # number and no date; the reference table config/gregory_aland_dates.yml
  # (Wikipedia's lists of NT manuscripts, after Aland's Kurzgefasste Liste)
  # dates them as class "attributed", the list named in date_raw. The
  # metadata below is the shape each adapter stores (Igntp#metadata_for,
  # Cntr#witness_ref).
  class GregoryAlandDatesTest < Minitest::Test
    include StoreTestDB

    SHAPES = Nabu::Store::TimelineBuilder::MetadataDates::SHAPES

    def setup
      @db = store_test_db
    end

    def seed(slug, urn, metadata)
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T",
                                          license_class: "attribution")
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: urn, language: "grc",
        content_sha256: urn, revision: 1, withdrawn: false,
        metadata_json: JSON.generate(metadata)
      )
    end

    def row_for(urn)
      doc = @db[:documents].where(urn: urn).first
      @db[:document_axes].where(document_id: doc.fetch(:id)).first
    end

    def build!(slug)
      Nabu::Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: slug)
    end

    def test_both_holding_sources_register_the_shape
      assert_equal :gregory_aland, SHAPES.fetch("igntp")
      assert_equal :gregory_aland, SHAPES.fetch("cntr")
    end

    def test_igntp_manuscripts_date_as_attributed_by_the_list
      seed("igntp", "urn:nabu:igntp:eph:1739", { "ga" => "1739", "category" => "minuscule" })
      seed("igntp", "urn:nabu:igntp:eph:p46", { "ga" => "P46", "category" => "papyrus" })
      seed("igntp", "urn:nabu:igntp:eph:l60", { "ga" => "L60", "category" => "lectionary" })
      assert_equal 3, build!("igntp")

      minuscule = row_for("urn:nabu:igntp:eph:1739")
      assert_equal [901, 1000], minuscule.values_at(:not_before, :not_after)
      assert_equal "attributed", minuscule[:date_class]
      assert_equal "century", minuscule[:precision]
      assert_equal "igntp", minuscule[:axis_source]
      assert_equal "GA 1739: 10th — Wikipedia, List of New Testament minuscules (1701–1800), " \
                   "after Aland's Kurzgefasste Liste (CC BY-SA)", minuscule[:date_raw]
      assert_equal [175, 225], row_for("urn:nabu:igntp:eph:p46").values_at(:not_before, :not_after)
      lectionary = row_for("urn:nabu:igntp:eph:l60")
      assert_equal [1021, 1021], lectionary.values_at(:not_before, :not_after)
      assert_nil lectionary[:precision]
    end

    # A number read from the printed Liste names that book in date_raw.
    def test_a_number_from_the_printed_liste_names_the_book
      seed("igntp", "urn:nabu:igntp:rom:1243", { "ga" => "1243", "category" => "minuscule" })
      assert_equal 1, build!("igntp")
      row = row_for("urn:nabu:igntp:rom:1243")
      assert_equal [1001, 1100, "attributed"], row.values_at(:not_before, :not_after, :date_class)
      assert_equal "GA 1243: XI — Aland, Kurzgefasste Liste der griechischen Handschriften des Neuen " \
                   "Testaments (2nd ed., Berlin 1994)", row[:date_raw]
    end

    def test_a_supplement_and_an_unlisted_number_stay_undated
      seed("igntp", "urn:nabu:igntp:eph:075s", { "ga" => "075S", "supplement_of" => "075" })
      seed("igntp", "urn:nabu:igntp:eph:0326", { "ga" => "0326" })
      assert_equal 0, build!("igntp")
    end

    def test_cntr_dates_its_gregory_aland_witnesses_only
      seed("cntr", "urn:nabu:cntr:03", { "cntr_id" => "03", "cntr_class" => 1, "identifier_system" => "Gregory-Aland" })
      seed("cntr", "urn:nabu:cntr:61709",
           { "cntr_id" => "61709", "cntr_class" => 2, "identifier_system" => "Trismegistos" })
      seed("cntr", "urn:nabu:cntr:orig",
           { "cntr_id" => "Orig", "cntr_class" => 3, "identifier_system" => "CNTR author abbreviation" })
      assert_equal 1, build!("cntr")

      vaticanus = row_for("urn:nabu:cntr:03")
      assert_equal [301, 400], vaticanus.values_at(:not_before, :not_after)
      assert_equal "attributed", vaticanus[:date_class]
      assert_match(/\AGA 03: 4th — Wikipedia, List of New Testament uncials/, vaticanus[:date_raw])
    end
  end
end
