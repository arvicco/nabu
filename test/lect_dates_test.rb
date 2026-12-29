# frozen_string_literal: true

require "test_helper"

# Nabu::LectDates (P58-3) — date × band inference and the reverse audit.
# A document whose code resolves to a BARE anchor, whose date interval is
# closed, and whose interval is CONTAINED IN EXACTLY ONE attested stage
# band, is inferable into that stage (journal basis rule:date-band).
# Anything else — open interval, band-spanning, already-refined, no banded
# stages — is honestly skipped and tallied. check() is the reverse: journal
# assignments whose document dates fall outside the assigned stage's band.
class LectDatesTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("nabu-lects")
  LECT_OVERRIDES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml")

  def registry
    @registry ||= Nabu::Lects.load(FIXTURES, overrides_path: LECT_OVERRIDES_PATH)
  end

  def dates
    @dates ||= Nabu::LectDates.new(registry: registry)
  end

  # -- census -----------------------------------------------------------------

  def test_a_closed_interval_inside_exactly_one_band_is_inferable
    with_seeded_catalog do |catalog|
      report = dates.census(catalog: catalog)
      assert_equal 1, report.assignable.fetch(["edh", "lat", "lat:late"]),
                   "urn:t:edh:late is dated 250..450 — inside lat:late [200,600] alone"
    end
  end

  def test_band_spanning_open_and_refined_documents_are_tallied_not_assigned
    with_seeded_catalog do |catalog|
      report = dates.census(catalog: catalog)
      assignable_urns = report.candidates.map(&:urn)
      refute_includes assignable_urns, "urn:t:edh:spans", "100..300 spans cla|late"
      refute_includes assignable_urns, "urn:t:edh:open", "an open interval can never be contained"
      refute_includes assignable_urns, "urn:t:papyri:koi", "papyri grc already resolves to grc:koi at source grain"
      refute_includes assignable_urns, "urn:t:edh:undated"
      assert_equal 1, report.skipped.fetch(:spans_bands)
      assert_equal 1, report.skipped.fetch(:open_interval)
      assert_equal 1, report.skipped.fetch(:already_refined)
    end
  end

  # The P164 formulae-open find: 181 charters whose ONLY date is the
  # printed edition's year (date_class "edition") band-inferred onto
  # lat:new — a print year dates the EDITION, never the composition, so
  # edition-class rows must not feed the hull (the silver-dates logic,
  # extended: P122-1's "a silver estimate never feeds a lect ruling").
  def test_an_edition_class_date_never_feeds_the_inference
    with_seeded_catalog do |catalog|
      doc = catalog[:documents].insert(
        source_id: catalog[:sources].first(slug: "edh")[:id],
        urn: "urn:t:edh:edition-only", language: "lat", content_sha256: "x"
      )
      catalog[:document_axes].insert(document_id: doc, not_before: 1850, not_after: 1850,
                                     axis_source: "test", date_class: "edition")
      report = dates.census(catalog: catalog)
      refute_includes report.candidates.map(&:urn), "urn:t:edh:edition-only",
                      "a print year is not the charter's date"
    end
  end

  def test_the_hull_ignores_edition_rows_beside_a_real_date
    with_seeded_catalog do |catalog|
      doc = catalog[:documents].insert(
        source_id: catalog[:sources].first(slug: "edh")[:id],
        urn: "urn:t:edh:mixed-classes", language: "lat", content_sha256: "x"
      )
      catalog[:document_axes].insert(document_id: doc, not_before: 250, not_after: 450,
                                     axis_source: "test")
      catalog[:document_axes].insert(document_id: doc, not_before: 1850, not_after: 1850,
                                     axis_source: "test", date_class: "edition")
      report = dates.census(catalog: catalog)
      candidate = report.candidates.find { |c| c.urn == "urn:t:edh:mixed-classes" }
      refute_nil candidate, "the real 250..450 date stays inferable"
      assert_equal "lat:late", candidate.lect_id
      assert_equal 450, candidate.not_after, "the hull must not stretch to the print year"
    end
  end

  # The 2026-08-04 live-audit find (iip idum0080): a REVERSED interval
  # (not_before -36, not_after -335) satisfies the containment arithmetic
  # vacuously and slipped into arc:imp — check-dates caught it. A backwards
  # interval is a dating defect, never an inference candidate.
  def test_a_reversed_interval_is_skipped_not_inferred
    with_seeded_catalog do |catalog|
      doc = catalog[:documents].insert(
        source_id: catalog[:sources].first(slug: "edh")[:id],
        urn: "urn:t:edh:reversed", language: "lat", content_sha256: "x"
      )
      catalog[:document_axes].insert(document_id: doc, not_before: 450, not_after: 250,
                                     axis_source: "test")
      report = dates.census(catalog: catalog)
      refute_includes report.candidates.map(&:urn), "urn:t:edh:reversed"
      assert_equal 1, report.skipped.fetch(:reversed_interval)
    end
  end

  def test_source_filter_scopes_the_census
    with_seeded_catalog do |catalog|
      report = dates.census(catalog: catalog, source: "nope")
      assert_empty report.candidates
    end
  end

  # -- the interval-grain seam (shared with the dictionary shelf grain) --------

  # #infer is the classification core every grain shares: one closed
  # interval for one (code, source) answers a stage id or the skip reason.
  # The document census and the dictionary shelf stager both run through
  # it, so the containment law cannot drift between grains.
  def test_infer_answers_the_single_containing_stage
    assert_equal "lat:late", dates.infer(code: "lat", source: "edh", not_before: 250, not_after: 450)
    assert_equal "en:early", dates.infer(code: "en", source: "leme", not_before: 1604, not_after: 1604)
    assert_equal "en:late", dates.infer(code: "en", source: "leme", not_before: 1755, not_after: 1755)
  end

  # The Dutch early-modern stage (minted at the lect-scope review,
  # 2026-11-13): a newspaper issue's own day is a composition-class date,
  # so the 17th-century press stages into nl:early by the standing
  # machinery — the first Courante's 1618 lands inside [1500, 1700], and
  # a year past the ceiling stays honestly bare modern nl.
  def test_the_dutch_press_stages_into_the_early_modern_band
    assert_equal "nl:early", dates.infer(code: "nl", source: "delpher-newspapers",
                                         not_before: 1618, not_after: 1618)
    assert_equal "nl:early", dates.infer(code: "nl", source: "delpher-newspapers",
                                         not_before: 1699, not_after: 1699)
    assert_equal :outside_bands, dates.infer(code: "nl", source: "delpher-newspapers",
                                             not_before: 1701, not_after: 1701)
  end

  def test_infer_answers_skip_reasons_for_everything_else
    assert_equal :spans_bands, dates.infer(code: "lat", source: "edh", not_before: 100, not_after: 300)
    assert_equal :spans_bands, dates.infer(code: "en", source: "leme", not_before: 1700, not_after: 1700),
                 "the shared 1700 edge lies inside BOTH closed bands — honestly bare"
    assert_equal :outside_bands, dates.infer(code: "en", source: "leme", not_before: 1477, not_after: 1477),
                 "before en:early's 1500 floor no stage contains the year"
    assert_equal :open_interval, dates.infer(code: "lat", source: "edh", not_before: 250, not_after: nil)
    assert_equal :reversed_interval, dates.infer(code: "lat", source: "edh", not_before: 450, not_after: 250)
    assert_equal :already_refined, dates.infer(code: "grc", source: "papyri-ddbdp", not_before: -100,
                                               not_after: 100)
  end

  # The document census keeps its historical tally: a date no band contains
  # still counts under spans_bands there (the CLI report and the suite's
  # census tallies predate the finer reason).
  def test_the_document_census_tallies_outside_bands_as_spans_bands
    with_seeded_catalog do |catalog|
      seed_document(catalog, slug: "edh", urn: "urn:t:edh:none", language: "en",
                             not_before: 1400, not_after: 1450)
      report = dates.census(catalog: catalog, lang: "en")
      assert_equal({ spans_bands: 1 }, report.skipped)
    end
  end

  # -- open-ended bands (P84-3) -----------------------------------------------

  # The 2026-08-24 survey's find: two Menota documents (Þiðriks supplements
  # 1600–1700, Heimskringla 2 1695–1705) sit wholly inside isl:mod's
  # [1550, null] band yet were never offered — banded_stages demanded BOTH
  # bounds, so an open-ended band was no band at all. The law:
  # [a, null] contains [x, y] iff a <= x.
  def test_an_interval_inside_an_open_ended_band_is_inferable
    with_seeded_catalog do |catalog|
      seed_document(catalog, slug: "edh", urn: "urn:t:edh:new", language: "lat",
                             not_before: 1600, not_after: 1700)
      report = dates.census(catalog: catalog)
      assert_equal 1, report.assignable.fetch(["edh", "lat", "lat:new"]),
                   "1600..1700 sits wholly inside lat:new [1550, null]"
    end
  end

  def test_an_interval_straddling_an_open_bands_start_stays_bare
    with_seeded_catalog do |catalog|
      seed_document(catalog, slug: "edh", urn: "urn:t:edh:straddle", language: "lat",
                             not_before: 1500, not_after: 1700)
      report = dates.census(catalog: catalog)
      refute_includes report.candidates.map(&:urn), "urn:t:edh:straddle",
                      "1500..1700 crosses ren|new — contained in neither"
    end
  end

  # No live registry row carries a null START today (the 2026-08-27 census:
  # lat:new and isl:mod, both [1550, null]) — but the containment law is
  # symmetric: [null, b] contains [x, y] iff y <= b.
  def test_a_null_start_band_contains_intervals_up_to_its_end
    stub_registry = Object.new.tap do |registry|
      def registry.resolve(code, source:) = code # rubocop:disable Lint/UnusedMethodArgument

      def registry.stages_of(_anchor)
        [Nabu::Lects::Record.new(id: "xx:old", anchor: "xx", stage: "old", variety: nil,
                                 script: nil, ortho: nil, name: "Old Xx", mode: :attested,
                                 ord: 10, band: [nil, 1500])]
      end
    end
    dates = Nabu::LectDates.new(registry: stub_registry)
    with_seeded_catalog do |catalog|
      seed_document(catalog, slug: "edh", urn: "urn:t:edh:xx-old", language: "xx",
                             not_before: 1200, not_after: 1400)
      seed_document(catalog, slug: "edh", urn: "urn:t:edh:xx-late", language: "xx",
                             not_before: 1400, not_after: 1600)
      report = dates.census(catalog: catalog, lang: "xx")
      assert_equal 1, report.assignable.fetch(["edh", "xx", "xx:old"]),
                   "1200..1400 sits inside [null, 1500]"
      refute_includes report.candidates.map(&:urn), "urn:t:edh:xx-late",
                      "1400..1600 overruns the closed end"
    end
  end

  # -- the script surface rides through -----------------------------------------

  # A source-grain override that claims only a SURFACE (yi~latn: PPCHY holds
  # its Yiddish romanized) leaves the stage open, so date-band inference
  # stages the text — but the row it mints must keep the surface, exactly
  # as the per-source override states it: yi:mid~latn, never a bare yi:mid
  # that silently drops the romanization claim for every dated text while
  # the undated ones keep yi~latn.
  def test_a_surface_only_override_keeps_its_script_on_the_inferred_stage
    with_seeded_catalog do |catalog|
      seed_source(catalog, "ppchy")
      seed_document(catalog, slug: "ppchy", urn: "urn:t:ppchy:mid", language: "yi",
                             not_before: 1550, not_after: 1600)
      seed_document(catalog, slug: "ppchy", urn: "urn:t:ppchy:undated", language: "yi",
                             not_before: nil, not_after: nil)
      report = dates.census(catalog: catalog, source: "ppchy")
      assert_equal([%w[urn:t:ppchy:mid yi:mid~latn]], report.candidates.map { |c| [c.urn, c.lect_id] })
      assert registry.lect("yi:mid~latn"), "the surfaced stage is a registry-valid id"
    end
  end

  # IcePaHC's posture (config/postures/icepahc.yml): bare isl, one-year
  # file-name dates, staged by the registry's isl bands — and the three 1350
  # texts on the old/mid seam stay bare (containment in exactly one band).
  def test_icepahc_years_stage_onto_the_isl_bands_and_the_seam_stays_bare
    with_seeded_catalog do |catalog|
      seed_source(catalog, "icepahc")
      { "old" => 1150, "seam" => 1350, "mid" => 1480, "mod" => 2008 }.each do |tag, year|
        seed_document(catalog, slug: "icepahc", urn: "urn:t:icepahc:#{tag}", language: "isl",
                               not_before: year, not_after: year)
      end
      report = dates.census(catalog: catalog, source: "icepahc")
      assert_equal [%w[urn:t:icepahc:mid isl:mid], %w[urn:t:icepahc:mod isl:mod], %w[urn:t:icepahc:old isl:old]],
                   report.candidates.map { |c| [c.urn, c.lect_id] }.sort
      assert_equal 1, report.skipped.values.sum, "the 1350 text sits on the old/mid seam"
    end
  end

  # The papyri egy~latn shape: Demotic held as Latin transliteration, dated
  # inside egy:dem's band — the stage gains the surface the override states.
  def test_the_papyri_demotic_surface_survives_date_banding
    with_seeded_catalog do |catalog|
      seed_document(catalog, slug: "papyri-ddbdp", urn: "urn:t:papyri:dem", language: "egy-Egyd",
                             not_before: -200, not_after: -100)
      report = dates.census(catalog: catalog, source: "papyri-ddbdp")
      assert_equal 1, report.assignable.fetch(["papyri-ddbdp", "egy-Egyd", "egy:dem~latn"])
    end
  end

  # -- a source-level variety rides through (opt-in) ---------------------------

  # A per-source override that claims a VARIETY and leaves the stage to the
  # date (stage_by_date: true — the Baltic German press shape, de/balt over
  # 1802–1939 issues) stages exactly like a surface-only override: the
  # variety rides onto the inferred stage (lat:late/ecc here, de:new/balt
  # there), and a year no single band contains keeps the override's own
  # stageless id honestly bare. Without the flag a variety stays
  # :already_refined — the stageless register rulings (cantus lat/ecc)
  # exist precisely to stop date-band staging.
  def test_an_opted_in_variety_override_rides_onto_the_inferred_stage
    with_variety_registry do |dates|
      assert_equal "lat:late/ecc", dates.infer(code: "lat", source: "dated-press", not_before: 250, not_after: 450)
      assert_equal "lat:late/ecc~latn",
                   dates.infer(code: "lat-Latn", source: "dated-press", not_before: 250, not_after: 450),
                   "a variety and a surface ride together"
      assert_equal :spans_bands, dates.infer(code: "lat", source: "dated-press", not_before: 100, not_after: 300)
      assert registry.lect("lat:late/ecc"), "the composed id is registry-valid"
    end
  end

  def test_a_variety_override_without_the_flag_stays_already_refined
    with_variety_registry do |dates|
      assert_equal :already_refined, dates.infer(code: "lat", source: "cantus", not_before: 1400, not_after: 1450),
                   "the stageless chant ruling is never date-staged"
      assert_equal :already_refined, dates.infer(code: "lat", source: "staged-press", not_before: 250, not_after: 450),
                   "a stage the override already names is the finer statement — the flag changes nothing"
    end
  end

  def test_an_opted_in_variety_census_and_apply_are_idempotent
    with_variety_registry do |dates|
      with_seeded_catalog do |catalog|
        seed_source(catalog, "dated-press")
        seed_document(catalog, slug: "dated-press", urn: "urn:t:press:late", language: "lat",
                               not_before: 300, not_after: 300)
        seed_document(catalog, slug: "dated-press", urn: "urn:t:press:undated", language: "lat",
                               not_before: nil, not_after: nil)
        report = dates.census(catalog: catalog, source: "dated-press")
        assert_equal([%w[urn:t:press:late lat:late/ecc]], report.candidates.map { |c| [c.urn, c.lect_id] })
        journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
        Nabu::Store::LectJournal.migrate!(journal)
        2.times { dates.apply!(catalog: catalog, journal: journal, source: "dated-press") }
        assert_equal [%w[urn:t:press:late lat:late/ecc]], journal[:lect_assignments].select_map(%i[urn lect_id])
        journal.disconnect
      end
    end
  end

  def test_apply_writes_the_surfaced_row
    with_seeded_catalog do |catalog|
      seed_source(catalog, "ppchy")
      seed_document(catalog, slug: "ppchy", urn: "urn:t:ppchy:old", language: "yi",
                             not_before: 1300, not_after: 1400)
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      dates.apply!(catalog: catalog, journal: journal, source: "ppchy")
      assert_equal "yi:old~latn", journal[:lect_assignments].first(urn: "urn:t:ppchy:old")[:lect_id]
      journal.disconnect
    end
  end

  # -- apply! -----------------------------------------------------------------

  def test_apply_writes_date_band_rows_and_respects_existing_rulings
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      outcome = dates.apply!(catalog: catalog, journal: journal)
      assert_equal 1, outcome.assigned
      row = journal[:lect_assignments].first(urn: "urn:t:edh:late")
      assert_equal %w[lat lat:late rule:date-band], row.values_at(:code, :lect_id, :basis)
      assert_match(/250\D+450/, row[:note], "the note carries the dating evidence")

      rerun = dates.apply!(catalog: catalog, journal: journal)
      assert_equal 1, rerun.assigned, "re-run supersedes its own basis — idempotent"
      assert_equal 1, journal[:lect_assignments].count
      journal.disconnect
    end
  end

  # The 2026-12-25 ladders reach held works through their own dates: the
  # Popol Wuj's composition, the Annals of the Kaqchikels and the Maya
  # chronicles onto the colonial Mayan stages, the Venetian manuscripts onto
  # Old Venetian, the Burmese works onto Middle and Modern Burmese; a
  # Taungoo work dated only by its period (1510–1599) straddles the 1555
  # seam and stays bare.
  def test_the_colonial_and_burmese_ladders_stage_held_works_by_their_dates
    assert_equal "quc:col", dates.infer(code: "quc", source: "popolwuj", not_before: 1554, not_after: 1558)
    assert_equal "cak:col", dates.infer(code: "cak", source: "brinton", not_before: 1571, not_after: 1604)
    assert_equal "yua:col", dates.infer(code: "yua", source: "brinton", not_before: 1550, not_after: 1800)
    assert_equal "vec:old", dates.infer(code: "vec", source: "htromance-italian", not_before: 1400, not_after: 1499)
    assert_equal "my:mid", dates.infer(code: "my", source: "my-wikisource", not_before: 1599, not_after: 1752)
    assert_equal "my:mod", dates.infer(code: "my", source: "my-wikisource", not_before: 1781, not_after: 1781)
    assert_equal :spans_bands, dates.infer(code: "my", source: "my-wikisource", not_before: 1510, not_after: 1599)
    assert_equal "gn:old", dates.infer(code: "gn", source: "langas", not_before: 1753, not_after: 1753)
  end

  # The registry's 2026-12-28 nodes reach their consumers by date alone,
  # with no rule: the Inscriptions of Israel/Palestine store their Hebrew
  # as heb, whose one banded stage is Second Temple Hebrew [-539, 135]
  # (an ossuary of the 1st century stages; a 4th-century synagogue
  # inscription stays bare heb, Rabbinic Hebrew carrying no band); the
  # Law French books of EEBO-TCP claim xno by their source override, and
  # their imprint years stage onto Law French [1485, 1733] — Littleton's
  # Tenures of 1482 sits before the band and stays bare.
  def test_second_temple_hebrew_and_law_french_stage_by_date
    assert_equal "heb:sec", dates.infer(code: "heb", source: "iip", not_before: -20, not_after: 70)
    assert_equal :outside_bands, dates.infer(code: "heb", source: "iip", not_before: 300, not_after: 400)
    assert_equal "xno:law", dates.infer(code: "roa", source: "eebo-tcp", not_before: 1586, not_after: 1586)
    refute_equal "xno:law", dates.infer(code: "roa", source: "eebo-tcp", not_before: 1482, not_after: 1482)
  end

  # Classical Telugu is a register variety (te/cls) since the registry's
  # 2026-12-28 re-model, no longer a banded stage: the Telugu Wikisource
  # cone claims it by its source override and is never date-staged (its
  # dates are print years, and the variety carries no stage_by_date flag).
  def test_the_telugu_cone_claims_the_classical_register_and_stays_refined
    assert_equal "te/cls", registry.resolve("tel", source: "te-wikisource")
    assert_equal :already_refined, dates.infer(code: "tel", source: "te-wikisource",
                                               not_before: 1400, not_after: 1400)
  end

  # The wipe class, caught live 2026-10-19: a per-source apply used to
  # supersede the WHOLE inference basis, so the second source's run
  # deleted the first source's 45,869 freshly-journaled rows.
  def test_a_scoped_apply_supersedes_only_its_own_scope
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      # A prior per-source run's row for ANOTHER source, same basis:
      journal[:lect_assignments].insert(
        urn: "urn:t:other:doc", code: "lat", lect_id: "lat:late",
        basis: "rule:date-band", note: "dated 300..400", created_at: Time.now
      )
      outcome = dates.apply!(catalog: catalog, journal: journal, source: "edh")
      assert_equal 1, outcome.assigned
      assert_equal 1, journal[:lect_assignments].where(urn: "urn:t:other:doc").count,
                   "a per-source apply must never supersede another source's rows"
      assert_equal 2, journal[:lect_assignments].count
      journal.disconnect
    end
  end

  def test_apply_never_overwrites_a_hand_ruling
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:late", code: "lat",
                                                lect_id: "lat:med", basis: "owner")
      outcome = dates.apply!(catalog: catalog, journal: journal)
      assert_equal 0, outcome.assigned
      assert_equal 1, outcome.skipped
      assert_equal "lat:med", journal[:lect_assignments].first(urn: "urn:t:edh:late")[:lect_id]
      journal.disconnect
    end
  end

  # -- check: the reverse audit -----------------------------------------------

  def test_check_flags_assignments_whose_dates_fall_outside_the_band
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      # A koi claim on a document dated 500..600 — koi's band is [-300, 330].
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:spans", code: "grc",
                                                lect_id: "grc:koi", basis: "owner")
      catalog[:documents].where(urn: "urn:t:edh:spans").update(language: "grc")
      catalog[:document_axes].where(
        document_id: catalog[:documents].first(urn: "urn:t:edh:spans")[:id]
      ).update(not_before: 500, not_after: 600)
      # A consistent claim for contrast.
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:late", code: "lat",
                                                lect_id: "lat:late", basis: "owner")

      findings = dates.check(catalog: catalog, journal: journal)
      assert_equal 1, findings.size
      finding = findings.first
      assert_equal "urn:t:edh:spans", finding.urn
      assert_equal "grc:koi", finding.lect_id
      assert_equal [500, 600], [finding.not_before, finding.not_after]
      assert_equal [-300, 330], finding.band
      journal.disconnect
    end
  end

  # P84-3: the reverse audit covers open-ended bands too — a document dated
  # wholly BEFORE an open band's start is outside it, null end or not.
  def test_check_flags_dates_before_an_open_ended_bands_start
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      # lat:new is [1550, null]; urn:t:edh:late is dated 250..450 — outside.
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:late", code: "lat",
                                                lect_id: "lat:new", basis: "owner")
      findings = dates.check(catalog: catalog, journal: journal)
      assert_equal 1, findings.size
      assert_equal "lat:new", findings.first.lect_id
      assert_equal [1550, nil], findings.first.band
      journal.disconnect
    end
  end

  def test_check_ignores_bandless_and_undated_assignments
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:undated", code: "lat",
                                                lect_id: "lat:late", basis: "owner")
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:late", code: "lat",
                                                lect_id: "lat", basis: "owner") # bare anchor, no band
      assert_empty dates.check(catalog: catalog, journal: journal)
      journal.disconnect
    end
  end

  # -- uncompiled: the forward audit -------------------------------------------

  # A document the inference WOULD stage but that carries no journal row
  # for its code at all: date-band inference was never run over its
  # source (a sync does not run it). Documents ruled otherwise (any row,
  # any basis) are not pending — the ruling won, by design.
  def test_uncompiled_names_inferable_documents_without_any_journal_row
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      pending = dates.uncompiled(catalog: catalog, journal: journal)
      assert_equal([["urn:t:edh:late", "lat:late"]], pending.map { |c| [c.urn, c.lect_id] })

      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:edh:late", code: "lat",
                                                lect_id: "lat:med", basis: "owner")
      assert_empty dates.uncompiled(catalog: catalog, journal: journal), "a ruled document is not pending"
      journal.disconnect
    end
  end

  def test_uncompiled_without_a_journal_is_every_candidate
    with_seeded_catalog do |catalog|
      assert_equal ["urn:t:edh:late"], dates.uncompiled(catalog: catalog, journal: nil).map(&:urn)
    end
  end

  private

  # The live overrides plus a test-only overlay file: dated-press opts its
  # variety into date staging; staged-press names a stage AND the flag.
  def with_variety_registry
    Dir.mktmpdir do |dir|
      path = File.join(dir, "lect_overrides.yml")
      File.write(path, <<~YAML)
        sources:
          dated-press:
            lat: { lect: "lat/ecc", tier: certain, stage_by_date: true }
            lat-Latn: { lect: "lat/ecc~latn", stage_by_date: true }
          staged-press:
            lat: { lect: "lat:late/ecc", stage_by_date: true }
      YAML
      @registry = Nabu::Lects.load(FIXTURES, overrides_path: [LECT_OVERRIDES_PATH, path])
      yield Nabu::LectDates.new(registry: @registry)
    end
  end

  def seed_source(catalog, slug)
    catalog[:sources].insert(slug: slug, name: slug, adapter_class: "X", license_class: "open")
  end

  def seed_document(catalog, slug:, urn:, language:, not_before:, not_after:)
    doc = catalog[:documents].insert(
      source_id: catalog[:sources].first(slug: slug)[:id],
      urn: urn, language: language, content_sha256: "x"
    )
    return if not_before.nil? && not_after.nil?

    catalog[:document_axes].insert(document_id: doc, not_before: not_before,
                                   not_after: not_after, axis_source: "test")
  end

  # edh (no source-grain override): one doc inside lat:late alone, one
  # spanning cla|late, one open-ended, one undated. papyri-ddbdp: a dated
  # grc doc that already resolves to grc:koi at source grain (the ratified
  # override) — never date-inferred.
  def with_seeded_catalog
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    edh = catalog[:sources].insert(slug: "edh", name: "EDH", adapter_class: "X", license_class: "attribution")
    papyri = catalog[:sources].insert(slug: "papyri-ddbdp", name: "DDbDP", adapter_class: "X",
                                      license_class: "open")
    seed = lambda do |source_id, urn, language, not_before, not_after|
      doc = catalog[:documents].insert(source_id: source_id, urn: urn, language: language,
                                       content_sha256: "x")
      unless not_before.nil? && not_after.nil?
        catalog[:document_axes].insert(document_id: doc, not_before: not_before, not_after: not_after,
                                       axis_source: "test")
      end
      doc
    end
    seed.call(edh, "urn:t:edh:late", "lat", 250, 450)
    seed.call(edh, "urn:t:edh:spans", "lat", 100, 300)
    seed.call(edh, "urn:t:edh:open", "lat", 250, nil)
    seed.call(edh, "urn:t:edh:undated", "lat", nil, nil)
    seed.call(papyri, "urn:t:papyri:koi", "grc", -100, 100)
    yield catalog
  ensure
    catalog&.disconnect
  end
end
