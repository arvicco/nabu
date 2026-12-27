# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "nabu/ops/coverage_yardstick"

# The coverage table against an outside list: the catalog's derived
# language tables read against ISO 639-3's historical languages, per
# language and in lists, from precompiled rows only. The rig is an
# in-memory catalog holding fixture rows in the derived tables, a small
# registry and a handful of rows in the ISO table's own shape.
class CoverageYardstickTest < Minitest::Test
  include StoreTestDB

  ISO_ROWS = [
    %w[sga sga sga] + ["", "I", "H", "Old Irish (to 900)", ""],
    %w[san san san sa M H Sanskrit] + [""],
    ["vsn", "", "", "", "I", "H", "Vedic Sanskrit", ""],
    ["och", "", "", "", "I", "H", "Old Chinese", ""],
    ["osx", "", "", "", "I", "H", "Old Saxon", ""],
    %w[hit hit hit] + ["", "I", "H", "Hittite", ""],
    %w[gle gle gle ga I L Irish] + [""],
    %w[cym wel cym cy I L Welsh] + [""],
    %w[eng eng eng en I L English] + [""],
    ["iri", "", "", "", "I", "L", "Rigwe", ""]
  ].freeze

  def setup
    @dir = Dir.mktmpdir("nabu-yardstick")
    @iso_path = File.join(@dir, "iso-639-3.tab")
    header = %w[Id Part2b Part2t Part1 Scope Language_Type Ref_Name Comment]
    File.write(@iso_path, "#{([header] + ISO_ROWS).map { |row| row.join("\t") }.join("\n")}\n")
    @catalog = store_test_db
    @lects = Nabu::Lects.new(
      anchors: { "sga" => {}, "mga" => { "parent" => "sga" }, "ga" => { "parent" => "mga" }, "cy" => {},
                 "en" => {}, "osx" => {},
                 "san" => { "stages" => { "ved" => { "name" => "Vedic" } } },
                 "zho" => { "stages" => { "old" => { "name" => "Old Chinese", "iso" => "och" } } } },
      codemap: { "iri" => "ga", "wel" => "cy", "vsn" => "san:ved" }
    )
    seed
  end

  def teardown
    @catalog.disconnect
    FileUtils.rm_rf(@dir)
  end

  def seed
    eebo = source("eebo-tcp")
    celt = source("celt")
    dict = source("lexica")
    stats(eebo, "en", 100, 1_000_000)
    stats(eebo, "iri", 1, 33_212)
    stats(eebo, "wel", 5, 351_049)
    stats(celt, "sga", 10, 4_000)
    stats(celt, "san", 3, 9_000)
    stats(celt, "zzq", 1, 7)
    dictionary(dict, "osx-lex", "osx", 500)
    dictionary(dict, "sga-lex", "sga", 2_000)
    lemma("a", "sga", "gold", celt)
    lemma("b", "sga", "gold", celt)
    lemma("c", "sga", "silver", celt)
    lemma("c", "sga", "silver", celt, century: 9)
    curve("sga", 8, "composition", celt, 4_000)
    curve("san", nil, nil, celt, 9_000)
    curve("en", 17, "artifact", eebo, 1_000_000)
    curve("iri", 17, "artifact", eebo, 33_212)
    curve("wel", 16, "edition", eebo, 351_049)
    @catalog[:lect_stats].insert(kind: "lect", key: "zho:old", documents: 12)
  end

  def source(slug)
    Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
  end

  def stats(source, language, documents, passages)
    @catalog[:source_stats_languages].insert(source_id: source.id, language: language, documents: documents,
                                             passages: passages)
  end

  def dictionary(source, slug, language, entries)
    id = @catalog[:dictionaries].insert(source_id: source.id, slug: slug, title: slug, language: language)
    @catalog[:dictionary_stats].insert(dictionary_id: id, slug: slug, source_id: source.id, language: language,
                                       entries: entries)
  end

  def lemma(lemma, language, grade, source, century: 8)
    @catalog[:lemma_rollup].insert(lemma: lemma, language: language, century: century, basis: "composition",
                                   grade: grade, source_id: source.id, occurrences: 1, documents: 1)
  end

  def curve(language, century, basis, source, passages)
    @catalog[:language_curve].insert(language: language, century: century, basis: basis, source_id: source.id,
                                     documents: 1, passages: passages)
  end

  def yardstick(today: Date.new(2026, 12, 20))
    Nabu::Ops::CoverageYardstick.new(catalog: @catalog, lects: @lects, iso_path: @iso_path,
                                     stage_isos: { "och" => "zho:old" }, today: today)
  end

  def test_per_language_rows_read_the_derived_tables_through_the_registry
    rows = yardstick.compute.languages

    sga = rows.fetch("sga")
    assert_equal [4_000, 10, 2_000, 2, 1], [sga.passages, sga.documents, sga.entries, sga.gold, sga.silver]
    assert_equal [8, 8], [sga.earliest, sga.latest]
    assert_equal :held, sga.status

    # iri is the retired code for Irish: the registry's alias wins over
    # ISO 639-3's living Rigwe, and wel (639-2/B) is Welsh.
    assert_equal 33_212, rows.fetch("gle").passages
    assert_equal 0, rows.fetch("iri").passages
    assert_equal 351_049, rows.fetch("cym").passages
    assert_equal 1_000_000, rows.fetch("eng").passages
  end

  def test_the_lists_against_the_historical_class
    result = yardstick.compute

    assert_equal %w[hit och osx san sga vsn], result.historical.map(&:iso).sort
    assert_equal %w[san sga], result.list(:held).map(&:iso).sort
    assert_equal %w[osx], result.list(:dictionary_only).map(&:iso)
    assert_equal %w[san], result.list(:text_only).map(&:iso)
    assert_equal %w[hit och vsn], result.list(:nothing).map(&:iso).sort
    assert_equal %w[sga], result.list(:small).map(&:iso)

    parents = result.under_parent.to_h { |row| [row.iso, row] }
    assert_equal %w[och vsn], parents.keys.sort
    assert_equal ["zho:old", 12], [parents["och"].lect, parents["och"].documents]
    assert_equal "san:ved", parents["vsn"].lect
    assert_nil parents["vsn"].documents
    assert parents["vsn"].anchor_held
  end

  # A historical language whose text sits on a registry node of another
  # anchor — a stage reached by a date band, a rule or a ruling (the
  # materialized lect facet) — is held: Old Chinese through the zho:old
  # stage's own iso, Vedic through the codemap row vsn → san:ved. Its
  # documents and passages count, the node joins its codes, and it leaves
  # "held under a parent code" (which keeps only what is not counted).
  # Documents stored under the language's own codes are never added twice.
  def test_a_language_held_on_a_stage_of_another_anchor_is_held
    celt = Nabu::Store::Source.first(slug: "celt")
    staged = lambda do |stem, language, lect, passages|
      id = @catalog[:documents].insert(source_id: celt.id, urn: "urn:t:#{stem}", language: language,
                                       content_sha256: "x")
      @catalog[:document_facets].insert(document_id: id, facet: "lect", value: lect)
      passages.times do |index|
        @catalog[:passages].insert(document_id: id, urn: "urn:t:#{stem}:#{index}", sequence: index,
                                   language: language, text: "t", text_normalized: "t", content_sha_raw: "x")
      end
    end
    staged.call("shijing", "zho", "zho:old", 30)
    staged.call("shangshu", "zho", "zho:old~hant", 20)
    staged.call("rv", "san", "san:ved", 40)
    staged.call("rv-stored", "vsn", "san:ved", 50)

    result = yardstick.compute
    och = result.languages.fetch("och")
    assert_equal [2, 50, :held], [och.documents, och.passages, och.status]
    assert_includes och.codes, "zho:old"
    vsn = result.languages.fetch("vsn")
    assert_equal [1, 40, :held], [vsn.documents, vsn.passages, vsn.status],
                 "the vsn-stored document is vsn's own code, not added again"
    assert_equal %w[hit], result.list(:nothing).map(&:iso)
    assert_empty result.under_parent
  end

  # Carian held as two catalogue records with no passages is not "nothing
  # held": it reads "records, no text", in its own list and headline line.
  # Minoan aliased to Linear A (a bare anchor of its own, not a stage or
  # variety under a parent) is not "held under a parent code".
  def with_extra_languages
    extra = [["xcr", "", "", "", "I", "H", "Carian", ""], ["omn", "", "", "", "I", "H", "Minoan", ""],
             ["lab", "", "", "", "I", "H", "Linear A", ""]]
    header = %w[Id Part2b Part2t Part1 Scope Language_Type Ref_Name Comment]
    File.write(@iso_path, "#{([header] + ISO_ROWS + extra).map { |row| row.join("\t") }.join("\n")}\n")
    @lects = Nabu::Lects.new(
      anchors: { "sga" => {}, "osx" => {}, "lab" => {}, "xcr" => {},
                 "san" => { "stages" => { "ved" => { "name" => "Vedic" } } },
                 "zho" => { "stages" => { "old" => { "name" => "Old Chinese", "iso" => "och" } } } },
      codemap: { "vsn" => "san:ved", "omn" => "lab" }
    )
    museum = source("museum")
    stats(museum, "xcr", 2, 0)
    stats(museum, "lab", 40, 1_400)
    yield
  end

  def test_records_without_passages_are_not_nothing_held
    with_extra_languages do
      result = yardstick.compute
      xcr = result.languages.fetch("xcr")
      assert_equal [0, 2], [xcr.passages, xcr.documents]
      assert_equal :records, xcr.status
      assert_equal %w[xcr], result.list(:records).map(&:iso)
      refute_includes result.list(:nothing).map(&:iso), "xcr"
      assert_match(/records, no text\s+1/, yardstick.summary_only)
    end
  end

  def test_an_alias_to_a_sibling_anchor_is_not_held_under_a_parent
    with_extra_languages do
      result = yardstick.compute
      assert_includes result.list(:nothing).map(&:iso), "omn"
      assert_equal %w[och vsn], result.under_parent.map(&:iso).sort,
                   "only a stage or variety of another anchor counts as a parent code"
    end
  end

  def test_the_written_file_lists_records_without_text
    with_extra_languages do
      path = yardstick.write(@dir).path
      text = File.read(path)
      assert_match(%r{^## Records, no text \(1\)\n\nxcr Carian \(0 / 0; 2 documents\)$}, text)
      assert_match(/\| xcr \| Carian \| xcr \| 0 \| 2 \|.*\| records, no text \|$/, text)
    end
  end

  # A held language with no dictionary of its own that a dictionary filed
  # under another code answers for (config/dictionary_pointers.yml) leaves
  # the text-only list for its own, which names the dictionary.
  def test_a_pointed_language_leaves_the_text_only_list_and_says_why
    lexica = Nabu::Store::Source.first(slug: "lexica")
    dictionary(lexica, "skt-under-pra", "pra", 45)
    pointers = Nabu::Query::DictionaryPointers.new(
      "san" => { "name" => "Sanskrit", "dictionaries" => ["skt-under-pra"], "note" => "filed under Prakrit" }
    )
    result = Nabu::Ops::CoverageYardstick.new(catalog: @catalog, lects: @lects, iso_path: @iso_path,
                                              stage_isos: {}, pointers: pointers).compute
    assert_empty result.list(:text_only).map(&:iso)
    assert_equal %w[san], result.list(:pointed).map(&:iso)
    assert_equal ["skt-under-pra (45 entries)"], result.languages.fetch("san").pointed

    Dir.mktmpdir do |out|
      run = Nabu::Ops::CoverageYardstick.new(catalog: @catalog, lects: @lects, iso_path: @iso_path,
                                             stage_isos: {}, pointers: pointers,
                                             today: Date.new(2026, 12, 25)).write(out)
      text = File.read(run.path)
      assert_includes text, "## Text, dictionary filed under another code (1)"
      assert_includes text, "san Sanskrit (9,000) → skt-under-pra (45 entries)"
    end
  end

  def test_the_project_pointers_keep_eblaite_off_the_text_only_list
    eblaite = %w[xeb] + ["", "", "", "I", "H", "Eblaite", ""]
    File.write(@iso_path, "#{eblaite.join("\t")}\n", mode: "a")
    stats(Nabu::Store::Source.first(slug: "celt"), "xeb", 6, 53_682)
    dictionary(Nabu::Store::Source.first(slug: "lexica"), "oracc-dcclt-ebla-akk-x-earakk", "akk-x-earakk", 45)
    result = yardstick.compute
    refute_includes result.list(:text_only).map(&:iso), "xeb"
    assert_equal %w[xeb], result.list(:pointed).map(&:iso)
  end

  def test_totals_by_period_and_by_date_basis
    result = yardstick.compute

    assert_equal 4_000, result.periods.fetch("501–1000")
    assert_equal 1_384_261, result.periods.fetch("1501–1800")
    assert_equal 9_000, result.periods.fetch("undated")
    assert_equal({ "artifact" => 1_033_212, "composition" => 4_000, "edition" => 351_049, "undated" => 9_000 },
                 result.bases)
    assert_equal %w[zzq], result.unplaced.map(&:first)
  end

  def test_write_names_a_dated_file_and_a_same_day_run_overwrites
    out = File.join(@dir, "acq")
    first = yardstick.write(out)
    assert_equal File.join(out, "coverage-yardstick-2026-12-20.md"), first.path
    text = File.read(first.path)
    assert_match(/Held as text \| 2/, text)
    assert_match(/Old Irish/, text)
    assert_match(/iso639-3\.sil\.org/, text)

    yardstick.write(out)
    assert_equal 1, Dir.children(out).size
  end

  def test_a_second_date_prints_deltas_against_the_previous_file
    out = File.join(@dir, "acq")
    yardstick(today: Date.new(2026, 12, 13)).write(out)

    @catalog[:source_stats_languages].insert(source_id: Nabu::Store::Source.first(slug: "celt").id, language: "hit",
                                             documents: 2, passages: 600)
    run = yardstick.write(out)

    assert_equal "2026-12-13", run.previous_date.to_s
    summary = run.summary
    assert_match(/held as text\s+3 \(\+1\)/i, summary)
    assert_match(/hit.*nothing.*held/i, summary)
    assert_match(/coverage-yardstick-2026-12-20\.md/, summary)
    assert_match(/against 2026-12-13/, File.read(run.path))
  end

  def test_a_missing_iso_table_raises_a_named_error
    error = assert_raises(Nabu::Ops::CoverageYardstick::MissingTable) do
      Nabu::Ops::CoverageYardstick.new(catalog: @catalog, lects: @lects, iso_path: File.join(@dir, "none.tab"))
                                  .compute
    end
    assert_match(/none\.tab/, error.message)
  end

  def test_stage_isos_read_from_a_registry_file
    path = File.join(@dir, "lects.yml")
    File.write(path, <<~YAML)
      anchors:
        zho:
          stages:
            old: {name: Old Chinese, iso: och}
        yi:
          varieties:
            west: {name: Western Yiddish, iso: yih}
    YAML
    assert_equal({ "och" => "zho:old", "yih" => "yi/west" }, Nabu::Ops::CoverageYardstick.stage_isos(path))
  end
end
