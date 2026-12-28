# frozen_string_literal: true

require "date"
require "yaml"
require_relative "../../errors"
require_relative "../site_data"
require_relative "../../eta"
require_relative "../../store/source_stats"
require_relative "pins"
require_relative "scope"

module Nabu
  module Ops
    module Reconstruction
      # `nabu reconstruct verify`: the probe battery a reconstructed (or
      # simply living) box answers against the published census. Read-only;
      # seconds-class. Four probes:
      #
      #   1. census diff — live documents / passages / language codes / live
      #      sources vs site/_data/census.yml's committed figures. The live
      #      side reads the precompiled per-source census (source_stats: the
      #      SUM over its rows IS the global census, and its language rows
      #      are documents.language-grained — the very definitions
      #      SiteData#census counts by scanning) plus SiteData's own
      #      live-public-slugs rule. Drift is EXPECTED when the library moved
      #      since the stamp: reported, failing only under --strict.
      #   2. presence — every live public source holds >0 live documents, or
      #      (a dictionary shelf) a dictionaries row.
      #   3. FTS canaries — one deterministic sample passage per live source
      #      (the first live passage with > MIN_SAMPLE characters of its
      #      indexed search text, among the source's first SAMPLE_DOCUMENTS
      #      live documents by id) probed in passages_fts as a phrase of its
      #      first tokens, pinned to its own rowid. Loaded-but-unsearchable
      #      is the failure this catches.
      #   4. capability homes — each MCP tool's data layers (config/
      #      capabilities.yml) have their homes on disk: file or directory
      #      present, and every named table present in a .sqlite3 home.
      #
      # `against:` (a reference box's parsed manifest, schema 1) turns the
      # battery into a box-to-box check: the census diffs the manifest's
      # census; every manifest source's live counts are compared with the
      # reference's (a CARRIED tree plus the deterministic rebuild must
      # match exactly — any delta is failure-class; a RESYNCED tree drifts
      # honestly when upstream moved since the stamp; a crawl source is
      # judged on its HELD count instead of its loaded one, and a module on
      # its canonical tree being here); the manifest's rows cover every
      # wired source whatever its availability plus every wired module
      # (Verify.reference_slugs); and the canaries
      # come from the manifest — each urn resolved to THIS box's own
      # passage id (rowids differ across boxes) and probed as above. Under
      # --strict only failure-class findings fail: a count mismatch on a
      # carried source, a missing source, a carried canary miss (or an
      # index that is absent / errors on any source), a capability gap —
      # never resynced drift, or a strict run could not go green once
      # upstream moves.
      #
      # A RESYNCED source is held to three lines no upstream move excuses,
      # each stated in plain words with the source and its numbers:
      #   * loaded but not searchable — a canary that misses is re-probed
      #     with the passage's OWN text here (or, when its urn is gone, with
      #     this box's own deterministic sample): found, the text moved
      #     upstream (drift); not found, the source is unsearchable (failure);
      #   * a PINNED download (Reconstruction::Pins) that differs at all — a
      #     recorded sha256 changed or missing — and, since the same pinned
      #     bytes parse to the same library, any count delta on it;
      #   * a shortfall past SHORT_LINE of the reference's documents or
      #     passages (held, for a crawl source): 2.1% short fails, 1.9% short
      #     passes with a note saying so. Growth is never a shortfall.
      #
      # scope: (a Reconstruction::Scope) narrows an against-run to the
      # part of the reference that scope names — a partial receiver is
      # judged on what it took, never failed for what it did not; the
      # library-wide census, the capability homes and the new-source list
      # are then not compared (said so on the card).
      class Verify
        class ManifestError < Nabu::Error; end

        MANIFEST_SCHEMA = 1
        # The largest shortfall (a fraction of the reference's count) a
        # resynced source may come back with: past it the check fails.
        SHORT_LINE = 0.02
        LIVE_COUNTS = %i[live_documents live_passages].freeze
        CENSUS_FIELDS = %w[documents passages language_codes live_sources].freeze
        MIN_SAMPLE = 40
        SAMPLE_DOCUMENTS = 25
        PHRASE_TOKENS = 4
        # A token longer than this is a spaceless run (Han, kana, scriptio
        # continua): unicode61 keeps the whole run as ONE token, so the
        # probe takes its first PREFIX_CHARS characters as a prefix term.
        LONG_TOKEN = 24
        PREFIX_CHARS = 8
        # unicode61's token characters (letters, numbers, private use) plus
        # marks: a mark the tokenizer treats as a separator only splits a
        # token inside the quoted phrase, never reorders it.
        TOKEN = /[\p{L}\p{N}\p{M}\p{Co}]+/

        CensusRow = Data.define(:name, :committed, :live) do
          def drift? = !committed.nil? && !live.nil? && committed != live
          def delta = live.to_i - committed.to_i
        end

        # transport: the manifest source's ("carried" / "resynced"), nil for
        # a live-sampled canary. Anything but "resynced" is held to carried's
        # exactness — the strict reading of an unknown transport.
        # :moved — a resynced canary whose reference phrase missed but whose
        # own text here is found (the passage changed upstream; searchable).
        Canary = Data.define(:slug, :status, :urn, :phrase, :deferred, :transport) do
          def initialize(slug:, status:, urn: nil, phrase: nil, deferred: false, transport: nil)
            super
          end

          def failed? = %i[miss absent no_index error].include?(status)

          # A failed manifest canary that no upstream move explains: on a
          # carried source, a box-side index fault on any source, or a miss
          # on any source (a resynced miss is already re-probed with this
          # box's own text — still missing, it is unsearchable).
          def failure_class? = failed? && (transport != "resynced" || %i[miss no_index error].include?(status))

          # Expected upstream movement: the text or the urn moved, the
          # source still answers its own probe.
          def drift? = status == :moved || (failed? && !failure_class?)

          # The plain-words line of a failure-class canary.
          def finding
            case status
            when :miss
              "#{slug}: loaded but not searchable — the catalog holds its passages (canary #{urn}), but " \
              "the full-text index does not find them by their own text"
            when :absent then "#{slug}: the reference's canary passage #{urn} is not in this catalog"
            when :no_index then "#{slug}: no full-text index on this box"
            else "#{slug}: the full-text probe errored on #{urn}"
            end
          end
        end

        # One manifest source against this box. present: the slug has a
        # sources row here (and, for a module, its canonical tree);
        # documents/passages nil when source_stats is absent (the derived
        # census a rebuild always produces). expected_held: the reference's
        # held count for a crawl source (nil otherwise) — such a row is
        # judged on held, this box's own count after its rebuild, because
        # a crawl loads only after it ends: the reference's loaded figure
        # is not what its tree holds, and the loaded counts render as
        # information only.
        # expected_pins / pins: a pinned source's recorded fetch-state
        # digests on the reference and here (Reconstruction::Pins); nil on
        # the reference = not a pinned source.
        # held_nothing: the reference recorded the source holding nothing
        # at all (no documents, no passages, no crawl payloads, no pinned
        # download; for a module, no tree) — absent here, it is :empty, a
        # faithful copy of an empty row, never a miss.
        # unrecorded: a module row of a record older than the tree mark
        # (TREE_MARK_SINCE) — whether the reference held its tree is not
        # recorded, so its absence here is :unrecorded, stated, never a miss.
        SourceRow = Data.define(:slug, :transport, :expected_documents, :expected_passages, :documents,
                                :passages, :present, :expected_held, :held, :expected_pins, :pins,
                                :held_nothing, :unrecorded, :as_of) do
          def initialize(slug:, transport:, expected_documents:, expected_passages:, documents:, passages:,
                         present:, expected_held: nil, held: nil, expected_pins: nil, pins: nil,
                         held_nothing: false, unrecorded: false, as_of: nil)
            super
          end

          def resynced? = transport == "resynced"

          def crawl? = !expected_held.nil?

          def pinned? = !expected_pins.nil?

          # Carried bytes and pinned downloads parse to the same library:
          # any delta is a fault. Only a resynced, unpinned source drifts.
          def exact_required? = !resynced? || pinned?

          def status
            return absent_status unless present
            return :pin_mismatch if pinned? && pins.to_h != expected_pins
            return :unknown if pairs.nil?
            return :exact if pairs.all? { |_, expected, live| expected.to_i == live.to_i }
            return :mismatch if exact_required?

            shortfall > SHORT_LINE ? :short : :drift
          end

          # [[name, expected, live], ...] — what the row is judged on (held
          # for a crawl source), nil when this box cannot count it.
          def pairs
            if crawl?
              held.nil? ? nil : [["held", expected_held, held]]
            elsif !documents.nil?
              [["documents", expected_documents, documents], ["passages", expected_passages, passages]]
            end
          end

          # The pairs that came back short: [[name, expected, live, ratio]].
          def short_pairs
            Array(pairs).filter_map do |name, expected, live|
              next unless expected.to_i.positive? && live.to_i < expected.to_i

              [name, expected.to_i, live.to_i, (expected.to_i - live.to_i).fdiv(expected.to_i)]
            end
          end

          # The largest shortfall over the judged counts, as a fraction.
          def shortfall = short_pairs.map(&:last).max || 0.0

          def failure? = %i[missing unknown mismatch short pin_mismatch].include?(status)

          def absent_status
            return :empty if held_nothing

            unrecorded ? :unrecorded : :missing
          end

          # A resynced shortfall inside the line, or a module tree the
          # record does not mark: passes, said so.
          def note? = (status == :drift && shortfall.positive?) || status == :unrecorded
        end

        # const: the day the export began to mark a module row whose tree
        # the reference lacked (`tree: false`); an older record's unmarked
        # module row says nothing either way.
        TREE_MARK_SINCE = "2026-12-11"

        Result = Data.define(:census_path, :as_of, :census, :live_sources, :missing_sources, :canaries,
                             :capability_gaps, :tools_checked, :reference, :source_rows, :new_sources,
                             :shared_gaps, :scope, :reference_sources) do
          # scope: the Scope an against-run was narrowed to (nil = the whole
          # reference); reference_sources: how many sources the reference
          # records in all.
          def initialize(census_path:, as_of:, census:, live_sources:, missing_sources:, canaries:,
                         capability_gaps:, tools_checked:, reference: nil, source_rows: [], new_sources: [],
                         shared_gaps: {}, scope: nil, reference_sources: nil)
            super
          end

          def misses = canaries.select(&:failed?)

          # Against a manifest (reference is its Hash): failure-class only.
          def against? = !reference.nil?

          def failure_canaries = misses.select(&:failure_class?)

          def drift_canaries = canaries.select(&:drift?)

          # Every failure-class finding against the reference, one plain
          # line each (source, what failed, the numbers).
          def failures
            source_rows.select(&:failure?).map { |row| Verify.finding(row) } +
              failure_canaries.map(&:finding)
          end

          # Shortfalls inside the line: passing, stated.
          def notes = source_rows.select(&:note?).map { |row| Verify.finding(row) }

          def failed?(strict:)
            if against?
              return strict && (source_rows.any?(&:failure?) || !failure_canaries.empty? ||
                                !capability_gaps.empty?)
            end

            strict && (census.any?(&:drift?) || !missing_sources.empty? || !misses.empty? ||
                       !capability_gaps.empty?)
          end
        end

        # The roots a capabilities.yml home resolves against (db/, local/,
        # canonical/ from the config; everything else the project root).
        Homes = Data.define(:project_root, :db_dir, :local_dir, :canonical_dir) do
          def self.from_config(config)
            new(project_root: Config::PROJECT_ROOT, db_dir: config.db_dir, local_dir: config.local_dir,
                canonical_dir: config.canonical_dir)
          end

          # "db/catalog.sqlite3 (a, b)" → ["db/catalog.sqlite3", ["a", "b"]];
          # a "<slug>/" placeholder segment collapses to its parent, and the
          # registry's slash shorthand expands on the first name's stem
          # ("dictionary_entries/citations" → dictionary_entries,
          # dictionary_citations).
          def self.parse(home)
            path, tables = home.to_s.strip.match(/\A(\S+)(?:\s+\((.*)\))?\z/)&.captures
            names = tables.to_s.split(",").map(&:strip).reject(&:empty?).flat_map do |name|
              first, *rest = name.split("/")
              stem = first[/\A.*_/].to_s
              [first, *rest.map { |tail| "#{stem}#{tail}" }]
            end
            [path.to_s.gsub(%r{<[^>]+>/?}, ""), names]
          end

          def resolve(path)
            head, rest = path.split("/", 2)
            root = { "db" => db_dir, "local" => local_dir, "canonical" => canonical_dir }[head]
            root ? File.join(root, rest.to_s) : File.join(project_root, path)
          end
        end

        # held_count: slug → this box's held count for a crawl source (nil
        # when it has no crawl lanes here); defaults to Verify.held_count
        # over the homes' canonical dir.
        # pins: slug → this box's recorded fetch-state digests for a pinned
        # source (default Pins.read over the homes' canonical dir).
        def initialize(registry:, catalog:, fulltext:, census_path:, capabilities:, homes:,
                       tools: MCP::Tools::TOOLS, against: nil, held_count: nil, pins: nil, scope: nil)
          @registry = registry
          @catalog = catalog
          @fulltext = fulltext
          @census_path = census_path
          @capabilities = capabilities
          @homes = homes
          @tools = tools
          @against = against
          @scope = scope
          @held_count = held_count || lambda do |slug|
            self.class.held_count(@registry[slug], canonical_dir: @homes&.canonical_dir)
          end
          @pins = pins || ->(slug) { @homes ? Pins.read(File.join(@homes.canonical_dir, slug)) : {} }
        end

        # The plain-words line of a failing (or noted) source row.
        def self.finding(row)
          slug = row.slug
          case row.status
          when :missing then "#{slug}: missing — the reference held it; this box holds no such source"
          when :unrecorded
            "#{slug}: a module the reference's record (as of #{row.as_of}) does not mark as held or not — " \
            "absent here, not judged; the record predates the mark, so sync it here: bin/nabu sync #{slug}"
          when :unknown then "#{slug}: its counts cannot be read here (no source_stats) — never a pass"
          when :pin_mismatch then "#{slug}: pinned download differs — #{pin_differences(row).join('; ')}"
          when :mismatch
            what = row.pinned? ? "a pinned download" : "carried"
            "#{slug}: #{what} — counts must match the reference exactly: #{count_words(row)}"
          else
            short = row.short_pairs.map do |name, expected, live, _|
              "#{name} #{Eta.commas(live)} of #{Eta.commas(expected)} (#{Eta.commas(expected - live)} fewer)"
            end
            line = percent(SHORT_LINE)
            tail = row.status == :short ? "the line is #{line}" : "within the #{line} line"
            "#{slug}: #{percent(row.shortfall)} short of the reference — #{short.join(', ')}; #{tail}"
          end
        end

        def self.percent(ratio) = format("%<p>.1f%%", p: ratio * 100).sub(".0%", "%")

        def self.count_words(row)
          row.pairs.map { |name, expected, live| "#{name} #{Eta.commas(expected)} → #{Eta.commas(live)}" }.join(", ")
        end

        def self.pin_differences(row)
          actual = row.pins.to_h
          (row.expected_pins.keys | actual.keys).sort.filter_map do |file|
            expected = row.expected_pins[file]
            here = actual[file]
            next if expected == here

            "#{file} sha256 #{expected ? expected[0, 12] : 'absent'} on the reference, " \
              "#{here ? here[0, 12] : 'absent'} here"
          end
        end
        private_class_method :count_words

        # The slugs a reference manifest records and a receiving verify
        # checks: every wired source WHATEVER its availability (the manifest
        # is private, so non-public holdings belong in it) plus every wired
        # module. The published census keeps its own public-only rule.
        def self.reference_slugs(registry)
          wired = registry.each_source.select { |entry| entry.wired && (entry.source? || entry.feature_module?) }
          wired.map(&:slug).sort
        end

        # The held count of a crawl source's canonical tree — the sum of its
        # paced-crawl lanes' on-disk held ids (PacedCrawl::Engine#diagnose:
        # set arithmetic only, no request) — or nil when the source declares
        # no lanes or has no tree here.
        def self.held_count(entry, canonical_dir:)
          return nil if entry.nil? || canonical_dir.nil?
          return nil unless entry.adapter_class.method_defined?(:paced_crawls)

          dir = File.join(canonical_dir, entry.slug)
          return nil unless Dir.exist?(dir)

          engines = entry.build_adapter.paced_crawls(dir)
          engines.empty? ? nil : engines.values.sum { |engine| engine.diagnose.held_count }
        rescue Nabu::Error
          nil
        end

        def run
          return run_against if @against

          committed = File.exist?(@census_path.to_s) ? (YAML.safe_load_file(@census_path) || {}) : {}
          Result.new(census_path: @census_path, as_of: committed["as_of"], census: census(committed),
                     live_sources: live_slugs.size, missing_sources: missing_sources, canaries: canaries,
                     capability_gaps: capability_gaps, tools_checked: @homes ? @tools.size : 0)
        end

        def self.render(result)
          Render.new(result).to_s
        end

        # The parsed manifest at path, or a ManifestError naming why not
        # (absent, unparseable, a schema this verifier does not read).
        def self.load_manifest(path)
          raise ManifestError, "no manifest at #{path}" unless File.file?(path.to_s)

          manifest = YAML.safe_load_file(path, permitted_classes: [Date])
          schema = manifest.is_a?(Hash) ? manifest["schema"] : nil
          unless schema == MANIFEST_SCHEMA
            raise ManifestError, "#{path}: manifest schema #{schema.inspect} — reconstruct verify expects " \
                                 "schema #{MANIFEST_SCHEMA}"
          end

          manifest
        rescue Psych::Exception => e
          raise ManifestError, "#{path}: unreadable manifest (#{e.message})"
        end

        # Every capability layer whose home is missing (or lacks a table)
        # on this box — the reference records these in its manifest so the
        # receiving verify can tell parity from a fresh gap.
        def self.absent_layers(capabilities:, homes:)
          dbs = {}
          capabilities.fetch("layers", {}).keys.select { |layer| layer_gap(capabilities, homes, layer, dbs) }
        ensure
          dbs.each_value { |db| db&.disconnect }
        end

        # "layer: why" for a layer whose home is absent or incomplete; nil
        # when the home stands. dbs caches readonly connections per path.
        def self.layer_gap(capabilities, homes, layer, dbs)
          home = capabilities.dig("layers", layer, "home")
          return "#{layer}: undeclared layer" if home.nil?

          path, tables = Homes.parse(home)
          absolute = homes.resolve(path)
          unless File.exist?(absolute)
            note = capabilities.dig("layers", layer, "producer") == "enrichment" ? " (enrichment never run here)" : ""
            return "#{layer}: #{path} absent#{note}"
          end
          # Only a database FILE has tables: a directory home's parentheses
          # are a description, never opened as SQLite.
          return nil if tables.empty? || File.directory?(absolute)

          db = dbs[absolute] ||= Store.connect(absolute, readonly: true)
          absent = tables.reject { |table| db.table_exists?(table.to_sym) }
          absent.empty? ? nil : "#{layer}: #{path} lacks table#{'s' if absent.size > 1} #{absent.join(', ')}"
        end

        # The probe phrase for a passage's indexed search text, as an FTS5
        # column-filtered phrase query; nil when the text carries no token.
        def self.phrase(text)
          parts = []
          prefix = false
          text.to_s.scan(TOKEN).first(PHRASE_TOKENS).each do |token|
            if token.length > LONG_TOKEN
              parts << token[0, PREFIX_CHARS]
              prefix = true
              break
            end
            parts << token
          end
          return nil if parts.empty?

          %("#{parts.join(' ')}"#{' *' if prefix})
        end

        # The deterministic canary sample for a source (probe 3's rule): the
        # first live passage with > MIN_SAMPLE characters of search text
        # among its first SAMPLE_DOCUMENTS live documents by id, else the
        # first live passage; nil when there is none. A row carrying :id,
        # :urn and :text_search. Shared with the reference manifest.
        def self.sample_passage(catalog, source_id)
          documents = catalog[:documents].where(source_id: source_id, withdrawn: false)
                                         .order(:id).limit(SAMPLE_DOCUMENTS).select_map(:id)
          return nil if documents.empty?

          live = catalog[:passages].where(document_id: documents, withdrawn: false)
                                   .order(:document_id, :sequence).select(:id, :urn, :text_search)
          live.where { length(text_search) > MIN_SAMPLE }.first || live.first
        end

        private

        def live_slugs = @live_slugs ||= SiteData.live_public_slugs(@registry)

        def source_ids = @source_ids ||= @catalog[:sources].select_hash(:slug, :id)

        def stats? = Store::SourceStats.available?(@catalog)

        def census(committed)
          rollup = stats? ? Store::SourceStats.rollup(@catalog) : nil
          live = {
            "documents" => rollup&.fetch(:live_documents),
            "passages" => rollup&.fetch(:live_passages),
            "language_codes" => stats? ? Store::SourceStats.language_codes(@catalog) : nil,
            "live_sources" => live_slugs.size
          }
          CENSUS_FIELDS.map { |name| CensusRow.new(name: name, committed: committed[name], live: live[name]) }
        end

        def missing_sources
          documents = stats? ? @catalog[Store::SourceStats::TABLE].select_hash(:source_id, :live_documents) : {}
          shelves = @catalog[:dictionaries].distinct.select_map(:source_id)
          live_slugs.reject do |slug|
            id = source_ids[slug]
            id && (documents[id].to_i.positive? || shelves.include?(id))
          end
        end

        def canaries
          index = @fulltext&.table_exists?(Store::Indexer::TABLE)
          contentless = index && Store::Indexer.fts_contentless?(@fulltext)
          live_slugs.map do |slug|
            deferred = @registry[slug]&.index_deferred? || false
            sample = source_ids[slug] && sample_passage(source_ids[slug])
            next Canary.new(slug: slug, status: unsampled(source_ids[slug]), deferred: deferred) if sample.nil?

            phrase = self.class.phrase(sample[:text_search])
            status = if phrase.nil? then :no_phrase
                     elsif !index then :no_index
                     else probe(sample[:id], phrase, contentless)
                     end
            Canary.new(slug: slug, status: status, urn: sample[:urn], phrase: phrase, deferred: deferred)
          end
        end

        # Why a source yields no sample: no live documents at all (a
        # dictionary shelf, or an empty source) or documents carrying no
        # passages (metadata-only records) — nothing the index could hold.
        def unsampled(source_id)
          return :no_documents if source_id.nil?

          @catalog[:documents].where(source_id: source_id, withdrawn: false).empty? ? :no_documents : :no_passages
        end

        def sample_passage(source_id) = self.class.sample_passage(@catalog, source_id)

        def run_against
          all = @against["sources"] || {}
          return run_scoped(all) if @scope

          fresh, shared = partition_gaps(capability_gaps)
          Result.new(census_path: nil, as_of: @against.dig("reference", "as_of")&.to_s,
                     census: census(@against["census"] || {}), live_sources: live_slugs.size,
                     missing_sources: missing_sources, canaries: manifest_canaries(all),
                     capability_gaps: fresh, tools_checked: @homes ? @tools.size : 0,
                     reference: @against["reference"] || {}, source_rows: source_rows(all),
                     new_sources: self.class.reference_slugs(@registry) - all.keys, shared_gaps: shared,
                     reference_sources: all.size)
        end

        # The reference narrowed to the scope's sources (by slug, desk, or
        # the path class of their carried trees): the library-wide census,
        # the capability homes and the new-source list belong to the whole
        # holding and are not compared; presence reads — and counts — the
        # scope's sources.
        def run_scoped(all)
          kinds = Scope.source_kinds(@against)
          sources = all.select { |slug, _| @scope.source?(slug, kinds[slug]) }
          Result.new(census_path: nil, as_of: @against.dig("reference", "as_of")&.to_s,
                     census: [], live_sources: (live_slugs & sources.keys).size,
                     missing_sources: missing_sources & sources.keys, canaries: manifest_canaries(sources),
                     capability_gaps: {}, tools_checked: 0, reference: @against["reference"] || {},
                     source_rows: source_rows(sources), new_sources: [], scope: @scope,
                     reference_sources: all.size)
        end

        # A gap on a layer the reference records as absent on ITSELF is
        # parity, not failure: both boxes lack it, which is exactly what a
        # faithful reconstruction reproduces. Only gaps the reference did
        # not share stay failure-class.
        def partition_gaps(gaps)
          absent = Array(@against.dig("capability_homes", "absent"))
          fresh = {}
          shared = {}
          gaps.each do |tool, list|
            mine, theirs = list.partition { |gap| !absent.include?(gap[/\A[a-z_]+/]) }
            fresh[tool] = mine unless mine.empty?
            shared[tool] = theirs unless theirs.empty?
          end
          [fresh, shared]
        end

        def source_rows(sources)
          counts = stats? ? @catalog[Store::SourceStats::TABLE].select_hash(:source_id, LIVE_COUNTS) : nil
          sources.map do |slug, row|
            id = source_ids[slug]
            documents, passages = counts && (counts[id] || [0, 0])
            expected_held = row["held"]
            expected_pins = row["pins"]&.to_h
            SourceRow.new(slug: slug, transport: row["transport"], expected_documents: row["documents"],
                          expected_passages: row["passages"], documents: documents, passages: passages,
                          present: !id.nil? && module_tree?(slug, row), expected_held: expected_held,
                          held: expected_held.nil? ? nil : @held_count.call(slug), expected_pins: expected_pins,
                          pins: expected_pins && @pins.call(slug), held_nothing: held_nothing?(row),
                          unrecorded: tree_unrecorded?(row), as_of: reference_as_of)
          end
        end

        # The reference recorded nothing held for this source (see
        # SourceRow#held_nothing). A module arrives as a tree: it held
        # nothing only when its row says the reference had no tree
        # (`tree: false`; an older record without the key counts as held).
        def held_nothing?(row)
          return row["tree"] == false if row["kind"] == "module"

          row["pins"].nil? && %w[documents passages held].all? { |key| row[key].to_i.zero? }
        end

        # A module row with no tree mark in a record written before the
        # mark existed (TREE_MARK_SINCE): the sender's tree is not recorded.
        def tree_unrecorded?(row)
          row["kind"] == "module" && !row.key?("tree") && reference_as_of.to_s < TREE_MARK_SINCE
        end

        def reference_as_of = @against&.dig("reference", "as_of")&.to_s

        # A module row arrives as its canonical tree (it holds no
        # documents); a box with no canonical root to look in cannot say.
        def module_tree?(slug, row)
          return true unless row["kind"] == "module" && @homes

          tree = File.join(@homes.canonical_dir, slug)
          Dir.exist?(tree) && !Dir.empty?(tree)
        end

        # The manifest's canaries, each urn resolved to this box's own live
        # passage id — never a rowid carried from the reference. A missing
        # source probes nothing (its row already says so); a source the
        # reference sampled no canary for is skipped.
        def manifest_canaries(sources)
          index = @fulltext&.table_exists?(Store::Indexer::TABLE)
          contentless = index && Store::Indexer.fts_contentless?(@fulltext)
          sources.filter_map do |slug, row|
            canary = row["canary"]
            next if canary.nil? || source_ids[slug].nil?

            urn = canary["urn"]
            phrase = canary["phrase"]
            id = live_passage_id(urn)
            status = if id.nil? then :absent
                     elsif !index then :no_index
                     else probe(id, phrase, contentless)
                     end
            status = own_probe(slug, id, phrase, status, contentless) if row["transport"] == "resynced"
            Canary.new(slug: slug, status: status, urn: urn, phrase: phrase, transport: row["transport"],
                       deferred: @registry[slug]&.index_deferred? || false)
          end
        end

        # A resynced canary that missed the reference's probe, re-probed
        # with THIS box's own text: the passage's own phrase when its urn is
        # here (found → :moved, the text changed upstream), else this box's
        # own deterministic sample of the source (found → :absent, the urn
        # moved upstream). Not found either way → :miss — loaded but not
        # searchable. A source with nothing to sample keeps its status.
        def own_probe(slug, id, phrase, status, contentless)
          return status unless %i[miss absent].include?(status)

          sample = if id then @catalog[:passages].where(id: id).select(:id, :text_search).first
                   else source_ids[slug] && sample_passage(source_ids[slug])
                   end
          own = sample && self.class.phrase(sample[:text_search])
          return status if own.nil? || (id && own == phrase)
          return :miss unless probe(sample[:id], own, contentless) == :hit

          id ? :moved : :absent
        end

        def live_passage_id(urn)
          @catalog[:passages].join(:documents, id: :document_id)
                             .where(Sequel[:passages][:urn] => urn.to_s, Sequel[:passages][:withdrawn] => false,
                                    Sequel[:documents][:withdrawn] => false)
                             .get(Sequel[:passages][:id])
        end

        def probe(passage_id, phrase, contentless)
          match = Sequel.lit("passages_fts MATCH ?", "text_normalized : #{phrase}")
          hits = @fulltext[Store::Indexer::TABLE].where(match)
          hits = contentless ? hits.where(Sequel.lit("rowid") => passage_id) : hits.where(passage_id: passage_id)
          hits.empty? ? :miss : :hit
        rescue Sequel::DatabaseError
          :error
        end

        # { tool => ["layer: why", ...] } for every MCP tool with a gap.
        def capability_gaps
          return {} if @homes.nil?

          @dbs = {}
          by_tool = @capabilities.fetch("capabilities", {}).each_with_object({}) do |(_, cap), map|
            Array(cap.dig("surfaces", "mcp")).each { |tool| map[tool] = Array(cap["layers"]) }
          end
          gaps = @tools.keys.to_h do |tool|
            layers = by_tool[tool]
            [tool, layers ? layers.filter_map { |layer| home_gap(layer) } : ["no capability row"]]
          end
          gaps.reject { |_, list| list.empty? }
        ensure
          @dbs&.each_value { |db| db&.disconnect }
          @dbs = nil
        end

        def home_gap(layer) = self.class.layer_gap(@capabilities, @homes, layer, @dbs)

        # The card's text (Verify.render).
        class Render
          def initialize(result)
            @result = result
          end

          def to_s
            lines = if @result.against?
                      [header, *census, "", *sources, "", presence, *canaries, "", *capabilities, "",
                       *findings, against_summary]
                    else
                      [header, *census, "", presence, *canaries, "", *capabilities, "", summary]
                    end
            "#{lines.join("\n")}\n"
          end

          private

          def header
            if @result.against?
              head = "reconstruct verify — the probe battery against reference " \
                     "#{@result.reference['commit'] || '?'}#{" (as of #{@result.as_of})" if @result.as_of}"
              return head unless @result.scope

              return "#{head}; scope #{@result.scope}: #{@result.source_rows.size} of " \
                     "#{@result.reference_sources} reference source(s)"
            end

            "reconstruct verify — the probe battery against #{@result.census_path}" \
              "#{" (stamped #{@result.as_of})" if @result.as_of}"
          end

          def num(value) = value.nil? ? "?" : Eta.commas(value)

          def signed(value) = "#{'+' if value.positive?}#{num(value)}"

          def census
            if @result.scope
              return ["census: not compared under a scope (the library-wide figures describe the whole holding)"]
            end

            if @result.census.all? { |row| row.committed.nil? }
              return ["census: the reference manifest carries no census — nothing to diff against"] if @result.against?

              return ["census: no committed census at #{@result.census_path} — nothing to diff against"]
            end

            if @result.against?
              return ["census (reference → live; drift is expected where sources re-synced since the stamp):"] +
                     census_rows
            end

            ["census (committed → live; drift is expected when the library moved since the stamp):"] + census_rows
          end

          def census_rows
            @result.census.map do |row|
              mark = if row.drift? then "DRIFT #{'+' if row.delta.positive?}#{num(row.delta)}"
                     elsif row.live.nil? then "unknown (no source_stats)"
                     else "="
                     end
              format("  %-16<n>s %15<c>s %15<l>s  %<m>s", n: row.name, c: num(row.committed), l: num(row.live),
                                                          m: mark)
            end
          end

          def presence
            missing = @result.missing_sources
            line = if @result.scope
                     "presence: #{@result.live_sources} live source(s) in the scope; #{missing.size} hold nothing"
                   else
                     "presence: #{@result.live_sources} live sources; #{missing.size} hold nothing"
                   end
            missing.empty? ? line : "#{line}: #{missing.join(', ')}"
          end

          # Per-source rows against the reference: a tally, then every row
          # that is not exact (exact rows are the silent majority).
          def sources
            rows = @result.source_rows
            tally = rows.group_by(&:status).transform_values(&:size)
            head = "sources (reference → live; carried and pinned must match exactly, resynced may drift but " \
                   "not past #{Verify.percent(SHORT_LINE)} short, crawls compare held): " \
                   "#{rows.size} in the reference — #{tally[:exact].to_i} exact, #{tally[:drift].to_i} drift, " \
                   "#{tally[:mismatch].to_i} MISMATCH, #{tally[:short].to_i} SHORT, " \
                   "#{tally[:pin_mismatch].to_i} PIN MISMATCH, #{tally[:missing].to_i} missing" \
                   "#{", #{tally[:empty]} empty in the reference (nothing to compare)" if tally[:empty]}" \
                   "#{", #{tally[:unrecorded]} not recorded (an older record)" if tally[:unrecorded]}" \
                   "#{", #{tally[:unknown]} unknown (no source_stats)" if tally[:unknown]}; " \
                   "#{@result.new_sources.size} new since the reference"
            # Crawl rows always print: their loaded counts differ from the
            # reference's by construction, and that delta is worth seeing.
            lines = rows.select { |row| row.status != :empty && (row.status != :exact || row.crawl?) }.map do |row|
              format("  %-20<s>s %-9<t>s %<b>s", s: row.slug, t: row.transport, b: source_body(row))
            end
            lines << "  new since the reference: #{@result.new_sources.join(', ')}" unless @result.new_sources.empty?
            [head, *lines]
          end

          # Every failure in plain words, then every stated note (a
          # shortfall inside the line); nothing when there is neither.
          def findings
            lines = @result.failures.map { |text| "FAIL #{text}" } + @result.notes.map { |text| "note #{text}" }
            lines.empty? ? [] : [*lines, ""]
          end

          def source_body(row)
            return "PINNED DOWNLOAD DIFFERS (#{Verify.pin_differences(row).join('; ')})" if
              row.status == :pin_mismatch
            return held_body(row) if row.crawl? && row.status != :missing

            case row.status
            when :missing then "missing (no live counterpart)"
            when :unrecorded then "absent — the record does not say whether the reference held it"
            when :unknown then "unknown (no source_stats)"
            else
              documents = count_pair(row, row.expected_documents, row.documents)
              "documents #{documents}, passages #{count_pair(row, row.expected_passages, row.passages)}"
            end
          end

          # A crawl row: judged on held; the loaded counts are information
          # (a crawl loads only after it ends, so they differ by design).
          def held_body(row)
            held = if row.held.nil? then "held #{num(row.expected_held)} → unknown (no crawl lanes counted here)"
                   else "held #{count_pair(row, row.expected_held, row.held)}"
                   end
            "#{held}; loaded documents #{num(row.expected_documents)} → #{num(row.documents)} (information)"
          end

          def count_pair(row, expected, live)
            delta = live.to_i - expected.to_i
            mark = if delta.zero? then "="
                   elsif row.exact_required? then "MISMATCH #{signed(delta)}"
                   elsif row.status == :short && delta.negative? &&
                         (-delta).fdiv([expected.to_i, 1].max) > SHORT_LINE then "SHORT #{signed(delta)}"
                   else "drift #{signed(delta)}"
                   end
            "#{num(expected)} → #{num(live)} #{mark}"
          end

          def canaries
            return against_canaries if @result.against?

            tally = @result.canaries.group_by(&:status).transform_values(&:size)
            line = "fts canaries: #{@result.canaries.size} sources probed — " +
                   tally.sort.map { |status, count| "#{count} #{status}" }.join(", ")
            passageless = @result.canaries.select { |canary| canary.status == :no_passages }.map(&:slug)
            line += " (no_documents = dictionary shelves / empty sources; nothing to index)" if tally[:no_documents]
            line += "\n  documents without passages: #{passageless.join(', ')}" unless passageless.empty?
            [line] + @result.misses.map do |canary|
              deferred = canary.deferred ? " [index_policy: deferred — `nabu index refresh #{canary.slug}`]" : ""
              "  canary #{canary.status.to_s.upcase.tr('_', ' ')}: #{canary.slug} #{canary.urn} " \
                "#{canary.phrase}#{deferred}"
            end
          end

          def against_canaries
            tally = @result.canaries.group_by(&:status).transform_values(&:size)
            line = "fts canaries (from the reference, resolved by urn): #{@result.canaries.size} probed — " +
                   tally.sort.map { |status, count| "#{count} #{status}" }.join(", ")
            [line] + @result.canaries.select { |canary| canary.failed? || canary.drift? }.map do |canary|
              klass = canary.failure_class? ? "#{canary.transport || 'carried'} — failure" : "resynced — drift"
              deferred = canary.deferred ? " [index_policy: deferred — `nabu index refresh #{canary.slug}`]" : ""
              "  canary #{canary.status.to_s.upcase.tr('_', ' ')} (#{klass}): #{canary.slug} #{canary.urn} " \
                "#{canary.phrase}#{deferred}"
            end
          end

          def against_summary
            rows = @result.source_rows
            mismatches = rows.count { |row| %i[mismatch unknown].include?(row.status) }
            missing = rows.count { |row| row.status == :missing }
            short = rows.count { |row| row.status == :short }
            pins = rows.count { |row| row.status == :pin_mismatch }
            failing = @result.failure_canaries.size
            gaps = @result.capability_gaps.size
            drifts = rows.count { |row| row.status == :drift }
            canary_drift = @result.drift_canaries.size
            "summary: #{mismatches + missing + short + pins + failing + gaps} failure-class finding(s) " \
              "(#{mismatches} exact-count MISMATCH(es), #{missing} missing source(s), " \
              "#{short} past the #{Verify.percent(SHORT_LINE)} shortfall line, #{pins} pinned download(s) differing, " \
              "#{failing} failing canar#{failing == 1 ? 'y' : 'ies'}, #{gaps} tool(s) with home gaps); " \
              "#{drifts + canary_drift} expected drift(s) (#{drifts} resynced count drift(s), " \
              "#{canary_drift} resynced canary miss(es)); #{@result.census.count(&:drift?)} census drift(s); " \
              "#{@result.new_sources.size} new source(s)"
          end

          def capabilities
            return ["capability homes: not compared under a scope (each tool's homes span the library)"] if
              @result.scope

            gaps = @result.capability_gaps
            shared = @result.shared_gaps
            head = "capability homes: #{@result.tools_checked} MCP tools checked; #{gaps.size} with missing homes"
            head += "; #{shared.size} with gaps absent on the reference too (parity)" unless shared.empty?
            [head] +
              gaps.flat_map { |tool, list| list.map { |gap| "  #{tool}: #{gap}" } } +
              shared.flat_map { |tool, list| list.map { |gap| "  #{tool}: #{gap} — absent on the reference too" } }
          end

          def summary
            drift = @result.census.count(&:drift?)
            "summary: #{drift} census drift(s), #{@result.missing_sources.size} empty source(s), " \
              "#{@result.misses.size} canary miss(es), #{@result.capability_gaps.size} tool(s) with home gaps"
          end
        end
      end
    end
  end
end
