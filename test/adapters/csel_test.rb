# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "yaml"

# CSEL — the Corpus Scriptorum Ecclesiasticorum Latinorum as Open Greek and
# Latin's EpiDoc (csel-dev) — adapter tests. The repo is the Perseus
# CapiTainS layout, so the adapter subclasses Perseus; what it adds is the
# opp-lat slug family, the every-edition rule, the per-file licence law, the
# volume-grain skip, the work's own urn namespace and the series-volume
# mining. Fixtures: real files, test/fixtures/csel/README.md.
class CselTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("csel")

  PROBAM = "urn:cts:latinLit:stoa0119.stoa002.opp-lat1"       # Eugippius, one paragraph
  ORANTIBUS = "urn:cts:latinLit:stoa0224b.stoa003.opp-lat1"   # Paulinus of Périgueux, verse
  MACEDONIUM1 = "urn:cts:latinLit:stoa0252.stoa006.opp-lat1"  # Sedulius, the first letter
  MACEDONIUM2 = "urn:cts:latinLit:stoa0252.stoa006.opp-lat2"  # the second, same work id
  APIONEM = "urn:cts:greekLit:tlg0526.tlg003.opp-lat1"        # Josephus in Latin, greekLit
  ACCEPTED = [APIONEM, PROBAM, ORANTIBUS, MACEDONIUM1, MACEDONIUM2].sort.freeze

  def conformance_adapter
    Nabu::Adapters::Csel.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "csel"
  end

  def adapter
    @adapter ||= Nabu::Adapters::Csel.new
  end

  def refs
    @refs ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
  end

  def parsed(urn)
    @parsed ||= {}
    @parsed[urn] ||= adapter.parse(refs.fetch(urn))
  end

  # --- manifest -----------------------------------------------------------------------

  def test_manifest
    manifest = Nabu::Adapters::Csel.manifest

    assert_equal "csel", manifest.id
    assert_equal "attribution", manifest.license_class
    assert_equal "https://github.com/OpenGreekAndLatin/csel-dev", manifest.upstream_url
    assert_equal "epidoc", manifest.parser_family
    assert_includes manifest.license, "Creative Commons Attribution-ShareAlike 4.0 International License"
    assert_equal manifest, adapter.manifest
  end

  def test_the_registry_row_is_wired_and_names_the_adapter
    row = YAML.safe_load_file(File.expand_path("../../config/sources/csel.yml", __dir__)).fetch("csel")

    assert_equal "Nabu::Adapters::Csel", row["adapter"]
    assert row["wired"], "wired after the verified first sync of 2026-12-13"
    assert_equal "cts", row["siblings"]
  end

  # --- discovery: every licensed edition, the volume grain skipped by rule ---------

  def test_discover_takes_every_edition_including_both_editions_of_one_work
    assert_equal ACCEPTED, refs.keys
    assert(refs.values.all? { |ref| ref.metadata["language"] == "lat" })
  end

  def test_the_volume_grain_is_a_counted_rule_skip
    skips = adapter.discovery_skips(FIXTURES)

    assert_predicate skips, :clean?
    assert_equal 1, skips.skipped_by_rule
    assert_match(%r{1 volume-level file under Volumes/.*CSEL49a}, skips.notes.join("\n"))
  end

  def test_an_edition_without_the_cc_by_sa_licence_is_skipped_and_counted
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(File.join(FIXTURES, "data"), dir)
      changed = File.join(dir, "data/stoa0224b/stoa003/stoa0224b.stoa003.opp-lat1.xml")
      File.write(changed, File.read(changed).sub("licenses/by-sa/4.0/", "licenses/by-nc-sa/4.0/"))
      dropped = File.join(dir, "data/stoa0119/stoa002/stoa0119.stoa002.opp-lat1.xml")
      File.write(dropped, File.read(dropped).sub(%r{<licence\b.*?</licence>}m, ""))

      csel = Nabu::Adapters::Csel.new
      assert_equal ACCEPTED - [ORANTIBUS, PROBAM], csel.discover(dir).map(&:id)
      skips = csel.discovery_skips(dir)
      assert_equal 2, skips.skipped_by_rule
      assert_match(/2 editions without the CC BY-SA 4.0 licence in the header: stoa0119\.stoa002\.opp-lat1, /,
                   skips.notes.join("\n"))
    end
  end

  def test_the_work_namespace_is_the_works_own
    assert_equal "De Iudaeorum Vetustate sive Contra Apionem", refs.fetch(APIONEM).metadata["title"]
    assert_equal "#{APIONEM}:1.1", parsed(APIONEM).passages.first.urn
  end

  # --- parsing ----------------------------------------------------------------------------

  def test_verse_lines_are_the_citation_units
    doc = parsed(ORANTIBUS)

    assert_equal 25, doc.passages.size
    assert_equal "#{ORANTIBUS}:1", doc.passages.first.urn
    assert_equal "Quisque solo adclinis mersisti in puluere uultum", doc.passages.first.text
    assert_equal "De Orantibus", doc.title
  end

  def test_the_two_editions_of_one_work_are_two_texts
    first = parsed(MACEDONIUM1).passages.first.text
    second = parsed(MACEDONIUM2).passages.first.text

    assert_includes first, "Prius quam me, uenerabilis pater, operis nostri decurso uolumine"
    assert_includes second, "Praecepisti, reuerende mi domine, paschalis carminis textum"
  end

  def test_book_and_section_citation
    assert_equal %W[#{APIONEM}:1.1 #{APIONEM}:1.2 #{APIONEM}:1.3], parsed(APIONEM).passages.map(&:urn)
    assert parsed(APIONEM).passages.first.text.start_with?("Sufficienter ut arbitror et per libros antiquitatum")
  end

  def test_the_apparatus_footnotes_ride_the_notes_layer
    notes = parsed(MACEDONIUM2).passages.first.annotations.fetch("notes")

    assert_includes notes.map { |note| note["text"] }, "11 cf. Hor. C. I 14, 20"
    refute_includes parsed(MACEDONIUM2).passages.first.text, "cf. Hor."
  end

  # --- the mining ------------------------------------------------------------------------

  def test_edition_metadata
    metadata = parsed(PROBAM).metadata

    assert_equal "Eugippius", metadata["author"]
    assert_equal ["Pius Knöll"], metadata["editors"]
    assert_equal "1886", metadata["source_date"]
    assert_equal "9.1", metadata["csel_volume"]
    assert_equal "stoa0119", metadata["cts_textgroup"]
    assert_equal "stoa0119.stoa002", metadata["cts_work"]
    assert_equal "Epistula ad Probam Virginem", metadata["work"]
    assert_match(/\AEugippius\. Eugippi Opera \(Corpus Scriptorum Ecclesiasticorum Latinorum, Volume 9, Part 1\)/,
                 metadata["edition"])
  end

  def test_the_greeklit_work_mines_its_own_catalog_record
    metadata = parsed(APIONEM).metadata

    assert_equal "Flavius Josephus", metadata["author"]
    assert_equal "tlg0526.tlg003", metadata["cts_work"]
    assert_equal "37", metadata["csel_volume"]
    assert_match(/Volume 37\)\.\s+Boysen, Karl, editor/, metadata["edition"])
  end

  # --- the axes the mined fields feed ----------------------------------------------------

  def test_the_dating_lane_reads_the_imprint_year_as_an_edition
    assert_equal :edition_year_text, Nabu::Store::TimelineBuilder::MetadataDates::SHAPES.fetch("csel")
  end

  def test_the_kind_map_folds_every_fixture_work
    root = File.expand_path("../../config", __dir__)
    kinds = Nabu::Kinds.load(classes_path: File.join(root, "kind_classes.yml"),
                             map_path: File.join(root, "kind_map.yml"))

    assert_equal ["cts_work"], kinds.metadata_for("csel")
    assert_equal %w[letter], kinds.fold("csel", parsed(PROBAM).metadata["cts_work"]).paths
    assert_equal %w[literary/poetry], kinds.fold("csel", parsed(ORANTIBUS).metadata["cts_work"]).paths
    assert_equal %w[letter], kinds.fold("csel", parsed(MACEDONIUM2).metadata["cts_work"]).paths
    assert_equal %w[theology/apologetics], kinds.fold("csel", parsed(APIONEM).metadata["cts_work"]).paths
    assert_empty kinds.fold("csel", "stoa0171.stoa010").paths, "the Fragmenta are declared deliberate"
  end

  # --- fetch (local git only) ------------------------------------------------------------

  def test_fetch_sparse_clones_only_the_work_tree
    Dir.mktmpdir("nabu-csel-fetch") do |root|
      upstream = File.join(root, "upstream")
      build_upstream_repo(upstream)
      work = File.join(root, "canonical")
      csel = adapter
      csel.define_singleton_method(:repo_url) { upstream }
      report = csel.fetch(work)

      assert_match(/\A[0-9a-f]{40}\z/, report.sha)
      assert File.file?(File.join(work, "data", "stoa0119", "stoa002", "stoa0119.stoa002.opp-lat1.xml"))
      assert File.file?(File.join(work, "README.md")), "the corpus statement is in the cone"
      refute File.exist?(File.join(work, "Volumes")), "the volume grain never materializes"
      assert_equal ACCEPTED, csel.discover(work).map(&:id)
      assert_equal 0, csel.discovery_skips(work).skipped_by_rule
    end
  end

  private

  def build_upstream_repo(upstream)
    FileUtils.mkdir_p(upstream)
    Nabu::Shell.run("git", "init", "-q", upstream)
    FileUtils.cp_r(File.join(FIXTURES, "data"), upstream)
    FileUtils.cp_r(File.join(FIXTURES, "Volumes"), upstream)
    File.write(File.join(upstream, "README.md"), "csel-dev readme (in the cone)")
    Nabu::Shell.run("git", "-C", upstream, "add", ".")
    Nabu::Shell.run("git", "-C", upstream, "-c", "user.email=test@test", "-c", "user.name=test", "commit", "-q",
                    "-m", "seed")
  end
end
