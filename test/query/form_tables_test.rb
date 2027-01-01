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
  XCT_FIXTURE = File.join(Nabu::TestSupport.fixtures("nabu-data"), "xct", "verb-lemma", "verb-lemma.csv")
  GRC_FIXTURE = File.join(Nabu::TestSupport.fixtures("ligre"), "ttl", "ligre_lemmabank.ttl")

  def setup
    @dir = Dir.mktmpdir
    @canonical = File.join(@dir, "canonical")
    @path = File.join(@dir, "db", TABLES::FILENAME)
    place(SAN_FIXTURE, File.join(@canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv"))
    place(LAT_FIXTURE, File.join(@canonical, "lila", "rdf", "lemmaBank.ttl"))
    place(XCT_FIXTURE, File.join(@canonical, "nabu-data", "xct", "verb-lemma", "verb-lemma.csv"))
    place(GRC_FIXTURE, File.join(@canonical, "ligre", "ttl", "ligre_lemmabank.ttl"))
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

  # The Greek lemma bank: every folded form answers the same live records.
  def test_the_greek_lane_answers_exactly_what_the_resolver_answers
    build!
    memory = Nabu::Ligre.load(GRC_FIXTURE)
    table = resolver("grc")
    keys = File.open(GRC_FIXTURE) { |io| TABLES::LigreIndex.from_lines(io) }.index.keys
    refute_empty keys
    keys.each { |key| assert_equal memory.lookup(key), table.lookup(key), "grc key #{key.inspect}" }
    assert_equal "ἀπενέπω", table.lookup("ἀπεννέπω").first.form, "a written variant reaches its lemma"
    assert_equal memory.lookup("ΛΟΓΟΣ"), table.lookup("ΛΟΓΟΣ"), "the query folds the same way"
    assert_empty table.lookup("ζζζζ")
  end

  # The Tibetan verb table: every folded stem variant answers the same
  # candidates in the same order, typed in Tibetan script or in Wylie.
  def test_the_tibetan_lane_answers_exactly_what_the_resolver_answers
    build!
    memory = Nabu::VerbLemma.load(Nabu::TestSupport.fixtures("nabu-data"))
    table = resolver("xct")
    keys = Nabu::VerbLemma.build_index(XCT_FIXTURE).keys
    refute_empty keys
    keys.each { |key| assert_equal memory.lookup(key), table.lookup(key), "xct key #{key.inspect}" }
    refute_empty table.lookup("བཀོངས")
    assert_equal table.lookup("བཀོངས"), table.lookup("bkongs"), "script and Wylie reach one key"
    assert_empty table.lookup("zzzz")
  end

  def test_the_build_reports_keys_and_postings_per_lane
    built = build!
    assert_equal :built, built["san"][:state]
    assert_equal Nabu::FormLemma.build_index(SAN_FIXTURE).size, built["san"][:keys]
    assert_equal Nabu::FormLemma.build_index(SAN_FIXTURE).values.sum(&:size), built["san"][:postings]
    assert_equal :built, built["lat"][:state]
    assert_equal Nabu::Lila.load(LAT_FIXTURE).size, built["lat"][:keys]
    assert_equal :built, built["xct"][:state]
    assert_equal Nabu::VerbLemma.build_index(XCT_FIXTURE).size, built["xct"][:keys]
    assert_equal Nabu::VerbLemma.build_index(XCT_FIXTURE).values.sum(&:size), built["xct"][:postings]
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

  # A source that yields no key where the lane was built keeps the lane
  # and fails (the builders' law).
  def test_a_source_that_yields_nothing_keeps_the_built_lane_and_fails
    build!
    before = TABLES.with_db(@path) { |db| db[:san_form_lemma].count }
    assert_operator before, :>, 0
    source = File.join(@canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv")
    File.write(source, File.read(source).lines.first)
    error = assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) { build!(lanes: ["san"]) }
    assert_match(/form tables \(san\).*the old rows are kept — form-lemma.csv yields no key/, error.message)
    assert_equal before, TABLES.with_db(@path) { |db| db[:san_form_lemma].count }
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

  LIB = File.expand_path("../../lib/nabu", __dir__)

  # A lane built by other code than +file+'s: its stored identity carries
  # another digest for that file.
  def rewrite_stored_digest!(file)
    TABLES.with_db(@path) do |db|
      db[TABLES::META].each do |row|
        moved = row[:identity].sub(/(?<=\b#{Regexp.escape(file)}=)\h+/, "0" * 12)
        db[TABLES::META].where(lane: row[:lane]).update(identity: moved)
      end
    end
  end

  def test_a_change_to_the_shared_fold_code_makes_every_lane_stale
    build!
    source = TABLES.source_path("san", @canonical)
    refute_equal TABLES.identity(source, lane: "san", code: "a"), TABLES.identity(source, lane: "san", code: "b"),
                 "the code digest is part of the identity"
    %w[normalize.rb xct.rb deva.rb cyrl.rb].each do |file|
      assert_includes TABLES.code_files("san"), File.join(LIB, file), "the fold rules are digested (#{file})"
    end
    rewrite_stored_digest!("normalize.rb")
    TABLES::LANES.each_key { |lane| assert_equal :stale, status(lane), lane }
  end

  # Each lane digests only the code that shapes its rows: the reader's
  # own code (this module's lookups, hints, build driver) and another
  # lane's resolver stale nothing; a lane's own resolver stales it alone.
  def test_a_lane_is_stale_only_when_the_code_shaping_its_rows_moves
    TABLES::LANES.each_key do |lane|
      refute_includes TABLES.code_files(lane), File.join(LIB, "query", "form_tables.rb"),
                      "the reader's own file shapes no row (#{lane})"
      assert_includes TABLES.code_files(lane), File.join(LIB, "query", "form_table_rows.rb")
    end
    refute_includes TABLES.code_files("lat"), File.join(LIB, "verb_lemma.rb")
    build!
    rewrite_stored_digest!("verb_lemma.rb")
    assert_equal :stale, status("xct")
    %w[san lat grc].each { |lane| assert_equal :fresh, status(lane), lane }
  end

  # A stale lane says what moved, so the hint can name it.
  def test_a_stale_lane_names_what_moved
    build!
    assert_empty TABLES.moved("san", path: @path, canonical_dir: @canonical)
    rewrite_stored_digest!("normalize.rb")
    assert_equal ["normalize.rb"], TABLES.moved("san", path: @path, canonical_dir: @canonical)
    source = File.join(@canonical, "nabu-data", "san", "form-lemma", "form-lemma.csv")
    File.write(source, File.read(source).lines.first(10).join)
    assert_equal ["normalize.rb", "its source file"], TABLES.moved("san", path: @path, canonical_dir: @canonical)
    TABLES.with_db(@path) { |db| db[TABLES::META].where(lane: "lat").update(identity: "v1|abc|lemmaBank.ttl:1:1") }
    assert_equal ["the table's format"], TABLES.moved("lat", path: @path, canonical_dir: @canonical)
    hint = TABLES.fallback_hint("san", :stale, moved: ["normalize.rb"])
    assert_match(/Sanskrit form→lemma table is stale \(normalize\.rb moved since it was built\)/, hint)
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
    assert_equal %w[san xct], TABLES.refresh_for_slug!("nabu-data", path: @path, canonical_dir: @canonical).keys
    assert_equal %w[grc], TABLES.refresh_for_slug!("ligre", path: @path, canonical_dir: @canonical).keys
  end

  def test_the_summary_line_names_each_lane_and_what_happened
    ticks = [0.0, 1.5, 2.0, 2.25, 3.0, 3.5, 4.0, 5.0].each
    line = TABLES.summary_line(build!(clock: -> { ticks.next }))
    keys = Nabu::FormLemma.build_index(SAN_FIXTURE).size
    assert_match(%r{\Aform tables: san built #{keys} keys / \d+ postings in 1\.5 s · lat built \d+ keys}, line)
    assert_match(%r{ · xct built \d+ keys / \d+ postings in 0\.5 s · grc built \d+ keys / \d+ postings in 1\.0 s\z},
                 line)
    FileUtils.rm_rf(File.join(@canonical, "lila"))
    assert_match(/san kept #{keys} keys .* · lat no source file · xct kept .* · grc kept /, TABLES.summary_line(build!))
  end

  # --- the fallback hint ---------------------------------------------------------

  def test_the_fallback_hint_names_the_state_and_the_command
    hint = TABLES.fallback_hint("lat", :unbuilt)
    assert_match(/Latin form table .* is not built — this lookup read the LiLa dump whole; /, hint)
    assert_match(/`bundle exec rake builders:form_tables` builds it\z/, hint)
    assert_match(/Sanskrit form→lemma table is stale/, TABLES.fallback_hint("san", :stale))
    assert_match(/Tibetan verb table is not built — this lookup read the nabu-data verb-lemma file whole/,
                 TABLES.fallback_hint("xct", :unbuilt))
  end
end
