# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# The IPCHG adapter: the Indiana Parsed Corpus of Historical (High) German
# (git, cdsapp/IPCHG-Corpus). Fixtures are six real texts trimmed block by
# block under test/fixtures/ipchg/tree/ (README.md there): three Middle High
# German texts carrying the corpus's three upstream defects (a tree closed
# early, a stray prefix, a tree without its ID), an unlemmatized Early New
# High German text, the probstein text in both its current ENHG and its
# superseded NHG copy, a New High German travel book, one superseded file
# from a version directory, and the repo's README and LICENSE.
class IpchgTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB

  FIXTURES = File.join(Nabu::TestSupport.fixtures("ipchg"), "tree")
  ADAPTER = Nabu::Adapters::Ipchg

  SCHLEIZER = "urn:nabu:ipchg:1199_schleizer_rheinfrk"
  SCHLIERBACH = "urn:nabu:ipchg:1199_schlierbach_efranc"
  MILLSTAETTER = "urn:nabu:ipchg:1249_millstaetter_baden"
  MOSCOVIA = "urn:nabu:ipchg:1557_moscovia_austria"
  PROBSTEIN = "urn:nabu:ipchg:1650_probstein_austria"
  DREI_SOMMER = "urn:nabu:ipchg:1846_DreiSommer"
  DOC_URNS = [SCHLEIZER, SCHLIERBACH, MILLSTAETTER, MOSCOVIA, PROBSTEIN, DREI_SOMMER].freeze

  def conformance_adapter = ADAPTER.new
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ipchg"

  # --- manifest -------------------------------------------------------------------

  def test_manifest_quotes_the_licence_and_classes_it_by_sa
    manifest = ADAPTER.manifest
    assert_equal "ipchg", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "penn-psd", manifest.parser_family
    assert_includes manifest.license, "If you redistribute the data you must make it available under the same " \
                                      "license."
    assert_includes manifest.license, "https://creativecommons.org/licenses/by-sa/4.0/deed.en"
    licence = File.read(File.join(FIXTURES, "LICENSE.md"))
    assert_includes licence.gsub(/\s+/, " "), ADAPTER::LICENSE_STATEMENT, "the statement is LICENSE.md verbatim"
    assert_includes licence.gsub(/\s+/, " "), ADAPTER::SOURCE_STATEMENT
  end

  # --- discover: grains -------------------------------------------------------------

  def test_discover_mints_one_document_per_current_text
    refs = ADAPTER.new.discover(FIXTURES).to_a
    assert_equal DOC_URNS, refs.map(&:id)
    probstein = refs.find { |r| r.id == PROBSTEIN }
    assert_equal "texts-ENHG/1650_probstein_austria.ver0_7b.txt", probstein.metadata.fetch("file"),
                 "the highest version of a duplicated text is the document"
    assert_equal "0_7b", probstein.metadata.fetch("version")
  end

  def test_superseded_versions_and_the_documentation_skip_by_rule
    skips = ADAPTER.new.discovery_skips(FIXTURES)
    assert_equal 4, skips.skipped_by_rule
    assert_equal 0, skips.unrecognized
    assert_includes skips.notes, "texts-MHG/ver0_7a/1150_schleizer_rheinfrk.ver0_7a.txt: a superseded version " \
                                 "kept in ver0_7a/ — the current one sits in texts-MHG/"
    assert_includes skips.notes, "texts-NHG/1650_probstein_austria.ver0_7a.txt: a superseded version of " \
                                 "1650_probstein_austria — the current one is " \
                                 "texts-ENHG/1650_probstein_austria.ver0_7b.txt"
    assert(skips.notes.any? { |n| n.start_with?("README.md: ") })
    assert(skips.notes.any? { |n| n.start_with?("LICENSE.md: ") })
  end

  def test_an_unexpected_file_is_unrecognized
    with_copy do |dir|
      File.write(File.join(dir, "texts-MHG", "notes.md"), "x")
      File.write(File.join(dir, "texts-NHG", "1900_broken.txt"), "x")
      FileUtils.mkdir_p(File.join(dir, "tools"))
      File.write(File.join(dir, "tools", "query.sh"), "x")
      skips = ADAPTER.new.discovery_skips(dir)
      assert_equal 3, skips.unrecognized
      assert_includes skips.notes, "tools/query.sh: not a corpus file — unrecognized, review"
      assert_equal DOC_URNS, ADAPTER.new.discover(dir).map(&:id)
    end
  end

  def test_an_unfetched_workdir_discovers_nothing
    Dir.mktmpdir do |dir|
      assert_empty ADAPTER.new.discover(dir).to_a
      assert_equal 0, ADAPTER.new.discovery_skips(dir).skipped_by_rule
    end
  end

  def test_version_keys_order_the_censused_suffixes
    keys = %w[0_7a 0_7b 0_7c 0_8 0_8c 0_9 07a].map { |v| ADAPTER.version_key(v) }
    assert_equal [[0, 7, "a"], [0, 7, "b"], [0, 7, "c"], [0, 8, ""], [0, 8, "c"], [0, 9, ""], [0, 7, "a"]], keys
    assert_equal [0, 8, ""], ADAPTER.version_key("0_8(ascii)")
  end

  # --- parse ------------------------------------------------------------------------

  def test_passage_counts_one_per_identified_tree
    counts = DOC_URNS.to_h { |urn| [urn, parse(urn).size] }
    assert_equal({ SCHLEIZER => 8, SCHLIERBACH => 3, MILLSTAETTER => 7, MOSCOVIA => 4, PROBSTEIN => 2,
                   DREI_SOMMER => 5 }, counts)
  end

  def test_languages_follow_the_period_directory
    assert_equal "gmh", parse(MILLSTAETTER).language
    assert_equal "de", parse(MOSCOVIA).language
    assert_equal "de", parse(DREI_SOMMER).language
    assert_equal "MHG", parse(SCHLEIZER).metadata.fetch("period")
    assert_equal "ENHG", parse(PROBSTEIN).metadata.fetch("period")
    assert_equal "NHG", parse(DREI_SOMMER).metadata.fetch("period")
  end

  def test_a_known_snippet_in_the_diplomatic_spelling
    first = parse(MILLSTAETTER).first
    assert_equal "urn:nabu:ipchg:1249_millstaetter_baden:1", first.urn
    assert_equal "er habt alle ſíne arbeît verlorn.", first.text
    assert_equal first.text.unicode_normalize(:nfc), first.text
  end

  def test_document_metadata_mines_the_file_name_and_the_tree_ids
    meta = parse(MILLSTAETTER).metadata
    assert_equal({ "not_before" => 1249, "not_after" => 1249, "raw" => "1249 (file name)" }, meta["date"])
    assert_equal "1249_Millstaetter_Rel-sermon_Baden.", meta["text_id"]
    assert_equal "Rel-sermon", meta["genre"]
    assert_equal "Baden", meta["region"]
    assert_equal "0_8", meta["version"]
    assert_equal "texts-MHG/1249_millstaetter_baden.ver0_8.txt", meta["file"]
    assert_equal "Millstaetter", parse(MILLSTAETTER).title
  end

  def test_ids_naming_another_year_or_a_second_prefix_ride_beside_the_file_name
    schleizer = parse(SCHLEIZER).metadata
    assert_equal 1199, schleizer.dig("date", "not_before")
    assert_equal 1150, schleizer["id_year"]
    assert_equal "1150_Schleizer_Rel-translation_Rheinfrk.", schleizer["text_id"]
    assert_equal({ "1150_Schleizer_Rel-translation_Rheinfrk." => 7, "1199_Schleizer_Rel-psalms_Rheinfrk." => 1 },
                 schleizer["text_ids"])
    drei = parse(DREI_SOMMER)
    assert_equal 1856, drei.metadata["id_year"]
    assert_equal "Bavaria", drei.metadata["region"], "the ID names the region the file name lacks"
    assert_equal "Travel", drei.metadata["genre"]
    refute parse(MILLSTAETTER).metadata.key?("id_year")
  end

  def test_a_tree_closed_early_is_set_aside_and_recorded
    schleizer = parse(SCHLEIZER)
    assert_equal [{ "id" => "1150_Schleizer_Rel-translation_Rheinfrk.,34",
                    "reason" => "text after the tree closes: (ID 1150_Schleizer_Rel-translation_Rheinfrk.,34))" }],
                 schleizer.metadata["set_aside_trees"]
    refute(schleizer.any? { |p| p.urn.end_with?(":34") })
    assert(schleizer.any? { |p| p.urn.end_with?(":35") }, "its neighbours are ordinary trees")
  end

  def test_a_stray_prefix_is_dropped_and_recorded
    schlierbach = parse(SCHLIERBACH)
    assert_equal [{ "text" => "1199_" }], schlierbach.metadata["stray_text"]
    assert_equal "urn:nabu:ipchg:1199_schlierbach_efranc:1", schlierbach.first.urn
  end

  def test_trees_without_an_id_are_recorded_never_numbered
    trees = parse(MOSCOVIA).metadata.fetch("unidentified_trees")
    assert_equal(["1557_Moscovia_Report_Austria.,45a"], trees.map { |t| t["after"] })
    refute(parse(MOSCOVIA).any? { |p| p.urn.end_with?(":45b") }, "the detached ID block has no surface")
  end

  def test_a_repeated_citation_takes_a_numbered_suffix
    with_copy do |dir|
      path = File.join(dir, "texts-ENHG", "1650_probstein_austria.ver0_7b.txt")
      text = File.read(path)
      File.write(path, text.sub("Austria.,16)", "Austria.,15)"))
      adapter = ADAPTER.new
      doc = adapter.parse(adapter.discover(dir).find { |r| r.id == PROBSTEIN })
      assert_equal(%w[15 15-2], doc.map { |p| p.urn.split(":").last })
      assert_equal ["15"], doc.metadata["repeated_ids"]
    end
  end

  def test_idempotent_two_parses_are_identical
    view = ->(document) { document.map { |p| [p.urn, p.text, p.annotations] } }
    assert_equal view.call(parse(SCHLEIZER)), view.call(parse(SCHLEIZER))
    assert_equal parse(SCHLEIZER).metadata, parse(SCHLEIZER).metadata
  end

  # --- store: idempotent double-load ---------------------------------------------------

  def test_loads_idempotently_into_the_store
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "ipchg", name: "IPCHG", adapter_class: "Nabu::Adapters::Ipchg",
                                        license_class: "attribution")
    adapter = ADAPTER.new
    first = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 6, first.added
    assert_equal 0, first.errored
    assert_equal 29, catalog[:passages].count
    second = Nabu::Store::Loader.new(db: catalog, source: source).load_from(adapter, workdir: FIXTURES, full: true)
    assert_equal 0, second.errored
    assert_equal 6, second.skipped, "a byte-identical reload skips every document"
    assert_equal 29, catalog[:passages].count
    assert_equal [1], catalog[:passages].distinct.select_map(:revision)
  end

  # --- registry + fetch ------------------------------------------------------------------

  def test_registry_resolves_ipchg_with_the_manifest
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["ipchg"]
    refute_nil entry, "ipchg must be registered in config/sources/"
    assert_equal ADAPTER, entry.adapter_class
    assert_equal ADAPTER.manifest, entry.manifest
    assert_equal "manual", entry.sync_policy
    assert entry.wired, "live since the verified first sync (2026-11-29)"
  end

  def test_fetch_clones_the_repo_and_the_tree_is_discoverable
    Dir.mktmpdir("nabu-ipchg-fetch") do |root|
      upstream = File.join(root, "upstream")
      FileUtils.mkdir_p(upstream)
      FileUtils.cp_r(File.join(FIXTURES, "."), upstream)
      Nabu::Shell.run("git", "init", "-q", upstream)
      git = ->(*args) { Nabu::Shell.run("git", "-C", upstream, *args) }
      git.call("add", ".")
      git.call("-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q", "-m", "seed")

      adapter = ADAPTER.new
      adapter.define_singleton_method(:repo_url) { upstream }
      workdir = File.join(root, "canonical")
      report = adapter.fetch(workdir)
      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert_equal DOC_URNS, adapter.discover(workdir).map(&:id)
      assert_equal 0, adapter.discovery_skips(workdir).unrecognized, "the git dir is not a grain"
    end
  end

  private

  def parse(urn)
    adapter = ADAPTER.new
    adapter.parse(adapter.discover(FIXTURES).find { |r| r.id == urn })
  end

  def with_copy
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "."), dir)
      yield dir
    end
  end
end
