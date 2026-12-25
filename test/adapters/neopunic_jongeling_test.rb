# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# neopunic-jongeling adapter tests: K. Jongeling's Neo-Punic inscriptions
# (punic.co.uk). Fixtures are real pages cut at whole call blocks (the
# Malta and Wales pages whole), one specimen of every rejected grain
# beside them (test/fixtures/neopunic-jongeling/README.md).
class NeopunicJongelingTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("neopunic-jongeling"), "tree")
  KLASS = Nabu::Adapters::NeopunicJongeling
  BASE = "urn:nabu:neopunic-jongeling"
  IDS = %w[
    malta-n-1 malta-n-4 malta-n-5 malta-n-6 malta-n-7 malta-n-8 malta-n-9 malta-n-12 malta-n-13 malta-n-15
    malta-n-16 malta-n-17 malta-n-18 malta-n-19 malta-n-20 malta-n-21
    el-amruni-n-1 gasr-doga-n-1 bu-khemmasc-n-1 lepcis-magna-n-1 lepcis-magna-n-15 lepcis-magna-n-66
    ain-el-kebch-n-1 constantine-n-26 constantine-g-1 guelaat-bou-sba-n-1 henchir-bou-atfan-n-1 kef-bezioun-n-2
    bekalta-n-1 bordj-helal-n-1 carthage-n-4 hr-maktar-n-1 hr-maktar-n-40 teboursouk-n-2 tunisa-ou-n-12
    holt-n-1
  ].freeze

  def conformance_adapter = KLASS.new(pause: 0)
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "neopunic-jongeling"

  def document(id)
    @documents ||= KLASS.new.discover(FIXTURES).to_h { |ref| [ref.id, KLASS.new.parse(ref)] }
    @documents.fetch("#{BASE}:#{id}")
  end

  def test_manifest_is_attribution_and_credits_jongeling
    manifest = KLASS.manifest
    assert_equal "attribution", manifest.license_class
    assert_match(/Jongeling/, manifest.credit)
    assert_match(/no licence/i, manifest.license)
  end

  def test_one_document_per_text_with_legible_text
    assert_equal(IDS.map { |id| "#{BASE}:#{id}" }.sort, KLASS.new.discover(FIXTURES).map(&:id).sort)
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty KLASS.new.discover(dir).to_a }
  end

  # Every text() entry is a document or a counted skip; the rejected grains
  # (pictures, place list, concordance, coins, line drawings) are skipped
  # by rule when present.
  def test_every_entry_is_accepted_or_skipped_by_rule
    skips = KLASS.new.discovery_skips(FIXTURES)
    assert_equal 0, skips.unrecognized, skips.notes.inspect
    assert_equal 19 + 5, skips.skipped_by_rule, skips.notes.inspect
    entries = KLASS.new.census(FIXTURES)
    assert_equal 55, entries.fetch(:texts)
    assert_equal IDS.size + 19, entries.fetch(:texts)
  end

  # IRT holds the Neo-Punic of these bilinguals in its own division: the
  # entry citing that IRT number is skipped, naming its twin.
  def test_twins_of_held_irt_editions_are_skipped_naming_the_twin
    notes = KLASS.new.discovery_skips(FIXTURES).notes
    assert_includes notes, "texts/libya: Lepcis Magna N 4: twin of urn:nabu:irt:irt0655 (IRT 655), " \
                           "whose edition holds the Neo-Punic"
    assert(notes.any? { |n| n.start_with?("texts/libya: Lepcis Magna N 17a: twin of urn:nabu:irt:irt0321") })
    assert(notes.any? { |n| n.include?("Lepcis Magna N 17b: twin of urn:nabu:irt:irt0321") && n.include?("irt0322") })
    # IRT 349's held edition carries only the Latin: no twin.
    assert_includes document("lepcis-magna-n-1").metadata.fetch("sigla").fetch("IRT"), "349"
  end

  def test_texts_without_a_reading_are_skipped_by_rule
    notes = KLASS.new.discovery_skips(FIXTURES).notes
    assert_includes notes, "texts/malta: Malta N 10: no transcription on the site — it points to " \
                           "Garbini 1965, p. 86, tav. 40, 4."
    assert_includes notes, "texts/malta: Malta N 2: no text read — unreadable signs and traces"
    assert_includes notes, "texts/libya: Lepcis Magna N 67: no text read — unreadable"
    assert_includes notes, "texts/tunisia: Bordj Bou Chateur N 1: no sign read — ...................."
    assert(notes.any? { |n| n.start_with?("other/maltapic.html: skipped by rule") })
    assert(notes.any? { |n| n.start_with?("other/MaltaN4.GIF: skipped by rule") })
  end

  # The transliteration as upstream's own page script renders it; the
  # personal-name marks dropped from the text and kept as names; the
  # Phoenician letters beside each line.
  def test_punic_lines_decode_as_the_page_script_does
    doc = document("el-amruni-n-1")
    assert_equal "xpu", doc.language
    assert_equal "El-Amruni N 1", doc.title
    first = doc.first
    assert_equal "#{BASE}:el-amruni-n-1:1", first.urn
    assert_equal "xpu", first.language
    assert_equal "lᶜl[nm] ᵓrᵓpᵓm š ᶜpwlᵓẙ", first.text
    assert_equal 5, doc.count
    assert_includes doc.metadata.fetch("names"), "ᶜpwlᵓẙ"
    kef = document("kef-bezioun-n-2")
    assert_equal "𐤈𐤍𐤀 𐤏𐤁𐤍 𐤆", kef.first.annotations.fetch("phoenician")
  end

  # Times New Roman spans are the editor's words: out of the line, kept as notes.
  def test_editor_notes_leave_the_line
    maktar = document("hr-maktar-n-1")
    assert_equal(%w[1 3], maktar.map { |p| p.urn.split(":").last })
    assert_includes maktar.metadata.fetch("notes"), "CRES."
    assert_equal ["(punic ??)"], document("bekalta-n-1").metadata.fetch("notes")
  end

  def test_block_labels_prefix_their_lines
    assert_equal(%w[a.1 a.2 b.1], document("gasr-doga-n-1").map { |p| p.urn.split(":").last })
  end

  # Bilinguals: Latin, Greek and Libyan each in their own lane; a G-series
  # text is Punic in Greek letters.
  def test_other_scripts_ride_their_own_lanes
    ain = document("ain-el-kebch-n-1")
    libyan = ain.select { |p| p.language == "nxm" }
    assert_equal "ZNN RÇH", libyan.first.text
    assert_equal "#{BASE}:ain-el-kebch-n-1:lib.1", libyan.first.urn
    greek = document("constantine-g-1")
    assert_equal ["xpu-Grek"], greek.map(&:language).uniq
    assert_equal "λαδουν λυ βαλ αμουν", greek.first.text
    assert_equal "#{BASE}:constantine-g-1:grc.1", greek.first.urn
    assert_equal ["nxm"], document("constantine-n-26").map(&:language)
  end

  # The corpus is Jongeling's Handbook of Neo-Punic Inscriptions: its own
  # scope is the Punic written after the fall of Carthage, so the source's
  # Punic resolves onto the registry's Neo-Punic stage (the Greek-letter
  # G-series keeps its surface), and the Libyan lines' nxm is the
  # registry's Numidian node.
  def test_the_punic_resolves_onto_neo_punic_and_the_libyan_onto_numidian
    lects = Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"),
                             overrides_path: File.join(Nabu::Config::PROJECT_ROOT, "config", "lect_overrides.yml"))
    assert_equal "xpu:neo", lects.resolve("xpu", source: "neopunic-jongeling")
    assert_equal "xpu:neo~grek", lects.resolve("xpu-Grek", source: "neopunic-jongeling")
    assert_equal "nxm", lects.resolve("nxm", source: "neopunic-jongeling")
    refute_nil lects.lect("nxm"), "Numidian is a registry node"
  end

  # The one stray byte of the Tunisian page is IBM437 (DOS) Ç — the letter
  # the Algerian page writes as &Ccedil; in the same Libyan formula.
  def test_a_non_utf8_page_reads_as_ibm437
    tebour = document("teboursouk-n-2")
    assert_equal "MSTRT [ ] RÇH", tebour.find { |p| p.language == "nxm" }.text
    assert_includes document("hr-maktar-n-40").metadata.fetch("bibliography"), "Hoftijzer 1963, p. 93f., n° 9"
  end

  def test_bibliography_and_sigla_ride_as_metadata
    meta = document("el-amruni-n-1").metadata
    assert_equal ["Lidzbarski 1898, p. 435, 3 Bb, Taf. xvi, 5", "KAI 117"], meta.fetch("bibliography")
    assert_equal({ "KAI" => ["117"] }, meta.fetch("sigla"))
    # Joins: a lettered text to its number, Henchir to Hr., upstream's typo.
    assert_equal ["IPT 75"], document("lepcis-magna-n-66").metadata.fetch("bibliography")
    assert document("henchir-bou-atfan-n-1").metadata.key?("bibliography")
    assert document("tunisa-ou-n-12").metadata.key?("bibliography")
    refute document("guelaat-bou-sba-n-1").metadata.key?("bibliography")
  end

  def test_place_is_the_site_and_the_country_page
    assert_equal({ "ancient" => "Lepcis Magna", "country" => "Libya" }, document("lepcis-magna-n-1").metadata["place"])
    assert_equal({ "ancient" => "Bu Khemmàsc", "country" => "Libya" }, document("bu-khemmasc-n-1").metadata["place"])
    assert_equal({ "country" => "Tunisia" }, document("tunisa-ou-n-12").metadata["place"])
    assert_equal({ "ancient" => "Holt", "country" => "Wales" }, document("holt-n-1").metadata["place"])
  end

  def test_commentary_and_drawing_ride_as_metadata
    holt = document("holt-n-1").metadata
    assert_match(/Neo-Punic representation of the Latin personal nam Macrinus/, holt.fetch("commentary"))
    assert_match(/mᶜqrynᵓ/, holt.fetch("commentary"))
    assert_equal "https://www.punic.co.uk/phoenician/neopunic-inscr/line-drawings/HoltN1.GIF", holt.fetch("drawing")
  end

  def test_fetch_takes_the_pages_and_their_commentaries
    Dir.mktmpdir do |dir|
      stub_site
      report = KLASS.new(pause: 0, countries: { "wales" => "Wales", "malta" => "Malta" }).fetch(dir)
      assert File.file?(File.join(dir, "texts/wales/wales.html"))
      assert File.file?(File.join(dir, "bib/malta/maltabib.html"))
      assert File.file?(File.join(dir, "comment/HoltN1/HoltN1.html"))
      assert_match(/29 texts on 2 pages/, report.notes)
      assert_equal 17, KLASS.new.discover(dir).count
    end
  end

  private

  def stub_site
    base = KLASS::BASE
    { "nptxts/wales.html" => "texts/wales/wales.html", "nptxts/walesbib.html" => "bib/wales/walesbib.html",
      "nptxts/malta.html" => "texts/malta/malta.html", "nptxts/maltabib.html" => "bib/malta/maltabib.html",
      "comment/HoltN1.html" => "comment/HoltN1/HoltN1.html" }.each do |remote, local|
      stub_request(:get, "#{base}#{remote}").to_return(status: 200, body: File.binread(File.join(FIXTURES, local)))
    end
  end
end
