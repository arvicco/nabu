# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/lect_ladders"

# The ladder audit: every language the lect registry holds, read against
# the historic stages an outside list names for it (Glottolog's languoid
# tree, ISO 639-3's historical class, a declared table for what neither
# carries). The rig is a real Glottolog excerpt (test/fixtures/glottolog,
# trimmed from the 5.4 languoid table), a small registry in lects.yml's own
# shape and a declared table in config/lect_ladders.yml's shape.
class LectLaddersTest < Minitest::Test
  include StoreTestDB

  FIXTURE = File.expand_path("../fixtures/glottolog/languoid.csv", __dir__)
  REPO = File.expand_path("../..", __dir__)

  ANCHORS = YAML.safe_load(<<~YAML)
    cel: {name: Celtic, kind: family, stages: {pro: {name: Proto-Celtic, mode: reconstructed, ord: 5}}}
    gmw: {name: West Germanic, kind: family, stages: {pro: {name: Proto-West-Germanic, mode: reconstructed, ord: 5}}}
    sit: {name: Sino-Tibetan, kind: family}
    pgl: {name: Primitive Irish, parent: "cel:pro"}
    sga: {name: Old Irish, band: [null, 900], parent: pgl}
    mga: {name: Middle Irish, band: [900, 1200], parent: sga}
    ga: {name: Irish, parent: mga}
    gd: {name: Scottish Gaelic, parent: mga, glottocode: scot1245}
    gv: {name: Manx, parent: mga, glottocode: manx1243}
    ang: {name: Old English, glottocode: olde1238, band: [450, 1100], parent: "gmw:pro"}
    enm: {name: Middle English, band: [1100, 1500], parent: ang}
    en: {name: English, parent: enm, stages: {early: {name: Early Modern English, band: [1500, 1700], ord: 10}}}
    okz: {name: Old Khmer, parent: aav}
    khm: {name: Khmer, parent: xhm}
    nwc: {name: Classical Newari, parent: sit}
    new: {name: Newar, parent: nwc}
    rif: {name: Tarifit}
    ota: {name: Ottoman Turkish}
    ecr: {name: Eteocretan}
    grc: {name: Ancient Greek, glottocode: anci1242, stages: {byz: {name: Byzantine Greek, band: [330, 1453], ord: 40}}}
    el: {name: Modern Greek, parent: grc}
  YAML

  CODEMAP = { "gle" => "ga", "gla" => "gd", "glv" => "gv", "eng" => "en", "ell" => "el", "gkm" => "grc:byz" }.freeze

  DECLARED = YAML.safe_load(<<~YAML)
    stages:
      - name: Classical Gaelic
        iso: ghc
        glottocode: hibe1235
        of: [ga, gd, gv]
        basis: "the common literary norm of Ireland and Scotland, c. 1200-1700"
      - name: Classical Newar
        iso: nwc
        of: [new]
        basis: "ISO 639-3 nwc"
      - name: Middle Newar
        iso: nwx
        of: [new]
        basis: "ISO 639-3 nwx"
      - name: Middle Ottoman
        of: [ota]
        basis: "Kerslake's periodization, 16th-18th c."
    not_stages:
      east2803: "a region (the Middle Atlas), not a period"
    same_as:
      medi1251: "grc:byz"
  YAML

  def setup
    @tree = Nabu::Ops::LectLadders::Tree.read(FIXTURE)
  end

  def audit(held: {}, iso_historical: Set.new, declared: DECLARED)
    Nabu::Ops::LectLadders.new(
      anchors: ANCHORS, codemap: CODEMAP, tree: @tree,
      declared: Nabu::Ops::LectLadders::Declared.from_hash(declared),
      iso_historical: iso_historical, held: held
    ).run
  end

  def missing_by_name(report)
    report.missing.to_h { |row| [row.stage.name, row] }
  end

  # -- the outside list ------------------------------------------------------

  def test_tree_reads_glottologs_own_columns
    irish = @tree["iris1253"]

    assert_equal "Irish", irish.name
    assert_equal "language", irish.level
    assert_equal "gle", irish.iso
    assert_equal "mode1265", irish.parent
    assert_equal %w[hibe1235 oldi1245 goid1240], @tree.ancestors("hibe1235").first(3)
    assert_equal "indo1319", @tree.ancestors("hibe1235").last
    assert_equal ["oldi1245"], @tree.by_iso("sga").map(&:id)
  end

  def test_stage_name_words_mark_a_historic_languoid
    assert Nabu::Ops::LectLadders.stage_name?("Archaic Irish (7th century)")
    assert Nabu::Ops::LectLadders.stage_name?("Middle Khmer")
    assert Nabu::Ops::LectLadders.stage_name?("Old English (ca. 450-1100)")
    refute Nabu::Ops::LectLadders.stage_name?("Hiberno-Scottish Gaelic")
    refute Nabu::Ops::LectLadders.stage_name?("Irish")
  end

  def test_iso_historical_reads_the_h_class_from_the_iso_table
    Dir.mktmpdir do |dir|
      path = File.join(dir, "iso-639-3.tab")
      rows = [%w[Id Part2b Part2t Part1 Scope Language_Type Ref_Name Comment],
              ["ghc", "", "", "", "I", "H", "Hiberno-Scottish Gaelic", ""],
              %w[gle gle gle ga I L Irish] + [""]]
      File.write(path, "#{rows.map { |row| row.join("\t") }.join("\n")}\n")

      assert_equal Set["ghc"], Nabu::Ops::LectLadders.iso_historical(path)
    end
    assert_empty Nabu::Ops::LectLadders.iso_historical(File.join(REPO, "no-such.tab"))
  end

  # -- the audit ---------------------------------------------------------------

  def test_glottologs_stage_dialects_of_early_irish_are_missing_rungs_of_the_goidelic_ladder
    rows = missing_by_name(audit)
    archaic = rows.fetch("Archaic Irish (7th century)")

    assert_equal "arch1247", archaic.stage.glottocode
    assert_equal %w[ga gd gv mga pgl sga], archaic.languages
    assert_equal "Indo-European", archaic.family
    assert rows.key?("Early Goidelic (to 4th century)")
    refute rows.key?("Old Irish (8-9th century)"), "the registry's sga is Old Irish by name"
    refute rows.key?("Middle Irish (10-12th century)"), "mga maps by ISO code"
    refute rows.key?("Primitive Irish (4-6th century)")
  end

  def test_a_stage_seen_by_glottolog_and_declared_is_one_row_with_both_bases
    khmer = YAML.safe_load(<<~YAML)
      stages:
        - name: Middle Khmer
          iso: xhm
          glottocode: midd1376
          of: [khm]
          basis: "ISO 639-3 xhm"
    YAML
    rows = audit(declared: khmer, iso_historical: Set["xhm"]).missing.select { |row| row.languages == %w[khm] }

    assert_equal 1, rows.size
    assert_equal %w[declared glottolog iso-h], rows.first.stage.bases
    assert_equal "midd1376", rows.first.stage.glottocode
  end

  def test_the_iso_class_corroborates_but_never_adds_a_stage
    without = audit.missing.select { |row| row.stage.glottocode == "hibe1235" }
    with = audit(iso_historical: Set["ghc"]).missing.select { |row| row.stage.glottocode == "hibe1235" }

    assert_equal([%w[declared]], without.map { |row| row.stage.bases })
    assert_equal([%w[declared iso-h]], with.map { |row| row.stage.bases })
    assert_equal [%w[ga gd gv]], with.map(&:languages),
                 "its name carries no period word: only the declaration places it"
  end

  def test_the_english_ladder_is_whole
    english = audit.missing.select { |row| row.languages.intersect?(%w[en enm ang]) }

    assert_empty english, "ang, enm, en are minted; Early Modern English is a stage of en"
  end

  def test_a_sibling_stage_under_the_parent_group_and_a_stage_dialect_are_both_seen
    rows = missing_by_name(audit)

    assert_equal %w[khm], rows.fetch("Middle Khmer").languages
    refute rows.key?("Old Khmer"), "okz is minted by its ISO code"
  end

  def test_an_iso_historical_sibling_is_a_sister_language_not_a_rung
    rows = missing_by_name(audit(iso_historical: Set["ghc", "sco"]))

    refute(rows.values.any? { |row| row.stage.glottocode == "scot1243" }, "Scots sits beside the English line")
  end

  def test_a_language_hung_on_a_pseudo_family_root_is_not_grouped_with_its_siblings
    rows = audit.missing.select { |row| row.languages.include?("ecr") }

    assert_empty rows, "Ancient Ligurian is another Unclassifiable language, not a stage of Eteocretan"
  end

  def test_declared_stages_cover_what_no_code_list_carries
    rows = missing_by_name(audit)

    assert_equal %w[new], rows.fetch("Middle Newar").languages
    refute rows.key?("Classical Newar"), "nwc is a registry anchor"
    assert_equal ["(outside Glottolog)"], [rows.fetch("Middle Ottoman").family]
  end

  def test_not_stages_drop_a_regional_name_that_reads_like_a_period
    refute(audit.missing.any? { |row| row.stage.glottocode == "east2803" })
    with_it = audit(declared: DECLARED.merge("not_stages" => {}))

    assert(with_it.missing.any? { |row| row.stage.glottocode == "east2803" })
  end

  def test_same_as_names_a_stage_the_registry_mints_under_another_name
    refute(audit.missing.any? { |row| row.stage.glottocode == "medi1251" })
    without = audit(declared: DECLARED.merge("same_as" => {}))

    assert_equal [%w[el]], without.missing.select { |row| row.stage.glottocode == "medi1251" }.map(&:languages)
    unminted = audit(declared: DECLARED.merge("same_as" => { "medi1251" => "grc:med" }))

    assert(unminted.missing.any? { |row| row.stage.glottocode == "medi1251" }, "an unminted target counts for nothing")
  end

  def test_held_languages_fail_and_others_are_notes
    report = audit(held: { "gd" => 10_198, "new" => 977 })
    failing = report.findings.map { |row| row.stage.name }

    assert_includes failing, "Archaic Irish (7th century)"
    assert_includes failing, "Middle Newar"
    refute_includes failing, "Middle Khmer"
    assert_includes report.notes.map { |row| row.stage.name }, "Middle Khmer"
    assert_equal %w[gd], missing_by_name(report).fetch("Archaic Irish (7th century)").held
    assert_equal %w[new], missing_by_name(report).fetch("Middle Newar").held
  end

  def test_languages_outside_the_extract_are_listed_and_families_are_not_audited
    report = audit

    assert_includes report.unseen, "ota"
    refute_includes report.unseen, "new"
    refute_includes report.languages, "cel"
    assert_includes report.languages, "nwc"
  end

  def test_render_groups_by_family_and_counts
    report = audit(held: { "gd" => 1 })
    text = Nabu::Ops::LectLadders.render(report, date: Date.new(2026, 12, 23))

    assert_match(/^languages audited: 18/, text)
    assert_match(/^## Indo-European$/, text)
    assert_match(/^  FAIL  Archaic Irish \(7th century\) \[arch1247\] — ladder of ga, gd, gv, mga, pgl, sga; held: gd/,
                 text)
    assert_match(/^  note  Middle Khmer \[midd1376 · xhm\] — ladder of khm/, text)
    assert_match(/^## \(outside Glottolog\)$/, text)
    newar = report.missing.find { |row| row.stage.name == "Middle Newar" }

    assert_equal "Middle Newar [nwx] — ladder of new (declared)",
                 Nabu::Ops::LectLadders.render_row(newar, status: false)
  end

  # -- held text from the catalog ---------------------------------------------

  def test_held_anchors_resolve_catalog_codes_through_the_registry
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "eebo-tcp", name: "eebo", adapter_class: "TestAdapter",
                                        license_class: "open")
    catalog[:source_stats_languages].insert(source_id: source.id, language: "gla", documents: 3, passages: 10_198)
    catalog[:source_stats_languages].insert(source_id: source.id, language: "en", documents: 9, passages: 500)
    catalog[:source_stats_languages].insert(source_id: source.id, language: "san-Latn", documents: 1, passages: 7)
    lects = Nabu::Lects.new(anchors: ANCHORS.merge("san" => {}), codemap: CODEMAP)

    held = Nabu::Ops::LectLadders.held_anchors(catalog: catalog, lects: lects)

    assert_equal({ "gd" => 10_198, "en" => 500, "san" => 7 }, held)
  ensure
    catalog&.disconnect
  end

  # -- the pin -----------------------------------------------------------------

  def test_extract_keeps_ancestors_and_historic_or_coded_nodes_only
    rows = Nabu::Ops::LectLadders.extract(tree: @tree, anchors: ANCHORS, codemap: CODEMAP)
    ids = rows.map(&:id)

    assert_includes ids, "indo1319"
    assert_includes ids, "arch1247"
    assert_includes ids, "hibe1235", "an ISO-coded child stays for the runtime ISO class"
    assert_includes ids, "midd1376"
    refute_includes ids, "conn1243", "a dialect with neither a stage name nor a code is dropped"
    refute_includes ids, "chur1260"
    assert_equal ids.sort, ids
  end

  def test_extract_with_the_iso_class_keeps_only_historical_codes_beside_the_ancestors
    ids = Nabu::Ops::LectLadders.extract(tree: @tree, anchors: ANCHORS, codemap: CODEMAP,
                                         iso_historical: Set["ghc"]).map(&:id)

    assert_includes ids, "hibe1235"
    assert_includes ids, "iris1253", "a mapped languoid is an ancestor of itself"
    refute_includes ids, "scot1243", "Scots: coded, living, no registry anchor — not a stage"
  end

  def test_the_pinned_extract_loads_with_its_provenance
    path = File.join(REPO, Nabu::Ops::LectLadders::EXTRACT_FILE)
    header = File.open(path, &:readline).chomp

    assert_equal Nabu::Ops::LectLadders::COLUMNS.join(","), header
    tree = Nabu::Ops::LectLadders::Tree.read(path)

    assert_equal "ghc", tree["hibe1235"].iso
    assert_equal "oldi1245", tree["hibe1235"].parent
    readme = File.read(File.join(File.dirname(path), "README.md"))

    assert_includes readme, Nabu::Ops::LectLadders::GLOTTOLOG_SHA256
    assert_includes readme, "CC BY 4.0"
  end

  def test_the_declared_table_loads_and_every_entry_carries_its_basis
    declared = Nabu::Ops::LectLadders::Declared.load(File.join(REPO, Nabu::Ops::LectLadders::DECLARED_FILE))
    names = declared.stages.map(&:name)

    assert_includes names, "Classical Gaelic"
    assert_includes names, "Middle Newar"
    declared.stages.each do |stage|
      refute_empty stage.of, stage.name
      refute_empty stage.basis.to_s, stage.name
    end
  end

  def test_declared_entries_without_a_basis_are_refused
    assert_raises(Nabu::Ops::LectLadders::BadDeclaration) do
      Nabu::Ops::LectLadders::Declared.from_hash("stages" => [{ "name" => "Middle Newar", "of" => ["new"] }])
    end
  end
end
