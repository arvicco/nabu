# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The Digital Mishnah witnesses (github.com/umd-mith/mishnah-data): one
# document per witness per tractate, one passage per mishnah cited
# <chapter>.<mishnah>, the per-file licence gate (the stricter of the
# wording and the link), the artifact dates and places, and every rejected
# grain skipped by rule. Fixtures: trimmed real files in upstream's own
# layout (test/fixtures/digital-mishnah/README.md). No network: fetch runs
# against a local git repo.
class DigitalMishnahTest < Minitest::Test
  include AdapterConformance

  ADAPTER = Nabu::Adapters::DigitalMishnah
  FIXTURES = Nabu::TestSupport.fixtures("digital-mishnah")
  URN = "urn:nabu:digital-mishnah:"

  def conformance_adapter
    ADAPTER.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "digital-mishnah"
  end

  def adapter = ADAPTER.new

  def document(tail)
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{tail}" }
    refute_nil ref, "no ref for #{tail}"
    adapter.parse(ref)
  end

  def header(stem)
    text = File.read(File.join(FIXTURES, "mishnah", "#{stem}.xml"), encoding: "UTF-8")
    Nabu::Adapters::DigitalMishnahTeiParser.header_of(text)
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_states_the_per_file_licence_scheme
    manifest = ADAPTER.manifest
    assert_equal "digital-mishnah", manifest.id
    assert_equal "nc", manifest.license_class, "the strictest class taken; attribution files override"
    assert_includes manifest.license, "This work is copyright Hayim Lapin and the Joseph and Rebecca Meyerhoff"
    assert_includes manifest.license, "the stricter governs"
    assert_includes manifest.credit, "Digital Mishnah Project"
    assert_equal "https://github.com/umd-mith/mishnah-data", manifest.upstream_url
  end

  # --- discover -----------------------------------------------------------------

  def test_discover_mints_one_ref_per_witness_and_tractate
    ids = adapter.discover(FIXTURES).map(&:id)
    assert_equal %W[#{URN}P1143297-eSc:berakhot #{URN}P179204:berakhot #{URN}S00483:berakhot
                    #{URN}S00483:makhshirin #{URN}S01719:bava-metsia #{URN}S07326:berakhot
                    #{URN}S07326:yevamot #{URN}S07406:berakhot #{URN}S07406:sotah], ids
  end

  def test_project_files_and_the_other_grains_skip_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized
    notes = skips.notes
    %w[index.xml index-m.xml ref.xml].each do |name|
      assert(notes.any? { |n| n.start_with?("mishnah/#{name}: ") }, "#{name} is a project file")
    end
    assert(notes.any? { |n| n.start_with?("mishnah/S07326.xml: 3.8 is no tractate") }, "Kaufmann's appendix")
    %w[mishnah/P00002/ mishnah/collations/ mishnah/ref/ mishnah/ref-t/ mishnah/w-sep/ standoff/ txt/
       tei-facs/ ography/ (root)].each do |group|
      assert(notes.any? { |n| n.start_with?("#{group}: ") }, "#{group} counted by rule")
    end
    # 3 project files + 1 tractate group + 9 grain specimens + the root's
    # build.xml, README.md and manifest.yml. The Tosefta specimen states
    # no licence and lives in the restricted tree (the test below).
    assert_equal 16, skips.skipped_by_rule
  end

  def test_a_directory_no_rule_names_is_unrecognized_loudly
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "derivative"))
      File.write(File.join(dir, "derivative", "schema.rnc"), "start = TEI\n")
      skips = adapter.discovery_skips(dir)
      assert_equal 1, skips.unrecognized
      assert_includes skips.notes.join, "derivative/"
    end
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty adapter.discover(File.join(dir, "absent")).to_a
      assert_equal 0, adapter.discovery_skips(File.join(dir, "absent")).skipped_by_rule
    end
  end

  # --- the licence gate ------------------------------------------------------------

  def test_the_stricter_of_the_wording_and_the_link_governs
    { "S07326" => "attribution", # wording BY 4.0, link by/4.0
      "P179204" => "attribution", # wording "Attribution", link by-sa/4.0
      "S00483" => "nc", # wording "Attribution International 4.0", link by-nc/3.0
      "S01719" => "nc", # wording "Attribution-NonCommercial 3.0", link (malformed) by/4.0
      "P1143297-eSc" => "nc", # BY-NC-SA 4.0 both ways
      "S07406" => "nc" }.each do |stem, klass|
      assert_equal klass, ADAPTER.licence(header(stem)).klass, stem
    end
  end

  def test_a_header_without_a_licence_statement_has_none
    absent = Nokogiri::XML("<teiHeader><fileDesc><publicationStmt><idno>S07393</idno></publicationStmt>" \
                           "</fileDesc></teiHeader>").root
    empty = Nokogiri::XML("<teiHeader><fileDesc><publicationStmt><availability><licence/></availability>" \
                          "</publicationStmt></fileDesc></teiHeader>").root
    assert_nil ADAPTER.licence(absent), "no availability element (the S07393 shape)"
    assert_nil ADAPTER.licence(empty), "an empty <licence/> (the S04624 shape)"
  end

  # The restricted tree (local/fixtures/digital-mishnah/): the witness files
  # that state no licence are TAKEN, held research_private with the note.
  def test_a_witness_without_a_licence_statement_is_held_research_private
    local = Nabu::TestSupport.local_fixtures("digital-mishnah")
    unless Nabu::TestSupport.local_fixtures?("digital-mishnah")
      skip "digital-mishnah local fixtures absent (the unlicensed witness files are never redistributed — " \
           "bytes live in local/fixtures/, never in git)"
    end

    refs = adapter.discover(local).to_a
    assert_equal %W[#{URN}S04624:bava-metsia #{URN}S07393:bava-metsia], refs.map(&:id)
    refs.each do |ref|
      document = adapter.parse(ref)
      assert_equal "research_private", document.license_override, ref.id
      assert_equal "no licence statement in the file", document.metadata["licence_note"]
      assert_nil document.metadata["licence"]
      refute_empty document.to_a
    end
    skips = adapter.discovery_skips(local)
    assert_equal 0, skips.unrecognized
    # The Tosefta split (tosefta/S00040/S00040-0110.xml) states no licence,
    # so its specimen of the rejected grain sits here, not in the public tree.
    assert(skips.notes.any? { |n| n.start_with?("tosefta/: 1 file") }, "the Tosefta counted by rule")
  end

  def test_link_and_wording_classes
    assert_equal "nc", ADAPTER.link_class("http://creativecommons.org/licenses/by-nc-sa/4.0/")
    assert_equal "attribution", ADAPTER.link_class(" http://creativecommons.org/licensesby/4.0//")
    assert_equal "attribution", ADAPTER.link_class("http://creativecommons.org/licenses/by-sa/4.0//")
    assert_nil ADAPTER.link_class("")
    assert_equal "nc", ADAPTER.wording_class("Creative Commons Attribution Non-Commercial 3.0 Unported License")
    assert_nil ADAPTER.wording_class("")
  end

  def test_each_document_carries_its_files_class
    assert_equal "attribution", document("S07326:berakhot").license_override
    assert_equal "attribution", document("P179204:berakhot").license_override
    assert_nil document("S00483:berakhot").license_override, "nc is the source class"
    assert_includes document("S00483:berakhot").metadata["licence"], "Creative Commons"
    assert_equal "http://creativecommons.org/licenses/by-nc/3.0//",
                 document("S00483:berakhot").metadata["licence_link"]
  end

  # --- documents and passages -----------------------------------------------------

  def test_a_witness_tractate_is_cited_by_chapter_and_mishnah
    kaufmann = document("S07326:berakhot")
    assert_equal %W[#{URN}S07326:berakhot:1.1 #{URN}S07326:berakhot:1.2 #{URN}S07326:berakhot:1.3],
                 kaufmann.map(&:urn)
    assert_equal "hbo", kaufmann.language
    assert_equal "Mishnah Berakhot — An electronic transcription of Kaufmann MS A50 of the Mishnah", kaufmann.title
    assert_equal %W[#{URN}S07326:yevamot:12.1 #{URN}S07326:yevamot:12.2], document("S07326:yevamot").map(&:urn)
    assert_equal %W[#{URN}S07406:sotah:1.1 #{URN}S07406:sotah:1.1d], document("S07406:sotah").map(&:urn)
  end

  def test_the_document_names_its_tractate_order_and_the_work_it_lines_up_with
    meta = document("S07326:berakhot").metadata
    assert_equal "S07326", meta["siglum"]
    assert_equal "Berakhot", meta["tractate"]
    assert_equal "1.1", meta["dm_ref"]
    assert_equal "mishnah-berakhot", meta["mishnah_work"], "the Sefaria Mishnah work segment"
    assert_equal "Mishnah", meta["genre"]
    assert_equal({ "value" => "seder-zeraim", "raw" => "Zeraim" }, meta.dig("facets", "seder"))
    assert_equal "mishnah-bava-metzia", document("S01719:bava-metsia").metadata["mishnah_work"]
    assert_equal "seder-nashim", document("S07406:sotah").metadata.dig("facets", "seder", "value")
  end

  def test_the_tractate_table_covers_the_reference_numbering
    assert_equal 63, ADAPTER::TRACTATES.size
    assert_equal "pirkei-avot", ADAPTER::TRACTATES.fetch([4, 9]).work
    assert_equal "mishnah-ta-anit", ADAPTER::TRACTATES.fetch([2, 9]).work
    assert_equal 63, ADAPTER::TRACTATES.values.map(&:slug).uniq.size
  end

  # --- dates and places --------------------------------------------------------------

  def test_the_first_hands_date_and_region_date_and_place_the_manuscript
    kaufmann = document("S07326:berakhot").metadata
    assert_equal({ "not_before" => 1000, "not_after" => 1300, "raw" => "11th-13th Century" }, kaufmann["date"])
    assert_nil kaufmann["place"], "Kaufmann's region is empty; Budapest is the holding library"
    assert_equal "Budapest", kaufmann["settlement"]
    assert_equal "A50", kaufmann["shelfmark"]
    parma = document("S00483:berakhot").metadata
    assert_equal({ "not_before" => 1001, "not_after" => 1100, "raw" => "11th Century" }, parma["date"])
    assert_equal "Italy", parma["place"]
  end

  def test_a_print_is_dated_and_placed_by_its_imprint
    vilna = document("P179204:berakhot").metadata
    assert_equal({ "not_before" => 1913, "not_after" => 1923, "raw" => "1913-1923" }, vilna["date"])
    assert_equal "Vilna", vilna["place"]
  end

  def test_a_silent_header_falls_back_to_the_declared_row
    naples = document("P1143297-eSc:berakhot").metadata
    assert_equal [1492, 1492], naples["date"].values_at("not_before", "not_after")
    assert_equal "Naples", naples["place"]
    assert_equal "automatic (kraken via eScriptorium)", naples["transcription"]
    assert_equal [1251, 1350], document("S07406:berakhot").metadata["date"].values_at("not_before", "not_after")
  end

  def test_a_later_hands_date_never_dates_the_witness
    xml = <<~XML
      <teiHeader><fileDesc><sourceDesc><msDesc><physDesc><handDesc>
        <handNote scribe="second"><date notBefore="1535" notAfter="1536">1535-1536</date></handNote>
      </handDesc></physDesc></msDesc></sourceDesc></fileDesc></teiHeader>
    XML
    header = Nokogiri::XML(xml).root
    assert_nil ADAPTER.witness_metadata(header, "X1")["date"]
  end

  def test_century_and_year_phrases_band
    assert_equal [1401, 1500], ADAPTER.text_bounds("15th C")
    assert_equal [1001, 1300], ADAPTER.text_bounds("11th - 13th c.")
    assert_equal [1913, 1923], ADAPTER.text_bounds("1913-1923")
    assert_nil ADAPTER.text_bounds("Oriental Square")
  end

  # --- fetch (local git only, no network) ---------------------------------------

  def test_fetch_clones_the_repo_and_returns_a_report
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      workdir = File.join(root, "work")
      mishnah = adapter
      mishnah.define_singleton_method(:repo_url) { upstream }
      report = mishnah.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_equal 9, mishnah.discover(workdir).count
    end
  end

  # --- registry round-trip -------------------------------------------------------

  def test_registry_resolves_digital_mishnah
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["digital-mishnah"]
    refute_nil entry
    assert_equal ADAPTER, entry.adapter_class
  end

  private

  def make_git_repo(dir)
    FileUtils.mkdir_p(dir)
    FileUtils.cp_r(Dir.glob(File.join(FIXTURES, "*")).reject { |p| File.basename(p).match?(/README|manifest/) }, dir)
    git(dir, "init", "-q")
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
