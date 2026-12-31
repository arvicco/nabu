# frozen_string_literal: true

require_relative "term_frequency"
require_relative "../store/indexer"
require_relative "../store/fts_structure"
require_relative "../store/fts5_tokens"

module Nabu
  module Query
    # The full-text index's bm25 order, computed here for a ranked search
    # whose words are common and whose matches are few — the same scores,
    # bit for bit, and the same order.
    #
    # == Why
    #
    # FTS5's bm25 counts the holders of every phrase of its MATCH before it
    # scores a row (fts5_aux.c, fts5Bm25GetData: xQueryPhrase over the
    # phrase's whole posting list, per statement, nothing kept). A query of
    # common words pays that for each of them however few rows match: "Of
    # Mans First Disobedience" (1,281 matches) spent 2.1 s ranking because
    # "of" has 16.4 million holders; "the quality of mercy is not strained"
    # (22 matches) 7.0 s. The counts are what TermFrequency#exact_frequencies
    # gives — the common ones counted in forked shares of the index.
    #
    # == The score (fts5Bm25Function, k1 = 1.2, b = 0.75, every weight 1)
    #
    #   avgdl  = tokens of every column / rows        (the averages record)
    #   idf_i  = ln((rows - holders_i + 0.5) / (holders_i + 0.5)), 1e-6 if ≤ 0
    #   score  = -Σ_i idf_i · f_i·(k1 + 1) / (f_i + k1·(1 - b + b·D/avgdl))
    #
    # f_i is how often phrase i's token stands in the row (every column), D
    # the row's tokens in every column (its docsize record). The row's text
    # is the catalogue's search text, read through the index's own
    # tokenizer (Store::Fts5Tokens), and used only when the index holds that
    # very text: the row-sha sidecar names the catalogue row it was indexed
    # from and the docsize record agrees on its length. The other columns
    # hold one digit-led sentinel token each (Indexer::LANGUAGE_TOKEN_PREFIX,
    # SOURCE_TOKEN_PREFIX), which no word of a query can be. The rows sort by
    # score, then by rowid — SQLite's order for equal scores. Doubles are
    # computed in the C function's order of operations; the scores were
    # compared bit for bit with bm25() on the live index (2026-12-30).
    #
    # == When
    #
    # A MATCH of plain words only (no quotes, operators, prefixes, columns
    # or groups), each word one token of the index; at least one word with
    # more than +floor+ holders (under it the index ranks as fast);
    # +cap+ matches or fewer; their texts under TEXT_BYTES. Anything else —
    # and anything the index and catalogue disagree on — answers nil, and
    # the caller ranks in the index as before.
    class Bm25Replay
      # const: FTS5's own bm25 parameters (fts5_aux.c), not a corpus claim
      K1 = 1.2
      # const: as K1
      B = 0.75
      # const: holders past which a word makes the index's rank slow (its
      # posting list is read whole) — a speed choice, not a corpus claim
      FLOOR = 500_000
      # const: matches up to which the rows are scored here — the search's
      # whole-window bound (Search::WHOLE_WINDOW); a read bound
      CAP = 5_000
      # const: bytes of search text read for the scoring at most — a read
      # bound (a book filed as one passage holds a million characters)
      TEXT_BYTES = 20_000_000
      # The FTS5 bareword operators (uppercase only).
      OPERATORS = %w[AND OR NOT NEAR].freeze
      # An FTS5 bareword (non-ASCII characters, ASCII letters, digits, _).
      BAREWORD = /\A(?:[A-Za-z0-9_]|(?=[^\p{ASCII}])[\p{L}\p{M}\p{N}])+\z/
      COLUMNS = 3

      def initialize(catalog:, fulltext:, term_frequency: nil, floor: FLOOR, cap: CAP, counting: {})
        @catalog = catalog
        @fulltext = fulltext
        @term_frequency = term_frequency || TermFrequency.new(fulltext: fulltext)
        @floor = floor
        @cap = cap
        @counting = counting
      end

      # Passage ids of +match+'s rows in bm25 order, +limit+ from +offset+,
      # or nil when the rows are not scored here (class note).
      def ranked_ids(match, limit:, offset: 0)
        return nil unless counting? # a word-count probe that cannot count: the index ranks

        words = plain_words(match) or return nil
        terms = fold(words) or return nil
        return nil unless common?(terms)

        ids = match_ids(match) or return nil
        pending = @term_frequency.start_frequencies(terms.uniq, **@counting) or return nil
        rows = nil
        begin
          rows = indexed_rows(ids, terms.uniq) # read here while the shares count
        ensure
          pending.abandon if rows.nil?
        end
        return nil if rows.nil?

        holders = pending.finish or return nil
        stats = statistics or return nil

        scored = rows.map { |id, size, frequencies| [score(terms, frequencies, size, holders, stats), id] }
        scored.sort!
        scored.drop(offset).first(limit).map(&:last)
      rescue Sequel::DatabaseError
        nil
      end

      private

      def counting?
        %i[document_frequencies start_frequencies].all? { |name| @term_frequency.respond_to?(name) }
      end

      def plain_words(match)
        words = match.to_s.split
        return nil if words.empty?
        return nil unless words.all? { |word| word.match?(BAREWORD) && !OPERATORS.include?(word) }

        words
      end

      # Each word's index token, or nil when a word is not one token (or
      # could be a sentinel).
      def fold(words)
        tokens = Store::Fts5Tokens.new
        terms = begin
          tokens.fold(words)
        ensure
          tokens.close
        end
        return nil if terms.any?(&:nil?)
        return nil if terms.any? { |term| sentinel?(term) }

        terms
      end

      def sentinel?(term)
        term.start_with?(Store::Indexer::LANGUAGE_TOKEN_PREFIX, Store::Indexer::SOURCE_TOKEN_PREFIX)
      end

      # Does a word pass +floor+ holders? Asked word by word, each counted
      # to floor + 1 at most, until one does.
      def common?(terms)
        terms.uniq.any? do |term|
          counts = @term_frequency.document_frequencies([term], cap: @floor)
          counts && counts.fetch(term) > @floor
        end
      end

      def match_ids(match)
        ids = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", match))
                                              .limit(@cap + 1).select_map(Sequel.lit("rowid"))
        ids.size > @cap ? nil : ids
      end

      # [[id, tokens in every column, {term => times in the row}]] of
      # +ids+, or nil unless the index holds each row from the catalogue
      # row read here (class note).
      def indexed_rows(ids, terms)
        return [] if ids.empty?
        return nil unless @fulltext.table_exists?(Store::Indexer::ROW_SHAS_TABLE)

        shas = @fulltext[Store::Indexer::ROW_SHAS_TABLE].where(rowid: ids).select_map(%i[rowid sha]).to_h
        sizes = @fulltext[:"#{Store::Indexer::TABLE}_docsize"].where(id: ids).select_map(%i[id sz]).to_h
        texts = catalogue_texts(ids, shas) or return nil

        lengths, counts = tokenized(ids.map { |id| texts.fetch(id) }, terms)
        ids.each_with_index.map do |id, i|
          columns = column_sizes(sizes[id], COLUMNS) or return nil
          return nil unless columns.first == lengths[i]

          [id, columns.sum, terms.to_h { |term| [term, counts[term].fetch(i, 0)] }]
        end
      end

      # {id => search text} when every row's catalogue sha is the one the
      # index recorded, else nil.
      def catalogue_texts(ids, shas)
        rows = @catalog[:passages].where(id: ids).select_map(%i[id content_sha256 text_search])
        return nil unless rows.size == ids.size
        return nil if rows.sum { |_id, _sha, text| text.to_s.bytesize } > TEXT_BYTES

        rows.each_with_object({}) do |(id, sha, text), out|
          recorded = shas[id] or return nil
          return nil unless recorded.to_s.b == Store::Indexer.row_sha(sha).to_s.b

          out[id] = text.to_s
        end
      end

      # +texts+ read through the index's tokenizer in a table in memory:
      # [each text's tokens, {term => {text index => times}}]. Only the
      # query's terms are read back (every token of 1,281 texts, 12 MB, took
      # 2.2 s read back whole).
      def tokenized(texts, terms)
        db = Store.connect("sqlite::memory:")
        db.run("CREATE VIRTUAL TABLE tok USING fts5(t, tokenize = '#{Store::Fts5Tokens::MAIN_TOKENIZE}')")
        db.run("CREATE VIRTUAL TABLE tok_instance USING fts5vocab(tok, 'instance')")
        db.transaction do
          texts.each_slice(Store::Fts5Tokens::BATCH).with_index do |slice, round|
            base = round * Store::Fts5Tokens::BATCH
            db[:tok].multi_insert(slice.each_with_index.map { |text, i| { rowid: base + i + 1, t: text } })
          end
        end
        sizes = db[:tok_docsize].select_map(%i[id sz]).to_h
        lengths = Array.new(texts.size) { |i| column_sizes(sizes[i + 1], 1)&.first }
        counts = terms.to_h do |term|
          [term, db[:tok_instance].where(term: term).group_and_count(:doc).to_h { |row| [row[:doc] - 1, row[:count]] }]
        end
        [lengths, counts]
      ensure
        db&.disconnect
      end

      # The column sizes a docsize record holds (+columns+ varints), or nil.
      def column_sizes(blob, columns)
        return nil if blob.nil?

        bytes = blob.to_s.b
        position = 0
        sizes = Array.new(columns) do
          return nil if position >= bytes.bytesize

          value, position = Store::FtsStructure.varint(bytes, position)
          value
        end
        position == bytes.bytesize ? sizes : nil
      end

      # [rows, avgdl] from the averages record, or nil.
      def statistics
        blob = @fulltext[:"#{Store::Indexer::TABLE}_data"].where(id: Store::FtsStructure::AVERAGES_ROWID).get(:block)
        return nil if blob.nil?

        bytes = blob.to_s.b
        rows, position = Store::FtsStructure.varint(bytes, 0)
        tokens = 0
        COLUMNS.times do
          value, position = Store::FtsStructure.varint(bytes, position)
          tokens += value
        end
        return nil if rows.zero?

        [rows, tokens.to_f / rows]
      end

      def score(terms, frequencies, size, holders, stats)
        rows, avgdl = stats
        length = size.to_f
        total = 0.0
        terms.each do |term|
          frequency = frequencies.fetch(term).to_f
          total += idf(rows, holders.fetch(term)) *
                   ((frequency * (K1 + 1.0)) / (frequency + (K1 * (1 - B + (B * length / avgdl)))))
        end
        -1.0 * total
      end

      def idf(rows, holders)
        value = Math.log(((rows - holders) + 0.5) / (holders + 0.5))
        value <= 0.0 ? 1e-6 : value
      end
    end
  end
end
