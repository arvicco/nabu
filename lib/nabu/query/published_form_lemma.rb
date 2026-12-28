# frozen_string_literal: true

require "csv"
require "digest"
require "fileutils"
require "time"

require_relative "../normalize"
require_relative "form_tables"
require_relative "language_aliases"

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
    # lane's meta row records this file's VERSION, a digest of the code
    # that shapes its rows (this file and the fold rules) and the source
    # file's size and modification time; a reader uses a lane only when
    # that identity is the live one. A lane not fresh answers nil and the
    # lookup says the table is not built. Its own file, so building these
    # lanes never stales the three lanes Query::FormTables keeps.
    module PublishedFormLemma
      # const: bump when the table SHAPE or the row derivation changes
      # without a change to a digested code file.
      VERSION = "v1"

      CODE_FILES = [__FILE__, File.expand_path("../normalize.rb", __dir__)].freeze

      # The AGDT positional tag's first letter (the word class), named; a
      # letter not listed here is shown as the table writes it.
      AGDT_CLASSES = {
        "n" => "noun", "v" => "verb", "t" => "participle", "a" => "adjective", "d" => "adverb",
        "l" => "article", "g" => "particle", "c" => "conjunction", "r" => "preposition", "p" => "pronoun",
        "m" => "numeral", "i" => "interjection", "e" => "exclamation", "u" => "punctuation"
      }.freeze

      # One lane: its language, table, the canonical file, the columns read
      # and the grain column whose values each carry the word once more.
      Lane = Data.define(:key, :table, :file, :form, :lemma, :pos, :count, :grain, :name)

      LANES = {
        "grc" => Lane.new(key: "grc", table: :grc_published_form_lemma,
                          file: File.join("grc", "form-lemma", "form-lemma.csv"),
                          form: "Form", lemma: "Lemma", pos: "Postag", count: "Count", grain: nil,
                          name: "nabu-data form–lemma (grc, GLAUx)"),
        "non" => Lane.new(key: "non", table: :non_published_form_lemma,
                          file: File.join("non", "form-lemma", "form-lemma.csv"),
                          form: "Form", lemma: "Lemma", pos: "Msa", count: "Count", grain: "Level",
                          name: "nabu-data form–lemma (non, Menota)"),
        "sga" => Lane.new(key: "sga", table: :sga_published_form_lemma,
                          file: File.join("sga", "form-lemma", "form-lemma.csv"),
                          form: "Form", lemma: "Lemma", pos: "Part_Of_Speech", count: "Count", grain: "Edition",
                          name: "nabu-data form–lemma (sga, St Gall glosses)")
      }.freeze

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

      def fold(text, lane) = Nabu::Normalize.search_form(text.to_s, language: lane)

      def code_digest
        Digest::SHA256.hexdigest(CODE_FILES.map { |path| Digest::SHA256.file(path).hexdigest }.join("\n"))
      end

      def identity(source)
        return nil if source.nil?

        stat = File.stat(source)
        "#{VERSION}|#{code_digest}|#{File.basename(source)}:#{stat.size}:#{stat.mtime.to_i}.#{stat.mtime.nsec}"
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

      # folded form => { [lemma, pos] => count }
      def index(source, lane)
        spec = LANES.fetch(lane)
        tally = Hash.new { |hash, key| hash[key] = Hash.new { |grains, pair| grains[pair] = Hash.new(0) } }
        CSV.foreach(source, headers: true, encoding: "UTF-8") do |row|
          form = row[spec.form].to_s
          lemma = row[spec.lemma].to_s
          next if form.empty? || lemma.empty?

          key = fold(form, lane)
          next if key.empty?

          tally[key][[lemma, word_class(row[spec.pos], lane)]][spec.grain && row[spec.grain]] += row[spec.count].to_i
        end
        tally.transform_values { |pairs| pairs.transform_values { |grains| grains.values.max } }
      end

      def word_class(tag, lane)
        tag = tag.to_s.strip
        return nil if tag.empty?

        case lane
        when "grc" then AGDT_CLASSES.fetch(tag[0], tag[0])
        when "non" then tag.split(/\s+/).first
        else tag
        end
      end

      def build_lane!(path, lane, source)
        spec = LANES.fetch(lane)
        rows = index(source, lane)
        postings = rows.sum { |_, pairs| pairs.size }
        FileUtils.mkdir_p(File.dirname(path))
        FormTables.with_db(path) do |db|
          FormTables.create_meta(db)
          side = :"#{spec.table}_building"
          db.drop_table?(side)
          db.create_table(side) do
            String :key, null: false
            String :lemma, null: false
            String :pos
            Integer :count, null: false
          end
          db.transaction do
            rows.each_slice(FormTables::BATCH_SIZE) do |slice|
              db[side].multi_insert(slice.flat_map do |key, pairs|
                pairs.map { |(lemma, pos), count| { key: key, lemma: lemma, pos: pos, count: count } }
              end)
            end
          end
          if rows.empty? && db.table_exists?(spec.table) && !db[spec.table].empty?
            db.drop_table?(side)
            Store::BuilderWrite.empty_build!("form tables (#{lane})", reason: "#{File.basename(source)} yields no key")
          end
          db.transaction do
            db.drop_table?(spec.table)
            db.rename_table(side, spec.table)
            db.add_index(spec.table, :key, name: :"#{spec.table}_key")
            db[FormTables::META].where(lane: META_PREFIX + lane).delete
            db[FormTables::META].insert(lane: META_PREFIX + lane, identity: identity(source),
                                        source: File.basename(source), keys: rows.size, postings: postings,
                                        built_at: Time.now.utc.iso8601)
          end
        end
        { keys: rows.size, postings: postings }
      end
    end
  end
end
