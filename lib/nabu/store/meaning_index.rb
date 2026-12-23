# frozen_string_literal: true

require_relative "../normalize"

module Nabu
  module Store
    # The meaning lane of the fulltext index (architecture §11, lookup by
    # meaning): one FTS5 row per live dictionary entry over the text a
    # meaning lookup judges — the entry's short GLOSS and the LEADING
    # SENSES of its body (the first LEADING_LINES non-blank lines, each cut
    # at LINE_CHARS) — so `define --meaning WORD` finds its candidates by
    # an index read instead of a scan of the shelf, with or without --lang.
    #
    # == Shape: contentless, keyed by the catalog entry id
    #
    # dictionary_meanings is CONTENTLESS (content='', contentless_delete=1)
    # with rowid = dictionary_entries.id: the catalog row is the text's one
    # home, and the reader (Query::MeaningLookup) fetches the candidates
    # back by primary key to rank them — the index only narrows. Three
    # indexed columns:
    #   - senses: the gloss and the leading lines, each folded the generic
    #     way (Normalize.search_form, no language — the defining language is
    #     a metalanguage), one per line; the query folds the same one way;
    #   - language: the dictionary's language as Indexer.language_token
    #     (lakk, lakkxneoass) — --lang filters INSIDE the MATCH;
    #   - source: the owning source's Indexer.source_token — the slice key a
    #     sync deletes by (an FTS posting read, the GlossIndex precedent).
    # FTS tokens are whole words, so the candidate set is exactly the
    # entries whose gloss or leading lines carry the word whole ("king"
    # never finds "kingship"); the reader's tiers then judge each one.
    #
    # dictionary_meanings_scope records, per source, the dictionaries and
    # entries THIS build indexed — the reader's "searched" honesty and the
    # doctor's coverage line.
    #
    # == Lifecycle (the token-gloss lane contract)
    #
    # The reference rebuild derives it whole (stage "meaning"); a sync of a
    # dictionary-bearing source re-derives that source's slice when the
    # lane exists (whole-slice grain: an entry's row is a pure function of
    # its catalog row, but the load hands the indexer no entry delta); an
    # incremental rebuild over an index stamped before the lane existed
    # builds it standalone (reconcile_stages!), as does
    # `rake index:meaning`. Each source is written in its own transaction
    # with its scope row, so a death mid-build leaves whole sources only —
    # `index doctor` counts what is in scope. Derived, disposable, never
    # migrated — the Indexer stance.
    module MeaningIndex
      TABLE = :dictionary_meanings
      SCOPE_TABLE = :dictionary_meanings_scope
      STAGE = "meaning"

      # const: how much of a body is its "leading sense" — measured on the
      # held shapes (2026-12-21): ORACC sense lines, Abbott-Smith's
      # numbered senses and Middle Liddell's roman ones all sit in the
      # first six lines; a line past LINE_CHARS is a citation run, not a
      # definition. A change here changes what is indexed: bump
      # Indexer::STAGE_VERSIONS["meaning"] with it.
      LEADING_LINES = 6
      LINE_CHARS = 240
      # const: the body prefix read (LEADING_LINES × LINE_CHARS bound).
      HEAD_CHARS = LEADING_LINES * LINE_CHARS

      # Raw FTS5 DDL — the Indexer's scoped raw-DDL exception (virtual
      # tables have no Sequel API).
      CREATE_TABLE = <<~SQL
        CREATE VIRTUAL TABLE dictionary_meanings USING fts5(
          senses,
          language,
          source,
          content = '', contentless_delete = 1,
          tokenize = 'unicode61 remove_diacritics 2'
        )
      SQL

      # const: a write-batch size (statement bound), not a corpus claim
      BATCH_SIZE = 2_000

      module_function

      def built?(fulltext) = fulltext.table_exists?(TABLE) && fulltext.table_exists?(SCOPE_TABLE)

      # The one fold both sides share (class note): the generic fold
      # (Normalize.search_form with no language — downcase, marks
      # stripped, NFC) computed in ONE decomposition instead of its four
      # normalization passes, since the reader folds every candidate's
      # gloss and lines (measured 2026-12-21: 23 µs against 42 for a
      # 150-character Sanskrit gloss); an ASCII text is its own downcase.
      # A change here re-folds the indexed text: bump
      # Indexer::STAGE_VERSIONS["meaning"] with it.
      def fold(text)
        text = text.to_s
        return text.downcase if text.ascii_only?

        text.downcase.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").unicode_normalize(:nfc)
      end

      # The body head's first non-blank lines, cut at LINE_CHARS (raw) —
      # the leading senses. The reader judges these same lines.
      def leading_lines(head)
        head.to_s.split("\n").reject { |line| line.strip.empty? }.first(LEADING_LINES)
            .map { |line| line[0, LINE_CHARS] }
      end

      # The indexed text of one entry: its gloss and leading lines, folded,
      # one per line ("" when the entry carries neither).
      def senses_text(gloss, head)
        [gloss.to_s, *leading_lines(head)].reject { |text| text.strip.empty? }.map { |text| fold(text) }.join("\n")
      end

      # The MATCH expression for a folded +word+ (a phrase over the senses
      # column), narrowed to +languages+ (dictionary language codes) when
      # given; nil when the word has no indexable character ("%").
      def match_expression(folded, languages: nil)
        return nil unless folded.match?(/[[:alnum:]]/)

        expression = %(senses : "#{folded.gsub('"', '""')}")
        return expression if languages.nil?

        tokens = languages.map { |code| %("#{Indexer.language_token(code)}") }.uniq
        "#{expression} AND language : (#{tokens.join(' OR ')})"
      end

      # The entry ids whose indexed senses carry +folded+ whole, in id
      # order, at most +limit+ (the caller asks one past its cap to know
      # the cap was passed). +ranked+ orders them by FTS5's bm25 rank
      # instead — a short senses text that is mostly the word ("king")
      # first — so a bounded read takes the likeliest definitions.
      def candidate_ids(fulltext, folded, languages: nil, limit: nil, ranked: false)
        expression = match_expression(folded, languages: languages)
        return [] if expression.nil?

        dataset = fulltext[TABLE].where(Sequel.lit("dictionary_meanings MATCH ?", expression))
                                 .order(ranked ? :rank : :rowid).select(:rowid)
        dataset = dataset.limit(limit) if limit
        dataset.select_map(:rowid)
      end

      # The source slugs the last build indexed.
      def scope_slugs(fulltext) = fulltext[SCOPE_TABLE].select_map(:slug)

      # Drop and derive the whole lane over every dictionary-bearing source.
      # +stamp+ advances the stage stamp (the standalone/rake path; the
      # reference rebuild stamps every stage itself). Returns
      # {entries:, dictionaries:, sources:}.
      def rebuild!(catalog:, fulltext:, stamp: false)
        fulltext.drop_table?(TABLE)
        fulltext.drop_table?(SCOPE_TABLE)
        fulltext.run(CREATE_TABLE)
        create_scope_table(fulltext)
        totals = { entries: 0, dictionaries: 0, sources: 0 }
        dictionary_sources(catalog).each do |slug, source_id|
          dictionaries, entries = fulltext.transaction { insert_source(catalog, fulltext, slug, source_id) }
          totals[:entries] += entries
          totals[:dictionaries] += dictionaries
          totals[:sources] += 1
        end
        Indexer.stamp_stages!(fulltext, versions: { STAGE => Indexer::STAGE_VERSIONS.fetch(STAGE) }) if stamp
        totals
      end

      # Re-derive ONE source's slice (sync time). Hands-off (nil) when the
      # lane does not exist, or the source neither holds a dictionary nor
      # sits in the last build's scope. Returns the source's indexed entry
      # count (0 when it no longer holds a dictionary).
      def refresh_source!(catalog:, fulltext:, slug:)
        return nil unless built?(fulltext)

        source_id = catalog[:sources].where(slug: slug).get(:id)
        holds = !source_id.nil? && !catalog[:dictionaries].where(source_id: source_id).empty?
        return nil unless holds || !fulltext[SCOPE_TABLE].where(slug: slug).empty?

        fulltext.transaction do
          source_rowids(fulltext, slug).each_slice(BATCH_SIZE) do |batch|
            fulltext[TABLE].where(rowid: batch).delete
          end
          fulltext[SCOPE_TABLE].where(slug: slug).delete
          holds ? insert_source(catalog, fulltext, slug, source_id).last : 0
        end
      end

      # [[slug, source_id]] of every source holding a dictionary, by slug.
      def dictionary_sources(catalog)
        catalog[:sources].where(id: catalog[:dictionaries].select(:source_id))
                         .order(:slug).select_map(%i[slug id])
      end

      # Index +slug+'s live entries and write its scope row. Returns
      # [dictionaries, entries].
      def insert_source(catalog, fulltext, slug, source_id)
        source = Indexer.source_token(slug)
        entries = 0
        batch = []
        source_entries(catalog, source_id).each do |row|
          text = senses_text(row[:gloss], row[:head])
          next if text.empty?

          batch << { rowid: row[:id], senses: text, language: Indexer.language_token(row[:language]),
                     source: source }
          next if batch.size < BATCH_SIZE

          fulltext[TABLE].multi_insert(batch)
          entries += batch.size
          batch = []
        end
        fulltext[TABLE].multi_insert(batch) unless batch.empty?
        entries += batch.size
        dictionaries = catalog[:dictionaries].where(source_id: source_id).count
        fulltext[SCOPE_TABLE].insert(slug: slug, dictionaries: dictionaries, entries: entries)
        [dictionaries, entries]
      end

      def create_scope_table(fulltext)
        fulltext.create_table(SCOPE_TABLE) do
          String :slug, primary_key: true
          Integer :dictionaries, null: false
          Integer :entries, null: false
        end
      end

      # The source's live entries with their dictionary's language and the
      # body head, streamed one dictionary at a time through the
      # dictionary-keyed index (no ORDER BY: an id order would invite a
      # whole-table walk per source; the rowids are explicit, so insert
      # order is immaterial).
      def source_entries(catalog, source_id)
        return enum_for(:source_entries, catalog, source_id) unless block_given?

        catalog[:dictionaries].where(source_id: source_id).order(:id).select_map(%i[id language])
                              .each do |dictionary_id, language|
          catalog[:dictionary_entries].where(dictionary_id: dictionary_id, withdrawn: false)
                                      .select(:id, :gloss, Sequel.function(:substr, :body, 1, HEAD_CHARS).as(:head))
                                      .each { |row| yield row.merge(language: language) }
        end
      end

      # The rowids the lane holds for +slug+, found through the source
      # sentinel column (an FTS posting-list read).
      def source_rowids(fulltext, slug)
        fulltext[TABLE].where(Sequel.lit("dictionary_meanings MATCH ?", %(source : "#{Indexer.source_token(slug)}")))
                       .select_map(:rowid)
      end
    end
  end
end
