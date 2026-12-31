# frozen_string_literal: true

require_relative "indexer"
require_relative "silver_dates"
require_relative "century_placement"
require_relative "../query/date_basis"

module Nabu
  module Store
    # The words of the dated library, century by century (migration 072):
    # the denominator `vocab --by-century` divides a word's count by to
    # give a rate per million words.
    #
    # One row per (century, document language, passage language, licence
    # class, source): the dated documents and live passages in that
    # century and the words their text holds.
    #
    # == What a word is
    #
    # A token of the full-text index: the index keeps, for every passage,
    # how many tokens its text column holds (FTS5's document-size record,
    # passages_fts_docsize — the first varint of +sz+ is the text column's
    # count). The numerator `vocab --by-century` reads — the matching words
    # — comes from the same index's per-token record, so both sides of the
    # rate are counted by one tokenizer. Read straight off the size record,
    # no text is re-tokenized.
    #
    # == Which century
    #
    # The one `vocab --by-century` buckets a document in (Query::Century,
    # which reads its dated rows from here so the two can never drift): the
    # document's upstream, document-grain date rows; each row's earliest
    # year (an open start falls back to the end); an edition's print year
    # only when no other upstream row dates the text; silver estimates
    # never. A document whose rows fall in two centuries counts in both,
    # as it does in the command's document column; two rows in one
    # century count once. A document the placement rule counts in no
    # century (CenturyPlacement: a range over two centuries, a work dated
    # only by its author, a document config/century_placement.yml names)
    # is counted under century UNPLACED (0, no century's index), so the
    # command's "not placed" row has its words too.
    #
    # == Placement and cost
    #
    # Built in grouped SQL on the catalog connection with the fulltext
    # FILE attached read-only for one INSERT-SELECT (the lemma rollup's
    # pattern), wholesale: in both rebuild flavours behind the index and
    # the timeline, and in every builder refresh. A catalog before
    # migration 072, a missing fulltext file, or an index without
    # contentless identity (a legacy file whose rowids are not passage
    # ids) leaves the table empty — the command then says the counts are
    # not built, plainly, and scans nothing.
    module CenturyWords
      TABLE = :century_words
      DATES_TABLE = :century_word_dates
      FULLTEXT_ALIAS = :century_fulltext
      DOCSIZE_TABLE = :passages_fts_docsize

      COLUMNS = %i[century document_language language license_class source_id documents passages words].freeze

      Summary = Data.define(:rows, :words, :seconds)

      module_function

      def available?(catalog)
        catalog.table_exists?(TABLE)
      end

      # Built = the table exists and holds rows.
      def built?(catalog)
        available?(catalog) && !catalog[TABLE].empty?
      end

      # The dated rows `vocab --by-century` buckets, before any reader
      # filter: one row per upstream document-grain date row of a live
      # document, with document_id, not_before, not_after. Joined to
      # documents and sources so a reader can narrow by language, licence,
      # window or place on the same dataset. See the class note.
      def dated_dataset(catalog)
        axes = Sequel[:document_axes]
        SilverDates.upstream(catalog[:document_axes], axes: axes)
                   .join(:documents, id: axes[:document_id])
                   .join(:sources, id: Sequel[:documents][:source_id])
                   .where(Sequel[:documents][:withdrawn] => false)
                   .where(axes[:passage_seq_from] => nil)
                   .where(text_date(catalog, axes))
      end

      # The effective licence class of a document (its override, else its
      # source's).
      def license_expr
        Sequel.function(:coalesce, Sequel[:documents][:license_override], Sequel[:sources][:license_class])
      end

      # Signed century index (Nabu::Timeline.century_index) of a historical
      # year expression, in SQL; year 0 does not occur (callers exclude it).
      def century_expr(year)
        magnitude = ((Sequel.function(:abs, year) - 1) / 100) + 1
        Sequel.case([[Sequel.expr(year) > Sequel.expr(0), magnitude]], Sequel.expr(0) - magnitude)
      end

      # Wholesale re-derivation. +fulltext_path+ names fulltext.sqlite3.
      def rebuild!(catalog:, fulltext_path:)
        build(catalog, fulltext_path, nil)
      end

      # Drop and re-derive ONE source's rows (the sync seam); an unknown
      # slug writes nothing.
      def refresh_source!(catalog:, fulltext_path:, slug:)
        source_id = available?(catalog) && catalog[:sources].where(slug: slug).get(:id)
        return Summary.new(rows: 0, words: 0, seconds: 0.0) unless source_id

        build(catalog, fulltext_path, source_id)
      end

      def build(catalog, fulltext_path, source_id)
        started = clock
        return Summary.new(rows: 0, words: 0, seconds: 0.0) unless available?(catalog)

        catalog.synchronize do
          rows = with_dates(catalog, source_id) { replace!(catalog, fulltext_path, source_id) }
          scope = source_id ? catalog[TABLE].where(source_id: source_id) : catalog[TABLE]
          Summary.new(rows: rows, words: scope.sum(:words).to_i, seconds: clock - started)
        end
      end

      # One line for the builder reports.
      def report_line(summary)
        "century words #{summary.rows} rows · #{summary.words} words (#{summary.seconds.round(1)}s)"
      end

      # TRUE for any row but an edition-class one, and for an edition row
      # only when its document has no other upstream dated document-grain
      # row (the search window's rule, CatalogJoin#text_date).
      def text_date(catalog, axes)
        klass = ->(table) { Sequel.function(:coalesce, table[:date_class], Query::DateBasis::ARTIFACT) }
        other = Sequel[:text_axes]
        texts = SilverDates.upstream(catalog.from(Sequel.as(:document_axes, :text_axes)), axes: other)
                           .where(other[:document_id] => axes[:document_id], other[:passage_seq_from] => nil)
                           .where(Sequel.|(Sequel.~(other[:not_before] => nil), Sequel.~(other[:not_after] => nil)))
                           .exclude(klass.call(other) => Query::DateBasis::EDITION)
        Sequel.|(Sequel.~(klass.call(axes) => Query::DateBasis::EDITION), ~texts.exists)
      end

      # One row per (document, century) pair of the dated rows (of one
      # source when +source_id+ is given).
      def with_dates(catalog, source_id)
        catalog.drop_table?(DATES_TABLE)
        catalog.create_table(DATES_TABLE, temp: true) do
          Integer :document_id, null: false
          Integer :century, null: false
          primary_key %i[document_id century]
        end
        axes = Sequel[:document_axes]
        year = Sequel.function(:coalesce, axes[:not_before], axes[:not_after])
        dated = dated_dataset(catalog)
        dated = dated.where(Sequel[:documents][:source_id] => source_id) if source_id
        unplaced = CenturyPlacement.unplaced_ids(catalog)
        pairs = dated.exclude(year => nil).exclude(year => 0)
                     .select(axes[:document_id], CenturyPlacement.century_key(axes, year, unplaced).as(:century))
                     .distinct
        catalog[DATES_TABLE].import(%i[document_id century], pairs)
        unplace!(catalog, DATES_TABLE)
        yield
      ensure
        catalog.drop_table?(DATES_TABLE)
      end

      # A document a placed row counts in a century is not also counted in
      # the UNPLACED row its too-wide rows name (CenturyPlacement): its
      # UNPLACED pairs are dropped from +table+ (a (document_id, century)
      # table).
      def unplace!(catalog, table)
        placed = catalog[table].exclude(century: CenturyPlacement::UNPLACED).select(:document_id)
        catalog[table].where(century: CenturyPlacement::UNPLACED, document_id: placed).delete
      end

      # The words were counted under the placement rule (CenturyPlacement):
      # the table holds the UNPLACED row, or no dated document with a live
      # passage is one the rule places nowhere (so the earlier rule counted
      # the same). False for a table counted under the earlier rule, which
      # put every range in its earliest century. +unplaced+: the ids
      # CenturyPlacement.unplaced_ids gives, when already read.
      def placed?(catalog, unplaced = nil)
        return true if catalog[TABLE].where(century: CenturyPlacement::UNPLACED).limit(1).any?

        unplaced ||= CenturyPlacement.unplaced_ids(catalog)
        axes = Sequel[:document_axes]
        spoken = catalog[:passages].where(document_id: axes[:document_id], withdrawn: false).exists
        nowhere = dated_dataset(catalog).where(spoken)
        # Two reads, each on an index of document_axes: the named
        # documents by their ids, the too-wide rows by their years.
        return false if !unplaced.empty? && !nowhere.where(axes[:document_id] => unplaced.to_a).empty?

        wide = CenturyPlacement.too_wide_search(catalog[:document_axes], axes)
        wide.nil? || nowhere.where(wide).empty?
      end

      # ATTACH cannot run inside a transaction, so it brackets the replace.
      # Returns the rows written. The rows are replaced in one transaction
      # in the write window (BuilderWrite): wholesale, a build that writes
      # nothing where the table held rows (no index file, an index without
      # its size record) is rolled back and fails. One source's slice may
      # legitimately come out empty (its documents undated or withdrawn).
      def replace!(catalog, fulltext_path, source_id)
        scope = -> { source_id ? catalog[TABLE].where(source_id: source_id) : catalog[TABLE] }
        write = lambda do |&fill|
          BuilderWrite.replace!(catalog, builder: "century words", rows: scope, allow_empty: !source_id.nil?) do
            scope.call.delete
            fill&.call
            scope.call.count
          end
        end
        return write.call unless fulltext_path && File.file?(fulltext_path.to_s)

        catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
        begin
          write.call { catalog[TABLE].import(COLUMNS, words_dataset(catalog)) if sized?(catalog) }
        ensure
          catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
        end
      end

      # The index carries a size record and contentless identity (rowid =
      # passage id); otherwise nothing is built.
      def sized?(catalog)
        master = catalog[Sequel[FULLTEXT_ALIAS][:sqlite_master]]
        return false unless master.where(type: "table", name: DOCSIZE_TABLE.to_s).any?

        !catalog[Sequel[FULLTEXT_ALIAS][Indexer::TABLE]].columns.include?(:passage_id)
      end

      # Per passage: its bucket keys and the hex of its size record's first
      # four bytes; then grouped, the hex decoded once per passage.
      def words_dataset(catalog)
        dates = Sequel[:dates]
        documents = Sequel[:documents]
        passages = Sequel[:passages]
        keys = %i[century document_language language license_class source_id]
        catalog.from(Sequel.as(DATES_TABLE, :dates))
               .join(:documents, id: dates[:document_id])
               .join(:sources, id: documents[:source_id])
               .join(:passages, document_id: dates[:document_id])
               .join(Sequel.as(Sequel[FULLTEXT_ALIAS][DOCSIZE_TABLE], :size), id: passages[:id])
               .where(passages[:withdrawn] => false)
               .select(dates[:century], documents[:language].as(:document_language), passages[:language],
                       license_expr.as(:license_class), documents[:source_id], documents[:id].as(:document_id),
                       Sequel.function(:hex, Sequel.function(:substr, Sequel[:size][:sz], 1, 4)).as(:head))
               .from_self(alias: :sized)
               .group(*keys)
               .select(*keys, Sequel.function(:count, :document_id).distinct.as(:documents),
                       Sequel.function(:count).*.as(:passages),
                       Sequel.function(:sum, text_tokens(Sequel[:head])).as(:words))
      end

      # The text column's token count (also Store::SourceWords'): the first
      # SQLite varint of the size record (big-endian 7-bit groups, the high bit marking a following
      # byte), decoded in SQL from the hex digits of its first bytes; four
      # bytes cover 268 million tokens, more than any passage holds.
      def text_tokens(hex)
        byte = lambda do |k|
          nibble = ->(i) { Sequel.function(:instr, "0123456789ABCDEF", Sequel.function(:substr, hex, i, 1)) - 1 }
          (nibble.call((2 * k) + 1) * 16) + nibble.call((2 * k) + 2)
        end
        b0, b1, b2, b3 = (0..3).map { |k| byte.call(k) }
        high = Sequel.expr(128)
        Sequel.case(
          [[Sequel.expr(b0) < high, b0],
           [Sequel.expr(b1) < high, ((b0 - 128) * 128) + b1],
           [Sequel.expr(b2) < high, ((b0 - 128) * 16_384) + ((b1 - 128) * 128) + b2]],
          ((b0 - 128) * 2_097_152) + ((b1 - 128) * 16_384) + ((b2 - 128) * 128) + b3
        )
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :build, :with_dates, :replace!, :sized?, :words_dataset, :clock, :text_date
    end
  end
end
