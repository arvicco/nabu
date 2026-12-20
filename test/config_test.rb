# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

class ConfigTest < Minitest::Test
  def test_defaults_when_file_absent
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "canonical"), config.canonical_dir
      assert_equal File.join(root, "db"), config.db_dir
    end
  end

  # P40-f, INVERTED by P71-0 (the local/ elevation): the box profile is
  # INSTANCE data — its home is local/config/profile.yml (backup-covered
  # because local/ is a permanent backup section), with the loud legacy
  # fallback while a pre-P71 copy still sits under config/.
  def test_profile_path_lives_under_local_config_with_legacy_fallback
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "local", "config", "profile.yml"), config.profile_path
      assert_equal config.local_config_dir, File.dirname(config.profile_path)

      FileUtils.mkdir_p(File.join(root, "config"))
      File.write(File.join(root, "config", "profile.yml"), "enabled: []\n")
      _, err = capture_io do
        assert_equal File.join(root, "config", "profile.yml"), config.profile_path
      end
      assert_match(/migrate-local/, err)
    end
  end

  def test_profile_path_is_overridable_and_absolute_verbatim
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          profile: /srv/nabu/focus.yml
      YAML
      assert_equal "/srv/nabu/focus.yml", Nabu::Config.load(path: path, root: root).profile_path
    end
  end

  def test_relative_paths_from_file_resolve_against_root
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          canonical: corpus
          db: derived
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "corpus"), config.canonical_dir
      assert_equal File.join(root, "derived"), config.db_dir
    end
  end

  def test_absolute_paths_from_file_are_used_verbatim
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          canonical: /srv/nabu/canonical
          db: /srv/nabu/db
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal "/srv/nabu/canonical", config.canonical_dir
      assert_equal "/srv/nabu/db", config.db_dir
    end
  end

  def test_missing_key_falls_back_to_default
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          canonical: corpus
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "corpus"), config.canonical_dir
      assert_equal File.join(root, "db"), config.db_dir
    end
  end

  def test_empty_file_falls_back_to_defaults
    Dir.mktmpdir do |root|
      path = write_config(root, "")
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "canonical"), config.canonical_dir
      assert_equal File.join(root, "db"), config.db_dir
    end
  end

  def test_shipped_example_config_loads
    config = Nabu::Config.load
    assert_equal File.join(Nabu::Config::PROJECT_ROOT, "canonical"), config.canonical_dir
    assert_equal File.join(Nabu::Config::PROJECT_ROOT, "db"), config.db_dir
  end

  def test_sources_path_defaults_under_config
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "config", "sources"), config.sources_path
    end
  end

  def test_sources_path_override_resolves_against_root
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          sources: registry/corpora.yml
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "registry", "corpora.yml"), config.sources_path
    end
  end

  def test_alignments_path_defaults_under_config
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "config", "alignments.yml"), config.alignments_path
    end
  end

  def test_alignments_path_override_resolves_against_root
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          alignments: registry/hub.yml
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "registry", "hub.yml"), config.alignments_path
    end
  end

  def test_display_path_defaults_under_config
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "config", "display.yml"), config.display_path
    end
  end

  def test_display_path_override_resolves_against_root
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        paths:
          display: policies/terminal.yml
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "policies", "terminal.yml"), config.display_path
    end
  end

  def test_catalog_path_is_under_db_dir
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "db", "catalog.sqlite3"), config.catalog_path
    end
  end

  # P7-1, INVERTED by P71-1: the ledger left db/ for local/ — the
  # dedicated test below pins the new home + legacy fallback.

  # P16-1: the links journal rides in the same (config-driven) db dir.
  def test_links_path_is_under_db_dir
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "db", "links.sqlite3"), config.links_path
    end
  end

  # The cost law: the heavy mined layers are INSTANCE data — under local/,
  # outside the rebuild's drop zone, carried by the backup's local/ section.
  def test_mined_links_path_is_under_local
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "local", "mined-links.sqlite3"), config.mined_links_path
    end
  end

  # P7-2: the backup target is optional and has no default (nil until wired).
  def test_backup_target_absent_by_default
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_nil config.backup_target
    end
  end

  def test_backup_target_relative_resolves_against_root
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        backup:
          target: backups/here
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "backups", "here"), config.backup_target
    end
  end

  def test_backup_target_absolute_used_verbatim
    Dir.mktmpdir do |root|
      path = write_config(root, <<~YAML)
        backup:
          target: /Volumes/NabuBackup/nabu
      YAML
      config = Nabu::Config.load(path: path, root: root)
      assert_equal "/Volumes/NabuBackup/nabu", config.backup_target
    end
  end

  # The second copy's folder on the transport drive (backup.transfer):
  # optional, from the settings overlay; the backup alarm names it in the
  # command it prints.
  def test_transfer_target_from_the_settings_overlay
    Dir.mktmpdir do |root|
      path = write_config(root, "backup:\n  target: /Volumes/NabuBackup/nabu\n")
      assert_nil Nabu::Config.load(path: path, root: root).transfer_target
      FileUtils.mkdir_p(File.join(root, "local", "config"))
      File.write(File.join(root, "local", "config", "settings.yml"),
                 "backup:\n  transfer: /Volumes/Carry/nabu\n")
      config = Nabu::Config.load(path: path, root: root)
      assert_equal "/Volumes/Carry/nabu", config.transfer_target
      assert_equal "/Volumes/NabuBackup/nabu", config.backup_target
    end
  end

  # P7-2: config/ is the backup set's config section; config_dir follows the
  # config file's own location (so a restored/relocated tree is honest).
  def test_config_dir_is_the_config_files_directory
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "config"), config.config_dir
    end
  end

  # P121-1: `nabu export` tables land in the gitignored exports/ beside
  # config/ at the tree root — derived from config_dir, so a relocated tree
  # exports into itself.
  def test_exports_dir_sits_beside_config_at_the_tree_root
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "exports"), config.exports_dir
    end
  end

  # P57-3: the per-source lect override file lives beside sources.yml/nabu.yml
  # (Nabu-specific knowledge, distinct from the nabu-lects module's own
  # universal codemap.yml), derived from config_dir the gaiji_dir way — so it
  # follows a restored/relocated tree too.
  def test_lect_overrides_path_defaults_under_config
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "config", "lect_overrides.yml"), config.lect_overrides_path
    end
  end

  # P7-2 fresh-machine plumbing: NABU_CONFIG / NABU_ROOT drive the defaults so a
  # restored install needs no code edit. Explicit kwargs still win.
  def test_env_overrides_config_path_and_root
    Dir.mktmpdir do |root|
      path = write_config(root, "paths:\n  canonical: corpus\n")
      with_env("NABU_CONFIG" => path, "NABU_ROOT" => root) do
        config = Nabu::Config.load
        assert_equal path, config.config_path
        assert_equal File.join(root, "corpus"), config.canonical_dir
      end
    end
  end

  def test_explicit_args_win_over_env
    Dir.mktmpdir do |root|
      other = File.join(root, "elsewhere", "nabu.yml")
      with_env("NABU_CONFIG" => "/nope/nabu.yml", "NABU_ROOT" => "/nope") do
        config = Nabu::Config.load(path: other, root: root)
        assert_equal other, config.config_path
        assert_equal File.join(root, "canonical"), config.canonical_dir
      end
    end
  end

  # -- P71-0: the local/ instance folder ------------------------------------

  def test_local_dir_defaults_beside_config_and_honors_paths_local
    Dir.mktmpdir do |root|
      path = write_config(root, "")
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "local"), config.local_dir
      assert_equal File.join(root, "local", "config"), config.local_config_dir

      path = write_config(root, "paths:\n  local: instance\n")
      config = Nabu::Config.load(path: path, root: root)
      assert_equal File.join(root, "instance"), config.local_dir
    end
  end

  def test_settings_overlay_overrides_nabu_yml
    Dir.mktmpdir do |root|
      path = write_config(root, "backup:\n  target: /repo/default\n")
      FileUtils.mkdir_p(File.join(root, "local", "config"))
      File.write(File.join(root, "local", "config", "settings.yml"),
                 "backup:\n  target: /volumes/mine\n")
      config = Nabu::Config.load(path: path, root: root)
      assert_equal "/volumes/mine", config.backup_target,
                   "local/config/settings.yml is the instance overlay — it wins over nabu.yml"
    end
  end

  # The rebuild's parse-worker count: unset = nil (Rebuild takes the
  # pool default); the instance overlay is where a box sets its own.
  def test_parse_workers_absent_by_default
    Dir.mktmpdir do |root|
      assert_nil Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root).parse_workers
    end
  end

  def test_parse_workers_read_from_the_settings_overlay
    Dir.mktmpdir do |root|
      path = write_config(root, "")
      FileUtils.mkdir_p(File.join(root, "local", "config"))
      File.write(File.join(root, "local", "config", "settings.yml"), "rebuild:\n  parse_workers: 6\n")
      assert_equal 6, Nabu::Config.load(path: path, root: root).parse_workers
    end
  end

  def test_parse_workers_must_be_a_positive_integer
    Dir.mktmpdir do |root|
      path = write_config(root, "rebuild:\n  parse_workers: zero\n")
      assert_raises(Nabu::Error) { Nabu::Config.load(path: path, root: root) }
    end
  end

  def test_instance_files_live_under_local_config_with_loud_legacy_fallback
    Dir.mktmpdir do |root|
      path = write_config(root, "")
      config = Nabu::Config.load(path: path, root: root)
      # Fresh box: the local/config home, no fallback.
      assert_equal File.join(root, "local", "config", "grants.yml"), config.grants_path
      assert_equal File.join(root, "local", "config", "lect_rulings.yml"), config.lect_rulings_path
      assert_equal File.join(root, "local", "config", "creep_acceptances.yml"),
                   config.creep_acceptances_path
      assert_equal File.join(root, "local", "config", "link_scopes.yml"), config.link_scopes_path

      # Legacy-only box (pre-P71): reads/writes stay on the config/ copy —
      # split-brain is worse than the old path — and the fallback is loud.
      legacy = File.join(root, "config", "grants.yml")
      File.write(legacy, "grants: []\n")
      _, err = capture_io { assert_equal legacy, config.grants_path }
      assert_match(/migrate-local/, err, "the legacy fallback must name the migration command")

      # Migrated (both exist): local wins, silently.
      FileUtils.mkdir_p(File.join(root, "local", "config"))
      File.write(File.join(root, "local", "config", "grants.yml"), "grants: []\n")
      _, err = capture_io do
        assert_equal File.join(root, "local", "config", "grants.yml"), config.grants_path
      end
      assert_empty err
    end
  end

  # P71-1: the ledger is LOCAL-INSTANCE data (its logs/revisions/pins
  # are preserved, not blessed to die) — home local/history.sqlite3,
  # loud legacy fallback while a pre-P71 copy sits under db/.
  def test_history_path_lives_under_local_with_legacy_fallback
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "local", "history.sqlite3"), config.history_path

      FileUtils.mkdir_p(File.join(root, "db"))
      File.write(File.join(root, "db", "history.sqlite3"), "")
      _, err = capture_io do
        assert_equal File.join(root, "db", "history.sqlite3"), config.history_path
      end
      assert_match(/migrate-local/, err)

      FileUtils.mkdir_p(File.join(root, "local"))
      File.write(File.join(root, "local", "history.sqlite3"), "")
      _, err = capture_io do
        assert_equal File.join(root, "local", "history.sqlite3"), config.history_path
      end
      assert_empty err
    end
  end

  # The cost law: the semantic vectors are time-heavy INSTANCE data —
  # home local/vectors.sqlite3, beside the mined layers.
  def test_vectors_path_lives_under_local
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "local", "vectors.sqlite3"), config.vectors_path
      refute config.vectors_path.start_with?(config.db_dir)
    end
  end

  # A box with the old layout never reads "no vectors": the first use
  # renames db/vectors.sqlite3 home (one line on stderr), and while a
  # process holds it the old file keeps serving, loudly.
  def test_vectors_path_moves_an_old_layout_store_home_on_first_use
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      FileUtils.mkdir_p(File.join(root, "db"))
      File.write(File.join(root, "db", "vectors.sqlite3"), "vectors")

      Nabu::VectorsHome.holders = ->(_paths) { [] }
      _, err = capture_io { assert_equal File.join(root, "local", "vectors.sqlite3"), config.vectors_path }
      assert_match(/moved the semantic vectors store/, err)
      assert_equal "vectors", File.read(File.join(root, "local", "vectors.sqlite3"))
      refute_path_exists File.join(root, "db", "vectors.sqlite3")
    ensure
      Nabu::VectorsHome.holders = nil
    end
  end

  def test_vectors_path_keeps_a_held_old_store_in_use_and_says_so
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      FileUtils.mkdir_p(File.join(root, "db"))
      legacy = File.join(root, "db", "vectors.sqlite3")
      File.write(legacy, "vectors")

      probes = 0
      Nabu::VectorsHome.holders = lambda { |paths|
        probes += 1
        [[7, "ruby", paths.first]]
      }
      _, err = capture_io do
        assert_equal legacy, config.vectors_path
        assert_equal legacy, config.vectors_path
      end
      assert_equal 1, err.lines.size, "said once per process"
      assert_equal 1, probes, "the held verdict is not re-probed within one process"
      assert_match(/still lives at .*db.*migrate-local/, err)
    ensure
      Nabu::VectorsHome.holders = nil
    end
  end

  def test_vectors_path_refuses_both_copies
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      FileUtils.mkdir_p([File.join(root, "db"), File.join(root, "local")])
      File.write(File.join(root, "db", "vectors.sqlite3"), "old")
      File.write(File.join(root, "local", "vectors.sqlite3"), "new")
      Nabu::VectorsHome.holders = ->(_paths) { [] }
      assert_raises(Nabu::VectorsHome::Conflict) { config.vectors_path }
    ensure
      Nabu::VectorsHome.holders = nil
    end
  end

  # P71-2: the shelf sources live under local/shelves/; every other
  # source stays under canonical/; the pre-P71 legacy location is
  # honored loudly until migrate-local.
  def test_source_workdir_routes_shelves_to_local_and_sources_to_canonical
    Dir.mktmpdir do |root|
      config = Nabu::Config.load(path: File.join(root, "config", "nabu.yml"), root: root)
      assert_equal File.join(root, "canonical", "perseus"), config.source_workdir("perseus")
      assert_equal File.join(root, "local", "shelves", "local-notes"), config.source_workdir("local-notes")

      FileUtils.mkdir_p(File.join(root, "canonical", "local-notes"))
      _, err = capture_io do
        assert_equal File.join(root, "canonical", "local-notes"), config.source_workdir("local-notes")
      end
      assert_match(/migrate-local/, err)

      FileUtils.mkdir_p(File.join(root, "local", "shelves", "local-notes"))
      assert_equal File.join(root, "local", "shelves", "local-notes"), config.source_workdir("local-notes")
    end
  end

  private

  def with_env(vars)
    saved = vars.transform_values { |_| :__unset__ }
    vars.each_key { |key| saved[key] = ENV.key?(key) ? ENV[key] : :__unset__ }
    vars.each { |key, value| ENV[key] = value }
    yield
  ensure
    saved.each { |key, value| value == :__unset__ ? ENV.delete(key) : ENV[key] = value }
  end

  def write_config(root, contents)
    dir = File.join(root, "config")
    FileUtils.mkdir_p(dir)
    path = File.join(dir, "nabu.yml")
    File.write(path, contents)
    path
  end
end
