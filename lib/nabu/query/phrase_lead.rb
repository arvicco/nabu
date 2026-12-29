# frozen_string_literal: true

require_relative "deadline"

module Nabu
  module Query
    # The phrase lead of a page too common to rank (Query::Search).
    #
    # A query of words each too common to rank ("in principio erat verbum":
    # in, erat, principio — tens of thousands of postings or more) is served
    # as a corpus-wide sample: every passage holding the four words anywhere
    # is as likely as any other, and the opening of John is one hit among
    # tens of thousands. The words AS A PHRASE are selective even so (2,244
    # passages of the live library hold "in principio erat verbum" in that
    # order, found in 0.04 s). So before the sample is drawn, a query of two
    # or more plain words reads the passages that hold it as one phrase;
    # when they are few enough to rank (PHRASE_RANK_CAP), they are ranked
    # exactly as a ranked page is (bm25, then the caller's precedence rule:
    # the earliest-composed holder first), they lead the page, and the
    # sample fills what is left. The pass runs inside PHRASE_BUDGET seconds
    # (Query::Deadline); a pass out of time leaves the page the sample it
    # always was. The note says which of these happened, with the count.
    module PhraseLead
      # const: seconds the phrase pass may take — a speed choice inside the
      # reader's 3 s budget (measured 2026-12-28 on the live library: the
      # Latin and Greek openings of John 0.1–0.3 s; "in the beginning was the
      # word", 825 holders among six common English words, 2.75 s — cut)
      PHRASE_BUDGET = 1.5
      # const: holders of the phrase ranked at most — above it the phrase is
      # itself too common to rank (bm25 over "of the": 15 s), and the page
      # stays a sample (a read bound, the ranked page's HOLDER_CAP scale)
      PHRASE_RANK_CAP = 5_000
      # A plain word query: letters, marks, digits and spaces only (no FTS
      # syntax — quotes, stars, operators keep the reader's own request),
      # the apostrophe inside a word among the letters: Wylie writes the
      # a-chung with it ("'di skad bdag gis thos pa"), and a phrase keeps it
      # as the index reads it.
      PLAIN = /\A[\p{L}\p{M}\p{N}\s'’་༌།]+\z/
      # What parts the words: white space, and in Tibetan script the tsheg
      # between syllables (with its non-breaking twin and the shad that
      # closes a clause) — the script writes no spaces, and the index reads
      # each syllable as a word.
      BREAK = /[\s་༌།]+/

      # The number of leading hits of the last #run that hold the query as
      # one phrase (0 when none does); nil when no phrase pass led the page
      # (a ranked page, one word, FTS syntax, a pass too common or cut).
      attr_reader :phrase_lead
      attr_writer :phrase_budget, :phrase_rank_cap

      def phrase_budget = @phrase_budget || PHRASE_BUDGET

      def phrase_rank_cap = @phrase_rank_cap || PHRASE_RANK_CAP

      private

      # The folded variants as FTS phrases, or [] when the query is not two
      # or more plain words in every fold (Tibetan syllables parted by the tsheg count as words).
      def phrase_variants(variants)
        return [] unless variants.all? { |variant| variant.match?(PLAIN) && phrase_words(variant).size >= 2 }

        variants.map { |variant| %("#{phrase_words(variant).join(' ')}") }.uniq
      end

      def phrase_words(variant) = variant.split(BREAK).reject(&:empty?)

      # The ranked holders of the phrase under +filters+ ([] when none),
      # or nil when the pass does not lead the page; sets the clause the
      # note carries (#phrase_clause).
      def phrase_lead_rows(variants, filters, limit:, reach:, walk_ceiling:)
        phrases = phrase_variants(variants)
        return nil if phrases.empty?

        Deadline.new(phrase_budget).guard(@fulltext, @catalog) do
          ids = match_ids(phrases, index_match_filter(filters), limit: phrase_rank_cap + 1)
          if ids.size > phrase_rank_cap
            @phrase_clause = "more than #{holders(phrase_rank_cap)} these words as one phrase — too many to rank"
            next nil
          end

          held = visible_ids(ids, filters)
          @phrase_ids = { phrases: phrases, read: ids.size, held: held }
          if held.empty?
            @phrase_clause = "no passage holds these words as one phrase"
            next []
          end

          @phrase_held = held.size
          @phrase_clause = "#{holders(held.size)} these words as one phrase: they lead, ranked"
          if rowid_is_passage_id?
            ranked_holders(phrases, held, filters, limit * reach)
          else
            folded_page(phrases, filters, limit: limit, urn: nil, ubiquity_threshold: Float::INFINITY,
                                          walk_ceiling: walk_ceiling, reach: reach)
          end
        end
      rescue Deadline::Expired
        @phrase_clause = "the phrase pass was cut at its time budget"
        nil
      end

      # The page of a sampled query with its phrase holders first: +lead+
      # (ranked holders, or nil) before the sample the block draws — for
      # the rest of the page only, the holders left out of it — and only
      # when the holders do not fill the page.
      def phrase_led_page(lead, limit:)
        @phrase_lead = lead&.size
        @rank_note = nil # the holders' own ranked read leaves no note: the sample's, or the skip note, stands
        @incomplete_hint = nil
        drawn = lead.nil? || lead.size < limit
        held = lead.to_a.to_h { |row| [row.fetch(:passage_id), true] }
        sample = drawn ? yield(limit - held.size, held) : []
        @rank_note = if drawn
                       [@rank_note || Search::RANK_SKIP_NOTE, @phrase_clause].join("; ")
                     else
                       # the holders fill the page: no sampled hit is shown
                       "words too common to rank one by one; #{holders(@phrase_held)} them as one " \
                         "phrase: those are ranked"
                     end
        return sample if lead.nil? || lead.empty?

        lead + sample.reject { |row| held[row.fetch(:passage_id)] }
      end

      # The first +count+ of +ids+ (the holders the filters keep — the tier
      # among them) in the index's bm25 order for +phrases+, as catalog
      # rows. Only the holders are scored: the phrase's rows outside the
      # tier (on the live library 816 of the 825 holders of "in the
      # beginning was the word" are printed books) are never ranked. The
      # MATCH carries the index's own filters (language, source) as well,
      # so the phrase is not read in sources the page leaves out ("de bzhin
      # gshegs pa" in one source: 0.60 s without them, 0.17 s with).
      def ranked_holders(phrases, ids, filters, count)
        match = match_expression(phrases)
        index_match = index_match_filter(filters)
        match = "(#{match}) AND #{index_match}" if index_match
        order = @fulltext[Store::Indexer::TABLE]
                .where(Sequel.lit("passages_fts MATCH ?", match))
                .where(Sequel.lit("+rowid IN ?", ids))
                .order(Sequel.lit(Search::RANK_SQL))
                .limit(count)
                .select_map(Sequel.lit("rowid"))
        rows = catalog_rows(order, **catalog_side_filters(filters)).to_h { |row| [row.fetch(:passage_id), row] }
        order.filter_map { |id| rows[id] }
      end

      # The holders the last phrase pass read, as #phrase_match_ids gives
      # them for +variants+ under +cap+ — or :unread when the pass read
      # another MATCH or none (the precedence rule's reach asks for the
      # very ids the pass has: not read a third time).
      def phrase_ids_read(variants, cap)
        read = @phrase_ids
        return :unread unless read && read.fetch(:phrases) == variants

        read.fetch(:read) > cap ? nil : read.fetch(:held)
      end

      # +ids+ that pass the catalog-side filters (the tier, license, dates…).
      def visible_ids(ids, filters)
        filters = catalog_side_filters(filters)
        return ids unless filters_active?(filters)

        ids.each_slice(Search::ID_SLICE).flat_map do |slice|
          id_probe(slice, **filters).select_map(Sequel[:passages][:id])
        end
      end

      def holders(count)
        "#{count.to_s.reverse.scan(/\d{1,3}/).join(',').reverse} #{count == 1 ? 'passage holds' : 'passages hold'}"
      end
    end
  end
end
