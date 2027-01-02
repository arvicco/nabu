# frozen_string_literal: true

require "csv"
require "fileutils"
require "time"

require_relative "../normalize"
require_relative "../store"
require_relative "form_tables"

module Nabu
  module Query
    # The part of Query::PublishedFormLemma that shapes a lane's rows: the
    # lanes' columns, the fold of each form, the word class of each tag,
    # and the build that writes the rows. It lives in a file of its own so
    # that a lane's identity digests this code (PublishedFormLemma::CODE)
    # and not the reader's — an edit to the lookups or the lane choice in
    # published_form_lemma.rb shapes no row and stales no lane.
    module PublishedFormLemma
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

      module_function

      def fold(text, lane) = Nabu::Normalize.search_form(text.to_s, language: lane)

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
