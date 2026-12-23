# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# SBLGNT adapter tests (P11-5): Faithlife/SBLGNT's per-book plain-text files
# under data/sblgnt/text/, one document per book. Includes the shared
# AdapterConformance suite against the checked-in fixtures (Mark 1:1-2:12
# trim, John 1:1-18 trim, 3John whole). No network: fetch runs against a
# local git repo.
class SblgntTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("sblgnt")

  BOOK_URNS = %w[urn:nabu:sblgnt:3john urn:nabu:sblgnt:john urn:nabu:sblgnt:mark].freeze

  def conformance_adapter
    Nabu::Adapters::Sblgnt.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "sblgnt"
  end

  # --- manifest ---------------------------------------------------------------

  def test_manifest_identifies_the_sblgnt_source
    manifest = Nabu::Adapters::Sblgnt.manifest
    assert_equal "sblgnt", manifest.id
    assert_equal "CC BY 4.0", manifest.license
    assert_equal "attribution", manifest.license_class
    assert_equal "https://github.com/Faithlife/SBLGNT", manifest.upstream_url
    assert_equal "sblgnt-tsv", manifest.parser_family
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_mints_one_ref_per_book_file_sorted_by_urn
    refs = Nabu::Adapters::Sblgnt.new.discover(FIXTURES).to_a
    assert_equal BOOK_URNS, refs.map(&:id)
    assert(refs.all? { |r| r.source_id == "sblgnt" && r.metadata["language"] == "grc" })
  end

  def test_discover_peeks_greek_titles_from_the_first_line
    titles = Nabu::Adapters::Sblgnt.new.discover(FIXTURES).to_h { |r| [r.id, r.metadata["title"]] }
    assert_equal "ΚΑΤΑ ΜΑΡΚΟΝ", titles.fetch("urn:nabu:sblgnt:mark")
    assert_equal "ΙΩΑΝΝΟΥ Γ", titles.fetch("urn:nabu:sblgnt:3john")
  end

  def test_discover_of_an_unfetched_workdir_yields_nothing
    Dir.mktmpdir do |dir|
      assert_empty Nabu::Adapters::Sblgnt.new.discover(dir).to_a
    end
  end

  # --- parse ------------------------------------------------------------------

  def test_parse_round_trips_mark_at_verse_grain
    adapter = Nabu::Adapters::Sblgnt.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:sblgnt:mark" }
    document = adapter.parse(ref)
    assert_equal "urn:nabu:sblgnt:mark", document.urn
    assert_equal "grc", document.language
    assert_equal 57, document.size
    assert_equal "Ἀρχὴ τοῦ εὐαγγελίου Ἰησοῦ ⸀χριστοῦ.", document.first.text
    refute_nil(document.find { |p| p.urn == "urn:nabu:sblgnt:mark:2.3" })
  end

  # P110-4 (the sidecar harvest): the repo's own sblgntapp critical
  # apparatus joins the held verses as passage annotations — variant
  # readings with witness sigla (WH Treg NA27/NA28 RP), verbatim, keyed
  # by the verse refs the apparatus itself states ("3 John 1:4" → :1.4).
  # A book without an apparatus file (none exists for it in the fixture)
  # parses exactly as before.
  def test_apparatus_notes_ride_their_verses_as_annotations
    adapter = Nabu::Adapters::Sblgnt.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:sblgnt:3john" }
    document = adapter.parse(ref)

    verse = document.find { |p| p.urn == "urn:nabu:sblgnt:3john:1.4" }
    # Upstream sets NO-BREAK SPACES around the "]" bracket, after "•" and
    # after the omission dash — kept verbatim, canonical means canonical.
    assert_equal ["4 χαράν Treg NA28 RP ] χάριν WH",
                  "• τῇ WH Treg NA27 ] – NA28 RP"].map { |n| Nabu::Normalize.nfc(n) },
                 verse.annotations["apparatus"]
    single = document.find { |p| p.urn == "urn:nabu:sblgnt:3john:1.5" }
    assert_equal [Nabu::Normalize.nfc("5 τοῦτο WH Treg NA28 ] εἰς τοὺς RP")],
                 single.annotations["apparatus"]
    unnoted = document.find { |p| p.urn == "urn:nabu:sblgnt:3john:1.1" }
    refute unnoted.annotations.key?("apparatus"), "verses without variants carry no apparatus key"
    assert_equal 8, document.count { |p| p.annotations.key?("apparatus") },
                 "the eight noted verses of 3 John all carry their apparatus"
  end

  def test_book_without_apparatus_file_parses_unannotated
    adapter = Nabu::Adapters::Sblgnt.new
    ref = adapter.discover(FIXTURES).find { |r| r.id == "urn:nabu:sblgnt:mark" }
    document = adapter.parse(ref)
    assert(document.none? { |p| p.annotations.key?("apparatus") })
  end

  # --- fetch (local git only, no network) ---------------------------------------

  def test_fetch_clones_then_pulls_and_returns_report
    Dir.mktmpdir do |root|
      upstream = File.join(root, "upstream")
      make_git_repo(upstream)
      workdir = File.join(root, "work")
      adapter = sblgnt_pointing_at(upstream)

      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert File.directory?(File.join(workdir, ".git")), "repo must be cloned"
      assert_equal report.sha, adapter.fetch(workdir).sha
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      adapter = sblgnt_pointing_at(File.join(root, "does-not-exist"))
      assert_raises(Nabu::FetchError) { adapter.fetch(File.join(root, "work")) }
    end
  end

  # --- registry round-trip -------------------------------------------------------

  def test_registry_resolves_sblgnt_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["sblgnt"]
    refute_nil entry, "sblgnt must be registered in config/sources/"
    assert_equal Nabu::Adapters::Sblgnt, entry.adapter_class
    assert entry.wired, "sblgnt is live (owner sign-off 2026-07-10 after first sync + eyeball)"
    assert_equal Nabu::Adapters::Sblgnt.manifest, entry.manifest
  end

  # Each book carries its sblgnt stem in metadata "book" — the key the
  # composition-era rows of config/work_eras.yml read (the rp-byzantine
  # book rows, same_as): the timeline bands the book to its attributed
  # composition era, class composition.
  def test_every_book_dates_to_its_composition_era
    adapter = Nabu::Adapters::Sblgnt.new
    adapter.discover(FIXTURES).each do |ref|
      document = adapter.parse(ref)
      stem = ref.id.split(":").last
      assert_equal stem, document.metadata["book"], "#{ref.id}: the work_eras key"
      not_before, not_after, raw, precision, date_class =
        Nabu::Store::TimelineBuilder::MetadataDates.work_era(document.metadata, "sblgnt")
      era = Nabu::WorkEras.default.lookup("rp-byzantine", stem)
      assert_equal [era.band[0], era.band[1], "era", "composition"], [not_before, not_after, precision, date_class]
      assert_includes raw, "attributed composition era"
    end
    assert_equal :work_era, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("sblgnt")
  end

  private

  def sblgnt_pointing_at(upstream)
    adapter = Nabu::Adapters::Sblgnt.new
    adapter.define_singleton_method(:repo_url) { upstream }
    adapter
  end

  def make_git_repo(dir)
    text_dir = File.join(dir, "data", "sblgnt", "text")
    FileUtils.mkdir_p(text_dir)
    git(dir, "init", "-q")
    FileUtils.cp(File.join(FIXTURES, "data", "sblgnt", "text", "3John.txt"), text_dir)
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
