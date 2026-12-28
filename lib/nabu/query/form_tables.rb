# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "time"
require "sequel"

require_relative "../config"
require_relative "../store"
require_relative "../normalize"
require_relative "../form_lemma"
require_relative "../verb_lemma"
require_relative "../lila"
require_relative "../ligre"

module Nabu
  module Query
    # The precompiled form tables behind `define`'s whole-file
    # fallbacks: the Sanskrit form→lemma expansion (Nabu::FormLemma, read
    # off canonical/nabu-data's 36 MB form-lemma.csv), the Latin
    # variant-form fallback (Nabu::Lila, read off canonical/lila's 72 MB
    # Turtle dump) and the Tibetan verb stem→lemma expansion
    # (Nabu::VerbLemma, nabu-data's verb-lemma.csv), and the Greek one
    # (Nabu::Ligre, canonical/ligre's 27 MB lemma-bank dump, about 8 s a
    # whole read). Each fallback parsed
    # its whole file on every call that reached it — 5 to 10 s a lookup for
    # the first two, about 0.4 s for the verb table, which any word typed in
    # Latin letters reached (its Wylie shape gate admits plain ASCII).
    # Here each lane is parsed ONCE into an indexed table of
    # db/form-tables.sqlite3, keyed by the same house fold the resolver
    # indexes under, and a lookup is one indexed read.
    #
    # == One file of its own, self-stamped
    #
    # The tables are a pure function of one canonical file each plus the
    # code that folds and parses it, never of the catalog — so they live in
    # their own derived file beside the catalog (no migration, nothing in
    # the fulltext file the index rebuild drops) and carry their own
    # identity: per lane, the meta row records the derivation VERSION, a
    # digest of the code that shapes the rows (this file, the three
    # resolvers and the fold rules in normalize.rb) and the source file's size and
    # modification time. A reader compares that identity against the live
    # one (a stat and a few small-file digests) and uses a lane only when
    # it matches; an absent, unbuilt or stale lane answers nil and the
    # caller falls back to today's whole-file path, saying so. Nothing is
    # ever served from a table that no longer describes its source.
    #
    # The identity covers its own inputs, so the file needs no place in the
    # derivation fingerprint: it shapes no catalog or fulltext row, and the
    # paths that build it (the rebuild close in Ops::RebuildEntry,
    # builders:refresh, `rake builders:form_tables`, the post-sync hook of
    # nabu-data and lila) rebuild exactly the lanes whose identity moved.
    #
    # == Lookup parity
    #
    # Each lane's rows are the resolver's own in-memory index written out
    # (FormLemma.build_index; Nabu::Lila's index, captured through a
    # subclass), and each reader returns the resolver's own value objects
    # in the resolver's own order — FormLemma::Candidate by count
    # descending, then lemma, then id; Lila::Record deduplicated by IRI and
    # ordered by form, then IRI; VerbLemma::Candidate by lemma, tense order,
    # then analysis source. The test pins each pair against each other
    # over every key of the fixture files.
    module FormTables
      FILENAME = Nabu::Config::FORM_TABLES_DB_FILENAME
      META = :form_tables_meta
      # const: bump when the table SHAPE or the row derivation changes
      # without a change to a digested code file.
      VERSION = "v1"

      # The code whose change re-shapes the rows (digested into the identity).
      CODE_FILES = [
        __FILE__,
        File.expand_path("../form_lemma.rb", __dir__),
        File.expand_path("../verb_lemma.rb", __dir__),
        File.expand_path("../lila.rb", __dir__),
        File.expand_path("../ligre.rb", __dir__),
        File.expand_path("../normalize.rb", __dir__)
      ].freeze

      # Captures the LiLa index the resolver builds (lila.rb exposes no
      # reader, and it sits in the shared derivation core, so it is read
      # through a subclass rather than edited).
      class LilaIndex < Nabu::Lila
        attr_reader :index
      end

      # The same capture for the Greek lemma bank (Nabu::Ligre).
      class LigreIndex < Nabu::Ligre
        attr_reader :index
      end

      # One lane: its key, table, human name, the canonical file it reads
      # and how to tell the reader what the fallback costs.
      Lane = Data.define(:key, :table, :name, :fallback)

      LANES = {
        "san" => Lane.new(key: "san", table: :san_form_lemma, name: "Sanskrit form→lemma table",
                          fallback: "read the nabu-data form-lemma file whole"),
        "lat" => Lane.new(key: "lat", table: :lat_lila_forms, name: "Latin form table (LiLa)",
                          fallback: "read the LiLa dump whole"),
        "xct" => Lane.new(key: "xct", table: :xct_verb_lemma, name: "Tibetan verb table",
                          fallback: "read the nabu-data verb-lemma file whole"),
        "grc" => Lane.new(key: "grc", table: :grc_ligre_forms, name: "Greek form table (LiGre)",
                          fallback: "read the LiGre dump whole")
      }.freeze

      # The reader's handle on one instance: the table file and the
      # canonical tree it describes. #resolver is the table lane when
      # fresh (nil otherwise); #fallback loads the whole-file resolver
      # exactly as its load_default would (nil without the file).
      Shelf = Data.define(:path, :canonical_dir) do
        def resolver(lane) = FormTables.resolver(lane, path: path, canonical_dir: canonical_dir)
        def status(lane) = FormTables.status(lane, path: path, canonical_dir: canonical_dir)

        def fallback(lane)
          source = FormTables.source_path(lane, canonical_dir) or return nil
          case lane
          when "san" then FormLemma.load(File.join(canonical_dir, FormLemma::SLUG))
          when "xct" then VerbLemma.load(File.join(canonical_dir, VerbLemma::SLUG))
          when "grc" then Ligre.load(source)
          else Lila.load(source)
          end
        end
      end

      BUILD_COMMAND = "bundle exec rake builders:form_tables"
      # const: a write-batch size (statement bound), not a corpus claim
      BATCH_SIZE = 5_000

      module_function

      # The instance's shelf (config.form_tables_path over its canonical tree).
      def load_default(config: Nabu::Config.load)
        Shelf.new(path: config.form_tables_path, canonical_dir: config.canonical_dir)
      end

      # -- sources ----------------------------------------------------------

      # The canonical file a lane reads, or nil when the tree lacks it (the
      # resolvers' own load_default candidates).
      def source_path(lane, canonical_dir)
        candidates =
          case lane
          when "san" then [File.join(canonical_dir, FormLemma::SLUG, FormLemma::DATASET_FILE)]
          when "xct" then [File.join(canonical_dir, VerbLemma::SLUG, VerbLemma::DATASET_FILE)]
          when "lat"
            dir = File.join(canonical_dir, "lila")
            [File.join(dir, "rdf", "lemmaBank.ttl"), File.join(dir, "lemmaBank.ttl")]
          when "grc" then [File.join(canonical_dir, "ligre", Ligre::DUMP)]
          else raise ArgumentError, "unknown form-table lane #{lane.inspect}"
          end
        candidates.find { |path| File.file?(path) }
      end

      # The source slug whose sync moves a lane's file.
      SLUG_LANES = { FormLemma::SLUG => %w[san xct], "lila" => %w[lat], "ligre" => %w[grc] }.freeze

      # -- identity -----------------------------------------------------------

      def code_digest
        Digest::SHA256.hexdigest(CODE_FILES.map { |path| Digest::SHA256.file(path).hexdigest }.join("\n"))
      end

      # The live identity of a lane built from +source+ (nil without one).
      def identity(source, code: code_digest)
        return nil if source.nil?

        stat = File.stat(source)
        "#{VERSION}|#{code}|#{File.basename(source)}:#{stat.size}:#{stat.mtime.to_i}.#{stat.mtime.nsec}"
      end

      # -- status / readers ----------------------------------------------------

      # :fresh (the stored identity is the live one), :stale (built from
      # another source state or code), :unbuilt (no file or no row),
      # :no_source (the canonical tree lacks the lane's file — the resolver
      # would be off too).
      def status(lane, path:, canonical_dir:)
        source = source_path(lane, canonical_dir)
        return :no_source if source.nil?

        stored = stored_meta(path, lane)
        return :unbuilt if stored.nil?

        stored[:identity] == identity(source) ? :fresh : :stale
      end

      # A resolver over the lane's table when it is fresh, else nil.
      def resolver(lane, path:, canonical_dir:)
        return nil unless status(lane, path: path, canonical_dir: canonical_dir) == :fresh

        case lane
        when "san" then SanskritResolver.new(path)
        when "xct" then TibetanVerbResolver.new(path)
        when "grc" then GreekResolver.new(path)
        else LatinResolver.new(path)
        end
      end

      # The honest line a caller prints when a lane was not usable and the
      # whole-file fallback ran instead.
      def fallback_hint(lane, state)
        spec = LANES.fetch(lane)
        why = state == :stale ? "is stale (its source or code moved since it was built)" : "is not built"
        "the #{spec.name} #{why} — this lookup #{spec.fallback}; `#{BUILD_COMMAND}` builds it"
      end

      # The line for a lane whose whole-file read is too slow for a card and
      # is skipped instead (the Greek lane): what was not consulted and how
      # to build it.
      def unbuilt_skip_hint(lane, state)
        spec = LANES.fetch(lane)
        why = state == :stale ? "is stale (its source or code moved since it was built)" : "is not built"
        "the #{spec.name} #{why} — this lookup did not consult it; `#{BUILD_COMMAND}` builds it"
      end

      def stored_meta(path, lane)
        return nil unless File.file?(path)

        with_db(path, readonly: true) do |db|
          db.table_exists?(META) ? db[META].where(lane: lane).first : nil
        end
      end

      # Opened through Store's gate (WAL, busy timeout, readonly
      # discipline), closed when the block returns.
      def with_db(path, readonly: false)
        db = Nabu::Store.connect(path, readonly: readonly)
        yield db
      ensure
        db&.disconnect
      end

      # Sanskrit: FormLemma::Candidate values for a queried form.
      class SanskritResolver
        def initialize(path)
          @path = path
        end

        def lookup(form)
          rows = FormTables.with_db(@path, readonly: true) do |db|
            db[:san_form_lemma].where(key: FormLemma.fold(form)).select_map(%i[lemma lemma_id pos count])
          end
          rows.map { |lemma, lemma_id, pos, count| FormLemma::Candidate.new(lemma:, lemma_id:, pos:, count:) }
              .sort_by { |c| [-c.count, c.lemma, c.lemma_id] }
        end
      end

      # Latin: Lila::Record values for a queried form.
      class LatinResolver
        def initialize(path)
          @path = path
        end

        def lookup(form)
          rows = FormTables.with_db(@path, readonly: true) do |db|
            db[:lat_lila_forms].where(key: Lila.fold(form.to_s))
                               .select_map(%i[lila_id form pos variants hypolemma])
          end
          records = rows.map do |lila_id, label, pos, variants, hypolemma|
            Lila::Record.new(lila_id: lila_id, form: label, pos: pos, variants: JSON.parse(variants),
                             hypolemma: hypolemma == 1)
          end
          records.uniq(&:lila_id).sort_by { |r| [r.form.to_s, r.lila_id] }
        end
      end

      # Greek: Ligre::Record values for a queried form (live lemmas only,
      # as the resolver indexes them).
      class GreekResolver
        def initialize(path)
          @path = path
        end

        def lookup(form)
          rows = FormTables.with_db(@path, readonly: true) do |db|
            db[:grc_ligre_forms].where(key: Ligre.fold(form.to_s))
                                .select_map(%i[ligre_id form pos gender variants lemma_variants])
          end
          records = rows.map do |ligre_id, label, pos, gender, variants, lemma_variants|
            Ligre::Record.new(ligre_id: ligre_id, form: label, pos: pos, gender: gender,
                              variants: JSON.parse(variants), lemma_variants: JSON.parse(lemma_variants))
          end
          records.uniq(&:ligre_id).sort_by { |r| [r.form, r.ligre_id] }
        end
      end

      # Tibetan: VerbLemma::Candidate values for a queried tense stem.
      class TibetanVerbResolver
        def initialize(path)
          @path = path
        end

        def lookup(form)
          rows = FormTables.with_db(@path, readonly: true) do |db|
            db[:xct_verb_lemma].where(key: VerbLemma.fold(form)).select_map(%i[lemma tense analysis_source])
          end
          rows.map { |lemma, tense, source| VerbLemma::Candidate.new(lemma:, tense:, analysis_source: source) }
              .sort_by { |c| [c.lemma, VerbLemma::TENSES.index(c.tense), c.analysis_source.to_s] }
        end
      end

      # -- build ---------------------------------------------------------------

      # Build every lane whose identity moved (all of them with +force+).
      # Returns {lane => {state:, keys:, postings:, seconds:}} where state
      # is :built, :fresh (kept) or :no_source (nothing to build; any old
      # table is dropped so it can never be served).
      def ensure!(path:, canonical_dir:, lanes: LANES.keys, force: false, clock: MONOTONIC)
        lanes.to_h do |lane|
          source = source_path(lane, canonical_dir)
          if source.nil?
            drop_lane!(path, lane) if File.file?(path)
            next [lane, { state: :no_source }]
          end
          state = status(lane, path: path, canonical_dir: canonical_dir)
          next [lane, { state: :fresh }.merge(counts(path, lane))] if state == :fresh && !force

          started = clock.call
          built = build_lane!(path, lane, source)
          [lane, built.merge(state: :built, seconds: clock.call - started)]
        end
      end

      # One report line for an #ensure! result:
      # "form tables: san built 12 keys / 14 postings in 0.1 s · lat kept 9 keys".
      def summary_line(result)
        parts = result.map do |lane, outcome|
          case outcome[:state]
          when :no_source then "#{lane} no source file"
          when :fresh then "#{lane} kept #{outcome[:keys]} keys / #{outcome[:postings]} postings"
          else
            "#{lane} built #{outcome[:keys]} keys / #{outcome[:postings]} postings " \
            "in #{format('%.1f', outcome[:seconds])} s"
          end
        end
        "form tables: #{parts.join(' · ')}"
      end

      # Build the lanes the synced +slug+ feeds (none for any other source).
      def refresh_for_slug!(slug, path:, canonical_dir:)
        lanes = SLUG_LANES.fetch(slug, nil) or return nil
        ensure!(path: path, canonical_dir: canonical_dir, lanes: lanes)
      end

      MONOTONIC = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }

      def counts(path, lane)
        meta = stored_meta(path, lane) or return {}
        { keys: meta[:keys], postings: meta[:postings] }
      end

      # Parse the source once, write the lane into a side table, then swap
      # it in with its meta row in one transaction — a reader sees the old
      # lane or the new one, never a half-written table.
      def build_lane!(path, lane, source)
        live = identity(source)
        rows = case lane
               when "san" then san_rows(source)
               when "xct" then xct_rows(source)
               when "grc" then grc_rows(source)
               else lat_rows(source)
               end
        table = LANES.fetch(lane).table
        side = :"#{table}_building"
        keys = 0
        postings = 0
        FileUtils.mkdir_p(File.dirname(path))
        with_db(path) do |db|
          create_meta(db)
          db.drop_table?(side)
          create_lane_table(db, side, lane)
          db.transaction do
            pending = []
            rows.each do |key, entries|
              keys += 1
              postings += entries.size
              entries.each { |entry| pending << row_hash(lane, key, entry) }
              next if pending.size < BATCH_SIZE

              db[side].multi_insert(pending)
              pending = []
            end
            db[side].multi_insert(pending) unless pending.empty?
          end
          # Built beside the live table first; a source that yields no key
          # where the lane held rows keeps the lane and fails (the builders'
          # law, Store::BuilderWrite). This file is the form tables' own,
          # not the catalogue, so the catalogue's write window does not
          # apply.
          if keys.zero? && db.table_exists?(table) && !db[table].empty?
            db.drop_table?(side)
            Store::BuilderWrite.empty_build!("form tables (#{lane})", reason: "#{File.basename(source)} yields no key")
          end
          db.transaction do
            db.drop_table?(table)
            db.rename_table(side, table)
            db.add_index(table, :key, name: :"#{table}_key")
            db[META].where(lane: lane).delete
            db[META].insert(lane: lane, identity: live, source: File.basename(source), keys: keys,
                            postings: postings, built_at: Time.now.utc.iso8601)
          end
        end
        { keys: keys, postings: postings }
      end

      def drop_lane!(path, lane)
        with_db(path) do |db|
          db.drop_table?(LANES.fetch(lane).table)
          db[META].where(lane: lane).delete if db.table_exists?(META)
        end
      end

      # folded form => [[lemma, lemma_id, pos, count], ...]
      def san_rows(source)
        FormLemma.build_index(source).lazy.map do |key, grouped|
          [key, grouped.map { |(lemma, lemma_id, pos), count| [lemma, lemma_id, pos, count] }]
        end
      end

      # folded stem => [[lemma, tense, analysis_source], ...]
      def xct_rows(source)
        VerbLemma.build_index(source).lazy.map { |key, triples| [key, triples.keys] }
      end

      # folded form => [Lila::Record, ...] (deduplicated by IRI per key).
      def lat_rows(source)
        index = File.open(source, "r:UTF-8") { |io| LilaIndex.from_lines(io) }.index
        index.lazy.map { |key, records| [key, records.uniq(&:lila_id)] }
      end

      # folded form => [Ligre::Record, ...] (live lemmas, deduplicated by IRI).
      def grc_rows(source)
        index = File.open(source, "r:UTF-8") { |io| LigreIndex.from_lines(io) }.index
        index.lazy.map { |key, records| [key, records.uniq(&:ligre_id)] }
      end

      def create_meta(db)
        db.create_table?(META) do
          String :lane, primary_key: true
          String :identity, null: false
          String :source, null: false
          Integer :keys, null: false
          Integer :postings, null: false
          String :built_at, null: false
        end
      end

      def create_lane_table(db, table, lane)
        case lane
        when "san"
          db.create_table(table) do
            String :key, null: false
            String :lemma
            String :lemma_id
            String :pos
            Integer :count, null: false
          end
        when "xct"
          db.create_table(table) do
            String :key, null: false
            String :lemma, null: false
            String :tense, null: false
            String :analysis_source
          end
        when "grc"
          db.create_table(table) do
            String :key, null: false
            String :ligre_id, null: false
            String :form, null: false
            String :pos
            String :gender
            String :variants, null: false # JSON array, file order
            String :lemma_variants, null: false # JSON array of IRIs
          end
        else
          db.create_table(table) do
            String :key, null: false
            String :lila_id, null: false
            String :form
            String :pos
            String :variants, null: false # JSON array, file order
            Integer :hypolemma, null: false
          end
        end
      end

      # One table row: a Lila::Record (lat), a Ligre::Record (grc), [lemma,
      # lemma_id, pos, count] (san) or [lemma, tense, analysis_source] (xct).
      def row_hash(lane, key, entry)
        case lane
        when "lat"
          { key: key, lila_id: entry.lila_id, form: entry.form, pos: entry.pos,
            variants: JSON.generate(entry.variants), hypolemma: entry.hypolemma ? 1 : 0 }
        when "xct"
          lemma, tense, source = entry
          { key: key, lemma: lemma, tense: tense, analysis_source: source }
        when "grc"
          { key: key, ligre_id: entry.ligre_id, form: entry.form, pos: entry.pos, gender: entry.gender,
            variants: JSON.generate(entry.variants), lemma_variants: JSON.generate(entry.lemma_variants) }
        else
          lemma, lemma_id, pos, count = entry
          { key: key, lemma: lemma, lemma_id: lemma_id, pos: pos, count: count }
        end
      end
    end
  end
end
