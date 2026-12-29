# frozen_string_literal: true

require_relative "../errors"
require_relative "../normalize"
require_relative "../store/indexer"
require_relative "../store/fts5_tokens"
require_relative "../store/tier_runs"
require_relative "../store/source_words"
require_relative "catalog_join"
require_relative "language_aliases"

module Nabu
  module Query
    # The part of the library a word count is taken over, for the word
    # commands (`collocates`, `keywords`): a language, a source, both, or one
    # document, under an index tier and a date window — and the counts read
    # inside it, in the full-text index's own unit.
    #
    # == A word is the index's token
    #
    # Every count here is of the tokens passages_fts stores: a passage's
    # stored search form (passages.text_search, what the Indexer feeds the
    # index) cut and folded by the index's own tokenizer (Store::Fts5Tokens,
    # `unicode61 remove_diacritics 2`), and a typed word is folded the same
    # way (Normalize.search_form, then the tokenizer). So the passages a word
    # is counted in are the ones `search WORD --count` counts, and a size is
    # the index's own record of how many tokens a passage holds
    # (passages_fts_docsize).
    #
    # == What is exact, and what is read through a sample
    #
    # - The passages carrying a word (#term_ids) and their number: exact —
    #   one MATCH of the word with the scope's language and source tokens.
    # - A word's occurrences in the scope (#term_count): exact — the index's
    #   per-token record (fts5vocab, instance grain) of the word, kept to
    #   the scope's passages. Its cost grows with the word's occurrences in
    #   the whole library (measured 2026-12-28 on the live index: μῆνιν
    #   0.00 s, λόγος 0.05 s, καί 2.1 s), so the commands ask it of the
    #   words that are not common in the scope.
    # - The scope's passages and words (#passage_count, #size): exact when
    #   the scope's passages number READ_WHOLE or fewer, or the scope is a
    #   language or source the index can count (a passage count is one
    #   index count; the words are each passage's size record — 0.01 s for
    #   Gothic, 0.3 s for a source of 416,000 passages, 27 s cold for the
    #   5.7 million Greek passages, measured the same day). Past
    #   SIZE_EXACT passages the words are estimated: the passages counted
    #   exactly, times the mean size of a seeded sample of them — said so.
    # - A seeded sample of the scope's passages (#sample): uniform. Passage
    #   ids are drawn at random over the id ranges of the sources the scope
    #   can hold (the tier table's runs), and kept when the catalogue puts
    #   the passage in the scope (language, source, tier, date window) — so
    #   no list of millions of ids is read. The same seed over the same
    #   library draws the same passages.
    #
    # A date window is read on the catalogue (the document's dated rows,
    # as every search filter reads it), so under one the passages of a word
    # are checked there too, and the scope's own size comes from a sample.
    #
    # == Sizes from the prepared table
    #
    # Where Store::SourceWords is built and every source of the scope is
    # as it was counted, a language scope's words (no date window) are
    # read from it — exact, whatever the scope's size. Otherwise they are
    # read as above.
    #
    # == Copies are counted once
    #
    # A language scope (no source, no document named) leaves out the
    # passages Store::SourceWords keeps as copies of a text the scope
    # holds already — the work registry's other editions of a work, the
    # same-sentence copies that are not the counted ones — whenever the
    # source copied is inside the scope too. Every count here is then of
    # the text once: the passages carrying a word, its occurrences, the
    # scope's passages and words, the sample. A source that moved since
    # the table was built is read as it stands, copies and all. A scope
    # that names a source or a document reads every passage of it: the
    # reader asked for that holding.
    class WordScope
      INSTANCE_TABLE = :word_scope_instances
      DOCSIZE_TABLE = :passages_fts_docsize
      LANGUAGE_INDEX = :passages_language_index

      # const: scope passages read and tokenized whole instead of sampled — a speed choice (about 1 s of tokenizing)
      READ_WHOLE = 2_000
      # const: scope passages whose words are summed from the size record — a speed choice (about 0.3 s per 400,000)
      SIZE_EXACT = 500_000
      # const: ids read per statement (SQLite bound-parameter comfort)
      SLICE = 2_000
      # const: draws per sampling round, as a multiple of the passages still wanted — a speed choice
      PROBE_FACTOR = 4
      # const: the id gap inside which the language index is read as one range — a speed choice
      STRETCH_GAP = 256
      # const: consecutive ids drawn together from each random point — a speed choice (cold pages read once)
      BLOCK = 50
      # const: sampling rounds before a sample is taken as it stands — a speed choice
      PROBE_ROUNDS = 12

      # const: scope samples kept in the process for reuse (a server asks one scope again) — a memory choice
      MEMO_SIZE = 8
      # const: passages read per shown word to find how it is written — a speed choice
      SPELLING_READS = 12
      # One written word of a passage's text (the tokenizer's letters, marks and numbers).
      WORD = /[\p{L}\p{M}\p{N}\p{Co}]+/

      # The copies a language scope leaves out (class note): +ranges+ the
      # merged runs of passage ids, ascending; +passages+ and +words+ what
      # the index holds inside them.
      Copies = Data.define(:ranges, :passages, :words)

      # The copies line of a scope that leaves no copy out.
      COPIES_COUNTED = "a text held in several sources is counted in each of them (the list of copies is " \
                       "not built yet); name a source to read one"
      COPIES_NAMED = "every passage of the named holding is counted, copies of texts held elsewhere included"

      # How a number was read: +value+, and whether it is exact.
      Count = Data.define(:value, :exact)

      # A seeded sample of the scope read into the index's tokens: +ids+
      # (ascending), +streams+ { id => tokens }, +complete+ false when a
      # deadline stopped the drawing or the reading early (then it is a
      # smaller sample, still uniform, and never kept for reuse).
      class Sample
        attr_reader :ids, :streams

        def initialize(streams, complete:)
          @streams = streams
          @ids = streams.keys.sort
          @complete = complete
        end

        def complete? = @complete

        def size = @ids.size

        def empty? = @ids.empty?

        # { token => occurrences in the sample }
        def frequency
          @frequency ||= Hash.new(0).tap do |counts|
            @streams.each_value { |stream| stream.each { |token| counts[token] += 1 } }
          end
        end
      end

      # The samples and scope counts kept in this process, keyed by the
      # library's state (its databases and their highest ids) and the
      # scope: a reader asking the same scope twice — the assistant's
      # server, a script — reads its sample once.
      @memo = {}
      @memo_lock = Mutex.new

      class << self
        def memo(key)
          @memo_lock.synchronize { return @memo[key] if @memo.key?(key) }
          value = yield
          @memo_lock.synchronize do
            @memo.delete(@memo.keys.first) while @memo.size >= MEMO_SIZE
            @memo[key] = value
          end
          value
        end

        def memo_peek(key) = @memo_lock.synchronize { @memo[key] }

        def forget! = @memo_lock.synchronize { @memo.clear }
      end

      attr_reader :language, :source, :document, :from, :to, :tier_scope

      # +lang+ a language code (its aliases read with it), +source+ a slug,
      # +document+ a document urn, +from+/+to+ signed years, +tier_scope+ a
      # bounded Query::TierScope::Scope (nil: the whole library).
      def initialize(catalog:, fulltext:, lang: nil, source: nil, document: nil, from: nil, to: nil, tier_scope: nil)
        @catalog = catalog
        @fulltext = fulltext
        @language = lang
        @languages = lang ? LanguageAliases.variants(lang) : nil
        @source = source
        @document = document
        @from = from
        @to = to
        @tier_scope = source || document ? nil : tier_scope
        @tokens = Store::Fts5Tokens.new
        @join = Joiner.new(catalog)
        check!
      end

      def close = @tokens.close

      # The databases its counts read (Query::Deadline#guard interrupts them).
      def databases = [@catalog, @fulltext]

      # A document scope, or one small enough to be read whole.
      def document? = !@document.nil?

      def dated? = !(@from.nil? && @to.nil?)

      # Whether the last #sample or #texts stopped at its deadline.
      def cut? = @cut == true

      # The folded index token of a typed word, or nil when the tokenizer
      # makes more or less than one token of it.
      def fold(word)
        form = Nabu::Normalize.search_form(word.to_s, language: @language || "und")
        @tokens.fold([form]).first
      end

      # The indexed token streams of passages' stored search forms.
      def streams(texts) = @tokens.streams(texts)

      # { id => stored search form } of +ids+ (live passages only), read by
      # the passages' primary key — the cheapest stored text: the full-text
      # index is contentless and keeps no text. Past +deadline+ the
      # passages read so far are returned.
      def texts(ids, deadline: nil, per: SLICE)
        out = {}
        @cut = false
        ids.each_slice(per) do |slice|
          break @cut = true if deadline&.expired? && !out.empty?

          @catalog[:passages].where(id: slice, withdrawn: false).select(:id, :text_search)
                             .each { |row| out[row[:id]] = row[:text_search].to_s }
        end
        out
      end

      # The passages in scope that carry +term+ (a folded token), ascending.
      def term_ids(term)
        return document_ids.select { |id| document_terms(id).include?(term) } if document?

        ids = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", match(term)))
                                              .select_map(Sequel.lit("rowid")).sort
        ids = keep_by_runs(ids) if @tier_scope&.narrowing?
        drop_copies(dated? ? catalog_keep(ids) : ids)
      end

      # The occurrences of +term+ in scope (Count, exact).
      def term_count(term)
        return Count.new(value: document_streams.sum { |stream| stream.count(term) }, exact: true) if document?

        ranged = copies ? nil : ranged_count(term)
        Count.new(value: ranged || instances(term).values.sum, exact: true)
      end

      # The passages in scope carrying +term+, counted on the index (no
      # date window; with copies left out, the passages are read).
      def term_passage_count(term)
        document? || copies ? term_ids(term).size : index_count(term)
      end

      # Whether this scope leaves copies out (class note).
      def copies? = !copies.nil?

      # What the counts do with copies of one text, in one sentence for
      # the reader.
      def copies_note
        return COPIES_NAMED unless fold_copies?
        return COPIES_COUNTED unless copies

        held = dated? ? "the passages" : "#{thousands(copies.passages)} passages"
        "#{held} that copy a text the scope holds already (another edition of a work, a treebank's copy " \
          "of a sentence) are left out: each text is counted once"
      end

      # The copies this scope leaves out (Copies), or nil: a scope naming a
      # source or a document, or a library where Store::SourceWords is not
      # built.
      def copies
        return @copies if defined?(@copies)

        @copies = load_copies
      end

      # +ids+ (ascending) less the copies the scope leaves out.
      def drop_copies(ids)
        ranges = copies&.ranges
        return ids if ranges.nil? || ranges.empty? || ids.empty?

        Store::SourceWords.outside(ids, ranges)
      end

      # { folded token => its commonest written form } for +tokens+, read
      # from the passages of +streams+ ({ passage id => token stream })
      # that hold it — at most SPELLING_READS passages a token. A word the
      # passages read never write as one token keeps its folded form.
      def spellings(tokens, streams, per: SPELLING_READS)
        wanted = tokens.to_set
        picked = Hash.new { |hash, key| hash[key] = [] }
        streams.each do |id, stream|
          stream.uniq.each { |token| picked[token] << id if wanted.include?(token) && picked[token].size < per }
        end
        written = written_forms(picked.values.flatten.uniq, wanted)
        tokens.to_h do |token|
          forms = written[token]
          best = forms&.max_by { |form, count| [count, form == form.downcase ? 1 : 0, form] }
          [token, best ? Nabu::Normalize.nfc(best.first) : token]
        end
      end

      # The scope's live passages (Count).
      def passage_count
        @passage_count ||= self.class.memo([*memo_key, :passages]) do
          if document?
            Count.new(value: document_ids.size, exact: true)
          elsif dated?
            Count.new(value: copies ? all_ids.size : catalog_scope.count, exact: true)
          else
            Count.new(value: (kept_passages || index_count) - copies&.passages.to_i, exact: true)
          end
        end
      end

      # The scope's running words (Count): exact up to SIZE_EXACT passages
      # (class note), else the passages times a seeded sample's mean size.
      def size(sample_ids: nil)
        @size ||= self.class.memo([*memo_key, :size, sample_ids&.hash]) do
          count = passage_count.value
          table = table_size
          if table
            table
          elsif count <= SIZE_EXACT
            Count.new(value: words(all_ids), exact: true)
          else
            ids = sample_ids || sample(READ_WHOLE, seed: 0)
            mean = ids.empty? ? 0 : words(ids).fdiv(ids.size)
            Count.new(value: (mean * count).round, exact: false)
          end
        end
      end

      # Every passage id in scope (used where the scope is small).
      def all_ids
        return document_ids if document?
        return drop_copies(catalog_scope.select_map(Sequel[:passages][:id]).sort) if dated?

        drop_copies(keep(scope_ids))
      end

      # +n+ passages of the scope drawn at random with +seed+ (all of them
      # when it holds n or fewer), ascending.
      # Past +deadline+ the passages drawn so far are returned.
      def sample(wanted, seed:, deadline: nil)
        @cut = false
        return all_ids if passage_count.value <= wanted
        # A document's passages are listed whole (#document_ids): drawn from
        # that list, never probed for across the library's id ranges, which
        # are placed by language and source — neither of which a document
        # scope names.
        return document_ids.sample(wanted, random: ::Random.new(seed)).sort if document?

        probe(wanted, ::Random.new(seed), deadline)
      end

      # The Sample of +wanted+ passages drawn with +seed+, read into the
      # index's tokens; a complete one is kept for reuse in this process
      # (class note). Past +deadline+ what was drawn and read is returned,
      # marked incomplete.
      def sample_streams(wanted, seed:, deadline: nil)
        key = [*memo_key, :sample, wanted, seed]
        kept = self.class.memo_peek(key)
        return kept if kept

        ids = sample(wanted, seed: seed, deadline: deadline)
        drawn = !@cut
        map = texts(ids, deadline: deadline, per: 500)
        made = Sample.new(map.keys.zip(streams(map.values)).to_h, complete: drawn && !@cut)
        made.complete? ? self.class.memo(key) { made } : made
      end

      # The tokens of +ids+ by the index's size record.
      def words(ids)
        total = 0
        ids.each_slice(SLICE) do |slice|
          total += @fulltext[DOCSIZE_TABLE].where(id: slice).select_map(:sz).sum { |sz| first_varint(sz) }
        end
        total
      end

      # The scope in words (CLI and tool headers).
      def label(names = {})
        return @document if document?

        parts = []
        parts << (names[@language] ? "#{names[@language]} (#{@language})" : @language) if @language
        parts << "source #{@source}" if @source
        parts << window_label if dated?
        parts.join(" · ")
      end

      def window_label
        return "#{year(@from)} to #{year(@to)}" if @from && @to

        @from ? "from #{year(@from)}" : "up to #{year(@to)}"
      end

      private

      # The library's state and the scope, as the memo keys it: a database
      # file by its path (an in-memory one by itself), and the highest
      # passage id of the catalogue and of the index — a load or a rebuild
      # moves them, so a sample is never reused across one.
      def memo_key
        @memo_key ||= [identity(@catalog), identity(@fulltext), @catalog[:passages].max(:id),
                       @fulltext[DOCSIZE_TABLE].max(:id), @languages, @source, @document, @from, @to,
                       @tier_scope&.filters, fold_copies? ? Store::SourceWords.signature(@catalog) : nil]
      end

      def fold_copies? = @source.nil? && @document.nil?

      # The copies of the scope's sources that are as Store::SourceWords
      # counted them, each kept only when the source it copies is in the
      # scope's tier; nil when nothing is built or the scope names a source.
      def load_copies
        return nil unless fold_copies? && @languages && Store::SourceWords.built?(@catalog)

        slugs = @catalog[:sources].select_hash(:id, :slug)
        ids = scope_source_ids(slugs) & Store::SourceWords.current_source_ids(@catalog).to_a
        runs = Store::SourceWords.runs(@catalog, source_ids: ids, languages: @languages)
                                 .select { |run| (slug = slugs[run.primary_source_id]) && in_tier?(slug) }
        Copies.new(ranges: merge_ranges(runs.map { |run| [run.lo, run.hi] }), passages: runs.sum(&:passages),
                   words: runs.sum(&:words))
      end

      # The ids of the sources holding the scope's language, in its tier.
      def scope_source_ids(slugs = @catalog[:sources].select_hash(:id, :slug))
        holding = holding_slugs
        slugs.select { |_, slug| holding.include?(slug) && in_tier?(slug) }.keys
      end

      def merge_ranges(ranges)
        ranges.sort.each_with_object([]) do |(lo, hi), out|
          if out.any? && lo <= out.last[1] + 1
            out.last[1] = [out.last[1], hi].max
          else
            out << [lo, hi]
          end
        end
      end

      # The scope's running words from Store::SourceWords (Count, exact),
      # less its copies: a scope with no date window whose every source is
      # as the table counted it; nil otherwise.
      def table_size
        return nil if dated? || document? || !Store::SourceWords.built?(@catalog)

        ids = @source ? @catalog[:sources].where(slug: @source).select_map(:id) : scope_source_ids
        return nil unless (ids - Store::SourceWords.current_source_ids(@catalog).to_a).empty?

        rows = Store::SourceWords.sizes(@catalog, source_ids: ids, languages: @languages)
        Count.new(value: rows.values.sum { |_, words| words } - copies&.words.to_i, exact: true)
      end

      # { folded token => { written form => occurrences read } } of +ids+.
      def written_forms(ids, wanted)
        return {} if ids.empty?

        words = Hash.new(0)
        ids.each_slice(SLICE) do |slice|
          @catalog[:passages].where(id: slice).select_map(%i[text language]).each do |text, language|
            text.to_s.scan(WORD) { |word| words[[word, language || @language || "und"]] += 1 }
          end
        end
        keys = words.keys
        folded = @tokens.fold(keys.map { |word, language| Nabu::Normalize.search_form(word, language: language) })
        out = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        keys.each_with_index do |key, i|
          token = folded[i]
          out[token][key.first] += words[key] if token && wanted.include?(token)
        end
        out
      end

      # The scope's live passages from the library's per-source counts
      # (Store::SourceStats: live passages of live documents by passage
      # language, kept at every load) — the sources in the tier, holding
      # the scope's language or named; nil when the counts are not kept.
      def kept_passages
        return nil unless @catalog.table_exists?(:source_stats_languages)

        rows = @catalog[:source_stats_languages].join(:sources, id: :source_id)
        rows = rows.where(language: @languages) if @languages
        rows = rows.where(Sequel[:sources][:slug] => @source) if @source
        pairs = rows.select_map([Sequel[:sources][:slug], :passages])
        return nil if pairs.empty? && @catalog[:source_stats_languages].empty?

        pairs.sum { |slug, passages| in_tier?(slug) ? passages : 0 }
      end

      def identity(database)
        path = database.opts[:database].to_s
        path.empty? || path.include?("memory") ? database.object_id : path
      end

      def year(value) = value.negative? ? "#{-value} BCE" : "#{value} CE"

      def thousands(number) = number.to_s.reverse.scan(/\d{1,3}/).join(",").reverse

      def check!
        if @source && @catalog[:sources].where(slug: @source).empty?
          raise Nabu::Error, "no source #{@source.inspect} — `nabu status` lists them"
        end
        return unless @document

        @document_id = @catalog[:documents].where(urn: @document).get(:id) or
          raise Nabu::Error, "no document #{@document.inspect} — `nabu list SOURCE` lists a source's documents"
      end

      def document_ids
        @document_ids ||= @catalog[:passages].where(document_id: @document_id, withdrawn: false)
                                             .order(:id).select_map(:id)
      end

      def document_streams
        @document_streams ||= streams(texts(document_ids).values)
      end

      def document_terms(id)
        @document_terms ||= begin
          map = texts(document_ids)
          map.keys.zip(streams(map.values)).to_h { |key, stream| [key, stream.to_set] }
        end
        @document_terms.fetch(id, Set.new)
      end

      # The MATCH of +term+ (nil: every passage) inside the scope's
      # language and source tokens.
      def match(term = nil)
        parts = []
        parts << "text_normalized : #{quote(term)}" if term
        if @languages
          parts << "language : (#{@languages.map { |code| Store::Indexer.language_token(code) }.join(' OR ')})"
        end
        parts << "source : (#{Store::Indexer.source_token(@source)})" if @source
        raise Nabu::Error, "a word count needs a language, a source or a document" if parts.empty?

        parts.join(" AND ")
      end

      def quote(term) = "\"#{term.to_s.gsub('"', '""')}\""

      # The scope's passage ids off the index (no term).
      def scope_ids
        @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", match))
                                        .select_map(Sequel.lit("rowid")).sort
      end

      # The scope's passages counted on the index: one count, or under a
      # bounded tier one count per stretch (FTS5 seeks a rowid range) and
      # the rows past the tier table's mark judged on the catalogue.
      def index_count(term = nil)
        matching = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("#{Store::Indexer::TABLE} MATCH ?", match(term)))
        segments = @tier_scope&.narrowing? ? @tier_scope.segments : nil
        return keep(term ? term_ids(term) : scope_ids).size if @tier_scope&.narrowing? && segments.nil?
        return matching.count unless segments

        segments.sum do |lo, hi, live|
          if live
            tail = matching.where(Sequel.lit("rowid >= ?", lo)).select_map(Sequel.lit("rowid"))
            tail.empty? ? 0 : catalog_keep(tail, tier: true).size
          else
            matching.where(Sequel.lit("rowid >= ? AND rowid <= ?", lo, hi)).count
          end
        end
      end

      # Ids the index matched, kept to the scope: the tier's stretches
      # (rows past the tier table's mark judged on the catalogue), and — under
      # a date window — the catalogue's dated documents.
      def keep(ids)
        return ids if ids.empty?

        ids = tier_keep(ids) if @tier_scope&.narrowing?
        ids = catalog_keep(ids) if dated?
        ids
      end

      def tier_keep(ids)
        segments = @tier_scope.segments
        return catalog_keep(ids, tier: true) unless segments

        bounded = segments.reject { |_, _, live| live }
        live_from = segments.find { |_, _, live| live }&.first
        inside = ids.select { |id| bounded.any? { |lo, hi, _| id.between?(lo, hi) } }
        tail = live_from ? ids.select { |id| id >= live_from } : []
        (inside + (tail.empty? ? [] : catalog_keep(tail, tier: true))).sort
      end

      def catalog_keep(ids, tier: false, dated: true)
        kept = []
        ids.each_slice(SLICE) do |slice|
          kept.concat(catalog_scope(tier_only: tier, dated: dated).where(Sequel[:passages][:id] => slice)
                                                    .select_map(Sequel[:passages][:id]))
        end
        kept.sort
      end

      # The visible passages of the scope on the catalogue (language,
      # source, tier, date window); +tier_only+ judges the tier alone.
      def catalog_scope(tier_only: false, dated: true)
        filters = @tier_scope&.filters || {}
        return @join.visible_passages(lang: nil, license: nil, **filters) if tier_only

        @join.visible_passages(lang: @language, license: nil, from: (@from if dated), to: (@to if dated),
                               source: @source, **filters)
      end

      # { passage id => occurrences of term } in scope: the index's
      # per-token record of the term (every occurrence in the library, read
      # without a MATCH — 0.005 s for σάρξ's 7,947 passages on the live
      # index), each passage then placed by #keep_by_runs.
      def instances(term)
        out = {}
        @fulltext.synchronize do
          @fulltext.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{INSTANCE_TABLE} USING " \
                        "fts5vocab(main, #{Store::Indexer::TABLE}, 'instance')")
          @fulltext[Sequel[:temp][INSTANCE_TABLE]].where(term: term, col: "text_normalized")
                                                  .group(:doc).select(:doc, Sequel.function(:count).*.as(:n))
                                                  .each { |row| out[row[:doc]] = row[:n] }
        end
        kept = keep_by_runs(out.keys.sort)
        kept = catalog_keep(kept) if dated?
        out.slice(*drop_copies(kept))
      end

      # The passages of +ids+ (ascending) in the scope's language, source
      # and tier, placed by the tier table's runs: a passage in a run of a
      # source outside the scope is dropped, one in a source holding the
      # scope's language alone is kept, and only the rest — mixed-language
      # sources, passages filed since the table was built — is judged on
      # the catalogue. The catalogue judges everything when the table is
      # not usable.
      def keep_by_runs(ids)
        snapshot = Store::TierRuns.snapshot(@catalog)
        return light_keep(ids).sort unless snapshot.usable?

        runs = snapshot.runs
        slugs = holding_slugs
        kept = []
        judge = []
        mixed = []
        ids.each do |id|
          run = runs.bsearch { |_lo, hi, _slug| hi >= id }
          if run.nil? || run[0] > id
            judge << id
            next
          end
          slug = run[2]
          next unless slugs.include?(slug) && in_tier?(slug)

          single_language?(slug) ? kept << id : mixed << id
        end
        (kept + language_keep(mixed) + light_keep(judge)).sort
      end

      # The occurrences of +term+ in scope read by id range (nil when the
      # tier table is not usable or a date window is set): those in runs of
      # sources holding the scope's language alone summed in SQL, those in
      # runs of mixed-language sources and past the table's mark judged per
      # passage (#language_keep, #light_keep).
      def ranged_count(term)
        return nil if dated?

        ranges = run_ranges or return nil
        single, mixed, tail = ranges
        occurrences = nil
        @fulltext.synchronize do
          @fulltext.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{INSTANCE_TABLE} USING " \
                        "fts5vocab(main, #{Store::Indexer::TABLE}, 'instance')")
          base = @fulltext[Sequel[:temp][INSTANCE_TABLE]].where(term: term, col: "text_normalized")
          occurrences = single.empty? ? 0 : base.where(within(single)).count
          per = if mixed.empty?
                  {}
                else
                  base.where(within(mixed)).group(:doc).select_hash(:doc,
                                                                    Sequel.function(:count).*.as(:n))
                end
          late = base.where(Sequel[:doc] >= tail).group(:doc).select_hash(:doc, Sequel.function(:count).*.as(:n))
          occurrences += language_keep(per.keys).sum { |id| per[id] }
          occurrences += light_keep(late.keys).sum { |id| late[id] }
        end
        occurrences
      end

      def within(ranges)
        Sequel.|(*ranges.map { |lo, hi| (Sequel[:doc] >= lo) & (Sequel[:doc] <= hi) })
      end

      # [single-language ranges, mixed ranges, first id past the mark] of
      # the runs in scope, or nil when the tier table is not usable.
      def run_ranges
        return @run_ranges if defined?(@run_ranges)

        snapshot = Store::TierRuns.snapshot(@catalog)
        @run_ranges = if snapshot.usable?
                        slugs = holding_slugs
                        runs = snapshot.runs.select { |_lo, _hi, slug| slugs.include?(slug) && in_tier?(slug) }
                        single, mixed = runs.partition { |_lo, _hi, slug| single_language?(slug) }
                        [single.map { |lo, hi, _| [lo, hi] }, mixed.map { |lo, hi, _| [lo, hi] },
                         snapshot.high_water + 1]
                      end
      end

      # The passages of +ids+ in the scope's language — their source and
      # tier already known, and the index holding live passages only: seeks
      # in the language index (language, id), never the passage rows.
      def language_keep(ids)
        return [] if ids.empty?

        wanted = ids.to_set
        kept = []
        stretches(ids.sort).each do |lo, hi|
          kept.concat(@catalog.from(Sequel.lit("passages INDEXED BY #{LANGUAGE_INDEX}"))
                              .where(language: @languages).where((Sequel[:id] >= lo) & (Sequel[:id] <= hi))
                              .select_map(:id).select { |id| wanted.include?(id) })
        end
        kept
      end

      # Ascending ids cut into stretches whose gaps stay under STRETCH_GAP:
      # one range read of the language index per stretch, not one seek per
      # id (2,000 single seeks cost 1.2 s cold on the live library).
      def stretches(ids)
        ids.slice_when { |a, b| b - a > STRETCH_GAP }.map { |run| [run.first, run.last] }
      end

      # The passages of +ids+ the catalogue puts in the scope's language,
      # source and tier — the index's own grain (live passages of live
      # documents), without the reading filters' edition rules.
      def light_keep(ids)
        kept = []
        filters = @tier_scope&.filters || {}
        ids.each_slice(SLICE) do |slice|
          ds = @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                  .join(:sources, id: Sequel[:documents][:source_id])
                                  .where(Sequel[:passages][:id] => slice, Sequel[:passages][:withdrawn] => false)
          ds = ds.where(Sequel[:passages][:language] => @languages) if @languages
          ds = ds.where(Sequel[:sources][:slug] => @source) if @source
          ds = ds.exclude(Sequel[:sources][:slug] => filters[:exclude_sources]) if filters[:exclude_sources]&.any?
          ds = ds.where(Sequel[:sources][:slug] => filters[:only_sources]) if filters[:only_sources]
          kept.concat(ds.select_map(Sequel[:passages][:id]))
        end
        kept
      end

      def single_language?(slug)
        return true unless @languages

        @single ||= begin
          rows = @catalog[:source_stats_languages].join(:sources, id: :source_id)
                                                  .select_map([Sequel[:sources][:slug], :language])
          rows.group_by(&:first).transform_values { |pairs| pairs.map(&:last).uniq }
        end
        languages = @single.fetch(slug, [])
        languages.size == 1 && @languages.include?(languages.first)
      end

      # Uniform draws (class note): ids at random over the candidate
      # ranges, kept when the catalogue puts them in scope.
      def probe(total, rng, deadline = nil)
        ranges = candidate_ranges
        span = ranges.sum { |lo, hi| hi - lo + 1 }
        return [] if span <= 0

        found = Set.new
        PROBE_ROUNDS.times do
          wanted = total - found.size
          break if wanted <= 0
          break @cut = true if deadline&.expired? && !found.empty?

          blocks = [(wanted * PROBE_FACTOR / BLOCK) + 1, 1].max
          draws = Array.new(blocks) { block(ranges, rng.rand(span)) }.flatten.uniq - found.to_a
          catalog_probe(draws.sort).each { |id| found << id }
        end
        kept = found.to_a.sort
        kept.size > total ? kept.sample(total, random: rng).sort : kept
      end

      # BLOCK consecutive ids from the draw's point, inside its range: the
      # catalogue's pages are read a block at a time rather than an id at a
      # time (a cold read on the live library cost 20 s for 16,000 single
      # draws of Latin, measured 2026-12-28).
      def block(ranges, offset)
        ranges.each do |lo, hi|
          width = hi - lo + 1
          return ((lo + offset)..[lo + offset + BLOCK - 1, hi].min).to_a if offset < width

          offset -= width
        end
        []
      end

      def catalog_probe(ids)
        ranges = dated? ? nil : run_ranges
        return range_probe(ids, *ranges) if ranges

        kept = []
        ids.each_slice(SLICE) do |slice|
          kept.concat(catalog_scope.where(Sequel[:passages][:id] => slice).select_map(Sequel[:passages][:id]))
        end
        kept
      end

      # Draws placed by the runs in scope: one in a run of a source holding
      # the scope's language alone is kept when the index holds it (its
      # size record — the live passages); one in a mixed-language run when
      # the language index also puts it in the language; one past the
      # table's mark is judged on the catalogue.
      def range_probe(ids, single, mixed, tail)
        inside = ->(id, ranges) { ranges.any? { |lo, hi| id.between?(lo, hi) } }
        late, early = ids.partition { |id| id >= tail }
        mixed_ids = early.select { |id| inside.call(id, mixed) }
        single_ids = early.select { |id| inside.call(id, single) }
        indexed(single_ids + language_keep(mixed_ids)) + light_keep(late)
      end

      def indexed(ids)
        kept = []
        ids.each_slice(SLICE) { |slice| kept.concat(@fulltext[DOCSIZE_TABLE].where(id: slice).select_map(:id)) }
        kept
      end

      # The id ranges the scope's passages lie in: the tier table's runs
      # of the sources that hold the scope's language (or the named
      # source), in the tier, and the ids filed since the table was built;
      # the whole id range when the table is not usable.
      def candidate_ranges
        top = @catalog[:passages].max(:id).to_i
        runs = Store::TierRuns.snapshot(@catalog)
        return [[1, top]] unless runs.usable?

        slugs = holding_slugs
        ranges = runs.runs.filter_map { |lo, hi, slug| [lo, hi] if slugs.include?(slug) && in_tier?(slug) }
        ranges << [runs.high_water + 1, top] if top > runs.high_water
        without_copies(ranges)
      end

      # +ranges+ (ascending, disjoint) less the copies' ranges.
      def without_copies(ranges)
        cuts = copies&.ranges
        return ranges if cuts.nil? || cuts.empty?

        ranges.flat_map do |lo, hi|
          pieces = []
          start = lo
          i = cuts.bsearch_index { |_cut_lo, cut_hi| cut_hi >= start }
          while i && i < cuts.size && cuts[i][0] <= hi
            cut_lo, cut_hi = cuts[i]
            pieces << [start, cut_lo - 1] if cut_lo > start
            start = [start, cut_hi + 1].max
            i += 1
          end
          pieces << [start, hi] if start <= hi
          pieces
        end
      end

      def holding_slugs
        return [@source].to_set if @source

        ids = @catalog[:source_stats_languages].where(language: @languages).select_map(:source_id)
        @catalog[:sources].where(id: ids).select_map(:slug).to_set
      end

      def in_tier?(slug)
        filters = @tier_scope&.filters || {}
        return false if filters[:exclude_sources]&.include?(slug)
        return filters[:only_sources].include?(slug) if filters[:only_sources]

        true
      end

      # The text column's token count: the first SQLite varint of a size
      # record (big-endian 7-bit groups, the high bit marking a following
      # byte) — the record Store::CenturyWords decodes in SQL.
      def first_varint(blob)
        value = 0
        blob.to_s.each_byte do |byte|
          value = (value << 7) | (byte & 0x7f)
          return value if byte < 0x80
        end
        value
      end

      # A CatalogJoin over the catalogue alone (its visibility rule and
      # filters).
      class Joiner
        include CatalogJoin

        def initialize(catalog)
          @catalog = catalog
        end

        public :visible_passages
      end
    end
  end
end
