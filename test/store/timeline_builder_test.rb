# frozen_string_literal: true

require "test_helper"
require "json"
require "tmpdir"
require "fileutils"

module Store
  # Nabu::Store::TimelineBuilder (P15-2): the date/place extractors over trimmed-real
  # HGV fixtures (test/fixtures/timeline/) + catalog-side goo300k/IMP year suffixes.
  # A fresh in-memory catalog seeded with the DDbDP documents the HGV records
  # join to, so the ddb-hybrid↔urn join is exercised end to end.
  class TimelineBuilderTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    FIXTURE_DIR = File.expand_path("../fixtures/timeline", __dir__)

    def setup
      @db = store_test_db
      @source = Nabu::Store::Source.create(
        slug: "papyri-ddbdp", name: "DDbDP", adapter_class: "T", license_class: "open"
      )
    end

    def make_document(urn, source: @source, language: "grc")
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: urn, language: language,
        content_sha256: urn, revision: 1, withdrawn: false
      )
    end

    def timeline_for(urn)
      doc = @db[:documents].where(urn: urn).first
      @db[:document_axes].where(document_id: doc.fetch(:id)).first
    end

    def build!
      Nabu::Store::TimelineBuilder.rebuild!(catalog: @db, canonical_dir: FIXTURE_DIR)
    end

    # -- MetadataDates (P47-r2): the shared EDR/Elephantine catalog shape ----

    def seed_metadata_doc(slug, urn, metadata)
      source = Nabu::Store::Source.where(slug: slug).first ||
               Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "T",
                                          license_class: "attribution")
      Nabu::Store::Document.create(
        source_id: source.id, urn: urn, title: urn, language: "arc",
        content_sha256: urn, revision: 1, withdrawn: false,
        metadata_json: JSON.generate(metadata)
      )
    end

    def test_metadata_dates_mint_axis_rows_for_both_shape_sources
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:100067",
                        { "date" => { "not_before" => -223, "raw" => "date in text" },
                          "place" => { "ancient" => "Elephantine" } })
      seed_metadata_doc("edr", "urn:nabu:edr:edr000001",
                        { "date" => { "not_before" => -50, "not_after" => 1, "raw" => "-50 BC - 1 AD" },
                          "place" => { "ancient" => "Roma" } })
      summary = build!
      assert_equal 1, summary.metadata_dates.fetch("elephantine")
      assert_equal 1, summary.metadata_dates.fetch("edr")

      row = timeline_for("urn:nabu:elephantine:100067")
      assert_equal(-223, row[:not_before])
      assert_nil row[:not_after]
      assert_equal "Elephantine", row[:place_name]
      assert_equal "elephantine", row[:axis_source]
      assert_equal 1, timeline_for("urn:nabu:edr:edr000001")[:not_after]
    end

    # P62-0: the ebl shape — the top-level `period` label banded through
    # the ruled config/period_bands.yml table (the P61-1 sweep's pending,
    # served: ~23k ebl docs carry these labels). An unruled label
    # (Standard Babylonian, Uncertain) mints nothing, honestly; the 40
    # Seleucid day/month objects band coarsely under "Seleucid".
    def test_metadata_dates_ebl_period_labels_band_via_the_ruled_table
      seed_metadata_doc("ebl", "urn:nabu:ebl:k1", { "period" => "Neo-Assyrian" })
      seed_metadata_doc("ebl", "urn:nabu:ebl:k2", { "period" => "Sargonic" })
      seed_metadata_doc("ebl", "urn:nabu:ebl:k3", { "period" => "Standard Babylonian" })
      summary = build!
      assert_equal 2, summary.metadata_dates.fetch("ebl")

      row = timeline_for("urn:nabu:ebl:k1")
      assert_equal(-911, row[:not_before])
      assert_equal(-612, row[:not_after])
      assert_equal "Neo-Assyrian", row[:date_raw]
      assert_equal "ebl", row[:axis_source]
      assert_equal(-2340, timeline_for("urn:nabu:ebl:k2")[:not_before], "ebl's Sargonic = Old Akkadian")
      assert_nil timeline_for("urn:nabu:ebl:k3"),
                 "a REGISTER label misfiled as a period mints no date claim"
    end

    # P104-1 (the aggressive-mining law, owner-ruled 2026-09-26): the seal shape — the Texts Hierarchy
    # period strings banded through the ruled table (the posture's own
    # named candidate, served), with the Provenance field riding as the
    # place name (the HGV place-only precedent; upstream's explicit
    # "Unknown" mints no place).
    def test_metadata_dates_seal_periods_band_and_provenance_places
      seed_metadata_doc("seal", "urn:nabu:seal:6",
                        { "period" => "Old Babylonian", "provenance" => "Sippar (mod. Tell Abu Ḥabbah)" })
      seed_metadata_doc("seal", "urn:nabu:seal:7",
                        { "period" => "Middle Babylonian/Assyrian", "provenance" => "Unknown" })
      seed_metadata_doc("seal", "urn:nabu:seal:8",
                        { "period" => "Later Periods (SB, NA, LB)" })
      summary = build!
      assert_equal 3, summary.metadata_dates.fetch("seal")

      row = timeline_for("urn:nabu:seal:6")
      assert_equal(-1900, row[:not_before])
      assert_equal(-1600, row[:not_after])
      assert_equal "Old Babylonian", row[:date_raw]
      assert_equal "Sippar (mod. Tell Abu Ḥabbah)", row[:place_name]
      assert_equal "seal", row[:axis_source]

      composite = timeline_for("urn:nabu:seal:7")
      assert_equal(-1400, composite[:not_before])
      assert_equal(-1000, composite[:not_after], "MB/MA composite = the two bands joined")
      assert_nil composite[:place_name], "upstream's explicit Unknown is not a findspot"

      later = timeline_for("urn:nabu:seal:8")
      assert_equal(-1000, later[:not_before])
      assert_equal 75, later[:not_after], "first millennium through the last dated cuneiform text"
    end

    # P142: the Aegean ceramic phases end to end — REAL fixture documents
    # parsed by their adapters (DĀMOS PY Tn 316, chronology "LH IIIB2/LH
    # IIIC"; SigLA HT 10a, period "LM IB") seeded with the metadata the
    # parse minted, then banded by MetadataDates :period_label through
    # the ruled Aegean rows — the normal machinery, no hand-written shape.
    def test_metadata_dates_aegean_phases_band_real_damos_and_sigla_documents
      seed_parsed("damos", Nabu::Adapters::Damos.new, Nabu::TestSupport.fixtures("damos"), "urn:nabu:damos:4985")
      seed_parsed("sigla", Nabu::Adapters::Sigla.new, Nabu::TestSupport.fixtures("sigla"), "urn:nabu:sigla:HT_10a")
      summary = build!
      assert_equal 1, summary.metadata_dates.fetch("damos")
      assert_equal 1, summary.metadata_dates.fetch("sigla")

      pylos = timeline_for("urn:nabu:damos:4985")
      assert_equal [-1230, -1070], [pylos[:not_before], pylos[:not_after]], "the Pylos archive horizon envelope"
      assert_equal "LH IIIB2/LH IIIC", pylos[:date_raw]
      assert_equal "Pylos", pylos[:place_name]

      ht = timeline_for("urn:nabu:sigla:HT_10a")
      assert_equal [-1500, -1450], [ht[:not_before], ht[:not_after]], "LM IB, the conventional span"
      assert_equal "LM IB", ht[:date_raw]
      assert_equal "Haghia Triada", ht[:place_name]
    end

    def seed_parsed(slug, adapter, workdir, urn)
      ref = adapter.discover(workdir).find { |r| r.id == urn } || flunk("#{urn} not discovered")
      seed_metadata_doc(slug, urn, adapter.parse(ref).metadata)
    end

    # P104-1 (attributed-era dating, its own labeled class): the cbeta shape — the header byline's
    # dynasty seat banded through the ruled table as an ERA claim
    # (precision "era", the distinct honestly-labeled date class; the
    # verbatim byline rides date_raw). No dynasty in the ruled table
    # (an Indian master, 失譯 "translator lost") mints nothing.
    def test_metadata_dates_cbeta_dynasty_bylines_band_as_era_claims
      seed_metadata_doc("cbeta", "urn:nabu:cbeta:T01n0001",
                        { "author" => "後秦 佛陀耶舍共竺佛念譯", "dynasty" => "後秦",
                          "translator" => "佛陀耶舍共竺佛念" })
      seed_metadata_doc("cbeta", "urn:nabu:cbeta:T30n1579",
                        { "author" => "唐 玄奘譯", "dynasty" => "唐", "translator" => "玄奘" })
      seed_metadata_doc("cbeta", "urn:nabu:cbeta:T99n9999", { "author" => "失譯" })
      summary = build!
      assert_equal 2, summary.metadata_dates.fetch("cbeta")

      row = timeline_for("urn:nabu:cbeta:T01n0001")
      assert_equal 384, row[:not_before]
      assert_equal 417, row[:not_after]
      assert_equal "era", row[:precision], "attributed-era dating wears its own label"
      assert_equal "後秦 佛陀耶舍共竺佛念譯", row[:date_raw]

      tang = timeline_for("urn:nabu:cbeta:T30n1579")
      assert_equal 618, tang[:not_before]
      assert_equal 907, tang[:not_after]
      assert_nil timeline_for("urn:nabu:cbeta:T99n9999"), "no dynasty seat — no claim invented"
    end

    # P81-1: the ebl era ladder — the exact lanes P62-0 deliberately left
    # out, now in at YEAR grain: a Seleucid-era date object converts
    # exactly (SE 1 begins Nisanu, spring 311 BCE, so SE Y spans the two
    # Julian years (312−Y)/(311−Y) BCE — month/day ride raw, never a
    # sub-year bound); a regnal date object bands to the king's own
    # upstream-stated reign span ("555–539", unsigned BCE, descending).
    # Regnal-year arithmetic stays deliberately out (accession-convention
    # judgment); broken/uncertain years fall through to the period band.
    def test_metadata_dates_ebl_seleucid_date_objects_convert_exactly
      # The real shape of urn:nabu:ebl's BM 1878,0730.7 (SE Arsaces 219).
      seed_metadata_doc("ebl", "urn:nabu:ebl:se1",
                        { "period" => "Parthian",
                          "date" => { "isSeleucidEra" => true,
                                      "year" => { "isBroken" => false, "isUncertain" => false,
                                                  "value" => "219" },
                                      "month" => { "isBroken" => false, "isIntercalary" => false,
                                                   "isUncertain" => false, "value" => "1" },
                                      "day" => { "isBroken" => false, "isUncertain" => false,
                                                 "value" => "28" } } })
      seed_metadata_doc("ebl", "urn:nabu:ebl:se2",
                        { "period" => "Hellenistic",
                          "date" => { "isSeleucidEra" => true,
                                      "year" => { "isBroken" => false, "isUncertain" => false,
                                                  "value" => "" } } })
      build!

      row = timeline_for("urn:nabu:ebl:se1")
      assert_equal(-93, row[:not_before], "SE 219 = 93/92 BCE, not the Parthian band")
      assert_equal(-92, row[:not_after])
      assert_equal "SE 219, month 1, day 28", row[:date_raw]
      blank = timeline_for("urn:nabu:ebl:se2")
      assert_equal(-323, blank[:not_before], "a blank SE year falls through to the period band")
      assert_equal "Hellenistic", blank[:date_raw]
    end

    def test_metadata_dates_ebl_regnal_dates_band_to_the_kings_reign
      # The real regnal shape: Nabonidus, reign 555–539 (Neo-Babylonian).
      seed_metadata_doc("ebl", "urn:nabu:ebl:rg1",
                        { "period" => "Neo-Babylonian",
                          "date" => { "isSeleucidEra" => false,
                                      "king" => { "date" => "555–539", "name" => "Nabonidus",
                                                  "dynastyName" => "Neo-Babylonian Dynasty" },
                                      "year" => { "isBroken" => false, "isUncertain" => false,
                                                  "value" => "3" } } })
      build!

      row = timeline_for("urn:nabu:ebl:rg1")
      assert_equal(-555, row[:not_before], "the king's reign envelope, finer than the NB band")
      assert_equal(-539, row[:not_after])
      assert_equal "Nabonidus (555–539)", row[:date_raw]
    end

    # A refreshed fragment's king carries the order only ({"orderGlobal":
    # 162}, 791 fragments of the held batches): eBL's own king list
    # (config/ebl_kings.yml) names him — Nebuchadnezzar II, 604–562 — so the
    # reign band survives the refresh. An order the list does not date falls
    # through to the period band.
    def test_metadata_dates_ebl_kings_named_by_order_band_through_ebls_king_list
      seed_metadata_doc("ebl", "urn:nabu:ebl:og1",
                        { "period" => "Neo-Babylonian",
                          "date" => { "king" => { "orderGlobal" => 162, "isBroken" => false,
                                                  "isUncertain" => false } } })
      seed_metadata_doc("ebl", "urn:nabu:ebl:og2",
                        { "period" => "Neo-Babylonian", "date" => { "king" => { "orderGlobal" => 0 } } })
      build!

      row = timeline_for("urn:nabu:ebl:og1")
      assert_equal [-604, -562], [row[:not_before], row[:not_after]]
      assert_equal "Nebuchadnezzar II (604–562)", row[:date_raw]
      assert_equal "Neo-Babylonian", timeline_for("urn:nabu:ebl:og2")[:date_raw]
    end

    # The live API's Assyrian eponym date object (urn:nabu:ebl:1882,0522.533,
    # the real shape): the eponym year is a year of the list (648 BCE),
    # finer than the Neo-Assyrian band; a broken or uncertain eponym falls
    # through. The excavation site rides as the find-spot.
    def test_metadata_dates_ebl_eponym_years_and_the_find_site
      eponym = { "date" => "648", "name" => "Belšunu", "title" => "Belšunu", "phase" => "NA",
                 "isBroken" => false, "isUncertain" => false }
      seed_metadata_doc("ebl", "urn:nabu:ebl:ep1",
                        { "period" => "Neo-Assyrian", "findspot" => "Nineveh",
                          "date" => { "year" => { "value" => "1" }, "eponym" => eponym,
                                      "isAssyrianDate" => true, "isSeleucidEra" => false } })
      seed_metadata_doc("ebl", "urn:nabu:ebl:ep2",
                        { "period" => "Neo-Assyrian",
                          "date" => { "eponym" => eponym.merge("isUncertain" => true),
                                      "isAssyrianDate" => true, "isSeleucidEra" => false } })
      build!

      row = timeline_for("urn:nabu:ebl:ep1")
      assert_equal [-648, -648], [row[:not_before], row[:not_after]], "the eponym's year"
      assert_equal "eponym Belšunu (648)", row[:date_raw]
      assert_equal "Nineveh", row[:place_name]
      uncertain = timeline_for("urn:nabu:ebl:ep2")
      refute_equal(-648, uncertain[:not_before], "an uncertain eponym falls through to the period band")
    end

    def test_metadata_dates_place_only_document_gets_a_place_row
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:100001",
                        { "place" => { "ancient" => "Syene" } })
      build!
      row = timeline_for("urn:nabu:elephantine:100001")
      assert_equal "Syene", row[:place_name]
      assert_nil row[:not_before]
    end

    def test_metadata_dates_skip_undated_unplaced_and_translation_docs
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:100002",
                        { "inventory" => "Ostr. X" })
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:100067-en",
                        { "kind" => "translation",
                          "date" => { "not_before" => -223 } })
      summary = build!
      assert_equal 0, summary.metadata_dates.fetch("elephantine")
      assert_nil timeline_for("urn:nabu:elephantine:100067-en"),
                 "a translation sibling never mints its own timeline row"
    end

    # Owner-ruled 2026-11-03: a translation DOES row when it is the work's
    # only held document. The aio parser guarantees that condition at parse
    # time (the record's axis fields ride the Greek document when AIO edits
    # one, ELSE the translation — never both), so aio opts in; the default
    # exclusion above still governs every other source, and an aio
    # translation whose record's axis fields rode a Greek sibling simply
    # carries no date, so it rows nothing.
    def test_an_opted_in_sources_translation_rows_when_it_carries_the_axis_fields
      assert_includes Nabu::Store::TimelineBuilder::MetadataDates::TRANSLATION_ROWS, "aio"
      seed_metadata_doc("aio", "urn:nabu:aio:201-en",
                        { "kind" => "translation", "translation_of" => "urn:nabu:aio:201",
                          "date" => { "raw" => "352/1 BC", "not_before" => -352, "not_after" => -351 },
                          "place" => { "ancient" => "Athens: Akropolis", "pleiades" => "580074" } })
      seed_metadata_doc("aio", "urn:nabu:aio:202-en",
                        { "kind" => "translation", "translation_of" => "urn:nabu:aio:202" })
      summary = build!
      assert_equal 1, summary.metadata_dates.fetch("aio")
      row = timeline_for("urn:nabu:aio:201-en")
      refute_nil row, "the only held document of the inscription carries its date"
      assert_equal(-352, row[:not_before])
      assert_equal "Athens: Akropolis", row[:place_name]
      assert_nil timeline_for("urn:nabu:aio:202-en"),
                 "a translation whose axis fields rode the Greek sibling rows nothing"
    end

    # P59-0: the projection repairs reversed upstream bounds for the
    # order-defect sources (EDR's "later - earlier" ranges, BFM's swapped
    # ISO attrs) — values verbatim from the 2026-08-04 reversed-interval
    # audit. Elephantine is deliberately NOT repaired here: its defects
    # need BCE-default negation plus a nested-TEI fallback, which only the
    # parser can see — its repair lands at parse (and re-parse regenerates).
    def test_metadata_dates_order_normalize_reversed_edr_and_bfm_bounds
      seed_metadata_doc("edr", "urn:nabu:edr:aedr016567",
                        { "date" => { "not_before" => 71, "not_after" => 70,
                                      "raw" => "71 AD - 70 AD" } })
      seed_metadata_doc("edr", "urn:nabu:edr:aedr071646",
                        { "date" => { "not_before" => -200, "not_after" => -230,
                                      "raw" => "-200 BC - -230 BC" } })
      seed_metadata_doc("bfm", "urn:nabu:bfm:ChastCygH",
                        { "date" => "entre 1170 et 1267 et même après 1190 et av. 1204",
                          "date_not_before" => "1204-01-01",
                          "date_not_after" => "1197-12-31" })
      build!
      first = timeline_for("urn:nabu:edr:aedr016567")
      assert_equal [70, 71], [first[:not_before], first[:not_after]]
      second = timeline_for("urn:nabu:edr:aedr071646")
      assert_equal [-230, -200], [second[:not_before], second[:not_after]]
      bfm = timeline_for("urn:nabu:bfm:ChastCygH")
      assert_equal [1197, 1204], [bfm[:not_before], bfm[:not_after]]
      assert_equal "entre 1170 et 1267 et même après 1190 et av. 1204", bfm[:date_raw],
                   "the raw rides verbatim — repair moves seats, never digits"
    end

    def test_metadata_dates_leave_elephantine_repair_to_the_parser
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:311616",
                        { "date" => { "not_before" => 550, "not_after" => 399,
                                      "raw" => "scholarly deduction" },
                          "place" => { "ancient" => "Elephantine" } })
      summary = build!
      row = timeline_for("urn:nabu:elephantine:311616")
      assert_equal [nil, nil], [row[:not_before], row[:not_after]],
                   "a blind projection swap would mint 399-550 CE for a BCE corpus — " \
                   "the parser's negation ladder owns this repair, and the guard refuses what reaches the lane"
      assert_equal "Elephantine", row[:place_name], "the refused range leaves the place claim standing"
      assert_equal({ "elephantine" => 1 }, summary.metadata_reversed_refused)
    end

    # The reversed-bounds census of 2026-12-26 (26 documents, five lanes, three
    # more since): values verbatim from the live catalogue. The EpiDoc lanes
    # join the repair ladder — BCE negation when the display says BC, else the
    # order swap — and no reversed range reaches document_axes from any lane.
    def test_metadata_dates_repair_the_reversed_epidoc_and_papyrus_bounds
      seed_metadata_doc("ashli", "urn:nabu:ashli:an_1939_87",
                        { "date" => { "not_before" => 45, "not_after" => 14,
                                      "raw" => "45 BC (Degrassi in ILLRP, 1963) or 15/14 BC (Gonzalez 1989)." } })
      seed_metadata_doc("irt", "urn:nabu:irt:irt1349",
                        { "date" => { "not_before" => 200, "not_after" => 101, "raw" => "Second century CE" } })
      seed_metadata_doc("ircyr", "urn:nabu:ircyr:t.4",
                        { "date" => { "not_before" => 400, "not_after" => 301,
                                      "raw" => "Probably fourth century CE" } })
      seed_metadata_doc("papygreek", "urn:nabu:papygreek:cpr.18.1",
                        { "date" => { "not_before" => -206, "not_after" => -231, "raw" => "-206–-231" } })
      seed_metadata_doc("iospe", "urn:nabu:iospe:3.111",
                        { "date" => { "not_before" => -233, "not_after" => -268,
                                      "raw" => "late III - early II century B.C.Е." } })
      seed_metadata_doc("betamasaheft-manuscripts", "urn:nabu:betamasaheft-manuscripts:RNBefns14",
                        { "date" => { "not_before" => 1799, "not_after" => 1700,
                                      "raw" => "notBefore=1799 notAfter=1700" } })
      summary = build!
      expected = { "urn:nabu:ashli:an_1939_87" => [-45, -14], "urn:nabu:irt:irt1349" => [101, 200],
                   "urn:nabu:ircyr:t.4" => [301, 400], "urn:nabu:papygreek:cpr.18.1" => [-231, -206],
                   "urn:nabu:iospe:3.111" => [-268, -233],
                   "urn:nabu:betamasaheft-manuscripts:RNBefns14" => [1700, 1799] }
      expected.each do |urn, bounds|
        row = timeline_for(urn)
        assert_equal bounds, [row[:not_before], row[:not_after]], urn
      end
      assert_empty summary.metadata_reversed_refused
      assert_equal 0, @db[:document_axes].where { not_before > not_after }.count
    end

    # P47-r3 (the generalized audit): the three shape handlers, values
    # verbatim from the live catalog inspection.
    def test_metadata_dates_shapes_for_itant_bfm_and_croala
      seed_metadata_doc("itant", "urn:nabu:itant:oscan-9",
                        { "date" => { "not_before" => -425, "not_after" => -375, "cert" => "low",
                                      "raw" => "end of the 5th - beginning of the 4th century BC" },
                          "place" => { "ancient" => "Bovianum, Samnium", "pleiades" => "432725",
                                       "geonames" => "https://sws.geonames.org/3180985",
                                       "modern" => "Boiano (CB)" } })
      seed_metadata_doc("bfm", "urn:nabu:bfm:AlexisRaM",
                        { "date" => "ca. 1050", "date_not_before" => "1025-01-01",
                          "date_not_after" => "1075-01-01" })
      seed_metadata_doc("croala", "urn:nabu:croala:grauisius",
                        { "date" => "1565-1650" })
      seed_metadata_doc("croala", "urn:nabu:croala:fuzzy",
                        { "date" => "saec. XVI" })
      seed_metadata_doc("croala", "urn:nabu:croala:split-doc",
                        { "date" => "1490", "place" => "Split" })
      # P94: dta rides the same :year_range shape — the sourceDesc
      # print year is a clean "1784" string on every document, and the
      # de:early staging depends on these envelopes existing.
      seed_metadata_doc("dta", "urn:nabu:dta:kant_aufklaerung_1784",
                        { "date" => "1784", "author" => "Kant, Immanuel" })
      # P96 timeline hygiene: the two top-level-bounds Dutch corpora
      # (dark lanes until now) and corpus-corporum's reversed envelope.
      seed_metadata_doc("corpus-gysseling", "urn:nabu:corpus-gysseling:0001",
                        { "not_before" => 1210, "not_after" => 1240,
                          "date_raw" => "1210-1240", "place" => "Gent" })
      seed_metadata_doc("corpus-corporum", "urn:nabu:corpus-corporum:rev",
                        { "date" => { "not_before" => 430, "not_after" => 354,
                                      "raw" => "430-354" } })
      summary = build!
      itant = timeline_for("urn:nabu:itant:oscan-9")
      assert_equal([-425, -375], [itant[:not_before], itant[:not_after]])
      # P63-4: the metadata place hash's bare pleiades id lifts into a
      # NAMESPACED ref (Dp-b) — itant's 497 measured ids stop being
      # metadata-only; the ancient name still rides place_name.
      # P73-2: the modern-findspot ref (place["geonames"], a verbatim URL)
      # lifts through the ONE ref reader alongside it — space-separated
      # namespaced tokens, the multi-claim convention consumers already
      # split on.
      assert_equal "Bovianum, Samnium", itant[:place_name]
      assert_equal "pleiades:432725 geonames:3180985", itant[:place_ref]
      bfm = timeline_for("urn:nabu:bfm:AlexisRaM")
      assert_equal([1025, 1075, "ca. 1050"], [bfm[:not_before], bfm[:not_after], bfm[:date_raw]])
      croala = timeline_for("urn:nabu:croala:grauisius")
      assert_equal([1565, 1650], [croala[:not_before], croala[:not_after]])
      assert_nil timeline_for("urn:nabu:croala:fuzzy"),
                 "an unparseable prose dating is skipped honestly, never guessed"
      split = timeline_for("urn:nabu:croala:split-doc")
      assert_equal ["Split", 1490], [split[:place_name], split[:not_before]],
                   "croala's STRING place (the P44-i4 shape) IS the place name"
      assert_equal 2, summary.metadata_dates.fetch("croala")
      kant = timeline_for("urn:nabu:dta:kant_aufklaerung_1784")
      assert_equal([1784, 1784], [kant[:not_before], kant[:not_after]],
                   "dta's print year mints a one-year envelope (the date-band inference substrate)")
      gys = timeline_for("urn:nabu:corpus-gysseling:0001")
      assert_equal([1210, 1240, "Gent"], [gys[:not_before], gys[:not_after], gys[:place_name]],
                   "the top-level-bounds shape lights the dark Dutch lane, place riding like croala")
      rev = timeline_for("urn:nabu:corpus-corporum:rev")
      assert_equal([354, 430], [rev[:not_before], rev[:not_after]],
                   "corpus-corporum's reversed composition envelopes normalize (the health anomaly)")
      assert_equal "composition", rev[:date_class],
                   "every corpus-corporum lane dates the work or its author's life — the composition class"
    end

    # P73-2 (the itant TM lift): the geonames-labeled findspot lane
    # measured 2026-08-10 — 508 real GeoNames URLs, 1 mislabeled
    # Trismegistos URL, 13 doubled-URL strays. Everything the ONE ref
    # reader honestly parses mints namespaced; malformed remainders mint
    # nothing, never a guess.
    def test_metadata_dates_lift_the_geonames_lane_through_the_one_ref_reader
      seed_metadata_doc("itant", "urn:nabu:itant:mislabeled-tm",
                        { "date" => { "not_before" => -300, "not_after" => -200 },
                          "place" => { "ancient" => "Teate",
                                       "geonames" => "https://www.trismegistos.org/place/2711" } })
      seed_metadata_doc("itant", "urn:nabu:itant:doubled-url",
                        { "date" => { "not_before" => -300, "not_after" => -200 },
                          "place" => { "ancient" => "Larinum",
                                       "geonames" =>
                                         "https://sws.geonames.org/https://sws.geonames.org/6543607" } })
      seed_metadata_doc("itant", "urn:nabu:itant:unparseable-ref",
                        { "date" => { "not_before" => -300, "not_after" => -200 },
                          "place" => { "ancient" => "Nola", "geonames" => "not-a-url" } })
      build!
      assert_equal "tm:2711", timeline_for("urn:nabu:itant:mislabeled-tm")[:place_ref],
                   "a Trismegistos URL riding the geonames label mints in its TRUE namespace"
      assert_equal "geonames:6543607", timeline_for("urn:nabu:itant:doubled-url")[:place_ref],
                   "the doubled-URL stray recovers its one honest id"
      assert_nil timeline_for("urn:nabu:itant:unparseable-ref")[:place_ref],
                 "an unparseable ref mints nothing — the row keeps its date and name"
    end

    # P73-2: a ref IS placement — a doc carrying only a parseable place ref
    # (no date, no ancient name — 8 measured live) still rows, the HGV
    # place-only precedent extended to refs.
    def test_metadata_dates_keep_a_ref_only_row
      seed_metadata_doc("itant", "urn:nabu:itant:ref-only",
                        { "place" => { "geonames" => "https://sws.geonames.org/3172394" } })
      build!
      row = timeline_for("urn:nabu:itant:ref-only")
      assert_equal "geonames:3172394", row[:place_ref]
      assert_nil row[:not_before]
      assert_nil row[:place_name]
    end

    # P107-2: the iedc iso-prefix shape — date_iso "1183-10" -> the 1183
    # one-year envelope, the prose date_text verbatim as raw; an item
    # without the parenthetical ISO mints nothing.
    def test_metadata_dates_iedc_iso_prefix_key
      seed_metadata_doc("iedc", "urn:nabu:iedc:iedc0201",
                        { "date_iso" => "1183-10",
                          "date_text" => "The Gregorian calendar: October 1183 (1183-10)" })
      seed_metadata_doc("iedc", "urn:nabu:iedc:iedc0002",
                        { "date_text" => "The Gregorian calendar: Before c. 705" })
      build!
      row = timeline_for("urn:nabu:iedc:iedc0201")
      assert_equal [1183, 1183], [row[:not_before], row[:not_after]]
      assert_includes row[:date_raw], "October 1183"
      assert_nil timeline_for("urn:nabu:iedc:iedc0002"),
                 "prose-only dates mint nothing — declared, never guessed"
    end

    # P108-8 (the unmined-metadata dates/places slice) — four new shapes + the rsti
    # place lane, each against its live-censused metadata verbatim.

    def test_metadata_dates_syriac_when_key_with_per_doc_class
      seed_metadata_doc("syriac-corpus", "urn:nabu:syriac-corpus:c1",
                        { "orig_date" => { "text" => "337 CE", "type" => "composition",
                                           "when" => "0337" } })
      seed_metadata_doc("syriac-corpus", "urn:nabu:syriac-corpus:t1",
                        { "orig_date" => { "text" => "6th c. translation", "type" => "translation",
                                           "when" => "0550" } })
      build!
      comp = timeline_for("urn:nabu:syriac-corpus:c1")
      assert_equal [337, 337, "composition"], comp.values_at(:not_before, :not_after, :date_class)
      trans = timeline_for("urn:nabu:syriac-corpus:t1")
      assert_equal [550, 550, "artifact"], trans.values_at(:not_before, :not_after, :date_class),
                   "a translation-typed date is dated but NOT composition-classed"
    end

    # The live census (2026-09-29): only 24 of 632 syriac docs carry a
    # `when` attribute — 608 date in century PROSE. The shape falls back
    # to the century grammar, and the grammar knows halves: "Second
    # half of the fifth century" is 450-500, never the 2nd century.
    def test_metadata_dates_syriac_prose_fallback_and_half_grammar
      seed_metadata_doc("syriac-corpus", "urn:nabu:syriac-corpus:p1",
                        { "orig_date" => { "text" => "Second half of the fifth century CE",
                                           "type" => "composition" } })
      seed_metadata_doc("syriac-corpus", "urn:nabu:syriac-corpus:p2",
                        { "orig_date" => { "text" => "Late 5th/early 6th century CE",
                                           "type" => "composition" } })
      build!
      p1 = timeline_for("urn:nabu:syriac-corpus:p1")
      assert_equal [450, 500, "composition"], p1.values_at(:not_before, :not_after, :date_class)
      p2 = timeline_for("urn:nabu:syriac-corpus:p2")
      assert_equal [450, 550], [p2[:not_before], p2[:not_after]]
    end

    def test_metadata_dates_obi_ce_year_text
      seed_metadata_doc("obi-burmese", "urn:nabu:obi-burmese:v1",
                        { "date" => "CS 586(580) = CE 1224(1218) CS 580 = CE 1218; CS 586 = CE 1224" })
      build!
      row = timeline_for("urn:nabu:obi-burmese:v1")
      assert_equal [1218, 1224], [row[:not_before], row[:not_after]],
                   "every CE year in the string joins the envelope"
      assert_includes row[:date_raw], "CS 586"
    end

    def test_metadata_dates_obi_bounds_upstream_ce_arithmetic
      # Two live upstream defects (vol4 n°65, vol6 n°28): the corpus's own
      # "= CE" conversions are wrong. An implausible CE year (beyond the
      # corpus ceiling) never joins the envelope; when ALL CE years in a
      # string are implausible, the CS half converts here (CE = CS + 638).
      seed_metadata_doc("obi-burmese", "urn:nabu:obi-burmese:v2",
                        { "date" => "CS 1000+ approx. = CE 7380+ approx." })
      seed_metadata_doc("obi-burmese", "urn:nabu:obi-burmese:v3",
                        { "date" => "CS 2322-1140 = CE 2960-1778" })
      build!
      v2 = timeline_for("urn:nabu:obi-burmese:v2")
      assert_equal [1638, 1638], [v2[:not_before], v2[:not_after]],
                   "all-implausible CE falls back to CS + 638"
      v3 = timeline_for("urn:nabu:obi-burmese:v3")
      assert_equal [1778, 1778], [v3[:not_before], v3[:not_after]],
                   "the mislabeled BE-as-CS year and its CE product both drop"
    end

    def test_metadata_dates_century_prose_bands
      seed_metadata_doc("ogham", "urn:nabu:ogham:o1",
                        { "date" => { "text" => "Fifth century or possibly early sixth century" } })
      seed_metadata_doc("ogham", "urn:nabu:ogham:o2",
                        { "date" => { "text" => "Sixth to the eighth century" } })
      seed_metadata_doc("soas-tibetan", "urn:nabu:soas-tibetan:s1",
                        { "period" => "13th century, ecclesiastical history" })
      build!
      o1 = timeline_for("urn:nabu:ogham:o1")
      assert_equal [400, 550], [o1[:not_before], o1[:not_after]],
                   "fifth century through EARLY sixth (its first half)"
      o2 = timeline_for("urn:nabu:ogham:o2")
      assert_equal [500, 800], [o2[:not_before], o2[:not_after]]
      s1 = timeline_for("urn:nabu:soas-tibetan:s1")
      assert_equal [1200, 1300], [s1[:not_before], s1[:not_after]]
    end

    # Three ogham stones dated to year 0 on the live library: the century
    # grammar read the "First" of "First half, …" as the first century
    # (0–100). Upstream's own typed bounds (origDate notBefore/notAfter,
    # verbatim as the adapter keeps them; strings of the live I-COR-004)
    # win; an ordinal followed by "half" is no century; a bound of "0" is
    # no date (there is no year 0) and falls back to the prose.
    def test_metadata_dates_ogham_typed_bounds_and_half_phrases
      text = "First half, or the early second half, of the fifth century"
      seed_metadata_doc("ogham", "urn:nabu:ogham:t1",
                        { "date" => { "notBefore" => "0400", "notAfter" => "0470", "evidence" => "linguistic",
                                      "text" => text } })
      seed_metadata_doc("ogham", "urn:nabu:ogham:t2", { "date" => { "text" => text } })
      seed_metadata_doc("ogham", "urn:nabu:ogham:t3", { "date" => { "text" => "Second half or late fifth century" } })
      seed_metadata_doc("ogham", "urn:nabu:ogham:t4",
                        { "date" => { "notBefore" => "0", "notAfter" => "0", "text" => "Sixth century" } })
      build!
      assert_equal [400, 470], timeline_for("urn:nabu:ogham:t1").values_at(:not_before, :not_after)
      assert_equal [400, 500], timeline_for("urn:nabu:ogham:t2").values_at(:not_before, :not_after),
                   "the halves qualify the fifth century; no first or second century"
      assert_equal [450, 500], timeline_for("urn:nabu:ogham:t3").values_at(:not_before, :not_after)
      assert_equal [500, 600], timeline_for("urn:nabu:ogham:t4").values_at(:not_before, :not_after),
                   "a bound of 0 is no date: the prose dates the stone"
    end

    def test_metadata_dates_local_library_year_key
      seed_metadata_doc("local-library", "urn:nabu:local-library:b1", { "year" => 2023 })
      build!
      row = timeline_for("urn:nabu:local-library:b1")
      assert_equal [2023, 2023], [row[:not_before], row[:not_after]]
    end

    def test_metadata_places_rsti_findspot
      seed_metadata_doc("rsti", "urn:nabu:rsti:r1", { "findspot" => "Kamid el-Loz" })
      seed_metadata_doc("rsti", "urn:nabu:rsti:r2", { "findspot" => "Not listed in TEO" })
      build!
      row = timeline_for("urn:nabu:rsti:r1")
      assert_equal "Kamid el-Loz", row[:place_name]
      assert_nil timeline_for("urn:nabu:rsti:r2"),
                 "the source's own not-listed sentinel is noise, never a place name"
    end

    # P114-1a: the TITUS Tocharian A find-signature site siglum, mined
    # into "findspot" at parse — a place-only lane (the pages carry no
    # dating); a page whose siglum is uncensused carries no key at all.
    def test_metadata_places_titus_tocharian_a_findspot
      seed_metadata_doc("titus-tocharian-a", "urn:nabu:titus-tocharian-a:tocha001",
                        { "signature" => "T_III_Š_72.1", "findspot" => "Šorčuq" })
      seed_metadata_doc("titus-tocharian-a", "urn:nabu:titus-tocharian-a:tocha009",
                        { "signature" => "T_II_X_5" })
      build!
      row = timeline_for("urn:nabu:titus-tocharian-a:tocha001")
      assert_equal "Šorčuq", row[:place_name]
      assert_nil row[:not_before], "place-only: no date is ever minted"
      assert_nil timeline_for("urn:nabu:titus-tocharian-a:tocha009"),
                 "an uncensused siglum mints no place"
    end

    # neopunic-jongeling: the pages date no text; every record is written
    # in the Neo-Punic script, whose ruled tradition span is an attributed
    # era claim, and the site heading still places it.
    def test_metadata_dates_neopunic_inscriptions_band_by_their_script_tradition
      seed_metadata_doc("neopunic-jongeling", "urn:nabu:neopunic-jongeling:libya:Lepcis-N1",
                        { "script" => "Neo-Punic", "site" => "Lepcis Magna",
                          "place" => { "ancient" => "Lepcis Magna", "country" => "Libya" } })
      summary = build!
      assert_equal 1, summary.metadata_dates.fetch("neopunic-jongeling")
      row = timeline_for("urn:nabu:neopunic-jongeling:libya:Lepcis-N1")
      assert_equal [-200, 300], [row[:not_before], row[:not_after]]
      assert_equal "era", row[:precision], "a script-tradition span is an era claim"
      assert_equal "Neo-Punic script tradition", row[:date_raw]
      assert_equal "Lepcis Magna", row[:place_name], "the place lane still rides"
    end

    # ociana: the place hash (site + region/country + the WGS84 pair) is a
    # place-only lane — findDate is the DISCOVERY date and never dates.
    def test_metadata_places_ociana_site_and_coordinates
      seed_metadata_doc("ociana", "urn:nabu:ociana:OCIANA_0002826",
                        { "find_date" => "1959",
                          "place" => { "ancient" => "Negev V 9591-2", "geo" => "30.712172, 34.874716" } })
      seed_metadata_doc("ociana", "urn:nabu:ociana:OCIANA_0003194",
                        { "place" => { "country" => "Syria", "coordinates_raw" => "33° 04', 36° 58'" } })
      build!
      row = timeline_for("urn:nabu:ociana:OCIANA_0002826")
      assert_equal "Negev V 9591-2", row[:place_name]
      assert_equal [30.712172, 34.874716], [row[:place_lat], row[:place_lon]]
      assert_nil row[:not_before], "place-only: the find date is never a dating claim"
      raw = timeline_for("urn:nabu:ociana:OCIANA_0003194")
      assert_equal "Syria", raw[:place_name], "the country ladder names a site-less record"
      assert_nil raw[:place_lat], "raw degree-minute strings never mint a point"
    end

    # ociana: the held script tradition bands through the ruled ANA rows of
    # config/period_bands.yml — an attributed TRADITION span (precision
    # "era"), never a per-inscription date; the find date still never
    # dates, and a script without a ruled row mints no date.
    def test_metadata_dates_ociana_script_traditions_band_as_era_claims
      seed_metadata_doc("ociana", "urn:nabu:ociana:OCIANA_0002825",
                        { "script" => "Safaitic", "find_date" => "1989",
                          "place" => { "ancient" => "Km 612 32 km W. of Badana" } })
      seed_metadata_doc("ociana", "urn:nabu:ociana:OCIANA_0035040",
                        { "script" => "Taymanitic" })
      seed_metadata_doc("ociana", "urn:nabu:ociana:OCIANA_0099999",
                        { "script" => "Thamudic B" })
      summary = build!
      assert_equal 2, summary.metadata_dates.fetch("ociana")

      row = timeline_for("urn:nabu:ociana:OCIANA_0002825")
      assert_equal [-100, 400], [row[:not_before], row[:not_after]]
      assert_equal "era", row[:precision], "a script-tradition span is an era claim"
      assert_equal "Safaitic script tradition", row[:date_raw]
      assert_equal "Km 612 32 km W. of Badana", row[:place_name], "the place lane still rides"
      assert_equal "artifact", row[:date_class],
                   "the inscription's own (artifact) dating class, attributed by tradition"
      assert_equal(-800, timeline_for("urn:nabu:ociana:OCIANA_0035040")[:not_before])
      assert_nil timeline_for("urn:nabu:ociana:OCIANA_0099999"),
                 "the Thamudic pending file has no ruled span and no place — no row"
    end

    # dcs: the chapter's composition time slot bands through the ruled DCS
    # slot rows — attributed composition-era dating (class composition,
    # precision era); upstream's None slot mints nothing.
    def test_metadata_dates_dcs_time_slots_band_as_composition_eras
      seed_metadata_doc("dcs", "urn:nabu:dcs:109:582", { "dcs_time_slot" => "2", "text" => "Śira'upaniṣad" })
      seed_metadata_doc("dcs", "urn:nabu:dcs:1:270", { "dcs_time_slot" => "5", "text" => "Gheraṇḍasaṃhitā" })
      seed_metadata_doc("dcs", "urn:nabu:dcs:9:9", { "dcs_time_slot" => "None" })
      summary = build!
      assert_equal 2, summary.metadata_dates.fetch("dcs")

      row = timeline_for("urn:nabu:dcs:109:582")
      assert_equal [-500, 400], [row[:not_before], row[:not_after]]
      assert_equal "composition", row[:date_class]
      assert_equal "era", row[:precision]
      assert_equal "DCS time slot 2", row[:date_raw]
      assert_equal 1900, timeline_for("urn:nabu:dcs:1:270")[:not_after]
      assert_nil timeline_for("urn:nabu:dcs:9:9"), "the None slot stays honestly undated"
    end

    # classical-modern: the work's attributed composition era from the
    # ruled config/work_eras.yml table, keyed on metadata "book" — a
    # dynasty row of period_bands or an explicit envelope; contested
    # works declared out mint nothing; translation siblings never row.
    def test_metadata_dates_classical_modern_works_band_by_the_ruled_table
      seed_metadata_doc("classical-modern", "urn:nabu:classical-modern:史记:本纪:项羽本纪",
                        { "book" => "史记", "chapter" => "项羽本纪" })
      seed_metadata_doc("classical-modern", "urn:nabu:classical-modern:史记:本纪:项羽本纪-cmn",
                        { "book" => "史记", "chapter" => "项羽本纪", "kind" => "translation" })
      seed_metadata_doc("classical-modern", "urn:nabu:classical-modern:战国策:秦策:苏秦",
                        { "book" => "战国策", "chapter" => "苏秦" })
      seed_metadata_doc("classical-modern", "urn:nabu:classical-modern:文昌孝经:育子",
                        { "book" => "文昌孝经", "chapter" => "育子" })
      summary = build!
      assert_equal 2, summary.metadata_dates.fetch("classical-modern")

      row = timeline_for("urn:nabu:classical-modern:史记:本纪:项羽本纪")
      assert_equal [-206, 8], [row[:not_before], row[:not_after]], "Western Han, the sinological row"
      assert_equal "composition", row[:date_class]
      assert_equal "era", row[:precision]
      assert_match(/史记/, row[:date_raw])
      assert_nil timeline_for("urn:nabu:classical-modern:史记:本纪:项羽本纪-cmn"),
                 "the modern translation sibling is axis-exempt"
      assert_equal [-475, 8], timeline_for("urn:nabu:classical-modern:战国策:秦策:苏秦")
        .values_at(:not_before, :not_after), "material Warring States, compiled Western Han — the envelope"
      assert_nil timeline_for("urn:nabu:classical-modern:文昌孝经:育子"),
                 "a contested attribution declared out mints no era"
    end

    # extrabiblical: each ETCBC book's attributed era from the ruled
    # config/work_eras.yml table (keyed on metadata "book"), and the
    # find-site place hash the adapter's table carries — Pleiades id
    # lifted into place_ref; a rabbinic work dates but never places.
    def test_metadata_dates_extrabiblical_books_band_and_place_by_find_site
      seed_metadata_doc("extrabiblical", "urn:nabu:extrabiblical:lachish",
                        { "book" => "Lachish", "place" => { "ancient" => "Lachish", "pleiades" => "687951" } })
      seed_metadata_doc("extrabiblical", "urn:nabu:extrabiblical:pirqe", { "book" => "Pirqe" })
      summary = build!
      assert_equal 2, summary.metadata_dates.fetch("extrabiblical")

      row = timeline_for("urn:nabu:extrabiblical:lachish")
      assert_equal [-590, -586], [row[:not_before], row[:not_after]], "sealed by the 588/586 destruction"
      assert_equal "composition", row[:date_class]
      assert_equal "era", row[:precision]
      assert_equal "Lachish", row[:place_name]
      assert_equal "pleiades:687951", row[:place_ref]
      pirqe = timeline_for("urn:nabu:extrabiblical:pirqe")
      assert_equal [200, 300], [pirqe[:not_before], pirqe[:not_after]]
      assert_nil pirqe[:place_name], "a composition, not a find — no place claim"
    end

    # achemenet: the archive table (config/archive_axes.yml) — Strassmaier's
    # reign volumes band through the HELD regnal table (whole-reign span),
    # a volume stating its own span bands to it, the rest take the corpus
    # band (period_bands' Achaemenid row); archive findspots place at
    # archive grain with the held gazetteer refs; Strassmaier's mixed
    # collection volumes stay unplaced.
    def test_metadata_dates_achemenet_archives_reigns_and_findspots
      seed_metadata_doc("achemenet", "urn:nabu:achemenet:p100001",
                        { "archive" => "Strassmaier", "designation" => "Strassmaier, Cambyse 12" })
      seed_metadata_doc("achemenet", "urn:nabu:achemenet:p100002",
                        { "archive" => "Strassmaier", "designation" => "Strassmaier, Darius 300" })
      seed_metadata_doc("achemenet", "urn:nabu:achemenet:p261571",
                        { "archive" => "Murashu", "designation" => "Murašu BE 9, 2", "cdli_p" => "P261571" })
      seed_metadata_doc("achemenet", "urn:nabu:achemenet:p307862",
                        { "archive" => "YOS7", "designation" => "YOS 7 1" })
      summary = build!
      assert_equal 4, summary.metadata_dates.fetch("achemenet")

      cambyses = timeline_for("urn:nabu:achemenet:p100001")
      assert_equal [-529, -522], [cambyses[:not_before], cambyses[:not_after]]
      assert_equal "regnal-reign", cambyses[:precision]
      assert_match(/Cambyse/, cambyses[:date_raw])
      assert_nil cambyses[:place_name], "Strassmaier's reign volumes gather many findspots — unplaced"
      assert_equal [-521, -486], timeline_for("urn:nabu:achemenet:p100002").values_at(:not_before, :not_after)

      murashu = timeline_for("urn:nabu:achemenet:p261571")
      assert_equal [-547, -331], [murashu[:not_before], murashu[:not_after]], "the corpus band"
      assert_equal "period", murashu[:precision]
      assert_equal "Nippur", murashu[:place_name]
      assert_equal "cigs:NIP pleiades:912910", murashu[:place_ref]

      yos = timeline_for("urn:nabu:achemenet:p307862")
      assert_equal [-538, -521], [yos[:not_before], yos[:not_after]], "the volume's own stated span"
      assert_equal "Uruk", yos[:place_name]
    end

    # titus-manichaica: the Reader's Berlin Turfan find signatures mine
    # "findspot" at parse through the titus-tocharian-a site sigla — the
    # same place-only lane (the pages carry no dating).
    def test_metadata_places_titus_manichaica_findspot
      seed_metadata_doc("titus-manichaica", "urn:nabu:titus-manichaica:manreadc.manre001",
                        { "find_signatures" => ["T_II_D_126_I"], "findspot" => "Qočo" })
      seed_metadata_doc("titus-manichaica", "urn:nabu:titus-manichaica:manreadc.manre090", {})
      build!
      row = timeline_for("urn:nabu:titus-manichaica:manreadc.manre001")
      assert_equal "Qočo", row[:place_name]
      assert_nil row[:not_before], "place-only: no date is ever minted"
      assert_nil timeline_for("urn:nabu:titus-manichaica:manreadc.manre090")
    end

    # titus-sogdian: a page whose every line resolves to one findspot
    # carries it as metadata "findspot" — the titus family's place-only
    # lane, verbatim (the pages carry no dating).
    def test_metadata_places_titus_sogdian_findspot
      seed_metadata_doc("titus-sogdian", "urn:nabu:titus-sogdian:sogdnswc.sogdn385",
                        { "text" => "Upp.Ind.", "findspot" => "Bugut" })
      seed_metadata_doc("titus-sogdian", "urn:nabu:titus-sogdian:sogdmor.sogdm001", { "text" => "Stellung-Jesu" })
      summary = build!
      row = timeline_for("urn:nabu:titus-sogdian:sogdnswc.sogdn385")
      assert_equal "Bugut", row[:place_name]
      assert_nil row[:not_before], "place-only: no date is ever minted"
      assert_nil timeline_for("urn:nabu:titus-sogdian:sogdmor.sogdm001")
      assert_equal 1, summary.metadata_dates.fetch("titus-sogdian")
    end

    # P109-4 (the unmined-metadata drain): edition print years project with the
    # honestly-labeled "edition" date class — never composition, never
    # a bare typed date.
    def test_metadata_dates_edition_year_class
      seed_metadata_doc("cme", "urn:nabu:cme:c1", { "source_date" => "1904, 1905" })
      seed_metadata_doc("cme", "urn:nabu:cme:c2", { "source_date" => "c.1976" })
      seed_metadata_doc("cme", "urn:nabu:cme:c3", { "source_date" => "n.d." })
      seed_metadata_doc("openmgh", "urn:nabu:openmgh:m1", { "printed_date" => "2001" })
      build!
      c1 = timeline_for("urn:nabu:cme:c1")
      assert_equal [1904, 1905, "edition"], c1.values_at(:not_before, :not_after, :date_class)
      c2 = timeline_for("urn:nabu:cme:c2")
      assert_equal [1976, 1976, "edition"], c2.values_at(:not_before, :not_after, :date_class)
      assert_nil timeline_for("urn:nabu:cme:c3"), "a yearless edition string mints nothing"
      m1 = timeline_for("urn:nabu:openmgh:m1")
      assert_equal [2001, 2001, "edition"], m1.values_at(:not_before, :not_after, :date_class)
    end

    # The mining-law sweep, dates half: OTDO's free-prose Date field (every
    # distinct live value censused 2026-11-04) reads into an envelope —
    # years, ranges, decades, ordinal centuries, post/ante as one open
    # bound; hedges ("?", "ca.") ride the raw; prose with no year mints
    # nothing.
    def test_metadata_dates_otdo_date_text_prose
      values = {
        "a" => "ca. 797, end of the reign of Khri srong lde brtsan",
        "b" => "780-800?",
        "c" => "reign of Khri lde srong brtsan (799 ?-815)",
        "d" => "820s-830s",
        "e" => "late 9th-10th century.",
        "f" => "post 763",
        "g" => "ante 757",
        "h" => "composed 821-822, erected 823",
        "i" => "at or near the founding of Bsam yas (suggested dates are 779 or 791)",
        "j" => "undatable",
        "k" => "?"
      }
      values.each { |id, text| seed_metadata_doc("otdo", "urn:nabu:otdo:#{id}", { "date_text" => text }) }
      build!
      expected = { "a" => [797, 797], "b" => [780, 800], "c" => [799, 815], "d" => [820, 839],
                   "e" => [850, 1000], "f" => [763, nil], "g" => [nil, 757], "h" => [821, 823],
                   "i" => [779, 791] }
      expected.each do |id, bounds|
        row = timeline_for("urn:nabu:otdo:#{id}")
        assert_equal bounds, [row[:not_before], row[:not_after]], values[id]
        assert_equal values[id], row[:date_raw], "the prose rides verbatim"
        assert_equal "artifact", row[:date_class], "the manuscript/inscription's own dating — artifact class"
      end
      assert_nil timeline_for("urn:nabu:otdo:j"), "undatable mints nothing"
      assert_nil timeline_for("urn:nabu:otdo:k"), "a bare query mark mints nothing"
    end

    # prakrit-texts: the printed edition each TEI follows (the header's
    # sourceDesc → metadata source_edition.date: Pischel 1880, Jacobi 1962)
    # projects as an edition-class date; no edition, no row.
    def test_metadata_dates_prakrit_source_edition_year
      seed_metadata_doc("prakrit-texts", "urn:nabu:prakrit-texts:p1",
                        { "source_edition" => { "date" => "1880", "pub_place" => "Bombay" } })
      seed_metadata_doc("prakrit-texts", "urn:nabu:prakrit-texts:p2", { "title" => "no edition" })
      build!
      p1 = timeline_for("urn:nabu:prakrit-texts:p1")
      assert_equal [1880, 1880, "edition"], p1.values_at(:not_before, :not_after, :date_class)
      assert_nil p1[:place_name], "the imprint city is edition lineage, never a place claim"
      assert_nil timeline_for("urn:nabu:prakrit-texts:p2")
    end

    # pta: the work's composition span answers first; a work without one
    # (upstream's unfilled 0030–0800 default, a bare dash) falls back to
    # the edition it follows — edition_year (dct:dateCopyrighted), else
    # the TEI sourceDesc source_date — as an edition-class row.
    def test_metadata_dates_pta_edition_fallback
      seed_metadata_doc("pta", "urn:nabu:pta:w1",
                        { "date" => { "not_before" => 401, "not_after" => 404, "raw" => "0401–0404",
                                      "class" => "composition" },
                          "edition_year" => "1862", "source_date" => "1862" })
      seed_metadata_doc("pta", "urn:nabu:pta:w2", { "created_raw" => "0030–0800", "edition_year" => "1934–1935" })
      seed_metadata_doc("pta", "urn:nabu:pta:w3", { "source_date" => "1842" })
      build!
      w1 = timeline_for("urn:nabu:pta:w1")
      assert_equal [401, 404, "composition"], w1.values_at(:not_before, :not_after, :date_class),
                   "the composition span outranks the edition"
      w2 = timeline_for("urn:nabu:pta:w2")
      assert_equal [1934, 1935, "edition", "1934–1935"], w2.values_at(:not_before, :not_after, :date_class, :date_raw)
      w3 = timeline_for("urn:nabu:pta:w3")
      assert_equal [1842, 1842, "edition"], w3.values_at(:not_before, :not_after, :date_class)
    end

    # An author's life is its own class: a structured date the adapter
    # classes "lifetime" stays lifetime even in a composition source, while
    # the work's own year beside it keeps the composition class.
    def test_metadata_dates_a_structured_lifetime_keeps_its_class
      seed_metadata_doc("corpus-corporum", "urn:nabu:corpus-corporum:life",
                        { "date" => { "not_before" => 354, "not_after" => 430, "raw" => "author 354–430",
                                      "class" => "lifetime" } })
      seed_metadata_doc("corpus-corporum", "urn:nabu:corpus-corporum:work",
                        { "date" => { "not_before" => 397, "not_after" => 400, "raw" => "work composition 397–400" } })
      build!
      assert_equal [354, 430, "lifetime"],
                   timeline_for("urn:nabu:corpus-corporum:life").values_at(:not_before, :not_after, :date_class)
      assert_equal "composition", timeline_for("urn:nabu:corpus-corporum:work")[:date_class]
    end

    # A structured date its adapter flags "circa" (a page's "Around 1362",
    # Makhzan's "c. 1500", DIO's "um …") keeps its year and wears the
    # circa precision, so the card says the year is approximate; an
    # unflagged year stays unmarked.
    def test_metadata_dates_a_structured_circa_wears_the_circa_precision
      seed_metadata_doc("middle-turkic", "urn:nabu:middle-turkic:K1057",
                        { "date" => { "not_before" => 1362, "not_after" => 1362, "raw" => "Around 1362",
                                      "circa" => true } })
      seed_metadata_doc("middle-turkic", "urn:nabu:middle-turkic:JSul.I.04",
                        { "date" => { "not_before" => 1814, "not_after" => 1814, "raw" => "1814" } })
      build!
      assert_equal [1362, 1362, "circa"],
                   timeline_for("urn:nabu:middle-turkic:K1057").values_at(:not_before, :not_after, :precision)
      assert_nil timeline_for("urn:nabu:middle-turkic:JSul.I.04")[:precision]
    end

    # P109-4: the eebo imprint place — the document IS the early-modern
    # print, so its imprint place is a real place claim, cleaned of the
    # ESTC transcription furniture; sine-loco marks mint nothing.
    def test_metadata_places_eebo_imprint_cleaning
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:a1",
                        { "date" => { "not_before" => 1593, "raw" => "1593" },
                          "source_pub_place" => "[Imprynted at London :" })
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:a2", { "source_pub_place" => "London]" })
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:a3", { "source_pub_place" => "[S.l. :" })
      build!
      assert_equal "Imprynted at London", timeline_for("urn:nabu:eebo-tcp:a1")[:place_name],
                   "furniture stripped, the imprint statement verbatim"
      assert_equal "London", timeline_for("urn:nabu:eebo-tcp:a2")[:place_name],
                   "a place-only doc still rows (the HGV precedent)"
      assert_nil timeline_for("urn:nabu:eebo-tcp:a3"),
                 "sine loco is the imprint world's unknown — never a place name"
    end

    # The parse-time bare town (imprint_place) outranks the verbatim
    # imprint; a doc whose reading is a conjecture carries no
    # imprint_place and answers with its hedged conjecture town —
    # uncertainty never reads as a claim, and no doc loses its place.
    def test_metadata_places_eebo_imprint_place_outranks_the_verbatim
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:b1",
                        { "imprint_place" => "London",
                          "source_pub_place" => "Imprinted at London :" })
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:b2",
                        { "imprint_place_conjecture" => "London",
                          "source_pub_place" => "[London? :" })
      build!
      assert_equal "London", timeline_for("urn:nabu:eebo-tcp:b1")[:place_name],
                   "the bare town is the registry-shaped key"
      assert_equal "London?", timeline_for("urn:nabu:eebo-tcp:b2")[:place_name],
                   "a conjecture doc mints its town with the cataloguer's ?"
    end

    # A bracketed conjecture imprint must never reach the name lane as raw
    # prose: the parse-time conjecture town mints as the house's declared-
    # uncertain place claim — the bare town with the cataloguer's trailing
    # "?" (the cataloguer_query certainty carrier). Real PUBPLACE bytes
    # (canonical/eebo-tcp, A20358 and A00721) run through the adapter's
    # own reading, then the builder.
    def test_metadata_places_eebo_conjecture_mints_the_hedged_town_never_the_raw
      { "c1" => "[London?] printed :",
        "c2" => "Imprinted we know where, and whan, judge you the place and you can [i.e. Hemel Hempstead?] :",
        "c3" => "[Imprinted at Nornburg [i.e. Antwerp? or London?] :" }.each do |id, raw|
        meta = { "source_pub_place" => raw }.merge(Nabu::Adapters::EeboImprintPlace.call(raw))
        refute meta.key?("imprint_place"), "#{raw} is a conjecture reading"
        seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:#{id}", meta)
      end
      build!
      assert_equal "London?", timeline_for("urn:nabu:eebo-tcp:c1")[:place_name],
                   "never \"London?] printed\""
      assert_equal "Hemel Hempstead?", timeline_for("urn:nabu:eebo-tcp:c2")[:place_name],
                   "the cataloguer's [i.e. X?] correction, hedged — never the imprint's prose"
      assert_equal "Antwerp or London?", timeline_for("urn:nabu:eebo-tcp:c3")[:place_name]
    end

    # The raw-imprint fallback screens the early-print no-place
    # conventions: every value below is a real PUBPLACE (canonical/eebo-tcp,
    # record ids beside each) that the reading leaves unplaced and that
    # used to mint as a place name. Sine loco / sine nomine / no place in
    # their catalogue spellings (incl. the OCR'd "S.1."), "printed abroad"
    # (bracketed whole or in part), a printer-only imprint naming no town,
    # and a collation statement catalogued into PUBPLACE.
    def test_metadata_places_eebo_fallback_screens_no_place_conventions
      { "A81324" => "[S.n. :", "A52221" => "[N.p. :", "A58439" => "[n.p. :",
        "A61383" => "[N.p.] :", "A60018" => "[n.p.] :", "A65432" => "[S.1. :",
        "A31165" => "[S. l. :", "A04810" => "[Printed abroad :",
        "A08779" => "Printed [abroad :", "A08783" => "Printed [abroad] :",
        "B12432" => "Printed by Iohn Legat :", "A89106" => "[2], 6 p.," }.each do |id, raw|
        meta = { "date" => { "not_before" => 1600, "raw" => "1600" }, "source_pub_place" => raw }
        seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:#{id}", meta.merge(Nabu::Adapters::EeboImprintPlace.call(raw)))
      end
      build!
      %w[A81324 A52221 A58439 A61383 A60018 A65432 A31165 A04810 A08779 A08783 B12432 A89106].each do |id|
        row = timeline_for("urn:nabu:eebo-tcp:#{id}")
        refute_nil row, "#{id} still rows on its date"
        assert_nil row[:place_name], "#{id} names no place"
      end
    end

    # The DTA transcription template's unfilled imprint slot — the real
    # docImprint pubPlace of three held texts (canonical/dta,
    # humboldt_gesetze_1816 "[Erscheinungsort]", humboldt_neumann_1830 and
    # humboldt_observations_1791 in long-s "[Erſcheinungſort]") — is a
    # placeholder naming no place, in either spelling.
    def test_metadata_places_screen_the_dta_template_placeholder
      { "humboldt_gesetze_1816" => "[Erscheinungsort]", "humboldt_neumann_1830" => "[Erſcheinungſort]",
        "humboldt_observations_1791" => "[Erſcheinungſort]" }.each do |id, raw|
        seed_metadata_doc("dta", "urn:nabu:dta:#{id}", { "date" => "1816", "place" => raw })
      end
      build!
      %w[humboldt_gesetze_1816 humboldt_neumann_1830 humboldt_observations_1791].each do |id|
        row = timeline_for("urn:nabu:dta:#{id}")
        refute_nil row, "#{id} still rows on its date"
        assert_nil row[:place_name], "#{id}: the template placeholder names no place"
      end
      assert Nabu::Store::TimelineBuilder::MetadataDates.no_place?("Erscheinungsort"), "bare, unbracketed too"
      refute Nabu::Store::TimelineBuilder::MetadataDates.no_place?("Erscheinungsorte bei Berlin")
    end

    # A05548's two-town conjecture mints its hedged pair, not the raw.
    def test_metadata_places_eebo_two_town_conjecture_mints_hedged
      raw = "[Edinburgh? or St. Andrews?] :"
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:A05548",
                        { "source_pub_place" => raw }.merge(Nabu::Adapters::EeboImprintPlace.call(raw)))
      build!
      assert_equal "Edinburgh or St. Andrews?", timeline_for("urn:nabu:eebo-tcp:A05548")[:place_name]
    end

    # P118-R4 S3: ~10.3k eebo docs whose header imprint date the parser
    # could not bound ("1700?]", "[between 1670-1696]") — the TCP's own
    # per-id date lists (the fetched sidecars, real trimmed copies under
    # test/fixtures/eebo-tcp/fetch/) date them by a builder-side JOIN.
    def eebo_canonical
      dir = Dir.mktmpdir
      FileUtils.mkdir_p(File.join(dir, "eebo-tcp"))
      fixture = File.expand_path("../fixtures/eebo-tcp/fetch", __dir__)
      %w[eebo_phase1_IDs_and_dates.txt EEBO_Phase2_IDs_and_dates.txt].each do |name|
        FileUtils.cp(File.join(fixture, name), File.join(dir, "eebo-tcp", name))
      end
      dir
    end

    def test_eebo_sidecar_dates_fill_undated_documents_only
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:A57617",
                        { "idno" => "A57617", "date" => { "raw" => "1644?]" },
                          "source_pub_place" => "London" })
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:A90004",
                        { "idno" => "A90004", "date" => { "not_before" => 1640, "not_after" => 1641,
                                                          "raw" => "1640-41" } })
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:A00002", { "idno" => "A00002" })
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:A99999", { "idno" => "A99999" })
      # The live catalog's metadata for the one descending list range.
      seed_metadata_doc("eebo-tcp", "urn:nabu:eebo-tcp:A87970",
                        { "idno" => "A87970", "date" => { "raw" => "1689?]" },
                          "source_pub_place" => "[Edinburgh?,", "imprint_place_conjecture" => "Edinburgh" })
      canonical = eebo_canonical
      Nabu::Store::TimelineBuilder.rebuild!(catalog: @db, canonical_dir: canonical)

      assert_equal [1689, 1704, "1704-1689"],
                   timeline_for("urn:nabu:eebo-tcp:A87970").values_at(:not_before, :not_after, :date_raw),
                   "the list's descending range lands ordered; the raw keeps upstream's spelling"

      row = timeline_for("urn:nabu:eebo-tcp:A57617")
      assert_equal [1644, 1644, "1644", "London"], row.values_at(:not_before, :not_after, :date_raw, :place_name),
                   "the TCP list dates the place-only row; date_raw names the claim used"
      assert_equal [1640, 1641], timeline_for("urn:nabu:eebo-tcp:A90004").values_at(:not_before, :not_after),
                   "a header-dated doc keeps its own bounds — the list is a fallback"
      assert_equal [1625, 1625], timeline_for("urn:nabu:eebo-tcp:A00002").values_at(:not_before, :not_after),
                   "an otherwise row-less doc gains a dated row"
      assert_nil timeline_for("urn:nabu:eebo-tcp:A99999"), "absent from the lists — nothing invented"

      @db[:document_axes].delete
      rows = Nabu::Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: "eebo-tcp",
                                                                         canonical_dir: canonical)
      assert_equal 4, rows, "the per-source seam joins the lists too"
    ensure
      FileUtils.rm_rf(canonical) if canonical
    end

    # P118-R4 S5: iedc's toponym lists (names + optional WGS84 strings,
    # real values from the live catalog) were held but placed nothing —
    # the tripwire's "toponyms" blind spot.
    def test_iedc_toponyms_place_documents
      seed_metadata_doc("iedc", "urn:nabu:iedc:a",
                        { "date_iso" => "1183-10", "date_text" => "(1183-10)",
                          "toponyms" => [{ "latitude" => "34.82156", "longitude" => "67.82734",
                                           "name" => "Bāmiyān" }, { "name" => "Shūya Wak" }] })
      seed_metadata_doc("iedc", "urn:nabu:iedc:b",
                        { "toponyms" => [{ "alternativeReadings" => "Ribāṭ Shār", "name" => "Rubāṭiyān" }] })
      seed_metadata_doc("iedc", "urn:nabu:iedc:c",
                        { "toponyms" => [{ "latitude" => "34.8", "longitude" => "67.8", "name" => "A" },
                                         { "latitude" => "38.39", "longitude" => "77.22", "name" => "B" }] })
      build!

      a = timeline_for("urn:nabu:iedc:a")
      assert_equal [1183, "Bāmiyān; Shūya Wak", 34.82156, 67.82734],
                   a.values_at(:not_before, :place_name, :place_lat, :place_lon),
                   "every toponym names the claim; the one coordinated toponym places it"
      assert_equal "Rubāṭiyān", timeline_for("urn:nabu:iedc:b")[:place_name], "a place-only row (HGV precedent)"
      c = timeline_for("urn:nabu:iedc:c")
      assert_equal ["A; B", nil, nil], c.values_at(:place_name, :place_lat, :place_lon),
                   "two coordinated toponyms: which one is THE point is never guessed"
    end

    def test_eebo_sidecar_date_grammar
      parse = ->(raw) { Nabu::Store::TimelineBuilder::MetadataDates.tcp_list_years(raw) }
      assert_equal [1625, 1625], parse.call("1625")
      assert_equal [1670, 1696], parse.call("1670-1696?")
      assert_equal [1697, 1712], parse.call("1697?-1712?")
      assert_equal [1680, 1680], parse.call("1680?")
      assert_equal [1600, 1699], parse.call("16uu"), "unknown digits widen to the envelope"
      assert_equal [1690, 1699], parse.call("169u")
      assert_equal [1690, 1999], parse.call("1690-1uuu?")
      assert_equal [1688, nil], parse.call("1688-9999?"), "9999 is the open-ended sentinel"
      assert_equal [1660, nil], parse.call("1660-uuuu?")
      assert_equal [1689, 1704], parse.call("1704-1689"),
                   "a descending list range (A87970's) order-normalizes — never a reversed interval"
      assert_nil parse.call("n.d.")
      assert_nil parse.call("")
    end

    def test_metadata_dates_ja_wikisource_era_band
      seed_metadata_doc("ja-wikisource", "urn:nabu:ja-wikisource:7285",
                        { "era_band" => { "not_before" => 1185, "not_after" => 1392,
                                          "raw" => "鎌倉時代・南北朝時代" } })
      build!
      row = timeline_for("urn:nabu:ja-wikisource:7285")
      assert_equal [1185, 1392, "era"], row.values_at(:not_before, :not_after, :precision),
                   "the era-category attribution wears the era precision label"
    end

    # The page {{header}} year= (the work's own year as the wiki states it)
    # outranks the era-category band and wears the composition class.
    def test_metadata_dates_ja_wikisource_header_year_beats_the_era_band
      seed_metadata_doc("ja-wikisource", "urn:nabu:ja-wikisource:7285",
                        { "year" => 1330,
                          "era_band" => { "not_before" => 1185, "not_after" => 1392,
                                          "raw" => "鎌倉時代・南北朝時代" } })
      build!
      row = timeline_for("urn:nabu:ja-wikisource:7285")
      assert_equal [1330, 1330, "1330", nil, "composition"],
                   row.values_at(:not_before, :not_after, :date_raw, :precision, :date_class)
    end

    # honkoku: the NDL catalog record the HonkokuNdlCatalog join wrote —
    # the item's own publication date, its raw labeled with the record.
    def test_metadata_dates_honkoku_ndl_catalog_record
      seed_metadata_doc("honkoku", "urn:nabu:honkoku:p:m1",
                        { "ndl_catalog" => { "pid" => "2532153",
                                             "date" => { "not_before" => 1605, "not_after" => 1605,
                                                         "raw" => "[慶長10(1605)]" } } })
      seed_metadata_doc("honkoku", "urn:nabu:honkoku:p:m2", { "label" => "no NDL record" })
      build!
      row = timeline_for("urn:nabu:honkoku:p:m1")
      assert_equal [1605, 1605, "NDL catalog record (pid 2532153): [慶長10(1605)]", "artifact"],
                   row.values_at(:not_before, :not_after, :date_raw, :date_class)
      assert_nil timeline_for("urn:nabu:honkoku:p:m2"), "no record, no row"
    end

    # honkoku without an NDL record: the label's own nengō date (parse-time
    # "date", owner-ruled 2026-10-20) dates the material; a record wins.
    def test_metadata_dates_honkoku_label_nengo_without_a_record
      label_date = { "not_before" => 1840, "not_after" => 1840, "raw" => "天保十一年…仕様帳扣",
                     "eras" => ["天保十一年"], "basis" => "label nengō (config/eras.yml)" }
      seed_metadata_doc("honkoku", "urn:nabu:honkoku:p:m3", { "date" => label_date })
      seed_metadata_doc("honkoku", "urn:nabu:honkoku:p:m4",
                        { "date" => label_date,
                          "ndl_catalog" => { "pid" => "1", "date" => { "not_before" => 1841, "not_after" => 1841,
                                                                       "raw" => "天保12" } } })
      build!
      assert_equal [1840, 1840, "天保十一年…仕様帳扣"],
                   timeline_for("urn:nabu:honkoku:p:m3").values_at(:not_before, :not_after, :date_raw)
      assert_equal 1841, timeline_for("urn:nabu:honkoku:p:m4").fetch(:not_before), "the NDL record outranks"
    end

    # ja-wikisource: an era-typed header year= (寛政2) converted at parse
    # keeps its verbatim spelling as the raw.
    def test_metadata_dates_ja_wikisource_era_header_year_keeps_its_raw
      seed_metadata_doc("ja-wikisource", "urn:nabu:ja-wikisource:9001", { "year" => 1790, "year_raw" => "寛政2" })
      build!
      row = timeline_for("urn:nabu:ja-wikisource:9001")
      assert_equal [1790, 1790, "寛政2", "composition"],
                   row.values_at(:not_before, :not_after, :date_raw, :date_class)
    end

    # obi-burmese: the header PLACE OF ORIGIN is the named findspot claim;
    # upstream's bare "?" mints no place.
    def test_metadata_places_obi_burmese_place_of_origin
      seed_metadata_doc("obi-burmese", "urn:nabu:obi-burmese:vol3:207:re:p337",
                        { "date" => "CS 695 = CE 1333", "place_of_origin" => "Mt. Tuyin, Bagan" })
      seed_metadata_doc("obi-burmese", "urn:nabu:obi-burmese:vol1:74:ob:p118",
                        { "date" => "CS 57(9) = CE 1217", "place_of_origin" => "?" })
      build!
      assert_equal "Mt. Tuyin, Bagan", timeline_for("urn:nabu:obi-burmese:vol3:207:re:p337")[:place_name]
      row = timeline_for("urn:nabu:obi-burmese:vol1:74:ob:p118")
      assert_nil row[:place_name], "the bare ? is upstream's unknown, never a place"
      assert_equal 1217, row[:not_before]
    end

    # The places sweep: the Gysseling atlas localizes some texts only to
    # a REGION (63 of 2,226 docs, census 2026-10-21) — the region is then
    # the place claim, declared coarse; a localized town still answers.
    def test_metadata_places_gysseling_region_answers_only_without_a_town
      seed_metadata_doc("corpus-gysseling", "urn:nabu:corpus-gysseling:0001",
                        { "not_before" => 1210, "not_after" => 1240, "date_raw" => "1210-1240",
                          "place" => "Gent", "region" => "Oost-Vlaanderen" })
      seed_metadata_doc("corpus-gysseling", "urn:nabu:corpus-gysseling:0117",
                        { "not_before" => 1251, "not_after" => 1300, "date_raw" => "1251-1300",
                          "region" => "Holland-West" })
      build!
      assert_equal "Gent", timeline_for("urn:nabu:corpus-gysseling:0001")[:place_name]
      assert_equal [1251, "Holland-West"],
                   timeline_for("urn:nabu:corpus-gysseling:0117").values_at(:not_before, :place_name)
    end

    # The Old Dutch witness localizations: 7 of 17 region-bearing works
    # name no place (census 2026-10-21) — the region answers, coarse.
    def test_metadata_places_oudnederlands_region_fallback
      seed_metadata_doc("corpus-oudnederlands", "urn:nabu:corpus-oudnederlands:bloedbezwering_cg",
                        { "not_before" => 1001, "not_after" => 1050, "date_raw" => "1001-1050",
                          "region" => "Noord-Nederrijn", "country" => "Duitsland" })
      seed_metadata_doc("corpus-oudnederlands", "urn:nabu:corpus-oudnederlands:w2",
                        { "not_before" => 1001, "not_after" => 1100, "date_raw" => "1001-1100",
                          "place" => "Nederberg", "region" => "Nederberg" })
      build!
      assert_equal "Noord-Nederrijn",
                   timeline_for("urn:nabu:corpus-oudnederlands:bloedbezwering_cg")[:place_name]
      assert_equal "Nederberg", timeline_for("urn:nabu:corpus-oudnederlands:w2")[:place_name]
    end

    # The Corpus Oudfries: the witness span is the axis date (artifact
    # class, never composition) and the manuscript region is the whole
    # place claim; the composition span stays metadata-only.
    def test_metadata_oudfries_witness_span_and_region
      seed_metadata_doc("corpus-oudfries", "urn:nabu:corpus-oudfries:R1-K17",
                        { "not_before" => 1250, "not_after" => 1300, "date_raw" => "1250-1300",
                          "composition_not_before" => 1000, "composition_not_after" => 1100,
                          "composition_date_raw" => "1000-1100", "region" => "Rüstringen" })
      build!
      row = timeline_for("urn:nabu:corpus-oudfries:R1-K17")
      assert_equal [1250, 1300], [row[:not_before], row[:not_after]]
      assert_equal "artifact", row[:date_class], "the witness date is an artifact date"
      assert_equal "Rüstringen", row[:place_name]
    end

    # KorBa's pubPlace role=region (the corpus's own regional
    # classification) answers for the 117 place-less texts (census
    # 2026-10-21); its non-place classes — "zagranica" (abroad) and
    # "inny" (other) — never mint a place name.
    def test_metadata_places_korba_region_fallback_and_non_place_classes
      seed_metadata_doc("korba", "urn:nabu:korba:AktaPozn_I_1",
                        { "date" => { "not_before" => 1601, "not_after" => 1616, "raw" => "między 1601 a 1616" },
                          "region" => "Wielkopolska" })
      seed_metadata_doc("korba", "urn:nabu:korba:AkDziec",
                        { "date" => { "not_before" => 1761, "not_after" => 1761, "raw" => "1761" },
                          "place" => "Wilno", "region" => "Ziemie W. Ks. Lit." })
      seed_metadata_doc("korba", "urn:nabu:korba:abroad",
                        { "date" => { "not_before" => 1700, "not_after" => 1700, "raw" => "1700" },
                          "region" => "zagranica" })
      build!
      assert_equal "Wielkopolska", timeline_for("urn:nabu:korba:AktaPozn_I_1")[:place_name]
      assert_equal "Wilno", timeline_for("urn:nabu:korba:AkDziec")[:place_name]
      assert_nil timeline_for("urn:nabu:korba:abroad")[:place_name], "abroad is a class, not a place"
    end

    # gams-zrcalo's TEI origPlace reads "place of origin unknown" — upstream's
    # absence, which minted itself as a place name (census 2026-10-21);
    # the orig_place fallback honors the unknown sentinels too.
    def test_metadata_places_orig_place_unknown_sentinel_mints_no_place
      seed_metadata_doc("gams-zrcalo", "urn:nabu:gams-zrcalo:speculum.01",
                        { "date" => { "not_before" => 1445, "not_after" => 1445, "raw" => "1445" },
                          "orig_place" => "place of origin unknown",
                          "provenance" => "Pre-owned: Frano Depope (17st ct); Osor, Krk; Matej Savić " \
                                          "(from 1772); Rome, Library Congregatio de propaganda fide " \
                                          "Vatican Apostolic Library",
                          "settlement" => "Città del Vaticano" })
      build!
      row = timeline_for("urn:nabu:gams-zrcalo:speculum.01")
      assert_equal 1445, row[:not_before]
      assert_nil row[:place_name], "the unknown sentinel is an absence, never a place"
    end

    # ndl-kotenseki: the NDL record's 出版地 LIST (6,037 of 41,685 docs,
    # census 2026-10-21) — the digitized item IS the print/manuscript, so
    # its production place is the artifact's own (the eebo imprint
    # stance). Cataloger-supplied brackets strip ([京城] → 京城), co-
    # publishers' cities join ("; ", deduped), and the record's unknown
    # markers ([出版地不明] / [製作地不明] / [書写地不明] / "[ ]") mint nothing.
    def test_metadata_places_ndl_publication_places
      seed_metadata_doc("ndl-kotenseki", "urn:nabu:ndl-kotenseki:2533331",
                        { "date" => { "not_before" => 1771, "not_after" => 1771, "raw" => "明和8 [1771]" },
                          "publication_places" => %w[大坂 江戸] })
      seed_metadata_doc("ndl-kotenseki", "urn:nabu:ndl-kotenseki:2534131",
                        { "date" => { "not_before" => 1756, "not_after" => 1756, "raw" => "宝暦6 [1756]" },
                          "publication_places" => %w[東都 東都] })
      seed_metadata_doc("ndl-kotenseki", "urn:nabu:ndl-kotenseki:1194598",
                        { "date" => { "not_before" => 1930, "not_after" => 1930, "raw" => "昭和5" },
                          "publication_places" => ["[京城]"] })
      seed_metadata_doc("ndl-kotenseki", "urn:nabu:ndl-kotenseki:u1",
                        { "date" => { "not_before" => 1870, "not_after" => 1870, "raw" => "明治3" },
                          "publication_places" => ["[製作地不明]"] })
      seed_metadata_doc("ndl-kotenseki", "urn:nabu:ndl-kotenseki:u2", { "publication_places" => ["[ ]"] })
      seed_metadata_doc("ndl-kotenseki", "urn:nabu:ndl-kotenseki:p1", { "publication_places" => ["〔江戸〕"] })
      build!
      assert_equal "大坂; 江戸", timeline_for("urn:nabu:ndl-kotenseki:2533331")[:place_name]
      assert_equal "東都", timeline_for("urn:nabu:ndl-kotenseki:2534131")[:place_name]
      assert_equal "京城", timeline_for("urn:nabu:ndl-kotenseki:1194598")[:place_name]
      assert_nil timeline_for("urn:nabu:ndl-kotenseki:u1")[:place_name], "the unknown marker is no place"
      assert_nil timeline_for("urn:nabu:ndl-kotenseki:u2"), "an empty bracket places nothing — no row"
      assert_equal "江戸", timeline_for("urn:nabu:ndl-kotenseki:p1")[:place_name],
                   "full-width brackets are the same furniture; an undated placed doc still rows"
    end

    # ReF: the prints place by "place" (92), the manuscripts by their
    # header text-place — the Schreibort, the writing place (36, census
    # 2026-10-21; the two never co-occur). The cataloger's "Schreibort"
    # label is furniture; hedges ride verbatim; "unbekannt" and a bare
    # "(" mint nothing.
    def test_metadata_places_ref_text_place_schreibort
      { "s1" => "(Schreibort) Regensburg (?)", "s2" => "Schreiborte: Hall, Brixen, Meran, Innsbruck, Wien",
        "s3" => "Straßburg, Kloster zum grünen Wörth (Schreibort)", "s4" => "Schreibort wahrsch. Basel",
        "s5" => "(Schreibort). Nürnberg", "s6" => "Herstellungsort/Schreibort München",
        "s7" => "unbekannt (Schreibort)", "s8" => "(" }.each do |id, value|
        seed_metadata_doc("ref", "urn:nabu:ref:#{id}",
                          { "date" => { "not_before" => 1350, "not_after" => 1400, "raw" => "ca. 1350-75" },
                            "medium" => "Handschrift", "text-place" => value })
      end
      seed_metadata_doc("ref", "urn:nabu:ref:d1",
                        { "date" => { "not_before" => 1525, "not_after" => 1525, "raw" => "1525" },
                          "medium" => "Druck", "place" => "Straßburg" })
      build!
      places = %w[s1 s2 s3 s4 s5 s6 s7 s8 d1].map { |id| timeline_for("urn:nabu:ref:#{id}")[:place_name] }
      assert_equal ["Regensburg (?)", "Hall, Brixen, Meran, Innsbruck, Wien", "Straßburg, Kloster zum grünen Wörth",
                    "wahrsch. Basel", "Nürnberg", "München", nil, nil, "Straßburg"], places
    end

    def test_metadata_places_rem_orig_place
      seed_metadata_doc("rem", "urn:nabu:rem:m1", { "orig_place" => "Siegburg (?)" })
      build!
      assert_equal "Siegburg (?)", timeline_for("urn:nabu:rem:m1")[:place_name],
                   "the scriptorium claim rides verbatim, uncertainty marker included"
    end

    def test_metadata_dates_rem_structured_envelope_beside_orig_place
      seed_metadata_doc("rem", "urn:nabu:rem:m2",
                        { "date" => { "not_before" => 1150, "not_after" => 1200, "raw" => "(time 12,2)" },
                          "orig_place" => "Vorau" })
      build!
      row = timeline_for("urn:nabu:rem:m2")
      assert_equal [1150, 1200, "(time 12,2)", "Vorau"],
                   row.values_at(:not_before, :not_after, :date_raw, :place_name),
                   "the CorA dating lane and the TEI scriptorium place share one row"
    end

    # The ReN CorA-XML sibling: the ref-mold :structured envelope (a clean
    # date_ReN, or the century-half grid behind prose) + the header place.
    def test_metadata_dates_ren_structured_envelope_and_place
      seed_metadata_doc("ren", "urn:nabu:ren:hamb-uk-1301-1350",
                        { "date" => { "not_before" => 1329, "not_after" => 1329, "raw" => "1329" },
                          "place" => "Hamburg" })
      seed_metadata_doc("ren", "urn:nabu:ren:prose",
                        { "date" => { "not_before" => 1300, "not_after" => 1350,
                                      "raw" => "[um 1300] (time 14/1)" } })
      seed_metadata_doc("ren", "urn:nabu:ren:sibling-less", { "sigle" => "Lüb._Uk._1351-1400" })
      build!
      row = timeline_for("urn:nabu:ren:hamb-uk-1301-1350")
      assert_equal [1329, 1329, "1329", "Hamburg"],
                   row.values_at(:not_before, :not_after, :date_raw, :place_name)
      assert_equal "artifact", row[:date_class], "an upstream-typed artifact dating — no composition class"
      assert_equal [1300, 1350], timeline_for("urn:nabu:ren:prose").values_at(:not_before, :not_after)
      assert_nil timeline_for("urn:nabu:ren:sibling-less"), "no sibling, no claim — no row"
    end

    # P47-r3: the per-source refresh seam SyncRunner calls post-load — the
    # lane never lags a sync again (the class this audit exists to kill).
    def test_metadata_dates_refresh_source_replaces_only_that_source
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:200001",
                        { "date" => { "not_before" => -450 } })
      seed_metadata_doc("edr", "urn:nabu:edr:edr900001",
                        { "date" => { "not_before" => -50 } })
      build!
      seed_metadata_doc("elephantine", "urn:nabu:elephantine:200002",
                        { "date" => { "not_before" => -410 } })
      rows = Nabu::Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: "elephantine")
      assert_equal 2, rows
      refute_nil timeline_for("urn:nabu:elephantine:200002"), "the post-refresh doc joins the lane"
      refute_nil timeline_for("urn:nabu:edr:edr900001"), "other sources' rows survive untouched"
      assert_equal 0, Nabu::Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: "goo300k"),
                   "an unregistered slug is a no-op"
    end

    # The DCLP header lane (PapyriHeader): papyri-ddbdp registers :structured
    # for its literary documents' header date + findspot; the place "ref"
    # carries verbatim Trismegistos/Pleiades URLs (the HGV ref spelling).
    # The DDbDP documents carry no "date"/"place" metadata — their rows
    # stay the HGV walk's (axis_source hgv), never doubled.
    def test_papyri_dclp_header_dates_and_places_project
      seed_metadata_doc("papyri-ddbdp", "urn:nabu:dclp:64388",
                        { "date" => { "not_before" => 300, "not_after" => 399, "raw" => "300 - 399" },
                          "place" => { "ancient" => "Found: Oxyrhynchos (Oxyrhynchites, Egypt); written: Egypt",
                                       "ref" => "https://www.trismegistos.org/place/1524 " \
                                                "https://www.trismegistos.org/place/2722" } })
      seed_metadata_doc("papyri-ddbdp", "urn:nabu:ddbdp:p.ryl:4:560",
                        { "hgv" => "2416", "mentioned_dates" => [{ "not_before" => -256, "not_after" => -256 }] })
      rows = Nabu::Store::TimelineBuilder::MetadataDates.refresh_source!(catalog: @db, slug: "papyri-ddbdp")
      assert_equal 1, rows, "the mentioned date of a DDbDP text never rows"
      row = timeline_for("urn:nabu:dclp:64388")
      assert_equal [300, 399], [row[:not_before], row[:not_after]]
      assert_equal "papyri-ddbdp", row[:axis_source]
      assert_equal "artifact", row[:date_class], "an artifact date"
      assert_equal "tm:1524 tm:2722", row[:place_ref]
    end

    # -- P104-1 (the aggressive-mining law): the metadata-drain shapes --------
    # Values verbatim from the 2026-09-26 live-catalog census. The aggressive-mining law (owner-ruled 2026-09-26) rules
    # ALL metadata mined for the axes, and grades composition-era
    # (author-era) dating as its OWN honestly-labeled class: those rows
    # carry date_class "composition"; artifact/typed dates keep NULL.

    def test_metadata_dates_fornsvenska_compact_bounds_mint_typed_envelopes
      seed_metadata_doc("fornsvenska", "urn:nabu:fornsvenska:aldre-vastgotalagen",
                        { "date" => "1280–1290", "datefrom" => "12800101",
                          "dateto" => "12901231" })
      seed_metadata_doc("fornsvenska", "urn:nabu:fornsvenska:dateless",
                        { "date" => "medeltida", "datefrom" => "", "dateto" => "" })
      summary = build!
      row = timeline_for("urn:nabu:fornsvenska:aldre-vastgotalagen")
      assert_equal [1280, 1290, "1280–1290"], [row[:not_before], row[:not_after], row[:date_raw]]
      assert_equal "artifact", row[:date_class], "an upstream-typed text dating is NOT the composition class"
      assert_nil timeline_for("urn:nabu:fornsvenska:dateless"),
                 "empty compact bounds mint nothing — never guessed"
      assert_equal 1, summary.metadata_dates.fetch("fornsvenska")
    end

    def test_metadata_dates_disco_author_century_bands_carry_the_composition_class
      seed_metadata_doc("disco", "urn:nabu:disco:disco0001",
                        { "author" => "Joseph Aragonés", "birth_century" => "17",
                          "death_century" => "17", "period" => "15th-17th" })
      seed_metadata_doc("disco", "urn:nabu:disco:disco0002",
                        { "birth_century" => "19", "death_century" => "20" })
      build!
      row = timeline_for("urn:nabu:disco:disco0001")
      assert_equal [1601, 1700], [row[:not_before], row[:not_after]],
                   "the author's own century pair bounds the band — never a midpoint"
      assert_equal "composition", row[:date_class],
                   "author-era dating is attributed-era dating — labeled, never passed off as an artifact date"
      span = timeline_for("urn:nabu:disco:disco0002")
      assert_equal [1801, 2000], [span[:not_before], span[:not_after]]
    end

    def test_metadata_dates_diorisis_creation_years_carry_the_composition_class
      seed_metadata_doc("diorisis", "urn:nabu:diorisis:tlg0001-tlg001",
                        { "creation_date" => "-245", "genre" => "Poetry" })
      seed_metadata_doc("diorisis", "urn:nabu:diorisis:undated",
                        { "genre" => "Oratory" })
      build!
      row = timeline_for("urn:nabu:diorisis:tlg0001-tlg001")
      assert_equal [-245, -245], [row[:not_before], row[:not_after]]
      assert_equal "-245", row[:date_raw]
      assert_equal "composition", row[:date_class]
      assert_nil timeline_for("urn:nabu:diorisis:undated")
    end

    def test_metadata_dates_glaux_start_end_bounds_carry_the_composition_class
      seed_metadata_doc("glaux", "urn:nabu:glaux:tlg0001",
                        { "start_date" => "-300", "end_date" => "-201" })
      build!
      row = timeline_for("urn:nabu:glaux:tlg0001")
      assert_equal [-300, -201], [row[:not_before], row[:not_after]]
      assert_equal "-300–-201", row[:date_raw]
      assert_equal "composition", row[:date_class]
    end

    def test_metadata_dates_croala_rows_join_the_composition_class
      seed_metadata_doc("croala", "urn:nabu:croala:grauisius-2",
                        { "date" => "1565-1650" })
      build!
      assert_equal "composition", timeline_for("urn:nabu:croala:grauisius-2")[:date_class],
                   "croala's author-era year ranges were the class's precedent — now labeled"
    end

    # croala's creation placeName carries a Wikidata place ref on 67
    # files: it rides the row's place_ref verbatim beside the STRING place
    # name (the logainm verbatim-URL precedent — no wikidata namespace is
    # minted); a string place without a ref stays ref-less.
    def test_metadata_dates_croala_string_place_carries_its_ref
      seed_metadata_doc("croala", "urn:nabu:croala:nin",
                        { "date" => "1070", "place" => "Nin",
                          "place_ref" => "http://www.wikidata.org/entity/Q396372" })
      seed_metadata_doc("croala", "urn:nabu:croala:split-2", { "date" => "1490", "place" => "Split" })
      seed_metadata_doc("croala", "urn:nabu:croala:bare", { "date" => "1500", "place" => "Šibenik",
                                                            "place_ref" => "3190586" })
      build!
      nin = timeline_for("urn:nabu:croala:nin")
      assert_equal ["Nin", "http://www.wikidata.org/entity/Q396372"], [nin[:place_name], nin[:place_ref]]
      assert_nil timeline_for("urn:nabu:croala:split-2")[:place_ref]
      assert_nil timeline_for("urn:nabu:croala:bare")[:place_ref],
                 "a bare number names no gazetteer (2 live files) — never lifted"
    end

    def test_metadata_dates_ogham_place_hash_mints_coordinates_and_logainm_refs
      seed_metadata_doc("ogham", "urn:nabu:ogham:i-ant-001",
                        { "layer" => "ogham",
                          "place" => { "country" => "Northern Ireland", "county" => "Co. Antrim",
                                       "geo" => "54.8045, -6.1961",
                                       "logainm" => ["https://www.logainm.ie/ga/61366"],
                                       "townland" => "Carncome (Carn Coim)" },
                          "date" => { "text" => "Fifth century" } })
      seed_metadata_doc("ogham", "urn:nabu:ogham:cai-001",
                        { "layer" => "ogham",
                          "place" => { "country" => "England", "county" => "Cornwall",
                                       "geo" => "50.640058, -4.675453" } })
      summary = build!
      row = timeline_for("urn:nabu:ogham:i-ant-001")
      assert_equal "Carncome (Carn Coim), Co. Antrim, Northern Ireland", row[:place_name],
                   "townland → county → country, the upstream ladder joined verbatim"
      assert_in_delta 54.8045, row[:place_lat]
      assert_in_delta(-6.1961, row[:place_lon])
      assert_equal "https://www.logainm.ie/ga/61366", row[:place_ref],
                   "the logainm gazetteer URL rides verbatim (the EDH URL precedent)"
      assert_equal [400, 500], [row[:not_before], row[:not_after]],
                   "P108-8 REVISES the old unparsed posture: the century-prose grammar bands it"
      no_townland = timeline_for("urn:nabu:ogham:cai-001")
      assert_equal "Cornwall, England", no_townland[:place_name]
      assert_equal 2, summary.metadata_dates.fetch("ogham")
    end

    def test_metadata_dates_menota_orig_place_rides_the_structured_rows
      seed_metadata_doc("menota", "urn:nabu:menota:am-1056-ix-4to",
                        { "date" => { "not_before" => 1280, "not_after" => 1310, "raw" => "c. 1300" },
                          "orig_place" => "Norway",
                          "repository" => "Den Arnamagnæanske Samling",
                          "settlement" => "Copenhagen" })
      build!
      row = timeline_for("urn:nabu:menota:am-1056-ix-4to")
      assert_equal [1280, 1310], [row[:not_before], row[:not_after]]
      assert_equal "Norway", row[:place_name],
                   "orig_place is the origin claim; repository/settlement (the holding " \
                   "library, a present location) deliberately never mint — the rundata stance"
    end

    # -- HGV extractor: the five date shapes ----------------------------------

    def test_bce_point_is_stored_verbatim
      make_document("urn:nabu:ddbdp:bgu:3:994")
      build!
      row = timeline_for("urn:nabu:ddbdp:bgu:3:994")
      assert_equal(-113, row.fetch(:not_before))
      assert_equal(-113, row.fetch(:not_after))
      assert_equal "exact", row.fetch(:precision)
      assert_equal "Pathyris", row.fetch(:place_name)
      assert_equal "26. Aug. 113 v.Chr.", row.fetch(:date_raw)
      assert_equal "hgv", row.fetch(:axis_source)
      assert_includes row.fetch(:place_ref), "pleiades.stoa.org/places/786084"
    end

    def test_ce_range_keeps_both_bounds_and_precision
      make_document("urn:nabu:ddbdp:bgu:2:402")
      build!
      row = timeline_for("urn:nabu:ddbdp:bgu:2:402")
      assert_equal 591, row.fetch(:not_before)
      assert_equal 602, row.fetch(:not_after)
      assert_equal "low", row.fetch(:precision)
      assert_equal "Arsinoites", row.fetch(:place_name)
    end

    def test_open_ended_notafter_leaves_not_before_null
      make_document("urn:nabu:ddbdp:p.cair.zen:1:59108")
      build!
      row = timeline_for("urn:nabu:ddbdp:p.cair.zen:1:59108")
      assert_nil row.fetch(:not_before) # −∞
      assert_equal(-257, row.fetch(:not_after))
    end

    def test_undated_but_placed_document_gets_a_place_only_row
      make_document("urn:nabu:ddbdp:sb:1:4471")
      build!
      row = timeline_for("urn:nabu:ddbdp:sb:1:4471")
      refute_nil row
      assert_nil row.fetch(:not_before)
      assert_nil row.fetch(:not_after)
      assert_equal "Pathyris", row.fetch(:place_name)
    end

    def test_multiple_alternative_origdates_envelope_min_max
      make_document("urn:nabu:ddbdp:p.cair.zen:3:59354")
      build!
      row = timeline_for("urn:nabu:ddbdp:p.cair.zen:3:59354")
      assert_equal(-244, row.fetch(:not_before)) # min of the two alternatives
      assert_equal(-243, row.fetch(:not_after))  # max of the two alternatives
    end

    # The nome tier: HGV's provenance lists the settlement THEN its nome,
    # each with its own Pleiades/TM refs. Both tiers' refs ride place_ref
    # (settlement first), so a nome-level place query reaches the
    # village-located documents; the region tier ("Ägypten") never does.
    def test_hgv_place_ref_carries_the_settlement_and_nome_tiers
      make_document("urn:nabu:ddbdp:p.adl::G2")
      build!
      ref = timeline_for("urn:nabu:ddbdp:p.adl::G2").fetch(:place_ref)
      assert_equal "https://pleiades.stoa.org/places/786084 https://www.trismegistos.org/place/1628 " \
                   "https://www.trismegistos.org/place/2849", ref
      assert_equal [%w[pleiades 786084], %w[tm 1628], %w[tm 2849]], Nabu::PlaceRefs.ids(ref)
    end

    def test_hgv_record_without_a_matching_document_is_skipped
      # No DDbDP document created for bgu;3;994 → no timeline row, no crash.
      build!
      assert_equal 0, @db[:document_axes].count
    end

    def test_summary_counts_files_and_rows
      make_document("urn:nabu:ddbdp:bgu:3:994")
      summary = build!
      assert_equal 7, summary.hgv_files # five date-shape fixtures + the two P100-3 keywords records
      assert_equal 1, summary.hgv       # one joined to a catalog document
    end

    # -- goo300k / IMP: year off the urn suffix -------------------------------

    def test_goo300k_year_from_urn_suffix
      src = Nabu::Store::Source.create(slug: "goo300k", name: "goo", adapter_class: "T", license_class: "open")
      make_document("urn:nabu:goo300k:zrc_00001-1584", source: src, language: "sla")
      summary = build!
      row = timeline_for("urn:nabu:goo300k:zrc_00001-1584")
      assert_equal 1584, row.fetch(:not_before)
      assert_equal 1584, row.fetch(:not_after)
      assert_equal "goo300k", row.fetch(:axis_source)
      assert_equal 1, summary.goo300k
    end

    def test_imp_year_from_urn_suffix
      src = Nabu::Store::Source.create(slug: "imp", name: "imp", adapter_class: "T", license_class: "open")
      make_document("urn:nabu:imp:wiki00266-1889", source: src, language: "sla")
      build!
      row = timeline_for("urn:nabu:imp:wiki00266-1889")
      assert_equal 1889, row.fetch(:not_before)
      assert_equal "imp", row.fetch(:axis_source)
    end

    # -- rebuild-safety: a second build replaces, never duplicates ------------

    def test_rebuild_is_idempotent
      make_document("urn:nabu:ddbdp:bgu:3:994")
      build!
      build!
      assert_equal 1, @db[:document_axes].where(document_id: @db[:documents].first[:id]).count
    end

    # The chronological census rollup is written behind every timeline
    # rebuild (both rebuild flavours and builders:refresh run it), so
    # `list --by-date` never reads a census older than the axes.
    def test_rebuild_writes_the_date_census_rollup
      make_document("urn:nabu:ddbdp:bgu:3:994")
      build!
      live = Nabu::Store::DateCensus.tally(@db)
      refute_empty live, "the fixture papyrus is dated"
      assert_equal live.values.sum(&:first), @db[:date_census].sum(:documents)
    end

    def test_role_axis_sources_name_every_labeled_role_place_lane
      roles = Nabu::Store::TimelineBuilder.role_axis_sources
      assert_includes roles, Nabu::Store::TimelineBuilder::OraccDates::SENDER_AXIS
      assert_includes roles, "socinian-letters-received"
      refute_includes roles, "socinian-letters", "a source's main lane is never a role lane"
      assert roles.frozen?
    end

    def builder_law_catalog
      seed_metadata_doc("edr", "urn:nabu:edr:law",
                        { "date" => { "not_before" => -50, "not_after" => 1, "raw" => "-50 BC - 1 AD" } })
      @db
    end

    def builder_law_build!(db) = Nabu::Store::TimelineBuilder.rebuild!(catalog: db, canonical_dir: FIXTURE_DIR)

    def builder_law_starve!(db) = db[:documents].update(metadata_json: "{}")

    def builder_law_rows(db) = db[:document_axes]
  end
end
