# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "csv"
require "json"

# The build orchestrator (P50-W1): builder -> languages.csv/sources.bib ->
# datapackage.json/README.md, with canonical input shas resolved honestly
# (git HEAD only when the tree is clean; content identity for non-git trees;
# refusal otherwise) and NEVER a git operation in the output clone.
class DataBuildRunnerTest < Minitest::Test
  include StoreTestDB

  def with_env
    Dir.mktmpdir("nabu-data-runner") do |root|
      canonical = File.join(root, "canonical")
      FileUtils.mkdir_p(canonical)
      sources = File.join(root, "sources.yml")
      File.write(sources, "alpha:\n  adapter: TestAdapter\n  wired: true\n  sync_policy: manual\n")
      config = Nabu::Config.new(canonical_dir: canonical, db_dir: File.join(root, "db"),
                                sources_path: sources, config_path: "(test)")
      registry = Nabu::SourceRegistry.load(sources)
      yield root, config, Nabu::DataBuild::Runner.new(config: config, registry: registry)
    end
  end

  def git(dir, *argv)
    Nabu::Shell.run("git", "-C", dir, *argv)
  end

  def seed_repo(dir)
    FileUtils.mkdir_p(dir)
    Nabu::Shell.run("git", "init", "-q", dir)
    File.write(File.join(dir, "data.txt"), "one\n")
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "seed")
    git(dir, "rev-parse", "HEAD").strip
  end

  def test_run_writes_the_full_dataset_directory_and_summarizes_honestly
    with_env do |root, _config, runner|
      into = File.join(root, "nabu-data")
      summary = runner.run(feature: DataBuildFake.feature, into: into)

      out_dir = File.join(into, "san", "fake-forms")
      assert_equal out_dir, summary.out_dir
      %w[forms.csv languages.csv sources.bib datapackage.json README.md].each do |name|
        assert File.file?(File.join(out_dir, name)), "expected #{name} in the dataset directory"
      end

      table = CSV.read(File.join(out_dir, "languages.csv"))
      assert_equal %w[san Sanskrit sans1269 san], table[1]

      manifest = JSON.parse(File.read(File.join(out_dir, "datapackage.json")))
      assert_equal "san-fake-forms", manifest["name"]
      assert_equal(%w[forms languages sources], manifest["resources"].map { |resource| resource["name"] })

      assert_equal 2, summary.rows, "2 forms rows — the languages sidecar never counts (P103-5)"
      assert_equal manifest.dig("nabu", "derivation", "fingerprint"), summary.fingerprint
      assert_includes summary.files.map(&:first), "forms.csv"

      readme = File.read(File.join(out_dir, "README.md"))
      assert_match(%r{nabu data build san/fake-forms}, readme)
      assert_match(/Maintenance/, readme)
    end
  end

  # D51-a: the README states the dataset's OWN license explicitly; a BY-SA
  # dataset adds the one carve-out sentence (the repo default is CC BY, so
  # share-alike inheritance must be said where the consumer reads it).
  def test_the_readme_states_the_license_and_by_sa_adds_the_carve_out_sentence
    with_env do |root, _config, runner|
      carve_out = "This dataset is CC BY-SA 4.0 (inherited share-alike from its inputs); " \
                  "the repository's default license does not apply to it."

      by = runner.run(feature: DataBuildFake.feature, into: File.join(root, "by"))
      readme = File.read(File.join(by.out_dir, "README.md"))
      assert_includes readme, "License: CC-BY-4.0 (https://creativecommons.org/licenses/by/4.0/)."
      refute_includes readme, carve_out, "a CC BY dataset carries no share-alike sentence"

      by_sa = runner.run(feature: DataBuildFake.feature(license: "CC-BY-SA-4.0"),
                         into: File.join(root, "by-sa"))
      readme = File.read(File.join(by_sa.out_dir, "README.md"))
      assert_includes readme, "License: CC-BY-SA-4.0 (https://creativecommons.org/licenses/by-sa/4.0/)."
      assert_includes readme, carve_out
    end
  end

  # The share-alike carve-out (owner ruling 2026-08-11, P73-0): a BY-SA dataset ships its own LICENSE file — the repo's
  # top-level LICENSE is CC BY, so the carve-out must be visible in the
  # dataset directory itself, not only in manifest/README prose. CC BY
  # datasets ship none: the repository default already covers them.
  def test_a_by_sa_dataset_ships_its_own_license_file_and_a_cc_by_one_does_not
    with_env do |root, _config, runner|
      by = runner.run(feature: DataBuildFake.feature, into: File.join(root, "by"))
      refute File.exist?(File.join(by.out_dir, "LICENSE")),
             "a CC BY dataset rides the repository default — no per-dataset LICENSE"
      refute_includes by.files.map(&:first), "LICENSE"

      by_sa = runner.run(feature: DataBuildFake.feature(license: "CC-BY-SA-4.0"),
                         into: File.join(root, "by-sa"))
      license = File.read(File.join(by_sa.out_dir, "LICENSE"))
      assert license.start_with?("Attribution-ShareAlike 4.0 International"),
             "the LICENSE file carries the canonical CC BY-SA 4.0 plaintext"
      assert_includes by_sa.files.map(&:first), "LICENSE"
    end
  end

  # An inline planned rig rather than a registry feature: builder packets
  # flip the real features one by one, and this refusal must outlive them all.
  def planned_feature
    Nabu::DataBuild::Feature.new(
      slug: "san/planned-rig", language: Nabu::DataBuild::LANGUAGES.fetch("san"),
      title: "Planned rig (no builder yet)", status: :planned, tier: "gold", anchoring: "none",
      inputs: [], canonical_cones: [], rationale: "Exists to pin the planned refusal.",
      maintenance: "never — test rig only"
    )
  end

  def test_run_refuses_a_planned_feature
    with_env do |root, _config, runner|
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: planned_feature, into: File.join(root, "out"))
      end
      assert_match(/planned/, error.message)
    end
  end

  def test_cone_shas_land_in_manifest_sources_and_change_the_fingerprint
    with_env do |root, _config, runner|
      repo = File.join(root, "canonical", "alpha")
      head = seed_repo(repo)
      feature = DataBuildFake.feature(inputs: ["alpha"], canonical_cones: ["alpha"])
      into = File.join(root, "nabu-data")

      first = runner.run(feature: feature, into: into)
      manifest = JSON.parse(File.read(File.join(first.out_dir, "datapackage.json")))
      assert_equal head, manifest.dig("nabu", "derivation", "inputs", "alpha", "canonical_sha")

      source = manifest["sources"].first
      assert_equal "Conformance Test Adapter", source["title"], "title comes from the source's manifest"
      assert_equal head, source["version"]
      assert_equal [{ "name" => "CC0 1.0 (hand-written test data)" }], source["licenses"]

      # A new upstream commit changes the cone sha — and therefore the
      # fingerprint, with an unchanged recipe.
      File.write(File.join(repo, "data.txt"), "two\n")
      git(repo, "add", ".")
      git(repo, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "update")
      second = runner.run(feature: feature, into: into)
      refute_equal first.fingerprint, second.fingerprint
    end
  end

  def test_a_dirty_git_cone_is_refused_not_misdescribed
    with_env do |root, _config, runner|
      repo = File.join(root, "canonical", "alpha")
      seed_repo(repo)
      File.write(File.join(repo, "data.txt"), "edited, uncommitted\n")
      feature = DataBuildFake.feature(inputs: ["alpha"], canonical_cones: ["alpha"])
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: feature, into: File.join(root, "out"))
      end
      assert_match(/local modifications/, error.message)
    end
  end

  def test_a_non_git_cone_gets_the_content_identity
    with_env do |root, _config, runner|
      cone = File.join(root, "canonical", "alpha")
      FileUtils.mkdir_p(cone)
      File.write(File.join(cone, "table.tsv"), "a\tb\n")
      feature = DataBuildFake.feature(inputs: ["alpha"], canonical_cones: ["alpha"])
      summary = runner.run(feature: feature, into: File.join(root, "nabu-data"))
      manifest = JSON.parse(File.read(File.join(summary.out_dir, "datapackage.json")))
      sha = manifest.dig("nabu", "derivation", "inputs", "alpha", "canonical_sha")
      assert_equal Nabu::DerivationFingerprint.canonical_identity(cone), sha
      assert_match(/\A\h{64}\z/, sha)
    end
  end

  def test_a_missing_cone_is_refused_with_a_sync_hint
    with_env do |root, _config, runner|
      feature = DataBuildFake.feature(inputs: ["alpha"], canonical_cones: ["alpha"])
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: feature, into: File.join(root, "out"))
      end
      assert_match(/missing/, error.message)
      assert_match(/sync/, error.message)
    end
  end

  def test_an_unregistered_input_source_is_refused
    with_env do |root, _config, runner|
      cone = File.join(root, "canonical", "ghost")
      FileUtils.mkdir_p(cone)
      File.write(File.join(cone, "x.txt"), "x\n")
      feature = DataBuildFake.feature(inputs: ["ghost"], canonical_cones: ["ghost"])
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: feature, into: File.join(root, "out"))
      end
      assert_match(/ghost/, error.message)
      assert_match(/not registered/, error.message)
    end
  end

  # -- the stale-ingest guard (P50-r1, owner ruling D50-a) -------------------
  # Catalog rows reflect the last INGEST; the manifest cites the cone's
  # CURRENT identity. With a catalog open, every declared input's recorded
  # last-ingest identity must equal the cone's current identity — uniformly,
  # whatever the builder's read path — or the build refuses. No --force.

  # A catalog-backed environment around one non-git "alpha" cone.
  # +recorded+: :current (identity of the cone as the real pipeline records
  # it), :none (row present, no identity recorded), :absent (never ingested),
  # or a literal identity string (the mismatch rig).
  def with_catalog_env(recorded: :current)
    with_env do |root, config, _runner|
      cone = File.join(root, "canonical", "alpha")
      FileUtils.mkdir_p(cone)
      File.write(File.join(cone, "table.tsv"), "a\tb\n")
      catalog = store_test_db
      unless recorded == :absent
        identity = recorded == :current ? Nabu::DerivationFingerprint.canonical_identity(cone) : recorded
        identity = nil if identity == :none
        Nabu::Store::Source.create(slug: "alpha", name: "Alpha", adapter_class: "TestAdapter",
                                   license_class: "open", last_ingest_identity: identity)
      end
      runner = Nabu::DataBuild::Runner.new(
        config: config, registry: Nabu::SourceRegistry.load(File.join(root, "sources.yml")), catalog: catalog
      )
      yield root, runner, cone
    end
  end

  def alpha_feature
    DataBuildFake.feature(inputs: ["alpha"], canonical_cones: ["alpha"])
  end

  def test_a_stale_ingest_is_refused_with_the_re_ingest_remedy
    with_catalog_env(recorded: "0" * 64) do |root, runner, cone|
      out = File.join(root, "out")
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: alpha_feature, into: out)
      end
      assert_match(/alpha/, error.message)
      assert_includes error.message, "000000000000", "the refusal names the recorded identity"
      assert_includes error.message, Nabu::DerivationFingerprint.canonical_identity(cone)[0, 12],
                      "the refusal names the current identity"
      assert_match(/sync alpha/, error.message, "the refusal carries the re-ingest remedy")
      refute Dir.exist?(File.join(out, "san")), "a refusal must write nothing"
    end
  end

  def test_a_matching_ingest_identity_builds
    with_catalog_env(recorded: :current) do |root, runner, _cone|
      summary = runner.run(feature: alpha_feature, into: File.join(root, "nabu-data"))
      assert File.file?(File.join(summary.out_dir, "datapackage.json"))
    end
  end

  def test_an_unrecorded_ingest_identity_is_refused
    with_catalog_env(recorded: :none) do |root, runner, _cone|
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: alpha_feature, into: File.join(root, "out"))
      end
      assert_match(/does not record/, error.message)
      assert_match(/sync alpha/, error.message)
    end
  end

  def test_a_never_ingested_input_is_refused
    with_catalog_env(recorded: :absent) do |root, runner, _cone|
      error = assert_raises(Nabu::DataBuild::Error) do
        runner.run(feature: alpha_feature, into: File.join(root, "out"))
      end
      assert_match(/never been ingested/, error.message)
      assert_match(/sync alpha/, error.message)
    end
  end

  def test_an_inputs_free_feature_builds_with_a_catalog_open
    with_catalog_env(recorded: :absent) do |root, runner, _cone|
      summary = runner.run(feature: DataBuildFake.feature, into: File.join(root, "nabu-data"))
      assert File.file?(File.join(summary.out_dir, "datapackage.json")),
             "own-authorship features have no ingest to guard"
    end
  end

  # A multilingual table: languages.csv names the feature's own language
  # and every code the written table uses (LanguagesTable.codes_used).
  class TwoLanguageBuilder
    def build(catalog:, out_dir:) # rubocop:disable Lint/UnusedMethodArgument
      rows = [{ "ID" => "a", "Language_ID" => "grc", "Form" => "x", "Headword" => "x" },
              { "ID" => "b", "Language_ID" => "lat", "Form" => "y", "Headword" => "y" }]
      Nabu::DataBuild::CsvWriter.write(path: File.join(out_dir, "forms.csv"), columns: FakeFormsBuilder::COLUMNS,
                                       rows: rows)
      Nabu::DataBuild::BuildResult.new(resources: [DataBuildFake.forms_resource], recipe: "two v1", citations: [])
    end
  end

  def test_languages_csv_names_every_code_the_tables_use
    with_env do |root, _config, runner|
      summary = runner.run(feature: DataBuildFake.feature(builder: TwoLanguageBuilder),
                           into: File.join(root, "nabu-data"))
      table = CSV.read(File.join(summary.out_dir, "languages.csv"))
      assert_equal [%w[san Sanskrit sans1269 san], ["grc", "Ancient Greek", "anci1242", "grc"],
                    %w[lat Latin lati1261 lat]],
                   table.drop(1)
      assert_includes summary.files, ["languages.csv", 3]
    end
  end

  def test_the_runner_never_touches_git_in_the_output_clone
    with_env do |root, _config, runner|
      into = File.join(root, "nabu-data")
      Nabu::Shell.run("git", "init", "-q", into)
      runner.run(feature: DataBuildFake.feature, into: into)
      status = Nabu::Shell.run("git", "-C", into, "status", "--porcelain")
      refute_empty status.strip, "written files must be left uncommitted — publishing is the owner's act"
      log = Nabu::Shell.run("git", "-C", into, "rev-list", "--all", "--count").strip
      assert_equal "0", log, "the rail must never create commits in the nabu-data clone"
    end
  end
end
