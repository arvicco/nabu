# frozen_string_literal: true

module Nabu
  module Query
    # The fts5vocab document-frequency probe (P42-2) behind the search
    # ubiquitous-term guard: FTS5's `ORDER BY rank` computes bm25 for EVERY
    # row matching the query before LIMIT applies, so a term present in a
    # large fraction of the corpus (الله, και) costs millions of scores per
    # page. Whether a query is in that class is a one-seek question to the
    # index's own vocabulary — this class asks it.
    #
    # == How the vocabulary table is created (and why at query time)
    #
    # `fts5vocab` is a zero-storage virtual table that reads the fts5 index's
    # shadow tables live — it holds no data of its own, needs no reindex, and
    # works over contentful and contentless fts5 tables alike. Created in the
    # connection's TEMP schema (the three-argument form reaches main's
    # passages_fts from temp), it never writes the fulltext FILE's schema, so
    # it works on a READONLY handle too — the MCP server's posture (P8-1).
    # That is why creation happens lazily here, at query time, not in the
    # indexer: there is nothing to persist, and a pre-P42 index probes
    # exactly as well as a fresh one. TEMP tables are PER-CONNECTION, so the
    # create-if-not-exists and the lookups run inside one #synchronize block
    # (one pooled connection) rather than trusting pool affinity.
    #
    # The DDL is a raw-SQL exception of the Indexer's documented kind:
    # virtual-table DDL has no Sequel API. It touches only the temp schema.
    #
    # == The candidate-set ceiling
    #
    # bm25 cost is driven by the CANDIDATE SET — rows matching the WHOLE
    # query. For one variant's implicit-AND terms that set is at most the
    # rarest term's df (a rare term ANDed with a ubiquitous one makes ranking
    # cheap, so the guard must NOT fire on it); the fold variants are ORed in
    # the MATCH, so the union is at most the sum of the per-variant minima.
    # Everything fails OPEN toward ranking: a token the tokenizer would not
    # emit verbatim (a "quoted phrase", a prefix*, punctuation) misses the
    # vocabulary and bounds its variant at 0, so power queries and mistyped
    # terms keep today's ranked behavior; any database error (no fts table
    # yet, an engine without fts5vocab) yields nil and the caller skips the
    # guard entirely.
    class TermFrequency
      VOCAB_TABLE = :passages_fts_vocab

      # The 'row' variant: one row per term, `doc` = number of fts rows
      # containing it — document frequency, exactly the guard's question.
      CREATE_VOCAB = "CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{VOCAB_TABLE} " \
                     "USING fts5vocab('main', 'passages_fts', 'row')".freeze

      # A token that carries FTS syntax of its own (a quote, a prefix star,
      # a group, a column filter, a leading sign): it misses the vocabulary
      # and stays open (0) under a cap too. Any other token quoted in a
      # MATCH is read by the tokenizer exactly as the index was ("Aurora",
      # "'di"), the reading the search's literal retry gives it.
      SYNTAX_TOKEN = /["*()^:{}]|\A[-+]/

      # A variant of plain words and whole quoted phrases, at least one
      # phrase among them — FTS syntax with no prefix star, group or
      # operator, so its MATCH is read as it stands.
      QUOTED = /\A\s*(?:(?:"[^"*]+"|[^"\s*()]+)\s*)+\z/

      def initialize(fulltext:)
        @fulltext = fulltext
      end

      # Upper bound on the rows a ranked MATCH over ORed +variants+ (each an
      # implicit-AND token list, the plain-query shape) would have to score —
      # or nil when the vocabulary cannot be consulted (skip the guard).
      # Each variant's matches lie inside its rarest term's postings, so
      # variants sharing that term are bounded by its df counted once.
      #
      # +cap+ (nil: exact) asks only whether the bound passes +cap+: each
      # word's matches are counted up to cap + 1 (#capped_count) and a
      # variant holding a quoted phrase is counted whole the same way, so
      # a value at or under +cap+ is exact and one above it means "more".
      def candidate_ceiling(variants, cap: nil)
        @fulltext.synchronize do
          @fulltext.run(CREATE_VOCAB)
          variants.map { |variant| bound(variant, cap) }.uniq.sum { |_term, df| df }
        end
      rescue Sequel::DatabaseError
        nil
      end

      # {term => document frequency} for +terms+ (index-folded words), or
      # nil when the vocabulary cannot be consulted — the colonial-spelling
      # reading keeps only the candidate spellings the index holds. +cap+
      # as for #candidate_ceiling.
      def document_frequencies(terms, cap: nil)
        @fulltext.synchronize do
          @fulltext.run(CREATE_VOCAB)
          terms.to_h { |term| [term, document_frequency(term, cap)] }
        end
      rescue Sequel::DatabaseError
        nil
      end

      private

      # [key, bound] of one variant: a quoted one under a cap is counted
      # whole; otherwise its rarest word.
      def bound(variant, cap)
        return [variant, document_frequency(variant, cap)] if cap && quoted?(variant)

        rarest(variant, cap)
      end

      def quoted?(variant) = variant.include?('"') && variant.match?(QUOTED)

      # [term, df] of the variant's rarest whitespace token (df 0 for an
      # empty or vocabulary-missing token — fail-open, see the class note).
      def rarest(variant, cap = nil)
        variant.split.map { |token| [token, document_frequency(token, cap)] }.min_by(&:last) || ["", 0]
      end

      # Kept per probe: the vocabulary counts a term's documents by reading
      # its whole posting list (καί, 0.2 s on the live index), and one
      # search asks for the same words twice — the rank guard, then the
      # snippet's rarest-first order. A probe lives as long as its searcher.
      # A capped count is kept with its cap and answers only a question it
      # settles: an exact count always, a count past its cap any smaller cap.
      def document_frequency(term, cap = nil)
        known = (@frequencies ||= {})[term]
        return known.first if known && (known.last || (cap && known.first > cap))

        value, exact = if cap && (capped?(term) || quoted?(term))
                         count = capped_count(quoted?(term) ? term : %("#{term}"), cap)
                         [count, count <= cap]
                       else
                         [@fulltext[Sequel[:temp][VOCAB_TABLE]].where(term: term).get(:doc) || 0, true]
                       end
        @frequencies[term] = [value, exact]
        value
      end

      def capped?(term) = !term.match?(SYNTAX_TOKEN)

      # The rows +match+ selects, counted up to cap + 1: the head of its
      # posting list only (5 ms for "the" on the live index, against 2.1 s
      # for the vocabulary's whole count). A MATCH the index refuses
      # bounds at 0 — fail-open, as a vocabulary miss.
      def capped_count(match, cap)
        @fulltext[:passages_fts].where(Sequel.lit("passages_fts MATCH ?", match))
                                .select(Sequel.lit("rowid")).limit(cap + 1).count
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        0
      end
    end
  end
end
