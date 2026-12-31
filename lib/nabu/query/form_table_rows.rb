# frozen_string_literal: true

require "fileutils"
require "json"
require "time"

require_relative "../store"
require_relative "../normalize"
require_relative "../form_lemma"
require_relative "../verb_lemma"
require_relative "../lila"
require_relative "../ligre"

module Nabu
  module Query
    # The part of Query::FormTables that shapes a lane's rows: the parse of
    # each canonical file through its resolver's own index, the table
    # layout, the row each entry becomes, and the build that writes them.
    # It lives in a file of its own so that a lane's identity digests this
    # code (FormTables::SHARED_CODE) and not the reader's — an edit to the
    # lookups, the hints or the build driver in form_tables.rb shapes no
    # row and stales no lane.
    module FormTables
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

      # const: a write-batch size (statement bound), not a corpus claim
      BATCH_SIZE = 5_000

      module_function

      # Parse the source once, write the lane into a side table, then swap
      # it in with its meta row in one transaction — a reader sees the old
      # lane or the new one, never a half-written table.
      def build_lane!(path, lane, source)
        live = identity(source, lane: lane)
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
