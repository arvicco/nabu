# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# PROIEL Treebank adapter tests (P3-4). The adapter composes ProielParser with
# the proiel-treebank repo's flat *.xml layout: discover peeks each file's
# <source> header (id/language/title), parse delegates to ProielParser, fetch
# holds the proiel/ subtree of the release repository (and relocates a clone
# of the old per-project repository once). Includes the shared
# AdapterConformance suite against the checked-in fixture. No network: fetch
# runs against local git repos in a tmpdir plus a Shell-failure path.
class ProielTest < Minitest::Test
  include AdapterConformance

  FIXTURES = File.expand_path("../fixtures/proiel", __dir__)

  # --- AdapterConformance hooks -------------------------------------------

  def conformance_adapter
    Nabu::Adapters::Proiel.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "proiel"
  end

  # --- manifest -----------------------------------------------------------

  def test_manifest
    manifest = Nabu::Adapters::Proiel.manifest
    assert_equal "proiel", manifest.id
    assert_equal "PROIEL Treebank", manifest.name
    assert_equal "nc", manifest.license_class
    assert_equal "CC BY-NC-SA 4.0 (release README and every per-source header)", manifest.license
    assert_equal "https://github.com/syntacticus/syntacticus-treebank-data", manifest.upstream_url
    assert_equal "proiel", manifest.parser_family
  end

  def test_fetch_declarations_name_the_release_subtree_and_the_old_repository
    adapter = Nabu::Adapters::Proiel.new
    assert_equal "20230428", adapter.send(:upstream_ref)
    assert_equal "proiel", adapter.send(:upstream_subtree)
    assert_equal "https://github.com/proiel/proiel-treebank", adapter.send(:relocated_from)
  end

  def test_instance_manifest_agrees_with_class_manifest
    assert_equal Nabu::Adapters::Proiel.manifest, Nabu::Adapters::Proiel.new.manifest
  end

  # --- discover -----------------------------------------------------------

  def test_discover_yields_one_ref_with_source_derived_urn_and_metadata
    refs = Nabu::Adapters::Proiel.new.discover(FIXTURES).to_a
    assert_equal 1, refs.size
    ref = refs.first
    assert_equal "urn:nabu:proiel:cic-off", ref.id
    assert_equal "proiel", ref.source_id
    assert_equal "lat", ref.metadata["language"]
    assert_equal "De officiis", ref.metadata["title"]
    assert File.absolute_path?(ref.path), "path must be absolute: #{ref.path.inspect}"
    assert File.file?(ref.path)
  end

  def test_discover_skips_files_without_a_source_element
    Dir.mktmpdir do |root|
      FileUtils.cp(File.join(FIXTURES, "cic-off-head15.xml"), root)
      # A stray non-treebank .xml (no <source>) must be skipped, not error.
      File.write(File.join(root, "not-a-treebank.xml"), "<config><setting>x</setting></config>\n")
      refs = Nabu::Adapters::Proiel.new.discover(root).to_a
      assert_equal ["urn:nabu:proiel:cic-off"], refs.map(&:id)
    end
  end

  # --- parse round-trip ---------------------------------------------------

  def test_parse_delegates_to_proiel_parser_and_urn_matches_ref
    adapter = Nabu::Adapters::Proiel.new
    ref = adapter.discover(FIXTURES).first
    document = adapter.parse(ref)
    assert_equal ref.id, document.urn
    assert_equal 18, document.size
    assert_equal "lat", document.language
    assert_equal "De officiis", document.title
  end

  # --- fetch (local git only, no network) ---------------------------------

  # A fresh clone holds the release's proiel/ subtree at the workdir root
  # (the sibling torot/ never materializes) and pins the upstream commit.
  def test_fetch_clones_the_release_subtree_then_pulls_and_returns_report
    Dir.mktmpdir do |root|
      release = make_git_repo(File.join(root, "release"), release_files, tag: "20230428")
      workdir = File.join(root, "work")
      adapter = proiel_pointing_at(release, old: File.join(root, "old"))

      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_instance_of Time, report.fetched_at
      assert File.directory?(File.join(workdir, ".git")), "repo must be cloned"
      assert_equal git(release, "rev-parse", "20230428^{commit}"), report.sha
      assert_equal ["urn:nabu:proiel:cic-off"], adapter.discover(workdir).map(&:id)
      refute Dir.exist?(File.join(workdir, "torot")), "a sibling treebank is never this source's asset"

      # Second call → pull path, still succeeds and reports the same sha.
      assert_equal report.sha, adapter.fetch(workdir).sha
    end
  end

  # The held clone of the old per-project repository moves to the release
  # once: its files the release lacks go to the attic, the document stays,
  # and the report says so.
  def test_fetch_relocates_a_clone_of_the_old_repository_once
    Dir.mktmpdir do |root|
      old = make_git_repo(File.join(root, "old"), { "cic-off.xml" => fixture_xml, "proiel.xsd" => "<xs/>\n" })
      release = make_git_repo(File.join(root, "release"), release_files, tag: "20230428")
      workdir = File.join(root, "work")
      Nabu::GitFetch.sync!(repo_url: old, dir: workdir, attic_dir: File.join(workdir, ".attic"))
      adapter = proiel_pointing_at(release, old: old)

      report = adapter.fetch(workdir)

      assert_includes report.notes, "relocated from #{old} to #{release} (proiel/ at 20230428)"
      assert_includes report.notes, "atticked 1 upstream-deleted file(s)"
      assert File.file?(File.join(workdir, ".attic", "proiel.xsd"))
      assert_equal ["urn:nabu:proiel:cic-off"], adapter.discover_with_attic(workdir).map(&:id)
      assert_nil adapter.fetch(workdir).notes, "the second sync is an ordinary pull with nothing new"
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      workdir = File.join(root, "work")
      adapter = proiel_pointing_at(File.join(root, "does-not-exist"), old: File.join(root, "old"))
      assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
    end
  end

  # --- registry round-trip ------------------------------------------------

  def test_registry_resolves_proiel_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["proiel"]
    refute_nil entry, "proiel must be registered in config/sources/"
    assert_equal Nabu::Adapters::Proiel, entry.adapter_class
    assert_equal "proiel", entry.manifest.id
    assert_equal "manual", entry.sync_policy
    assert_equal Nabu::Adapters::Proiel.manifest, entry.manifest
  end

  private

  # The release layout in miniature: this treebank's subtree beside a
  # sibling's, the real fixture as the one document.
  def release_files
    { "proiel/cic-off.xml" => fixture_xml, "proiel/README.md" => "release readme\n",
      "torot/README.md" => "a sibling treebank\n" }
  end

  def fixture_xml = File.read(File.join(FIXTURES, "cic-off-head15.xml"))

  # An adapter whose repo_url (and declared old repository) resolve to local
  # git tmpdirs (Perseus/UD test pattern), keeping fetch off the network.
  def proiel_pointing_at(upstream, old:)
    adapter = Nabu::Adapters::Proiel.new
    adapter.define_singleton_method(:repo_url) { upstream }
    adapter.define_singleton_method(:relocated_from) { old }
    adapter
  end

  def make_git_repo(dir, files, tag: nil)
    FileUtils.mkdir_p(dir)
    git(dir, "init", "-q")
    files.each do |rel, content|
      FileUtils.mkdir_p(File.dirname(File.join(dir, rel)))
      File.write(File.join(dir, rel), content)
    end
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
    git(dir, "tag", tag) if tag
    dir
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
