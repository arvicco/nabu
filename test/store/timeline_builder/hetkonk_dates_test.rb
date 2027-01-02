# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # The Konkordanz lane: the held Hittite manuscripts (tlhdig,
  # hittite-glossed) name their fragment in the urn's last segment; the
  # hetkonk module's catalogue records (Košak's Konkordanz, one answer per
  # CTH span) give that fragment's script date and findspot. One
  # attributed-class row per joined manuscript, labeled by lane
  # (axis_source "<slug>-hetkonk") and by the entry it came from.
  class HetkonkDatesTest < Minitest::Test
    include StoreTestDB

    LANE = Nabu::Store::TimelineBuilder::HetkonkDates
    RECORDS = Nabu::Store::TimelineBuilder::HetkonkRecords
    # The fixture tree IS a canonical root: test/fixtures/hetkonk.
    CANONICAL = File.dirname(Nabu::TestSupport.fixtures("hetkonk"))
    PAGE = File.join(Nabu::TestSupport.fixtures("hetkonk"), "span-07.html")

    def setup
      @db = store_test_db
    end

    def seed(slug, urn, withdrawn: false)
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T",
                                          license_class: "attribution")
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: urn, language: "hit",
        content_sha256: urn, revision: 1, withdrawn: withdrawn, metadata_json: JSON.generate({})
      )
    end

    def rows_for(urn)
      doc = @db[:documents].where(urn: urn).first
      @db[:document_axes].where(document_id: doc.fetch(:id)).all
    end

    # --- the records reader --------------------------------------------------

    def test_the_page_reads_lead_and_join_rows_and_agrees_with_its_own_count
      page = RECORDS.parse_page(File.read(PAGE, encoding: "UTF-8"))
      assert_equal [687, 792], [page.tablets, page.fragments], "upstream's count line, verbatim"
      assert_equal(12, page.records.count { |record| record.lead.nil? })
      refute RECORDS.complete?(page), "a trimmed page no longer matches upstream's count"
      lead = page.records.find { |record| record.inventory == "7/b" }
      assert_equal ["KBo 39.49", "530.123", "Bk. A: gr. Gebäude, Raum 4", "jh."],
                   [lead.publication, lead.cth, lead.findspot, lead.script]
      member = page.records.find { |record| record.publication == "KUB 25.23" }
      assert_equal ["VAT 13040", "677/v", "526.14"], [member.inventory, member.lead, member.cth]
      assert_equal "T.I *: Fundort bestimmt durch Join", member.findspot
    end

    # Upstream's count line is not an exact row count: on 2027-01-01 span I
    # answered 2,116 lead / 2,929 rows under "(Oben 2114 Tafeln, 2926
    # Fragmente)" and span X 7,571 / 9,160 under "(Oben 7567 Tafeln, 9156
    # Fragmente)". A few rows either way is upstream's own drift; a short
    # answer is a truncation.
    def test_completeness_tolerates_upstreams_own_drift_and_refuses_a_short_answer
      page = lambda do |leads, rows, tablets, fragments|
        records = Array.new(rows) do |i|
          RECORDS::Record.new(inventory: i.to_s, publication: nil, cth: nil, findspot: ".", script: "k.A.",
                              lead: i < leads ? nil : "0")
        end
        RECORDS::Page.new(records: records, tablets: tablets, fragments: fragments)
      end
      assert RECORDS.complete?(page.call(2116, 2929, 2114, 2926))
      assert RECORDS.complete?(page.call(7571, 9160, 7567, 9156))
      assert RECORDS.complete?(page.call(687, 792, 687, 792))
      refute RECORDS.complete?(page.call(2000, 2800, 2114, 2926)), "a truncated answer"
      refute RECORDS.complete?(page.call(12, 31, 687, 792))
    end

    def test_script_classes_band_on_the_registry_grid_and_the_rest_band_nothing
      record = ->(script) { RECORDS::Record.new(inventory: "x", publication: nil, cth: nil, findspot: ".", script: script, lead: nil) }
      assert_equal [-1650, -1500], RECORDS.band(record.call("ah."))
      assert_equal [-1650, -1350], RECORDS.band(record.call("ah.?/mh.?"))
      assert_equal [-1500, -1350], RECORDS.band(record.call("mh.?"))
      assert_equal [-1350, -1180], RECORDS.band(record.call("jh."))
      assert_equal [-1350, -1180], RECORDS.band(record.call("sjh.")),
                   "a subclass of New Script, no narrower span guessed"
      assert_nil RECORDS.band(record.call("k.A."))
      assert_nil RECORDS.band(record.call("mA")), "an Akkadian class is not on the Hittite grid"
    end

    def test_findspots_fold_the_capitals_areas_and_keep_other_sites
      record = ->(spot) { RECORDS::Record.new(inventory: "x", publication: nil, cth: nil, findspot: spot, script: "k.A.", lead: nil) }
      assert_equal "Ḫattuša", RECORDS.site(record.call("Bk. A: gr. Gebäude, Raum 4"))
      assert_equal "Ḫattuša", RECORDS.site(record.call("T.I *: Fundort bestimmt durch Join"))
      assert_equal "Ḫattuša", RECORDS.site(record.call("HaH: Haus am Hang"))
      assert_equal "Ḫattuša", RECORDS.site(record.call("Ḫattuša"))
      assert_equal "Kuşaklı", RECORDS.site(record.call("Kuşaklı A: (Planquadrat, Bereich, Schicht)"))
      assert_equal "Kayalıpınar", RECORDS.site(record.call("Kayalıpınar: Archiv-Grabung 2015"))
      assert_nil RECORDS.site(record.call("---: Gekauft."))
      assert_nil RECORDS.site(record.call("."))
    end

    def test_keys_meet_the_tlhdig_file_names
      assert_equal "kub.25.23", RECORDS.key("KUB 25.23+")
      assert_equal "dbh.43_2.26", RECORDS.key("DBH 43/2.26")
      assert_equal "kusa.1_1.5", RECORDS.key("KuSa 1/1.5")
      assert_equal "bo.3896", RECORDS.key("bo.3896")
    end

    # --- the lane -------------------------------------------------------------

    def test_a_join_is_dated_and_placed_by_the_fragment_its_name_leads_with
      seed("tlhdig", "urn:nabu:tlhdig:526:kultinv:kub.25.23+")
      counts = LANE.build(catalog: @db, canonical_dir: CANONICAL)
      row = rows_for("urn:nabu:tlhdig:526:kultinv:kub.25.23+").fetch(0)
      assert_equal [-1350, -1180], [row[:not_before], row[:not_after]]
      assert_equal "era", row[:precision]
      assert_equal Nabu::Query::DateBasis::ATTRIBUTED, row[:date_class]
      assert_equal "Ḫattuša", row[:place_name]
      assert_equal "tlhdig-hetkonk", row[:axis_source]
      assert_equal "Košak, Konkordanz der hethitischen Keilschrifttafeln: KUB 25.23 = VAT 13040 — " \
                   "Datierung jh.; Fundort T.I *: Fundort bestimmt durch Join", row[:date_raw]
      assert_equal({ documents: 1, unmatched: 0, uninformative: 0 }, counts.fetch("tlhdig"))
    end

    def test_slash_sigla_inventory_names_and_the_glossed_corpus_join
      seed("tlhdig", "urn:nabu:tlhdig:530:kultinv:dbh.46_2.22")
      seed("tlhdig", "urn:nabu:tlhdig:530:kultinv:bo.3896")
      seed("hittite-glossed", "urn:nabu:hittite-glossed:daam.1.36")
      LANE.build(catalog: @db, canonical_dir: CANONICAL)
      assert_equal "Ḫattuša", rows_for("urn:nabu:tlhdig:530:kultinv:dbh.46_2.22").fetch(0)[:place_name]
      assert_equal [-1350, -1180],
                   rows_for("urn:nabu:tlhdig:530:kultinv:bo.3896").fetch(0).values_at(:not_before, :not_after)
      glossed = rows_for("urn:nabu:hittite-glossed:daam.1.36").fetch(0)
      assert_equal %w[Kayalıpınar hittite-glossed-hetkonk], glossed.values_at(:place_name, :axis_source)
    end

    def test_either_half_rides_alone_and_an_empty_record_mints_nothing
      seed("tlhdig", "urn:nabu:tlhdig:523:hfr:kbo.16.74") # mh., findspot "---"
      seed("tlhdig", "urn:nabu:tlhdig:530:kultinv:kbo.40.44") # k.A., Bk. A
      seed("tlhdig", "urn:nabu:tlhdig:530:kultinv:kbo.99.1")  # not in the Konkordanz page
      counts = LANE.build(catalog: @db, canonical_dir: CANONICAL).fetch("tlhdig")
      dated = rows_for("urn:nabu:tlhdig:523:hfr:kbo.16.74").fetch(0)
      assert_equal [-1500, -1350, nil], dated.values_at(:not_before, :not_after, :place_name)
      placed = rows_for("urn:nabu:tlhdig:530:kultinv:kbo.40.44").fetch(0)
      assert_equal [nil, nil, nil, "Ḫattuša"], placed.values_at(:not_before, :not_after, :precision, :place_name)
      assert_equal({ documents: 2, unmatched: 1, uninformative: 0 }, counts)
    end

    def test_withdrawn_documents_and_other_sources_are_left_alone
      seed("tlhdig", "urn:nabu:tlhdig:526:kultinv:kub.25.23+", withdrawn: true)
      seed("cdli", "urn:nabu:cdli:kub.25.23")
      LANE.build(catalog: @db, canonical_dir: CANONICAL)
      assert_equal 0, @db[:document_axes].count
    end

    def test_refresh_re_derives_a_targets_slice_and_an_absent_module_is_a_no_op
      seed("tlhdig", "urn:nabu:tlhdig:526:kultinv:kub.25.23+")
      LANE.build(catalog: @db, canonical_dir: CANONICAL)
      assert_equal 1, LANE.refresh_source!(catalog: @db, canonical_dir: CANONICAL, slug: "hetkonk")
      assert_equal 1, @db[:document_axes].count, "the refresh replaces, never stacks"
      assert_equal 0, LANE.refresh_source!(catalog: @db, canonical_dir: CANONICAL, slug: "cdli")
      Dir.mktmpdir do |empty|
        assert_equal({ documents: 0, unmatched: 0, uninformative: 0 },
                     LANE.build(catalog: @db, canonical_dir: empty).fetch("tlhdig"))
      end
    end
  end
end
