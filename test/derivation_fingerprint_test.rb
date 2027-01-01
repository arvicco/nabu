# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "prism"

# Nabu::DerivationFingerprint (P36-1): the honest per-source identity behind
# `rebuild --incremental`. Four inputs (canonical bytes, parser/pipeline code,
# fold rules, migration level) plus the entry's derivation-shaping registry
# flags. The cardinal rule under test: anything that could change derived rows
# must move the fingerprint; a weak identity must read as "never skip".
class DerivationFingerprintTest < Minitest::Test
  def setup
    @root = Dir.mktmpdir("nabu-fingerprint")
    @canonical = File.join(@root, "canonical")
    FileUtils.mkdir_p(@canonical)
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  # -- canonical identity: plain (non-git) trees ---------------------------

  def test_plain_tree_identity_tracks_content_not_mtime
    dir = write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    before = identity(dir)
    refute_nil before

    # mtime-only churn must not move the identity (content is the identity).
    FileUtils.touch(File.join(dir, "one.txt"), mtime: Time.now + 3600)
    assert_equal before, identity(dir)

    # One changed byte must move it.
    File.write(File.join(dir, "one.txt"), "Iliad\nμῆνιν!\n")
    refute_equal before, identity(dir)
  end

  def test_plain_tree_identity_sees_added_and_renamed_files
    dir = write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    before = identity(dir)

    File.write(File.join(dir, "two.txt"), "Odyssey\nἄνδρα\n")
    added = identity(dir)
    refute_equal before, added

    FileUtils.mv(File.join(dir, "two.txt"), File.join(dir, "renamed.txt"))
    refute_equal added, identity(dir)
  end

  def test_missing_dir_identity_is_weak
    assert_nil identity(File.join(@canonical, "absent"))
  end

  # -- canonical identity: git-backed trees --------------------------------

  def test_git_tree_identity_follows_head
    dir = git_tree("corpus", "one.txt" => "alpha\n")
    before = identity(dir)
    refute_nil before

    # Identity is HEAD-based: a new commit moves it.
    File.write(File.join(dir, "one.txt"), "beta\n")
    git(dir, "add", ".")
    git_commit(dir, "update")
    refute_equal before, identity(dir)
  end

  def test_git_tree_with_local_modifications_is_weak
    dir = git_tree("corpus", "one.txt" => "alpha\n")
    refute_nil identity(dir)

    # An uncommitted edit means HEAD no longer names the bytes on disk:
    # the identity is WEAK (nil) and the source must never be skipped.
    File.write(File.join(dir, "one.txt"), "tampered\n")
    assert_nil identity(dir)
  end

  # -- canonical identity: git-LFS materialization (P90-4) ------------

  def test_lfs_materialized_payload_is_vouched_not_weak
    payload = "REAL PAYLOAD BYTES\n" * 3
    dir = git_tree("corpus", "data.bin" => lfs_pointer(payload), "plain.txt" => "alpha\n")
    before = identity(dir)
    refute_nil before

    # LfsFetch materializes the payload in place: git sees ` M data.bin`
    # forever, but the bytes are EXACTLY what HEAD's pointer names — the
    # cdli shape (weak-by-design until this vouch).
    File.write(File.join(dir, "data.bin"), payload)
    vouched = identity(dir)
    refute_nil vouched, "a pointer-true materialization keeps the identity honest"
    assert_equal before, vouched, "identity stays HEAD-based — materialization is a content no-op"
  end

  def test_lfs_materialization_with_wrong_bytes_stays_weak
    payload = "REAL PAYLOAD BYTES\n"
    dir = git_tree("corpus", "data.bin" => lfs_pointer(payload))
    File.write(File.join(dir, "data.bin"), "tampered bytes\n")
    assert_nil identity(dir), "bytes that do not match the pointer's oid are ordinary dirt"
  end

  def test_lfs_vouch_never_covers_other_dirt
    payload = "REAL PAYLOAD BYTES\n"
    dir = git_tree("corpus", "data.bin" => lfs_pointer(payload), "plain.txt" => "alpha\n")
    File.write(File.join(dir, "data.bin"), payload)
    File.write(File.join(dir, "stray.txt"), "untracked\n")
    assert_nil identity(dir), "an untracked file beside a vouched materialization stays weak"
  end

  def test_git_attic_content_participates_in_the_identity
    dir = git_tree("corpus", "one.txt" => "alpha\n")
    # Mimic GitFetch's attic: excluded from git's sight, still canonical data.
    File.write(File.join(dir, ".git", "info", "exclude"), "/.attic/\n")
    attic = File.join(dir, ".attic")
    FileUtils.mkdir_p(attic)
    File.write(File.join(attic, "retired.txt"), "gone upstream\n")
    with_attic = identity(dir)
    refute_nil with_attic, "an excluded attic must not read as a dirty tree"
    refute_equal identity_without(dir, attic), with_attic

    File.write(File.join(attic, "retired.txt"), "gone upstream, edited\n")
    refute_equal with_attic, identity(dir)
  end

  # -- canonical identity: declared materializations (the declared-materializations rule, 2026-09-03) --

  def test_declared_materialization_is_hashed_not_weak
    dir = git_tree("corpus", "conllu.tar.gz" => "tracked archive bytes\n")
    texts = File.join(dir, "texts")
    FileUtils.mkdir_p(texts)
    File.write(File.join(texts, "a.conllu"), "extracted\n")

    assert_nil identity(dir), "undeclared untracked content stays weak — the honest default"

    strong = identity(dir, materialized: %w[texts])
    refute_nil strong, "a DECLARED materialization is tolerated — and hashed, never trusted blind"

    File.write(File.join(texts, "a.conllu"), "extracted, changed\n")
    refute_equal strong, identity(dir, materialized: %w[texts]),
                 "declared bytes participate in the identity — a change must move it"
  end

  def test_declared_materialization_never_covers_other_dirt
    dir = git_tree("corpus", "one.txt" => "alpha\n")
    FileUtils.mkdir_p(File.join(dir, "texts"))
    File.write(File.join(dir, "texts", "a.conllu"), "extracted\n")
    File.write(File.join(dir, "stray.txt"), "untracked\n")
    assert_nil identity(dir, materialized: %w[texts]),
               "the declaration covers exactly its paths — a stray beside them is ordinary dirt"
  end

  def test_declaration_of_an_absent_path_is_inert
    dir = git_tree("corpus", "one.txt" => "alpha\n")
    assert_equal identity(dir), identity(dir, materialized: %w[texts]),
                 "declaring a path the fetch has not materialized yet changes nothing"
  end

  def test_adapters_declare_their_canonical_materializations
    assert_equal %w[texts], Nabu::Adapters::Digiliblt.materialized_paths,
                 "digiliblt's fetch extracts the tracked conllu tarballs into texts/"
    assert_equal %w[parallels], Nabu::Adapters::Suttacentral.materialized_paths,
                 "suttacentral's fetch lands the sha-pinned parallels graph beside the tree"
    assert_equal [], Nabu::Adapter.materialized_paths,
                 "the default: an adapter materializes nothing into canonical"
  end

  def test_nested_git_repos_are_each_identified_by_head
    parent = File.join(@canonical, "kanripo-style")
    repo_a = git_tree("kanripo-style/KR1a0001", "a.txt" => "one\n")
    git_tree("kanripo-style/KR1a0002", "b.txt" => "two\n")
    before = identity(parent)
    refute_nil before

    File.write(File.join(repo_a, "a.txt"), "changed\n")
    git(repo_a, "add", ".")
    git_commit(repo_a, "update")
    refute_equal before, identity(parent)
  end

  # -- parser digest: per-family closure -----------------------------------

  def test_parser_closure_reaches_the_family_a_bare_constant_reference_names
    # Perseus references EpidocParser WITHOUT require_relative — the closure
    # must still see it (the under-rebuild sin lives exactly here).
    files = computer.parser_files(entry(adapter: "Nabu::Adapters::Perseus"))
    assert_includes files, adapter_path("perseus.rb")
    assert_includes files, adapter_path("epidoc_parser.rb")
    refute_includes files, adapter_path("tls_xml_parser.rb")
  end

  def test_parser_closure_is_per_family_not_whole_directory
    files = computer.parser_files(entry(adapter: "Nabu::Adapters::Tls"))
    assert_includes files, adapter_path("tls.rb")
    assert_includes files, adapter_path("tls_xml_parser.rb")
    refute_includes files, adapter_path("epidoc_parser.rb")
  end

  def test_parser_closure_follows_subclassing
    # First1kGreek subclasses Perseus: its closure must include perseus.rb
    # and the epidoc family behind it.
    files = computer.parser_files(entry(adapter: "Nabu::Adapters::First1kGreek"))
    assert_includes files, adapter_path("first1k_greek.rb")
    assert_includes files, adapter_path("perseus.rb")
    assert_includes files, adapter_path("epidoc_parser.rb")
  end

  # -- the other inputs ----------------------------------------------------

  def test_migration_level_is_the_latest_migration_number
    expected = Dir[File.join(Nabu::Store::MIGRATIONS_DIR, "*.rb")]
               .map { |file| File.basename(file).to_i }.max
    assert_equal expected, Nabu::DerivationFingerprint.migration_level
  end

  # The stamp carries the highest migration that can change a source's
  # rows: a migration that only adds builder or index tables (whose code
  # is outside every source stamp) moves no stamp.
  def test_the_stamp_level_skips_builder_table_migrations
    fp = Nabu::DerivationFingerprint
    numbers = Dir[File.join(Nabu::Store::MIGRATIONS_DIR, "*.rb")].map { |file| File.basename(file).to_i }
    assert_equal (numbers - fp::BUILDER_MIGRATIONS.keys).max, fp.stamp_migration_level
    assert_operator fp.stamp_migration_level, :<, fp.migration_level, "083 only adds builder tables"
    assert_equal fp.stamp_migration_level, computer.for_source(entry).migration_level
    fp::BUILDER_MIGRATIONS.each do |number, reason|
      assert_includes numbers, number, "BUILDER_MIGRATIONS names a missing migration #{number}"
      refute_empty reason
    end
    # A migration nobody classified shapes rows (the default).
    assert_equal 900, fp.stamp_migration_level_of([71, 72, 900])
    assert_equal 71, fp.stamp_migration_level_of([71, 72, 83])
  end

  # Whether a catalog at +applied+ may be brought to the code's schema by
  # an incremental run: only while every pending migration adds builder
  # tables alone.
  def test_pending_builder_migrations_do_not_refuse
    fp = Nabu::DerivationFingerprint
    latest = fp.migration_level
    assert_nil fp.schema_refusal(latest)
    assert_nil fp.schema_refusal(82), "083 adds builder tables only"
    assert_match(/full rebuild required/, fp.schema_refusal(70))
    assert_match(/full rebuild required/, fp.schema_refusal(latest + 1))
  end

  def test_registry_flags_move_the_fingerprint
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    plain = computer.for_source(entry)
    flagged = computer.for_source(entry(translations: true))
    refute_equal plain.combined, flagged.combined
    assert_equal :config, flagged.drift_against(stamp_row(plain))
  end

  # -- config DATA read at parse time --------------------------------------

  def test_an_mw_sigla_edit_dirties_the_mw_stamp
    # The gap: config/mw_sigla.yml shapes mw's citation rows with no code
    # change — before the config-data input an edit dirtied NO stamp.
    write_tree("mw", "one.txt" => "agni\n")
    mw = entry(slug: "mw", adapter: "Nabu::Adapters::Mw")
    before = computer.for_source(mw)

    with_changed_config_data_file("mw_sigla.yml") do
      after = computer(fresh: true).for_source(mw)
      refute_equal before.combined, after.combined, "a sigla edit must move mw's fingerprint"
      assert_equal :config, after.drift_against(stamp_row(before))
    end
  end

  def test_a_config_data_edit_moves_only_its_readers
    write_tree("corpus", "one.txt" => "Iliad\n")
    perseus = entry(adapter: "Nabu::Adapters::Perseus")
    before = computer.for_source(perseus)
    with_changed_config_data_file("mw_sigla.yml") do
      assert_equal before.combined, computer(fresh: true).for_source(perseus).combined
    end
  end

  def test_config_data_follows_the_parser_closure
    # dharma_tamil composes SouthIndianReigns (defined in adapters/) and the
    # shared Eras reader (outside adapters/) — both tables are its inputs.
    data = computer.config_data(entry(adapter: "Nabu::Adapters::DharmaTamil"))
    assert_equal %w[config/eras.yml config/south_indian_reigns.yml], data.keys
    assert_equal ["config/mw_sigla.yml"], computer.config_data(entry(adapter: "Nabu::Adapters::Mw")).keys
  end

  def test_data_free_sources_keep_their_config_json_shape
    # No churn: a source reading no config data stores the pre-existing
    # four-flag JSON byte for byte.
    json = computer.for_source(entry(adapter: "Nabu::Adapters::Perseus")).config_json
    assert_equal %w[classes fuzzy_index lemma_tier translations], JSON.parse(json).keys
  end

  def test_every_config_data_reader_names_existing_files
    Nabu::DerivationFingerprint::CONFIG_DATA_READERS.each do |reader, paths|
      paths.each do |rel|
        assert File.file?(File.join(Nabu::DerivationFingerprint::PROJECT_DIR, rel)), "#{reader}: #{rel} missing"
      end
    end
  end

  # The census guard: every config/ literal in adapter CODE is either a
  # declared config-data input or a fetch-vendored file (parse reads the
  # canonical copy). A new parse-time config file must join the map.
  def test_every_adapter_config_literal_is_covered
    vendored = %w[config/etruscan_loans.yml config/sabellic_loans.yml config/comma/selection.yml]
    declared = Nabu::DerivationFingerprint::CONFIG_DATA_READERS.values.flatten
    found = Dir[adapter_path("*.rb")].flat_map do |file|
      code = File.read(file).lines.grep_v(/\A\s*#/).join
      code.scan(%r{config/[\w./-]+\.\w+}) + code.scan(/"config", "([\w.-]+)"/).flatten.map { |name| "config/#{name}" }
    end
    assert_empty found.uniq - declared - vendored,
                 "parse-time config data unknown to DerivationFingerprint::CONFIG_DATA_READERS"
  end

  # -- fold-digest granularity (P39-1) -------------------------------------

  def test_fold_digest_scopes_modules_by_language
    assert_equal %w[normalize.rb], fold_module_names(["grc"])
    assert_equal %w[normalize.rb hani.rb], fold_module_names(["lzh"])
    assert_equal %w[normalize.rb hani.rb], fold_module_names(["och"])
    # jpn composes THROUGH hani (the generated table bakes Hani.fold in at
    # rake fold:jpn time) — a hani change must dirty jpn sources too.
    assert_equal %w[normalize.rb hani.rb jpn.rb], fold_module_names(["jpn"])
    # Union across a multi-language source; keyed by primary subtag.
    assert_equal %w[normalize.rb hani.rb], fold_module_names(%w[grc lzh-Hant])
    # The Tibetan subtags all consult the generated transcoder (P50-W3).
    assert_equal %w[normalize.rb xct.rb], fold_module_names(["xct"])
    assert_equal %w[normalize.rb xct.rb], fold_module_names(%w[bod otb])
  end

  def test_unknowable_languages_consult_every_fold_module
    # nil = "this source's language set is not reliably knowable" — it must
    # include ALL fold modules (dirty-more, never dirty-less).
    assert_equal %w[normalize.rb hani.rb jpn.rb xct.rb], fold_module_names(nil)
  end

  def test_fold_wiring_change_moves_every_source
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    before = computer.for_source(entry, languages: ["grc"])
    after = with_changed_fold_file("normalize.rb") do
      computer(fresh: true).for_source(entry, languages: ["grc"])
    end
    refute_equal before.combined, after.combined
    assert_equal :fold, after.drift_against(stamp_row(before))
    assert_equal %w[normalize.rb], after.fold_blame(stamp_row(before))
  end

  def test_jpn_module_change_moves_jpn_sources_only
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    jpn_before = computer.for_source(entry, languages: ["jpn"])
    grc_before = computer.for_source(entry, languages: ["grc"])
    jpn_after, grc_after = with_changed_fold_file("jpn.rb") do
      changed = computer(fresh: true)
      [changed.for_source(entry, languages: ["jpn"]),
       changed.for_source(entry, languages: ["grc"])]
    end
    refute_equal jpn_before.combined, jpn_after.combined
    assert_equal :fold, jpn_after.drift_against(stamp_row(jpn_before))
    assert_equal %w[jpn.rb], jpn_after.fold_blame(stamp_row(jpn_before))
    assert_equal grc_before.combined, grc_after.combined,
                 "a jpn fold change must not dirty a non-jpn source"
  end

  def test_hani_module_change_moves_lzh_och_and_jpn_sources_not_others
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    before = %w[lzh och jpn lat].to_h { |code| [code, computer.for_source(entry, languages: [code])] }
    after = with_changed_fold_file("hani.rb") do
      changed = computer(fresh: true)
      %w[lzh och jpn lat].to_h { |code| [code, changed.for_source(entry, languages: [code])] }
    end
    %w[lzh och jpn].each do |code|
      refute_equal before[code].combined, after[code].combined, "#{code} must dirty on a hani change"
      assert_equal %w[hani.rb], after[code].fold_blame(stamp_row(before[code]))
    end
    assert_equal before["lat"].combined, after["lat"].combined,
                 "a hani change must not dirty a non-CJK source"
  end

  def test_fold_modules_left_the_shared_core_and_are_provably_covered
    # The asymmetry doctrine: hani.rb/jpn.rb may leave the shared-core digest
    # ONLY because the per-source fold digest provably covers them — every
    # excluded fold module must have a digest path AND at least one consulting
    # language, or its changes would silently under-rebuild (the sin).
    excluded_folds = %w[hani.rb jpn.rb xct.rb]
    excluded_folds.each do |name|
      assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, name
    end
    assert_equal excluded_folds.sort, Nabu::DerivationFingerprint::FOLD_MODULE_PATHS.keys.sort
    consulted = Nabu::DerivationFingerprint::FOLD_LANGUAGES.values.flatten.uniq.sort
    assert_equal excluded_folds.sort, consulted
  end

  # -- the fetch transport -------------------------------------------------

  # The rule for a dropped wire decides only whether a fetch asks again:
  # it shapes no parsed row, so an edit to it must not dirty every stamp.
  # It stays out only while every file that loads it is out of the core
  # too (fetch code), and while no file of the core names it.
  def test_the_dropped_wire_rule_is_out_of_the_shared_core
    assert_in_no_digest "dropped_wire.rb"
    lib = Nabu::DerivationFingerprint::LIB_DIR
    core = computer.shared_core_files
    refute(core.any? { |file| file.end_with?("/dropped_wire.rb") })
    naming = (core - [File.join(lib, "derivation_fingerprint.rb")]).select do |file|
      File.read(file).lines.grep_v(/\A\s*#/).join.match?(/DroppedWire|dropped_wire/)
    end
    assert_empty naming.map { |file| file.delete_prefix("#{lib}/") }, "core code naming the dropped-wire rule"
  end

  # -- the data_build exclusion (owner ruling D50-b) -----------------------

  def test_data_build_left_the_shared_core
    # D50-b: the nabu-data production rail is producer-only — it READS the
    # catalog and writes CSV datasets into an external clone — so a
    # data_build packet must not dirty every source's fingerprint. The
    # purity scan below is what keeps this exclusion honest.
    assert_in_no_digest "data_build.rb", *lib_files("data_build")
  end

  # Files (relative to lib/) allowed to name DataBuild or require a
  # data_build path. Only the INWARD direction is forbidden: data_build code
  # may require the rest of Nabu freely (it is a consumer); nothing that
  # shapes stored data may consume data_build.
  DATA_BUILD_EXEMPT = [
    /\Anabu(_core)?\.rb\z/, # the require manifests
    %r{\Anabu/data_build(\.rb\z|/)},         # the rail itself
    %r{\Anabu/cli(\.rb\z|/)},                # the CLI legitimately drives builds
    %r{\Anabu/derivation_fingerprint\.rb\z}, # names the exclusion
    # The offline xct fold-table generator (rake fold:xct): ops/ is already
    # outside every digest (EXCLUDED_DIRS); it borrows DataBuild::CsvWriter's
    # ID discipline so the published wylie-fold dataset and the generated
    # table stay in step, and its runtime product (xct.rb) IS fingerprinted
    # as a fold module — the reference cannot influence stored data.
    %r{\Anabu/ops/xct_fold_builder\.rb\z}
  ].freeze

  def test_no_derivation_code_references_data_build
    lib = File.expand_path(File.join("..", "lib"), __dir__)
    pattern = /\bDataBuild\b|require(?:_relative)?\s+["'][^"']*data_build/
    offenders = Dir[File.join(lib, "**", "*.rb")].select do |file|
      rel = file.delete_prefix("#{lib}#{File::SEPARATOR}")
      DATA_BUILD_EXEMPT.none? { |exempt| rel.match?(exempt) } &&
        File.read(file).match?(pattern)
    end
    assert_empty offenders,
                 "data_build is excluded from the derivation fingerprint (D50-b) because it " \
                 "cannot influence stored data — this reference breaks that assumption; " \
                 "either remove it or revert the fingerprint exclusion. Offenders:\n" \
                 "#{offenders.join("\n")}"
  end

  # -- the CLI exclusion: cli.rb and its carved-out area files -------------

  # The CLI is the operator surface, not derivation code: cli.rb has always
  # been an EXCLUDED_FILES entry, and the area files carved out of it under
  # cli/ inherit that posture through EXCLUDED_DIRS. Without the dir entry
  # the split would silently move ~13k lines INTO the shared core and dirty
  # every source's stamp on every CLI edit.
  def test_cli_and_its_area_files_left_the_shared_core
    area_files = lib_files("cli")
    refute_empty area_files
    assert_in_no_digest "cli.rb", *area_files
  end

  # -- the research exporter exclusion (P121-1, the data_build posture) ----

  # `nabu export` tables are producer-only: they READ the catalog and the
  # links journal and write files under exports/ — so an exporter packet
  # must not dirty every source's fingerprint. Same purity contract as
  # data_build: nothing that shapes stored data may consume Nabu::Export.
  EXPORT_EXEMPT = [
    /\Anabu(_core)?\.rb\z/, # the require manifests
    %r{\Anabu/export(\.rb\z|/)},             # the exporter itself
    %r{\Anabu/cli(\.rb\z|/)},                # the CLI drives exports
    %r{\Anabu/derivation_fingerprint\.rb\z}  # names the exclusion
  ].freeze

  # A reference to the exporter: the Nabu::Export constant, or a require
  # of a file or directory NAMED export (nabu/export.rb, nabu/export/…).
  # The query side's own serializers (Query::ConcordExport, required as
  # query/concord_export) are reader-side formatters, not the exporter —
  # the word boundary keeps them out exactly as the Query:: lookbehind does.
  EXPORT_REFERENCE = %r{\bNabu::Export\b|(?<!Query::)\bExport::|
                        require(?:_relative)?\s+["'][^"']*(?<!query/)\bexport["'/]}x

  def test_the_export_reference_pattern_flags_the_exporter_and_only_it
    ['require_relative "../export"', 'require "nabu/export/tables"', "Nabu::Export.write",
     "Export::Tables.new"].each { |line| assert_match EXPORT_REFERENCE, line }
    ['require_relative "../query/concord_export"', "Query::ConcordExport.serialize(rows, format)",
     'require_relative "query/export"'].each { |line| refute_match EXPORT_REFERENCE, line }
  end

  def test_export_left_the_shared_core_and_nothing_derived_consumes_it
    assert_in_no_digest "export.rb", *lib_files("export")
    lib = File.expand_path(File.join("..", "lib"), __dir__)
    offenders = Dir[File.join(lib, "**", "*.rb")].select do |file|
      rel = file.delete_prefix("#{lib}#{File::SEPARATOR}")
      EXPORT_EXEMPT.none? { |exempt| rel.match?(exempt) } && File.read(file).match?(EXPORT_REFERENCE)
    end
    assert_empty offenders, "the exporter is excluded from the derivation fingerprint because it cannot " \
                            "influence stored data — this reference breaks that. Offenders:\n#{offenders.join("\n")}"
  end

  def test_legacy_single_sha_fold_stamp_reads_dirty_with_full_blame
    # Stamps written before P39-1 carry one whole-table sha: they must read
    # dirty (:fold) — the rebless task, not silent acceptance, migrates them.
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    current = computer.for_source(entry, languages: ["jpn"])
    legacy = stamp_row(current).merge(fold_digest: "a" * 64, fingerprint: "b" * 64)
    assert_equal :fold, current.drift_against(legacy)
    assert_equal %w[hani.rb jpn.rb normalize.rb], current.fold_blame(legacy)
  end

  def test_weak_identity_has_no_combined_fingerprint
    dir = git_tree("corpus", "one.txt" => "alpha\n")
    File.write(File.join(dir, "one.txt"), "tampered\n")
    fingerprint = computer.for_source(entry)
    assert_predicate fingerprint, :weak?
    assert_nil fingerprint.combined
  end

  def test_drift_against_names_the_changed_component
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    before = computer.for_source(entry)
    assert_nil before.drift_against(stamp_row(before))

    File.write(File.join(@canonical, "corpus", "one.txt"), "Iliad\nμῆνιν!\n")
    after = computer(fresh: true).for_source(entry)
    assert_equal :canonical, after.drift_against(stamp_row(before))
    assert_equal :unstamped, after.drift_against(nil)
  end

  # drift_against stays the first blame; drifts_against names EVERY drifted
  # component, so parser drift behind a canonical move is not hidden.
  def test_drifts_against_names_every_drifted_component
    write_tree("corpus", "one.txt" => "Iliad\nμῆνιν\n")
    before = computer.for_source(entry)
    assert_empty before.drifts_against(stamp_row(before))
    assert_equal [:unstamped], before.drifts_against(nil)

    File.write(File.join(@canonical, "corpus", "one.txt"), "Iliad\nμῆνιν!\n")
    after = computer(fresh: true).for_source(entry)
    stale = stamp_row(before).merge(parser_digest: "0" * 64, config_json: "{}")
    assert_equal %i[canonical parser config], after.drifts_against(stale)
    assert_equal :canonical, after.drift_against(stale), "the first blame is unchanged"
    assert_equal [:canonical], after.drifts_against(stamp_row(before))
    formula = stamp_row(after).merge(fingerprint: "f" * 64)
    assert_equal [:config], after.drifts_against(formula), "a formula-only change still blames config"
  end

  # -- P89-1 (owner ruling, option c): the corpus-builder carve-out --------

  def test_builder_files_are_carved_out_of_the_shared_core
    # The asymmetry doctrine's sanctioned exit: a file may leave the global
    # digest ONLY when a scoped mechanism provably covers it — here the
    # builders digest + the __corpus-builders__ sentinel stamp.
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_DIRS, "store/timeline_builder"
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/timeline_builder.rb"
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/facet_builder.rb"
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/passage_facet_builder.rb"
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/entry_facet_builder.rb"
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/entity_index.rb"
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/loan_index.rb"
  end

  def test_the_builders_digest_censuses_every_carved_file
    files = Nabu::DerivationFingerprint.builder_files
    %w[timeline_builder.rb facet_builder.rb passage_facet_builder.rb entry_facet_builder.rb entity_index.rb
       loan_index.rb
       metadata_dates.rb silver_dates.rb date_shelf.rb].each do |basename|
      assert files.any? { |file| file.end_with?(basename) },
             "#{basename} must be inside the covering builders digest"
    end
    # Census completeness: every carved path is covered — nothing under the
    # excluded builder dirs/files escapes both digests (the under-rebuild sin).
    carved_dir = File.join(Nabu::DerivationFingerprint::LIB_DIR, "store", "timeline_builder")
    Dir[File.join(carved_dir, "**", "*.rb")].each do |file|
      assert_includes files, file, "#{file} is excluded from the core but not covered"
    end
  end

  def test_a_builder_file_change_moves_the_builders_digest_not_the_parser_digest
    before_builders = Nabu::DerivationFingerprint.builders_digest
    before_parser = computer.for_source(entry).parser_digest

    with_changed_builder_file("metadata_dates.rb") do
      refute_equal before_builders, Nabu::DerivationFingerprint.builders_digest,
                   "the covering digest must see the change"
      assert_equal before_parser, computer(fresh: true).for_source(entry).parser_digest,
                   "a builder-only edit must not dirty per-source parser digests (owner ruling)"
    end
  end

  # -- builder-side config data -------------------------------------------
  # The per-source map (CONFIG_DATA_READERS) covers parse-time config; the
  # builders read their own ruled tables (kind folds, facet map, period
  # bands, regnal years, archive/work eras, entity scope, artifact scripts).
  # An edit to one ALONE, with zero dirty sources, must re-run the builders.

  def test_a_kind_map_edit_moves_the_builders_digest
    before = Nabu::DerivationFingerprint.builders_digest
    with_changed_config_data_file("kind_map.yml") do
      refute_equal before, Nabu::DerivationFingerprint.builders_digest,
                   "a kind_map.yml edit must re-run the builders"
    end
  end

  def test_every_builder_config_file_moves_the_builders_digest
    before = Nabu::DerivationFingerprint.builders_digest
    Nabu::DerivationFingerprint.builder_config_files.each do |rel|
      with_changed_config_data_file(File.basename(rel)) do
        refute_equal before, Nabu::DerivationFingerprint.builders_digest, "#{rel} is not in the builders digest"
      end
    end
  end

  def test_builder_config_census_names_existing_files
    files = Nabu::DerivationFingerprint.builder_config_files
    %w[kind_map.yml kind_classes.yml facet_map.yml period_bands.yml regnal_years.yml archive_axes.yml
       work_eras.yml entity_index.yml artifact_scripts.yml].each do |name|
      assert_includes files, "config/#{name}"
    end
    files.each do |rel|
      assert File.file?(File.join(Nabu::DerivationFingerprint::PROJECT_DIR, rel)), "#{rel} missing"
    end
  end

  # The census guard: every declared reader is genuinely reached by a
  # builder pass (builder code or the incremental's corpus_builders), so a
  # stale map entry is caught; and every builder-file reader constant that
  # loads a config table is declared.
  def test_builder_config_readers_are_reached_by_the_builder_pass
    lib = Nabu::DerivationFingerprint::LIB_DIR
    code = (Nabu::DerivationFingerprint.builder_files + [File.join(lib, "incremental_rebuild.rb")])
           .map { |file| File.read(file).lines.grep_v(/\A\s*#/).join }.join("\n")
    Nabu::DerivationFingerprint::BUILDER_CONFIG_READERS.each_key do |reader|
      assert_match(/\b#{reader}\b/, code, "#{reader} is declared but no builder pass reaches it")
    end
    table_loaders = %w[PeriodBands RegnalYears ArchiveAxes WorkEras Eras SouthIndianReigns FacetMap Kinds PhiConcordance
                       EntityIndex ArtifactScripts GregoryAlandDates]
    builder_code = Nabu::DerivationFingerprint.builder_files
                                              .map { |file| File.read(file).lines.grep_v(/\A\s*#/).join }.join("\n")
    table_loaders.each do |reader|
      next unless builder_code.match?(/\bNabu::#{reader}\b|\bStore::#{reader}\b|\b#{reader}\.(default|load)/)

      assert Nabu::DerivationFingerprint::BUILDER_CONFIG_READERS.key?(reader),
             "builder code reads #{reader} but BUILDER_CONFIG_READERS does not declare it"
    end
  end

  # -- P112-4: the fulltext-index carve-out ---------------------------
  # The P111 lesson: three index-side commits dirtied every source's parse
  # stamp, pricing the next incremental as a full catalog replay for edits
  # that cannot change one parsed row. Index-only files leave the shared
  # core under the same sanctioned exit as the builders: a covering digest
  # + sentinel stamp, and drift re-derives the INDEX, never the catalog.

  def test_index_files_are_carved_out_of_the_shared_core
    Nabu::DerivationFingerprint::INDEX_FILES.each do |rel|
      assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, rel,
                      "#{rel} must be excluded from the shared core (covered by the index digest)"
    end
    assert_includes Nabu::DerivationFingerprint::INDEX_FILES, "store/indexer.rb"
  end

  def test_the_index_core_digest_censuses_every_carved_file
    files = Nabu::DerivationFingerprint.index_files
    Nabu::DerivationFingerprint::INDEX_FILES.each do |rel|
      assert files.any? { |file| file.end_with?(rel) },
             "#{rel} is excluded from the core but not covered by the index digest"
    end
  end

  def test_an_index_file_change_moves_the_index_digest_not_the_parser_digest
    before_index = Nabu::DerivationFingerprint.index_core_digest
    before_parser = computer.for_source(entry).parser_digest

    with_changed_index_file("indexer.rb") do
      refute_equal before_index, Nabu::DerivationFingerprint.index_core_digest,
                   "the covering digest must see the change"
      assert_equal before_parser, computer(fresh: true).for_source(entry).parser_digest,
                   "an index-only edit must not dirty per-source parser digests (the P111 lesson)"
    end
  end

  # The lemma-key registry and fold (lemma_keys.rb) shape only
  # passage_lemmas rows: an edit to it re-derives the index, never a
  # catalog stamp.
  def test_the_lemma_key_registry_is_index_core
    assert_includes Nabu::DerivationFingerprint::INDEX_FILES, "lemma_keys.rb"
    before_parser = computer.for_source(entry).parser_digest
    before_index = Nabu::DerivationFingerprint.index_core_digest
    with_changed_index_file("lemma_keys.rb") do
      refute_equal before_index, Nabu::DerivationFingerprint.index_core_digest
      assert_equal before_parser, computer(fresh: true).for_source(entry).parser_digest
    end
  end

  # A lemma layer's projection reads its layer's own read seam (the Pāli
  # layer: adapters/pali_lemma_layer.rb): every file the layer registry
  # requires is index code, so an edit to a seam re-derives the index.
  def test_the_lemma_layers_read_seams_are_covered_by_the_index_digest
    files = Nabu::DerivationFingerprint.index_files
    assert(files.any? { |file| file.end_with?("adapters/pali_lemma_layer.rb") })
    before_index = Nabu::DerivationFingerprint.index_core_digest
    with_changed_index_file("pali_lemma_layer.rb") do
      refute_equal before_index, Nabu::DerivationFingerprint.index_core_digest
    end
  end

  # Read-only gauge code (fts_structure.rb) derives nothing on either side
  # — plain exclusion, no covering digest owed.
  def test_the_structure_gauge_is_plainly_excluded
    assert_includes Nabu::DerivationFingerprint::EXCLUDED_FILES, "store/fts_structure.rb"
    refute_includes Nabu::DerivationFingerprint::INDEX_FILES, "store/fts_structure.rb"
  end

  # The links-stage stamp machinery shapes no catalog row: it decides which
  # links scopes carry, and its own identity changes move the scope stamps
  # it computes (link_stamps_test). Plain exclusion, like the batch
  # producers it stamps.
  # The mined-layers machinery (the cost law) shapes no catalog row either:
  # the classification, the gateway, the read union and the mine verbs
  # live entirely on the links side.
  def test_the_links_stamp_machinery_is_excluded_from_the_shared_core
    assert_in_no_digest(*%w[link_stamps.rb store/source_content_identity.rb mined_layers.rb store/mined_links.rb
                            store/link_layers.rb links_mine_commands.rb])
  end

  # -- reader-side and bookkeeping files out of the core -------------------

  # The fingerprint computes stamps and derives no row. A membership edit
  # (a file carved out or let back in) moves the shared-core digest by
  # itself — the token list changes — so the file need not digest itself;
  # while it did, every edit to its lists (a builder file named, a reason
  # written) dirtied every source's stamp.
  def test_the_fingerprint_does_not_digest_itself
    assert computer.send(:excluded?, File.join(Nabu::DerivationFingerprint::LIB_DIR, "derivation_fingerprint.rb"))
  end

  def test_a_membership_edit_moves_the_shared_core_digest_by_itself
    before = computer.send(:shared_core_digest)
    carved = Nabu::DerivationFingerprint.new(config: config)
    original = carved.method(:excluded?)
    carved.define_singleton_method(:excluded?) do |file|
      file.end_with?("/store/loader.rb") || original.call(file)
    end
    refute_equal before, carved.send(:shared_core_digest)
  end

  # The text-quality label and the tier list are read at render time and
  # in a search's source filter; no parser, loader, indexer or model
  # names them, so no derived row can depend on them.
  def test_the_render_time_label_and_the_tier_list_are_out_of_the_core
    assert_in_no_digest "text_quality.rb", "tier_list.rb"
    assert_empty core_code_naming(/\b(TextQuality|TierList)\b|require_relative\s+["'][^"']*(text_quality|tier_list)/)
  end

  # The reader's screens (`nabu server`) read the catalogue through the
  # assistant tools (mcp/, out on the same footing) and write no row.
  def test_the_screens_are_out_of_the_core
    assert_in_no_digest(*lib_files("ui"))
    assert_empty core_code_naming(%r{\bUI::|require_relative\s+["'][^"']*\bui/})
  end

  # The inspected-text detector and its catalogue scan are checks over
  # rows already derived (the conformance invariant, the verify pass, the
  # scrub tool); no core code calls them (store.rb's manifest only
  # requires the scan).
  def test_the_inspected_text_detector_is_out_of_the_core
    assert_in_no_digest "inspected_text.rb", "store/inspected_text_scan.rb"
    assert_empty core_code_naming(/\bInspectedText(Scan)?\b/)
  end

  # The run recorder writes the history ledger (db/history.sqlite3), never
  # a catalogue row; the load it wraps is the caller's block, and no
  # loader calls it. The store/rebuild_runs.rb and sync_runner.rb footing.
  # Its findings table (store/run_findings.rb) stays IN: the loaders run
  # its collector while they load.
  def test_the_run_recorder_is_out_of_the_core_and_its_collector_in
    assert_in_no_digest "store/run_recorder.rb"
    assert_includes computer.shared_core_files, File.join(Nabu::DerivationFingerprint::LIB_DIR, "store/run_findings.rb")
    code = File.read(File.join(Nabu::DerivationFingerprint::LIB_DIR, "store/run_recorder.rb"))
               .lines.grep_v(/\A\s*#/).join
    refute_match(/\b(Loader|DictionaryLoader|Indexer|Document|Passage|Source|Store\.connect)\b/, code)
    assert_empty core_code_naming(/\bRunRecorder\b/).grep(%r{\Astore/(loader|dictionary_loader|indexer)})
  end

  # The wiktextract family's code list decides only which split files the
  # hub's fetch writes; a shelf parses its own split file, which its
  # canonical identity covers. Held in wiktextract.rb, the list sat in
  # every shelf's parser closure, so each new shelf dirtied all its
  # siblings. Outside adapters/, no closure reaches it.
  def test_the_wiktextract_family_list_is_in_no_shelf_closure
    rel = "fetch/wiktextract_family.rb"
    assert_in_no_digest rel
    files = computer.parser_files(entry(adapter: "Nabu::Adapters::WiktionaryLa"))
    assert_includes files, adapter_path("wiktextract.rb")
    refute(files.any? { |file| file.end_with?("/#{rel}") })
    refute_match(/^\s*FAMILY_CODES\s*=\s*%w/, File.read(adapter_path("wiktextract.rb")))
    assert_same Nabu::WiktextractFamily::CODES, Nabu::Adapters::Wiktextract::FAMILY_CODES
  end

  def with_changed_index_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:index_file_digest)
    singleton.define_method(:index_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:index_file_digest, original)
  end

  # -- the derivation graph: the shared and scoped cores are computed ------

  # The shared core is what the full rebuild's own code reaches: the
  # loaders, the models, the store and what the adapter base class names
  # are in it; the operator's and the reader's code is in no digest.
  def test_the_shared_core_is_what_the_full_rebuild_reaches
    lib = Nabu::DerivationFingerprint::LIB_DIR
    shared = computer.shared_core_files
    %w[rebuild.rb store.rb store/loader.rb store/dictionary_loader.rb store/content_hash.rb store/passage.rb
       model/passage.rb adapter.rb shell.rb zip_reader.rb].each do |rel|
      assert_includes shared, File.join(lib, rel), "#{rel} shapes every source's rows"
    end
    assert_in_no_digest(*%w[incremental_rebuild.rb reader_commands.rb query/search.rb mcp/server.rb
                            store/stage_timings.rb eta.rb rebuild_profile.rb catalog_write_lock.rb
                            store/derivation_stamp.rb backup/generations.rb tool_bootstrap.rb public_hygiene.rb])
    refute(shared.any? { |file| file.start_with?(File.join(lib, "adapters") + File::SEPARATOR) },
           "adapter files are each source's own closure, never the shared core")
  end

  # A core file only some adapters reach joins THOSE sources' parser
  # digests: a crosswalk edit dirties the inscription shelves that read
  # it, not Perseus.
  def test_a_scoped_core_file_moves_only_the_sources_that_reach_it
    edh = entry(slug: "edh", adapter: "Nabu::Adapters::Edh")
    perseus = entry(slug: "perseus", adapter: "Nabu::Adapters::Perseus")
    crosswalk = File.join(Nabu::DerivationFingerprint::LIB_DIR, "crosswalks", "tm_pleiades_crosswalk.rb")
    assert_includes computer.scoped_core_files(edh), crosswalk
    refute_includes computer.shared_core_files, crosswalk
    before = [computer.for_source(edh).parser_digest, computer.for_source(perseus).parser_digest]

    after = with_changed_code_file("tm_pleiades_crosswalk.rb") do
      fresh = computer(fresh: true)
      [fresh.for_source(edh).parser_digest, fresh.for_source(perseus).parser_digest]
    end

    refute_equal before[0], after[0], "the reader of the crosswalk must move"
    assert_equal before[1], after[1], "a source that never reaches it must not"
  end

  # Derivation code that reaches into reader code makes that code row-
  # shaping for its sources: the Monier-Williams crosswalk folds
  # headwords through Query::Define at parse time, and the Sefaria
  # lexicons mend glosses through Query::GlossMend — both were outside
  # every digest while query/ was excluded whole.
  def test_reader_code_a_parser_calls_is_in_its_scoped_core
    lib = Nabu::DerivationFingerprint::LIB_DIR
    assert_includes computer.scoped_core_files(entry(slug: "mvp", adapter: "Nabu::Adapters::Mvp")),
                    File.join(lib, "query", "define.rb")
    assert_includes computer.scoped_core_files(entry(slug: "jastrow", adapter: "Nabu::Adapters::Jastrow")),
                    File.join(lib, "query", "gloss_mend.rb")
  end

  # A per-source row in an index file's registry counts per source: a
  # new source's row (with its line in the file's header census) leaves
  # the index digest and every other source as they were.
  def test_a_new_row_in_a_per_source_table_moves_only_its_source
    path = File.join(Nabu::DerivationFingerprint::LIB_DIR, "lemma_keys.rb")
    text = File.read(path)
    added = text.sub("    REGISTRY = {\n", "    REGISTRY = {\n      \"newcomer\" => Spec.new(keys: %w[lemma]),\n")
                .sub("  module LemmaKeys\n", "  # - newcomer: \"lemma\".\n  module LemmaKeys\n")
    refute_equal text, added
    before_text, before_rows = Nabu::DerivationFingerprint.split_table(text, "REGISTRY")
    after_text, after_rows = Nabu::DerivationFingerprint.split_table(added, "REGISTRY")
    assert_equal before_text, after_text, "the index digest reads the file without its rows and comments"
    assert_equal ["newcomer"], after_rows.keys - before_rows.keys
    assert_equal before_rows, after_rows.except("newcomer")
    refute_equal text.gsub(/^\s*#.*\n/, ""), before_text, "the rows themselves are cut out"
  end

  def test_a_changed_row_moves_its_source_and_neither_the_index_nor_another_source
    bhsa = entry(slug: "bhsa", adapter: "Nabu::Adapters::Bhsa")
    perseus = entry(slug: "perseus", adapter: "Nabu::Adapters::Perseus")
    before = [computer.for_source(bhsa).parser_digest, computer.for_source(perseus).parser_digest,
              Nabu::DerivationFingerprint.index_core_digest]
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:per_source_table)
    singleton.define_method(:per_source_table) do |path|
      text, rows = original.call(path)
      path.end_with?("/lemma_keys.rb") ? [text, rows.merge("bhsa" => "a changed row")] : [text, rows]
    end
    fresh = computer(fresh: true)
    after = [fresh.for_source(bhsa).parser_digest, fresh.for_source(perseus).parser_digest,
             Nabu::DerivationFingerprint.index_core_digest]
    refute_equal before[0], after[0], "the row's source moves"
    assert_equal before[1..], after[1..], "the index and every other source stay"
  ensure
    singleton&.define_method(:per_source_table, original) if original
  end

  # ROWLESS is the short explicit list of files the derivation path names
  # that cannot shape a row. Each entry says why, exists, and is reached
  # (an entry nothing reaches is dead weight: the graph already leaves
  # the file out).
  def test_every_rowless_entry_is_reached_and_says_why
    lib = Nabu::DerivationFingerprint::LIB_DIR
    reached = computer.send(:reached, [File.join(lib, Nabu::DerivationFingerprint::DERIVATION_ROOT)] +
                                      Dir[File.join(lib, "adapters", "*.rb")])
    Nabu::DerivationFingerprint::ROWLESS.each do |rel, reason|
      path = File.join(lib, rel)
      assert File.file?(path), "ROWLESS names a missing file: #{rel}"
      refute_empty reason.to_s.strip, "#{rel} must say why it shapes no row"
      assert_includes reached, path, "#{rel} is reached by nothing: drop it from ROWLESS"
    end
    assert_empty Nabu::DerivationFingerprint::PARSE_READ_TRANSPORT - Nabu::DerivationFingerprint::ROWLESS.keys
  end

  # The guard behind ROWLESS: no adapter's parse side (nor the base
  # class's, adapter.rb) (the Loader-facing
  # methods and every method they call by name in the same file) names a
  # constant a ROWLESS file defines — except the pinned named limit,
  # PARSE_READ_TRANSPORT, which may only shrink. What it cannot see: a
  # reach through core code (rebuild.rb naming a ROWLESS file is judged
  # by the reason written beside it), and a call the name-based call
  # graph cannot follow (a method reached through an object or a block).
  PARSE_SIDE = %w[discover discover_with_attic parse discovery_skips rule_skipped_urns materialized_paths].freeze
  # Verified false positives, as [adapter file, ROWLESS file] pairs.
  PARSE_SIDE_EXEMPT = {
    %w[adapters/polyglotta_tlb.rb redirect_follow.rb] =>
      "discovery_skips builds the crawl engine for its ledger view; the fetch lambda in it runs only in fetch",
    %w[adapters/inel_corpus.rb version.rb] =>
      "self.class::VERSION is each INEL corpus's own constant; read lexically it names Nabu::VERSION"
  }.freeze

  def test_no_parse_side_reads_a_rowless_file_beyond_the_named_limit
    lib = Nabu::DerivationFingerprint::LIB_DIR
    graph = computer.send(:code_graph)
    rowless = Nabu::DerivationFingerprint.rowless_paths
    hits = Hash.new { |hash, key| hash[key] = [] }
    [File.join(lib, "adapter.rb"), *Dir[File.join(lib, "adapters", "*.rb")]].each do |file|
      ParseSide.new(file).references.each do |chain, path|
        graph.resolve(chain, path).flat_map { |fqn| graph.bodies_of(fqn) }.each do |target|
          pair = [file, target].map { |path| path.delete_prefix("#{lib}/") }
          hits[pair.last] << pair.first if rowless.include?(target) && !PARSE_SIDE_EXEMPT.key?(pair)
        end
      end
    end
    offenders = hits.except(*Nabu::DerivationFingerprint::PARSE_READ_TRANSPORT)
    assert_empty offenders, "an adapter's parse side reads a ROWLESS file — it shapes rows:\n" \
                            "#{offenders.map { |rel, files| "#{rel} <= #{files.uniq.join(', ')}" }.join("\n")}"
    assert_empty Nabu::DerivationFingerprint::PARSE_READ_TRANSPORT - hits.keys,
                 "a PARSE_READ_TRANSPORT entry no parse side reads any more: drop it from the named limit"
  end

  # The parse side of one adapter file: the constants (with the lexical
  # scopes they are written in) named inside PARSE_SIDE methods and every
  # method they call by bare name, transitively, within the file.
  class ParseSide < Prism::Visitor
    def initialize(file)
      super()
      @file = file
      @chain = []
      @method = nil
      @calls = Hash.new { |hash, key| hash[key] = [] }
      @constants = Hash.new { |hash, key| hash[key] = [] }
    end

    def references
      Prism.parse(File.read(@file)).value.accept(self)
      reached = PARSE_SIDE.dup
      queue = reached.dup
      until queue.empty?
        @calls[queue.shift].each do |name|
          next if reached.include?(name)

          reached << name
          queue << name
        end
      end
      reached.flat_map { |name| @constants[name] }.uniq
    end

    def visit_module_node(node) = scope(node) { super }
    def visit_class_node(node) = scope(node) { super }

    def visit_def_node(node)
      outer = @method
      @method = node.name.to_s
      super
      @method = outer
    end

    def visit_call_node(node)
      @calls[@method] << node.name.to_s if node.receiver.nil? || node.receiver.is_a?(Prism::SelfNode)
      super
    end

    def visit_constant_read_node(node)
      @constants[@method] << [@chain.dup, node.name.to_s]
    end

    def visit_constant_path_node(node)
      @constants[@method] << [@chain.dup, path(node)]
    end

    private

    def scope(node)
      @chain.unshift([@chain.first, node.constant_path.slice].compact.join("::"))
      yield
      @chain.shift
    end

    def path(node)
      case node
      when Prism::ConstantReadNode then node.name.to_s
      when Prism::ConstantPathNode
        return node.name.to_s if self_receiver?(node.parent)

        node.parent.nil? ? "::#{node.name}" : "#{path(node.parent)}::#{node.name}"
      else "?"
      end
    end

    def self_receiver?(node)
      node.is_a?(Prism::SelfNode) ||
        (node.is_a?(Prism::CallNode) && node.name == :class && node.receiver.is_a?(Prism::SelfNode))
    end
  end

  # -- P89-1c: nested helper classes never glue closures -------------------

  def test_nested_helper_classes_are_not_closure_definitions
    # The 2026-08-30 specimen: perseus.rb's comment "# Walk <workdir>/…"
    # plus seal_html_parser.rb's NESTED `class Walk` glued Perseus to the
    # seal family — and generic nested names (Walk/Extraction/Header/State)
    # had quietly collapsed the per-family closure toward the whole
    # directory, which both over-rebuilds massively and defeats the
    # --trust-derivations voucher (any fresh commit anywhere poisons every
    # source). Only TOP-LEVEL adapter classes are definitions; nested
    # helpers are internals no other family can compose.
    files = computer.parser_files(entry(adapter: "Nabu::Adapters::Perseus"))
    assert_includes files, adapter_path("perseus.rb")
    assert_includes files, adapter_path("epidoc_parser.rb")
    refute_includes files, adapter_path("seal_html_parser.rb"),
                    "a comment word must not chain Perseus to an unrelated family's nested class"
    definitions = computer.send(:definitions)
    refute definitions.key?("Walk"), "nested classes never enter the definitions map"
  end

  def test_comment_mentions_are_not_closure_references
    # The other half of the 2026-08-30 glue: conllu_parser.rb's doc header
    # names UniversalDependencies — documentation, not composition. Only
    # CODE lines mint closure edges.
    files = computer.parser_files(entry(adapter: "Nabu::Adapters::Perseus"))
    refute_includes files, adapter_path("universal_dependencies.rb"),
                    "a doc-header mention must not chain the epidoc family to the conllu family"
  end

  # -- P89-1: warm pins code identity at run start -------------------------

  def test_warm_pins_the_parser_digest_against_mid_run_file_changes
    # The lying-stamp hazard: a rebuild loads code at start but stamps hours
    # later from disk — a closure file committed mid-run would mint a stamp
    # describing code the run never executed. #warm memoizes the tokens NOW.
    perseus = entry(adapter: "Nabu::Adapters::Perseus")
    computer.warm(perseus)
    before = computer.for_source(perseus).parser_digest

    with_changed_code_file("perseus.rb") do
      assert_equal before, computer.for_source(perseus).parser_digest,
                   "a warmed computer must keep describing the code the process loaded"
      refute_equal before, computer(fresh: true).for_source(perseus).parser_digest,
                   "a fresh computer (a new run) must see the changed file"
    end
  end

  # -- helpers -------------------------------------------------------------

  private

  def config
    Nabu::Config.new(
      canonical_dir: @canonical, db_dir: File.join(@root, "db"),
      sources_path: File.join(@root, "sources.yml"), config_path: "(test)"
    )
  end

  def computer(fresh: false)
    @computer = nil if fresh
    @computer ||= Nabu::DerivationFingerprint.new(config: config)
  end

  def entry(slug: "corpus", adapter: "TestAdapter", **flags)
    Nabu::SourceRegistry::Entry.new(
      slug: slug, adapter_class_name: adapter, wired: true, sync_policy: "manual", **flags
    )
  end

  # Each of +rels+ (relative to lib/nabu/, or absolute) is in no digest:
  # neither the shared core nor any source's scoped core.
  def assert_in_no_digest(*rels)
    lib = Nabu::DerivationFingerprint::LIB_DIR
    digested = computer.shared_core_files + computer.source_core_files
    rels.each do |rel|
      path = rel.start_with?("/") ? rel : File.join(lib, rel)
      refute_includes digested, path, "#{path.delete_prefix("#{lib}/")} must be in no digest"
    end
  end

  def lib_files(dir) = Dir[File.join(Nabu::DerivationFingerprint::LIB_DIR, dir, "**", "*.rb")]

  # The shared-core files (relative to lib/nabu/) whose CODE lines match
  # +pattern+.
  def core_code_naming(pattern)
    lib = Nabu::DerivationFingerprint::LIB_DIR
    core = computer.shared_core_files
    naming = core.select { |file| File.read(file).lines.grep_v(/\A\s*#/).join.match?(pattern) }
    naming.map { |file| file.delete_prefix("#{lib}/") }
  end

  def identity(dir, materialized: [])
    Nabu::DerivationFingerprint.canonical_identity(dir, materialized: materialized)
  end

  # The module names (token prefixes) of the fold digest for +languages+.
  def fold_module_names(languages)
    Nabu::DerivationFingerprint.fold_digest(languages)
                               .split.map { |token| token.split(":", 2).first }
  end

  # Simulate a content change to ONE fold file (normalize.rb / hani.rb /
  # jpn.rb) by diverting its digest (no minitest/mock in this suite): define,
  # yield, restore.
  def with_changed_fold_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:fold_file_digest)
    singleton.define_method(:fold_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:fold_file_digest, original)
  end

  # The code-file counterpart of with_changed_fold_file (P89-1): diverts
  # the seam behind the per-instance token memo, so only UN-warmed
  # computers see the change.
  def with_changed_code_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:code_file_digest)
    singleton.define_method(:code_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:code_file_digest, original)
  end

  # The config-data counterpart of with_changed_fold_file.
  def with_changed_config_data_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:config_data_file_digest)
    singleton.define_method(:config_data_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:config_data_file_digest, original)
  end

  # The builders-digest counterpart of with_changed_fold_file (P89-1).
  def with_changed_builder_file(basename)
    singleton = Nabu::DerivationFingerprint.singleton_class
    original = Nabu::DerivationFingerprint.method(:builder_file_digest)
    singleton.define_method(:builder_file_digest) do |path|
      File.basename(path) == basename ? "changed-#{basename}" : original.call(path)
    end
    yield
  ensure
    singleton.define_method(:builder_file_digest, original)
  end

  # Identity of +dir+ as it would read without +subtree+ (computed by moving
  # it aside; restored afterwards).
  def identity_without(dir, subtree)
    aside = File.join(@root, "aside")
    FileUtils.mv(subtree, aside)
    identity(dir)
  ensure
    FileUtils.mv(aside, subtree)
  end

  def stamp_row(fingerprint)
    {
      fingerprint: fingerprint.combined,
      canonical_identity: fingerprint.canonical_identity,
      parser_digest: fingerprint.parser_digest,
      fold_digest: fingerprint.fold_digest,
      migration_level: fingerprint.migration_level,
      config_json: fingerprint.config_json
    }
  end

  def adapter_path(basename)
    File.expand_path(File.join("..", "lib", "nabu", "adapters", basename), __dir__)
  end

  def write_tree(slug, files)
    dir = File.join(@canonical, slug)
    FileUtils.mkdir_p(dir)
    files.each { |name, content| File.write(File.join(dir, name), content) }
    dir
  end

  # A git-LFS pointer file naming +payload+ (the spec's three-line form).
  def lfs_pointer(payload)
    "version https://git-lfs.github.com/spec/v1\n" \
      "oid sha256:#{Digest::SHA256.hexdigest(payload)}\n" \
      "size #{payload.bytesize}\n"
  end

  def git_tree(slug, files)
    dir = write_tree(slug, files)
    git(dir, "init", "--quiet")
    git(dir, "add", ".")
    git_commit(dir, "seed")
    dir
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *)
  end

  def git_commit(dir, message)
    git(dir, "-c", "user.email=test@nabu", "-c", "user.name=test",
        "commit", "--quiet", "-m", message)
  end
end
