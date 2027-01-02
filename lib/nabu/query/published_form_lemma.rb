# frozen_string_literal: true

require "digest"

require_relative "form_tables"
require_relative "language_aliases"
require_relative "published_form_lemma_rows"

module Nabu
  module Query
    # The published form–lemma tables beyond Sanskrit — the datasets Nabu
    # publishes to nabu-data and reads back under canonical/nabu-data/:
    # Ancient Greek (grc/form-lemma, GLAUx), Old Norse (non/form-lemma,
    # Menota) and Old Irish (sga/form-lemma, the two St Gall editions).
    # Each is precompiled once into a table of db/form-tables.sqlite3 (the
    # file Query::FormTables keeps), keyed by the house fold of its
    # language, so `nabu lemma FORM` reads one indexed range, never the
    # file; and the Greek table gives the keyword list its parts of
    # speech (Query::WordClasses).
    #
    # The Hebrew table (hbo/form-lemma) is not read: its Lemma column is
    # the Strong's number ("215"), not a citation form, so it could answer
    # a form with nothing a reader can use.
    #
    # == Rows
    #
    # One row per (folded form, lemma, part of speech) with its count. The
    # part of speech is the word class of the table's own tag: the first
    # letter of the AGDT positional tag, named (Greek); the first token of
    # Menota's me:msa analysis, verbatim (xNC, xVB — Old Norse); St Gall's
    # Part_Of_Speech, verbatim (Old Irish; empty for CorPH). Where a table
    # carries one word several times — Menota at each transcription level,
    # the St Gall glosses in each of two editions — the count is the
    # largest of those grains, never their sum.
    #
    # == Identity
    #
    # As in Query::FormTables (whose meta table and file it shares): a
    # lane's meta row records this file's VERSION, a named digest of each
    # code file that shapes its rows (the row build in
    # published_form_lemma_rows.rb and the fold rules — never this file's
    # lookups) and the source file's size and modification time; a reader
    # uses a lane only when that identity is the live one. A lane not
    # fresh answers nil and the lookup says the table is not built, or
    # stale and what moved (#moved). Its own rows, so building these lanes
    # never stales the lanes Query::FormTables keeps.
    module PublishedFormLemma
      # const: bump when the table SHAPE or the row derivation changes
      # without a change to a digested code file. v2: the identity names a
      # digest per code file, and only the files that shape the rows.
      VERSION = "v2"

      # const: a file list by design, not a census of the library.
      # The code whose change re-shapes the lanes' rows: the row build
      # (published_form_lemma_rows.rb — never this file, whose lookups and
      # lane choice shape no row) and the house fold with its script
      # modules, as Query::FormTables digests them.
      CODE = (%w[query/published_form_lemma_rows.rb] +
              (FormTables::SHARED_CODE - %w[query/form_table_rows.rb])).freeze

      SLUG = "nabu-data"
      # The FormTables meta rows of these lanes carry this prefix, so they
      # never meet the Sanskrit lane's own row.
      META_PREFIX = "published-"

      # One candidate for a looked-up form.
      Row = Data.define(:lemma, :pos, :count)

      # The instance's handle: the table file and the canonical tree.
      Shelf = Data.define(:path, :canonical_dir) do
        def resolver(lane) = PublishedFormLemma.resolver(lane, path: path, canonical_dir: canonical_dir)
        def status(lane) = PublishedFormLemma.status(lane, path: path, canonical_dir: canonical_dir)
        def moved(lane) = PublishedFormLemma.moved(lane, path: path, canonical_dir: canonical_dir)
      end

      module_function

      def load_default(config: Nabu::Config.load)
        Shelf.new(path: config.form_tables_path, canonical_dir: config.canonical_dir)
      end

      # The lanes whose table answers +language+ (a code or nil for every
      # language), in LANES order.
      def lanes_for(language)
        return LANES.keys if language.nil?

        variants = LanguageAliases.variants(language)
        LANES.keys.select { |lane| variants.include?(lane) }
      end

      def source_path(lane, canonical_dir)
        path = File.join(canonical_dir, SLUG, LANES.fetch(lane).file)
        File.file?(path) ? path : nil
      end

      # The code files whose change re-shapes the lanes' rows.
      def code_files = CODE.map { |rel| File.join(FormTables::LIB_DIR, rel) }

      # "published_form_lemma_rows.rb=1a2b3c4d5e6f,normalize.rb=…": a short
      # digest per code file, named, so a stale lane can say which moved.
      def code_token
        code_files.map { |path| "#{File.basename(path)}=#{Digest::SHA256.file(path).hexdigest[0, 12]}" }.join(",")
      end

      def identity(source, code: code_token)
        return nil if source.nil?

        stat = File.stat(source)
        "#{VERSION}|#{code}|#{File.basename(source)}:#{stat.size}:#{stat.mtime.to_i}.#{stat.mtime.nsec}"
      end

      # What moved since +lane+ was built (FormTables#moved's words): the
      # code files whose digest differs, "its source file", or "the
      # table's format" when it was built under another VERSION.
      def moved(lane, path:, canonical_dir:)
        source = source_path(lane, canonical_dir) or return []
        stored = stored_meta(path, lane) or return []
        built_version, built_code, built_source = stored[:identity].split("|", 3)
        live_version, live_code, live_source = identity(source).split("|", 3)
        return ["the table's format"] unless built_version == live_version

        built = built_code.split(",").to_h { |part| part.split("=", 2) }
        files = live_code.split(",").filter_map do |part|
          name, digest = part.split("=", 2)
          name unless built[name] == digest
        end
        files + (built_source == live_source ? [] : ["its source file"])
      end

      # :fresh, :stale, :unbuilt or :no_source (FormTables#status's states).
      def status(lane, path:, canonical_dir:)
        source = source_path(lane, canonical_dir) or return :no_source
        stored = stored_meta(path, lane) or return :unbuilt

        stored[:identity] == identity(source) ? :fresh : :stale
      end

      def resolver(lane, path:, canonical_dir:)
        return nil unless status(lane, path: path, canonical_dir: canonical_dir) == :fresh

        Resolver.new(path, LANES.fetch(lane))
      end

      def stored_meta(path, lane)
        return nil unless File.file?(path)

        FormTables.with_db(path, readonly: true) do |db|
          db.table_exists?(FormTables::META) ? db[FormTables::META].where(lane: META_PREFIX + lane).first : nil
        end
      end

      # The rows a folded form reaches, most attested first.
      class Resolver
        def initialize(path, lane)
          @path = path
          @lane = lane
        end

        def name = @lane.name

        def lookup(form)
          rows = FormTables.with_db(@path, readonly: true) do |db|
            db[@lane.table].where(key: PublishedFormLemma.fold(form, @lane.key)).select_map(%i[lemma pos count])
          end
          rows.map { |lemma, pos, count| Row.new(lemma: lemma, pos: pos, count: count) }
              .sort_by { |row| [-row.count, row.lemma, row.pos.to_s] }
        end

        # The word class of +key+ as a lemma: among the rows whose form and
        # lemma both fold to +key+, the part of speech most attested; nil
        # when the table holds none.
        def lemma_class(key)
          folded = PublishedFormLemma.fold(key, @lane.key)
          lookup(key).select { |row| PublishedFormLemma.fold(row.lemma, @lane.key) == folded }
                     .group_by(&:pos).max_by { |pos, rows| [rows.sum(&:count), pos.to_s] }&.first
        end
      end

      # -- build ---------------------------------------------------------------

      # Build every lane whose identity moved (all with +force+); the same
      # result shape as FormTables.ensure!, so its summary line reads both.
      def ensure!(path:, canonical_dir:, lanes: LANES.keys, force: false)
        lanes.to_h do |lane|
          source = source_path(lane, canonical_dir)
          next [lane, { state: :no_source }] if source.nil?

          if status(lane, path: path, canonical_dir: canonical_dir) == :fresh && !force
            meta = stored_meta(path, lane)
            next [lane, { state: :fresh, keys: meta[:keys], postings: meta[:postings] }]
          end
          started = FormTables::MONOTONIC.call
          built = build_lane!(path, lane, source)
          [lane, built.merge(state: :built, seconds: FormTables::MONOTONIC.call - started)]
        end
      end
    end
  end
end
