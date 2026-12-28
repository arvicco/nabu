# frozen_string_literal: true

require_relative "../model/dictionary_entry"
require_relative "../store/reflex_descent"

module Nabu
  module Query
    # The reading surface of the reflex table's ETYMON rows (migration 047:
    # relation inherited / derived / borrowed / learned-borrowing — the
    # kaikki etymology templates). Such a row names the OWNING entry's own
    # ancestor or donor: an UP edge, which every descent walk skips
    # (Store::ReflexDescent). This walks them the other way — the entry's
    # stated etymology, then UP through the shelf:
    #
    # - hop 0: the entry's own etymon rows, in stored order (upstream states
    #   the chain nearest-first: *suka ← *śaukāˀ ← *ḱowk-eh₂).
    # - an etymon the shelf holds as exactly ONE live entry (dictionary
    #   language = the row's catalog language, headword_folded = its
    #   word_folded — the crosswalk's join keys) resolves to that entry's
    #   urn; a homograph-ambiguous or unheld etymon stays nil (the
    #   crossrefs unique-match rule — never a guessed link).
    # - hop n+1: every resolved entry's OWN etymon rows continue the chain
    #   (gmw-pro *hlaib ← gem-pro *hlaibaz ← whatever *hlaibaz states).
    #
    # Termination: a (language, folded word) already on the chain — the
    # start entry's own included — never repeats, an entry is entered once,
    # and the walk is capped at MAX_HOPS rounds / MAX_STEPS steps, so a
    # cyclic or runaway statement set always ends. One indexed query per
    # round for the rows (dictionary_entry_id) and one for the resolution
    # (headword_folded) — no scans.
    #
    # A catalog predating migration 047 has no relation column: every
    # ascent is [] (a READ surface never migrates — the ReflexDescent rule).
    class EtymonAscent
      # One step up. +hop+ is 0 for the entry's own statement, n for a row
      # stated by an entry the walk reached n resolutions up. +urn+ is the
      # etymon's own shelf entry when uniquely held, else nil.
      # +receiver_language+/+receiver_word+ name the word this step is the
      # etymon OF, as upstream states the chain: the entry itself for the
      # first row an entry states, the row before it for each later row
      # (nearest-first), so the chain is drawn edge by edge without a guess.
      # +stated_by+ is the urn of the entry whose row states the step (the
      # start entry for hop 0, the resolved etymon's entry above).
      Step = Data.define(:relation, :lang_code, :language, :word, :roman, :urn, :hop,
                         :receiver_language, :receiver_word, :stated_by) do
        def initialize(receiver_language: nil, receiver_word: nil, stated_by: nil, **) = super
      end

      # Termination guards for the climb (rounds of resolution, and the
      # steps one card can carry).
      # const: a walk bound, not a census — kaikki states each entry's
      # chain nearest-first already, so a climb past a few rounds only ever
      # re-reaches what is seen; the step cap keeps a pathological
      # statement set off the card.
      MAX_HOPS = 4
      # const: see MAX_HOPS — the card-length bound of the same walk.
      MAX_STEPS = 16

      def initialize(catalog:)
        @catalog = catalog
      end

      def available?
        return @available unless @available.nil?

        @available = Store::ReflexDescent.relation_column?(@catalog)
      end

      # Read the own etymon rows of a page of entries in one statement;
      # #for_entry then answers those ids from what is held.
      def prefetch(entry_ids)
        return unless available?

        @own = entry_ids.to_h { |id| [id, []] }
        etymon_rows(entry_ids).each { |row| @own[row[:dictionary_entry_id]] << row } unless entry_ids.empty?
      end

      def for_entry(entry_row_id)
        return [] unless available?

        own = @own&.key?(entry_row_id) ? @own[entry_row_id] : etymon_rows([entry_row_id])
        return [] if own.empty? # the common case: one indexed probe, done

        start = start_row(entry_row_id)
        seen = Set[[start[:language], start[:headword_folded]]]
        entered = Set[entry_row_id]
        frontier = [entry_row_id]
        stated_for = { entry_row_id => [start[:language], start[:headword]] }
        steps = []
        (0..MAX_HOPS).each do |hop|
          break if frontier.empty? || steps.size >= MAX_STEPS

          all = hop.zero? ? own : etymon_rows(frontier)
          receivers = receivers_of(all, stated_for)
          rows = all.select { |row| seen.add?(key(row)) }
          targets = resolve(rows)
          rows.each do |row|
            steps << step(row, urn: targets.dig(key(row), :urn), hop: hop, receiver: receivers[row])
          end
          stated_for = rows.each_with_object({}) do |row, out|
            target = targets[key(row)] or next
            out[target[:id]] ||= [row[:language], row[:word]]
          end
          frontier = targets.values.map { |target| target[:id] }.select { |id| entered.add?(id) }
        end
        steps.first(MAX_STEPS)
      end

      private

      def key(row) = [row[:language], row[:word_folded] || row[:word]]

      # The start entry's own dictionary language and headword (folded too):
      # seeds the seen set, so an etymon naming the entry itself never
      # re-enters, and names the first step's receiver.
      def start_row(entry_row_id)
        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .where(Sequel[:dictionary_entries][:id] => entry_row_id)
          .select(Sequel[:dictionaries][:language], Sequel[:dictionary_entries][:headword],
                  Sequel[:dictionary_entries][:headword_folded])
          .first || {}
      end

      # {row => [language, word]} (by identity): each row's receiver — the
      # stating entry's own word for its first row, the row before for the
      # rest (counted before the seen filter, so a dropped repeat still
      # names its successor's receiver).
      def receivers_of(rows, stated_for)
        rows.group_by { |row| row[:dictionary_entry_id] }.each_with_object({}.compare_by_identity) do |(id, own), out|
          previous = stated_for[id]
          own.each do |row|
            out[row] = previous
            previous = [row[:language], row[:word]]
          end
        end
      end

      # +entry_ids+' etymon rows: per entry in frontier order, each entry's
      # rows in stored order.
      def etymon_rows(entry_ids)
        order = entry_ids.each_with_index.to_h
        @catalog[:dictionary_reflexes]
          .join(:dictionary_entries, id: :dictionary_entry_id)
          .where(dictionary_entry_id: entry_ids, relation: Nabu::DictionaryReflex::ETYMON_RELATIONS)
          .select(:dictionary_entry_id, :seq, :relation, :lang_code, Sequel[:dictionary_reflexes][:language], :word,
                  :roman, :word_folded, Sequel[:dictionary_entries][:urn].as(:stated_by))
          .all
          .sort_by { |row| [order.fetch(row[:dictionary_entry_id]), row[:seq]] }
      end

      # {key => {id:, urn:}} for each row whose (language, word_folded) the
      # shelf holds as exactly one live entry.
      def resolve(rows)
        keyed = rows.select { |row| row[:language] && row[:word_folded] }
        return {} if keyed.empty?

        @catalog[:dictionary_entries]
          .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
          .where(Sequel[:dictionary_entries][:headword_folded] => keyed.map { |row| row[:word_folded] }.uniq,
                 Sequel[:dictionaries][:language] => keyed.map { |row| row[:language] }.uniq,
                 Sequel[:dictionary_entries][:withdrawn] => false)
          .select(Sequel[:dictionary_entries][:id], Sequel[:dictionary_entries][:urn],
                  Sequel[:dictionaries][:language], Sequel[:dictionary_entries][:headword_folded])
          .all
          .group_by { |entry| [entry[:language], entry[:headword_folded]] }
          .select { |_, entries| entries.size == 1 }
          .transform_values { |(entry)| { id: entry[:id], urn: entry[:urn] } }
      end

      def step(row, urn:, hop:, receiver: nil)
        Step.new(relation: row[:relation], lang_code: row[:lang_code], language: row[:language],
                 word: row[:word], roman: row[:roman], urn: urn, hop: hop,
                 receiver_language: receiver&.first, receiver_word: receiver&.last, stated_by: row[:stated_by])
      end
    end
  end
end
