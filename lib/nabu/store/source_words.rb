# frozen_string_literal: true

require_relative "indexer"
require_relative "builder_write"
require_relative "century_words"
require_relative "source_aggregates"
require_relative "same_sentence_links"
require_relative "source_stats"
require_relative "tier_runs"

module Nabu
  module Store
    # The running words of the library per source and passage language,
    # and the copies a word count reads once (migration 083): what the word
    # commands (`freq`, `keywords`, `collocates --words`, through
    # Query::WordScope) take a scope's size from — exactly — and which
    # passages they leave out as copies of a text the scope holds already.
    #
    # == A word is the index's token
    #
    # A token of the full-text index, read off its size record
    # (passages_fts_docsize: the first varint of +sz+ is the text column's
    # count) — the unit every word count of the commands is in. Only the
    # passages the index holds are counted: the live passages of live
    # documents.
    #
    # == How it is read without the passage rows
    #
    # The passage rows hold the text and fill most of the catalogue, so they
    # are not read. Each source's passages lie in its runs of passage ids
    # (Store::TierRuns): a run's tokens are a range read of the size record.
    # A run of a source holding one language is that language's; in a run
    # of a source holding several, each language but the commonest is read
    # as a range of the language index (language, id) joined to the size
    # record, the passages of no language likewise, and the commonest
    # language is the rest. Passages filed since the tier runs were built
    # (above their mark) are read row by row.
    #
    # == Which passages are copies
    #
    # The count-once rules the library already keeps, at the passage grain:
    # - the work registry (Store::WorkRegistry): among the documents it
    #   files as EDITIONS of one work in one language, the one with the
    #   most index tokens is the text (ties: the source precedence of
    #   config/same_sentence.yml, then the document id); every other
    #   edition is a copy of it, and so is an EXCERPT of the work held in
    #   another source than that edition's. An excerpt of a work no edition
    #   holds (the Syriac corpus's homilies of a series) is a part, never a
    #   copy; witnesses (a tablet of a composite) and translations are
    #   their own texts and never copies.
    # - the same-sentence link (Store::SameSentenceLinks): a linked gold
    #   sentence that is not the counted copy of its group.
    # Declared coarseness: a holding the registry files as an edition is
    # folded whole into the fullest one, so a passage the fullest edition
    # lacks is left out with its copy; a manuscript transcription the
    # registry files as an edition folds the same way.
    #
    # The copies are kept as runs of passage ids (word_copy_runs), each of
    # one source, one passage language and one copied source, with the
    # passages and tokens the index holds inside it — so a reader leaves
    # out a run only when the source it copies is inside its own scope
    # (a copy of a printed book stays counted when the printed books are
    # not read).
    #
    # == When it is read
    #
    # Each source is stamped with its index state at the build (its last
    # index refresh and member count, Store::SourceAggregates). A source
    # whose state has moved since is read as it stands: its words are
    # estimated again and its copies are not left out, until the next
    # build. A catalogue without the tables, or never built, answers as
    # before they existed.
    #
    # == Placement and cost
    #
    # Wholesale, in both rebuild flavours and every builder refresh after
    # the tier runs, and alone through `rake builders:source_words`.
    # Measured time: the stage_timings ledger ("source words").
    module SourceWords
      TABLE = :source_words
      STAMPS_TABLE = :source_word_stamps
      RUNS_TABLE = :word_copy_runs
      FULLTEXT_ALIAS = :source_words_fulltext
      DOCSIZE_TABLE = :passages_fts_docsize
      LANGUAGE_INDEX = :passages_language_index
      COPIES_TABLE = :source_words_copies

      # The work registry roles a copy is found among (class note).
      EDITION = "edition"
      EXCERPT = "excerpt"

      # const: ids read per statement (SQLite bound-parameter comfort)
      SLICE = 2_000

      Summary = Data.define(:rows, :words, :copy_passages, :runs, :seconds, :problem) do
        def initialize(rows:, words:, copy_passages:, runs:, seconds:, problem: nil) = super
      end

      # One copy run as a reader takes it: ids [lo, hi], its source, the
      # source it copies, its passage language, and the passages and tokens
      # the index holds inside it.
      Run = Data.define(:lo, :hi, :source_id, :primary_source_id, :language, :passages, :words)

      module_function

      def available?(catalog)
        catalog.table_exists?(TABLE) && catalog.table_exists?(STAMPS_TABLE) && catalog.table_exists?(RUNS_TABLE)
      end

      # Built = the tables exist and some source is stamped.
      def built?(catalog)
        available?(catalog) && !catalog[STAMPS_TABLE].empty?
      end

      # The ids of the sources whose index state is the one stamped at the
      # build (class note); empty when nothing is built.
      def current_source_ids(catalog)
        return Set.new unless built?(catalog) && SourceAggregates.available?(catalog)

        stamps = catalog[STAMPS_TABLE].to_hash(:source_id, %i[refreshed_at members])
        now = catalog[SourceAggregates::TABLE].where(source_id: stamps.keys)
                                              .to_hash(:source_id, %i[fts_behind last_index_refresh_at
                                                                      fts_member_count])
        stamps.each_with_object(Set.new) do |(id, (refreshed, members)), current|
          behind, at, count = now[id]
          # the zone-free wall clock, or — a stamp of the earlier code —
          # Time#to_s in this process's zone (current as it always was
          # under the box's own zone, until the next build)
          same = [wall_clock(at), at.to_s].include?(refreshed.to_s)
          current << id if behind == false && same && count == members
        end
      end

      # A short signature of the last build (a reader's memo key).
      def signature(catalog)
        return nil unless built?(catalog)

        [catalog[STAMPS_TABLE].count, catalog[STAMPS_TABLE].max(:high_water), catalog[RUNS_TABLE].count]
      end

      # { [source_id, language] => [passages, words] } of +source_ids+
      # (and +languages+ when given).
      def sizes(catalog, source_ids:, languages: nil)
        ds = catalog[TABLE].where(source_id: source_ids.to_a)
        ds = ds.where(language: languages) if languages
        ds.select_map(%i[source_id language passages words]).to_h { |id, lang, p, w| [[id, lang], [p, w]] }
      end

      # The copy runs of +source_ids+ (and +languages+ when given), by lo.
      def runs(catalog, source_ids:, languages: nil)
        ds = catalog[RUNS_TABLE].where(source_id: source_ids.to_a)
        ds = ds.where(language: languages) if languages
        ds.order(:lo).select_map(%i[lo hi source_id primary_source_id language passages words])
          .map { |values| Run.new(*values) }
      end

      # [[lo, hi]] of the copy runs of +source_ids+ that copy a source of
      # +copied+, by lo.
      def ranges(catalog, source_ids:, copied:)
        catalog[RUNS_TABLE].where(source_id: source_ids.to_a, primary_source_id: copied.to_a).order(:lo)
                           .select_map(%i[lo hi])
      end

      # +ids+ (ascending) that lie in none of +ranges+ ([[lo, hi]]
      # ascending, disjoint) — one walk of both. With a block, +ids+ are
      # items in ascending order of the id the block gives, kept whole.
      def outside(ids, ranges, &id_of)
        return ids if ranges.empty?

        at = 0
        ids.reject do |item|
          id = id_of ? id_of.call(item) : item
          at += 1 while at < ranges.size && ranges[at][1] < id
          at < ranges.size && ranges[at][0] <= id
        end
      end

      # Wholesale re-derivation. +fulltext_path+ names fulltext.sqlite3;
      # +precedence+ the source order of config/same_sentence.yml.
      def rebuild!(catalog:, fulltext_path:, precedence: nil)
        started = clock
        problem = missing(catalog, fulltext_path)
        counted = nil
        catalog.synchronize do
          next if problem

          counted = with_fulltext(catalog, fulltext_path) do
            count(catalog, precedence || SameSentenceLinks.load_precedence)
          end
          write!(catalog, *counted)
        end
        if problem && available?(catalog) && !catalog[STAMPS_TABLE].empty?
          BuilderWrite.empty_build!("source words", reason: problem)
        end
        summary(catalog, problem, started)
      end

      def report_line(summary)
        return "source words NOT BUILT — #{summary.problem}; the tables are left as they were" if summary.problem

        "source words #{summary.rows} rows · #{summary.words} words · #{summary.copy_passages} copy passages " \
          "in #{summary.runs} runs (#{summary.seconds.round(1)}s)"
      end

      # What a build lacks, in one line, or nil when it can run.
      def missing(catalog, fulltext_path)
        return "the source words tables (migration 083)" unless available?(catalog)
        return "the full-text index (#{fulltext_path})" unless fulltext_path && File.file?(fulltext_path.to_s)
        return "the index-state record (migration 054)" unless SourceAggregates.available?(catalog)
        return "the tier runs (run rake builders:tier_runs)" unless TierRuns.snapshot(catalog).usable?
        return "the passage index #{LANGUAGE_INDEX}" unless catalog.indexes(:passages).key?(LANGUAGE_INDEX)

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
          catalog.drop_table?(Sequel[:temp][COPIES_TABLE])
          catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
        end
      end

      # [size rows, copy runs, stamps].
      def count(catalog, precedence)
        snapshot = TierRuns.snapshot(catalog)
        sizes = Hash.new { |hash, key| hash[key] = [0, 0] }
        add = ->(key, passages, words) { sizes[key].tap { |pair| pair[0] += passages.to_i }[1] += words.to_i }
        languages = source_languages(catalog)
        catalog[TierRuns::TABLE].order(:lo).select_map(%i[lo hi source_id]).each do |lo, hi, source_id|
          count_run(catalog, lo, hi, source_id, languages.fetch(source_id, []), add)
        end
        tail(catalog, snapshot.high_water).each do |source_id, language, n, words|
          add.call([source_id, language], n, words)
        end
        runs = copy_runs(catalog, precedence)
        [sizes.map { |(source_id, language), (n, words)| [source_id, language, n, words] }, runs,
         stamps(catalog, snapshot.high_water)]
      end

      # { source_id => its passage languages, commonest first } (the
      # per-source holdings counts, Store::SourceStats).
      def source_languages(catalog)
        catalog[SourceStats::LANG_TABLE].exclude(passages: 0)
                                        .order(:source_id, Sequel.desc(:passages), :language)
                                        .select_map(%i[source_id language])
                                        .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
      end

      # One tier run's passages and tokens per language, onto +add+.
      def count_run(catalog, low, high, source_id, languages, add)
        total_n, total_words = range_size(catalog, low, high)
        return if total_n.zero?

        rest_n = total_n
        rest_words = total_words
        minors = languages.drop(1).map { |language| [language, language] } + [[nil, ""]]
        minors.each do |language, key|
          n, words = language_size(catalog, low, high, language)
          next if n.zero?

          add.call([source_id, key], n, words)
          rest_n -= n
          rest_words -= words
        end
        add.call([source_id, languages.first.to_s], rest_n, rest_words) if rest_n.positive?
      end

      # [passages, tokens] the size record holds in ids [low, high].
      def range_size(catalog, low, high)
        row = catalog[Sequel[FULLTEXT_ALIAS][DOCSIZE_TABLE]].where(id: low..high)
                                                            .select(Sequel.function(:count).*.as(:n),
                                                                    Sequel.function(:sum, tokens(:sz)).as(:words))
                                                            .first
        [row[:n].to_i, row[:words].to_i]
      end

      # [passages, tokens] of the passages of +language+ (nil: of none) in
      # ids [low, high]: the language index's range, joined to the size record.
      def language_size(catalog, low, high, language)
        size = Sequel[:size]
        row = catalog.from(Sequel.lit("passages AS p INDEXED BY #{LANGUAGE_INDEX}"))
                     .join(Sequel.as(Sequel[FULLTEXT_ALIAS][DOCSIZE_TABLE], :size), id: Sequel[:p][:id])
                     .where(Sequel[:p][:language] => language, Sequel[:p][:id] => low..high)
                     .select(Sequel.function(:count).*.as(:n), Sequel.function(:sum, tokens(size[:sz])).as(:words))
                     .first
        [row[:n].to_i, row[:words].to_i]
      end

      # [source_id, language, passages, tokens] of the passages filed past
      # the tier runs' mark, read row by row.
      def tail(catalog, high_water)
        passages = Sequel[:passages]
        catalog[:passages].join(:documents, id: passages[:document_id])
                          .join(Sequel.as(Sequel[FULLTEXT_ALIAS][DOCSIZE_TABLE], :size), id: passages[:id])
                          .where(Sequel.expr(passages[:id]) > high_water)
                          .where(passages[:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
                          .group(Sequel[:documents][:source_id], Sequel.function(:coalesce, passages[:language], ""))
                          .select(Sequel[:documents][:source_id].as(:source_id),
                                  Sequel.function(:coalesce, passages[:language], "").as(:language),
                                  Sequel.function(:count).*.as(:n),
                                  Sequel.function(:sum, tokens(Sequel[:size][:sz])).as(:words))
                          .map { |row| row.values_at(:source_id, :language, :n, :words) }
      end

      # The first varint of a size record, in SQL (Store::CenturyWords).
      def tokens(column)
        CenturyWords.text_tokens(Sequel.function(:hex, Sequel.function(:substr, column, 1, 4)))
      end

      # -- the copies ---------------------------------------------------------

      # The copy runs (class note), as rows of RUNS_TABLE.
      def copy_runs(catalog, precedence)
        catalog.drop_table?(Sequel[:temp][COPIES_TABLE])
        catalog.create_table(COPIES_TABLE, temp: true) do
          Integer :id, primary_key: true
          Integer :source_id, null: false
          Integer :primary_source_id, null: false
          String :language, null: false
        end
        work_copies(catalog, precedence)
        sentence_copies(catalog)
        islands(catalog)
      end

      # The passages of the documents the work registry files as copies.
      def work_copies(catalog, precedence)
        return unless catalog.table_exists?(:work_documents)

        primaries = copy_documents(catalog, precedence)
        passages = Sequel[:passages]
        primaries.each_slice(SLICE) do |slice|
          ids = slice.to_h
          rows = catalog[:passages].join(:documents, id: passages[:document_id])
                                   .where(passages[:document_id] => ids.keys, passages[:withdrawn] => false)
                                   .select(passages[:id].as(:id), Sequel[:documents][:source_id].as(:source_id),
                                           passages[:document_id].as(:document_id),
                                           Sequel.function(:coalesce, passages[:language], "").as(:language))
                                   .map { |row| row.values_at(:id, :source_id, :document_id, :language) }
          catalog[Sequel[:temp][COPIES_TABLE]].insert_ignore
                                              .import(%i[id source_id primary_source_id language],
                                                      rows.map { |id, source, doc, lang| [id, source, ids[doc], lang] })
        end
      end

      # [[copy document id, the source of the edition it copies]].
      def copy_documents(catalog, precedence)
        holdings = catalog[:work_documents].join(:documents, id: :document_id)
                                           .where(role: [EDITION, EXCERPT], Sequel[:documents][:withdrawn] => false)
                                           .select(:work_id, :document_id, :role,
                                                   Sequel.function(:coalesce, Sequel[:documents][:language], "")
                                                         .as(:language), Sequel[:documents][:source_id].as(:source_id))
                                           .map do |row|
          row.values_at(:work_id, :document_id, :role, :language,
                        :source_id)
        end
        sizes = document_tokens(catalog, holdings.map { |row| row[1] }.uniq)
        ranks = ranks(catalog, precedence)
        holdings.group_by { |work, _, _, language, _| [work, language] }.flat_map do |_, members|
          editions = members.select { |_, _, role, _, _| role == EDITION }
          next [] if editions.empty?

          primary = editions.min_by do |_, doc, _, _, source|
            [-sizes.fetch(doc, 0), ranks.fetch(source, ranks.size), doc]
          end
          _, kept, _, _, kept_source = primary
          members.filter_map do |_, doc, role, _, source|
            next if doc == kept || (role == EXCERPT && source == kept_source)

            [doc, kept_source]
          end
        end.uniq(&:first)
      end

      # { document id => the index tokens of its live passages } of
      # +documents+ — a holding's fullness in the unit the commands count,
      # whatever grain its passages are cut at (a treebank's sentence, an
      # edition's section).
      def document_tokens(catalog, documents)
        passages = Sequel[:passages]
        documents.each_slice(SLICE).with_object({}) do |slice, out|
          out.merge!(catalog[:passages].join(Sequel.as(Sequel[FULLTEXT_ALIAS][DOCSIZE_TABLE], :size), id: passages[:id])
                                       .where(passages[:document_id] => slice, passages[:withdrawn] => false)
                                       .group(passages[:document_id])
                                       .select(passages[:document_id].as(:document_id),
                                               Sequel.function(:sum, tokens(Sequel[:size][:sz])).as(:words))
                                       .to_hash(:document_id, :words))
        end
      end

      # { source_id => rank } by the declared precedence, the rest by slug.
      def ranks(catalog, precedence)
        listed = precedence.each_with_index.to_h
        catalog[:sources].select_hash(:id, :slug).sort_by { |_, slug| [listed.fetch(slug, listed.size), slug] }
                                                 .each_with_index.to_h { |(id, _), rank| [id, rank] }
      end

      # The linked same-sentence copies that are not their group's counted
      # one, each pointed at the source of that counted copy.
      def sentence_copies(catalog)
        table = SameSentenceLinks::TABLE
        return unless catalog.table_exists?(table)

        links = Sequel[:links]
        counted = Sequel[:counted_copy]
        primary = catalog.from(Sequel.as(table, :counted_copy))
                         .where(counted[:language] => links[:language], counted[:group_key] => links[:group_key],
                                counted[:linked] => true, counted[:counted] => true)
                         .select(counted[:source_id]).limit(1)
        rows = catalog.from(Sequel.as(table, :links)).join(:passages, id: links[:passage_id])
                      .where(links[:linked] => true, links[:counted] => false, Sequel[:passages][:withdrawn] => false)
                      .select(links[:passage_id], links[:source_id],
                              Sequel.function(:coalesce, primary, links[:source_id]),
                              Sequel.function(:coalesce, Sequel[:passages][:language], ""))
        catalog[Sequel[:temp][COPIES_TABLE]].insert_ignore.import(%i[id source_id primary_source_id language], rows)
      end

      # The copies cut into runs of consecutive ids of one source, copied
      # source and language, each with the passages and tokens the index
      # holds inside it.
      def islands(catalog)
        copies = Sequel[:copies]
        numbered = catalog.from(Sequel.as(Sequel[:temp][COPIES_TABLE], :copies))
                          .select(copies[:id], copies[:source_id], copies[:primary_source_id], copies[:language],
                                  (copies[:id] - Sequel.function(:row_number).over(
                                    partition: [copies[:source_id], copies[:primary_source_id], copies[:language]],
                                    order: copies[:id]
                                  )).as(:island))
        keys = %i[source_id primary_source_id language island]
        size = Sequel[:size]
        catalog.from(Sequel.as(numbered, :numbered))
               .left_join(Sequel.as(Sequel[FULLTEXT_ALIAS][DOCSIZE_TABLE], :size), id: Sequel[:numbered][:id])
               .group(*keys.map { |key| Sequel[:numbered][key] })
               .select(Sequel.function(:min, Sequel[:numbered][:id]).as(:lo),
                       Sequel.function(:max, Sequel[:numbered][:id]).as(:hi),
                       Sequel[:numbered][:source_id].as(:source_id),
                       Sequel[:numbered][:primary_source_id].as(:primary_source_id),
                       Sequel[:numbered][:language].as(:language), Sequel.function(:count, size[:id]).as(:passages),
                       Sequel.function(:coalesce, Sequel.function(:sum, tokens(size[:sz])), 0).as(:words))
               .map { |row| row.values_at(:lo, :hi, :source_id, :primary_source_id, :language, :passages, :words) }
      end

      # [[source_id, refreshed_at, members, high_water]] of every source
      # whose index is current (a source behind or unrecorded is not
      # stamped: it is read as it stands).
      def stamps(catalog, high_water)
        catalog[SourceAggregates::TABLE].where(fts_behind: false)
                                        .select_map(%i[source_id last_index_refresh_at fts_member_count])
                                        .map { |id, at, members| [id, at && wall_clock(at), members, high_water] }
      end

      # The index refresh time as the wall clock the catalogue stores, no
      # zone (CenturyTermWords#wall_clock): the column is a zone-free local
      # time read in the reading process's zone, so an offset in the stamp
      # would compare differently under TZ=UTC. A stamp written by earlier
      # code is still accepted in that code's form (#current_source_ids).
      def wall_clock(value)
        value.respond_to?(:strftime) ? value.strftime("%Y-%m-%dT%H:%M:%S.%N") : value.to_s
      end

      # One transaction in the catalogue's write window (BuilderWrite).
      def write!(catalog, sizes, runs, stamps)
        BuilderWrite.replace!(catalog, builder: "source words", rows: -> { catalog[TABLE] }) do
          [TABLE, STAMPS_TABLE, RUNS_TABLE].each { |table| catalog[table].delete }
          catalog[TABLE].import(%i[source_id language passages words], sizes)
          catalog[RUNS_TABLE].import(%i[lo hi source_id primary_source_id language passages words], runs)
          catalog[STAMPS_TABLE].import(%i[source_id refreshed_at members high_water], stamps)
        end
      end

      def summary(catalog, problem, started)
        if problem
          return Summary.new(rows: 0, words: 0, copy_passages: 0, runs: 0, seconds: clock - started,
                             problem: problem)
        end

        Summary.new(rows: catalog[TABLE].count, words: catalog[TABLE].sum(:words).to_i,
                    copy_passages: catalog[RUNS_TABLE].sum(:passages).to_i, runs: catalog[RUNS_TABLE].count,
                    seconds: clock - started)
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :missing, :with_fulltext, :count, :source_languages, :count_run, :range_size,
                           :language_size, :tail, :tokens, :copy_runs, :work_copies, :copy_documents,
                           :document_tokens, :ranks, :sentence_copies, :islands, :stamps, :write!, :summary, :clock,
                           :wall_clock
    end
  end
end
