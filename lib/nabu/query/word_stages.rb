# frozen_string_literal: true

require_relative "../model/dictionary_entry"
require_relative "gloss_mend"

module Nabu
  module Query
    # One word through the dictionaries of its stages: Old English *cyning*
    # joined to Middle English *king* (and on to the early modern
    # dictionaries), each stage's entries named by urn. The join reads only
    # what the shelf already holds, precompiled at parse time in the
    # dictionary_reflexes table (no new table, no scan):
    #
    # - an entry's own ETYMON row with relation "inherited" (Middle English
    #   *king* states it is inherited from Old English *cyning*) — read
    #   forward from the later entry (an EARLIER stage) and backward, through
    #   the (language, word_folded) index, from the earlier word (a LATER
    #   stage);
    # - an entry's DESCENDANT rows (relation NULL, not flagged borrowed — Old
    #   English *cyning* lists Middle English *king*, English *king*) — read
    #   forward (LATER) and backward through the same index (EARLIER).
    #
    # Only attested stages join: a reconstruction (-pro) is the etymon line's
    # and `etym`'s business, never a stage. With the lect registry present
    # (canonical/nabu-lects) an edge joins only along the registry's line of
    # descent — the later word's language must descend from the earlier's by
    # `parent:` edges (enm → ang, en → enm, gmh → goh) — so a sibling or a
    # language the registry does not place is never offered as a stage.
    # Without the registry the stated relation alone decides.
    #
    # The walk runs from the matched entries (hop 0) up to MAX_HOPS rounds,
    # each round continuing only from words the shelf holds an entry for;
    # a (language, word) is entered once, and a hop never reverses the
    # direction it was reached in (earlier-of-later is a sibling, not a
    # stage). Each round is three indexed reads: the reflex rows naming the
    # frontier's words, the frontier entries' own reflex rows, and one
    # resolution of the new words to held entries.
    class WordStages
      # One joined entry: the stage dictionary's entry (+urn+ … +gloss+),
      # the edge that reached it (+basis+ "inherited" — an etymology's own
      # statement — or "descendant" — a descendant list) and the word it
      # was reached from (+from_language+, +from_word+); +word+ is the stage word
      # the edge names (folded), which the entry spells as +headword+.
      Entry = Data.define(:urn, :headword, :language, :dictionary_slug, :dictionary_title, :license_class,
                          :gloss, :word, :basis, :from_language, :from_word)

      # One stage: its language, :earlier or :later than the matched word,
      # the entries shown (at most +per_language+) and how many more the
      # shelf holds (+more+; +per_language+ nil shows all), with the stage's held words (+words+) for the
      # follow-up lookup.
      Stage = Data.define(:language, :direction, :entries, :more, :words)

      # const: a walk bound, not a census — Old → Middle → early modern →
      # modern is three hops, and the descendant lists already name the
      # later stages of a word directly.
      MAX_HOPS = 3
      # const: the card-length bound per stage language (the early modern
      # shelf holds one word in dozens of glossaries).
      PER_LANGUAGE = 3

      RECONSTRUCTED = /[-:]pro\z/
      INHERITED = "inherited"

      def initialize(catalog:, lects: :auto, per_language: PER_LANGUAGE, exclude_license: [])
        @catalog = catalog
        @lects = lects
        @per_language = per_language
        @exclude_license = Array(exclude_license)
        @ancestors = {}
      end

      # The stages of the words the entries +urns+ carry, earlier stages
      # first (nearest first), then later ones; [] when nothing joins.
      def for_urns(urns)
        urns = Array(urns).uniq
        return [] if urns.empty? || !@catalog.table_exists?(:dictionary_reflexes)

        starts = start_rows(urns)
        return [] if starts.empty?

        walk(starts, Set.new(urns))
      end

      private

      def walk(starts, start_urns)
        seen = Set.new(starts.map { |row| key(row) })
        frontier = starts.map { |row| { id: row[:id], key: key(row), direction: nil } }
        joined = []
        MAX_HOPS.times do
          break if frontier.empty?

          candidates = edges(frontier).select { |cand| seen.add?(cand[:key]) }
          break if candidates.empty?

          held = resolve(candidates, start_urns)
          joined.concat(held)
          frontier = held.map { |hit| { id: hit[:id], key: hit[:key], direction: hit[:cand][:direction] } }
        end
        stages(joined)
      end

      def key(row) = [row[:language], row[:headword_folded]]

      def start_rows(urns)
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .where(Sequel[:dictionary_entries][:urn] => urns)
          .select(Sequel[:dictionary_entries][:id], Sequel[:dictionaries][:language],
                  Sequel[:dictionary_entries][:headword_folded])
          .all
          .reject { |row| row[:language].nil? || row[:headword_folded].nil? }
      end

      # Every candidate (language, word) one edge away from the frontier,
      # in priority order: stated etymologies before descendant lists,
      # each in stored order.
      def edges(frontier)
        by_key = frontier.group_by { |node| node[:key] }
        by_id = frontier.to_h { |node| [node[:id], node] }
        cands = backward(by_key) + forward(by_id)
        cands.select { |cand| admissible?(cand) }
             .sort_by.with_index { |cand, index| [cand[:basis] == INHERITED ? 0 : 1, index] }
      end

      # Rows elsewhere on the shelf that NAME a frontier word: an inherited
      # etymon (the owner is later) or a descendant (the owner is earlier).
      def backward(by_key)
        words = by_key.keys.group_by(&:first).transform_values { |keys| keys.map(&:last) }
        condition = Sequel.|(*words.map do |language, folded|
          Sequel.&({ Sequel[:dictionary_reflexes][:language] => language },
                   { Sequel[:dictionary_reflexes][:word_folded] => folded })
        end)
        @catalog[:dictionary_reflexes]
          .join(:dictionary_entries, id: Sequel[:dictionary_reflexes][:dictionary_entry_id])
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .where(condition)
          .where(Sequel[:dictionary_entries][:withdrawn] => false)
          .select(Sequel[:dictionary_reflexes][:relation], Sequel[:dictionary_reflexes][:borrowed],
                  Sequel[:dictionary_reflexes][:language].as(:named_language),
                  Sequel[:dictionary_reflexes][:word_folded].as(:named_word), Sequel[:dictionary_reflexes][:seq],
                  Sequel[:dictionaries][:language], Sequel[:dictionary_entries][:headword_folded])
          .all
          .sort_by { |row| row[:seq] }
          .filter_map do |row|
            direction = edge_direction(row, owner_named: false) or next
            from = by_key[[row[:named_language], row[:named_word]]]&.first or next
            candidate(key(row), direction, row, from)
          end
      end

      # The frontier entries' OWN rows: an inherited etymon (earlier) or a
      # descendant (later).
      def forward(by_id)
        return [] if by_id.empty?

        @catalog[:dictionary_reflexes]
          .where(dictionary_entry_id: by_id.keys)
          .select(:dictionary_entry_id, :seq, :relation, :borrowed, :language, :word_folded)
          .all
          .sort_by { |row| [row[:dictionary_entry_id], row[:seq]] }
          .filter_map do |row|
            direction = edge_direction(row, owner_named: true) or next
            next if row[:language].nil? || row[:word_folded].nil?

            candidate([row[:language], row[:word_folded]], direction, row, by_id.fetch(row[:dictionary_entry_id]))
          end
      end

      # The direction of the OTHER end of a reflex row, seen from the end
      # the walk stands on. +owner_named+: the walk stands on the row's
      # owning entry (forward); otherwise on the word the row names.
      def edge_direction(row, owner_named:)
        if row[:relation] == INHERITED
          owner_named ? :earlier : :later
        elsif row[:relation].nil? && row[:borrowed] != true
          owner_named ? :later : :earlier
        end
      end

      def candidate(cand_key, direction, row, from)
        { key: cand_key, direction: direction, basis: row[:relation] == INHERITED ? INHERITED : "descendant",
          from: from[:key], composed: compose(from[:direction], direction) }
      end

      # A hop keeps the direction it was reached in: later-of-later is
      # later, earlier-of-later is a sibling (dropped).
      def compose(reached, step)
        return step if reached.nil? || reached == step

        nil
      end

      def admissible?(cand)
        return false unless cand[:composed]

        cand[:direction] = cand[:composed]
        language = cand[:key].first
        from_language = cand[:from].first
        return false if language == from_language || reconstructed?(language)

        lineage?(language, from_language, cand[:direction])
      end

      def reconstructed?(language)
        language.match?(RECONSTRUCTED) || registry&.reconstructed?(language) || false
      end

      # Along the registry's line of descent: the later language descends
      # from the earlier one. No registry: the stated relation stands.
      def lineage?(language, from_language, direction)
        return true unless registry

        later, earlier = direction == :later ? [language, from_language] : [from_language, language]
        ancestors(later).include?(earlier)
      end

      def ancestors(code)
        @ancestors[code] ||= begin
          chain = Set.new
          current = code
          while (current = registry.parent_of(current)) && chain.add?(current)
          end
          chain
        end
      end

      def registry
        return @lects unless @lects == :auto

        @lects = Nabu::Lects.load_default(overlay: {})
      end

      # The candidates' held entries, candidate order then dictionary order.
      def resolve(candidates, start_urns)
        dataset = @catalog[:dictionary_entries]
                  .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
                  .join(:sources, id: Sequel[:dictionaries][:source_id])
                  .where(Sequel[:dictionary_entries][:headword_folded] => candidates.map { |c| c[:key].last }.uniq,
                         Sequel[:dictionaries][:language] => candidates.map { |c| c[:key].first }.uniq,
                         Sequel[:dictionary_entries][:withdrawn] => false)
        dataset = dataset.exclude(Sequel[:sources][:license_class] => @exclude_license) unless @exclude_license.empty?
        rows = dataset.select(Sequel[:dictionary_entries][:id], Sequel[:dictionary_entries][:urn],
                              Sequel[:dictionary_entries][:headword], Sequel[:dictionary_entries][:headword_folded],
                              Sequel[:dictionary_entries][:gloss], Sequel[:dictionary_entries][:entry_id],
                              Sequel[:dictionaries][:slug], Sequel[:dictionaries][:title],
                              Sequel[:dictionaries][:language], Sequel[:sources][:license_class])
                      .all
                      .reject { |row| start_urns.include?(row[:urn]) }
        # A gloss cut inside its entry's leading note reads as define shows it (GlossMend).
        rows = GlossMend.rows(@catalog, rows, id_key: :id).group_by { |row| key(row) }
        candidates.flat_map do |cand|
          Array(rows[cand[:key]]).sort_by { |row| [row[:slug], row[:entry_id]] }
                                 .map { |row| { id: row[:id], key: cand[:key], cand: cand, row: row } }
        end
      end

      def stages(joined)
        found = joined.group_by { |hit| hit[:key].first }.map do |language, hits|
          entries = hits.map { |hit| entry(hit) }
          shown = @per_language ? entries.first(@per_language) : entries
          Stage.new(language: language, direction: hits.first[:cand][:direction],
                    entries: shown, more: entries.size - shown.size,
                    words: hits.map { |hit| hit[:key].last }.uniq)
        end
        found.sort_by.with_index { |stage, index| [stage.direction == :earlier ? 0 : 1, index] }
      end

      def entry(hit)
        row = hit[:row]
        cand = hit[:cand]
        Entry.new(urn: row[:urn], headword: row[:headword], language: row[:language], dictionary_slug: row[:slug],
                  dictionary_title: row[:title], license_class: row[:license_class], gloss: row[:gloss],
                  word: cand[:key].last, basis: cand[:basis], from_language: cand[:from].first,
                  from_word: cand[:from].last)
      end
    end
  end
end
