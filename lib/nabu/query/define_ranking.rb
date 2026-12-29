# frozen_string_literal: true

require "yaml"
require_relative "../normalize"
require_relative "../errors"

module Nabu
  module Query
    # The order dictionary entries are presented in (architecture §11):
    # the declared ranking rule of config/define_ranking.yml applied to
    # the rows a define lookup matched. The file is the rule — this class
    # only implements its named keys (an unknown key, or a line without a
    # reason, is a load error) — so the standard dictionary leading, names
    # after common nouns, exact spellings before folded ones and a
    # supplement joining its main entry are all data, each line reasoned.
    #
    # Rows are the define lookup's row hashes (entry_row_id,
    # dictionary_slug, language, headword, headword_folded, entry_id,
    # key_raw, gloss, and license_class where the lookup read it). #rank groups them by dictionary and orders both
    # the dictionaries and each dictionary's entries.
    class DefineRanking
      DEFAULT_PATH = File.expand_path("../../../config/define_ranking.yml", __dir__)

      # const: the rule file's key vocabulary — the named keys this class
      # implements, not a corpus claim.
      DICTIONARY_KEYS = %w[common_nouns_first declared_order open_licence_first best_match_first language
                           slug].freeze
      # const: the licence classes the open_licence_first key puts behind
      # the rest — a dictionary a reader may not reuse freely.
      RESTRICTED_REUSE_CLASSES = %w[nc research_private restricted].freeze
      ENTRY_KEYS = %w[common_nouns_first best_match_first most_descendants_first_on_reconstructions
                      upstream_order].freeze
      # const: the row fields a marker may test — the define row's shape.
      MARKER_FIELDS = %w[entry_id headword key_raw gloss].freeze

      # One dictionary's share of a lookup: +rows+ are its main entries in
      # rank order, +supplements+ maps a main row's entry_row_id to the
      # supplement rows joined to it.
      Group = Data.define(:dictionary_slug, :language, :rows, :supplements)

      # A name / supplement marker: +dictionary+ is a slug or "*".
      Marker = Data.define(:dictionary, :field, :pattern)

      attr_reader :homograph_cap

      def self.load(path = DEFAULT_PATH)
        new(YAML.safe_load_file(path) || {})
      end

      # The project's own rule file, loaded once per process.
      def self.default
        @default ||= load
      end

      # How closely +headword+ spells +term+: 0 exactly, 1 up to letter
      # case, 2 up to case and diacritics, 3 reached only by the shelf's
      # wider fold (final sigma, v/u, script folds).
      def self.match_grade(term, headword)
        typed = Nabu::Normalize.nfc(term.to_s.strip)
        held = Nabu::Normalize.nfc(headword.to_s)
        return 0 if held == typed
        return 1 if held.downcase == typed.downcase
        return 2 if bare(held) == bare(typed)

        3
      end

      def self.bare(text) = text.unicode_normalize(:nfd).gsub(/\p{M}/, "").downcase

      def initialize(data)
        @dictionary_order = keys!(data, "dictionary_order", DICTIONARY_KEYS)
        @entry_order = keys!(data, "entry_order", ENTRY_KEYS)
        @homograph_cap = Integer(data.fetch("homograph_cap"))
        @positions = languages!(data.fetch("languages", {}) || {})
        @names = markers!(data, "names")
        @supplements = markers!(data, "supplements")
        @sense_shelves = sense_shelves!(data)
      end

      # True when +slug+ is a sense bank (the sense_shelves section): every
      # entry of it is one sense of its headword.
      def sense_shelf?(slug) = @sense_shelves.include?(slug.to_s)

      # The declared order of dictionaries for +language+ ([] when none).
      def declared(language) = @positions.fetch(language.to_s, {}).sort_by { |_, pos| pos }.map(&:first)

      def languages = @positions.keys

      def name?(row) = marked?(@names, row)

      def supplement?(row) = marked?(@supplements, row)

      # Group +rows+ by dictionary and rank: the groups in dictionary
      # order, each group's main rows in entry order, supplements joined.
      # +term+ is the headword as typed (asterisk stripped); +descendants+
      # maps entry_row_id to its recorded descendant count; +spelled+ maps
      # an entry_row_id to the spelling it is graded against instead of
      # +term+ — the key that reached it in another script (Query::Define's
      # script keys: the ISO 15919 form of a Tamil-script query).
      def rank(rows, term:, descendants: {}, spelled: {})
        grades = rows.to_h do |row|
          id = row.fetch(:entry_row_id)
          [id, self.class.match_grade(spelled.fetch(id, term), row.fetch(:headword))]
        end
        groups = rows.group_by { |row| row.fetch(:dictionary_slug) }.map do |slug, members|
          build_group(slug, members, grades, descendants)
        end
        groups.sort_by { |group| dictionary_key(group, grades) }
      end

      # The best row to gloss a lemma by: the first main entry (never a
      # supplement, a common noun before a name) carrying a gloss, in
      # rank order; nil when no row carries one.
      def gloss_row(rows, term:)
        rank(rows, term: term).each do |group|
          row = group.rows.find { |r| r[:gloss] && !r[:gloss].to_s.strip.empty? }
          return row if row
        end
        nil
      end

      private

      def build_group(slug, members, grades, descendants)
        supplements, mains = members.partition { |row| supplement?(row) }
        if mains.empty?
          mains = supplements
          supplements = []
        end
        mains = mains.sort_by { |row| entry_key(row, grades, descendants) }
        joined = Hash.new { |hash, key| hash[key] = [] }
        supplements.sort_by { |row| row.fetch(:entry_row_id) }.each do |supplement|
          main = mains.find { |row| row.fetch(:headword) == supplement.fetch(:headword) } || mains.first
          joined[main.fetch(:entry_row_id)] << supplement
        end
        Group.new(dictionary_slug: slug, language: members.first.fetch(:language), rows: mains,
                  supplements: joined.to_h)
      end

      def dictionary_key(group, grades)
        @dictionary_order.map do |key|
          case key
          when "common_nouns_first" then group.rows.all? { |row| name?(row) } ? 1 : 0
          when "declared_order"
            position = @positions.fetch(group.language.to_s, {})[group.dictionary_slug]
            position ? [0, position] : [1, 0]
          when "open_licence_first"
            RESTRICTED_REUSE_CLASSES.include?(group.rows.first[:license_class].to_s) ? 1 : 0
          when "best_match_first" then group.rows.map { |row| grades.fetch(row.fetch(:entry_row_id)) }.min
          when "language" then group.language.to_s
          when "slug" then group.dictionary_slug
          end
        end
      end

      def entry_key(row, grades, descendants)
        id = row.fetch(:entry_row_id)
        @entry_order.map do |key|
          case key
          when "common_nouns_first" then name?(row) ? 1 : 0
          when "best_match_first" then grades.fetch(id)
          when "most_descendants_first_on_reconstructions"
            row.fetch(:language).to_s.end_with?("-pro") ? -descendants.fetch(id, 0) : 0
          when "upstream_order" then id
          end
        end
      end

      def marked?(markers, row)
        slug = row.fetch(:dictionary_slug)
        markers.any? do |marker|
          ["*", slug].include?(marker.dictionary) &&
            marker.pattern.match?(row[marker.field.to_sym].to_s)
        end
      end

      # -- validation: the file is the rule, so it must be whole -------------

      def keys!(data, section, allowed)
        Array(data.fetch(section)).map do |line|
          key = line.fetch("key").to_s
          unless allowed.include?(key)
            raise Nabu::Error,
                  "define ranking: #{section} key #{key.inspect} is not implemented"
          end

          reason!(line, "#{section} #{key}")
          key
        end
      end

      def languages!(data)
        data.to_h do |language, lines|
          positions = Array(lines).each_with_index.to_h do |line, index|
            reason!(line, "languages #{language} #{line['slug']}")
            [line.fetch("slug").to_s, index]
          end
          [language.to_s, positions]
        end
      end

      def markers!(data, section)
        Array(data.fetch(section, [])).map do |line|
          field = line.fetch("field").to_s
          unless MARKER_FIELDS.include?(field)
            raise Nabu::Error,
                  "define ranking: #{section} field #{field.inspect} is not readable"
          end

          reason!(line, "#{section} #{line['dictionary']} #{field}")
          Marker.new(dictionary: line.fetch("dictionary").to_s, field: field,
                     pattern: Regexp.new(line.fetch("pattern")))
        end
      end

      def sense_shelves!(data)
        Array(data.fetch("sense_shelves", [])).to_set do |line|
          reason!(line, "sense_shelves #{line['dictionary']}")
          line.fetch("dictionary").to_s
        end
      end

      def reason!(line, label)
        return unless line["reason"].to_s.strip.empty?

        raise Nabu::Error, "define ranking: #{label} carries no reason"
      end
    end
  end
end
