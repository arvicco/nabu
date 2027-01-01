# frozen_string_literal: true

module Nabu
  module Ops
    # `rake stamps:digest_files` and `rake "stamps:touched[BASE]"` — the
    # fast answer to "does this change dirty the library's stamps?", given
    # in seconds from git and the derivation fingerprint's own lists. It
    # reads no canonical tree and no database: it says WHICH component a
    # changed file belongs to, not which stamp moved (that is the dry run's
    # job, `nabu rebuild --incremental --dry-run`, minutes long).
    #
    # The components, each read from DerivationFingerprint (never a copy
    # of its lists):
    #
    #   shared_core          every lib/nabu file the formula does not exclude
    #                        — moves every source's parser digest
    #   migration            db/migrate/ — the schema level of every stamp
    #   fold_rules           normalize.rb — every source's fold digest
    #   alignments           the alignment table — inside the shared core
    #   index                the fulltext-index core — re-derives the index
    #                        whole
    #   fingerprint_formula  derivation_fingerprint.rb — excluded from its own
    #                        digest, but a list or formula edit can move every
    #                        stamp; read as whole-library, conservatively
    #   builders             the corpus builders and their config tables —
    #                        re-runs the builder pass, dirties no source stamp
    #   fold_module          hani/jpn/xct — the sources of the languages named
    #   adapter              lib/nabu/adapters — the sources whose closure
    #                        reads it
    #   config_data          config files a parser reads — those sources
    #   registry_entry       config/sources/<slug>.yml — that source's flags
    #
    # The first six are WHOLE-LIBRARY: `stamps:touched` exits non-zero when
    # any of them changed since BASE. Lives in ops/ (outside the digest).
    class StampTouch
      Touch = Data.define(:path, :component, :whole_library, :detail)

      # +touches+: the changed paths inside the digest (one per component a
      # path belongs to); +outside+: the changed paths outside it.
      Report = Data.define(:base, :touches, :outside) do
        def whole_library? = touches.any?(&:whole_library)
      end

      WHOLE = %i[shared_core migration fold_rules alignments index fingerprint_formula].freeze
      ORDER = (WHOLE + %i[builders fold_module adapter config_data registry_entry]).freeze
      LABELS = {
        shared_core: "shared core — every source's stamp", migration: "migration — every source's stamp",
        fold_rules: "fold rules — every source's stamp", alignments: "alignment table — every source's stamp",
        index: "index core — the fulltext index re-derived whole",
        fingerprint_formula: "the fingerprint's own formula — may move every stamp",
        builders: "builders — the builder pass re-runs; no source stamp",
        fold_module: "fold module — the sources of its languages", adapter: "adapter — the sources reading it",
        config_data: "parser config data — the sources reading it",
        registry_entry: "registry entry — that source's flags"
      }.freeze

      F = DerivationFingerprint
      LIB = "lib/nabu/"
      SOURCES_DIR = "config/sources/"

      # +repo_dir+: the checkout git reads. +alignments+: the alignment
      # table's repo-relative path. +sources_for+: a callable answering the
      # registry slugs whose parser closure contains an adapter path (nil:
      # read from the registry when first needed).
      def initialize(repo_dir:, alignments: Config::DEFAULT_ALIGNMENTS_PATH, sources_for: nil)
        @repo = repo_dir
        @alignments = alignments
        @sources_for = sources_for
      end

      # { component => [repo-relative paths] } — every file the running
      # formula digests, as on disk now.
      def digest_files
        lib = ->(abs) { "#{LIB}#{abs.delete_prefix("#{F::LIB_DIR}/")}" }
        {
          shared_core: Dir[File.join(F::LIB_DIR, "**", "*.rb")].reject { |abs| excluded?(abs) }.map(&lib),
          migration: Dir[File.join(Store::MIGRATIONS_DIR, "*.rb")].map { |abs| relative(abs) },
          fold_rules: [lib.call(F::FOLD_RULES_PATH)],
          alignments: [@alignments],
          index: F.index_files.map(&lib),
          fingerprint_formula: [fingerprint_rel],
          builders: F.builder_files.map(&lib) + F.builder_config_files,
          fold_module: F::FOLD_MODULE_PATHS.values.map(&lib),
          adapter: Dir[File.join(F::ADAPTERS_DIR, "*.rb")].map(&lib),
          config_data: F::CONFIG_DATA_READERS.values.flatten,
          registry_entry: Dir[File.join(F::PROJECT_DIR, SOURCES_DIR, "*.yml")].map { |abs| relative(abs) }
        }.transform_values { |paths| paths.uniq.sort }
      end

      # The Touches of one repo-relative path ([] when outside the digest).
      def classify(rel)
        touches = []
        add = ->(component, detail = nil) { touches << touch(rel, component, detail) }
        lib_rel = rel.start_with?(LIB) ? rel.delete_prefix(LIB) : nil
        abs = lib_rel && File.join(F::LIB_DIR, lib_rel)
        if rel == fingerprint_rel then add.call(:fingerprint_formula)
        elsif abs == F::FOLD_RULES_PATH then add.call(:fold_rules)
        elsif (name = F::FOLD_MODULE_PATHS.key(abs)) then add.call(:fold_module, fold_languages(name))
        elsif abs&.end_with?(".rb") && !excluded?(abs) then add.call(:shared_core)
        end
        add.call(:index) if abs && index_paths.include?(abs)
        add.call(:builders) if builder_path?(abs, rel)
        add.call(:adapter, adapter_detail(rel)) if abs && File.dirname(abs) == F::ADAPTERS_DIR && rel.end_with?(".rb")
        add.call(:migration) if File.dirname(rel) == "db/migrate" && rel.end_with?(".rb")
        add.call(:alignments) if rel == @alignments
        readers = F::CONFIG_DATA_READERS.select { |_, files| files.include?(rel) }.keys
        add.call(:config_data, "read by #{readers.join(', ')}") unless readers.empty?
        add.call(:registry_entry, File.basename(rel, ".yml")) if rel.start_with?(SOURCES_DIR) && rel.end_with?(".yml")
        touches
      end

      # The Report of every path changed since +base+: committed on the
      # branch, staged, unstaged, deleted and untracked.
      def touched(base)
        sha = git("rev-parse", "--verify", "--quiet", "#{base}^{commit}").strip
        changed = (git("diff", "--name-only", "--no-renames", sha).split("\n") +
                   git("ls-files", "--others", "--exclude-standard").split("\n")).uniq.sort
        touches = changed.flat_map { |rel| classify(rel) }
        inside = touches.map(&:path).uniq
        Report.new(base: sha, touches: touches.sort_by { |t| [ORDER.index(t.component), t.path] },
                   outside: changed - inside)
      rescue Shell::Error => e
        raise Nabu::Error, "stamps:touched: #{base} is not a commit in #{@repo} (#{e.message.lines.first&.strip})"
      end

      # The report as printed lines.
      def self.render(report)
        lines = ["stamps:touched — since #{report.base[0, 12]}"]
        if report.touches.empty?
          lines << "  nothing the derivation fingerprint digests changed (#{report.outside.size} other file(s))"
          return lines
        end
        report.touches.group_by(&:component).each do |component, touches|
          lines << "  #{report_mark(component)} #{LABELS.fetch(component)}"
          touches.each { |t| lines << "      #{t.path}#{" (#{t.detail})" if t.detail}" }
        end
        lines << "  #{report.outside.size} changed file(s) outside the digest"
        lines << if report.whole_library?
                   "  WHOLE-LIBRARY: these changes move every stamp or the whole index — the next " \
                     "incremental replays the library; size it with `nabu rebuild --incremental --dry-run`"
                 else
                   "  no whole-library component touched"
                 end
        lines
      end

      def self.report_mark(component) = WHOLE.include?(component) ? "!!" : "--"

      private

      def touch(rel, component, detail)
        Touch.new(path: rel, component: component, whole_library: WHOLE.include?(component), detail: detail)
      end

      # The formula's own predicate (an instance method reading only its
      # constants), so the shared core is exactly what the formula digests.
      def excluded?(abs) = F.allocate.send(:excluded?, abs)

      def fingerprint_rel = "#{LIB}derivation_fingerprint.rb"

      def index_paths
        @index_paths ||= F.index_files
      end

      def builder_path?(abs, rel)
        return true if F.builder_config_files.include?(rel)
        return false unless abs

        F.builder_files.include?(abs) ||
          F::BUILDER_DIRS.any? { |dir| abs.start_with?(File.join(F::LIB_DIR, dir) + File::SEPARATOR) }
      end

      def fold_languages(name)
        "languages #{F::FOLD_LANGUAGES.select { |_, files| files.include?(name) }.keys.sort.join(', ')}"
      end

      def adapter_detail(rel)
        slugs = sources_for.call(rel)
        return "no registered source reads it" if slugs.empty?

        shown = slugs.first(12).join(", ")
        "#{slugs.size} source(s): #{shown}#{", +#{slugs.size - 12} more" if slugs.size > 12}"
      end

      def sources_for
        @sources_for ||= begin
          config = Config.load
          registry = SourceRegistry.load(config.sources_path)
          fingerprint = F.new(config: config)
          closures = registry.each_source.to_h { |entry| [entry.slug, fingerprint.parser_files(entry)] }
          lambda do |rel|
            abs = File.join(F::PROJECT_DIR, rel)
            closures.select { |_, files| files.include?(abs) }.keys.sort
          end
        end
      end

      def relative(abs) = abs.delete_prefix("#{F::PROJECT_DIR}/")

      def git(*) = Shell.run("git", "-C", @repo, *)
    end
  end
end
