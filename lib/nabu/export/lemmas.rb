# frozen_string_literal: true

require_relative "types"
require_relative "../query/lemma_layers"

module Nabu
  module Export
    # `nabu export lemmas` (P121 assembly): the lemma × century attestation
    # matrix — one row per (lemma, language, century, basis, grade, source)
    # straight out of the precompiled lemma_rollup (Store::LemmaRollup,
    # migration 038), the same rows the `nabu lemma` desk reads. No live
    # scan ever: a catalog without the rollup tables refuses with the
    # migration hint, and an empty rollup exports honestly with a manifest
    # note naming the refresh command.
    #
    # lemma is the FOLDED key (the fold-both-sides lookup contract);
    # century is the signed century index of the document envelope's
    # midpoint (NULL = undated) with basis the envelope's date class;
    # grade separates gold (upstream/treebank) from silver (machine)
    # attestations; occurrences counts passage attestations (one per
    # distinct lemma per passage — the index grain), documents the
    # distinct documents, tokens the running words (every token, a repeat
    # inside a passage counted each time; migration 068) with
    # century_tokens their per-million denominator.
    class Lemmas
      NAME = "lemmas"
      SUMMARY = "The lemma attestation matrix: one row per lemma, language, century, date basis, stage, grade " \
                "(gold|silver) and source, with passage-attestation, document and running-word (token) counts and " \
                "the century's denominators in both units"

      # const: keyset page over the rollup's rowid
      PAGE_SIZE = 10_000

      COLUMNS = [
        Column.new(name: "lemma", description: "the folded lemma key (the index's fold-both-sides form)"),
        Column.new(name: "language", description: "the attesting passage's stored language code"),
        Column.new(name: "century", description: "signed century index of the document envelope's midpoint " \
                                                 "(-1 = the first century BCE); NULL = undated"),
        Column.new(name: "basis", description: "the envelope's date class (artifact | composition); NULL = undated"),
        Column.new(name: "stage", description: "the attesting document's lect stage (grc:koi, lat:cla); " \
                                               "NULL = unstaged"),
        Column.new(name: "grade", description: "gold (upstream annotation) or silver (machine lemmas, flagged)"),
        Column.new(name: "source", description: "the attesting source's slug"),
        Column.new(name: "occurrences", description: "passage attestations (one per distinct lemma per passage)"),
        Column.new(name: "documents", description: "distinct documents attesting the lemma in this cell"),
        Column.new(name: "century_words", description: "lemmatized words of the language in this century and " \
                                                       "grade, every source, basis and stage: the per-million " \
                                                       "denominator (one word = one lemma attestation); " \
                                                       "NULL = not built"),
        Column.new(name: "tokens", description: "running words: every token carrying the lemma, a repeat " \
                                                "inside a passage counted each time; NULL = the lemma index " \
                                                "predates its token counts"),
        Column.new(name: "century_tokens", description: "running words of the language in this century and " \
                                                        "grade, every source, basis and stage (punctuation " \
                                                        "left out): the per-million denominator in tokens; " \
                                                        "NULL = not built, or not every row counted"),
        Column.new(name: "license_class", description: "the source's license class")
      ].freeze

      def initialize(catalog:, langs: nil, grades: nil, page_size: PAGE_SIZE)
        @catalog = catalog
        langs = Array(langs).map(&:to_s).map(&:strip).reject(&:empty?).uniq
        @langs = langs.empty? ? nil : langs
        grades = Array(grades).map(&:to_s).map(&:strip).reject(&:empty?).uniq
        bad = grades - %w[gold silver]
        raise Error, "unknown grade #{bad.first.inspect} (gold or silver)" unless bad.empty?

        @grades = grades.empty? ? nil : grades
        @page_size = page_size
        @rows = 0
      end

      def columns = COLUMNS

      def filters = { "language" => @langs, "grade" => @grades }

      def notes
        return { "rollup_empty" => true, "hint" => "bundle exec rake builders:refresh" } if @rows.zero?

        {}
      end

      def each_row(license_classes: nil)
        _ = license_classes
        unless @catalog.table_exists?(:lemma_rollup)
          raise Error, "the lemma rollup is not in this catalog yet (migration 038) — " \
                       "it arrives with the next owner-fired rebuild"
        end

        last = 0
        loop do
          page = dataset.where(Sequel.lit("lemma_rollup.rowid") > last).limit(@page_size).all
          break if page.empty?

          page.each do |row|
            @rows += 1
            yield Row.new(values: [row[:lemma], row[:language], row[:century], row[:basis], row[:stage],
                                   row[:grade], row[:slug], row[:occurrences], row[:documents],
                                   century_words(row), row[:tokens], century_tokens(row), row[:license_class]],
                          draws: draws(row))
          end
          last = page.last[:rid]
        end
      end

      private

      # The [source, class] pairs a row draws on: its passage source's, and
      # a lemma layer's beside it (the exporter's licence filter re-checks
      # every pair).
      def draws(row)
        own = [row[:own_slug] || row[:slug], row[:own_class] || row[:license_class]]
        row[:layer_slug] ? [own, [row[:layer_slug], row[:layer_class]]] : [own]
      end

      # A catalog before migration 067 has no stage column: NULL.
      def stage_column
        staged = @catalog.schema(:lemma_rollup).any? { |column, _| column == :stage }
        staged ? Sequel[:lemma_rollup][:stage] : Sequel.as(nil, :stage)
      end

      # The denominators summed per (language, century, grade), read once:
      # a few thousand rows (lemma_denominators, migration 067).
      def century_words(row)
        @century_words ||=
          if @catalog.table_exists?(:lemma_denominators)
            @catalog[:lemma_denominators]
              .group(:language, :century, :grade)
              .select(:language, :century, :grade, Sequel.function(:sum, :attestations).as(:words))
              .to_h { |cell| [cell.values_at(:language, :century, :grade), cell[:words]] }
          else
            {}
          end
        @century_words[row.values_at(:language, :century, :grade)]
      end

      # The running-word denominators per (language, century, grade): the
      # sum when every row carries its count, NULL otherwise. A catalog
      # before migration 068 has none.
      def century_tokens(row)
        @century_tokens ||=
          if @catalog.table_exists?(:lemma_denominators) && tokened?(:lemma_denominators)
            complete = { Sequel.function(:count, :tokens) => Sequel.function(:count).* }
            @catalog[:lemma_denominators]
              .group(:language, :century, :grade)
              .select(:language, :century, :grade,
                      Sequel.case([[complete, Sequel.function(:sum, :tokens)]], nil).as(:tokens))
              .to_h { |cell| [cell.values_at(:language, :century, :grade), cell[:tokens]] }
          else
            {}
          end
        @century_tokens[row.values_at(:language, :century, :grade)]
      end

      def tokened?(table) = @catalog.schema(table).any? { |column, _| column == :tokens }

      def tokens_column
        tokened?(:lemma_rollup) ? Sequel[:lemma_rollup][:tokens] : Sequel.as(nil, :tokens)
      end

      def dataset
        rollup = Sequel[:lemma_rollup]
        scope = @catalog[:lemma_rollup].join(:sources, id: rollup[:source_id])
        slug = Sequel[:sources][:slug]
        license_class = Sequel[:sources][:license_class]
        extra = []
        if @catalog.schema(:lemma_rollup).any? { |column, _| column == :layer_source_id }
          # A lemma layer's cell (Store::LemmaLayers, migration 069): the
          # stricter of its passage source's and its layer's licence,
          # credited to the layer; it draws on both (#draws).
          layer = Sequel[:layer_sources]
          scope = scope.left_join(Sequel.as(:sources, :layer_sources), id: rollup[:layer_source_id])
          extra = [slug.as(:own_slug), license_class.as(:own_class), layer[:slug].as(:layer_slug),
                   layer[:license_class].as(:layer_class)]
          license_class = Query::LemmaLayers.class_expression(license_class, layer[:license_class])
          slug = Sequel.function(:coalesce, layer[:slug], slug)
        end
        scope = scope.order(Sequel.lit("lemma_rollup.rowid"))
                     .select(Sequel.lit("lemma_rollup.rowid").as(:rid), rollup[:lemma], rollup[:language],
                             rollup[:century], rollup[:basis], stage_column, rollup[:grade], rollup[:occurrences],
                             rollup[:documents], tokens_column, slug.as(:slug), license_class.as(:license_class),
                             *extra)
        scope = scope.where(rollup[:language] => @langs) if @langs
        scope = scope.where(rollup[:grade] => @grades) if @grades
        scope
      end
    end
  end
end
