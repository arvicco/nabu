# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Manx texts: the manx-search-data corpus, one document per WORK directory
# (manifest.json.txt + document.csv + license.txt), one passage per CSV row
# carrying Manx, ONLY the works dated before 1930 plus the anonymous works
# published to 1955. The fixture (test/fixtures/manx-texts/README.md names
# every grain) is a repository-shaped tree/ with seven real works — Edward
# Faragher's hymn (whole; the Diplomatic column), the 1823 tract Balley-beg
# (period English, the Manx Original column, pages), the 1908 Acts
# abstracts (an "en" row), the Brooillagh fragment collection (no manifest
# date: the rows' own Date cells), the anonymous 1939 newspaper report
# Giense Manninagh, and the two qualified-"unknown" anonymous works, the
# 1936 Acts abstracts and the 1942 Goody Blake as Harry Gill — the 1939 letter of J. Gell (a named author) and the
# anonymous 1975 column Ard-choonceil as the modern rejected specimens, the
# Carn collection's licence note and readme, and the root README.md and
# LICENSE; plus defects/ holding Ned Beg's Parable, whose CSV carries a
# Windows-1252 byte. No network: fetch runs against a local git repo.
class ManxTextsTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("manx-texts")
  TREE = File.join(FIXTURES, "tree")
  DEFECTS = File.join(FIXTURES, "defects")
  ADAPTER = Nabu::Adapters::ManxTexts
  URN = "urn:nabu:manx-texts:"
  TAKEN = %w[Acts-1908 Acts-1936 Balley-beg-ayns-sleityn-y-Raank Brooillagh Giense-Manninagh-1939
             Goody-Blake-as-Harry-Gill NedBeg-Ayr-yn-Toilshey].freeze
  GIENSE = File.join("OpenData", "secular printed material - 1921 - 1973", "Giense Manninagh")

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = TREE
  def conformance_expected_source_id = "manx-texts"

  def document(ident, root: TREE)
    adapter = ADAPTER.new
    ref = adapter.discover(root).find { |r| r.id == "#{URN}#{ident}" }
    refute_nil ref, "no ref for #{ident}"
    adapter.parse(ref)
  end

  def passage(doc, tail)
    doc.find { |p| p.urn == "#{doc.urn}:#{tail}" } || flunk("no passage #{tail} in #{doc.urn}")
  end

  # --- manifest ----------------------------------------------------------------

  def test_manifest_takes_the_per_work_statements_at_face_value
    manifest = ADAPTER.manifest
    assert_equal "manx-texts", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_includes manifest.license, "\"published before January 1, 1926, and is in the public domain worldwide\""
    assert_includes manifest.license, "Creative Commons Attribution License 4.0"
    assert_equal "https://github.com/david-allison/manx-search-data", manifest.upstream_url
    assert_includes manifest.credit, "Rob Teare"
  end

  # --- discover: the rights cut and the grains ---------------------------------

  def test_discover_yields_the_pre_1930_and_the_anonymous_pre_1956_works_by_ident
    assert_equal TAKEN.map { |ident| "#{URN}#{ident}" }, ADAPTER.new.discover(TREE).map(&:id)
  end

  def test_the_modern_works_and_the_furniture_skip_by_rule
    skips = ADAPTER.new.discovery_skips(TREE)
    assert_equal 6, skips.skipped_by_rule
    assert skips.clean?, skips.notes.inspect
    assert_equal [
      "LICENSE: skipped by rule — the MIT licence of the repository's validation code — not a data licence",
      "OpenData/Carn/README.md: skipped by rule — a collection readme (no work of its own)",
      "OpenData/Carn/license.txt: skipped by rule — a collection-level licence note (no work of its own)",
      "README.md: skipped by rule — the repository readme (the corpus's aims and layout)",
      "OpenData/secular printed material - 1921 - 1973/Correspondence in Manx 2: skipped by rule — a modern " \
      "work (dated 1939-01-24, after the 1930 cut; author J. Gell, not anonymous) — in copyright, out of scope",
      "OpenData/secular printed material - 1974 - 1990/Fockle Ayns Dty Cleash/Ard-choonceil: skipped by rule — " \
      "an anonymous modern work (dated 1975-03-01, after 1955 — under 70 years from publication) — in " \
      "copyright, out of scope"
    ], skips.notes
  end

  # Anonymous means the manifest's author statement LEADS with "unknown":
  # alone, or qualified after a comma or a slash by who read the text out or
  # whose poem it renders (the 1936 Acts abstracts, the 1942 Wordsworth
  # version). A statement naming an author first — even with an "unknown"
  # later in it — a pseudonym, or a missing author field is not a
  # statement of anonymity.
  def test_only_an_author_statement_leading_with_unknown_is_anonymous
    {
      { "author" => "Unknown" } => true,
      { "author" => " unknown " } => true,
      { "Author" => "unknown" } => true,
      { "author" => "unknown, Manx read out by Archdeacon Kewley, likely author of the Manx" } => true,
      { "author" => "Unknown / William Wordsworth (in notes)" } => true,
      { "author" => "Chalse y Crayne (introduction by 'unknown')" } => false,
      { "author" => "Unknownson" } => false,
      { "author" => "Breagagh" } => false,
      {} => false
    }.each do |author, taken|
      Dir.mktmpdir do |dir|
        work = File.join(dir, GIENSE)
        FileUtils.mkdir_p(work)
        FileUtils.cp_r(Dir[File.join(TREE, GIENSE, "*")], work)
        path = File.join(work, "manifest.json.txt")
        manifest = JSON.parse(File.read(path, encoding: "bom|utf-8")).except("author")
        File.write(path, JSON.generate(manifest.merge(author)))
        expected = taken ? ["#{URN}Giense-Manninagh-1939"] : []
        assert_equal expected, ADAPTER.new.discover(dir).map(&:id), author.inspect
      end
    end
  end

  def test_an_undated_work_skips_and_a_stray_file_is_unrecognized
    Dir.mktmpdir do |dir|
      work = File.join(dir, "OpenData", "Ballads", "Hymn")
      FileUtils.mkdir_p(work)
      FileUtils.cp_r(Dir[File.join(TREE, "OpenData", "NedBeg", "Ayr yn Toilshey", "*")], work)
      manifest = JSON.parse(File.read(File.join(work, "manifest.json.txt"), encoding: "bom|utf-8"))
      File.write(File.join(work, "manifest.json.txt"),
                 JSON.generate(manifest.except("createdCircaStart", "createdCircaEnd")))
      File.write(File.join(work, "notes.txt"), "x")
      File.write(File.join(dir, "Tests.cs"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal ["OpenData/Ballads/Hymn: skipped by rule — undated — no year in the manifest or the rows, " \
                    "so not shown to be before 1930",
                    "OpenData/Ballads/Hymn/notes.txt: unrecognized — a file in a work directory beside its three",
                    "Tests.cs: unrecognized — a root file outside the data tree"].sort, skips.notes.sort
      assert_empty ADAPTER.new.discover(dir).to_a
    end
  end

  def test_a_work_nested_in_a_work_is_its_own_document
    Dir.mktmpdir do |dir|
      outer = File.join(dir, "OpenData", "Homilies", "Balley Beg")
      FileUtils.mkdir_p(File.dirname(outer))
      FileUtils.cp_r(File.join(TREE, "OpenData", "Homilies", "Balley Beg"), outer)
      FileUtils.cp_r(File.join(TREE, "OpenData", "NedBeg", "Ayr yn Toilshey"), File.join(outer, "Ayr yn Toilshey"))
      ids = ADAPTER.new.discover(dir).map(&:id)
      assert_equal ["#{URN}Balley-beg-ayns-sleityn-y-Raank", "#{URN}NedBeg-Ayr-yn-Toilshey"], ids
      assert ADAPTER.new.discovery_skips(dir).clean?
    end
  end

  # --- parse -------------------------------------------------------------------

  def test_ned_begs_hymn_takes_the_manx_column_and_keeps_his_spelling_beside_it
    doc = document("NedBeg-Ayr-yn-Toilshey")
    assert_equal "gv", doc.language
    assert_equal "Ayr yn Toilshey", doc.title
    assert_equal (1..7).map { |n| "#{doc.urn}:#{n}" }, doc.map(&:urn)
    first = passage(doc, 2)
    assert_equal "O Ayr yn toilshey, voyd’s ta çheet dagh gioot", first.text
    assert_empty first.annotations, "the Diplomatic cell equals the Manx — nothing to carry"
    assert_equal "Cregnaish", passage(doc, 7).text
    refute(doc.any? { |p| p.annotations.key?("english") }, "the English is a modern translation")
    meta = doc.metadata
    assert_equal({ "not_before" => 1906, "not_after" => 1907, "raw" => "c. 1906-01-01 – 1907-12-31",
                   "basis" => "circa" }, meta["date"])
    assert_equal "omitted: a modern translation", meta["english"]
    assert_equal "NedBeg", meta["collection"]
    assert_match(/Creative Commons Attribution License 4\.0/, meta["upstream_licence"].fetch("Corrected Manx"))
    assert_equal({ "genre" => { "values" => ["NedBeg"] } }, meta["facets"])
  end

  def test_the_tract_keeps_its_period_english_its_print_variants_and_its_pages
    doc = document("Balley-beg-ayns-sleityn-y-Raank")
    assert_equal 8, doc.count
    title = passage(doc, 2)
    assert_equal "BALLEY-BEG AYNS SLEITYN Y RAANK.", title.text
    assert_equal({ "page" => "1", "english" => "THE VILLAGE IN THE MOUNTAINS." }, title.annotations)
    refute(doc.any? { |p| p.urn.end_with?(":1") }, "row 1 has no Manx — no passage, the tails keep row numbers")
    meta = doc.metadata
    assert_equal({ "not_before" => 1823, "not_after" => 1823, "raw" => "1823-01-01", "basis" => "created" },
                 meta["date"])
    assert_equal "kept: the period English, stated public domain", meta["english"]
    assert_equal "Sampson Vryling Stoddard Wilder", meta["author"]
    assert_equal "unknown", meta["translator"]
    assert_equal "English", meta["original_language"]
    assert_equal({ "genre" => { "values" => ["Homilies"] },
                   "author" => { "values" => ["Sampson Vryling Stoddard Wilder"] } }, meta["facets"])
    assert_equal "https://github.com/david-allison/manx-search-data/tree/master/OpenData/Homilies/Balley%20Beg",
                 meta["upstream_url"]
    refute(doc.any? { |p| p.annotations.key?("notes") }, "the transcriber's notes stay out")
  end

  def test_the_acts_carry_an_untranslated_english_row_as_english
    doc = document("Acts-1908")
    english_rows = doc.select { |p| p.language == "en" }
    assert_equal 1, english_rows.size
    assert_equal "An Act to amend the Local Government Act, 1886.", english_rows.first.text
    assert_equal({ "manx_column_language" => "en" }, english_rows.first.annotations)
    heading = doc.find { |p| p.text.start_with?("YN SLATTYS EECKYN REIHT-ROISH") }
    refute_nil heading
    assert_equal "gv", heading.language
    refute heading.annotations.key?("english"), "the Acts' English layer is the transcriber's (CC BY), not period"
    assert_equal({ "iMuseum" => "MS D200" }, doc.metadata["archive_refs"])
  end

  def test_the_anonymous_1939_report_is_taken_with_its_period_english
    doc = document("Giense-Manninagh-1939")
    assert_equal "Giense Manninagh ec Rhumsaa", doc.title
    assert_equal (1..11).map { |n| "#{doc.urn}:#{n}" }, doc.map(&:urn)
    assert_equal "GIENSE MANNINAGH EC RHUMSAA", passage(doc, 1).text
    assert_equal "MANX GIENSE AT RAMSEY", passage(doc, 1).annotations["english"]
    meta = doc.metadata
    assert_equal({ "not_before" => 1939, "not_after" => 1939, "raw" => "1939-02-17", "basis" => "created" },
                 meta["date"])
    assert_equal "Unknown", meta["author"]
    assert_equal "kept: the period English, stated public domain", meta["english"]
  end

  def test_the_1936_acts_abstracts_read_out_by_kewley_are_taken_as_anonymous
    doc = document("Acts-1936")
    assert_equal "Slattysyn 1936", doc.title
    assert_equal [6, 7, 8].map { |n| "#{doc.urn}:#{n}" }, doc.map(&:urn), "the English-only print lines mint nothing"
    assert_equal "1.— Yn Slattys Soilshey as Pooar Electragh Lhiasaghey Nuy Cheead Yeig Queig as Feed.",
                 passage(doc, 6).text
    assert_equal({ "not_before" => 1936, "not_after" => 1936, "raw" => "1936-07-06", "basis" => "created" },
                 doc.metadata["date"])
    assert_equal "unknown, Manx read out by Archdeacon Kewley, likely author of the Manx", doc.metadata["author"]
  end

  def test_the_1942_wordsworth_version_by_an_unnamed_translator_is_taken_as_anonymous
    doc = document("Goody-Blake-as-Harry-Gill")
    assert_equal "Goody Blake as Harry Gill", doc.title
    assert_equal (1..8).map { |n| "#{doc.urn}:#{n}" }, doc.map(&:urn)
    assert_equal "O cre ta’n oyr jeh, sleih my chree,", passage(doc, 2).text
    refute(doc.any? { |p| p.annotations.key?("english") }, "the 2026 translation stays out")
    assert_equal 1942, doc.metadata.dig("date", "not_after")
  end

  def test_the_fragment_collection_dates_by_its_rows
    doc = document("Brooillagh")
    assert_equal 5, doc.count
    assert_equal 1794, doc.metadata.dig("date", "not_before")
    assert_equal 1852, doc.metadata.dig("date", "not_after")
    assert_equal "rows", doc.metadata.dig("date", "basis")
    gressan = passage(doc, 4)
    assert_equal "gressan", gressan.text
    assert_equal "29/09/1852", gressan.annotations["date"]
    assert_equal "Mona's Herald", gressan.annotations["source"]
    variant = passage(doc, 3)
    assert_equal "Jeeagh shiu cre ta me er gheddyn voish Aspick Murrey ... cha nel eh er yarrood me.",
                 variant.annotations["manx_original"]
  end

  def test_a_windows_1252_byte_quarantines_the_work
    adapter = ADAPTER.new
    ref = adapter.discover(DEFECTS).first
    assert_equal "#{URN}NedBegParableAgainstPersecution", ref.id
    error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
    assert_match(/document\.csv is not valid UTF-8/, error.message)
  end

  def test_a_work_with_no_manx_rows_is_skipped_not_damaged
    Dir.mktmpdir do |dir|
      work = File.join(dir, "OpenData", "Acts", "Slattysyn 1908")
      FileUtils.mkdir_p(work)
      FileUtils.cp_r(Dir[File.join(TREE, "OpenData", "Acts", "Slattysyn 1908", "*")], work)
      lines = File.readlines(File.join(work, "document.csv"))
      File.write(File.join(work, "document.csv"), lines.first(8).join)
      adapter = ADAPTER.new
      assert_raises(Nabu::DocumentSkipped) { adapter.parse(adapter.discover(dir).first) }
    end
  end

  # --- fetch -------------------------------------------------------------------

  def test_fetch_clones_sparse_and_reports_the_head
    Dir.mktmpdir do |dir|
      upstream = File.join(dir, "upstream")
      FileUtils.cp_r(TREE, upstream)
      FileUtils.mkdir_p(File.join(upstream, "TestData"))
      File.write(File.join(upstream, "TestData", "Documents.cs"), "// validation code\n")
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      git.call("init", "--quiet", "--initial-branch=master")
      git.call("add", "-A")
      git.call("-c", "user.email=t@example.invalid", "-c", "user.name=t", "commit", "--quiet", "-m", "seed")
      head = git.call("rev-parse", "HEAD").strip
      adapter = ADAPTER.new
      adapter.define_singleton_method(:repo_url) { "file://#{upstream}" }
      canonical = File.join(dir, "canonical")
      report = adapter.fetch(canonical)
      assert_equal head, report.sha
      refute File.exist?(File.join(canonical, "TestData")), "the validation code stays outside the cone"
      assert_equal TAKEN.map { |ident| "#{URN}#{ident}" }, adapter.discover(canonical).map(&:id)
    end
  end
end
