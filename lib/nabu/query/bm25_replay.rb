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
    # The sum runs over the MATCH's phrases in the order they are written,
    # one term per phrase even when two phrases are the same word ("(voi
    # in) OR (uoi in)" has four). holders_i is the rows phrase i matches on
    # its own (fts5Bm25GetData: xQueryPhrase over the whole index). f_i is
    # how often phrase i stands in the row (every column, overlapping
    # starts each counted) — but only when every group of the expression
    # that holds it matches the row: FTS5 reads a phrase's hits only while
    # its node sits on the row (sqlite3Fts5ExprPoslist), and a branch of an
    # OR that fails the row sits past it, so "in" under (uoi in) counts
    # nothing in a row that matched only (voi in). Probed on in-memory
    # indexes with the bundled 3.54.1 engine. D is the row's tokens in
    # every column (its docsize record). The row's text is the catalogue's
    # search text, read through the index's own tokenizer
    # (Store::Fts5Tokens), and used only when the index holds that very
    # text: the row-sha sidecar names the catalogue row it was indexed from
    # and the docsize record agrees on its length. The other columns hold
    # one digit-led sentinel token each (Indexer::LANGUAGE_TOKEN_PREFIX,
    # SOURCE_TOKEN_PREFIX), which no token of a query may be. The rows sort
    # by score, then by rowid — SQLite's order for equal scores. Doubles
    # are computed in the C function's order of operations; the scores
    # were compared bit for bit with bm25() on the live index (2026-12-30).
    #
    # == When
    #
    # A MATCH of phrases — barewords or "quoted strings", each one token or
    # more — joined by the implicit AND and by OR, with parentheses: the
    # shape of the search's spelling variants, "(voi ch ...) OR (uoi ch
    # ...)", and of its literal retry. FTS5 binds the implicit AND tighter
    # than OR. No explicit AND, NOT or NEAR, no column filter, prefix or
    # anchor. At least one token with more than +floor+ holders (under it
    # the index ranks as fast); +cap+ matches or fewer; their texts under
    # TEXT_BYTES. Anything else — and anything the index and catalogue
    # disagree on — answers nil, and the caller ranks in the index as before.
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

        parsed = Expression.parse(match) or return nil
        tree, sources = parsed
        phrases = fold(sources) or return nil
        return nil unless common?(phrases.flatten.uniq)

        ids = match_ids(match) or return nil
        counted = counted_rows(ids, sources, phrases) or return nil
        rows, holders = counted
        stats = statistics or return nil

        scored = rows.map do |id, size, hits|
          counts = Expression.counted(tree, hits) or return nil # the index and this reading disagree
          [score(counts, size, holders, stats), id]
        end
        scored.sort!
        scored.drop(offset).first(limit).map(&:last)
      rescue Sequel::DatabaseError
        nil
      end

      # A MATCH read as FTS5 reads it, for the shapes the replay takes
      # (class note): [tree, phrase texts in the order written], or nil. A
      # node is [:phrase, i], [:and, nodes] or [:or, nodes].
      module Expression
        TOKEN = /\G\s*(?:(?<open>\()|(?<close>\))|"(?<string>(?:[^"]|"")*)"|(?<bare>[^\s()"]+))/
        # An FTS5 bareword (non-ASCII characters, ASCII letters, digits, _).
        BAREWORD = /\A(?:[A-Za-z0-9_]|(?=[^\p{ASCII}])[\p{L}\p{M}\p{N}])+\z/
        # const: the FTS5 bareword operators (uppercase only), as the FTS5
        # query syntax defines them; only OR is taken.
        OPERATORS = %w[AND OR NOT NEAR].freeze

        module_function

        def parse(match)
          tokens = lex(match.to_s) or return nil
          sources = []
          tree, rest = disjunction(tokens, sources)
          tree && rest.empty? ? [tree, sources] : nil
        end

        # [[:open] | [:close] | [:or] | [:phrase, text]], or nil on
        # anything not taken.
        def lex(text)
          out = []
          position = 0
          until text[position..].strip.empty?
            found = TOKEN.match(text, position) or return nil
            position = found.end(0)
            out << (lexeme(found) or return nil)
          end
          out
        end

        def lexeme(found)
          bare = found[:bare]
          if found[:open] then [:open]
          elsif found[:close] then [:close]
          elsif found[:string] then [:phrase, found[:string].gsub('""', '"')]
          elsif bare == "OR" then [:or]
          elsif bare.match?(BAREWORD) && !OPERATORS.include?(bare) then [:phrase, bare]
          end
        end

        # OR of conjunctions: [node, tokens left] or nil.
        def disjunction(tokens, sources)
          first, tokens = conjunction(tokens, sources)
          return nil unless first

          branches = [first]
          while tokens.first == [:or]
            branch, tokens = conjunction(tokens.drop(1), sources)
            return nil unless branch

            branches << branch
          end
          [branches.one? ? first : [:or, branches], tokens]
        end

        # Phrases and groups side by side (the implicit AND): [node,
        # tokens left] or nil.
        def conjunction(tokens, sources)
          items = []
          loop do
            case tokens.first
            in [:phrase, text]
              items << [:phrase, sources.size]
              sources << text
              tokens = tokens.drop(1)
            in [:open]
              inner, tokens = disjunction(tokens.drop(1), sources)
              return nil unless inner && tokens.first == [:close]

              items << inner
              tokens = tokens.drop(1)
            else
              break
            end
          end
          return nil if items.empty?

          [items.one? ? items.first : [:and, items], tokens]
        end

        # {phrase index => hits counted} for a row in which phrase i stands
        # hits[i] times: a phrase counts only where every group holding it
        # matches the row. nil when the whole MATCH does not match it.
        def counted(tree, hits)
          return nil unless matches?(tree, hits)

          out = Hash.new(0)
          collect(tree, hits, out)
          out
        end

        def matches?(node, hits)
          case node
          in [:phrase, i] then hits.fetch(i).positive?
          in [:and, nodes] then nodes.all? { |child| matches?(child, hits) }
          in [:or, nodes] then nodes.any? { |child| matches?(child, hits) }
          end
        end

        def collect(node, hits, out)
          case node
          in [:phrase, i] then out[i] = hits.fetch(i)
          in [_, nodes] then nodes.each { |child| collect(child, hits, out) if matches?(child, hits) }
          end
        end
      end

      private

      def counting?
        %i[document_frequencies start_frequencies].all? { |name| @term_frequency.respond_to?(name) }
      end

      # Each phrase's index tokens, or nil when one has none or one could
      # be a sentinel.
      def fold(sources)
        tokens = Store::Fts5Tokens.new
        phrases = begin
          tokens.streams(sources)
        ensure
          tokens.close
        end
        return nil if phrases.any?(&:empty?)
        return nil if phrases.flatten.any? { |term| sentinel?(term) }

        phrases
      end

      def sentinel?(term)
        term.start_with?(Store::Indexer::LANGUAGE_TOKEN_PREFIX, Store::Indexer::SOURCE_TOKEN_PREFIX)
      end

      # Does a token pass +floor+ holders? Asked token by token, each
      # counted to floor + 1 at most, until one does.
      def common?(terms)
        terms.any? do |term|
          counts = @term_frequency.document_frequencies([term], cap: @floor)
          counts && counts.fetch(term) > @floor
        end
      end

      def match_ids(match)
        ids = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", match))
                                              .limit(@cap + 1).select_map(Sequel.lit("rowid"))
        ids.size > @cap ? nil : ids
      end

      # [rows (#indexed_rows), each phrase's holders], or nil. The
      # one-token phrases' holders are counted in forked shares while the
      # rows are read; a longer phrase's by the index, as bm25 counts it.
      def counted_rows(ids, sources, phrases)
        pending = @term_frequency.start_frequencies(phrases.select(&:one?).map(&:first).uniq, **@counting)
        return nil unless pending

        rows = longer = nil
        begin
          rows = indexed_rows(ids, phrases)
          longer = phrase_holders(sources, phrases) if rows
        ensure
          pending.abandon if longer.nil?
        end
        return nil if longer.nil?

        words = pending.finish or return nil
        [rows, phrases.each_with_index.map { |phrase, i| phrase.one? ? words.fetch(phrase.first) : longer.fetch(i) }]
      end

      # {phrase index => rows the phrase alone matches} for the phrases of
      # more than one token.
      def phrase_holders(sources, phrases)
        phrases.each_index.reject { |i| phrases[i].one? }.to_h do |i|
          quoted = %("#{sources[i].gsub('"', '""')}")
          [i, @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", quoted)).count]
        end
      end

      # [[id, tokens in every column, [times each phrase stands in the
      # row]]] of +ids+, or nil unless the index holds each row from the
      # catalogue row read here (class note).
      def indexed_rows(ids, phrases)
        return [] if ids.empty?
        return nil unless @fulltext.table_exists?(Store::Indexer::ROW_SHAS_TABLE)

        shas = @fulltext[Store::Indexer::ROW_SHAS_TABLE].where(rowid: ids).select_map(%i[rowid sha]).to_h
        sizes = @fulltext[:"#{Store::Indexer::TABLE}_docsize"].where(id: ids).select_map(%i[id sz]).to_h
        texts = catalogue_texts(ids, shas) or return nil

        lengths, offsets = tokenized(ids.map { |id| texts.fetch(id) }, phrases.flatten.uniq)
        ids.each_with_index.map do |id, i|
          columns = column_sizes(sizes[id], COLUMNS) or return nil
          return nil unless columns.first == lengths[i]

          [id, columns.sum, phrases.map { |phrase| occurrences(phrase, offsets, i) }]
        end
      end

      # The starts of +phrase+ in text number +text+, each next token at the next
      # offset — FTS5's phrase match, overlapping starts each counted.
      def occurrences(phrase, offsets, text)
        starts = offsets.fetch(phrase.first)[text] or return 0
        return starts.size if phrase.one?

        rest = phrase.drop(1).map { |term| offsets.fetch(term)[text] or return 0 }
        starts.count { |start| rest.each_with_index.all? { |at, k| at.include?(start + k + 1) } }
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
      # [each text's tokens, {term => {text index => Set of offsets}}].
      # Only the query's terms are read back (every token of 1,281 texts,
      # 12 MB, took 2.2 s read back whole).
      def tokenized(texts, terms)
        db = Store.connect("sqlite::memory:")
        db.run("CREATE VIRTUAL TABLE tok USING fts5(t, tokenize = #{Store::Fts5Tokens.quoted(Store::Fts5Tokens.main_tokenize)})")
        db.run("CREATE VIRTUAL TABLE tok_instance USING fts5vocab(tok, 'instance')")
        db.transaction do
          texts.each_slice(Store::Fts5Tokens::BATCH).with_index do |slice, round|
            base = round * Store::Fts5Tokens::BATCH
            db[:tok].multi_insert(slice.each_with_index.map { |text, i| { rowid: base + i + 1, t: text } })
          end
        end
        sizes = db[:tok_docsize].select_map(%i[id sz]).to_h
        lengths = Array.new(texts.size) { |i| column_sizes(sizes[i + 1], 1)&.first }
        offsets = terms.to_h { |term| [term, {}] }
        db[:tok_instance].where(term: terms).select_map(%i[term doc offset]).each do |term, doc, offset|
          (offsets.fetch(term)[doc - 1] ||= Set.new) << offset
        end
        [lengths, offsets]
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

      # +counts+: {phrase index => hits counted in the row}.
      def score(counts, size, holders, stats)
        rows, avgdl = stats
        length = size.to_f
        total = 0.0
        holders.each_with_index do |held, i|
          frequency = counts[i].to_f
          total += idf(rows, held) *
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
