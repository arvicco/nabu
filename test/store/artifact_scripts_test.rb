# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# Store::ArtifactScripts (P61-3, D60-b): the artifact-script lane —
# config rows compiled into document_axes under the dedicated
# "artifact-script" axis_source, minted only where the artifact's script
# differs from the held surface (which is what earns a code its config
# row). Wholesale supersede; other lanes untouched; registry-validated.
class ArtifactScriptsTest < Minitest::Test
  include BuilderWriteLaw

  FIXTURES = Nabu::TestSupport.fixtures("nabu-lects")

  def registry
    @registry ||= Nabu::Lects.load(FIXTURES)
  end

  def with_catalog
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    src = catalog[:sources].insert(slug: "eleph", name: "E", adapter_class: "X", license_class: "open")
    demotic = catalog[:documents].insert(source_id: src, urn: "u:demotic", language: "egy-Egyd",
                                         content_sha256: "x")
    bare = catalog[:documents].insert(source_id: src, urn: "u:bare", language: "egy", content_sha256: "x")
    catalog[:document_axes].insert(document_id: demotic, not_before: -300, not_after: -200,
                                   axis_source: "eleph")
    yield catalog, demotic, bare
  ensure
    catalog&.disconnect
  end

  def config_file(dir, body)
    path = File.join(dir, "artifact_scripts.yml")
    File.write(path, body)
    path
  end

  def test_derives_the_lane_only_for_configured_codes_and_leaves_other_lanes_alone
    with_catalog do |catalog, demotic, bare|
      Dir.mktmpdir do |dir|
        path = config_file(dir, <<~YAML)
          sources:
            eleph:
              egy-Egyd:
                script: egyd
                note: Demotic original
        YAML
        report = Nabu::Store::ArtifactScripts.derive!(catalog, config_path: path, registry: registry)
        assert_equal 1, report.minted

        row = Nabu::Store::ArtifactScripts.for_document(catalog, demotic)
        assert_equal "egyd", row[:artifact_script]
        assert_equal "Demotic original", row[:artifact_script_note]
        assert_nil Nabu::Store::ArtifactScripts.for_document(catalog, bare),
                   "an unconfigured code mints nothing — the lane exists on difference only"
        assert_equal 1, catalog[:document_axes].exclude(axis_source: "artifact-script").count,
                     "the dating lane's row is untouched"
      end
    end
  end

  def test_rederive_supersedes_wholesale_and_is_idempotent
    with_catalog do |catalog, _demotic, _bare|
      Dir.mktmpdir do |dir|
        path = config_file(dir, "sources:\n  eleph:\n    egy-Egyd: {script: egyd}\n")
        2.times { Nabu::Store::ArtifactScripts.derive!(catalog, config_path: path, registry: registry) }
        assert_equal 1, catalog[:document_axes].where(axis_source: "artifact-script").count,
                     "re-derive never duplicates the lane"
      end
    end
  end

  def test_an_unregistered_script_tag_is_refused_loudly
    with_catalog do |catalog, _demotic, _bare|
      Dir.mktmpdir do |dir|
        path = config_file(dir, "sources:\n  eleph:\n    egy-Egyd: {script: qqqq}\n")
        error = assert_raises(Nabu::Error) do
          Nabu::Store::ArtifactScripts.derive!(catalog, config_path: path, registry: registry)
        end
        assert_match(/qqqq/, error.message)
      end
    end
  end

  def test_absent_config_is_the_honest_no_op
    with_catalog do |catalog, _demotic, _bare|
      report = Nabu::Store::ArtifactScripts.derive!(catalog, config_path: "/nonexistent.yml",
                                                             registry: registry)
      assert_equal 0, report.minted
    end
  end

  # P86: the REAL config file's rows validate at TEST time, not
  # first at rebuild — every script tag must be a registry script, and
  # every row carries a note or is one of the two note-less P61 originals.
  # The compiler raises on unregistered tags at derive; this guard moves
  # that failure into the suite the moment a row is added.
  def test_the_shipped_config_rows_resolve_against_the_registry
    shipped = YAML.safe_load_file(
      File.join(Nabu::Config::PROJECT_ROOT, "config", "artifact_scripts.yml")
    ).fetch("sources")
    live_registry = Nabu::Lects.load(File.expand_path("../fixtures/nabu-lects", __dir__))
    shipped.each do |source, langs|
      langs.each do |lang, row|
        assert live_registry.script?(row.fetch("script")),
               "#{source}/#{lang}: artifact script #{row['script']} is not a registry tag"
      end
    end
    tags = shipped.values.flat_map { |langs| langs.values.map { |row| row["script"] } }.uniq.sort
    assert_equal %w[avst cprt egyd hant ital java lina linb phnx roro runr tibt ugar xsux], tags,
                 "the owner-ruled census set (2026-08-28; the Aegean-syllabary tags joined " \
                 "with the 2026-10-22 registry package that minted them for exactly this layer; " \
                 "runr for Menota's two runic manuscripts; java joined 2026-11-16 with the " \
                 "jv~java repair — the aksara-Jawa scan claim over jv-wikisource's Latin " \
                 "transliterations, the byte-guard-measured D60-b split; roro joined " \
                 "2026-11-22 with the registry's scripts-table mint for the CEIPP " \
                 "rongorongo corpus, held as Barthel numeric codes)"
  end

  # Menota's dan holdings are exactly its two RUNIC manuscripts (Codex
  # Runicus AM 28 8vo, the Mariaklage SKB A 120): the stored text is the
  # Latin-letter diplomatic level, the facsimile level is runes.
  def test_menota_dan_is_marked_runic
    shipped = YAML.safe_load_file(
      File.join(Nabu::Config::PROJECT_ROOT, "config", "artifact_scripts.yml")
    ).fetch("sources")
    assert_equal "runr", shipped.dig("menota", "dan", "script")
  end

  # The CEIPP rongorongo corpus is held as Barthel-system numeric
  # transliteration (Latin digits and punctuation, every object filed
  # under rap); the artifacts are incised in the undeciphered Rongorongo
  # glyphs — the registry's roro tag, minted for exactly this row.
  def test_ceipp_rongorongo_is_marked_rongorongo
    shipped = YAML.safe_load_file(
      File.join(Nabu::Config::PROJECT_ROOT, "config", "artifact_scripts.yml")
    ).fetch("sources")
    row = shipped.dig("ceipp-rongorongo", "rap")
    refute_nil row, "ceipp-rongorongo files every object under rap — the row keys on that stored code"
    assert_equal "roro", row["script"]
    refute_empty row["note"].to_s, "the row carries its census reading"
  end

  # The 2026-08-29 regression class: YAML resolves a DUPLICATE source key by
  # silently dropping the earlier section (a second `elephantine:` cost the
  # P61 egy-Egyd row its existence, invisible to every post-parse check).
  # Guard at the raw-text level: each source key appears exactly once.
  def test_the_shipped_config_has_no_duplicate_source_keys
    raw = File.read(File.join(Nabu::Config::PROJECT_ROOT, "config", "artifact_scripts.yml"))
    keys = raw.scan(/^  (\S+):\s*$/).flatten
    dupes = keys.tally.select { |_, count| count > 1 }.keys
    assert_empty dupes, "duplicate source sections (YAML keeps only the last): #{dupes.join(', ')}"
  end

  # The Digital Derge Kangyur and the SOAS Tibetan texts are held in
  # Tibetan script (the adapters store upstream's Unicode Tibetan), so
  # the artifact's script does not differ from the held surface and the
  # lane carries no row for them: a row would make `nabu show` claim a
  # Wylie romanization the reader never sees. Read from the fixtures'
  # own parsed passages, not from a note.
  def test_sources_held_in_tibetan_script_carry_no_artifact_row
    shipped = YAML.safe_load_file(
      File.join(Nabu::Config::PROJECT_ROOT, "config", "artifact_scripts.yml")
    ).fetch("sources")
    { "derge-kangyur" => Nabu::Adapters::DergeKangyur,
      "soas-tibetan" => Nabu::Adapters::SoasTibetan }.each do |slug, klass|
      adapter = klass.new
      workdir = Nabu::TestSupport.fixtures(slug)
      text = adapter.discover(workdir).flat_map { |ref| adapter.parse(ref).passages.map(&:text) }.join
      letters = text.scan(/\p{L}/)
      tibetan = letters.count { |char| char.match?(/\p{Tibetan}/) }
      assert_operator tibetan, :>, letters.size * 0.99, "#{slug}: the held surface is Tibetan script"
      assert_nil shipped[slug], "#{slug}: held in Tibetan script, so no artifact-script row"
    end
  end

  def test_elephantine_carries_both_its_rows
    shipped = YAML.safe_load_file(
      File.join(Nabu::Config::PROJECT_ROOT, "config", "artifact_scripts.yml")
    ).fetch("sources")
    assert_equal %w[egy-Egyd phn], shipped.fetch("elephantine").keys.sort,
                 "the P61 egyd row and the 2026-08-28 phnx row coexist in ONE section"
  end

  def teardown
    FileUtils.rm_rf(@law_dir) if @law_dir
  end

  def builder_law_catalog
    catalog = Nabu::Store.connect("sqlite::memory:")
    Nabu::Store.migrate!(catalog)
    src = catalog[:sources].insert(slug: "eleph", name: "E", adapter_class: "X", license_class: "open")
    catalog[:documents].insert(source_id: src, urn: "u:demotic", language: "egy-Egyd", content_sha256: "x")
    @law_dir = Dir.mktmpdir
    @law_config = config_file(@law_dir, "sources:\n  eleph:\n    egy-Egyd: {script: egyd}\n")
    catalog
  end

  def builder_law_build!(db) = Nabu::Store::ArtifactScripts.derive!(db, config_path: @law_config, registry: registry)

  def builder_law_starve!(db) = db[:documents].update(withdrawn: true)

  def builder_law_rows(db) = db[:document_axes].where(axis_source: "artifact-script")
end
