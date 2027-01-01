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
    # named digest of each code file that shapes that lane's rows (the
    # build and row layout in form_table_rows.rb, the fold rules in
    # normalize.rb with its script modules, and the lane's own resolver —
    # never this file, whose lookups and hints shape no row) and the
    # source file's size and modification time. A reader compares that
    # identity against the live one (a stat and a few small-file digests)
    # and uses a lane only when it matches; an absent, unbuilt or stale
    # lane answers nil and the caller falls back to today's whole-file
    # path, saying so and naming what moved (#moved). Nothing is ever
    # served from a table that no longer describes its source.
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
      # without a change to a digested code file. v2: the identity names a
      # digest per code file, each lane only the files that shape its rows.
      VERSION = "v2"

      # const: a file list by design, not a census of the library.
      # The code whose change re-shapes every lane's rows (digested into
      # each lane's identity): the build and row layout (form_table_rows.rb,
      # never this file — the lookups, hints and build driver here shape no
      # row), and the house fold with the script modules it requires.
      SHARED_CODE = %w[query/form_table_rows.rb normalize.rb deva.rb cyrl.rb hani.rb jpn.rb xct.rb].freeze
      # The resolver whose index a lane writes out: its change re-shapes
      # that lane alone.
      LANE_CODE = { "san" => "form_lemma.rb", "xct" => "verb_lemma.rb", "lat" => "lila.rb",
                    "grc" => "ligre.rb" }.freeze
      LIB_DIR = File.expand_path("..", __dir__)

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
        def moved(lane) = FormTables.moved(lane, path: path, canonical_dir: canonical_dir)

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

      # The code files whose change re-shapes +lane+'s rows.
      def code_files(lane)
        (SHARED_CODE + [LANE_CODE.fetch(lane)]).map { |rel| File.join(LIB_DIR, rel) }
      end

      # "form_table_rows.rb=1a2b3c4d5e6f,normalize.rb=…": a short digest per
      # code file, named, so a stale lane can say which file moved.
      def code_token(lane)
        code_files(lane).map { |path| "#{File.basename(path)}=#{Digest::SHA256.file(path).hexdigest[0, 12]}" }
                        .join(",")
      end

      # The live identity of +lane+ built from +source+ (nil without one).
      def identity(source, lane:, code: code_token(lane))
        return nil if source.nil?

        stat = File.stat(source)
        "#{VERSION}|#{code}|#{File.basename(source)}:#{stat.size}:#{stat.mtime.to_i}.#{stat.mtime.nsec}"
      end

      # What moved since +lane+ was built: the code files whose digest
      # differs, then "its source file" when the source did; "the table's
      # format" when it was built under another VERSION. [] when fresh,
      # unbuilt or without a source.
      def moved(lane, path:, canonical_dir:)
        source = source_path(lane, canonical_dir) or return []
        stored = stored_meta(path, lane) or return []
        built_version, built_code, built_source = stored[:identity].split("|", 3)
        live_version, live_code, live_source = identity(source, lane: lane).split("|", 3)
        return ["the table's format"] unless built_version == live_version

        built = built_code.split(",").to_h { |part| part.split("=", 2) }
        files = live_code.split(",").filter_map do |part|
          name, digest = part.split("=", 2)
          name unless built[name] == digest
        end
        files + (built_source == live_source ? [] : ["its source file"])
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

        stored[:identity] == identity(source, lane: lane) ? :fresh : :stale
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
      # +moved+ (#moved) names what moved when the lane is stale.
      def fallback_hint(lane, state, moved: [])
        spec = LANES.fetch(lane)
        "the #{spec.name} #{state_words(state, moved)} — this lookup #{spec.fallback}; `#{BUILD_COMMAND}` builds it"
      end

      # The line for a lane whose whole-file read is too slow for a card and
      # is skipped instead (the Greek lane): what was not consulted and how
      # to build it.
      def unbuilt_skip_hint(lane, state, moved: [])
        spec = LANES.fetch(lane)
        "the #{spec.name} #{state_words(state, moved)} — this lookup did not consult it; `#{BUILD_COMMAND}` builds it"
      end

      def state_words(state, moved)
        return "is not built" unless state == :stale

        what = moved.empty? ? "its source or code" : moved.join(", ")
        "is stale (#{what} moved since it was built)"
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
    end
  end
end

require_relative "form_table_rows"
