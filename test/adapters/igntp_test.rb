# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "digest"

# IGNTP — transcriptions of the Greek manuscripts of Ephesians (eData record
# 1109). Fixture ground truth (retrieved 2026-12-20, test/fixtures/igntp/
# README.md): seven real transcriptions under eph/ — P92 whole; 012, 1838,
# 075S, 2008 and L156 trimmed to the verses that carry the title and
# colophon, margins, interleaved page-split parts, a supplement, a
# dittography and a lectionary's repeated readings; 1837 trimmed, one of the
# six whose header reads CC BY-NC-SA (class nc per document). The rejected
# grain, the ECM base text, is a restricted specimen under
# local/fixtures/igntp/eph/.
class IgntpTest < Minitest::Test
  include StoreTestDB
  include AdapterConformance

  SLUG = "igntp"
  ADAPTER = Nabu::Adapters::Igntp
  FIXTURES = File.expand_path("../fixtures/igntp", __dir__)
  LOCAL = Nabu::TestSupport.local_fixtures(SLUG)
  URN = "urn:nabu:igntp:eph:"

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = SLUG

  def adapter(**knobs) = ADAPTER.new(**knobs)

  def document(slug)
    ref = adapter.discover(FIXTURES).find { |r| r.id == "#{URN}#{slug}" }
    refute_nil ref, "no ref for #{slug}"
    adapter.parse(ref)
  end

  # --- manifest + registration -----------------------------------------------

  def test_manifest_is_cc_by_attribution_and_credits_the_igntp
    manifest = ADAPTER.manifest
    assert_equal SLUG, manifest.id
    assert_equal "attribution", manifest.license_class
    assert_match(%r{Creative Commons Attribution 4\.0.*creativecommons\.org/licenses/by/4\.0}, manifest.license)
    assert_match(/157 files are CC BY 4\.0; six .* by-nc-sa.* \(class nc\)\. The ECM base text is not used/,
                 manifest.license)
    assert_includes manifest.credit, "International Greek New Testament Project"
    assert_includes manifest.credit, "10.25500/edata.bham.00001109"
    assert_equal "ntvmr-tei", manifest.parser_family, "the ntvmr family — the same IGNTP encoding"
  end

  def test_registered_and_wired
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry.each_source.find { |source| source.slug == SLUG }
    refute_nil entry
    assert entry.wired, "wired after the verified first sync of 2026-12-20"
  end

  # --- discover ----------------------------------------------------------------

  def test_discover_mints_one_document_per_manuscript_by_its_ga_number
    ids = adapter.discover(FIXTURES).map(&:id).sort
    assert_equal %w[012 075s 1837 1838 2008 l156 p92].map { |slug| "#{URN}#{slug}" }, ids
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal [0, 0], [skips.skipped_by_rule, skips.unrecognized], skips.notes.inspect
  end

  def test_a_stray_file_beside_the_transcriptions_is_unrecognized
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "eph"), dir)
      File.write(File.join(dir, "eph", "Ephesians-synopsis.xml"), "")
      File.write(File.join(dir, "notes.txt"), "")
      skips = adapter.discovery_skips(dir)
      assert_equal 2, skips.unrecognized
      assert(skips.notes.any? { |note| note.start_with?("eph/Ephesians-synopsis.xml: not an NT_GRC_") })
      assert_includes skips.notes, "notes.txt: non-corpus file"
    end
  end

  # --- parse -------------------------------------------------------------------

  def test_p92_is_a_papyrus_with_its_holding_and_verse_passages
    doc = document("p92")
    assert_equal "GA P92, Ephesians (Cairo, Museum of Egyptian Antiquities, P. Narmuthis inv. 69.39a+69.229a)",
                 doc.title
    assert_equal "grc", doc.language
    meta = doc.metadata
    assert_equal %w[P92 10092 papyrus eph], meta.values_at("ga", "liste_doc_id", "category", "book")
    assert_equal({ "category" => { "values" => ["papyrus"] } }, meta["facets"])
    assert_equal 6, meta["verses"]
    assert_equal "(C) 2020 Institut für Neutestamentliche Textforschung.", meta["copyright"]
    assert_equal "https://edata.bham.ac.uk/1109/", meta["record"]
    tails = doc.passages.map { |p| p.urn.delete_prefix("#{URN}p92:") }
    assert_equal %w[eph.1.11 eph.1.12 eph.1.13 eph.1.19 eph.1.20 eph.1.21], tails
    first = doc.passages.first
    assert first.text.start_with?("[…] εν ω εκληρωθημεν"), "the first hand, NA28 restorations read through"
    assert_equal "EPH 1.11", first.annotations["tokens"].first["citation_part"]
  end

  def test_the_header_credits_the_transcribers_and_names_the_hands
    meta = document("012").metadata
    assert_equal "majuscule", meta["category"]
    assert_equal %w[firsthand corrector], meta["hands"]
    assert_includes meta["credits"], { "resp" => "Transcribed by", "name" => "Maria Ester Portokali" }
    assert_equal "Sächsische Landesbibliothek", meta["repository"]
    assert_match(/\AAttribution 4\.0 International \(CC BY 4\.0\)/, meta["license_statement"])
    assert_equal 4, meta["verses"], "the title and colophon are passages but not verses"
  end

  def test_a_supplement_is_its_own_document_beside_its_manuscript
    doc = document("075s")
    assert_equal %w[075S 20075 075 majuscule], doc.metadata.values_at("ga", "liste_doc_id", "supplement_of", "category")
    assert_equal "#{URN}075s:eph.inscriptio", doc.passages.first.urn
  end

  def test_a_lectionary_counts_its_further_occurrences
    meta = document("l156").metadata
    assert_equal %w[lectionary 4], [meta["category"], meta["verses"].to_s]
    assert_equal 5, meta["occurrences"]
  end

  def test_a_header_naming_another_manuscript_is_refused
    Dir.mktmpdir do |dir|
      FileUtils.mkdir_p(File.join(dir, "eph"))
      FileUtils.cp(File.join(FIXTURES, "eph", "NT_GRC_012_Eph.xml"), File.join(dir, "eph", "NT_GRC_013_Eph.xml"))
      ref = adapter.discover(dir).first
      error = assert_raises(Nabu::ParseError) { adapter.parse(ref) }
      assert_match(/names GA "012", the file name 013/, error.message)
    end
  end

  def test_a_noncommercial_header_carries_class_nc_on_its_document
    doc = document("1837")
    assert_equal "nc", doc.license_override, "the header's CC BY-NC-SA, the stricter statement, per document"
    assert_equal "Available for noncommercial re-use provided attribution is made to the original creators and " \
                 "the subsequent derivative is licensed as ShareAlike (Creative Commons by-nc-sa)",
                 doc.metadata["license_statement"]
    assert_equal(%w[eph.1.1 eph.1.2], doc.passages.map { |p| p.urn.delete_prefix("#{URN}1837:") })
    assert_nil document("012").license_override, "a CC BY header keeps the source class"
  end

  # --- the rejected grain (restricted specimen) ----------------------------------

  def test_the_base_text_is_skipped_by_rule
    require_local!
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "eph"), dir)
      FileUtils.cp(Dir.glob(File.join(LOCAL, "eph", "*.xml")), File.join(dir, "eph"))
      assert_equal 7, adapter.discover(dir).count
      skips = adapter.discovery_skips(dir)
      assert_equal [1, 0], [skips.skipped_by_rule, skips.unrecognized]
      assert(skips.notes.any? { |note| note.start_with?("eph/NT_GRC_basetext_Eph.xml: the ECM base text") })
    end
  end

  # --- fetch -------------------------------------------------------------------

  def test_fetch_unpacks_only_the_transcriptions_and_records_the_pin
    body, sha = zip
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      report = adapter(pin: sha, members: 7).fetch(workdir)
      assert_equal sha, report.sha
      assert_match(%r{7 transcriptions unpacked into eph/}, report.notes)
      assert_equal 7, Dir.glob(File.join(workdir, "eph", "NT_GRC_*_Eph.xml")).size
      assert_equal %w[.igntp-fetch.json eph], Dir.children(workdir).sort, "no .git/, .DS_Store or __MACOSX/"
      state = JSON.parse(File.read(File.join(workdir, ".igntp-fetch.json")))
      assert_equal [sha, ADAPTER::DOI, 7], state.values_at("sha256", "doi", "members")
      assert_equal File.binread(File.join(FIXTURES, "eph", "NT_GRC_P92_Eph.xml")),
                   File.binread(File.join(workdir, "eph", "NT_GRC_P92_Eph.xml"))
    end
  end

  def test_a_held_deposit_is_reused_without_a_request
    body, sha = zip
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      adapter(pin: sha, members: 7).fetch(workdir)
      WebMock.reset!
      report = adapter(pin: sha, members: 7).fetch(workdir)
      assert_match(/held deposit reused \(7 transcriptions/, report.notes)
      assert_not_requested :get, ADAPTER::ZIP_URL
    end
  end

  def test_a_zip_missing_the_pin_writes_nothing
    body, = zip
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter(members: 7).fetch(workdir) }
      assert_match(/misses the sha256 pin/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  def test_a_zip_short_of_the_deposit_count_installs_nothing
    body, sha = zip
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter(pin: sha).fetch(workdir) }
      assert_match(/holds 7 NT_GRC_\*_Eph\.xml member\(s\), the deposit 164/, error.message)
      assert_empty Dir.children(workdir)
    end
  end

  def test_a_held_file_with_other_bytes_goes_to_the_attic_before_it_is_replaced
    body, sha = zip
    stub_request(:get, ADAPTER::ZIP_URL).to_return(status: 200, body: body)
    Dir.mktmpdir do |workdir|
      held = File.join(workdir, "eph", "NT_GRC_P92_Eph.xml")
      FileUtils.mkdir_p(File.dirname(held))
      File.write(held, "an older copy")
      report = adapter(pin: sha, members: 7).fetch(workdir)
      assert_match(/atticked 1/, report.notes)
      assert_equal "an older copy", File.read(File.join(workdir, ".attic", "eph", "NT_GRC_P92_Eph.xml"))
      assert_equal File.binread(File.join(FIXTURES, "eph", "NT_GRC_P92_Eph.xml")), File.binread(held)
    end
  end

  def test_the_probe_is_liveness_on_the_deposit_zip
    target = ADAPTER.http_probe_targets.first
    assert_equal :http_zip, ADAPTER.remote_probe_strategy
    assert_equal ADAPTER::ZIP_URL, target.zip_url
    assert target.liveness_only
  end

  private

  def require_local!
    return if Nabu::TestSupport.local_fixtures?(SLUG)

    skip "#{SLUG} restricted specimen absent (the base text's header reserves its text to the German " \
         "Bible Society) — bytes live in local/fixtures/, never in git"
  end

  # The deposit's shape in miniature: the seven fixture transcriptions under
  # ecm_ephesians/ beside the non-text members the real zip carries (a .git
  # repository, a .DS_Store, __MACOSX AppleDouble forks) → [body, sha256].
  def zip
    @zip ||= Dir.mktmpdir do |tmp|
      top = File.join(tmp, "stage", "ecm_ephesians")
      FileUtils.mkdir_p(File.join(top, ".git"))
      FileUtils.cp(Dir.glob(File.join(FIXTURES, "eph", "*.xml")), top)
      File.write(File.join(top, ".git", "HEAD"), "ref: refs/heads/main\n")
      File.write(File.join(top, ".DS_Store"), "")
      junk = File.join(tmp, "stage", "__MACOSX", "ecm_ephesians")
      FileUtils.mkdir_p(junk)
      File.write(File.join(junk, "._NT_GRC_P92_Eph.xml"), "")
      archive = File.join(tmp, "deposit.zip")
      Dir.chdir(File.join(tmp, "stage")) { Nabu::Shell.run("zip", "-qr", archive, "ecm_ephesians", "__MACOSX") }
      body = File.binread(archive)
      [body, Digest::SHA256.hexdigest(body)]
    end
  end
end
