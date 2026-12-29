# frozen_string_literal: true

require_relative "fork_map"
require_relative "../store/indexer"
require_relative "../store/fts5_tokens"
require_relative "../store/source_aggregates"

module Nabu
  module Query
    # The words and documents a one-word (or one-prefix) query names, per
    # document, for `vocab --by-century` (Query::Century) — counted in
    # grouped SQL instead of reading every matching passage row.
    #
    # == Why
    #
    # The passage-by-passage path maps each matching passage to its
    # document, language and withdrawn flag by reading the passage's row,
    # and a passage row holds the passage's text: for a very frequent word
    # in a large language (καί in Greek: 2.5 million passages) that is
    # several gigabytes read, twice, and some twenty seconds.
    #
    # Here the index's per-token record (fts5vocab, instance grain) is
    # grouped per passage and joined to two narrow catalog indexes: the
    # passage → document index (passages_id_document_index) and the
    # language index (passages_language_index, whose entries carry the
    # passage id), so no passage row is read.
    #
    # == When it is the same answer
    #
    # The answer is the passage-by-passage one exactly, under three
    # conditions checked first (#document_words is nil otherwise and the
    # caller reads the passages):
    #
    # - the catalog records each source's index state (source_aggregates).
    #   A current slice holds the live passages of live documents only, so
    #   the withdrawn flag the passage rows carry is already applied; a
    #   source flagged behind or unknown (or holding documents with no
    #   record) may still index a passage withdrawn since, so ITS matching
    #   passages are checked on their own rows — read for that source
    #   alone, the rest of the library counted as above;
    # - every query word is a token the index stores as typed (asked of
    #   the index's own tokenizer, Store::Fts5Tokens), so the index's
    #   token equality and its MATCH name the same passages;
    # - no query word begins with the digit the index's language and
    #   source tokens begin with, so the text column alone holds it (the
    #   per-token record is then read without a column filter, which
    #   costs a string comparison per token).
    #
    # == Workers
    #
    # Above FORK_FLOOR matching passages, and with the catalog and index
    # on disk, the passage ids are cut into ranges holding about equal
    # shares of the matches (the ranges tile every id, so each passage
    # falls in exactly one) and each range is counted in a forked worker
    # (Query::ForkMap) on its own read-only connection, while the caller
    # reads its dated documents; the shares' per-document words are
    # summed, so a document across a cut counts whole. Each worker reads
    # the term's whole per-token record (the record cannot be ranged by
    # passage) and does its share of the joins, which is where the time
    # goes. Measured on the live library (καί in Greek, 2.5 million
    # passages): about 2.6 s of joins in one process, under 1.5 s in six.
    class CenturyCounts
      # The fulltext file's schema name on the catalog connection, and the
      # per-connection per-token view over it.
      FULLTEXT_ALIAS = :century_counts_fulltext
      VOCAB_TABLE = :century_counts_vocab
      # The per-term row counts of the index, on the fulltext connection.
      ROW_VOCAB_TABLE = :century_counts_rows

      LANGUAGE_INDEX = :passages_language_index
      DOCUMENT_INDEX = :passages_id_document_index

      # The first character of the index's language and source tokens
      # (Indexer::LANGUAGE_TOKEN_PREFIX, Indexer::SOURCE_TOKEN_PREFIX).
      SENTINEL_START = "0"

      # The upper bound of a prefix range (Query::Century::PREFIX_END).
      PREFIX_END = "\u{10FFFF}"

      # const: matching passages below which one process counts — a fork costs more than it saves there
      FORK_FLOOR = 200_000

      # const: forked workers by default — measured on the live library, more add contention, not speed
      WORKERS = 6

      def initialize(catalog:, fulltext:, workers: WORKERS, fork_floor: FORK_FLOOR)
        @catalog = catalog
        @fulltext = fulltext
        @workers = workers.to_i
        @fork_floor = fork_floor
      end

      # { document_id => matching words } over the live passages (of
      # +lang+ when given) — or nil when the conditions in the class note
      # do not hold. +terms+ are folded words, a trailing * a prefix. A
      # block, when given, is called once in every case — while forked
      # workers count, so the caller's own reads overlap theirs.
      # Whether every one of +terms+ is a token the index stores as typed
      # and none can name the index's language or source tokens — so its
      # per-token record and its MATCH name the same passages.
      def same_tokens?(terms)
        return false if terms.empty? || terms.any? { |term| term.start_with?(SENTINEL_START) }

        stored_as_typed?(terms)
      end

      def document_words(terms, lang:, &meanwhile)
        meanwhile ||= -> {}
        unless countable?(terms)
          meanwhile.call
          return nil
        end

        ranges = ranges(terms)
        return forked(terms, lang, ranges, meanwhile) if ranges.size > 1

        words = count_range(@catalog, terms, lang, ranges.first)
        meanwhile.call
        words
      end

      # { document_id => matching words } over the live passages of the
      # documents whose own language is one of +languages+, every passage
      # of such a document counted whatever its language — or nil under
      # the class note's conditions, or when the index keeps no source
      # column. +sources+ are the slugs of every source holding a live
      # document of those languages: the index's MATCH, narrowed to their
      # source tokens, names the passages whose per-token rows are kept,
      # so only those are joined (the term's whole per-token record is
      # still read once — the floor). +same_language+ counts only each
      # document's passages in its own language (what --lang reads).
      def document_words_within(terms, sources:, languages:, same_language: false)
        return nil unless countable?(terms) && Store::Indexer.fts_source_column?(@fulltext)
        return {} if sources.empty? || languages.empty?

        self.class.count_within(@catalog, fulltext_file, terms, sources: sources, languages: languages,
                                                                behind: behind, same_language: same_language)
      end

      private

      def countable?(terms)
        return false if terms.empty? || fulltext_file.nil?
        return false unless Store::Indexer.fts_contentless?(@fulltext)
        return false unless indexes?
        return false unless same_tokens?(terms)

        !behind.nil?
      end

      def indexes?
        names = @catalog.indexes(:passages).keys
        names.include?(LANGUAGE_INDEX) && names.include?(DOCUMENT_INDEX)
      end

      # Each word (a prefix without its *) is one token the tokenizer
      # leaves exactly as typed.
      def stored_as_typed?(terms)
        words = terms.map { |term| term.chomp("*") }
        return false if words.any?(&:empty?)

        tokens = Store::Fts5Tokens.new
        begin
          tokens.fold(words) == words
        ensure
          tokens.close
        end
      end

      # The sources whose index slice is not recorded current (flagged
      # behind or unknown, or holding documents with no record) — their
      # matching passages are checked live on their own rows; nil when the
      # catalog keeps no record at all (nothing is counted here).
      def behind
        return @behind if defined?(@behind)

        @behind = if Store::SourceAggregates.available?(@catalog)
                    table = @catalog[Store::SourceAggregates::TABLE]
                    flagged = table.exclude(fts_behind: false).or(fts_behind: nil).select_map(:source_id)
                    unrecorded = @catalog[:sources].exclude(id: table.select(:source_id)).select(:id)
                    flagged + @catalog[:documents].where(source_id: unrecorded).distinct.select_map(:source_id)
                  end
      end

      def fulltext_file = file_of(@fulltext)
      def catalog_file = file_of(@catalog)

      # The file behind a connection, or nil for an in-memory one.
      def file_of(db)
        file = db.opts[:database].to_s
        file if !file.empty? && !file.include?(":memory:") && File.file?(file)
      end

      # [low, high) passage-id ranges (nil = open) that tile every
      # passage id, one per worker share of the matching passages, or one
      # open range. The share sizes come from the index's per-term row
      # counts (fts5vocab, row grain — read at once; an upper bound when
      # a passage holds several of the terms, which only unbalances the
      # shares), the cuts from the matches themselves.
      def ranges(terms)
        workers = @workers
        return [[nil, nil]] if workers <= 1 || catalog_file.nil? || !ForkMap.available?

        total = matching_rows(terms)
        return [[nil, nil]] if total < @fork_floor || total < workers

        [nil, *cuts(matches(terms), total.fdiv(workers), workers - 1), nil].each_cons(2).to_a
      end

      # +count+ ascending passage ids about +step+ matches apart, each read
      # from the one before it (the index seeks to a rowid), so the matches
      # are stepped through once, not once per cut.
      def cuts(matches, step, count)
        rowid = Sequel.lit("rowid")
        ordered = matches.order(rowid)
        found = []
        count.times do
          from = found.last
          scope = from ? ordered.where(Sequel.lit("rowid > ?", from)) : ordered
          cut = scope.offset([step.round - (from ? 1 : 0), 0].max).get(rowid) or break
          found << cut
        end
        found
      end

      def matching_rows(terms)
        @fulltext.synchronize do
          @fulltext.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{ROW_VOCAB_TABLE} " \
                        "USING fts5vocab(main, #{Store::Indexer::TABLE}, row)")
          @fulltext[Sequel[:temp][ROW_VOCAB_TABLE]]
            .where(Sequel.|(*terms.map { |term| self.class.term_condition(term) }))
            .sum(:doc).to_i
        end
      end

      # The index rows the query matches, as Query::Century's MATCH names
      # them.
      def matches(terms)
        match = terms.one? ? terms.first : terms.map { |term| "(#{term})" }.join(" OR ")
        @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", match))
      end

      # One forked worker per range (Query::ForkMap), each on its own
      # read-only catalog connection, while the caller's block runs here;
      # the shares' per-document words are summed.
      def forked(terms, lang, ranges, meanwhile)
        catalog_path = catalog_file
        fulltext_path = fulltext_file
        sources_behind = behind
        pending = ForkMap.start(ranges) do |range|
          catalog = Store.connect(catalog_path, readonly: true)
          self.class.count_on(catalog, fulltext_path, terms, lang, range, behind: sources_behind).to_a
        end
        begin
          meanwhile.call
        rescue StandardError
          pending.abandon
          raise
        end
        pending.finish.each_with_object({}) do |share, words|
          share.each { |document_id, n| words[document_id] = words.fetch(document_id, 0) + n }
        end
      end

      def count_range(catalog, terms, lang, range)
        self.class.count_on(catalog, fulltext_file, terms, lang, range, behind: behind)
      end

      class << self
        # One range's { document_id => words } on +catalog+, the fulltext
        # file attached for the one statement.
        def count_on(catalog, fulltext_path, terms, lang, range, behind: [])
          catalog.synchronize do
            catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
            begin
              catalog.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{VOCAB_TABLE} " \
                          "USING fts5vocab(#{FULLTEXT_ALIAS}, #{Store::Indexer::TABLE}, instance)")
              words_dataset(catalog, terms, lang, range, behind).to_hash(:document_id, :words)
            ensure
              catalog.run("DROP TABLE IF EXISTS temp.#{VOCAB_TABLE}")
              catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
            end
          end
        end

        # #document_words_within on +catalog+, the fulltext file attached
        # for the one statement.
        def count_within(catalog, fulltext_path, terms, sources:, languages:, behind: [], same_language: false)
          catalog.synchronize do
            catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
            begin
              catalog.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{VOCAB_TABLE} " \
                          "USING fts5vocab(#{FULLTEXT_ALIAS}, #{Store::Indexer::TABLE}, instance)")
              within_dataset(catalog, terms, sources, languages, behind, same_language: same_language)
                .to_hash(:document_id, :words)
            ensure
              catalog.run("DROP TABLE IF EXISTS temp.#{VOCAB_TABLE}")
              catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
            end
          end
        end

        # The per-token record's rows for one folded word (a trailing *: a
        # prefix — every term from it up to PREFIX_END).
        def term_condition(term)
          return Sequel.expr(term: term) unless term.end_with?("*")

          prefix = term.chomp("*")
          Sequel.&(Sequel.expr(:term) >= prefix, Sequel.expr(:term) < "#{prefix}#{PREFIX_END}")
        end

        private

        # Per passage its matching tokens; each passage's document read
        # off the passage → document index, its language off the language
        # index — no passage row.
        def words_dataset(catalog, terms, lang, range, behind)
          per_passage = per_passage(catalog, terms, range)
          passages = Sequel[:p]
          ds = catalog.from(Sequel.as(per_passage, :m))
                      .join(Sequel.lit("passages AS p INDEXED BY #{DOCUMENT_INDEX}"),
                            passages[:id] => Sequel[:m][:doc])
          if lang
            ds = ds.join(Sequel.lit("passages AS l INDEXED BY #{LANGUAGE_INDEX}"),
                         Sequel[:l][:language] => lang, Sequel[:l][:id] => Sequel[:m][:doc])
          end
          ds = live_where_behind(catalog, ds, behind) unless behind.empty?
          ds.group(passages[:document_id])
            .select(passages[:document_id].as(:document_id), Sequel.function(:sum, Sequel[:m][:n]).as(:words))
        end

        # A source whose index slice is not current may still index a
        # passage withdrawn since: its passages count only when their own
        # row is live (read for those passages alone; every other source's
        # slice holds live passages only).
        def live_where_behind(catalog, dataset, behind)
          live = catalog.from(Sequel.as(:passages, :r))
                        .where(Sequel[:r][:id] => Sequel[:m][:doc], Sequel[:r][:withdrawn] => false).exists
          behind_documents = catalog[:documents].where(source_id: behind).select(:id)
          # A CASE, so the row is read only for those passages (an OR lets
          # the engine read it for every passage).
          dataset.where(Sequel.case([[{ Sequel[:p][:document_id] => behind_documents }, live]], true))
        end

        # Per passage of the named sources its matching tokens, each
        # passage's document off the passage → document index and kept
        # when the document's own language is one of +languages+.
        def within_dataset(catalog, terms, sources, languages, behind, same_language: false)
          table = Store::Indexer::TABLE
          tokens = sources.map { |slug| %("#{Store::Indexer.source_token(slug)}") }
          words = terms.one? ? terms.first : terms.map { |term| "(#{term})" }.join(" OR ")
          matched = catalog[Sequel[FULLTEXT_ALIAS][table]]
                    .where(Sequel.lit("#{table} MATCH ?", "(#{words}) AND source : (#{tokens.join(' OR ')})"))
                    .select(Sequel.lit("rowid"))
          per_passage = catalog[Sequel[:temp][VOCAB_TABLE]]
                        .where(Sequel.|(*terms.map { |term| term_condition(term) }))
                        .where(doc: matched)
                        .group(:doc).select(:doc, Sequel.function(:count).*.as(:n))
          passages = Sequel[:p]
          ds = catalog.from(Sequel.as(per_passage, :m))
                      .join(Sequel.lit("passages AS p INDEXED BY #{DOCUMENT_INDEX}"), passages[:id] => Sequel[:m][:doc])
                      .join(Sequel.as(:documents, :d), Sequel[:d][:id] => passages[:document_id])
                      .where(Sequel[:d][:language] => languages)
          if same_language
            ds = ds.join(Sequel.lit("passages AS l INDEXED BY #{LANGUAGE_INDEX}"),
                         Sequel[:l][:language] => Sequel[:d][:language], Sequel[:l][:id] => Sequel[:m][:doc])
          end
          ds = live_where_behind(catalog, ds, behind) unless behind.empty?
          ds.group(passages[:document_id])
            .select(passages[:document_id].as(:document_id), Sequel.function(:sum, Sequel[:m][:n]).as(:words))
        end

        def per_passage(catalog, terms, range)
          low, high = range
          ds = catalog[Sequel[:temp][VOCAB_TABLE]]
               .where(Sequel.|(*terms.map { |term| term_condition(term) }))
          ds = ds.where(Sequel.expr(:doc) >= low) if low
          ds = ds.where(Sequel.expr(:doc) < high) if high
          ds.group(:doc).select(:doc, Sequel.function(:count).*.as(:n))
        end
      end
    end
  end
end
