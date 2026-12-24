# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# SKVR adapter tests: the Finnish Literature Society's Old Poems of the
# Finnish People from github.com/sks190/SKVR, one document per recorded
# item of the sup_skvr_ volume files, against a documented trim of four
# volumes (test/fixtures/skvr/README.md). No network: fetch runs against a
# local git repo.
class SkvrTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("skvr")

  URNS = %w[
    urn:nabu:skvr:01100030 urn:nabu:skvr:01100080 urn:nabu:skvr:02100010 urn:nabu:skvr:02100310
    urn:nabu:skvr:03100080 urn:nabu:skvr:14100010 urn:nabu:skvr:14100170
  ].freeze

  def conformance_adapter
    Nabu::Adapters::Skvr.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "skvr"
  end

  def adapter
    @adapter ||= Nabu::Adapters::Skvr.new
  end

  def document(urn)
    adapter.parse(adapter.discover(FIXTURES).find { |ref| ref.id == urn })
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_is_cc_by_with_the_societys_credit
    manifest = Nabu::Adapters::Skvr.manifest
    assert_equal "skvr", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "https://github.com/sks190/SKVR", manifest.upstream_url
    assert_equal "runosong-xml", manifest.parser_family
    assert_includes manifest.license, "Creative Commons Attribution 4.0"
    assert_includes manifest.credit, "Suomalaisen Kirjallisuuden Seura"
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_textful_item_of_the_taken_grain
    refs = adapter.discover(FIXTURES).to_a
    assert_equal URNS, refs.map(&:id)
    assert(refs.all? { |ref| File.basename(ref.path).start_with?("sup_skvr_") })
  end

  def test_rejected_grain_and_textless_items_are_counted_by_rule
    skips = adapter.discovery_skips(FIXTURES)
    assert_equal 2, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert(skips.notes.any? { |note| note.start_with?("skvr_14.xml: skipped by rule") })
    assert(skips.notes.any? { |note| note.start_with?("skvr02103390: skipped by rule") })
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir { |dir| assert_empty adapter.discover(dir).to_a }
  end

  # --- parse ------------------------------------------------------------------

  def test_a_viena_poem_parses_line_by_line_with_numbers_and_notes
    doc = document("urn:nabu:skvr:01100030")
    assert_equal "krl", doc.language
    assert_equal "SKVR I1 3", doc.title
    assert_equal 43, doc.size
    fourth = doc.passages[3]
    assert_equal "urn:nabu:skvr:01100030:4", fourth.urn
    assert_equal "Jo tulou nüt Pohjom purzi,", fourth.text
    assert_equal({ "line" => "260" }, fourth.annotations)
    noted = doc.passages[10]
    assert_equal "Nebä mestazi merehi,†", noted.text
    assert_equal ["#1† merehgi."], noted.annotations["notes"]
    assert_equal "prose", doc.passages[-2].annotations["kind"]
    assert_equal "[Alkupuoli Kilpakosintaa, ks. n. 433.]", doc.passages[-1].text
    assert_equal "editorial", doc.passages[-1].annotations["kind"]
  end

  def test_metadata_carries_place_collector_date_and_type
    meta = document("urn:nabu:skvr:01100030").metadata
    assert_equal "Kellovaara", meta["place"]
    assert_equal "Jyskyjärvi", meta["parish"]
    assert_equal "Viena", meta["county"]
    assert_equal "Borenius, A. A.", meta["collector_name"]
    assert_equal "Miihkalińe Simana.", meta["informant"]
    assert_equal({ "not_before" => 1872, "not_after" => 1872, "raw" => "- 15/8 1872" }, meta["date"])
    assert_equal ["t010100_3100"], meta["types"]
    assert_equal ["Sammon ryöstö"], meta["song_types"]
    assert_equal ["1. Kertovat runot"], meta["genre"]
  end

  def test_language_follows_the_place_key
    languages = URNS.to_h { |urn| [urn, document(urn).language] }
    assert_equal "krl", languages["urn:nabu:skvr:01100080"] # Kiimaisjärvi, a Karelian-proper parish
    assert_equal "olo", languages["urn:nabu:skvr:02100010"] # Tulemajärvi, Aunus
    assert_equal "krl", languages["urn:nabu:skvr:02100310"] # Repola
    assert_equal "urj-fin", languages["urn:nabu:skvr:03100080"] # Narvusi, Ingria — declared coarse
    assert_equal "fi", languages["urn:nabu:skvr:14100010"] # Myrskylä, Uusimaa
  end

  def test_caption_names_the_title_and_two_types_two_classes
    doc = document("urn:nabu:skvr:14100170")
    assert_equal "SKVR XIV 17: Paimenen laulu", doc.title
    assert_equal "caption", doc.passages.first.annotations["kind"]
    assert_equal ["3. Erilaisissa tilanteissa", "1. Kertovat runot"], doc.metadata["genre"]
    assert_equal ["t010100_0850"], doc.metadata["minor_types"]
  end

  def test_a_note_call_leaves_the_line_and_its_note_rides_on_it
    doc = document("urn:nabu:skvr:14100010")
    line = doc.passages.find { |passage| passage.text.start_with?("Lupas") }
    assert_equal "Lupas liattaa (likan) kotija,", line.text
    assert_match(/\A#1 liattaa = johdattaa/, line.annotations["notes"].first)
    assert_equal "Salminen, V.", doc.metadata["collector"]
  end

  # --- fetch (local git only, no network) ---------------------------------------

  def test_fetch_clones_then_pulls_and_returns_report
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      workdir = File.join(root, "work")
      local = pointing_at(upstream)
      report = local.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert File.directory?(File.join(workdir, ".git"))
      assert_equal URNS, local.discover(workdir).map(&:id)
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      local = pointing_at(File.join(root, "does-not-exist"))
      assert_raises(Nabu::FetchError) { local.fetch(File.join(root, "work")) }
    end
  end

  # --- registry ---------------------------------------------------------------

  def test_registry_resolves_skvr
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["skvr"]
    refute_nil entry
    assert_equal Nabu::Adapters::Skvr, entry.adapter_class
    assert entry.wired, "skvr is wired since its verified first sync (2026-12-24)"
  end

  private

  def pointing_at(upstream)
    local = Nabu::Adapters::Skvr.new
    local.define_singleton_method(:repo_url) { upstream }
    local
  end

  def make_git_repo(dir)
    FileUtils.mkdir_p(dir)
    git(dir, "init", "-q")
    Dir.glob(File.join(FIXTURES, "*")).each { |path| FileUtils.cp(path, dir) }
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
