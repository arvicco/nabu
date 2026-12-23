# frozen_string_literal: true

require "yaml"
require_relative "vectors_home"

module Nabu
  # Loads runtime configuration from config/nabu.yml. Every key is optional;
  # missing keys (or a missing file) fall back to project-relative defaults so
  # a fresh checkout works with no configuration at all.
  #
  #   config = Nabu::Config.load
  #   config.canonical_dir  # => "<project>/canonical"
  #   config.db_dir         # => "<project>/db"
  class Config
    # Project root: two levels up from lib/nabu/config.rb.
    PROJECT_ROOT = File.expand_path("../..", __dir__)
    DEFAULT_CONFIG_PATH = File.join(PROJECT_ROOT, "config", "nabu.yml")

    DEFAULT_CANONICAL_DIR = "canonical"
    DEFAULT_DB_DIR = "db"
    DEFAULT_LOCAL_DIR = "local"
    # The source registry is a split tree, one file per slug (P185;
    # Nabu::RegistryTree reads it — a single sources file still loads,
    # for redirected trees and fixtures).
    DEFAULT_SOURCES_PATH = File.join("config", "sources")
    DEFAULT_ALIGNMENTS_PATH = File.join("config", "alignments.yml")
    DEFAULT_DISPLAY_PATH = File.join("config", "display.yml")
    DEFAULT_PROFILE_PATH = File.join("config", "profile.yml")
    CATALOG_DB_FILENAME = "catalog.sqlite3"
    FULLTEXT_DB_FILENAME = "fulltext.sqlite3"
    VECTORS_DB_FILENAME = VectorsHome::FILENAME
    HISTORY_DB_FILENAME = "history.sqlite3"
    LINKS_DB_FILENAME = "links.sqlite3"
    MINED_LINKS_DB_FILENAME = "mined-links.sqlite3"
    LECTS_DB_FILENAME = "lects.sqlite3"
    FORM_TABLES_DB_FILENAME = "form-tables.sqlite3"

    attr_reader :canonical_dir, :db_dir, :local_dir, :sources_path, :alignments_path,
                :display_path, :config_path, :backup_target, :transfer_target, :parse_workers

    # Build a Config from a YAML file. Relative paths in the file resolve
    # against +root+; absolute paths are used verbatim.
    #
    # Fresh-machine plumbing (P7-2): the config path and root default from the
    # environment (NABU_CONFIG / NABU_ROOT) so an operator restoring onto a new
    # machine can point every `nabu` command at the restored tree without
    # editing code — `NABU_ROOT=/restored NABU_CONFIG=/restored/config/nabu.yml
    # bundle exec bin/nabu rebuild`. Explicit keyword args (the whole test
    # suite, the drill) always win over the environment.
    def self.load(path: env_config_path, root: env_root)
      data = File.exist?(path) ? (YAML.safe_load_file(path) || {}) : {}
      # P71-0: local/config/settings.yml is the INSTANCE overlay over the
      # committed nabu.yml — box-specific values (backup.target, absolute
      # path overrides) live there, never in the repo. local_dir itself
      # resolves from the BASE file only (no circularity).
      local_dir = resolve((data.fetch("paths", nil) || {})["local"], default: DEFAULT_LOCAL_DIR, root: root)
      data = overlay_settings(data, local_dir)
      paths = data.fetch("paths", nil) || {}
      backup = data.fetch("backup", nil) || {}
      rebuild = data.fetch("rebuild", nil) || {}
      new(
        canonical_dir: resolve(paths["canonical"], default: DEFAULT_CANONICAL_DIR, root: root),
        db_dir: resolve(paths["db"], default: DEFAULT_DB_DIR, root: root),
        local_dir: local_dir,
        sources_path: resolve(paths["sources"], default: DEFAULT_SOURCES_PATH, root: root),
        alignments_path: resolve(paths["alignments"], default: DEFAULT_ALIGNMENTS_PATH, root: root),
        display_path: resolve(paths["display"], default: DEFAULT_DISPLAY_PATH, root: root),
        profile_path: resolve_optional(paths["profile"], root: root),
        config_path: path,
        backup_target: resolve_optional(backup["target"], root: root),
        transfer_target: resolve_optional(backup["transfer"], root: root),
        parse_workers: parse_workers(rebuild["parse_workers"])
      )
    end

    # rebuild.parse_workers: the forked parse-worker count for parallel
    # replay — box-specific, so it belongs in the settings overlay. nil
    # (unset) lets Rebuild take ParsePool.default_workers.
    def self.parse_workers(value)
      return nil if value.nil?
      return value if value.is_a?(Integer) && value.positive?

      raise Nabu::Error, "rebuild.parse_workers must be a positive integer, got #{value.inspect}"
    end
    private_class_method :parse_workers

    # Deep-merge local/config/settings.yml over the nabu.yml data (the
    # overlay wins; hashes merge recursively, scalars replace).
    def self.overlay_settings(data, local_dir)
      deep_merge(data, local_settings(local_dir))
    end
    private_class_method :overlay_settings

    # The settings overlay's path under a local/ dir.
    def self.local_settings_path(local_dir)
      File.join(local_dir, "config", "settings.yml")
    end

    # The raw settings overlay (an empty hash when absent). Secrets read
    # from it (a mailbox token) are handed straight to their one consumer,
    # never kept on a Config instance, so no inspect/log of the config can
    # carry them.
    def self.local_settings(local_dir)
      path = local_settings_path(local_dir)
      return {} unless File.exist?(path)

      data = YAML.safe_load_file(path)
      data.is_a?(Hash) ? data : {}
    end

    def self.deep_merge(base, overlay)
      base.merge(overlay) do |_key, old, new|
        old.is_a?(Hash) && new.is_a?(Hash) ? deep_merge(old, new) : new
      end
    end
    private_class_method :deep_merge

    def self.env_config_path
      value = ENV.fetch("NABU_CONFIG", nil)
      value.to_s.strip.empty? ? DEFAULT_CONFIG_PATH : value
    end
    private_class_method :env_config_path

    def self.env_root
      value = ENV.fetch("NABU_ROOT", nil)
      value.to_s.strip.empty? ? PROJECT_ROOT : value
    end
    private_class_method :env_root

    def self.resolve(value, default:, root:)
      relative = value.to_s.strip.empty? ? default : value.to_s
      File.expand_path(relative, root)
    end
    private_class_method :resolve

    # A path that stays nil when unset (the backup target has no default — the
    # owner wires the real external-volume destination, or passes --to).
    def self.resolve_optional(value, root:)
      return nil if value.to_s.strip.empty?

      File.expand_path(value.to_s, root)
    end
    private_class_method :resolve_optional

    def initialize(canonical_dir:, db_dir:, sources_path:, config_path:,
                   local_dir: nil,
                   alignments_path: File.join(File.dirname(sources_path), "alignments.yml"),
                   display_path: File.join(File.dirname(sources_path), "display.yml"),
                   profile_path: nil,
                   backup_target: nil,
                   transfer_target: nil,
                   parse_workers: nil)
      @canonical_dir = canonical_dir
      @db_dir = db_dir
      # P71-0: local/ sits beside config/ at the tree root by default —
      # derived from the config file's own location so it follows a
      # relocated/restored tree (the config_dir pattern).
      @local_dir = local_dir || File.expand_path(File.join("..", DEFAULT_LOCAL_DIR), File.dirname(config_path))
      @sources_path = sources_path
      @alignments_path = alignments_path
      @display_path = display_path
      @profile_path = profile_path
      @config_path = config_path
      @backup_target = backup_target
      # backup.transfer: the second copy's folder on the transport drive
      # (`reconstruct backupset --whole --export`), named in the backup
      # alarm's command; nil until the operator records it.
      @transfer_target = transfer_target
      @parse_workers = parse_workers
      @fallback_warned = {}
    end

    # The research exporter's default home (P121-1): exports/ at the tree
    # root beside config/ — gitignored output, neither permanent nor
    # derived state (`nabu export --out DIR` writes anywhere else).
    def exports_dir
      File.expand_path(File.join("..", "exports"), config_dir)
    end

    # The directory holding the config files (nabu.yml + sources.yml) — the
    # `config/` section of the backup set (P7-2). Derived from the config file's
    # own location so it follows a restored/relocated tree.
    def config_dir
      File.dirname(config_path)
    end

    # The gaiji resolution maps directory (P37-3): config/gaiji/<source>.tsv,
    # the curated faithful ref→glyph maps the `reading` mode consults. Derived
    # from display.yml's own location so it follows a relocated/restored tree.
    def gaiji_dir
      File.join(File.dirname(display_path), "gaiji")
    end

    # The per-source lect resolution overrides (P57-3): config/lect_overrides.yml,
    # NABU-SPECIFIC knowledge about how one particular source uses a code
    # (universal defaults live in the nabu-lects module's own codemap.yml).
    # Derived from config_dir so it follows a relocated/restored tree (the
    # gaiji_dir pattern).
    def lect_overrides_path
      File.join(config_dir, "lect_overrides.yml")
    end

    # The artifact-script rows (P61-3, D60-b): source → code → the
    # ARTIFACT's script where it differs from the held surface, compiled
    # into document_axes by Store::ArtifactScripts.derive!.
    def artifact_scripts_path
      File.join(config_dir, "artifact_scripts.yml")
    end

    # The facet→lect assignment rules (P58-2): owner-ratified document-group
    # rules `nabu lect apply-rules` compiles into the lect journal.
    def lect_facet_rules_path
      File.join(config_dir, "lect_facet_rules.yml")
    end

    # -- P71-0: the overlay-merge pairs (owner-ruled 2026-08-11) ----------
    # Per-source curation stays PROJECT config (git-shared), and a
    # same-named file under local/config/ merges over it functionally —
    # same-key local wins, keyed lists concat with local precedence.
    # Loaders take these pairs in order (later wins); missing files skip.

    def lect_overrides_paths
      overlay_pair("lect_overrides.yml")
    end

    def lect_facet_rules_paths
      overlay_pair("lect_facet_rules.yml")
    end

    # The project half is the split tree config/postures/ (P185); the
    # instance overlay stays one file, local/config/postures.yml.
    def postures_paths
      [File.join(config_dir, "postures"), File.join(local_config_dir, "postures.yml")]
    end

    # The mirror direction (same ruling): lect rulings' HOME is the
    # instance file, and a config/ copy may exist if a per-document
    # ruling is ever publicized — both merge, the instance winning.
    def lect_rulings_paths
      home = lect_rulings_path
      public_copy = File.join(config_dir, "lect_rulings.yml")
      home == public_copy ? [home] : [public_copy, home]
    end

    # The box profile (`nabu enable` state; local/config/ since P71 — it
    # was ALWAYS instance data, gitignored even when it sat in config/).
    # An explicit profile_path (tests, paths.profile) wins verbatim.
    def profile_path
      @profile_path || instance_path("profile.yml")
    end

    # The owner shelves' parent (P71-2): local/shelves/<slug> — the five
    # local-* shelf sources elevated out of canonical/ (slug identity and
    # URNs untouched; only the parent dir moved).
    def shelves_dir
      File.join(local_dir, "shelves")
    end

    # THE workdir resolver (P71-2, the local/ elevation): a local-* shelf
    # source lives under local/shelves/, every other source under
    # canonical/. Loud legacy fallback per shelf while a pre-P71 copy
    # still sits under canonical/ (split-brain beats silent divergence —
    # `nabu migrate-local` moves it).
    def source_workdir(slug)
      return File.join(canonical_dir, slug) unless slug.to_s.start_with?("local-")

      home = File.join(shelves_dir, slug)
      legacy = File.join(canonical_dir, slug)
      return home if Dir.exist?(home) || !Dir.exist?(legacy)

      unless @fallback_warned[slug]
        @fallback_warned[slug] = true
        warn "nabu: the #{slug} shelf still lives under canonical/ (pre-P71 layout) — " \
             "run `nabu migrate-local` to move it under local/shelves/"
      end
      legacy
    end

    # The instance config directory (P71-0, the local/ elevation —
    # owner-ruled 2026-08-11): local/config/ holds everything that makes
    # THIS instance this instance — the owner's rulings, grants, creep
    # acceptances, link scopes, the settings overlay. Never in the public
    # repo; part of the backup's permanent set.
    def local_config_dir
      File.join(local_dir, "config")
    end

    # Grant acknowledgments (P70; local since P71): the SOURCE OF TRUTH
    # for the owner's recorded grant agreements (frozen terms + how) —
    # the ledger row is a historical mirror; restore needs only this file.
    def grants_path
      instance_path("grants.yml")
    end

    # Stored upstream credentials (Nabu::Credentials): the one home of a
    # gated member area's user + password/token, written only by
    # `nabu creds set` (mode 600). Home-only — never a config/ fallback:
    # a secret never had a legacy location in the tracked tree.
    def credentials_path
      File.join(local_config_dir, "credentials.yml")
    end

    # The monthly model-spend table (architecture §16 "the
    # model-output convention"): YYYY-MM → spend/cap, instance state
    # written only through Nabu::ModelBudget.
    def model_budget_path
      instance_path("model_budget.yml")
    end

    # Versioned prompt templates: config/prompts/<tool>/<version>.md
    # — project definition, one file per version, loaded by
    # Nabu::ModelOutput.prompt.
    def prompts_dir
      File.join(config_dir, "prompts")
    end

    # Quarantine-creep acceptances (P70; local since P71): the owner's
    # --accept-creep rulings; the ledger table is historical.
    def creep_acceptances_path
      instance_path("creep_acceptances.yml")
    end

    # Withdrawal-shed acceptances (P102-1): the owner's
    # --accept-shed rulings; config-file only (shed is measured live
    # from the catalog, no ledger mirror needed).
    def shed_acceptances_path
      instance_path("shed_acceptances.yml")
    end

    # Batch-mined link scopes (P70-3b; local since P71): the durable
    # record of the parameterized miners' scopes; rebuild's links stage
    # replays them.
    def link_scopes_path
      instance_path("link_scopes.yml")
    end

    # Per-document owner lect rulings (P70; local since P71): the SOURCE
    # OF TRUTH for hand rulings — `lect assign` writes here first; the
    # journal row is the derived representation; rebuild re-derives the
    # whole journal from this file + rules + infer-dates.
    def lect_rulings_path
      instance_path("lect_rulings.yml")
    end

    # The catalog SQLite file (architecture §5), derived from db_dir.
    def catalog_path
      File.join(db_dir, CATALOG_DB_FILENAME)
    end

    # The FTS5 fulltext index (architecture §2: "one SQLite file per concern").
    # Separate from the catalog on purpose — the catalog is small and precious,
    # the index is derived-of-derived and rebuilt at will.
    def fulltext_path
      File.join(db_dir, FULLTEXT_DB_FILENAME)
    end

    # The precompiled form tables behind define's Sanskrit and Latin
    # fallbacks (Query::FormTables): derived from two canonical files,
    # self-stamped, rebuilt at will.
    def form_tables_path
      File.join(db_dir, FORM_TABLES_DB_FILENAME)
    end

    # The semantic-vector store (P93-4; the cost law, architecture §1):
    # time-heavy enrichment (half a day to regenerate) written only by
    # `nabu embed`, so INSTANCE data under local/ beside the mined layers —
    # carried by the backup's local/ section and the whole-library export,
    # never touched by rebuild. Rows are keyed (model, urn, text sha), so
    # they stay valid across rebuilds by construction.
    #
    # A box still holding the old db/vectors.sqlite3 has it renamed home
    # here, on first use (Nabu::VectorsHome); while a process holds the
    # old file it keeps serving from there — said once, never re-probed in
    # this process. Both copies present raise VectorsHome::Conflict.
    def vectors_path
      return @vectors_in_use if @vectors_in_use

      path = VectorsHome.settle!(db_dir: db_dir, local_dir: local_dir)
      @vectors_in_use = path unless path == VectorsHome.home_path(local_dir)
      path
    end

    # The history ledger (architecture §5, P7-1). LOCAL-INSTANCE since
    # P71-1 (the local/ elevation): its runs/revisions/pins are the
    # instance's operational history — preserved by the backup's
    # permanent set, not blessed to die — and its move OUT of db/ makes
    # db/ 100% derived by construction. Loud legacy fallback while a
    # pre-P71 copy sits at db/history.sqlite3.
    def history_path
      home = File.join(local_dir, HISTORY_DB_FILENAME)
      legacy = File.join(db_dir, HISTORY_DB_FILENAME)
      return home if File.exist?(home) || !File.exist?(legacy)

      unless @fallback_warned[HISTORY_DB_FILENAME]
        @fallback_warned[HISTORY_DB_FILENAME] = true
        warn "nabu: the ledger still lives at db/#{HISTORY_DB_FILENAME} (pre-P71 layout) — " \
             "run `nabu migrate-local` to move it under local/"
      end
      legacy
    end

    # The links journal (architecture §15, P16-1): batch-mined cross-reference
    # edges. DERIVED since P70: `nabu rebuild`'s links stage wipes and
    # re-mines it (slug-scoped producers from the registry, the CHEAP batch
    # scopes replayed from config/link_scopes.yml — the heavy ones live in
    # #mined_links_path), so backups may skip it.
    def links_path
      File.join(db_dir, LINKS_DB_FILENAME)
    end

    # The mined-layers store (the cost law, owner ruling 2026-10-20;
    # architecture §15): the HEAVY link layers (config/mined_layers.yml)
    # — hours to regenerate, so INSTANCE data under local/, beside the
    # ledger: never dropped or re-mined by rebuild, written only through
    # Nabu::Store::MinedLinks by its mine command, carried by the
    # backup's local/ section.
    def mined_links_path
      File.join(local_dir, MINED_LINKS_DB_FILENAME)
    end

    # The lect-assignment journal (P58-1): per-document code → lect rulings,
    # the persistence for Nabu::Lects' overlay tier. DERIVED since P70:
    # `nabu rebuild`'s lect-journal stage re-derives it from
    # config/lect_rulings.yml + the compiled rules + infer-dates, so backups
    # may skip it (the two-folder contract keeps every ruling in config/).
    def lects_journal_path
      File.join(db_dir, LECTS_DB_FILENAME)
    end

    private

    def overlay_pair(name)
      [File.join(config_dir, name), File.join(local_config_dir, name)]
    end

    # The instance-file resolution (P71-0): home is local/config/<name>.
    # A pre-P71 box whose file still sits at config/<name> keeps reading
    # AND writing the legacy copy — split-brain (old rulings in config/,
    # new appends in local/) would be strictly worse than the old layout —
    # and the fallback says so out loud, once per file per process,
    # naming the migration command.
    def instance_path(name)
      home = File.join(local_config_dir, name)
      legacy = File.join(config_dir, name)
      return home if File.exist?(home) || !File.exist?(legacy)

      unless @fallback_warned[name]
        @fallback_warned[name] = true
        warn "nabu: #{name} still lives at config/ (pre-P71 layout) — run `nabu migrate-local` " \
             "to move the instance files under local/config/"
      end
      legacy
    end
  end
end
