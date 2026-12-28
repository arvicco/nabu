# frozen_string_literal: true

require_relative "indexer"
require_relative "silver_lemma_indexer"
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

      module_function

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
          lemmas = replace_lemmas!(catalog, fulltext_path, nil)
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
      # lemma row count.
      def refresh_lemmas!(catalog:, fulltext_path:)
        return 0 unless available?(catalog)

        with_dates(catalog) do
          replace_lemmas!(catalog, fulltext_path, nil).tap { replace_denominators!(catalog, nil) }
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

      # Wholesale: drive from passage_lemmas and hop to passages by primary
      # key (CROSS JOIN pins SQLite's join order — the cross-file planner has
      # no statistics at build time). Per source: drive from the source's
      # documents → passages → passage_lemmas by its passage_id index (a
      # retired v1 table refuses — require_v2_attached_lemmas!).
      def lemma_dataset(catalog, source_id)
        lemmas = Sequel[:pl]
        documents = Sequel[:documents]
        passages = Sequel[:passages]
        ds = if source_id
               require_v2_attached_lemmas!(catalog)
               passage_key = { lemmas[:passage_id] => passages[:id] }
               catalog[:documents].where(documents[:source_id] => source_id)
                                  .cross_join(:passages)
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
        return unless catalog.table_exists?(:document_facets)

        facets = catalog[:document_facets].where(facet: LectFacets::FACET).where(Sequel.like(:value, "%:%"))
        facets = facets.where(document_id: catalog[:documents].where(source_id: source_id).select(:id)) if source_id
        rows = facets.select_map(%i[document_id value])
        staged = rows.filter_map do |document_id, value|
          match = Nabu::Lects.parse_id(value)
          [document_id, match[:anchor], "#{match[:anchor]}:#{match[:stage]}"] if match && match[:stage]
        end
        staged.uniq!(&:first)
        catalog[STAGES_TABLE].import(%i[document_id anchor stage], staged)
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
      def replace_lemmas!(catalog, fulltext_path, source_id)
        return replace!(catalog, LEMMA_TABLE, nil, source_id: source_id) unless attachable?(fulltext_path)

        catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
        begin
          return replace!(catalog, LEMMA_TABLE, nil, source_id: source_id) unless lemma_source?(catalog)

          replace!(catalog, LEMMA_TABLE, lemma_dataset(catalog, source_id), source_id: source_id,
                                                                            columns: lemma_columns(catalog))
        ensure
          catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
        end
      end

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
                           :complete_sum, :tokened?, :lemma_tokens?, :layered?, :lemma_layers?
    end
  end
end
