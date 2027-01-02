# frozen_string_literal: true

require_relative "../eta"
require_relative "builder_write"
require_relative "indexer"
require_relative "silver_lemma_indexer"
require_relative "source_aggregates"
require_relative "lect_facets"
require_relative "../lects"

module Nabu
  module Store
    # The lemma attestation instrument's builder (P121-2): three precompiled
    # catalog rollups (migration 038) so the `lemma` and `language --curve /
    # --mixing` desks read a handful of indexed rows — never a live scan of
    # passages or passage_lemmas (the desk-commands law).
    #
    # - lemma_rollup: attestations per (lemma, language, century, basis,
    #   grade, source). lemma is passage_lemmas.lemma_folded — the folded
    #   lookup key, so the desk folds its query exactly like search --lemma.
    #   language is the stored PASSAGE code the lemma was folded under
    #   (passage_lemmas.language): in a monolingual document that is the
    #   document's own code, and in a mixed one it keeps a Greek lemma inside
    #   a Latin-tagged document under grc, where its fold belongs. grade is
    #   the passage_lemmas tier — "gold" (treebank / verified annotation) or
    #   "silver" (automatic: the local-lemmas shelf projection plus any source
    #   declared lemma_tier: silver); the equivalence tier is not a lemma
    #   attestation and stays out. occurrences counts passage attestations —
    #   the passage_lemmas grain (one row per distinct lemma per passage);
    #   per-token counts are not stored anywhere derived, and re-reading
    #   annotations_json here would be the live scan this table exists to
    #   avoid. documents counts distinct documents. occurrences_once /
    #   documents_once (migration 057) leave out the passages the
    #   same-sentence link discounts (Store::SameSentenceLinks: a gold
    #   sentence held in several sources counts under its primary copy
    #   only) — what library-wide gold figures read; occurrences /
    #   documents stay every copy, the per-source view.
    # - language_curve: documents + passages per (language, century, basis,
    #   source), language = the passage code falling back to the document's.
    # - language_mix: one row per live document — its sorted distinct
    #   passage-language inventory and how many times the language changes
    #   between adjacent passages in sequence order.
    # - lemma_rollup.stage (migration 067): the attesting document's lect
    #   stage — the anchor:stage head of its materialized lect resolution
    #   (Store::LectFacets; "grc:koi/att" → "grc:koi"), set only when the
    #   passage language is the document's own code or the stage's anchor.
    # - lemma_denominators (migration 067): lemma_rollup's occurrences
    #   summed over every lemma per (language, century, basis, stage,
    #   grade, source) — the lemmatized words a rate per million divides
    #   by, in the numerator's own grain (a word = one lemma attestation).
    #   Written right after the lemma rows, wholesale and per source.
    # - tokens (migration 068), on both tables: the running words — every
    #   token carrying the lemma, a repeat inside a passage counted each
    #   time (passage_lemmas.tokens summed; Indexer.word_token? leaves
    #   punctuation out). What the card's rate per million words divides:
    #   tokens by tokens. NULL wherever any index row of the cell lacks
    #   the count (an index built before it) — never a partial sum.
    #
    # == Century semantics: the envelope MIDPOINT
    #
    # A document's date is the envelope of its document-grain axis rows
    # (passage_seq_from NULL): MIN(not_before) .. MAX(not_after), an open end
    # falling back to the other bound. The rollup buckets the envelope's
    # MIDPOINT — unlike vocab --by-century's earliest-year bucketing, which
    # shifts every ranged document early; a lemma's first/last attestation
    # read off midpoints is the less biased point estimate for a profile
    # built from many documents of mixed precision. The arithmetic runs on
    # astronomical years (1 BCE = 0) so the missing year 0 cannot skew a
    # BCE/CE-straddling midpoint, floors the half, converts back to
    # historical years, then takes Nabu::Timeline's signed century index
    # (-2 = 2nd c. BCE, 1 = 1st c. CE). All in SQL — the build stays
    # set-based over millions of rows. basis is the envelope's date class
    # (document_axes.date_class): "composition" for author-era dating,
    # "artifact" for the object/witness dates the NULL class means; a
    # document mixing both reads as artifact (MIN). P122-1: silver
    # estimates (Store::SilverDates) date ONLY documents no upstream row
    # dates, and then under basis "silver" — an estimate never widens or
    # relabels an upstream envelope. Undated documents keep century AND
    # basis NULL — one honest undated row per remaining key.
    #
    # == Placement and the cross-file join
    #
    # passage_lemmas lives in fulltext.sqlite3; dates and documents live in
    # the catalog. The build ATTACHes the fulltext FILE onto the catalog
    # connection for the duration of one INSERT-SELECT (read-only use), so
    # the whole derivation is grouped SQL — no per-row Ruby. No fulltext
    # file (or one without passage_lemmas) leaves lemma_rollup empty, the
    # honest absence the desk words as "not built". The two catalog-only
    # rollups build regardless.
    #
    # Derived by construction: f(catalog + fulltext) — drop-and-reproject
    # wholesale at rebuild, incremental rebuild and builders:refresh; per
    # source after a sync; lemma rows again after a standalone silver-lemma
    # projection (lemma-enrich --index-only).
    module LemmaRollup
      LEMMA_TABLE = :lemma_rollup
      CURVE_TABLE = :language_curve
      MIX_TABLE = :language_mix
      DENOMINATOR_TABLE = :lemma_denominators
      TABLES = [LEMMA_TABLE, CURVE_TABLE, MIX_TABLE, DENOMINATOR_TABLE].freeze

      # The insert column lists, in projection order (named, never read off
      # the dataset — Dataset#columns would execute the grouped query).
      COLUMNS = {
        LEMMA_TABLE => %i[lemma language century basis stage grade source_id layer_source_id occurrences documents
                          occurrences_once documents_once tokens],
        CURVE_TABLE => %i[language century basis source_id documents passages],
        MIX_TABLE => %i[document_id source_id urn languages language_count switches]
      }.freeze

      GRADES = [Indexer::GOLD_TIER, SilverLemmaIndexer::TIER].freeze

      # The date class a NULL document_axes.date_class stands for (migration
      # 034: the artifact/typed date the source asserts about the object).
      ARTIFACT_BASIS = "artifact"
      EDITION_BASIS = "edition"

      # The schema alias the fulltext file is attached under, and the
      # connection-scoped temp table holding one dated row per document.
      FULLTEXT_ALIAS = :rollup_fulltext
      DATES_TABLE = :rollup_document_dates
      STAGES_TABLE = :rollup_document_stages

      # What one build wrote, with its elapsed wall time; +links+ is the
      # same-sentence link build that heads a wholesale run
      # (SameSentenceLinks::Summary, nil on a per-source refresh).
      Summary = Data.define(:lemma_rows, :curve_rows, :mix_rows, :seconds, :links, :denominator_rows) do
        def initialize(lemma_rows:, curve_rows:, mix_rows:, seconds:, links: nil, denominator_rows: 0)
          super
        end
      end

      # The alias the same-sentence link table joins under.
      LINK_ALIAS = :ssl

      # == The wholesale lemma rollup in pieces
      #
      # MEASURED 2027-01-02: the wholesale rollup ran as ONE INSERT-SELECT
      # in the catalogue's write window for 54 minutes without finishing
      # (about 198 million lemma index rows), printed nothing and could not
      # be stopped short of KILL. Its plan drove from passage_lemmas in
      # LEMMA order (SQLite scans the postings index, whose first column
      # leads the GROUP BY) and hopped to passages and back to the lemma
      # row by key at random across two files of 206 and 82 GB: 1.86
      # million rows of one lemma range read in 141 s, 76 µs a row, I/O
      # bound. The per-source plan (the sync's: documents → passages →
      # passage_lemmas by the passage_id index) reads in passage order:
      # perseus-latin's 5.43 million rows in 10 s, 1.9 µs a row.
      #
      # So the wholesale build reads in PIECES of that plan, each one
      # statement into a connection-scoped (temp) shadow table, outside the
      # write window: a piece is a run of whole sources (at most
      # .piece_rows estimated lemma rows and .piece_passages passages), or
      # a document range of one source too big for one piece. Every
      # grouping key carries the source, and the pieces of one source
      # partition its documents, so summing a source's piece rows key by
      # key gives the one statement's row exactly — documents counted
      # distinct included. One line per piece goes to +progress+. Only the
      # SWAP takes the write window: one transaction clears lemma_rollup
      # and copies the shadow in (about 40 s for 7 million rows, measured
      # on a copy of the live table's shape). A stop before the swap (a
      # TERM is delivered as soon as a statement returns) leaves the table
      # as the last build wrote it, and the shadow goes with the
      # connection; a stop inside the swap rolls it back. Readers never see
      # a half-written table.
      #
      # A source written while the pieces are read (its source_aggregates
      # row moved: a load, an index refresh) is read again inside the
      # swap's transaction, where no one else writes, so a sync's own
      # per-source refresh that landed meanwhile is never overwritten by
      # older rows. The document dates of the build are those read at its
      # start (as before); a written source's are read again with it.

      # const: estimated lemma index rows one piece reads at most (about 8 s at the measured 1.9 µs a row)
      PIECE_ROWS = 4_000_000
      # const: passages one piece walks at most (a source without lemma rows still costs a key seek a passage)
      PIECE_PASSAGES = 4_000_000
      # const: documents per source read to estimate its lemma rows per passage
      SAMPLE_DOCUMENTS = 16

      SHADOW_TABLE = :rollup_lemma_shadow
      PARTS_TABLE = :rollup_lemma_parts
      # The count columns a source's pieces sum; every other column is a key.
      SUMMED = %i[occurrences documents occurrences_once documents_once].freeze

      # One piece of the wholesale build: +sources+ (ids) read whole, or one
      # source's documents +range+ (part +part+ of +parts+).
      Piece = Data.define(:sources, :range, :part, :parts, :label, :estimate)

      class << self
        # The piece bounds (tests shrink them to cut a fixture finely).
        attr_writer :piece_rows, :piece_passages

        def piece_rows = @piece_rows || PIECE_ROWS

        def piece_passages = @piece_passages || PIECE_PASSAGES
      end

      module_function

      # The lemma rollup's input size: the lemma index's row count (its
      # highest rowid — instant, and within a fraction of a percent of the
      # gold and silver rows the rollup reads), nil without an index.
      def input_rows(catalog, fulltext_path)
        return nil unless attachable?(fulltext_path)

        catalog.synchronize do
          catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
          begin
            lemma_source?(catalog) ? catalog[Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE]].max(:rowid).to_i : nil
          ensure
            catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
          end
        end
      end

      # Feature detection: a catalog predating migration 038 has none of the
      # tables — every builder entry point is then a clean no-op.
      def available?(catalog)
        catalog.table_exists?(LEMMA_TABLE)
      end

      # Wholesale recompute of all three rollups. +fulltext_path+ names the
      # fulltext.sqlite3 file (nil / absent = no lemma rows). Callers
      # announce the one "lemma rollups" stage themselves. The
      # same-sentence links rebuild FIRST (their *_once columns read them);
      # +precedence+ nil reads config/same_sentence.yml. +progress+: a
      # callable handed each stage's name as it begins (a StatementTicker's
      # #stage — each stage is one long statement nothing in this process
      # can tick through); nil = silent.
      def rebuild!(catalog:, fulltext_path:, precedence: nil, progress: nil)
        started = clock
        return Summary.new(lemma_rows: 0, curve_rows: 0, mix_rows: 0, seconds: 0.0) unless available?(catalog)

        progress&.call("same-sentence links")
        links = SameSentenceLinks.rebuild!(catalog: catalog, fulltext_path: fulltext_path, precedence: precedence)
        progress&.call("document dates")
        with_dates(catalog) do
          progress&.call("language mix")
          mix = replace!(catalog, MIX_TABLE, mix_dataset(catalog, nil))
          progress&.call("date curve")
          curve = replace!(catalog, CURVE_TABLE, curve_dataset(catalog, nil))
          progress&.call("lemma rollup")
          lemmas = replace_lemmas!(catalog, fulltext_path, nil, progress: progress)
          progress&.call("lemma denominators")
          denominators = replace_denominators!(catalog, nil)
          Summary.new(lemma_rows: lemmas, curve_rows: curve, mix_rows: mix, seconds: clock - started, links: links,
                      denominator_rows: denominators)
        end
      end

      # Drop and re-derive ONE source's rows in all three rollups (the sync
      # seam). An unknown slug reports zeros.
      def refresh_source!(catalog:, fulltext_path:, slug:)
        started = clock
        zero = Summary.new(lemma_rows: 0, curve_rows: 0, mix_rows: 0, seconds: 0.0)
        return zero unless available?(catalog)

        source_id = catalog[:sources].where(slug: slug).get(:id)
        return zero if source_id.nil?

        with_dates(catalog, source_id: source_id) do
          mix = replace!(catalog, MIX_TABLE, mix_dataset(catalog, source_id), source_id: source_id)
          curve = replace!(catalog, CURVE_TABLE, curve_dataset(catalog, source_id), source_id: source_id)
          lemmas = replace_lemmas!(catalog, fulltext_path, source_id)
          denominators = replace_denominators!(catalog, source_id)
          Summary.new(lemma_rows: lemmas, curve_rows: curve, mix_rows: mix, seconds: clock - started,
                      denominator_rows: denominators)
        end
      end

      # Re-derive lemma_rollup alone (the standalone silver projection moves
      # only lemma rows) and the denominators that sum it. Returns the
      # lemma row count. +progress+ as rebuild!'s (one line a piece).
      def refresh_lemmas!(catalog:, fulltext_path:, progress: nil)
        return 0 unless available?(catalog)

        with_dates(catalog) do
          replace_lemmas!(catalog, fulltext_path, nil, progress: progress).tap { replace_denominators!(catalog, nil) }
        end
      end

      # -- the denominators (migration 067) ---------------------------------

      # The lemmatized words of each (language, century, basis, stage,
      # grade, source) cell: lemma_rollup's occurrences summed over every
      # lemma — the rate's denominator in the numerator's own grain (one
      # distinct lemma in one passage). Read off the rollup just written, so
      # the two can never disagree; a few thousand rows the desks read by
      # index. A catalog before migration 067 skips it (0).
      def replace_denominators!(catalog, source_id)
        return 0 unless catalog.table_exists?(DENOMINATOR_TABLE)

        rollup = catalog[LEMMA_TABLE]
        rollup = rollup.where(source_id: source_id) if source_id
        once = lemma_columns(catalog).include?(:occurrences_once)
        keys = %i[language century basis stage grade source_id]
        keys << :layer_source_id if layered?(catalog, DENOMINATOR_TABLE)
        dataset = rollup.group(*keys).select(*keys, Sequel.function(:sum, :occurrences).as(:attestations))
        columns = keys + [:attestations]
        if once
          dataset = dataset.select_append(Sequel.function(:sum, :occurrences_once).as(:attestations_once))
          columns += [:attestations_once]
        end
        if catalog.schema(DENOMINATOR_TABLE).any? { |column, _| column == :tokens } && tokened?(catalog)
          dataset = dataset.select_append(complete_sum(Sequel[:tokens]).as(:tokens))
          columns += [:tokens]
        end
        replace!(catalog, DENOMINATOR_TABLE, dataset, source_id: source_id, columns: columns)
      end

      # -- the date bucket ------------------------------------------------

      # One row per DATED document: document_id, century (signed index of
      # the envelope midpoint), basis. See the class note for the math.
      # +documents+ (a document-id dataset or list) narrows the read to
      # those documents — the language curve of a registry node reads its
      # own documents' dates through this one definition.
      def document_dates(catalog, documents: nil)
        dated = Sequel.|(Sequel.~(not_before: nil), Sequel.~(not_after: nil))
        dated_basis = Sequel.case([[dated, Sequel.function(:coalesce, :date_class, ARTIFACT_BASIS)]], nil)
        document_grain = catalog[:document_axes].where(passage_seq_from: nil)
        document_grain = document_grain.where(document_id: documents) if documents
        upstream_dated = SilverDates.upstream(document_grain).where(dated).select(:document_id)
        # A print edition's year joins the envelope only when no other
        # upstream row dates the text (the search window's rule).
        klass = Sequel.function(:coalesce, :date_class, ARTIFACT_BASIS)
        text_dated = SilverDates.upstream(document_grain).where(dated).exclude(klass => EDITION_BASIS)
                                .select(:document_id)
        envelope = document_grain
                   .where(Sequel.|(Sequel.~(axis_source: SilverDates::AXIS_SOURCE),
                                   Sequel.~(document_id: upstream_dated)))
                   .where(Sequel.|(Sequel.~(klass => EDITION_BASIS), Sequel.~(document_id: text_dated)))
                   .group(:document_id)
                   .select(:document_id,
                           Sequel.function(:min, :not_before).as(:nb),
                           Sequel.function(:max, :not_after).as(:na),
                           Sequel.function(:min, dated_basis).as(:basis))
        low = Sequel.function(:coalesce, :nb, :na)
        high = Sequel.function(:coalesce, :na, :nb)
        sums = envelope.from_self(alias: :envelope)
                       .exclude(low => nil)
                       .select(:document_id, :basis, (astronomical(low) + astronomical(high)).as(:span_sum))
        mids = sums.from_self(alias: :sums).select(:document_id, :basis, floor_half(Sequel[:span_sum]).as(:mid))
        mids.from_self(alias: :mids).select(:document_id, century_of_astronomical(Sequel[:mid]).as(:century), :basis)
      end

      # The three helpers below compose SQL expressions: `x < 0` builds a
      # comparison node, so the Integer predicates (negative?/positive?)
      # do not apply.
      # rubocop:disable Style/NumericPredicate

      # Historical → astronomical year (1 BCE = 0, 2 BCE = -1; CE unchanged).
      def astronomical(year)
        Sequel.case([[year < 0, year + 1]], year)
      end

      # floor(value / 2) under SQLite's truncating integer division.
      def floor_half(value)
        Sequel.case([[value < 0, (value - 1) / 2]], value / 2)
      end

      # Signed century index of an astronomical year: a positive year is CE
      # ((y + 99) / 100); year a ≤ 0 is historical (a - 1) BCE, whose index
      # -((1 - a + 99) / 100) simplifies to -((100 - a) / 100).
      def century_of_astronomical(year)
        Sequel.case([[year > 0, (year + 99) / 100]], Sequel.expr(0) - ((Sequel.expr(100) - year) / 100))
      end
      # rubocop:enable Style/NumericPredicate

      # -- the three projections -------------------------------------------

      def mix_dataset(catalog, source_id)
        language = Sequel.function(:coalesce, Sequel[:passages][:language], Sequel[:documents][:language])
        ordered = live_passages(catalog, source_id)
                  .select(Sequel[:passages][:document_id], Sequel[:documents][:source_id],
                          Sequel[:documents][:urn], language.as(:language),
                          Sequel.function(:lag, language)
                                .over(partition: Sequel[:passages][:document_id],
                                      order: Sequel[:passages][:sequence]).as(:previous))
        switch = Sequel.case([[Sequel.&(Sequel.~(previous: nil), Sequel.~(language: nil),
                                        Sequel.~(Sequel[:previous] => Sequel[:language])), 1]], 0)
        ordered.from_self(alias: :ordered)
               .group(:document_id, :source_id, :urn)
               .select(:document_id, :source_id, :urn,
                       Sequel.function(:coalesce,
                                       Sequel.function(:group_concat, :language).distinct.order(:language),
                                       "").as(:languages),
                       Sequel.function(:count, :language).distinct.as(:language_count),
                       Sequel.function(:sum, switch).as(:switches))
      end

      def curve_dataset(catalog, source_id)
        language = Sequel.function(:coalesce, Sequel[:passages][:language], Sequel[:documents][:language])
        dates = Sequel[:dates]
        live_passages(catalog, source_id)
          .left_join(Sequel.as(DATES_TABLE, :dates), document_id: Sequel[:documents][:id])
          .exclude(language => nil)
          .group(language, dates[:century], dates[:basis], Sequel[:documents][:source_id])
          .select(language.as(:language), dates[:century], dates[:basis], Sequel[:documents][:source_id],
                  Sequel.function(:count, Sequel[:documents][:id]).distinct.as(:documents),
                  Sequel.function(:count).*.as(:passages))
      end

      # Per source (+source_id+ one id or a list; +documents+ an id range
      # narrowing it): drive from the sources' documents → passages →
      # passage_lemmas by its passage_id index, in passage order (a retired
      # v1 table refuses — require_v2_attached_lemmas!). The wholesale build
      # reads in such pieces (the class note). nil: the whole library in
      # one statement driven from passage_lemmas (CROSS JOIN pins SQLite's
      # join order), kept as the reference the pieces are tested against —
      # never run on the library (it reads in lemma order: the class note).
      def lemma_dataset(catalog, source_id, documents: nil)
        lemmas = Sequel[:pl]
        range = documents
        documents = Sequel[:documents]
        passages = Sequel[:passages]
        ds = if source_id
               require_v2_attached_lemmas!(catalog)
               passage_key = { lemmas[:passage_id] => passages[:id] }
               scope = catalog[:documents].where(documents[:source_id] => source_id)
               scope = scope.where(documents[:id] => range) if range
               scope.cross_join(:passages)
                    .where(passages[:document_id] => documents[:id])
                    .cross_join(Sequel.as(Sequel[FULLTEXT_ALIAS][:passage_lemmas], :pl))
                    .where(passage_key)
             else
               catalog.from(Sequel.as(Sequel[FULLTEXT_ALIAS][:passage_lemmas], :pl))
                      .cross_join(:passages)
                      .where(passages[:id] => lemmas[:passage_id])
                      .join(:documents, id: passages[:document_id])
             end
        dates = Sequel[:dates]
        ds = ds.left_join(Sequel.as(DATES_TABLE, :dates), document_id: documents[:id])
        keys = [lemmas[:lemma_folded].as(:lemma), lemmas[:language], dates[:century], dates[:basis]]
        if staged?(catalog)
          ds = ds.left_join(Sequel.as(STAGES_TABLE, :stages), document_id: documents[:id])
          keys << stage_expression(lemmas, documents).as(:stage)
        end
        keys += [lemmas[:tier].as(:grade), documents[:source_id]]
        # The asserting layer (migration 069; Store::LemmaLayers): NULL for
        # the passage's own rows, and on an index built before the column.
        if layered?(catalog, LEMMA_TABLE)
          keys << (lemma_layers?(catalog) ? lemmas[LemmaLayers::COLUMN] : Sequel.cast(nil, Integer))
                  .as(:layer_source_id)
        end
        grouped = ds.where(lemmas[:tier] => GRADES, passages[:withdrawn] => false, documents[:withdrawn] => false)
                    .group(*keys.map { |key| key.is_a?(Sequel::SQL::AliasedExpression) ? key.expression : key })
                    .select(*keys, Sequel.function(:count).*.as(:occurrences),
                            Sequel.function(:count, documents[:id]).distinct.as(:documents))
        if SameSentenceLinks.available?(catalog)
          # The count-once columns: a passage the same-sentence link discounts
          # (counted = false) leaves them; an unlinked passage has no row.
          discounted = { Sequel[LINK_ALIAS][:counted] => false }
          grouped = grouped.left_join(Sequel.as(SameSentenceLinks::TABLE, LINK_ALIAS), passage_id: passages[:id])
                           .select_append(Sequel.function(:sum,
                                                          Sequel.case([[discounted, 0]], 1)).as(:occurrences_once),
                                          Sequel.function(:count, Sequel.case([[discounted, nil]], documents[:id]))
                                                .distinct.as(:documents_once))
        end
        return grouped unless tokened?(catalog)

        tokens = lemma_tokens?(catalog) ? complete_sum(lemmas[:tokens]) : Sequel.cast(nil, Integer)
        grouped.select_append(tokens.as(:tokens))
      end

      # SUM(+column+) only when every row of the group carries a value —
      # NULL otherwise, so a partly counted cell never reads as complete.
      def complete_sum(column)
        complete = { Sequel.function(:count, column) => Sequel.function(:count).* }
        Sequel.case([[complete, Sequel.function(:sum, column)]], nil)
      end

      # The layer column arrives on lemma_rollup/lemma_denominators with
      # migration 069.
      def layered?(catalog, table)
        catalog.schema(table).any? { |column, _| column == :layer_source_id }
      end

      # Whether the attached lemma index carries the layer column.
      def lemma_layers?(catalog)
        catalog[Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE]].columns.include?(LemmaLayers::COLUMN)
      end

      # The tokens column arrives on lemma_rollup with migration 068.
      def tokened?(catalog)
        catalog.schema(LEMMA_TABLE).any? { |column, _| column == :tokens }
      end

      # Whether the attached lemma index carries its tokens column (a file
      # built before it lacks it until the next full rebuild).
      def lemma_tokens?(catalog)
        catalog[Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE]].columns.include?(:tokens)
      end

      # The attestation's stage: the document's staged lect, carried only
      # when the passage language is the document's own code or the
      # stage's anchor (a Greek lemma inside a staged Latin document stays
      # unstaged).
      def stage_expression(lemmas, documents)
        stages = Sequel[:stages]
        own = Sequel.|({ lemmas[:language] => documents[:language] }, { lemmas[:language] => stages[:anchor] })
        Sequel.case([[Sequel.&(Sequel.~(stages[:stage] => nil), own), stages[:stage]]], nil)
      end

      # The lemma_rollup insert columns: the count-once pair only on a
      # catalog carrying migration 057 (an older one keeps its old shape).
      def lemma_columns(catalog)
        columns = COLUMNS.fetch(LEMMA_TABLE)
        columns -= %i[occurrences_once documents_once] unless SameSentenceLinks.available?(catalog)
        columns -= [:stage] unless staged?(catalog)
        columns -= [:tokens] unless tokened?(catalog)
        columns -= [:layer_source_id] unless layered?(catalog, LEMMA_TABLE)
        columns
      end

      # The stage column arrives with migration 067; an older catalog keeps
      # its unstaged shape.
      def staged?(catalog)
        catalog.schema(LEMMA_TABLE).any? { |column, _| column == :stage }
      end

      def live_passages(catalog, source_id)
        ds = catalog[:passages]
             .join(:documents, id: Sequel[:passages][:document_id])
             .where(Sequel[:passages][:withdrawn] => false, Sequel[:documents][:withdrawn] => false)
        source_id ? ds.where(Sequel[:documents][:source_id] => source_id) : ds
      end

      # -- write plumbing ----------------------------------------------------

      # Materialize document_dates into a connection-scoped temp table with
      # a primary key (the three projections join it), run the block on that
      # same pinned connection, drop it after.
      def with_dates(catalog, source_id: nil)
        catalog.synchronize do
          catalog.drop_table?(DATES_TABLE)
          catalog.create_table(DATES_TABLE, temp: true) do
            Integer :document_id, primary_key: true
            Integer :century
            String :basis
          end
          catalog[DATES_TABLE].import(%i[document_id century basis], document_dates(catalog))
          stage_documents!(catalog, source_id) if staged?(catalog)
          begin
            yield
          ensure
            catalog.drop_table?(DATES_TABLE)
            catalog.drop_table?(STAGES_TABLE)
          end
        end
      end

      # One row per document whose materialized lect resolution names a
      # stage (Store::LectFacets: no facet row = the bare code, unstaged):
      # the anchor:stage head, variety/script/ortho tails dropped. The ids
      # are parsed by the registry's own grammar (Lects.parse_id).
      def stage_documents!(catalog, source_id)
        catalog.drop_table?(STAGES_TABLE)
        catalog.create_table(STAGES_TABLE, temp: true) do
          Integer :document_id, primary_key: true
          String :anchor, null: false
          String :stage, null: false
        end
        catalog[STAGES_TABLE].import(%i[document_id anchor stage], staged_rows(catalog, source_id))
      end

      # [document_id, anchor, stage] of every staged document (of one
      # source when +source_id+ is given).
      def staged_rows(catalog, source_id)
        return [] unless catalog.table_exists?(:document_facets)

        facets = catalog[:document_facets].where(facet: LectFacets::FACET).where(Sequel.like(:value, "%:%"))
        facets = facets.where(document_id: catalog[:documents].where(source_id: source_id).select(:id)) if source_id
        rows = facets.select_map(%i[document_id value])
        staged = rows.filter_map do |document_id, value|
          match = Nabu::Lects.parse_id(value)
          [document_id, match[:anchor], "#{match[:anchor]}:#{match[:stage]}"] if match && match[:stage]
        end
        staged.uniq(&:first)
      end

      # Read one source's document dates and stages again into the build's
      # working tables (a source written while the pieces were read).
      def reread_context!(catalog, source_id)
        documents = catalog[:documents].where(source_id: source_id).select(:id)
        catalog[DATES_TABLE].where(document_id: documents).delete
        catalog[DATES_TABLE].import(%i[document_id century basis], document_dates(catalog, documents: documents))
        return unless catalog.table_exists?(STAGES_TABLE)

        catalog[STAGES_TABLE].where(document_id: documents).delete
        catalog[STAGES_TABLE].import(%i[document_id anchor stage], staged_rows(catalog, source_id))
      end

      # One table's rows (one source's when +source_id+ is given) replaced
      # in one transaction in the catalogue's write window (BuilderWrite).
      # Wholesale, a projection that comes out empty where the table held
      # rows is rolled back and fails; one source's slice may legitimately
      # come out empty (its passages withdrawn, its lemmas gone). +dataset+
      # nil writes nothing (no index to read): the same guard applies.
      def replace!(catalog, table, dataset, source_id: nil, columns: COLUMNS.fetch(table))
        scope = -> { source_id ? catalog[table].where(source_id: source_id) : catalog[table] }
        BuilderWrite.replace!(catalog, builder: "lemma rollups (#{table})", rows: scope,
                                       allow_empty: !source_id.nil?) do
          scope.call.delete
          before = catalog[table].count
          catalog[table].import(columns, dataset) if dataset
          catalog[table].count - before
        end
      end

      # lemma_rollup needs the fulltext file attached; ATTACH cannot run
      # inside a transaction, so it brackets replace!. No index file, or one
      # without the lemma table, writes nothing through the same guarded
      # replace (a built rollup is kept, and the build fails).
      def replace_lemmas!(catalog, fulltext_path, source_id, progress: nil)
        return replace!(catalog, LEMMA_TABLE, nil, source_id: source_id) unless attachable?(fulltext_path)

        catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
        begin
          return replace!(catalog, LEMMA_TABLE, nil, source_id: source_id) unless lemma_source?(catalog)
          return replace_in_pieces!(catalog, progress) if source_id.nil?

          replace!(catalog, LEMMA_TABLE, lemma_dataset(catalog, source_id), source_id: source_id,
                                                                            columns: lemma_columns(catalog))
        ensure
          catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
        end
      end

      # -- the wholesale build in pieces (the class note) ---------------------

      # Read every piece into the shadow, then swap it in. Returns the row
      # count written. Runs on the pinned connection, fulltext attached.
      def replace_in_pieces!(catalog, progress)
        columns = lemma_columns(catalog)
        started = clock
        [SHADOW_TABLE, PARTS_TABLE].each do |table|
          catalog.drop_table?(table)
          catalog.run("CREATE TEMP TABLE #{table} AS SELECT #{columns.join(', ')} FROM #{LEMMA_TABLE} WHERE 0")
        end
        tokens = source_tokens(catalog)
        pieces = plan_pieces(catalog)
        estimate = pieces.sum(&:estimate)
        read = 0
        pieces.each_with_index do |piece, index|
          read += read_piece!(catalog, piece, columns)
          progress&.call("lemma rollup: piece #{index + 1}/#{pieces.size} · #{piece.label} · " \
                         "#{commas(read)} lemma rows read of ~#{commas(estimate)} · " \
                         "#{Eta.format_seconds(clock - started)} elapsed")
        end
        swap!(catalog, columns, tokens, progress)
      ensure
        catalog.drop_table?(SHADOW_TABLE)
        catalog.drop_table?(PARTS_TABLE)
      end

      # One piece into the parts table; a piece that ends its sources (a run
      # of whole sources, or a source's last range) sums them into the
      # shadow. Returns the lemma rows the piece read.
      def read_piece!(catalog, piece, columns)
        before = catalog[PARTS_TABLE].sum(:occurrences).to_i
        catalog[PARTS_TABLE].import(columns, lemma_dataset(catalog, piece.sources, documents: piece.range))
        read = catalog[PARTS_TABLE].sum(:occurrences).to_i - before
        flush_parts!(catalog, columns) if piece.part == piece.parts
        read
      end

      # The parts summed key by key into the shadow (a source's pieces
      # partition its documents: distinct document counts add up).
      def flush_parts!(catalog, columns)
        keys = columns - SUMMED - [:tokens]
        sums = columns.map do |column|
          next Sequel[column] if keys.include?(column)
          next complete_sum(Sequel[:tokens]).as(:tokens) if column == :tokens

          Sequel.function(:sum, column).as(column)
        end
        catalog[SHADOW_TABLE].import(columns, catalog[PARTS_TABLE].group(*keys).select(*sums))
        catalog[PARTS_TABLE].delete
      end

      # The swap: in one transaction in the write window, the sources
      # written since the pieces began are read again, then lemma_rollup is
      # cleared and the shadow copied in (in key order, the unique index's).
      def swap!(catalog, columns, tokens, progress)
        progress&.call("lemma rollup: swapping the new rows in")
        BuilderWrite.replace!(catalog, builder: "lemma rollups (#{LEMMA_TABLE})", rows: -> { catalog[LEMMA_TABLE] }) do
          now = source_tokens(catalog)
          moved = (now.keys | tokens.keys).reject { |id| now[id] == tokens[id] }
          reread!(catalog, moved, columns, progress) unless moved.empty?
          catalog[LEMMA_TABLE].delete
          key = COLUMNS.fetch(LEMMA_TABLE).take(8) & columns
          catalog[LEMMA_TABLE].import(columns, catalog[SHADOW_TABLE].select(*columns).order(*key))
          catalog[LEMMA_TABLE].count
        end
      end

      # The written sources' rows read again, whole, into the shadow.
      def reread!(catalog, ids, columns, progress)
        slugs = catalog[:sources].where(id: ids).order(:slug).select_map(:slug)
        progress&.call("lemma rollup: #{ids.size} source#{'s' unless ids.size == 1} written during the build " \
                       "read again (#{slugs.join(', ')})")
        ids.each do |id|
          reread_context!(catalog, id)
          catalog[SHADOW_TABLE].where(source_id: id).delete
          read_piece!(catalog, Piece.new(sources: [id], range: nil, part: 1, parts: 1, label: "", estimate: 0),
                      columns)
        end
      end

      # { source_id => its source_aggregates row } — what a load or an index
      # refresh of the source moves; {} on a catalog without the table.
      def source_tokens(catalog)
        return {} unless SourceAggregates.available?(catalog)

        catalog[SourceAggregates::TABLE].to_hash(:source_id, %i[updated_at documents_count passages_count
                                                                fts_member_count fts_behind last_index_refresh_at])
      end

      # The pieces, in source order: runs of whole sources within both
      # bounds, and each source past a bound cut into document ranges of
      # about equal passages.
      def plan_pieces(catalog)
        slugs = catalog[:sources].select_hash(:id, :slug)
        sizes = source_sizes(catalog)
        pieces = []
        run = []
        flush = lambda do
          next if run.empty?

          pieces << whole_piece(run, slugs)
          run = []
        end
        sizes.each do |id, passages, estimate|
          parts = [(estimate.to_f / piece_rows).ceil, (passages.to_f / piece_passages).ceil].max
          if parts > 1
            flush.call
            pieces.concat(split_pieces(catalog, id, slugs[id], parts, estimate))
            next
          end
          flush.call if run.any? && (run.sum { |row| row[1] } + passages > piece_passages ||
                                     run.sum { |row| row[2] } + estimate > piece_rows)
          run << [id, passages, estimate]
        end
        flush.call
        pieces
      end

      def whole_piece(run, slugs)
        names = run.map { |id, _, _| slugs[id] }
        label = names.size == 1 ? names.first : "#{names.size} sources (#{names.first} … #{names.last})"
        Piece.new(sources: run.map(&:first), range: nil, part: 1, parts: 1, label: label,
                  estimate: run.sum { |row| row[2] })
      end

      # One source's documents cut into +parts+ id ranges of about equal
      # passages (at most one range a document).
      def split_pieces(catalog, id, slug, parts, estimate)
        counts = catalog[:passages].where(document_id: catalog[:documents].where(source_id: id).select(:id))
                                   .group_and_count(:document_id).order(:document_id)
                                   .map { |row| row.values_at(:document_id, :count) }
        total = counts.sum(&:last).to_f
        parts = [parts, counts.size].min
        ranges = []
        first = nil
        seen = 0
        counts.each do |document_id, count|
          first ||= document_id
          seen += count
          next unless seen >= total * (ranges.size + 1) / parts || document_id == counts.last.first

          ranges << (first..document_id)
          first = nil
        end
        ranges.each_with_index.map do |range, index|
          Piece.new(sources: [id], range: range, part: index + 1, parts: ranges.size,
                    label: "#{slug} (documents #{range.first}–#{range.last}, part #{index + 1} of #{ranges.size})",
                    estimate: index.zero? ? estimate : 0)
        end
      end

      # [[source_id, live passages, estimated lemma rows]] for every source
      # holding documents: passages from source_aggregates (counted where
      # the table is absent), lemma rows the larger of the last build's
      # denominators and a sample of the source's documents scaled.
      def source_sizes(catalog)
        holding = catalog[:documents].group_and_count(:source_id).order(:source_id)
                                     .map { |row| row.values_at(:source_id, :count) }
        passages = if SourceAggregates.available?(catalog)
                     catalog[SourceAggregates::TABLE].select_hash(:source_id, :passages_count)
                   else
                     {}
                   end
        last = last_build_rows(catalog)
        holding.map do |id, documents|
          count = passages[id] || catalog[:passages].where(document_id: catalog[:documents].where(source_id: id)
                                                                                           .select(:id)).count
          [id, count, [last.fetch(id, 0), sampled_rows(catalog, id, documents, count)].max]
        end
      end

      def last_build_rows(catalog)
        return {} unless catalog.table_exists?(DENOMINATOR_TABLE)

        catalog[DENOMINATOR_TABLE].group(:source_id)
                                  .select_hash(:source_id, Sequel.function(:sum, :attestations).as(:rows))
                                  .transform_values(&:to_i)
      end

      # A source's lemma rows estimated from SAMPLE_DOCUMENTS of its
      # documents spread over its ids: their lemma rows per passage times
      # the source's passages.
      def sampled_rows(catalog, id, documents, passages)
        return 0 if passages.zero?

        ids = catalog[:documents].where(source_id: id).order(:id).select_map(:id)
        step = [documents / SAMPLE_DOCUMENTS, 1].max
        sample = ids.each_slice(step).map(&:first).take(SAMPLE_DOCUMENTS)
        sampled = catalog[:passages].where(document_id: sample)
        read = sampled.count
        return 0 if read.zero?

        rows = sampled.join(Sequel.as(Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE], :pl),
                            Sequel[:pl][:passage_id] => Sequel[:passages][:id])
                      .where(Sequel[:pl][:tier] => GRADES).count
        (rows.to_f * passages / read).round
      end

      def commas(count) = count.to_i.to_s.gsub(/\B(?=(\d{3})+\z)/, ",")

      def attachable?(path)
        !path.nil? && File.file?(path.to_s)
      end

      def lemma_source?(catalog)
        catalog[Sequel[FULLTEXT_ALIAS][:sqlite_master]]
          .where(type: "table", name: Indexer::LEMMA_TABLE.to_s).any?
      end

      # The retired v1 lemma shape, read through the attach: raise the
      # Indexer's actionable error rather than join a 56M-row table by a
      # column it does not index (Indexer.require_v2_lemmas!).
      def require_v2_attached_lemmas!(catalog)
        return unless catalog[Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE]].columns.include?(:urn)

        raise Indexer::LegacyLemmaShape, Indexer::LEGACY_LEMMA_MESSAGE
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :astronomical, :floor_half, :century_of_astronomical, :mix_dataset,
                           :curve_dataset, :lemma_dataset, :lemma_columns, :live_passages, :with_dates, :replace!,
                           :replace_lemmas!, :attachable?, :lemma_source?, :require_v2_attached_lemmas!, :clock,
                           :replace_denominators!, :stage_expression, :staged?, :stage_documents!,
                           :complete_sum, :tokened?, :lemma_tokens?, :layered?, :lemma_layers?, :staged_rows,
                           :reread_context!, :replace_in_pieces!, :read_piece!, :flush_parts!, :swap!, :reread!,
                           :source_tokens, :plan_pieces, :whole_piece, :split_pieces, :source_sizes,
                           :last_build_rows, :sampled_rows, :commas
    end
  end
end
