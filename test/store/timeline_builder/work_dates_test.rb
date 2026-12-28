# frozen_string_literal: true

require "test_helper"
require "json"

module Store
  # The work-date lane: a classical work's own composition date from the
  # cited table config/work_dates.yml. The CTS editions carry only their
  # print year (edition) and the concordance lanes' AUTHOR dating (the
  # author's life, class composition); the work's year must lead — on the
  # hit's date, in the date sort and in the earliest-composed ordering —
  # with the edition's year still available beside it.
  class WorkDatesTest < Minitest::Test
    include StoreTestDB

    LANE = Nabu::Store::TimelineBuilder::WorkDates
    CATILINE = "urn:cts:latinLit:phi0474.phi013.perseus-lat2"
    CATILINE_TB = "urn:cts:latinLit:phi0474.phi013.perseus-lat1.tb"
    CATILINE_ENG = "urn:cts:latinLit:phi0474.phi013.perseus-eng2"
    AENEID = "urn:cts:latinLit:phi0690.phi003.perseus-lat2"
    TABLE = Nabu::WorkDates.new(
      "works" => {
        "urn:cts:latinLit:phi0474.phi013" => { "not_before" => -63, "not_after" => -63, "basis" => "delivered",
                                               "citation" => "OCD4 s.v. Tullius Cicero, Marcus" },
        "urn:cts:latinLit:phi0690.phi003" => { "not_before" => -29, "not_after" => -19, "basis" => "composed",
                                               "citation" => "OCD4 s.v. Virgil" },
        "urn:cts:greekLit:tlg0085.tlg002" => { "not_before" => -472, "not_after" => -472, "basis" => "performed",
                                               "citation" => "hypothesis" }
      },
      "siblings" => {
        "urn:cts:latinLit:phi0690.phi003" => %w[urn:nabu:mqdq:VERG-aene urn:nabu:lasla:VerAen*]
      }
    )

    def setup
      @db = store_test_db
    end

    def seed(slug, urn, language: "lat")
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T", license_class: "attribution")
      doc = Nabu::Store::Document.create(source_id: source.id, urn: urn, title: urn, language: language,
                                         content_sha256: urn, revision: 1, withdrawn: false,
                                         metadata_json: "{}")
      Nabu::Store::Passage.create(document_id: doc.id, urn: "#{urn}:1.1", sequence: 1, language: language,
                                  text: "a", text_normalized: "a", annotations_json: "{}",
                                  content_sha_raw: urn, revision: 1)
      doc
    end

    def axis(doc, from, to, klass, lane, raw = "")
      @db[:document_axes].insert(document_id: doc.id, not_before: from, not_after: to, date_class: klass,
                                 axis_source: lane, date_raw: raw)
    end

    # The live shape of the First Catilinarian: the print year and Cicero's
    # life from the PHI concordance.
    def catiline!
      doc = seed("perseus-latin", CATILINE)
      axis(doc, 1908, 1908, "edition", "perseus-latin", "1908")
      axis(doc, -106, -43, "lifetime", "phi-concordance", "dated by the mqdq concordance (phi0474 → CIC)")
      doc
    end

    def lane_rows(doc) = @db[:document_axes].where(document_id: doc.id, axis_source: LANE::AXIS_SOURCE).all

    def test_every_original_language_edition_of_the_work_gains_its_cited_date
      cat = catiline!
      treebank = seed("perseus-latin-treebank", CATILINE_TB)
      english = seed("perseus-latin", CATILINE_ENG, language: "eng")
      other = seed("perseus-latin", "urn:cts:latinLit:phi0474.phi0130.perseus-lat2")
      counts = LANE.build(catalog: @db, table: TABLE)

      row = lane_rows(cat).fetch(0)
      assert_equal [-63, -63, "composition"], [row[:not_before], row[:not_after], row[:date_class]]
      assert_equal "delivered 63 BCE — the work's date (OCD4 s.v. Tullius Cicero, Marcus)", row[:date_raw]
      assert_equal 1, lane_rows(treebank).size, "the treebank's edition of the same work"
      assert_empty lane_rows(english), "a translation is never dated by the work's composition"
      assert_empty lane_rows(other), "a work number that only begins like the tabled one is another work"
      assert_equal({ "perseus-latin" => 1, "perseus-latin-treebank" => 1 }, counts)
    end

    def test_the_work_date_is_the_primary_date_ahead_of_the_authors_life_and_the_print
      cat = catiline!
      LANE.build(catalog: @db, table: TABLE)
      primary = Nabu::Query::DateBasis.primary_rows(@db, [cat.id]).fetch(cat.id)
      assert_equal [-63, -63, LANE::AXIS_SOURCE], primary.values_at(:not_before, :not_after, :axis_source)
      assert_equal LANE::AXIS_SOURCE, Nabu::Query::DateBasis::WORK_AXIS_SOURCE, "the rank's pin"

      expr_first = @db[:document_axes].where(document_id: cat.id)
                                      .order(Nabu::Query::DateBasis.rank_expr, :not_before).get(:axis_source)
      assert_equal LANE::AXIS_SOURCE, expr_first, "the SQL rank agrees with the Ruby rank"
    end

    def test_the_hit_label_shows_the_composition_date_with_its_years_and_the_print_beside_it
      catiline!
      aeneid = seed("perseus-latin", AENEID)
      axis(aeneid, 1881, 1881, "edition", "perseus-latin", "1881")
      axis(aeneid, -70, -19, "lifetime", "phi-concordance")
      LANE.build(catalog: @db, table: TABLE)
      facts = Nabu::Query::RecordLabels.new(catalog: @db).passages(["#{CATILINE}:1.1", "#{AENEID}:1.1"])

      assert_equal({ span: "63 BCE", basis: "composition", basis_label: "composition", century: "1st c. BCE",
                     not_before: -63, not_after: -63, edition: "1908 CE" }, facts.fetch("#{CATILINE}:1.1").fetch(:date))
      aeneid_date = facts.fetch("#{AENEID}:1.1").fetch(:date)
      assert_equal ["29–19 BCE", -29, -19, "1881 CE"], aeneid_date.values_at(:span, :not_before, :not_after, :edition)
    end

    def test_the_earliest_composed_ordering_reads_the_works_year_not_the_authors_birth
      cat = catiline!
      assert_equal({ cat.id => -106 }, Nabu::Query::Precedence.points(@db, [cat.id]), "before: Cicero's birth")
      LANE.build(catalog: @db, table: TABLE)
      assert_equal({ cat.id => -63 }, Nabu::Query::Precedence.points(@db, [cat.id]))
    end

    # An author's lifetime dates a text for the ordering (its tier after the
    # composition class), and a lifetime that overlaps another holder's
    # work date is no earlier source than the work: it sorts with it.
    def test_a_lifetime_is_a_tier_of_its_own_and_never_leads_a_work_it_overlaps
      cat = catiline!
      point = Nabu::Query::Precedence.point_details(@db, [cat.id]).fetch(cat.id)
      assert_equal [-106, "lifetime", -43], [point.year, point.tier, point.last]
      work = Nabu::Query::Precedence::Point.new(year: -63, tier: Nabu::Query::Precedence::WORK_TIER, last: -63)
      keys = Nabu::Query::Precedence.lead_keys({ a: point, b: work })
      assert_equal [-63, 1], keys[:a], "Cicero's life overlaps the speech: it does not precede it"
      assert_equal [-63, 0], keys[:b]
    end

    def test_a_sync_of_a_cts_source_re_derives_the_lane_and_another_source_is_a_no_op
      cat = catiline!
      seed("oracc", "urn:nabu:oracc:x", language: "akk")
      assert_equal 0, LANE.refresh_source!(catalog: @db, slug: "oracc", table: TABLE)
      assert_equal 1, LANE.refresh_source!(catalog: @db, slug: "perseus-latin", table: TABLE)
      assert_equal 1, LANE.refresh_source!(catalog: @db, slug: "perseus-latin", table: TABLE), "idempotent"
      assert_equal 1, lane_rows(cat).size
    end

    # The same work held in another source under its own id: MQDQ's file
    # code, LASLA's book documents (a trailing * names a prefix), and the
    # Greek siblings GLAUx and Diorisis keyed by the TLG numbers the CTS urn
    # carries (GLAUx's lettered parts included).
    def test_the_same_work_in_other_sources_gains_the_works_date
      mqdq = seed("mqdq", "urn:nabu:mqdq:VERG-aene")
      book = seed("lasla", "urn:nabu:lasla:VerAen01")
      georgics = seed("lasla", "urn:nabu:lasla:VerGeor1")
      longer_code = seed("mqdq", "urn:nabu:mqdq:VERG-aeneX")
      glaux = seed("glaux", "urn:nabu:glaux:0085-002", language: "grc")
      lettered = seed("glaux", "urn:nabu:glaux:0085-002a", language: "grc")
      diorisis = seed("diorisis", "urn:nabu:diorisis:0085:002", language: "grc")
      other = seed("diorisis", "urn:nabu:diorisis:0085:0021", language: "grc")
      counts = LANE.build(catalog: @db, table: TABLE)

      [mqdq, book].each { |doc| assert_equal [-29, -19], lane_rows(doc).fetch(0).values_at(:not_before, :not_after) }
      [glaux, lettered, diorisis].each { |doc| assert_equal(-472, lane_rows(doc).fetch(0)[:not_before]) }
      [georgics, longer_code, other].each { |doc| assert_empty lane_rows(doc), doc.urn }
      assert_equal({ "diorisis" => 1, "glaux" => 2, "lasla" => 1, "mqdq" => 1 }, counts)
    end

    # A document whose urn carries one work's number but whose text is
    # another work (the treebank's Tacitus file: numbered as the Annals,
    # its text the Histories) is named a sibling of the work it is; the
    # number it carries then dates it no more.
    def test_a_document_named_another_works_sibling_takes_that_works_date_only
      table = Nabu::WorkDates.new(
        "works" => {
          "urn:cts:latinLit:phi1351.phi004" => { "not_before" => 100, "not_after" => 110, "basis" => "written",
                                                 "citation" => "Schanz-Hosius II" },
          "urn:cts:latinLit:phi1351.phi005" => { "not_before" => 110, "not_after" => 120, "basis" => "written",
                                                 "citation" => "Schanz-Hosius II" }
        },
        "siblings" => { "urn:cts:latinLit:phi1351.phi004" => ["urn:cts:latinLit:phi1351.phi005.perseus-lat1.tb"] }
      )
      treebank = seed("perseus-latin-treebank", "urn:cts:latinLit:phi1351.phi005.perseus-lat1.tb")
      annals = seed("perseus-latin", "urn:cts:latinLit:phi1351.phi005.perseus-lat2")
      LANE.build(catalog: @db, table: table)

      assert_equal([[100, 110]], lane_rows(treebank).map { |row| row.values_at(:not_before, :not_after) })
      assert_equal([[110, 120]], lane_rows(annals).map { |row| row.values_at(:not_before, :not_after) })
    end

    def test_a_sync_of_a_sibling_source_re_derives_the_lane
      mqdq = seed("mqdq", "urn:nabu:mqdq:VERG-aene")
      assert_equal 1, LANE.refresh_source!(catalog: @db, slug: "mqdq", table: TABLE)
      assert_equal 1, lane_rows(mqdq).size
    end
  end
end
