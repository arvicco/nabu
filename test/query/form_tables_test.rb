# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Query::FormTables — the precompiled form tables behind define's
# Sanskrit and Latin fallbacks: each lane is the resolver's own index
# written once into db/form-tables.sqlite3 and read back by one indexed
# lookup. Built from the real trimmed fixture files the resolvers' own
# suites read (test/fixtures/nabu-data, test/fixtures/lila).
class FormTablesTest < Minitest::Test
  TABLES = Nabu::Query::FormTables
  SAN_FIXTURE = File.join(Nabu::TestSupport.fixtures("nabu-data"), "san", "form-lemma", "form-lemma.csv")
  LAT_FIXTURE = File.join(Nabu::TestSupport.fixtures("lila"), "rdf", "lemmaBank.ttl")

  def setup
    @dir = Dir.mktmpdir
    @canonical = File.join(@dir, "canonical")
    @path = File.join(@dir, "db", TABLES::FILENAME)
    place(SAN_FIXTURE, File.join(@canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv"))
    place(LAT_FIXTURE, File.join(@canonical, "lila", "rdf", "lemmaBank.ttl"))
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def place(from, to)
    FileUtils.mkdir_p(File.dirname(to))
    FileUtils.cp(from, to)
  end

  def build!(**) = TABLES.ensure!(path: @path, canonical_dir: @canonical, **)
  def status(lane) = TABLES.status(lane, path: @path, canonical_dir: @canonical)
  def resolver(lane) = TABLES.resolver(lane, path: @path, canonical_dir: @canonical)

  # --- parity with the whole-file resolvers -----------------------------------

  # Every key the in-memory resolver indexes answers the same candidates,
  # in the same order, from the table.
  def test_the_sanskrit_lane_answers_exactly_what_the_resolver_answers
    build!
    memory = Nabu::FormLemma.load(Nabu::TestSupport.fixtures("nabu-data"))
    table = resolver("san")
    keys = Nabu::FormLemma.build_index(SAN_FIXTURE).keys
    refute_empty keys
    keys.each { |key| assert_equal memory.lookup(key), table.lookup(key), "san key #{key.inspect}" }
    assert_equal memory.lookup("tapasā"), table.lookup("tapasā"), "the query folds the same way"
    assert_empty table.lookup("zzzz")
  end

  def test_the_latin_lane_answers_exactly_what_the_resolver_answers
    build!
    memory = Nabu::Lila.load(LAT_FIXTURE)
    table = resolver("lat")
    keys = File.open(LAT_FIXTURE) { |io| TABLES::LilaIndex.from_lines(io) }.index.keys
    refute_empty keys
    keys.each { |key| assert_equal memory.lookup(key), table.lookup(key), "lat key #{key.inspect}" }
    record = table.lookup("eclypsans").first
    assert_equal "eclipsans", record.form, "a variant reaches its canonical record"
    assert record.hypolemma
    assert_empty table.lookup("thisisnotalatinlemma")
  end

  def test_the_build_reports_keys_and_postings_per_lane
    built = build!
    assert_equal :built, built["san"][:state]
    assert_equal Nabu::FormLemma.build_index(SAN_FIXTURE).size, built["san"][:keys]
    assert_equal Nabu::FormLemma.build_index(SAN_FIXTURE).values.sum(&:size), built["san"][:postings]
    assert_equal :built, built["lat"][:state]
    assert_equal Nabu::Lila.load(LAT_FIXTURE).size, built["lat"][:keys]
  end

  # --- identity: a lane is served only while it describes its source --------

  def test_an_unbuilt_lane_has_no_resolver
    assert_equal :unbuilt, status("san")
    assert_nil resolver("san")
    assert_nil resolver("lat")
  end

  def test_a_lane_without_its_canonical_file_is_no_source_and_never_served
    build!
    FileUtils.rm_rf(File.join(@canonical, "lila"))
    assert_equal :no_source, status("lat")
    assert_nil resolver("lat")
    assert_equal({ state: :no_source }, build!(lanes: ["lat"])["lat"])
    refute TABLES.with_db(@path) { |db| db.table_exists?(:lat_lila_forms) }, "the orphaned table is dropped"
  end

  def test_a_moved_source_makes_the_lane_stale_until_rebuilt
    build!
    source = File.join(@canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv")
    File.write(source, File.read(source).lines.first(10).join)
    assert_equal :stale, status("san")
    assert_nil resolver("san"), "a stale lane is never served"
    assert_equal :fresh, status("lat"), "the other lane is untouched"
    assert_equal :built, build!["san"][:state]
    assert_equal :fresh, status("san")
  end

  def test_a_code_change_makes_every_lane_stale
    build!
    source = TABLES.source_path("san", @canonical)
    refute_equal TABLES.identity(source, code: "a"), TABLES.identity(source, code: "b"),
                 "the code digest is part of the identity"
    assert_includes TABLES::CODE_FILES, File.expand_path("../../lib/nabu/normalize.rb", __dir__),
                    "the fold rules are digested"
    # A lane built by other code: its stored identity carries another digest.
    TABLES.with_db(@path) do |db|
      db[TABLES::META].each do |row|
        db[TABLES::META].where(lane: row[:lane])
                        .update(identity: row[:identity].sub(TABLES.code_digest, "another-code"))
      end
    end
    assert_equal :stale, status("san")
    assert_equal :stale, status("lat")
  end

  def test_ensure_keeps_fresh_lanes_and_force_rebuilds_them
    build!
    kept = build!
    assert_equal :fresh, kept["san"][:state]
    assert_equal :fresh, kept["lat"][:state]
    assert_operator kept["san"][:keys], :>, 0, "a kept lane still reports its counts"
    assert_equal :built, build!(force: true)["lat"][:state]
  end

  # --- the post-sync hook -----------------------------------------------------

  def test_a_sync_of_a_feeding_source_rebuilds_only_its_lane
    assert_nil TABLES.refresh_for_slug!("perseus-greek", path: @path, canonical_dir: @canonical)
    built = TABLES.refresh_for_slug!("lila", path: @path, canonical_dir: @canonical)
    assert_equal ["lat"], built.keys
    assert_equal :fresh, status("lat")
    assert_equal :unbuilt, status("san")
    assert_equal ["san"], TABLES.refresh_for_slug!("nabu-data", path: @path, canonical_dir: @canonical).keys
  end

  def test_the_summary_line_names_each_lane_and_what_happened
    ticks = [0.0, 1.5, 2.0, 2.25].each
    line = TABLES.summary_line(build!(clock: -> { ticks.next }))
    keys = Nabu::FormLemma.build_index(SAN_FIXTURE).size
    assert_match(%r{\Aform tables: san built #{keys} keys / \d+ postings in 1\.5 s · lat built \d+ keys}, line)
    FileUtils.rm_rf(File.join(@canonical, "lila"))
    assert_match(/san kept #{keys} keys .* · lat no source file\z/, TABLES.summary_line(build!))
  end

  # --- the fallback hint ---------------------------------------------------------

  def test_the_fallback_hint_names_the_state_and_the_command
    hint = TABLES.fallback_hint("lat", :unbuilt)
    assert_match(/Latin form table .* is not built — this lookup read the LiLa dump whole; /, hint)
    assert_match(/`bundle exec rake builders:form_tables` builds it\z/, hint)
    assert_match(/Sanskrit form→lemma table is stale/, TABLES.fallback_hint("san", :stale))
  end
end
