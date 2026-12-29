# frozen_string_literal: true

require_relative "../errors"
require_relative "../source_registry"
require_relative "../store/silver_dates"
require_relative "../query/lemma_layers"
require_relative "../query/language_aliases"
require_relative "builder"

module Nabu
  module DataBuild
    # The shared screening seam of the two catalog-rollup projections
    # (mul/lemma-frequencies over lemma_rollup, mul/language-curve over
    # language_curve). Both rollups key on (..., century, basis, source):
    #
    # - License screening (the char-postings/document-dates pattern): only
    #   open- and attribution-class sources publish — the share-alike lanes
    #   (aes, tla-hf, menota, glaux, ...) are attribution class and ride
    #   inside the BY-SA dataset; nc, odbl and research_private (and any
    #   restricted) source rows are excluded ROW BY ROW against
    #   sources.license_class and censused in nabu.eval, so no screened
    #   contribution can hide in an integer.
    # - The silver-date fold: a document dated ONLY by a model/tool estimate
    #   (Store::SilverDates — basis "silver") lands in its estimate's century
    #   in the rollups. The published datasets promise upstream dating only
    #   (the mul/document-dates posture: an estimate is never minted
    #   outward), so those rows fold into the undated bucket (century and
    #   basis both empty). The fold is exact: each document carries exactly
    #   one (century, basis) bucket, so for a fixed key the document sets of
    #   different buckets are disjoint and the documents column sums without
    #   double counting.
    module RollupSlice
      PUBLISHABLE_LICENSE_CLASSES = %w[open attribution].freeze

      SILVER_BASIS = Store::SilverDates::DATE_CLASS

      module_function

      # The century expression with a silver-estimate century folded to NULL.
      def century_expression(table)
        Sequel.case([[{ Sequel[table][:basis] => SILVER_BASIS }, nil]], Sequel[table][:century])
      end

      # The basis expression with the silver estimate folded to NULL.
      def basis_expression(table)
        Sequel.case([[{ Sequel[table][:basis] => SILVER_BASIS }, nil]], Sequel[table][:basis])
      end

      # The signed century as an identifier token: bce2 / ce5 / undated.
      def century_token(century)
        return "undated" if century.nil?

        century.negative? ? "bce#{-century}" : "ce#{century}"
      end

      def publishable?(license_class) = PUBLISHABLE_LICENSE_CLASSES.include?(license_class)

      # One language, one code: the stored code of +table+'s language
      # column folded under the lect registry's code for that language
      # (Query::LanguageAliases#canonical — eng and en publish as en, la
      # and lat as lat), as a SQL expression to group and order by, and the
      # folds it applies ({stored => registry code}, for the census). Only
      # the codes the table holds are mapped, so the CASE stays short.
      def language_fold(catalog, table)
        column = Sequel[table][:language]
        aliases = Query::LanguageAliases.table
        folds = catalog[table].distinct.select_map(:language).compact.sort.filter_map do |code|
          canonical = aliases.canonical(code)
          [code, canonical] unless canonical == code
        end.to_h
        [folds.empty? ? column : Sequel.case(folds, column, column), folds]
      end

      # What the fold means for the reader, in the dataset README.
      LANGUAGE_FOLD_NOTE = <<~NOTE.strip
        ## Language codes

        `Language_ID` is the code the lect registry (nabu-lects) gives the
        language: the bare anchor code, two letters where the registry
        uses the ISO 639-1 code (`en`, `de`) and three otherwise (`lat`,
        `grc`, `san`). Sources tag one language with different spellings
        (`eng` and `en`, `la` and `lat`, `ger` and `deu`); their rows are
        summed under the registry's code, and the manifest's nabu.eval
        lists every spelling folded. A document tagged with two spellings of
        one language counts once per spelling in a summed `Documents`
        cell. Codes the registry does not alias are published as stored.
        `languages.csv` names every code used.
      NOTE

      # The lemma layers (Store::LemmaLayers; lemma_rollup.layer_source_id,
      # migration 069): a cell a layer asserted carries the stricter of its
      # passage source's and its layer's licence, and is credited to the
      # layer. Joins the layer's source row (alias layer_sources) onto
      # +dataset+ (already joined to :sources on the rollup's source_id) and
      # returns [dataset, licence class expression, credited slug
      # expression]. A catalog before migration 069 keeps the source's own.
      def with_layer(catalog, dataset, rollup)
        unless catalog.schema(rollup).any? { |column, _| column == :layer_source_id }
          return [dataset, Sequel[:sources][:license_class], Sequel[:sources][:slug]]
        end

        layer = Sequel[:layer_sources]
        [dataset.left_join(Sequel.as(:sources, :layer_sources), id: Sequel[rollup][:layer_source_id]),
         Query::LemmaLayers.class_expression(Sequel[:sources][:license_class], layer[:license_class]),
         Sequel.function(:coalesce, layer[:slug], Sequel[:sources][:slug])]
      end

      # The count-once rule every library-wide gold figure read from
      # lemma_rollup follows (Store::SameSentenceLinks): the dataset note.
      COUNT_ONCE_NOTE = <<~NOTE.strip
        ## Sentences held in more than one source are counted once

        Some hand-annotated sentences are held in more than one source (a
        collector corpus that took over older treebanks, a treebank
        republished inside a collection). Every source keeps its own copy
        in Nabu, but this table counts such a sentence ONCE: sentences of
        the same language whose normalized text (the language's search
        fold, punctuation dropped, at least five words) is identical across
        sources are linked when they are one text — the same work in the
        same witness, shown by shared sentence ids, work identifiers or
        citations, or by a declared pair of sources — and only the copy of
        the highest-ranked source in Nabu's declared precedence (origin
        treebank over republication over collector) contributes. Identical
        sentences of two manuscripts, or a formula recurring in two
        different texts, stay separate attestations. For this table the
        counted copy is the highest-ranked copy it may publish: where the
        top copy sits in a source the table screens out (a non-commercial
        treebank), the highest-ranked openly licensed copy counts instead,
        from its own source's annotation, so a screened corpus never removes
        a freely licensed sentence from the table and never adds to it.
        nabu.eval carries the attestations the rule took out and those it
        restored from openly licensed copies, per language.
      NOTE

      # The gold rows' count-once columns, or an actionable refusal when the
      # rollup predates them (NULL until the next lemma-rollup rebuild).
      def require_count_once!(catalog, slug)
        stale = catalog[:lemma_rollup].where(grade: "gold", occurrences_once: nil).count
        return if stale.zero?

        raise Error, "#{slug}: lemma_rollup has #{stale} gold rows without the count-once columns " \
                     "(built before the same-sentence link) — re-derive the rollups " \
                     "(rake builders:same_sentence, or rake builders:refresh) and build again"
      end

      def sorted_census(counts) = counts.sort_by { |key, _| key.to_s }.to_h

      def citations(registry, published_slugs)
        published_slugs.filter_map do |slug|
          entry = registry[slug]
          next nil if entry.nil?

          manifest = entry.manifest
          Citation.new(key: slug, type: "misc",
                       fields: { "title" => manifest.name, "howpublished" => manifest.upstream_url,
                                 "note" => "license: #{manifest.license}" })
        end
      end

      # A one-pass row stream CsvWriter.write can consume without the whole
      # table materialized in memory (lemma_rollup's gold slice runs to
      # hundreds of thousands of rows). #size is the published row count,
      # known only once the stream has been drained — asking earlier is a
      # programming error, never a silent zero.
      class Stream
        def initialize(&producer)
          @producer = producer
          @size = nil
        end

        def each(&)
          count = 0
          @producer.call do |row|
            count += 1
            yield row
          end
          @size = count
        end

        def size
          raise Error, "row stream size asked before the stream was drained" if @size.nil?

          @size
        end
      end
    end
  end
end
