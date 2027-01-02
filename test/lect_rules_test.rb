# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Nabu::LectRules (P58-2) — the facet→lect rules compiler: declarative
# owner-ratified rules (config/lect_facet_rules.yml) mapping a source's
# facet values onto lects, COMPILED into per-document journal assignments
# (basis rule:<id>) rather than resolved live. Census (dry-run) and apply
# are exercised against an in-memory catalog; the shipped rules file is
# drift-pinned against the fixture registry.
class LectRulesTest < Minitest::Test
  FIXTURES = Nabu::TestSupport.fixtures("nabu-lects")
  RULES_PATH = File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_facet_rules.yml")

  def registry
    @registry ||= Nabu::Lects.load(FIXTURES)
  end

  # -- value normalization ----------------------------------------------------

  def test_normalization_strips_parentheticals_and_uncertainty_markers
    assert_equal "Old Babylonian", Nabu::LectRules.normalize_value("Old Babylonian (ca. 1900-1600 BC)")
    assert_equal "Neo-Babylonian", Nabu::LectRules.normalize_value("Neo-Babylonian (ca. 626-539 BC) ?")
    assert_equal "Neo-Assyrian", Nabu::LectRules.normalize_value("Neo-Assyrian")
    assert_equal "Egyptian 0", Nabu::LectRules.normalize_value("Egyptian 0 (ca. 3300-3000 BC)")
  end

  def test_normalization_leaves_compound_values_unmatchable
    compound = Nabu::LectRules.normalize_value("ED I-II (ca. 2900-2700 BC), Old Babylonian (ca. 1900-1600 BC)")
    refute_equal "ED I-II", compound
    refute_equal "Old Babylonian", compound
  end

  # -- loading ----------------------------------------------------------------

  def test_load_is_nil_for_an_absent_file
    assert_nil Nabu::LectRules.load("/nonexistent/lect_facet_rules.yml")
    assert_nil Nabu::LectRules.load(["/nonexistent/a.yml", "/nonexistent/b.yml"])
  end

  # P71-0 (owner-ruled overlay-merge): a local/config/ rules file merges
  # over the project one — same-id replaces IN PLACE, local-only appends.
  def test_load_merges_an_overlay_pair_with_local_precedence
    Dir.mktmpdir do |dir|
      project = File.join(dir, "project.yml")
      local = File.join(dir, "local.yml")
      File.write(project, <<~YAML)
        rules:
        - id: alpha
          sources: [src-a]
          code: sux
          facet: period
          tier: certain
          map: {"Ur III": "sux:ur3"}
        - id: beta
          sources: [src-b]
          code: akk
          facet: period
          tier: certain
          map: {"OB": "akk:ob"}
      YAML
      File.write(local, <<~YAML)
        rules:
        - id: beta
          sources: [src-b]
          code: akk
          facet: period
          tier: approximation
          map: {"OB": "akk:mb"}
        - id: gamma
          sources: [src-c]
          code: grc
          facet: genre
          tier: certain
          map: {"epic": "grc:ionic"}
      YAML
      rules = Nabu::LectRules.load([project, local])
      assert_equal %w[alpha beta gamma], rules.rules.map(&:id),
                   "same-id replaces in place; local-only appends"
      assert_equal "approximation", rules.rules.find { |r| r.id == "beta" }.tier,
                   "the local rule wins its id"
    end
  end

  def test_the_shipped_rules_file_loads_and_every_target_is_defined
    rules = Nabu::LectRules.load(RULES_PATH)
    refute_nil rules
    refute_empty rules.rules
    rules.validate!(registry) # raises on an undefined target — the drift guard
    rules.rules.each do |rule|
      assert_match(/\A[a-z0-9][a-z0-9-]*\z/, rule.id, "rule ids are journal basis slugs")
      assert_includes %w[certain approximation], rule.tier
      refute_empty rule.sources
      case rule.kind
      when "compose"
        refute_empty(rule.match_values || rule.match_prefix)
        refute_empty rule.variety
        refute_empty rule.onto
      when "dates"
        refute_nil rule.target
        assert_equal 2, rule.years.size
      else
        refute_empty rule.map
      end
    end
  end

  # Every Menotec treebank is a known manuscript, so the treebank rule maps
  # the adapter's whole fixed treebank list — a new treebank must be placed
  # deliberately, never fall through to bare non.
  def test_the_menotec_treebank_rule_places_every_treebank
    rule = akk_rules.find("menotec-treebank") || flunk("the shipped rules file must carry menotec-treebank")
    assert_equal %w[menotec], rule.sources
    assert_equal "non", rule.code
    assert_equal "treebank", rule.facet
    assert_equal Nabu::Adapters::Menotec::TREEBANKS.keys.sort, rule.map.keys.sort
    assert_equal "isl:old", rule.map.fetch("non-edda-regius-dep"), "the Codex Regius is Icelandic"
    assert_equal ["no:old"], rule.map.except("non-edda-regius-dep").values.uniq
  end

  # PCMEP's file-name period bands are the Helsinki sub-periods the enm
  # stages are defined by: every band the adapter mints (Pcmep::BANDS,
  # the site's own table) maps onto its parent period's stage — the a/b
  # halves stay metadata, never stages, and no band falls through.
  def test_the_pcmep_period_rule_stages_every_band_onto_its_helsinki_period
    rule = akk_rules.find("pcmep-period") || flunk("the shipped rules file must carry pcmep-period")
    assert_equal %w[pcmep], rule.sources
    assert_equal "enm", rule.code
    assert_equal "period", rule.facet
    assert_equal "certain", rule.tier
    assert_equal Nabu::Adapters::Pcmep::BANDS.keys.sort, rule.map.keys.sort
    assert_equal({ "M1" => "enm:m1", "M1a" => "enm:m1", "M1b" => "enm:m1", "M2" => "enm:m2",
                   "M2a" => "enm:m2", "M2b" => "enm:m2", "M3" => "enm:m3" }, rule.map)
  end

  # The pnm period rule: the AES slice vocabulary the adapter mints from
  # its dating sort codes, onto the same ruled egy stages as egy-aes-period.
  def test_the_pnm_period_rule_reuses_the_aes_slices_and_targets
    rule = akk_rules.find("egy-pnm-period") || flunk("the shipped rules file must carry egy-pnm-period")
    assert_equal %w[pnm], rule.sources
    assert_equal "period", rule.facet
    aes = akk_rules.find("egy-aes-period")
    assert_equal aes.map.except("tip-roman"), rule.map
  end

  def test_validate_names_the_rule_and_the_undefined_target
    rules = Nabu::LectRules.new(rules: [bad_rule])
    error = assert_raises(Nabu::Error) { rules.validate!(registry) }
    assert_match(/bad-rule/, error.message)
    assert_match(/akk:zzz/, error.message)
  end

  # -- census and apply against a seeded catalog -------------------------------

  def test_census_counts_matched_and_unmatched_values
    with_seeded_catalog do |catalog|
      report = akk_rules.census(akk_rules.find("akk-period"), catalog: catalog)
      assert_equal 2, report.matched.fetch(["Old Babylonian", "akk:ob"])
      assert_equal 1, report.matched.fetch(["Neo-Assyrian", "akk:na"])
      assert_equal({ "Middle Elamite" => 1 }, report.unmatched)
      assert_equal 3, report.assignable
    end
  end

  def test_census_ignores_other_sources_languages_and_facets
    with_seeded_catalog do |catalog|
      report = akk_rules.census(akk_rules.find("akk-period"), catalog: catalog)
      total = report.matched.values.sum + report.unmatched.values.sum
      assert_equal 4, total, "the sux row, the off-source row and the genre facet never census"
    end
  end

  def test_apply_writes_journal_rows_with_the_rule_basis_and_verbatim_note
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      outcome = akk_rules.apply!(akk_rules.find("akk-period"), catalog: catalog, journal: journal)
      assert_equal 3, outcome.assigned
      assert_equal 0, outcome.skipped
      row = journal[:lect_assignments].first(urn: "urn:t:cdli:na1")
      assert_equal %w[akk akk:na rule:akk-period], row.values_at(:code, :lect_id, :basis)
      assert_equal "Neo-Assyrian", row[:note], "the note is the verbatim facet value — the evidence"
      journal.disconnect
    end
  end

  def test_apply_never_overwrites_an_existing_assignment_and_reruns_supersede
    with_seeded_catalog do |catalog|
      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      Nabu::Store::LectJournal.assign!(journal, urn: "urn:t:cdli:ob1", code: "akk",
                                                lect_id: "akk:mb", basis: "owner", note: "hand ruling")
      rule = akk_rules.find("akk-period")

      outcome = akk_rules.apply!(rule, catalog: catalog, journal: journal)
      assert_equal 2, outcome.assigned
      assert_equal 1, outcome.skipped
      assert_equal "akk:mb", journal[:lect_assignments].first(urn: "urn:t:cdli:ob1")[:lect_id],
                   "an owner row is never overwritten by a rule"

      rerun = akk_rules.apply!(rule, catalog: catalog, journal: journal)
      assert_equal 2, rerun.assigned, "a re-run supersedes its own basis and re-mints — idempotent"
      assert_equal 3, journal[:lect_assignments].count
      journal.disconnect
    end
  end

  # The rea rules: a late text carrying a dialect gets goh:late composed
  # with its dialect, a text with no stage the dialect alone. The dialect
  # rule yields to the stage rule, so compiling it FIRST (one rule at a time,
  # out of file order) no longer leaves a dialect-only row on a late text.
  def test_the_rea_dialect_rule_never_takes_a_late_text_whatever_the_order
    rules = Nabu::LectRules.load(RULES_PATH)
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    rea = catalog[:sources].insert(slug: "rea", name: "ReA", adapter_class: "X", license_class: "attribution")
    { "urn:t:rea:late" => { "language_stage" => "spätahd.", "dialect" => "alem." },
      "urn:t:rea:plain" => { "language_stage" => "ahd.", "dialect" => "alem." } }.each do |urn, facets|
      doc = catalog[:documents].insert(source_id: rea, urn: urn, language: "goh", content_sha256: "x")
      facets.each { |facet, value| catalog[:document_facets].insert(document_id: doc, facet: facet, value: value) }
    end
    journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
    Nabu::Store::LectJournal.migrate!(journal)
    %w[goh-rea-dialect goh-rea-stage goh-rea-late-alem].each do |id|
      rules.apply!(rules.find(id), catalog: catalog, journal: journal)
    end
    lects = journal[:lect_assignments].to_h { |row| [row[:urn], row[:lect_id]] }
    assert_equal({ "urn:t:rea:late" => "goh:late/alem", "urn:t:rea:plain" => "goh/alem" }, lects)
    census = rules.census(rules.find("goh-rea-dialect"), catalog: catalog)
    assert_equal({ ["alem.", "goh/alem"] => 1 }, census.matched, "the late text is not the dialect rule's")
  ensure
    journal&.disconnect
    catalog&.disconnect
  end

  # -- the compose kind (P59-2: eBL akk/lit — a register onto a stage) --------

  def test_a_compose_rule_refines_onto_stage_rows_in_place
    with_compose_setup do |catalog, journal|
      outcome = compose_rules.apply!(compose_rule, catalog: catalog, journal: journal)
      assert_equal 2, outcome.assigned, "the na and nb rows compose"
      na = journal[:lect_assignments].first(urn: "urn:t:ebl:na1")
      assert_equal "akk:na/lit", na[:lect_id]
      assert_equal "rule:akk-period", na[:basis],
                   "composition refines the base rule's own row IN PLACE — its basis (and thus " \
                   "its supersede lifecycle) stays the base rule's; re-running the base rule " \
                   "un-composes, re-running compose re-refines"
      assert_match(/\+lit .rule:ebl-akk-lit./, na[:note], "the note carries the composition evidence")
      assert_equal "akk:nb/lit", journal[:lect_assignments].first(urn: "urn:t:ebl:nb1")[:lect_id]
    end
  end

  def test_a_compose_rule_never_touches_owner_rows_off_stage_rows_or_rowless_docs
    with_compose_setup do |catalog, journal|
      outcome = compose_rules.apply!(compose_rule, catalog: catalog, journal: journal)
      assert_equal "akk:nb", journal[:lect_assignments].first(urn: "urn:t:ebl:own1")[:lect_id],
                   "an owner row is a hand ruling — composition never rewrites it"
      assert_equal "akk:ob", journal[:lect_assignments].first(urn: "urn:t:ebl:ob1")[:lect_id],
                   "OB is not in the rule's onto list — the OB literary tail stays uncomposed"
      assert_nil journal[:lect_assignments].first(urn: "urn:t:ebl:bare1"),
                 "a stage-less CANONICAL doc gains nothing — there is no stage to refine"
      assert_equal 3, outcome.skipped, "owner + off-stage + rowless, all reported"
    end
  end

  def test_a_compose_rerun_is_idempotent
    with_compose_setup do |catalog, journal|
      compose_rules.apply!(compose_rule, catalog: catalog, journal: journal)
      rerun = compose_rules.apply!(compose_rule, catalog: catalog, journal: journal)
      assert_equal 0, rerun.assigned, "already-composed rows never re-compose"
      na = journal[:lect_assignments].first(urn: "urn:t:ebl:na1")
      assert_equal "akk:na/lit", na[:lect_id]
      assert_equal 1, na[:note].scan("+lit").size, "the note never accretes duplicates"
    end
  end

  def test_compose_census_buckets_by_current_journal_state
    with_compose_setup do |catalog, journal|
      report = compose_rules.census(compose_rule, catalog: catalog, journal: journal)
      assert_equal 2, report.assignable
      assert_equal 1, report.matched.fetch(["CANONICAL/Divination", "akk:na/lit"])
      assert_equal 1, report.matched.fetch(["CANONICAL", "akk:nb/lit"])
      assert_equal 3, report.unmatched.values.sum, "owner/off-stage/rowless report as unmatched"
    end
  end

  # A compose rule may name its labels exactly instead of by prefix: a
  # source whose compound labels BEGIN with a plain label ("Kentish: Ch 1197
  # … West Saxon/X: Ch 1533" beside "Kentish") needs the plain one alone.
  def test_a_compose_rule_with_match_values_takes_only_the_exact_labels
    with_compose_setup do |catalog, journal|
      exact = Nabu::LectRules::Rule.new(
        id: "ebl-akk-lit-exact", sources: compose_rule.sources, code: "akk", facet: compose_rule.facet,
        kind: "compose", match_values: ["CANONICAL"], variety: "lit", onto: compose_rule.onto, tier: "certain"
      )
      rules = Nabu::LectRules.new(rules: [exact])
      census = rules.census(exact, catalog: catalog, journal: journal)
      assert_equal [["CANONICAL", "akk:nb/lit"]], census.matched.keys
      outcome = rules.apply!(exact, catalog: catalog, journal: journal)
      assert_equal 1, outcome.assigned
      assert_equal "akk:nb/lit", journal[:lect_assignments].first(urn: "urn:t:ebl:nb1")[:lect_id]
      assert_equal "akk:na", journal[:lect_assignments].first(urn: "urn:t:ebl:na1")[:lect_id],
                   "CANONICAL/Divination only begins with the label — an exact rule leaves it"
    end
  end

  def test_compose_rule_targets_validate_against_the_registry
    bad = Nabu::LectRules.new(rules: [Nabu::LectRules::Rule.new(
      id: "bad-compose", sources: ["ebl"], code: "akk", facet: "genre",
      kind: "compose", match_prefix: "CANONICAL", variety: "zzz", onto: ["akk:na"], tier: "certain"
    )])
    error = assert_raises(Nabu::Error) { bad.validate!(registry) }
    assert_match(/bad-compose/, error.message)
    assert_match(%r{akk/zzz|akk:na/zzz}, error.message)
  end

  # P154: PPCHY's sources-page Dialect head refines each text's date-banded
  # yi stage onto the registry's West/East Yiddish varieties (the glaux
  # compose shape). The two-sided and the hedged heads stay unrefined.
  def test_the_ppchy_dialect_rules_compose_west_and_east_onto_the_yi_stages
    with_ppchy_setup do |catalog, journal|
      %w[ppchy-dialect-west ppchy-dialect-east].each do |id|
        rule = compose_rules.find(id) || flunk("the shipped rules file must carry #{id}")
        assert_equal %w[ppchy], rule.sources
        assert_equal "yi", rule.code
        assert_equal %w[yi:old yi:mid yi:mod], rule.onto
        compose_rules.apply!(rule, catalog: catalog, journal: journal)
      end
      lect = ->(urn) { journal[:lect_assignments].first(urn: urn)[:lect_id] }
      assert_equal "yi:old/west", lect.call("urn:nabu:ppchy:1478w-regensburg")
      assert_equal "yi:mid/east", lect.call("urn:nabu:ppchy:1600e-magid")
      assert_equal "yi:mod/east", lect.call("urn:nabu:ppchy:1910e-grine-felder")
      assert_equal "yi:mid", lect.call("urn:nabu:ppchy:court"),
                   "East and West Yiddish names no one variety — the stage stays unrefined"
      assert_equal "yi:mod", lect.call("urn:nabu:ppchy:timm"),
                   "a hedged 'Probably West Yiddish' is never the West claim"
    end
  end

  # The date-band rows PPCHY actually carries keep the override's ~latn
  # surface (yi:old~latn). The variety composes onto the STAGE, so it lands
  # inside the id grammar's slot — anchor:stage/variety~script — and the
  # surface rides on: yi:old/west~latn. Re-runs are no-ops; the census
  # names the composed id.
  def test_a_compose_rule_inserts_its_variety_before_the_script_surface
    with_ppchy_setup(surface: "~latn") do |catalog, journal|
      rules = %w[ppchy-dialect-west ppchy-dialect-east].map { |id| compose_rules.find(id) }
      census = compose_rules.census(rules.first, catalog: catalog, journal: journal)
      assert_equal 1, census.matched.fetch(["West Yiddish", "yi:old/west~latn"])
      rules.each { |rule| compose_rules.apply!(rule, catalog: catalog, journal: journal) }
      lect = ->(urn) { journal[:lect_assignments].first(urn: urn)[:lect_id] }
      assert_equal "yi:old/west~latn", lect.call("urn:nabu:ppchy:1478w-regensburg")
      assert_equal "yi:mid/east~latn", lect.call("urn:nabu:ppchy:1600e-magid")
      assert_equal "yi:mid~latn", lect.call("urn:nabu:ppchy:court")
      rerun = rules.sum { |rule| compose_rules.apply!(rule, catalog: catalog, journal: journal).assigned }
      assert_equal 0, rerun, "an already-composed surfaced row is done, never re-composed"
      assert registry.lect("yi:old/west~latn"),
             "the composed id is registry-valid"
    end
  end

  # Ganjoor dates every poem by its poet's life (the poets list), and the
  # date band stages every poet whose life sits inside one fa band. The
  # poet rule places only the residue whose WORKING life is unambiguous:
  # a broken record (saeeda), a life starting before the band but a
  # floruit inside it (hanzale, daye, varavini), and two 12th-c. poets who
  # outlive the 1200 edge by a year or two (zahir, zahiri). The straddling
  # poets (Attar, Nezami, …) and everyone else stay with the date band.
  GANJOOR_POETS = {
    "سعیدا" => "fa:cls",
    "حنظلهٔ بادغیسی" => "fa:early",
    "نجم‌الدین رازی" => "fa:cls",
    "سعدالدین وراوینی" => "fa:cls",
    "ظهیر فاریابی" => "fa:early",
    "ظهیری سمرقندی" => "fa:early"
  }.freeze

  def test_the_ganjoor_poet_rule_places_the_six_unambiguous_residue_poets
    rule = akk_rules.find("ganjoor-poet") || flunk("the shipped rules file must carry ganjoor-poet")
    assert_equal %w[ganjoor], rule.sources
    assert_equal "fas", rule.code
    assert_equal "author", rule.facet, "the facet_map projection of metadata poet"
    assert_equal GANJOOR_POETS, rule.map
    rule.map.each_value { |target| assert registry.lect(target), "#{target} is a registry stage" }
  end

  def test_the_ganjoor_poet_rule_leaves_uncovered_poets_to_the_date_band
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    ganjoor = catalog[:sources].insert(slug: "ganjoor", name: "Ganjoor", adapter_class: "X",
                                       license_class: "attribution")
    { "saeeda:1" => "سعیدا", "zahir:1" => "ظهیر فاریابی", "attar:1" => "عطار", "hafez:1" => "حافظ" }
      .each do |stem, poet|
        doc = catalog[:documents].insert(source_id: ganjoor, urn: "urn:nabu:ganjoor:#{stem}", language: "fas",
                                         content_sha256: "x")
        catalog[:document_facets].insert(document_id: doc, facet: "author", value: poet)
      end
    rule = akk_rules.find("ganjoor-poet") || flunk("the shipped rules file must carry ganjoor-poet")
    report = akk_rules.census(rule, catalog: catalog)
    assert_equal({ %w[سعیدا fa:cls] => 1, ["ظهیر فاریابی", "fa:early"] => 1 }, report.matched)
    assert_equal({ "عطار" => 1, "حافظ" => 1 }, report.unmatched,
                 "a band-crossing poet (Attar) and a date-banded one (Hafez) are never ruled here")
  ensure
    catalog&.disconnect
  end

  # -- the dates kind: a document's own date places it on a node ---------------

  # A dates rule reads the document's own upstream date (the same closed
  # hull date-band inference reads: no silver estimate, no edition-class
  # print year) and stages every document whose interval sits inside the
  # rule's years onto the target. Open, undated and straddling documents
  # stay bare; other codes and other sources never census.
  def test_a_dates_rule_stages_documents_dated_inside_its_years
    with_dated_setup do |catalog|
      rules = Nabu::LectRules.new(rules: [dates_rule])
      census = rules.census(dates_rule, catalog: catalog)
      assert_equal({ ["dated 1100–1700", "axm"] => 3 }, census.matched)
      assert_equal({ "dated outside 1100–1700" => 2, "open interval" => 1 }, census.unmatched)

      journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
      Nabu::Store::LectJournal.migrate!(journal)
      outcome = rules.apply!(dates_rule, catalog: catalog, journal: journal)
      assert_equal 3, outcome.assigned
      rows = journal[:lect_assignments].order(:urn).all
      assert_equal(%w[urn:t:calfa:1215 urn:t:calfa:1450 urn:t:calfa:1650], rows.map { |row| row[:urn] })
      row = rows.first
      assert_equal %w[xcl axm rule:calfa-test-middle], row.values_at(:code, :lect_id, :basis)
      assert_equal "dated 1215..1215", row[:note], "the note transcribes the document's own date"
      assert_equal "dated 1450..1460", rows[1][:note]

      rerun = rules.apply!(dates_rule, catalog: catalog, journal: journal)
      assert_equal 3, rerun.assigned, "a re-run supersedes its own basis — idempotent"
      assert_equal 3, journal[:lect_assignments].count
      journal.disconnect
    end
  end

  def test_a_dates_rule_must_sit_inside_its_targets_registry_band
    assert_equal [1100, 1700], registry.lect("axm").band, "the registry's Middle Armenian band"
    Nabu::LectRules.new(rules: [dates_rule]).validate!(registry)
    wide = dates_rule.with(years: [1000, 1700])
    error = assert_raises(Nabu::Error) { Nabu::LectRules.new(rules: [wide]).validate!(registry) }
    assert_match(/calfa-test-middle/, error.message)
    assert_match(/band/, error.message)
  end

  # The shipped Armenian rule: Calfa's inscriptions file under Classical
  # Armenian; the notices dated inside Middle Armenian's band stage onto it.
  def test_the_calfa_rule_stages_dated_notices_onto_middle_armenian_by_its_band
    rule = akk_rules.find("calfa-middle-armenian") || flunk("the shipped rules file must carry calfa-middle-armenian")
    assert_equal "dates", rule.kind
    assert_equal %w[calfa-inscriptions], rule.sources
    assert_equal "xcl", rule.code
    assert_equal "axm", rule.target
    assert_equal registry.lect("axm").band, rule.years, "the window is the registry's band"
  end

  # The Caṅkam works staged work by work onto Old Tamil: TAMILEX's own work
  # facet (romanized, so the stage keeps the ~latn surface) and Project
  # Madurai's works-list titles (Tamil script). The anthologies and the
  # Pattuppāṭṭu are certain; the late anthologies, the Kuṟaḷ and the
  # Tolkāppiyam ride approximation. Works whose period is contested or
  # past the band — the twin epics, the Tirumurukāṟṟuppaṭai, the
  # Peruṅkatai, the devotional canons, the medieval grammars — and the
  # commentary-borne Collatikāram are never mapped.
  TAMIL_RULES = {
    "tamilex-cankam-old-tamil" => ["tamilex", "tam-Latn", "ta:old~latn", "certain"],
    "tamilex-classics-old-tamil" => ["tamilex", "tam-Latn", "ta:old~latn", "approximation"],
    "madurai-cankam-old-tamil" => ["madurai", "tam", "ta:old", "certain"],
    "madurai-classics-old-tamil" => ["madurai", "tam", "ta:old", "approximation"]
  }.freeze
  TAMIL_NEVER = /Cilap|Maṇimēkalai|Tirumurukāṟṟuppaṭai|Peruṅkatai|Collatikāram|Naṉṉ|Tiruvāymoḻi|
                 சிலப்பதிகாரம்|மணிமேகலை|திருமுருகாற்றுப்படை|உரை/x

  def test_the_tamil_rules_stage_the_settled_works_onto_old_tamil
    TAMIL_RULES.each do |id, (source, code, target, tier)|
      rule = akk_rules.find(id) || flunk("the shipped rules file must carry #{id}")
      assert_equal [[source], code, "work", tier], [rule.sources, rule.code, rule.facet, rule.tier], id
      assert_equal [target], rule.map.values.uniq, "#{id} stages onto #{target} only"
      rule.map.each_key { |work| refute_match TAMIL_NEVER, work, "#{id} must not stage #{work}" }
    end
    cankam = akk_rules.find("tamilex-cankam-old-tamil").map.keys
    %w[Kuṟuntokai Naṟṟiṇai Akanāṉūṟu Puṟanāṉūṟu Aiṅkuṟunūṟu Patiṟṟuppattu].each { |work| assert_includes cankam, work }
    classics = akk_rules.find("tamilex-classics-old-tamil").map.keys
    ["Tirukkuṟaḷ", "Tolkāppiyam Eḻuttatikāram", "Kalittokai", "Paripāṭal"].each do |work|
      assert_includes classics, work
    end
    assert_includes akk_rules.find("madurai-cankam-old-tamil").map.keys, "புறநானூறு"
    assert_includes akk_rules.find("madurai-classics-old-tamil").map.keys, "திருக்குறள்"
  end

  # The Sefaria Talmud split by shelf: the Babylonian tractates stay on
  # Middle Aramaic, the Jerusalem Talmud takes Jewish Palestinian Aramaic
  # (the registry's arc:late note names it as jpa's corpus); the subshelf
  # rule keeps the Targums only, the Palestinian (Jerusalem) Targum on jpa.
  # Both rules must run in file order — subshelf first — so the re-cut
  # subshelf rule hands its old Talmud rows over to the shelf rule.
  def test_the_sefaria_talmud_rule_splits_bavli_from_yerushalmi
    talmud = akk_rules.find("sefaria-arc-talmud") || flunk("the shipped rules file must carry sefaria-arc-talmud")
    assert_equal [%w[sefaria], "arc", "shelf"], [talmud.sources, talmud.code, talmud.facet]
    assert_equal({ "bavli" => "arc:mid", "bavli-minor" => "arc:mid", "yerushalmi" => "jpa" }, talmud.map)
    subshelf = akk_rules.find("sefaria-arc-subshelf")
    assert_equal({ "onkelos" => "arc:mid/jud", "targum-jonathan" => "arc:mid/jud",
                   "targum-jerusalem" => "jpa", "aramaic-targum" => "arc:mid/jud" }, subshelf.map)
    ids = akk_rules.rules.map(&:id)
    assert_operator ids.index("sefaria-arc-subshelf"), :<, ids.index("sefaria-arc-talmud")
  end

  # The Uppsala Middle Turkic database files every Karaim Bible text as
  # Middle Karaim and names its variety on the manuscript's own page; the
  # rule transcribes that label onto the stage and the variety at once.
  # A document in another language (the Khwarezmian zkh texts) never
  # censuses, whatever its facet.
  def test_the_middle_turkic_rule_stages_each_karaim_text_with_its_variety
    rule = akk_rules.find("middle-turkic-karaim-variety") ||
           flunk("the shipped rules file must carry middle-turkic-karaim-variety")
    assert_equal [%w[middle-turkic], "kdr", "dialect", "certain"], [rule.sources, rule.code, rule.facet, rule.tier]
    assert_equal({ "Eastern Karaim" => "kdr:mid/east", "North-Western Karaim" => "kdr:mid/nw",
                   "South-Western Karaim" => "kdr:mid/sw" }, rule.map)
    rule.map.each_value { |id| assert registry.lect(id), "#{id} is registry-valid" }
    with_middle_turkic_setup do |catalog|
      census = akk_rules.census(rule, catalog: catalog)
      assert_equal({ ["Eastern Karaim", "kdr:mid/east"] => 1, ["North-Western Karaim", "kdr:mid/nw"] => 1,
                     ["South-Western Karaim", "kdr:mid/sw"] => 1 }, census.matched)
      assert_empty census.unmatched, "the zkh text is not a candidate of a kdr rule"
    end
  end

  def with_middle_turkic_setup
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    source = catalog[:sources].insert(slug: "middle-turkic", name: "MT", adapter_class: "X",
                                      license_class: "attribution")
    { "JSul.III.02" => ["kdr", "Eastern Karaim"], "ADub.III.73" => ["kdr", "North-Western Karaim"],
      "JSul.III.65" => ["kdr", "South-Western Karaim"], "K1057" => ["zkh", "Khwarezmian Turkic"] }
      .each do |stem, (language, label)|
        doc = catalog[:documents].insert(source_id: source, urn: "urn:nabu:middle-turkic:#{stem}",
                                         language: language, content_sha256: "x")
        catalog[:document_facets].insert(document_id: doc, facet: "dialect", value: label)
      end
    yield catalog
  ensure
    catalog&.disconnect
  end

  # Works staged onto Middle Tamil [700, 1600], work by work: the medieval
  # grammars and lexicon, and the 8th–9th-century Āḻvār hymns. The first
  # three Āḻvārs' Antātis and Tirumaḻicai's works (on the band's opening
  # seam), Kāraikkāl Ammaiyār, the epics and the Peruṅkatai stay out.
  MIDDLE_TAMIL_NEVER = /Mutaṟṟiruvantāti|Iraṇṭān|Mūṉṟān|Tiruccantaviruttam|Nāṉmukaṉ|Aṟputat|
                        Tiruviraṭṭaimaṇimālai|Tiruvalaṅkāṭṭu|Cilap|Peruṅkatai|Kuṟaḷ|Tolkāppiyam/x

  def test_the_middle_tamil_rules_stage_the_post_700_works
    { "tamilex-middle-tamil" => ["tamilex", "tam-Latn", "ta:mid~latn", "certain"],
      "tamilex-alvar-middle-tamil" => ["tamilex", "tam-Latn", "ta:mid~latn", "approximation"],
      "madurai-middle-tamil" => ["madurai", "tam", "ta:mid", "certain"] }.each do |id, (source, code, target, tier)|
      rule = akk_rules.find(id) || flunk("the shipped rules file must carry #{id}")
      assert_equal [[source], code, "work", tier], [rule.sources, rule.code, rule.facet, rule.tier], id
      assert_equal [target], rule.map.values.uniq, id
      rule.map.each_key { |work| refute_match MIDDLE_TAMIL_NEVER, work, "#{id} must not stage #{work}" }
    end
    assert_includes akk_rules.find("tamilex-middle-tamil").map.keys, "Naṉṉūl Collatikāram"
    assert_includes akk_rules.find("tamilex-alvar-middle-tamil").map.keys, "Tiruvāymoḻi"
    assert_includes akk_rules.find("madurai-middle-tamil").map.keys, "நன்னூல்"
  end

  # The Prakrit kāvya and gāhā editions onto Māhārāṣṭrī, the Jain narrative
  # and canon-commentary works onto Jain Māhārāṣṭrī — the per-work claim the
  # registry's pmh note names for prakrit-texts and GRETIL. Svayambhū's
  # Apabhraṃśa epic, the lexica and the metrical handbook are never mapped.
  def test_the_prakrit_rules_stage_maharastri_work_by_work
    targets = %w[pmh~latn pmh/jain~latn]
    %w[prakrit-texts-maharastri prakrit-texts-maharastri-gaha prakrit-texts-jain-maharastri
       prakrit-texts-jain-canon gretil-legacy-maharastri].each do |id|
      rule = akk_rules.find(id) || flunk("the shipped rules file must carry #{id}")
      assert_equal %w[pra-Latn work], [rule.code, rule.facet], id
      rule.map.each_value { |lect| assert_includes targets, lect, id }
      rule.map.each_key { |work| refute_match(/spaucaru|Dēśī|Pāiya|Prākr̥tapaiṅgalam/, work, id) }
    end
    assert_equal "pmh~latn", akk_rules.find("prakrit-texts-maharastri").map.fetch("Sattasaī")
    assert_equal "pmh/jain~latn", akk_rules.find("prakrit-texts-jain-maharastri").map.fetch("Paümacariyaṁ")
    assert_equal({ "halsatsu" => "pmh~latn", "hadhut_u" => "pmh/jain~latn" },
                 akk_rules.find("gretil-legacy-maharastri").map)
  end

  # The dated documents a code's own anchor cannot reach by inference:
  # Georgian stones inside Old Georgian's band (oge is a sister anchor of
  # ka, not a stage) and BFM texts composed after Old French's close.
  def test_the_dates_rules_for_old_georgian_and_middle_french_sit_inside_their_bands
    { "georgian-old-georgian" => [%w[iip], "kat", "oge"],
      "bfm-middle-french" => [%w[bfm], "fro", "frm"] }.each do |id, (sources, code, target)|
      rule = akk_rules.find(id) || flunk("the shipped rules file must carry #{id}")
      assert_equal ["dates", sources, code, target], [rule.kind, rule.sources, rule.code, rule.target], id
    end
    assert_equal registry.lect("oge").band, akk_rules.find("georgian-old-georgian").years
    assert_equal [1331, 1600], akk_rules.find("bfm-middle-french").years,
                 "a text dated on the 1330 seam stays Old French"
  end

  # The Saga Corpus's sagas composed before Old Icelandic's close (1350)
  # take isl:old work by work; the post-classical sagas and þættir (the
  # 14th–15th-century Bárðar, Fljótsdæla, Víglundar, Króka-Refs …) and
  # the mixed þættir collection stay bare isl.
  def test_the_saga_corpus_rule_stages_the_classical_sagas_onto_old_icelandic
    rule = akk_rules.find("saga-corpus-old-icelandic") ||
           flunk("the shipped rules file must carry saga-corpus-old-icelandic")
    assert_equal [%w[saga-corpus], "isl", "work", "approximation"], [rule.sources, rule.code, rule.facet, rule.tier]
    assert_equal ["isl:old"], rule.map.values.uniq
    ["Brennu-Njáls saga", "Egils saga Skalla-Grímssonar", "Laxdæla saga", "Heimskringla"].each do |work|
      assert_includes rule.map.keys, work
    end
    rule.map.each_key do |work|
      refute_match(/Bárðar|Fljótsdæla|Víglundar|Króka-Refs|Gunnars saga|Jökuls|Íslendinga þættir/, work)
    end
  end

  def test_the_memo_rule_puts_the_norwegian_authored_novels_on_dano_norwegian
    rule = akk_rules.find("memo-norwegian-authors") || flunk("the shipped rules file must carry memo-norwegian-authors")
    assert_equal [%w[memo], "da", "author_nationality", "approximation"],
                 [rule.sources, rule.code, rule.facet, rule.tier]
    assert_equal({ "Norwegian" => "nb:dano" }, rule.map)
  end

  private

  def dates_rule
    Nabu::LectRules::Rule.new(id: "calfa-test-middle", sources: ["calfa-inscriptions"], code: "xcl",
                              facet: nil, kind: "dates", target: "axm", years: [1100, 1700],
                              tier: "approximation")
  end

  # calfa-inscriptions xcl notices: three inside 1100–1700 (a year, a
  # decade, a 17th-c. year), two outside (950; one straddling 1700), one
  # open, one undated; an edition-class print year and a silver estimate
  # inside the window never count; a rus line and an off-source xcl doc
  # never census.
  def with_dated_setup
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    calfa = catalog[:sources].insert(slug: "calfa-inscriptions", name: "Calfa", adapter_class: "X",
                                     license_class: "attribution")
    other = catalog[:sources].insert(slug: "other", name: "Other", adapter_class: "X", license_class: "open")
    seed = lambda do |source_id, stem, language, axes|
      doc = catalog[:documents].insert(source_id: source_id, urn: "urn:t:#{stem}", language: language,
                                       content_sha256: "x")
      axes.each do |not_before, not_after, extra|
        catalog[:document_axes].insert({ document_id: doc, not_before: not_before, not_after: not_after,
                                         axis_source: "test" }.merge(extra || {}))
      end
    end
    seed.call(calfa, "calfa:1215", "xcl", [[1215, 1215]])
    seed.call(calfa, "calfa:1450", "xcl", [[1450, 1460]])
    seed.call(calfa, "calfa:1650", "xcl", [[1650, 1650]])
    seed.call(calfa, "calfa:950", "xcl", [[950, 950]])
    seed.call(calfa, "calfa:straddle", "xcl", [[1690, 1720]])
    seed.call(calfa, "calfa:open", "xcl", [[1300, nil]])
    seed.call(calfa, "calfa:undated", "xcl", [])
    seed.call(calfa, "calfa:print", "xcl", [[1300, 1300, { date_class: "edition" }]])
    seed.call(calfa, "calfa:silver", "xcl",
              [[1300, 1300, { axis_source: Nabu::Store::SilverDates::AXIS_SOURCE }]])
    seed.call(calfa, "calfa:rus", "rus", [[1300, 1300]])
    seed.call(other, "other:1300", "xcl", [[1300, 1300]])
    yield catalog
  ensure
    catalog&.disconnect
  end

  # ppchy docs carrying the facet_map's dialect projection, each with the
  # date-band stage row the inference would mint.
  def with_ppchy_setup(surface: "")
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    ppchy = catalog[:sources].insert(slug: "ppchy", name: "PPCHY", adapter_class: "X", license_class: "nc")
    journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
    Nabu::Store::LectJournal.migrate!(journal)
    {
      "1478w-regensburg" => ["West Yiddish", "yi:old"], "1600e-magid" => ["East Yiddish", "yi:mid"],
      "1910e-grine-felder" => ["East Yiddish", "yi:mod"], "court" => ["East and West Yiddish", "yi:mid"],
      "timm" => ["Probably West Yiddish (Erika Timm, pers. comm.)", "yi:mod"]
    }.each do |stem, (dialect, stage)|
      urn = "urn:nabu:ppchy:#{stem}"
      doc = catalog[:documents].insert(source_id: ppchy, urn: urn, language: "yi", content_sha256: "x")
      catalog[:document_facets].insert(document_id: doc, facet: "dialect", value: dialect)
      Nabu::Store::LectJournal.assign!(journal, urn: urn, code: "yi", lect_id: "#{stage}#{surface}",
                                                basis: "rule:date-band", note: "seed")
    end
    yield catalog, journal
  ensure
    journal&.disconnect
    catalog&.disconnect
  end

  def akk_rules
    @akk_rules ||= Nabu::LectRules.load(RULES_PATH)
  end

  def compose_rule
    compose_rules.find("ebl-akk-lit") || flunk("the shipped rules file must carry ebl-akk-lit")
  end

  def compose_rules
    @compose_rules ||= Nabu::LectRules.load(RULES_PATH)
  end

  # ebl docs: one NA-staged CANONICAL (composes), one NB-staged CANONICAL
  # (composes), one OB-staged (onto excludes it), one owner-ruled NB (hand
  # rulings untouchable), one stage-less CANONICAL, one ARCHIVAL red
  # herring (prefix never matches).
  def with_compose_setup
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    ebl = catalog[:sources].insert(slug: "ebl", name: "eBL", adapter_class: "X", license_class: "open")
    seed = lambda do |urn, value|
      doc = catalog[:documents].insert(source_id: ebl, urn: urn, language: "akk", content_sha256: "x")
      catalog[:document_facets].insert(document_id: doc, facet: "genre", value: value)
    end
    seed.call("urn:t:ebl:na1", "CANONICAL/Divination")
    seed.call("urn:t:ebl:nb1", "CANONICAL")
    seed.call("urn:t:ebl:ob1", "CANONICAL/Literature")
    seed.call("urn:t:ebl:own1", "CANONICAL/Magic")
    seed.call("urn:t:ebl:bare1", "CANONICAL")
    seed.call("urn:t:ebl:arch1", "ARCHIVAL/Letter")

    journal = Nabu::Store::LectJournal.connect("sqlite::memory:")
    Nabu::Store::LectJournal.migrate!(journal)
    assign = lambda do |urn, lect_id, basis|
      Nabu::Store::LectJournal.assign!(journal, urn: urn, code: "akk", lect_id: lect_id,
                                                basis: basis, note: "seed")
    end
    assign.call("urn:t:ebl:na1", "akk:na", "rule:akk-period")
    assign.call("urn:t:ebl:nb1", "akk:nb", "rule:date-band")
    assign.call("urn:t:ebl:ob1", "akk:ob", "rule:akk-period")
    assign.call("urn:t:ebl:own1", "akk:nb", "owner")
    yield catalog, journal
  ensure
    journal&.disconnect
    catalog&.disconnect
  end

  def bad_rule
    Nabu::LectRules::Rule.new(id: "bad-rule", sources: ["x"], code: "akk", facet: "period",
                              map: { "Old Babylonian" => "akk:zzz" }, tier: "certain", note: nil)
  end

  # An in-memory catalog: cdli with three matching akk docs (two OB — one
  # with the parenthetical+? decoration — and one NA), one unmatchable
  # (Middle Elamite), one sux row, one genre-facet red herring, and an
  # off-source akk row that must never census.
  def with_seeded_catalog
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    cdli = catalog[:sources].insert(slug: "cdli", name: "CDLI", adapter_class: "X", license_class: "attribution")
    other = catalog[:sources].insert(slug: "other", name: "Other", adapter_class: "X", license_class: "open")
    seed = lambda do |source_id, urn, language, facet, value|
      doc = catalog[:documents].insert(source_id: source_id, urn: urn, language: language, content_sha256: "x")
      catalog[:document_facets].insert(document_id: doc, facet: facet, value: value)
    end
    seed.call(cdli, "urn:t:cdli:ob1", "akk", "period", "Old Babylonian (ca. 1900-1600 BC)")
    seed.call(cdli, "urn:t:cdli:ob2", "akk", "period", "Old Babylonian (ca. 1900-1600 BC) ?")
    seed.call(cdli, "urn:t:cdli:na1", "akk", "period", "Neo-Assyrian")
    seed.call(cdli, "urn:t:cdli:me1", "akk", "period", "Middle Elamite (ca. 1300-1000 BC)")
    seed.call(cdli, "urn:t:cdli:sux1", "sux", "period", "Ur III (ca. 2100-2000 BC)")
    seed.call(cdli, "urn:t:cdli:gen1", "akk", "genre", "Old Babylonian")
    seed.call(other, "urn:t:other:ob9", "akk", "period", "Old Babylonian")
    yield catalog
  ensure
    catalog&.disconnect
  end
end
