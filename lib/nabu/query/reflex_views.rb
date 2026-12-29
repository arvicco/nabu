# frozen_string_literal: true

require_relative "mimation"
require_relative "../store/indexer"
require_relative "../store/reflex_descent"
require_relative "../store/lemma_frequencies"

module Nabu
  module Query
    # The reconstruction crosswalk's read side (P14-1, architecture §12),
    # shared by Define (reflex display on reconstruction entries) and Etym
    # (cognate lists): fetch an entry's stored reflex edges and resolve
    # attestation counts against the fulltext lemma index AT QUERY TIME —
    # nothing resolved is ever stored (the §10/§11 stance).
    #
    # +attested_count+ is the number of GOLD-lemma passages whose folded
    # lemma equals the reflex's word_folded — or, failing that, its
    # roman_folded (the script bridge: Gothic 𐌲𐌿𐌸 counts via "guþ").
    # nil means "not in this catalog / not countable" — an honest absence,
    # never a zero claim (no fulltext handle, display-only language, or the
    # lemma simply is not attested here).
    #
    # +silver_count+ (P26-0) counts the SILVER (automatic-lemmatization)
    # rows of the same folded lemma, beside — never inside — the gold
    # count: attested_count keeps the meaning it has always had, and every
    # renderer labels the silver number explicitly ("(+340 silver)",
    # "silver 340"), never a bare figure a reader could take for gold. nil
    # is the same honest absence. A lemma index built before the tier
    # column reads all-gold (only gold sources existed then — the
    # borrowed_column? pre-migration precedent).
    #
    # +equivalence_count+ (P34-3) counts the EQUIVALENCE rows — Latin keys
    # minted from scholar-curated Classical-Latin equivalents on non-Latin
    # passages (CEIPoM) — under the same never-summed, always-labeled,
    # nil-honest contract as silver. It is curated, but it is not
    # attestation in the key's language: renderers say "equivalence",
    # never "automatic" and never a bare number.
    #
    # +borrowed+ (P17-3) is the stored per-edge loan flag: true (the
    # upstream node carried the marker — renderers label "(loan)"), false
    # (parsed unflagged), or nil (the row predates the migration-010
    # flag-aware reparse — unknown, never a claimed false).
    class ReflexViews
      # +uncertain+ (P76 U-6) mirrors +borrowed+: the kaikki doubt tag,
      # true/false from the flag-aware parser, nil pre-migration-029 —
      # renderers append " (uncertain)", the WOLD idiom.
      # +relation+ is the row's typed edge where the source states one
      # ("cognate" — Lewis & Short's cognate chains); nil for a plain
      # descendants or class-member row, and on a catalog before the column.
      # +counted_form+ is the spelling the counts were found under (the
      # word, or its romanization — Gothic 𐍆𐌰𐌳𐌰𐍂 counts as "fadar"), the
      # lemma a search for those passages has to ask; nil when uncounted.
      View = Data.define(:lang_code, :language, :word, :roman, :attested_count, :borrowed,
                         :uncertain, :silver_count, :equivalence_count, :relation, :counted_form) do
        def initialize(silver_count: nil, equivalence_count: nil, uncertain: nil, relation: nil, counted_form: nil, **)
          super
        end
      end

      def initialize(catalog:, fulltext: nil)
        @catalog = catalog
        @fulltext = fulltext
      end

      def available?
        @available = @catalog.table_exists?(:dictionary_reflexes) if @available.nil?
        @available
      end

      # The entry's reflexes in stored (depth-first) order, counts resolved.
      # On a catalog predating migration 010 the borrowed column is absent
      # and every flag reads nil — the same honest unknown as an unreparsed
      # row (a READ surface can never migrate; the pre-006 precedent).
      def for_entry(entry_row_id)
        return [] unless available?

        columns = %i[lang_code language word roman word_folded roman_folded]
        columns << :borrowed if borrowed_column?
        columns << :uncertain if uncertain_column?
        columns << :relation if Store::ReflexDescent.relation_column?(@catalog)
        # An entry's own etymon rows (migration 046's UP edges) are no
        # cognates of it — Store::ReflexDescent.
        descent = Store::ReflexDescent.scope(@catalog[:dictionary_reflexes], catalog: @catalog)
        rows = descent.where(dictionary_entry_id: entry_row_id)
                      .order(:seq)
                      .select(*columns)
                      .all
        counts = attestation_counts(rows)
        dedupe(rows).map do |row|
          by_word = counts[[row.fetch(:language), row.fetch(:word_folded)]]
          by_roman = counts[[row.fetch(:language), row.fetch(:roman_folded)]] unless by_word
          other, by_other = other_spelling(row, counts) unless by_word || by_roman
          tiers = by_word || by_roman || by_other || {}
          View.new(
            lang_code: row.fetch(:lang_code), language: row.fetch(:language),
            word: row.fetch(:word), roman: row.fetch(:roman),
            attested_count: tiers[Store::Indexer::GOLD_TIER],
            silver_count: tiers["silver"],
            equivalence_count: tiers[Store::Indexer::EQUIVALENCE_TIER],
            borrowed: row[:borrowed], uncertain: row[:uncertain], relation: row[:relation],
            counted_form: if by_word then row.fetch(:word)
                          elsif by_roman&.any? then row.fetch(:roman)
                          elsif by_other then other
                          end
          )
        end
      end

      # One word can descend from a root through several subtrees of the
      # upstream descendants data — each mints its own crosswalk row (honest
      # provenance), but the DISPLAY groups them (owner defect 2026-07-13:
      # prīmus ×3 under *per-). First occurrence keeps stored order; the
      # loan flag merges by the closure's rule (true > false > nil).
      def dedupe(rows)
        rows.group_by { |row| [row.fetch(:language), row.fetch(:word), row.fetch(:roman)] }
            .values
            .map do |group|
              merged = group.first.dup
              unless group.size == 1
                merged[:borrowed] = group.map { |r| r[:borrowed] }.compact.max_by { |f| f ? 1 : 0 }
                merged[:uncertain] = group.map { |r| r[:uncertain] }.compact.max_by { |f| f ? 1 : 0 }
              end
              merged
            end
      end

      def borrowed_column?
        return @borrowed_column unless @borrowed_column.nil?

        @borrowed_column = available? && @catalog[:dictionary_reflexes].columns.include?(:borrowed)
      end

      def uncertain_column?
        return @uncertain_column unless @uncertain_column.nil?

        @uncertain_column = available? && @catalog[:dictionary_reflexes].columns.include?(:uncertain)
      end

      private

      # One grouped count query per distinct language among the rows, split
      # by tier (P26-0): out[[language, folded]] = { "gold" => n, "silver" =>
      # m } — a tier with no rows stays ABSENT (honest nil downstream, never
      # a zero claim). Display-only rows (language nil) and unfolded forms
      # never join.
      def attestation_counts(rows)
        return {} unless lemma_index?

        wanted = rows.group_by { |row| row.fetch(:language) }.each_with_object({}) do |(language, group), map|
          next if language.nil?

          folded = group.flat_map { |row| [row.fetch(:word_folded), row.fetch(:roman_folded)] }.compact
                        .flat_map { |form| Mimation.variants(form, language: language) }.uniq
          map[language] = folded unless folded.empty?
        end
        return census_counts(wanted) if frequencies?

        wanted.each_with_object({}) { |(language, folded), out| count_tiers(language, folded, out) }
      end

      # The census read for every language at once (one statement where
      # each language took one: 54 for the Slavic etymon of bogъ): the
      # folded words of all languages under all the languages, each row
      # kept only for its own language's words.
      def census_counts(wanted)
        out = {}
        pairs = wanted.flat_map { |language, folded| folded.map { |word| [language, word] } }.to_set
        words = wanted.values.flatten.uniq
        words.each_slice(500) do |slice|
          @fulltext[Store::LemmaFrequencies::TABLE].where(language: wanted.keys, lemma_folded: slice)
                                                   .select(:language, :lemma_folded, :tier, :passage_count)
                                                   .each do |row|
            key = [row[:language], row[:lemma_folded]]
            (out[key] ||= {})[row[:tier]] = row[:passage_count] if pairs.include?(key)
          end
        end
        out
      end

      # An Akkadian reflex cited with mimation (kalbum) counts under the
      # lemma spelled without it (kalbu), and the reverse (Query::Mimation):
      # [the spelling counted, its tiers], or nil.
      def other_spelling(row, counts)
        language = row.fetch(:language)
        [row.fetch(:word_folded), row.fetch(:roman_folded)].compact.each do |form|
          Mimation.variants(form, language: language).drop(1).each do |other|
            tiers = counts[[language, other]]
            return [other, tiers] if tiers
          end
        end
        nil
      end

      def count_tiers(language, folded, out)
        # P42-1: read the precomputed lemma-frequency census when present — a
        # composite-index point lookup, not the per-language passage_lemmas
        # scan the planner used to pick (a full scan of the language's millions
        # of rows + a temp-b-tree GROUP BY, the measured etym 9.0s). The census
        # is always tiered, so it serves both the old branches; a fulltext
        # predating it falls through to the identical live passage_lemmas path.
        if frequencies?
          Store::LemmaFrequencies.language_tier_counts(@fulltext, language: language, folded: folded)
                                 .each { |lf, tiers| out[[language, lf]] = tiers }
          return
        end

        dataset = @fulltext[Store::Indexer::LEMMA_TABLE].where(language: language, lemma_folded: folded)
        if tier_column?
          dataset.group_and_count(:lemma_folded, :tier).each do |row|
            (out[[language, row.fetch(:lemma_folded)]] ||= {})[row.fetch(:tier)] = row.fetch(:count)
          end
        else
          # Pre-tier index: every row is a gold row (only gold sources
          # existed before the column) — the whole count IS attested_count.
          dataset.group_and_count(:lemma_folded).each do |row|
            out[[language, row.fetch(:lemma_folded)]] = { Store::Indexer::GOLD_TIER => row.fetch(:count) }
          end
        end
      end

      def tier_column?
        return @tier_column unless @tier_column.nil?

        @tier_column = @fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(:tier)
      end

      def lemma_index?
        !@fulltext.nil? && @fulltext.table_exists?(Store::Indexer::LEMMA_TABLE)
      end

      # Whether the P42-1 lemma-frequency census is present (memoized).
      def frequencies?
        return @frequencies unless @frequencies.nil?

        @frequencies = Store::LemmaFrequencies.available?(@fulltext)
      end
    end
  end
end
