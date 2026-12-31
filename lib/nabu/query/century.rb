# frozen_string_literal: true

require_relative "../timeline"
require_relative "../normalize"
require_relative "../store/century_words"
require_relative "../store/century_term_words"
require_relative "../store/fts5_tokens"
require_relative "date_basis"
require_relative "catalog_join"
require_relative "century_counts"
require_relative "reference_works"
require_relative "language_aliases"

module Nabu
  module Query
    # `nabu vocab --by-century [QUERY]` (P15-2, design doc §3 — the linguist
    # payoff): the diachronic shape of the DATED corpus. Without a query, a
    # per-century histogram of dated documents; WITH a text query, "plot this
    # word across centuries" — how many dated documents attest the term in each
    # century. Composes with --lang/--license/--from/--to/--place.
    #
    # == Document-grained, bucketed by earliest year (the reviewed bias, stated)
    #
    # The count is per DOCUMENT (a document attests the term or it doesn't). A
    # ranged document is bucketed in its not_before (earliest possible) century
    # only — deterministic, no fake midpoint, no double-counting — which the
    # fable review flagged as a systematic earlier-shift for HGV's numerous
    # precision="low" century-ranges. Honesty over hiding it: +multi_century+
    # counts the placed documents whose range spans two centuries, so the
    # CLI prints "N span two centuries".
    #
    # A range over two centuries, a work dated only by its author's era (the
    # TLG canon's fragments, testimonia, spurious and doubtful works) and a
    # document config/century_placement.yml names are counted in NO century
    # (Store::CenturyPlacement): +unplaced+ is their row, kept apart from
    # the centuries and counted in the totals, so no document is lost.
    #
    # == Words and the rate per million
    #
    # For a query of one word, or one prefix (στρατηγ*), each century also
    # carries the matching WORDS — every token of the full-text index the
    # term (or prefix) names, read from the index's per-token record
    # (fts5vocab, instance grain), a word repeated in a passage counted each
    # time — and the rate per million words: those words ÷ every word of
    # the dated documents of that century in the same language and licence
    # (Store::CenturyWords, the precompiled denominator) × 1,000,000. Both
    # sides are counted by the index's one tokenizer and bucketed by the
    # same dated rows (Store::CenturyWords.dated_dataset). The rate is left
    # out, with the reason in +rate+, when the denominator is not built,
    # when the query is more than one word, or under --place (the
    # denominator is not kept by place); under a date window a century the
    # window cuts carries no rate (its denominator is the whole century).
    #
    # == Counting
    #
    # A one-word query's words and documents are counted per document in
    # grouped SQL (Query::CenturyCounts) when that gives the same answer
    # as reading the matching passages; otherwise, and for every other
    # query, the matching passages are read (#restrict_to_term,
    # #word_counts).
    #
    # The signed century index (Nabu::Timeline) is the bucket key AND the
    # chronological sort key (-2 < -1 < 1 < 2 = 2c BCE, 1c BCE, 1c CE, 2c CE),
    # so buckets need only be sorted by index.
    class Century
      # One century's tally: signed index, human label, document count; with
      # a rate, the matching words and the century's words (+denominator+).
      Bucket = Data.define(:index, :label, :documents, :words, :denominator) do
        def initialize(index:, label:, documents:, words: nil, denominator: nil)
          super
        end

        # Matching words per million words of the century; nil without both.
        def per_million
          return nil if words.nil? || denominator.nil? || !denominator.positive?

          words * 1_000_000.0 / denominator
        end
      end

      # The histogram + the honest denominators. +query+ echoes the term when
      # one was given (nil otherwise); +multi_century+ is the earlier-shift note.
      # +rate+ says whether the per-million column is given: :given, or why
      # not — :unbuilt (no word counts yet), :phrase (more than one word),
      # :place (no denominator by place); nil without a query. +terms+ are
      # the folded words counted (a trailing * marks a prefix).
      # +reference_works+: the modern reference works about the language
      # asked for (Query::ReferenceWorks) left out of the count.
      # +year_zero+: the documents left out because a date row names year 0,
      # which the timeline does not have (Nabu::Timeline: signed historical
      # years, 1 BCE = -1, 1 CE = +1) — bad upstream data, counted.
      # +unplaced+: the row of the documents counted in no century
      # (Store::CenturyPlacement), a Bucket keyed UNPLACED, or nil when
      # there are none.
      Result = Data.define(:buckets, :total_documents, :multi_century, :query, :rate, :terms, :reference_works,
                           :year_zero, :unplaced) do
        def initialize(buckets:, total_documents:, multi_century:, query:, rate: nil, terms: [], reference_works: 0,
                       year_zero: 0, unplaced: nil)
          super
        end

        def words = rows.sum { |bucket| bucket.words.to_i }

        # The centuries, then the row of the documents placed in none.
        def rows = unplaced ? buckets + [unplaced] : buckets
      end

      UNPLACED = Store::CenturyPlacement::UNPLACED

      # The dated rows placed: +pairs+ the (document, century key) pairs —
      # a document counts once per century its rows name, and under
      # UNPLACED when the rule places it nowhere or every row of it is too
      # wide; +documents+ every dated document; +spanning+ those a placed
      # row spans two centuries of; +zero+ those a row of year 0 names.
      Placements = Data.define(:pairs, :documents, :spanning, :zero)

      # Passage-id slices for the IN lookup (SQLite bound-variable ceiling), the
      # vocab/parallels precedent.
      # const: SQLite bound-parameter comfort, not a corpus claim
      SLICE = 500

      # const: the share of a word's words under which moved languages are read narrowed — a speed choice
      MOVED_SHARE = 0.1

      # One folded word, optionally a prefix: what the index stores as a token.
      WORD = /\A[\p{L}\p{M}\p{N}]+\*?\z/

      # The upper bound of a prefix range: sorts after every token the
      # prefix begins (SQLite compares the UTF-8 bytes).
      PREFIX_END = "\u{10FFFF}"

      # The per-token view of the full-text index, created per connection.
      VOCAB_TABLE = :century_vocab

      # +counting+: options for Query::CenturyCounts (workers:,
      # fork_floor:); empty takes its defaults. +moved_share+: #moved_words'
      # choice (the same answer either way).
      def initialize(catalog:, fulltext: nil, counting: {}, moved_share: MOVED_SHARE)
        @catalog = catalog
        @fulltext = fulltext
        @counting = counting
        @moved_share = moved_share
      end

      # +tier+ (Query::TierScope::Scope, nil = the whole library): the
      # dated documents counted, and the words the rate divides by, are
      # the tier's — a document's tier is its source's. The terms counted
      # ahead (Store::CenturyTermWords) keep their rows per source, so
      # under a tier that narrows the tier's sources are read from the
      # table and the others left out (#sources_ahead); a table without
      # its source column is not read under a tier.
      #
      # +lang+ is folded through the reader's alias table
      # (Query::LanguageAliases), as search folds it: every read below
      # takes every stored code of the language (`eng` reaches the `en` of
      # the TCP libraries), the tables keyed by the stored code included.
      def run(query: nil, lang: nil, license: nil, from: nil, to: nil, place: nil, tier: nil)
        @references = ReferenceWorks.ids(@catalog, lang)
        @unplaced = Store::CenturyPlacement.unplaced_ids(@catalog)
        lang &&= LanguageAliases.variants(lang)
        @left_out = Set.new
        @tier_sources = tier_sources(tier)
        dated = -> { dated_documents(lang: lang, license: license, from: from, to: to, place: place) }
        term = query.to_s.strip
        return left_out(build_result(without_references(dated.call), nil)) if term.empty?

        terms = word_terms(term)
        rate = rate_status(terms, place: place)
        if rate == :given && from.nil? && to.nil?
          ahead = counted_ahead(term, terms, lang: lang, license: license)
          return left_out(ahead) if ahead
        end

        rows = nil
        counted = (counts.document_words(terms, lang: lang) { rows = dated.call } if rate == :given)
        rows ||= dated.call
        all_rows = rows
        rows = if counted
                 rows.select { |row| counted.key?(row.fetch(:document_id)) }
               else
                 restrict_to_term(rows, term, lang: lang)
               end
        rows = without_references(rows)
        return left_out(build_result(rows, term).with(rate: rate, terms: terms || [])) unless rate == :given

        words = words_by_century(rows, counted || word_counts(terms, lang: lang))
        denominators = less_references(denominators(lang: lang, license: license), all_rows, lang: lang)
        left_out(build_result(rows, term, words: words, denominators: denominators, window: [from, to])
          .with(rate: rate, terms: terms))
      end

      private

      # +rows+ less those of the modern reference works about the language
      # asked for (Query::ReferenceWorks), which are remembered for the
      # count the result carries.
      def without_references(rows)
        return rows if @references.empty?

        modern = Set.new
        rows.each do |row|
          id = row.fetch(:document_id)
          if @references.include?(id) && ReferenceWorks.modern?(row.fetch(:not_before) || row.fetch(:not_after))
            modern << id
          end
        end
        @left_out.merge(modern)
        rows.reject { |row| modern.include?(row.fetch(:document_id)) }
      end

      def left_out(result) = result.with(reference_works: @left_out.size)

      # The century denominators less the words of the reference works
      # left out (read from the index's size record of their passages, the
      # denominator's own count), so the rate divides by the language's
      # texts only.
      def less_references(denominators, rows, lang:)
        excluded = rows.select { |row| @left_out.include?(row.fetch(:document_id)) }
        return denominators if excluded.empty? || @fulltext.nil?

        words = document_sizes(excluded.map { |row| row.fetch(:document_id) }.uniq, lang: lang)
        less = words_by_century(excluded, words)
        denominators.to_h { |century, n| [century, [n.to_i - less.fetch(century, 0), 0].max] }
      end

      # { document_id => words of its live passages in +lang+ } by the
      # index's size record (the first varint of each passage's sz).
      def document_sizes(document_ids, lang:)
        passages = @catalog[:passages].where(document_id: document_ids, withdrawn: false)
        passages = passages.where(language: lang) if lang
        owner = passages.select_hash(:id, :document_id)
        owner.keys.each_slice(SLICE).with_object(Hash.new(0)) do |slice, sizes|
          @fulltext[:passages_fts_docsize].where(id: slice).select_map(%i[id sz]).each do |id, sz|
            sizes[owner.fetch(id)] += first_varint(sz.to_s.b)
          end
        end
      end

      # A SQLite varint (big-endian 7-bit groups, the high bit marking a
      # following byte).
      def first_varint(bytes)
        value = 0
        bytes.each_byte do |byte|
          value = (value << 7) | (byte & 0x7F)
          return value if byte < 0x80
        end
        value
      end

      # The answer read from the terms counted ahead
      # (Store::CenturyTermWords) — one word, no date window or place, the
      # word a token the index stores as typed, and every source moved
      # since the build unable to change the answer
      # (Store::CenturyTermWords.answers?); nil otherwise (the word is
      # counted now).
      def counted_ahead(query, terms, lang:, license:)
        return nil unless terms.one? && !terms.first.end_with?("*")
        return nil unless Store::CenturyTermWords.listed(@catalog, terms.first)
        return nil unless counts.same_tokens?(terms)
        return sources_ahead(query, terms, lang: lang, license: license) unless @references.empty? && @tier_sources.nil?

        unless ahead_answers?(lang)
          by_source = sources_ahead(query, terms, lang: lang, license: license)
          return by_source if by_source

          return lang ? nil : partly_ahead(query, terms, license: license)
        end

        buckets, totals = Store::CenturyTermWords.read(@catalog, terms.first, lang: lang, license: license)
        ahead_result(query, terms, buckets, totals, lang: lang, license: license)
      end

      # Store::CenturyTermWords.answers? for every code of the language.
      def ahead_answers?(codes)
        return Store::CenturyTermWords.answers?(@catalog, lang: nil) if codes.nil?

        codes.all? { |code| Store::CenturyTermWords.answers?(@catalog, lang: code) }
      end

      def ahead_result(query, terms, buckets, (total, spanning), lang:, license:, whole: nil)
        whole ||= denominators(lang: lang, license: license)
        ordered = buckets.sort.map do |index, (documents, words)|
          Bucket.new(index: index, label: Store::CenturyPlacement.label(index), documents: documents.to_i,
                     words: words.to_i, denominator: whole[index]&.to_i)
        end
        unplaced, placed = ordered.partition { |bucket| bucket.index == UNPLACED }
        Result.new(buckets: placed, total_documents: total, multi_century: spanning, query: query,
                   rate: :given, terms: terms, unplaced: unplaced.first)
      end

      # A question while sources moved since the build, or over a language
      # the library files reference works under (Query::ReferenceWorks),
      # from rows kept per source (Store::CenturyTermWords.per_source?):
      # every other source's rows are read from the table, and the
      # documents of the moved sources and of the sources holding those
      # reference works alone are counted now, the reference works then
      # left out as the question-time count leaves them out (with a language, only their
      # passages in the document's own language, as the table counts
      # them). A document has one source, so the two parts are disjoint and
      # their sums are the question-time answer. Nil (counted otherwise)
      # when the moved sources cannot be read apart: a document of no
      # language among them, or an index without its source column.
      # Under a tier that narrows, the sources outside it are neither read
      # from the table nor counted now.
      def sources_ahead(query, terms, lang:, license:)
        return nil unless Store::CenturyTermWords.per_source?(@catalog, terms.first)

        moved = Store::CenturyTermWords.stale_sources(@catalog) or return nil
        outside = outside_tier
        ids = (moved.keys | reference_sources) - outside
        languages = lang || moved_holdings(ids) or return nil
        slugs = @catalog[:sources].where(id: ids).select_map(:slug)
        words = counts.document_words_within(terms, sources: slugs, languages: languages,
                                                    same_language: !lang.nil?) or return nil
        buckets, (total, spanning) = Store::CenturyTermWords.read(@catalog, terms.first, lang: lang, license: license,
                                                                                         except_sources: ids | outside)
        rows = without_references(moved_rows(words.keys, languages, license: license))
        live = build_result(rows, query, words: words_by_century(rows, words))
        merged = buckets.transform_values { |documents, n| [documents.to_i, n.to_i] }
        live.rows.each do |bucket|
          documents, n = merged.fetch(bucket.index, [0, 0])
          merged[bucket.index] = [documents + bucket.documents, n + bucket.words]
        end
        whole = denominators(lang: lang, license: license)
        whole = less_references(whole, moved_rows(@left_out.to_a, languages, license: license), lang: lang)
        ahead_result(query, terms, merged, [total + live.total_documents, spanning + live.multi_century],
                     lang: lang, license: license, whole: whole)
      end

      # The ids of the sources holding the reference works left out.
      def reference_sources
        return [] if @references.empty?

        @catalog[:documents].where(id: @references.to_a).distinct.select_map(:source_id)
      end

      # The document languages the moved sources hold now and held at the
      # build, or nil when one holds a document of no language.
      def moved_holdings(ids)
        held = Store::CenturyTermWords.holding(@catalog, ids) or return nil
        stamped = Store::CenturyTermWords.stale_sources(@catalog).values_at(*ids).compact.flatten
        languages = (held.values.flatten + stamped).uniq
        languages.include?("") ? nil : languages
      end

      # A question without a language while sources moved since the
      # build: the rows of every document language no moved source touches
      # are read from the table, and the documents of the moved languages
      # (Store::CenturyTermWords.moved_languages) are counted now. A
      # document has one language, so the two parts are disjoint and their
      # sums are the question-time answer. Nil (the whole word counted now)
      # when the parts cannot be told apart.
      def partly_ahead(query, terms, license:)
        moved = Store::CenturyTermWords.moved_languages(@catalog) or return nil
        words = moved_words(terms, moved) or return nil

        buckets, (total, spanning) = Store::CenturyTermWords.read(@catalog, terms.first, lang: nil, license: license,
                                                                                         except: moved)
        rows = moved_rows(words.keys, moved, license: license)
        live = build_result(rows, query, words: words_by_century(rows, words))
        merged = buckets.transform_values { |documents, n| [documents.to_i, n.to_i] }
        live.rows.each do |bucket|
          documents, n = merged.fetch(bucket.index, [0, 0])
          merged[bucket.index] = [documents + bucket.documents, n + bucket.words]
        end
        ahead_result(query, terms, merged, [total + live.total_documents, spanning + live.multi_century],
                     lang: nil, license: license)
      end

      # { document_id => words } for (at least) every document of the
      # +moved+ languages: when they held a small share of the word at the
      # build, through the index's MATCH narrowed to the sources holding
      # them (CenturyCounts#document_words_within); otherwise the whole
      # word's grouped count, its other documents left out by the dated
      # rows read for the moved languages (#moved_rows).
      def moved_words(terms, moved)
        if Store::CenturyTermWords.share(@catalog, terms.first, moved) <= @moved_share
          holders = Store::CenturyTermWords.holders(@catalog, moved) or return nil
          counts.document_words_within(terms, sources: holders, languages: moved)
        else
          counts.document_words(terms, lang: nil)
        end
      end

      # The dated rows of +document_ids+ whose language is one of +moved+
      # (of +license+ when given).
      def moved_rows(document_ids, moved, license:)
        axes = Sequel[:document_axes]
        document_ids.each_slice(SLICE).flat_map do |ids|
          ds = Store::CenturyWords.dated_dataset(@catalog)
                                  .where(axes[:document_id] => ids, Sequel[:documents][:language] => moved)
          ds = ds.where(Store::CenturyWords.license_expr => license) if license
          ds.select(axes[:document_id].as(:document_id), axes[:not_before].as(:not_before),
                    axes[:not_after].as(:not_after)).all
        end
      end

      # The counted path (Query::CenturyCounts): per-document words in
      # grouped SQL, or nil when it cannot give the same answer and the
      # matching passages are read instead.
      def counts
        CenturyCounts.new(catalog: @catalog, fulltext: @fulltext, **@counting)
      end

      # Every dated, visible document as { document_id, not_before, not_after },
      # with the optional language/license/date/place filters applied on the
      # dated rows Store::CenturyWords buckets (one table, so no correlated
      # EXISTS needed here). DOCUMENT-grain rows only: a chronicle's
      # passage-grain annal rows (P16-3) would count one document dozens of
      # times in a histogram labelled "documents" — its document-grain
      # envelope row represents it here instead. Upstream dates only
      # (P122-1): silver estimates never enter the diachrony.
      def dated_documents(lang:, license:, from:, to:, place:)
        axes = Sequel[:document_axes]
        ds = Store::CenturyWords.dated_dataset(@catalog)
        ds = ds.where(Sequel[:documents][:language] => lang) if lang
        ds = ds.where(Store::CenturyWords.license_expr => license) if license
        ds = ds.where(CatalogJoin.window_match(axes, from: from, to: to)) if from || to
        ds = ds.where(Sequel.ilike(axes[:place_name], place)) if place
        ds = in_tier(ds, Sequel[:documents][:source_id])
        ds.select(axes[:document_id].as(:document_id),
                  axes[:not_before].as(:not_before),
                  axes[:not_after].as(:not_after)).all
      end

      # The ids of the sources a narrowing tier leaves out ([] without one).
      def outside_tier
        mode, ids = @tier_sources
        case mode
        when :exclude then ids
        when :only then @catalog[:sources].exclude(id: ids).select_map(:id)
        else []
        end
      end

      # [:exclude | :only, source ids] for a tier that narrows, else nil.
      def tier_sources(tier)
        return nil unless tier&.narrowing?

        if (excluded = tier.filters[:exclude_sources])
          [:exclude, @catalog[:sources].where(slug: excluded).select_map(:id)]
        else
          [:only, @catalog[:sources].where(slug: tier.filters.fetch(:only_sources)).select_map(:id)]
        end
      end

      # +dataset+ kept to the tier's sources by +column+ (a source id).
      def in_tier(dataset, column)
        mode, ids = @tier_sources
        case mode
        when :exclude then ids.empty? ? dataset : dataset.exclude(column => ids)
        when :only then dataset.where(column => ids)
        else dataset
        end
      end

      # Keep only timeline rows whose document attests the term (any live passage,
      # language-scoped, matches the folded FTS query).
      def restrict_to_term(rows, term, lang:)
        matching = matching_document_ids(term, lang: lang)
        rows.select { |row| matching.include?(row.fetch(:document_id)) }
      end

      # The set of document_ids with a live passage matching the folded query —
      # the same fold-both-sides FTS contract as Search, unbounded (a histogram
      # needs every match, not a page).
      def matching_document_ids(term, lang:)
        return Set.new if @fulltext.nil?

        variants = Nabu::Normalize.query_forms(term)
        return Set.new if variants.first.strip.empty?

        match = variants.one? ? variants.first : variants.map { |v| "(#{v})" }.join(" OR ")
        passage_ids = @fulltext[Store::Indexer::TABLE]
                      .where(Sequel.lit("passages_fts MATCH ?", match))
                      .select_map(Store::Indexer.fts_passage_id_expression(@fulltext))
        document_ids_for(passage_ids, lang: lang)
      end

      def document_ids_for(passage_ids, lang:)
        ids = Set.new
        passage_ids.each_slice(SLICE) do |slice|
          ds = @catalog[:passages]
               .where(Sequel[:passages][:id] => slice, Sequel[:passages][:withdrawn] => false)
          ds = ds.where(Sequel[:passages][:language] => lang) if lang
          ds.select_map(:document_id).each { |id| ids << id }
        end
        ids
      end

      # -- the rate per million ---------------------------------------------

      # The tokens a one-word (or one-prefix) query names, one per fold
      # variant, each as the index stores it — folded by the index's own
      # tokenizer (Store::Fts5Tokens: a final ς is stored as σ), so the
      # per-token record is read for the tokens the MATCH finds; nil for
      # anything else (a phrase, several words, an operator, a word the
      # tokenizer splits).
      def word_terms(term)
        variants = Nabu::Normalize.query_forms(term).map(&:strip).uniq
        return nil unless variants.all? { |variant| WORD.match?(variant) }

        stems = variants.map { |variant| variant.chomp("*") }
        folded = index_tokens(stems)
        return nil if folded.any?(&:nil?)

        variants.zip(folded).map { |variant, token| variant.end_with?("*") ? "#{token}*" : token }.uniq
      end

      def index_tokens(words)
        tokens = Store::Fts5Tokens.new
        begin
          tokens.fold(words)
        ensure
          tokens.close
        end
      end

      def rate_status(terms, place:)
        return :phrase if terms.nil?
        return :place if place
        return :unbuilt if @fulltext.nil? || !Store::CenturyWords.built?(@catalog)
        # Words counted under the earlier rule (a range in its earliest
        # century) would divide this count by another: no rate, and no
        # term read ahead (counted under the same earlier rule).
        return :earlier unless Store::CenturyWords.placed?(@catalog, @unplaced)

        :given
      end

      # { document_id => matching words } — every index token the terms
      # name, in live passages (of +lang+ when given).
      def word_counts(terms, lang:)
        by_passage = passage_word_counts(terms)
        counts = Hash.new(0)
        by_passage.keys.each_slice(SLICE) do |slice|
          ds = @catalog[:passages].where(id: slice, withdrawn: false)
          ds = ds.where(language: lang) if lang
          ds.select_map(%i[id document_id]).each { |id, document_id| counts[document_id] += by_passage.fetch(id) }
        end
        counts
      end

      # { passage_id => matching tokens } from the index's per-token record
      # (the text column only; the language and source columns hold
      # sentinel tokens). Contentless identity: the instance's doc is the
      # passage id.
      def passage_word_counts(terms)
        @fulltext.synchronize do
          @fulltext.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{VOCAB_TABLE} " \
                        "USING fts5vocab(main, #{Store::Indexer::TABLE}, instance)")
          @fulltext[Sequel[:temp][VOCAB_TABLE]]
            .where(col: "text_normalized")
            .where(Sequel.|(*terms.map { |term| term_condition(term) }))
            .group(:doc)
            .select_hash(:doc, Sequel.function(:count).*.as(:words))
        end
      end

      def term_condition(term)
        return Sequel.expr(term: term) unless term.end_with?("*")

        prefix = term.chomp("*")
        Sequel.&(Sequel.expr(:term) >= prefix, Sequel.expr(:term) < "#{prefix}#{PREFIX_END}")
      end

      # { century index => matching words }: each document's words in every
      # century one of its dated rows names (two rows in one century count
      # once — the denominator's rule).
      def words_by_century(rows, counts)
        placements(rows).pairs.each_with_object(Hash.new(0)) do |(document_id, century), words|
          words[century] += counts.fetch(document_id, 0)
        end
      end

      # The dated rows placed (Store::CenturyPlacement; Placements).
      def placements(rows)
        pairs = Set.new
        documents = Set.new
        spanning = Set.new
        zero = Set.new
        wide = Set.new
        rows.each do |row|
          nb = row.fetch(:not_before)
          na = row.fetch(:not_after)
          year = nb || na
          next if year.nil?

          id = row.fetch(:document_id)
          next zero << id if nb&.zero? || na&.zero?

          documents << id
          next wide << id if @unplaced.include?(id) || Store::CenturyPlacement.too_wide?(nb, na)

          pairs << [id, Nabu::Timeline.century_index(year)]
          spanning << id if nb && na && Nabu::Timeline.century_index(nb) != Nabu::Timeline.century_index(na)
        end
        placed = pairs.to_set(&:first)
        wide.each { |id| pairs << [id, UNPLACED] unless placed.include?(id) }
        Placements.new(pairs: pairs, documents: documents, spanning: spanning, zero: zero)
      end

      # { century index => words } of the precompiled denominator, in the
      # numerator's language and licence.
      def denominators(lang:, license:)
        ds = @catalog[Store::CenturyWords::TABLE]
        ds = ds.where(language: lang, document_language: lang) if lang
        ds = ds.where(license_class: license) if license
        ds = in_tier(ds, :source_id)
        ds.group(:century).select_hash(:century, Sequel.function(:sum, :words).as(:words))
      end

      # A century wholly inside the window (or no window): its denominator
      # covers what the window kept.
      def whole_century?(index, window)
        from, to = window
        return from.nil? && to.nil? if index == UNPLACED

        first = index.positive? ? ((index - 1) * 100) + 1 : index * 100
        last = index.positive? ? index * 100 : ((index + 1) * 100) - 1
        (from.nil? || from <= first) && (to.nil? || last <= to)
      end

      # A document counts once per century its rows name (several date rows
      # in one century are one document there) and once in the total; it
      # spans centuries when any of its rows does.
      def build_result(rows, query, words: nil, denominators: nil, window: [nil, nil])
        placed = placements(rows)
        buckets = placed.pairs.each_with_object(Hash.new(0)) { |(_, index), counts| counts[index] += 1 }
        ordered = buckets.sort_by { |index, _| index }.map do |index, n|
          denominator = denominators && whole_century?(index, window) ? denominators[index]&.to_i : nil
          Bucket.new(index: index, label: Store::CenturyPlacement.label(index), documents: n,
                     words: words&.fetch(index, 0), denominator: denominator)
        end
        unplaced, centuries = ordered.partition { |bucket| bucket.index == UNPLACED }
        Result.new(buckets: centuries, total_documents: placed.documents.size, multi_century: placed.spanning.size,
                   query: query, year_zero: (placed.zero - placed.documents).size, unplaced: unplaced.first)
      end
    end
  end
end
