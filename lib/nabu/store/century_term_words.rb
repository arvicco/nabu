# frozen_string_literal: true

require "digest"
require_relative "indexer"
require_relative "fts5_tokens"
require_relative "century_words"
require_relative "source_aggregates"
require_relative "source_stats"
require_relative "../query/fork_map"

module Nabu
  module Store
    # The diachrony of the most frequent index terms, counted ahead
    # (migration 074): what `vocab --by-century WORD` prints for a very
    # frequent word, read from a few hundred rows instead of grouping
    # millions of the index's per-token rows at question time
    # (Query::Century reads it; Query::CenturyCounts is the question-time
    # count it stands in for).
    #
    # == Which terms
    #
    # The terms indexed in about FLOOR passages or more. Listing the
    # index's whole term dictionary is a walk of many minutes, so the
    # terms are found in a fixed sample — every SAMPLE_STEP-th passage
    # id, tokenized by the index's own tokenizer: a term counted ahead is
    # one the sample holds in at least FLOOR / SAMPLE_STEP passages. A
    # frequent term the sample under-counts is simply counted at question
    # time; the answer is the same either way.
    #
    # == What is counted
    #
    # Per term, the question-time count's own steps: the index's
    # per-token record grouped per passage, each passage's document read
    # off the covering passage → document index, its language off the
    # language index, no passage row read. The dated documents and their
    # centuries are Query::Century's (Store::CenturyWords.dated_dataset —
    # the earliest upstream year of each document-grain date row, placed
    # by Store::CenturyPlacement — a document it places nowhere under
    # century 0, the command's "not placed" row); a document counts once
    # per century its rows name and once in the totals, and spans when
    # one of its placed rows does. Scope 0 counts every
    # passage of a document (the command without --lang); scope 1 only
    # its passages in the document's own language (with --lang, which
    # reads documents of that language).
    #
    # == Per source
    #
    # Every row names its source (migration 083), so while a source has
    # moved since the build the other sources' rows still answer and the
    # moved source's documents alone are counted at question time
    # (Query::Century). A table built before the column holds no source
    # and is read by language, as below.
    #
    # == When it is read
    #
    # Only when it gives the question-time answer: the index slice of
    # every source current at the build and unchanged since, and every
    # source's century words unchanged (a stamp per source:
    # source_aggregates' last refresh and member count, and a digest of
    # the source's century_words rows). A sync that changes nothing
    # re-derives the same century words and leaves the index alone, so it
    # does not stale the table; a sync that moves text or dates does, and
    # the command then counts at question time until the next builder
    # refresh. A build that finds any source's index behind counts
    # nothing (the question-time count answers).
    #
    # == Cost
    #
    # Wholesale, in both rebuild flavours and every builder refresh,
    # after the century words. The terms are counted in WORKERS forked
    # processes (Query::ForkMap), each on its own read-only connection;
    # this process writes the rows. Measured time: the stage_timings
    # ledger ("century terms").
    module CenturyTermWords
      TABLE = :century_term_words
      TERMS_TABLE = :century_term_list
      SOURCES_TABLE = :century_term_sources
      FULLTEXT_ALIAS = :century_term_fulltext
      VOCAB_TABLE = :century_term_vocab
      SAMPLE_TABLE = :century_term_sample
      SAMPLE_VOCAB = :century_term_sample_rows
      DOCS_TABLE = :century_term_docs
      CENTURIES_TABLE = :century_term_centuries
      HITS_TABLE = :century_term_hits

      LANGUAGE_INDEX = :passages_language_index
      DOCUMENT_INDEX = :passages_id_document_index

      # const: passages (about) a term is counted ahead from — kept to a short build; fewer are counted when asked
      FLOOR = 2_000_000
      # const: every n-th passage id is sampled for the terms — a speed choice; one missed is counted when asked
      SAMPLE_STEP = 1_000
      # const: sampled ids read per statement (SQLite bound-parameter comfort)
      SAMPLE_SLICE = 2_000
      # const: forked counting processes — a speed choice for the build, never a corpus claim
      WORKERS = 8

      # Between a stamp's century-words digest and its document languages.
      STAMP_SEPARATOR = "|"

      # A source left out of a build because its index was behind: its
      # stamp's digest (it held no language in the rows).
      BEHIND_STAMP = "behind"

      Summary = Data.define(:terms, :rows, :seconds, :problem) do
        def initialize(terms:, rows:, seconds:, problem: nil)
          super
        end
      end

      module_function

      def available?(catalog)
        catalog.table_exists?(TABLE) && catalog.table_exists?(TERMS_TABLE) && catalog.table_exists?(SOURCES_TABLE)
      end

      # The rows name their source (built since migration 083; one build
      # writes every row, so the first row of +term+ tells — an indexed read).
      def per_source?(catalog, term)
        return false unless available?(catalog) && catalog.schema(TABLE).any? { |name, _| name == :source_id }

        !catalog[TABLE].where(term: term, same_language: 0).limit(1).get(:source_id).nil?
      end

      # The passages a counted term was found in, or nil when the term is
      # not counted ahead.
      def listed(catalog, term)
        return nil unless available?(catalog)

        catalog[TERMS_TABLE].where(term: term).get(:passages)
      end

      # Every source's state is the one stamped at the build (class note).
      def current?(catalog)
        stale = stale_sources(catalog)
        !stale.nil? && stale.empty?
      end

      # Whether the table answers a question about +lang+: every source is
      # as stamped, or — with a language asked — every source whose state
      # moved held no dated document of that language at the build (its
      # stamp lists them) and holds no document of it now (one indexed
      # lookup), so it added nothing to the rows read and adds nothing to
      # the answer.
      def answers?(catalog, lang:)
        stale = stale_sources(catalog)
        return false if stale.nil?
        return true if stale.empty?
        return false unless lang

        return false unless stale.values.all? { |languages| languages && !languages.include?(lang) }

        held = holding(catalog, stale.keys)
        !held.nil? && held.values.none? { |languages| languages.include?(lang) }
      end

      # The document languages whose rows the table cannot give for a
      # question WITHOUT a language — every language a moved source's
      # stamp names (its old contribution sits in those rows) or that it
      # holds now; the rows of every other language are as the build
      # counted them, since no source that adds to them moved. Nil when
      # that cannot be told: nothing built, a stamp without its languages,
      # or a moved source holding a document of no language (its rows
      # cannot be told from the rest).
      def moved_languages(catalog)
        stale = stale_sources(catalog)
        return nil if stale.nil? || stale.values.any?(&:nil?)
        return [] if stale.empty?

        held = holding(catalog, stale.keys)
        return nil if held.nil?

        languages = (stale.values.flatten + held.values.flatten).uniq.sort
        languages.include?("") ? nil : languages
      end

      # { source_id => the languages of its live documents now } for
      # +ids+, read from the per-source holdings counts (SourceStats, kept
      # at write time) — one read for all; "" marks live documents of no
      # language. A source the counts do not record is read off its
      # documents (every document, withdrawn too: the cautious side). Nil
      # when neither can be read.
      def holding(catalog, ids)
        return nil unless catalog.table_exists?(SourceStats::LANG_TABLE) && catalog.table_exists?(SourceStats::TABLE)

        totals = catalog[SourceStats::TABLE].where(source_id: ids).to_hash(:source_id, :live_documents)
        rows = catalog[SourceStats::LANG_TABLE].where(source_id: totals.keys).exclude(documents: 0)
                                               .select_map(%i[source_id language documents])
        ids.to_h do |id|
          next [id, documents_languages(catalog, id)] unless totals.key?(id)

          mine = rows.select { |source_id, _, _| source_id == id }
          languages = mine.map { |_, language, _| language }
          languages << "" if mine.sum { |_, _, documents| documents } < totals[id].to_i
          [id, languages.uniq]
        end
      end

      # The share of +term+'s counted words (scope 0, at the build) in
      # documents of +languages+ — 1.0 when nothing is counted.
      def share(catalog, term, languages)
        ds = catalog[TABLE].where(term: term, same_language: 0).exclude(century: nil)
        all = ds.sum(:words).to_i
        return 1.0 unless all.positive?

        ds.where(document_language: languages).sum(:words).to_i.fdiv(all)
      end

      # The slugs of every source holding a live document of one of
      # +languages+ (the per-source holdings counts), or nil when a source
      # holding documents has no counts recorded (it could hold them
      # unseen).
      def holders(catalog, languages)
        return nil unless catalog.table_exists?(SourceStats::LANG_TABLE) && catalog.table_exists?(SourceStats::TABLE)

        unrecorded = catalog[:sources].exclude(id: catalog[SourceStats::TABLE].select(:source_id)).select(:id)
        return nil unless catalog[:documents].where(source_id: unrecorded).empty?

        ids = catalog[SourceStats::LANG_TABLE].where(language: languages).exclude(documents: 0).select(:source_id)
        catalog[:sources].where(id: ids).order(:slug).select_map(:slug)
      end

      def documents_languages(catalog, source_id)
        catalog[:documents].where(source_id: source_id).distinct.select_map(:language).map(&:to_s)
      end

      # { source_id => the dated document languages its stamp names (nil
      # when the stamp names none: an older stamp) } for every source whose
      # state is not the stamped one — a source new since the build maps
      # to [] (it counted nothing); nil when nothing is built.
      def stale_sources(catalog)
        return nil unless available?(catalog) && SourceAggregates.available?(catalog)

        stamps = catalog[SOURCES_TABLE].to_hash(:source_id, %i[refreshed_at members century_words])
        return nil if stamps.empty?

        now = source_states(catalog)
        legacy = legacy_times(catalog)
        (now.keys | stamps.keys).each_with_object({}) do |id, stale|
          stamp = stamps[id]
          next if stamp && same_state?(now[id], stamp, legacy[id])

          stale[id] = stamp ? stamp_languages(stamp.last) : []
        end
      end

      # The languages a stamp's century words name ("digest|grc,lat"), nil
      # for a stamp without them.
      def stamp_languages(stamp)
        digest, languages = stamp.to_s.split(STAMP_SEPARATOR, 2)
        return nil if languages.nil? || digest.to_s.empty?

        languages.split(",", -1)
      end

      # { source_id => [refreshed_at, members, century words digest] } for
      # every source that holds documents; nil inside when the source's
      # index is behind or unrecorded (a state never equal to a stamp).
      def source_states(catalog)
        aggregates = catalog[SourceAggregates::TABLE]
                     .to_hash(:source_id, %i[fts_behind last_index_refresh_at fts_member_count])
        digests = century_words_digests(catalog)
        holding = catalog[:sources].where(catalog[:documents].where(source_id: Sequel[:sources][:id]).exists)
                                   .select_map(:id)
        holding.to_h do |id|
          behind, refreshed, members = aggregates[id]
          state = behind == false ? [wall_clock(refreshed), members, digests.fetch(id, "")] : [nil, nil, nil]
          [id, state]
        end
      end

      # A stamp matches the state written now (the zone-free wall clock),
      # or — a stamp of the earlier code — the refresh time as this
      # process's Time#to_s, so such a table reads as it always did under
      # the box's own zone until its next build (and stale under another).
      def same_state?(now, stamp, legacy)
        return false if now.nil?
        return true if now == stamp

        !legacy.nil? && stamp.first == legacy && now.drop(1) == stamp.drop(1)
      end

      # { source_id => the index refresh time as Time#to_s } (the earlier
      # stamps' form).
      def legacy_times(catalog)
        catalog[SourceAggregates::TABLE].exclude(last_index_refresh_at: nil)
                                        .select_map(%i[source_id last_index_refresh_at])
                                        .to_h { |id, at| [id, at.to_s] }
      end

      # The index refresh time as the wall clock the catalogue stores, with
      # no zone: the column holds a zone-free local time, which Sequel reads
      # in the reading process's zone, so an offset in the stamp would make
      # the same row compare differently under TZ=UTC (PassageStrata#moment
      # keeps the same form). A stamp written by earlier code is read by
      # #same_state?.
      def wall_clock(value)
        value.respond_to?(:strftime) ? value.strftime("%Y-%m-%dT%H:%M:%S.%N") : value.to_s
      end

      # { source_id => "digest|languages" }: a digest of the source's
      # century words and the document languages they name (its dated
      # documents' languages, sorted; an unset language is "").
      def century_words_digests(catalog)
        return {} unless catalog.table_exists?(CenturyWords::TABLE)

        language = CenturyWords::COLUMNS.index(:document_language)
        source = CenturyWords::COLUMNS.index(:source_id)
        catalog[CenturyWords::TABLE].order(*CenturyWords::COLUMNS).select_map(CenturyWords::COLUMNS)
                                    .group_by { |row| row[source] }
                                    .transform_values do |rows|
                                      languages = rows.map { |row| row[language].to_s }.uniq.sort.join(",")
                                      "#{Digest::SHA256.hexdigest(rows.inspect)}#{STAMP_SEPARATOR}#{languages}"
                                    end
      end

      # The counted rows for +term+ — { century => [documents, words] }
      # and [documents, spanning] — over documents of +lang+ (scope 1)
      # or all (scope 0), of +license+ when given, and of no language in
      # +except+ (moved_languages: those are counted when asked), and of
      # no source in +except_sources+ (per-source rows only).
      def read(catalog, term, lang:, license:, except: [], except_sources: [])
        ds = catalog[TABLE].where(term: term, same_language: lang ? 1 : 0)
        ds = ds.exclude(source_id: except_sources) unless except_sources.empty?
        ds = ds.where(document_language: lang) if lang
        ds = ds.where(Sequel.|({ document_language: nil }, Sequel.~(document_language: except))) unless except.empty?
        ds = ds.where(license_class: license) if license
        buckets = ds.exclude(century: nil).group(:century)
                    .select_hash(:century, [Sequel.function(:sum, :documents).as(:documents),
                                            Sequel.function(:sum, :words).as(:words)])
        totals = ds.where(century: nil).select(Sequel.function(:sum, :documents).as(:documents),
                                               Sequel.function(:sum, :spanning).as(:spanning)).first
        [buckets, [totals[:documents].to_i, totals[:spanning].to_i]]
      end

      # Wholesale re-derivation. +fulltext_path+ names fulltext.sqlite3.
      #
      # The rows are counted first and replace the old ones in one
      # transaction at the end, so the table is never empty on the way. A
      # source whose index is behind (or unrecorded) is left out of the
      # count and stamped as such: the reader treats it as moved, by its
      # rule (it held no language at the build). A build that cannot run
      # (+problem+ names what is missing) or that finds no term leaves the
      # table as it was: with a problem only on a catalogue that holds no
      # rows yet, and with BuilderWrite::EmptyBuild (a failing exit) where
      # the last build held rows.
      def rebuild!(catalog:, fulltext_path:, floor: FLOOR, sample_step: SAMPLE_STEP, workers: WORKERS)
        started = clock
        problem = missing(catalog, fulltext_path)
        catalog.synchronize do
          next if problem

          states = source_states(catalog)
          behind = states.select { |_, state| state.first.nil? }.keys
          terms = sample_terms(catalog, fulltext_path, floor: floor, sample_step: sample_step)
          if terms.empty?
            problem = "no term of the index sampled in #{floor} passages or more"
          else
            counted = count_terms(catalog, fulltext_path, terms, workers: workers, excluded: behind)
            write!(catalog, counted, states)
          end
        end
        if problem && available?(catalog) && !catalog[TABLE].empty?
          BuilderWrite.empty_build!("century terms", reason: problem)
        end
        terms, rows = problem ? [0, 0] : [catalog[TERMS_TABLE].count, catalog[TABLE].count]
        Summary.new(terms: terms, rows: rows, seconds: clock - started, problem: problem)
      end

      def report_line(summary)
        problem = summary.problem
        return "century terms NOT BUILT — #{problem}; the table is left as it was" if problem

        "century terms #{summary.terms} terms · #{summary.rows} rows (#{summary.seconds.round(1)}s)"
      end

      # What a build lacks, in one line, or nil when it can run.
      def missing(catalog, fulltext_path)
        return "the century terms tables (migration 074)" unless available?(catalog)
        return "the full-text index (#{fulltext_path})" unless fulltext_path && File.file?(fulltext_path.to_s)
        return "the index-state record (migration 054)" unless SourceAggregates.available?(catalog)
        return "the century words (run rake builders:century_words)" unless CenturyWords.built?(catalog)

        names = catalog.indexes(:passages).keys
        unless names.include?(LANGUAGE_INDEX) && names.include?(DOCUMENT_INDEX)
          return "the passage indexes #{LANGUAGE_INDEX} and #{DOCUMENT_INDEX}"
        end

        contentless = catalog.synchronize do
          with_fulltext(catalog, fulltext_path) do
            !catalog[Sequel[FULLTEXT_ALIAS][Indexer::TABLE]].columns.include?(:passage_id)
          end
        end
        contentless ? nil : "a full-text index keyed by passage id (this one predates it)"
      end

      # ATTACH cannot run inside a transaction, so it brackets the reads.
      def with_fulltext(catalog, fulltext_path)
        catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
        begin
          yield
        ensure
          catalog.run("DROP TABLE IF EXISTS temp.#{VOCAB_TABLE}")
          catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
        end
      end

      # [[term, sampled passages]], most sampled first: the sample's terms
      # held in at least floor / sample_step sampled passages. Terms that
      # begin with the index's sentinel digit (the language and source
      # tokens) are left out.
      def sample_terms(catalog, _fulltext_path, floor:, sample_step:)
        catalog.run("CREATE VIRTUAL TABLE temp.#{SAMPLE_TABLE} USING fts5(t, content = '', " \
                    "tokenize = #{Fts5Tokens.quoted(Fts5Tokens.main_tokenize)})")
        catalog.run("CREATE VIRTUAL TABLE temp.#{SAMPLE_VOCAB} USING fts5vocab(temp, #{SAMPLE_TABLE}, row)")
        top = catalog[:passages].max(:id).to_i
        (sample_step..top).step(sample_step).each_slice(SAMPLE_SLICE) do |ids|
          rows = catalog[:passages].where(id: ids, withdrawn: false).select_map(%i[id text_search])
          catalog[Sequel[:temp][SAMPLE_TABLE]].import(%i[rowid t], rows)
        end
        least = [floor / sample_step, 1].max
        catalog[Sequel[:temp][SAMPLE_VOCAB]].where { doc >= least }.select_map(%i[term doc])
                                            .reject { |term, _| term.start_with?(Indexer::LANGUAGE_TOKEN_PREFIX[0]) }
                                            .sort_by do |term, doc|
          [
            -doc, term
          ]
        end
      ensure
        catalog.run("DROP TABLE IF EXISTS temp.#{SAMPLE_VOCAB}")
        catalog.run("DROP TABLE IF EXISTS temp.#{SAMPLE_TABLE}")
      end

      # { term => [passages, rows] }, counted in forked shares of about
      # equal sampled weight (one share here when fork is unavailable or
      # the catalog is in memory).
      def count_terms(catalog, fulltext_path, terms, workers:, excluded: [])
        return {} if terms.empty?

        file = catalog.opts[:database].to_s
        forkable = workers > 1 && Query::ForkMap.available? && !file.empty? && File.file?(file)
        shares = forkable ? shares(terms, workers) : [terms.map(&:first)]
        return count_share(catalog, fulltext_path, shares.first, excluded) unless forkable

        pending = Query::ForkMap.start(shares) do |share|
          count_share(Store.connect(file, readonly: true), fulltext_path, share, excluded).to_a
        end
        pending.finish.each_with_object({}) { |share, counted| share.each { |term, value| counted[term] = value } }
      end

      # Largest first onto the lightest share.
      def shares(terms, workers)
        loads = Array.new(workers, 0)
        shares = Array.new(workers) { [] }
        terms.each do |term, weight|
          lightest = loads.each_with_index.min.last
          shares[lightest] << term
          loads[lightest] += weight
        end
        shares.reject(&:empty?)
      end

      # One share's { term => [passages, rows] } on +catalog+.
      def count_share(catalog, fulltext_path, terms, excluded = [])
        catalog.synchronize do
          with_fulltext(catalog, fulltext_path) do
            catalog.run("CREATE VIRTUAL TABLE IF NOT EXISTS temp.#{VOCAB_TABLE} " \
                        "USING fts5vocab(#{FULLTEXT_ALIAS}, #{Indexer::TABLE}, instance)")
            with_dates(catalog, excluded) { terms.to_h { |term| [term, count_term(catalog, term)] } }
          end
        end
      end

      # The dated documents (their language, licence class and whether
      # their dates span centuries) and their (document, century) pairs,
      # as Query::Century buckets them.
      def with_dates(catalog, excluded = [])
        drop_dates(catalog)
        catalog.create_table(DOCS_TABLE, temp: true) do
          Integer :document_id, primary_key: true
          String :language
          String :license_class
          Integer :spanning, null: false
          Integer :source_id, null: false
        end
        catalog.create_table(CENTURIES_TABLE, temp: true) do
          Integer :document_id, null: false
          Integer :century, null: false
          primary_key %i[document_id century]
        end
        axes = Sequel[:document_axes]
        year = Sequel.function(:coalesce, axes[:not_before], axes[:not_after])
        dated = CenturyWords.dated_dataset(catalog).exclude(year => nil).exclude(year => 0)
        dated = dated.exclude(Sequel[:documents][:source_id] => excluded) unless excluded.empty?
        unplaced = CenturyPlacement.unplaced_ids(catalog)
        catalog[CENTURIES_TABLE].import(%i[document_id century],
                                        dated.select(axes[:document_id],
                                                     CenturyPlacement.century_key(axes, year, unplaced)).distinct)
        CenturyWords.unplace!(catalog, CENTURIES_TABLE)
        # A placed row spans two centuries; a row placed nowhere spans none.
        spans = Sequel.case([[Sequel.&(Sequel.~(axes[:not_before] => nil), Sequel.~(axes[:not_after] => nil),
                                       Sequel.~(CenturyWords.century_expr(axes[:not_before]) =>
                                                CenturyWords.century_expr(axes[:not_after])),
                                       Sequel.~(CenturyPlacement.too_wide_expr(axes)),
                                       Sequel.~(CenturyPlacement.unplaced_condition(axes, unplaced))), 1]], 0)
        catalog[DOCS_TABLE].import(
          %i[document_id language license_class spanning source_id],
          dated.group(axes[:document_id])
               .select(axes[:document_id], Sequel.function(:max, Sequel[:documents][:language]),
                       Sequel.function(:max, CenturyWords.license_expr), Sequel.function(:max, spans),
                       Sequel.function(:max, Sequel[:documents][:source_id]))
        )
        yield
      ensure
        drop_dates(catalog)
      end

      def drop_dates(catalog)
        [HITS_TABLE, CENTURIES_TABLE, DOCS_TABLE].each { |table| catalog.drop_table?(Sequel[:temp][table]) }
      end

      # [passages in dated documents, rows] for one term: per dated
      # document its tokens (all passages, and those in the document's own
      # language), then per scope the century rows and the totals row.
      def count_term(catalog, term)
        catalog.drop_table?(Sequel[:temp][HITS_TABLE])
        catalog.create_table(HITS_TABLE, temp: true) do
          Integer :document_id, primary_key: true
          Integer :passages, null: false
          Integer :words, null: false
          Integer :same_words, null: false
        end
        catalog[HITS_TABLE].import(%i[document_id passages words same_words], per_document(catalog, term))
        rows = [0, 1].flat_map { |scope| scope_rows(catalog, term, scope) }
        [catalog[HITS_TABLE].sum(:passages).to_i, rows]
      end

      def per_document(catalog, term)
        m = Sequel[:m]
        p = Sequel[:p]
        k = Sequel[:k]
        l = Sequel[:l]
        per_passage = catalog[Sequel[:temp][VOCAB_TABLE]].where(term: term)
                                                         .group(:doc).select(:doc, Sequel.function(:count).*.as(:n))
        same = Sequel.case([[Sequel.~(l[:id] => nil), m[:n]]], 0)
        catalog.from(Sequel.as(per_passage, :m))
               .join(Sequel.lit("passages AS p INDEXED BY #{DOCUMENT_INDEX}"), p[:id] => m[:doc])
               .join(Sequel.as(Sequel[:temp][DOCS_TABLE], :k), k[:document_id] => p[:document_id])
               .left_join(Sequel.lit("passages AS l INDEXED BY #{LANGUAGE_INDEX}"),
                          l[:language] => k[:language], l[:id] => m[:doc])
               .group(p[:document_id])
               .select(p[:document_id], Sequel.function(:count).*, Sequel.function(:sum, m[:n]),
                       Sequel.function(:sum, same))
      end

      # [same_language, document_language, license_class, century,
      # documents, words, spanning, source_id] rows of one scope.
      def scope_rows(catalog, _term, scope)
        h = Sequel[:h]
        k = Sequel[:k]
        c = Sequel[:c]
        words = scope.zero? ? h[:words] : h[:same_words]
        hits = catalog.from(Sequel.as(Sequel[:temp][HITS_TABLE], :h))
                      .join(Sequel.as(Sequel[:temp][DOCS_TABLE], :k), k[:document_id] => h[:document_id])
        hits = hits.where(Sequel.expr(h[:same_words]) >= 1) unless scope.zero?
        centuries = hits.join(Sequel.as(Sequel[:temp][CENTURIES_TABLE], :c), c[:document_id] => h[:document_id])
                        .group(k[:language], k[:license_class], k[:source_id], c[:century])
                        .select_map([k[:language], k[:license_class], k[:source_id], c[:century],
                                     Sequel.function(:count).*.as(:documents), Sequel.function(:sum, words).as(:words)])
        totals = hits.group(k[:language], k[:license_class], k[:source_id])
                     .select_map([k[:language], k[:license_class], k[:source_id],
                                  Sequel.function(:count).*.as(:documents),
                                  Sequel.function(:sum, k[:spanning]).as(:spanning)])
        centuries.map do |language, license, source, century, documents, n|
          [scope, language, license, century, documents, n, 0, source]
        end +
          totals.map do |language, license, source, documents, spanning|
            [scope, language, license, nil, documents, 0, spanning, source]
          end
      end

      # One transaction in the catalogue's write window, retried on a busy
      # catalogue (BuilderWrite): a count that reaches its write while a
      # sync's load holds the catalogue waits for it instead of dying.
      def write!(catalog, counted, states)
        columns = %i[term same_language document_language license_class century documents words spanning source_id]
        BuilderWrite.replace!(catalog, builder: "century terms", rows: -> { catalog[TABLE] }) do
          [TABLE, TERMS_TABLE, SOURCES_TABLE].each { |table| catalog[table].delete }
          counted.each do |term, (passages, rows)|
            catalog[TERMS_TABLE].insert(term: term, passages: passages)
            catalog[TABLE].import(columns, rows.map { |row| [term, *row] })
          end
          states.each do |source_id, (refreshed, members, digest)|
            digest ||= "#{BEHIND_STAMP}#{STAMP_SEPARATOR}"
            catalog[SOURCES_TABLE].insert(source_id: source_id, refreshed_at: refreshed, members: members,
                                          century_words: digest)
          end
        end
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :missing, :with_fulltext, :sample_terms, :count_terms, :shares,
                           :count_share, :with_dates, :drop_dates, :count_term, :per_document, :scope_rows,
                           :write!, :clock, :century_words_digests, :source_states, :stamp_languages,
                           :documents_languages, :wall_clock, :same_state?, :legacy_times
    end
  end
end
