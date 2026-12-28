# frozen_string_literal: true

require_relative "../normalize"
require_relative "../languages"
require_relative "dictionary_language"
require_relative "gloss_mend"
require_relative "../timeline"
require_relative "language_aliases"
require_relative "lemma_key_scope"
require_relative "language_kin"
require_relative "listed_forms"
require_relative "../store/lemma_rollup"

module Nabu
  module Query
    # `nabu lemma FORM [--language X]` (P121-2): a lemma's attestation
    # profile read ONLY from the precompiled lemma_rollup (Store::LemmaRollup)
    # — first/last attested century with the date basis, a per-century curve
    # with gold and silver kept apart, the top sources, and the dictionary
    # shelves that carry the form. Every read is an indexed point lookup on
    # the rollup's (lemma, language, …) key or the dictionary's folded
    # headword; nothing scans passages or passage_lemmas (the desk-commands
    # law). An absent or never-built rollup is a +status+, never a scan.
    #
    # Folding follows the lemma-search contract: the form folds through the
    # Normalize.query_forms union (plus the explicit language's own fold),
    # and --language widens through Query::LanguageAliases so every stored
    # spelling of the code lands.
    class LemmaProfile
      # The rate arithmetic shared by a century and a stage: +words+ is the
      # per-grade denominator ({ gold:, silver: }, lemmatized words of the
      # same language(s), all sources and bases) in the card's +unit+ —
      # :tokens (running words: every token, a repeat inside a passage
      # counted each time) or :attestations (one per distinct lemma per
      # passage, the fallback while any row in scope lacks its token
      # count). per_million(grade) — a grade or :all — is nil where the
      # denominator is zero or absent.
      module Rate
        def per_million(grade)
          return nil if words.nil?

          key = unit == :tokens ? :tokens : :occurrences
          count, total = if grade == :all
                           [gold[key].to_i + silver[key].to_i, words.fetch(:gold) + words.fetch(:silver)]
                         else
                           [public_send(grade)[key].to_i, words.fetch(grade)]
                         end
          total.positive? ? count * PER_MILLION / total : nil
        end
      end

      # const: the rate's unit (occurrences per million words), not a census figure
      PER_MILLION = 1_000_000.0

      # One century of the curve: signed index (nil = undated), label, and
      # per-grade { occurrences:, documents:, tokens: } plus the bases seen
      # there; +words+ the century's denominators (nil = not built) in
      # +unit+.
      Point = Data.define(:century, :label, :gold, :silver, :bases, :words, :unit) do
        include Rate

        def initialize(century:, label:, gold:, silver:, bases:, words: nil, unit: :attestations)
          super
        end
      end

      # One language stage (the document's lect stage, "grc:koi"; nil =
      # unstaged): per-grade counts and the stage's denominators.
      StagePoint = Data.define(:stage, :label, :gold, :silver, :words, :unit) do
        include Rate

        def initialize(stage:, label:, gold:, silver:, words:, unit: :attestations)
          super
        end
      end

      # One source's share: slug, gold and silver attestation totals.
      SourceShare = Data.define(:slug, :gold, :silver)

      # A dictionary shelf carrying the form. +note+ is nil for a headword
      # of the language asked for, else how the entry was reached: the
      # kin shelf it stands on (LanguageKin::Kin#note) or the inflected
      # form its lexicon lists (ListedForms).
      DictionaryLink = Data.define(:slug, :urn, :headword, :gloss, :note) do
        def initialize(note: nil, **) = super
      end

      # The edge of the dated range: century + label + the bases attesting it.
      Edge = Data.define(:century, :label, :bases)

      # +status+ :ok | :absent (no table: pre-migration catalog) | :unbuilt
      # (table empty) | :unattested (built, the form is not in it).
      # +denominators+ :ok | :absent (pre-067 catalog) | :unbuilt; +stages+
      # the per-stage view; +undated_words+ / +total_words+ the per-grade
      # lemmatized words of the scope's languages, undated and all; +unit+
      # what a word is (:tokens or :attestations, Rate note).
      Result = Data.define(:status, :form, :language, :languages, :first, :last, :curve,
                           :sources, :dictionary, :seconds, :stages, :denominators, :total_words, :undated_words,
                           :unit) do
        def initialize(stages: [], denominators: :absent, total_words: nil, undated_words: nil,
                       unit: :attestations, **)
          super
        end

        # The share of the scope's lemmatized words (+grade+) in dated documents.
        def dated_share(grade)
          return nil if total_words.nil? || total_words.fetch(grade).zero?

          (total_words.fetch(grade) - undated_words.fetch(grade)).to_f / total_words.fetch(grade)
        end
      end

      # const: render ceiling for the top-sources line — a UX bound, not a corpus claim
      TOP_SOURCES = 5
      # const: render ceiling for the dictionary links (`define` shows the full entry)
      DICTIONARY_LIMIT = 5
      ZERO = { occurrences: 0, documents: 0, tokens: 0 }.freeze

      def initialize(catalog:)
        @catalog = catalog
      end

      def run(form, language: nil)
        started = clock
        result = ->(status, **fields) { empty_result(status, form, language, started, **fields) }
        return result.call(:absent) unless @catalog.table_exists?(Store::LemmaRollup::LEMMA_TABLE)
        return result.call(:unbuilt) if @catalog[Store::LemmaRollup::LEMMA_TABLE].empty?

        rows = rollup_rows(form, language)
        dictionary = dictionary_links(form, language)
        return result.call(:unattested, dictionary: dictionary) if rows.empty?

        languages = rows.map { |row| row[:language] }.uniq.sort
        denominators = denominator_rows(language ? Nabu::Query::LanguageAliases.variants(language) : languages)
        @unit = unit_of(rows, denominators)
        curve = build_curve(rows, denominators)
        dated = curve.reject { |point| point.century.nil? }
        Result.new(status: :ok, form: form, language: language, languages: languages,
                   first: edge(dated.first), last: edge(dated.last), curve: curve,
                   sources: top_sources(rows), dictionary: dictionary, seconds: clock - started,
                   stages: build_stages(rows, denominators), unit: @unit, **denominator_fields(denominators))
      end

      # Every dictionary shelf holding +form+ under the card's own keys
      # (#dictionary_links' hop, uncapped by shelf), one Shelf per
      # dictionary: its first entry, its title, language and licence class,
      # and how many of its entries the form opens — the lemma page's list.
      # The read is bounded by SHELF_ENTRIES_READ entries.
      def shelves(form, language: nil)
        return [] unless @catalog.table_exists?(:dictionary_entries)

        rows = dictionary_rows(form, language).limit(SHELF_ENTRIES_READ)
                                              .select_append(Sequel[:dictionaries][:title],
                                                             Sequel[:dictionaries][:language],
                                                             Sequel[:sources][:license_class])
                                              .all
        firsts = GlossMend.rows(@catalog, rows.uniq { |row| row[:slug] }, id_key: :entry_row_id)
        counts = rows.group_by { |row| row[:slug] }.transform_values(&:size)
        firsts.map do |row|
          Shelf.new(slug: row[:slug], title: row[:title], language: row[:language], license_class: row[:license_class],
                    urn: row[:urn], headword: row[:headword], gloss: row[:gloss], entries: counts.fetch(row[:slug]))
        end
      end

      # One dictionary shelf holding a form (#shelves).
      Shelf = Data.define(:slug, :title, :language, :license_class, :urn, :headword, :gloss, :entries)

      # const: engine knob — entries read for the shelf list (a form opens a few dozen at most)
      SHELF_ENTRIES_READ = 500

      private

      def empty_result(status, form, language, started, dictionary: [])
        Result.new(status: status, form: form, language: language, languages: [], first: nil, last: nil,
                   curve: [], sources: [], dictionary: dictionary, seconds: clock - started)
      end

      # The folded keys, each scoped to its languages (Query::LemmaKeyScope):
      # a Tibetan-script lemma's romanized key answers for Tibetan only.
      def rollup_rows(form, language)
        ds = @catalog[Store::LemmaRollup::LEMMA_TABLE].where(LemmaKeyScope.condition(form, language: language))
        ds = ds.where(language: Nabu::Query::LanguageAliases.variants(language)) if language
        ds.all
      end

      def build_curve(rows, denominators)
        rows.group_by { |row| row[:century] }
            .sort_by { |century, _| century.nil? ? Float::INFINITY : century }
            .map do |century, group|
              Point.new(century: century, label: century ? Nabu::Timeline.century_label(century) : "undated",
                        gold: tally(group, "gold"), silver: tally(group, "silver"),
                        bases: group.filter_map { |row| row[:basis] }.uniq.sort, unit: @unit,
                        words: denominators && words(denominators.select { |row| row[:century] == century }))
            end
      end

      # The per-stage view: dated stages in the time order of their
      # earliest lemmatized century, the unstaged remainder last.
      def build_stages(rows, denominators)
        starts = (denominators || rows).group_by { |row| row[:stage] }
                                       .transform_values { |group| group.filter_map { |row| row[:century] }.min }
        rows.group_by { |row| row[:stage] }
            .sort_by { |stage, _| [stage.nil? ? 1 : 0, starts[stage] || Float::INFINITY, stage.to_s] }
            .map do |stage, group|
              StagePoint.new(stage: stage, label: stage || "unstaged", gold: tally(group, "gold"),
                             silver: tally(group, "silver"), unit: @unit,
                             words: denominators && words(denominators.select { |row| row[:stage] == stage }))
            end
      end

      # The denominator rows of the scope's languages, read by the
      # (language, grade, century) index: a few dozen rows per language.
      # nil = the table is absent (pre-067) or not built yet.
      def denominator_rows(languages)
        return nil unless denominators_status == :ok

        table = Store::LemmaRollup::DENOMINATOR_TABLE
        columns = %i[century stage grade attestations]
        columns << :tokens if @catalog.schema(table).any? { |column, _| column == :tokens }
        @catalog[table].where(language: languages).select(*columns).all
      end

      # :tokens when every rollup row and every denominator row in scope
      # carries its token count; :attestations otherwise (a rollup built
      # off a lemma index without the counts) — one unit for the whole card.
      def unit_of(rows, denominators)
        return :attestations if denominators.nil? || denominators.empty?

        counted = (rows + denominators).none? { |row| row[:tokens].nil? }
        counted ? :tokens : :attestations
      end

      def denominators_status
        @denominators_status ||=
          if !@catalog.table_exists?(Store::LemmaRollup::DENOMINATOR_TABLE) then :absent
          elsif @catalog[Store::LemmaRollup::DENOMINATOR_TABLE].empty? then :unbuilt
          else :ok
          end
      end

      def denominator_fields(denominators)
        return { denominators: denominators_status } if denominators.nil?

        { denominators: :ok, total_words: words(denominators),
          undated_words: words(denominators.select { |row| row[:century].nil? }) }
      end

      def words(rows)
        key = @unit == :tokens ? :tokens : :attestations
        %w[gold silver].to_h do |grade|
          [grade.to_sym, rows.select { |row| row[:grade] == grade }.sum { |row| row[key] }]
        end
      end

      # A document lives in one source with one basis, so summing documents
      # across rows is exact within a language; a profile spanning several
      # languages (no --language) may count a bilingual document once per
      # language — the per-language rows are what the rollup stores.
      def tally(group, grade)
        graded = group.select { |row| row[:grade] == grade }
        return ZERO if graded.empty?

        tokens = graded.all? { |row| row[:tokens] } ? graded.sum { |row| row[:tokens] } : nil
        { occurrences: graded.sum { |row| row[:occurrences] }, documents: graded.sum { |row| row[:documents] },
          tokens: tokens }
      end

      def edge(point)
        point && Edge.new(century: point.century, label: point.label, bases: point.bases)
      end

      # Each share is credited to the source that ASSERTED the attestations:
      # a lemma layer's cells (Store::LemmaLayers; lemma_rollup.layer_source_id)
      # to the layer, never to the source whose passages it lies on.
      def top_sources(rows)
        asserting = ->(row) { row[:layer_source_id] || row[:source_id] }
        slugs = @catalog[:sources].where(id: rows.map(&asserting).uniq).as_hash(:id, :slug)
        shares = rows.group_by(&asserting).map do |source_id, group|
          SourceShare.new(slug: slugs.fetch(source_id, source_id.to_s),
                          gold: tally(group, "gold")[:occurrences], silver: tally(group, "silver")[:occurrences])
        end
        shares.sort_by { |share| [-(share.gold + share.silver), share.slug] }.first(TOP_SOURCES)
      end

      # The cheap dictionary hop: an indexed headword_folded equality, scoped
      # to the language's shelves when one was given. No shelf = no links.
      # A key scoped to its languages (LemmaKeyScope) reaches only those
      # languages' shelves. Then, while the line has room, the kin shelves
      # of the language given (LanguageKin, each link labelled) and the
      # entries whose lexicon lists the form among its inflected forms
      # (ListedForms).
      def dictionary_links(form, language)
        return [] unless @catalog.table_exists?(:dictionary_entries)

        rows = dictionary_rows(form, language).limit(DICTIONARY_LIMIT).all
        if language
          LanguageKin.kin(language).each do |kin|
            break if rows.size >= DICTIONARY_LIMIT

            shelf = { Sequel[:dictionaries][:language] => kin.codes }
            rows += link_rows(form, language, shelf).map { |row| row.merge(note: kin.note) }
          end
        end
        rows += listed_rows(form, language, rows) if rows.size < DICTIONARY_LIMIT
        # A gloss cut inside its entry's leading note reads as define shows it (GlossMend).
        GlossMend.rows(@catalog, rows.first(DICTIONARY_LIMIT), id_key: :entry_row_id)
                 .map { |row| DictionaryLink.new(**row.except(:entry_row_id)) }
      end

      def listed_rows(form, language, rows)
        seen = rows.map { |row| row.fetch(:entry_row_id) }
        ListedForms.rows(@catalog, form, language: language).reject { |row| seen.include?(row.fetch(:entry_row_id)) }
      end

      # The entries the form opens on +shelf+ (a kin language's codes).
      def link_rows(form, language, shelf)
        ds = @catalog[:dictionary_entries]
             .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
             .where(dictionary_keys(form, language))
             .where(Sequel[:dictionary_entries][:withdrawn] => false)
        ds = ds.where(shelf) if shelf
        ds.order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id])
          .limit(DICTIONARY_LIMIT)
          .select(Sequel[:dictionary_entries][:id].as(:entry_row_id), Sequel[:dictionaries][:slug],
                  Sequel[:dictionary_entries][:urn], Sequel[:dictionary_entries][:headword],
                  Sequel[:dictionary_entries][:gloss])
          .all
      end

      # The entries the form opens (#dictionary_links, #shelves), in shelf
      # and entry order.
      def dictionary_rows(form, language)
        ds = @catalog[:dictionary_entries]
             .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
             .join(:sources, id: Sequel[:dictionaries][:source_id])
             .where(dictionary_keys(form, language))
             .where(Sequel[:dictionary_entries][:withdrawn] => false)
        ds = ds.where(DictionaryLanguage.filter(@catalog, language)) if language
        ds.order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id])
          .select(Sequel[:dictionary_entries][:id].as(:entry_row_id), Sequel[:dictionaries][:slug],
                  Sequel[:dictionary_entries][:urn], Sequel[:dictionary_entries][:headword],
                  Sequel[:dictionary_entries][:gloss])
      end

      def dictionary_keys(form, language)
        headword = Sequel[:dictionary_entries][:headword_folded]
        clauses = LemmaKeyScope.keys(form, language: language).group_by { |_, scope| scope }.map do |scope, pairs|
          keyed = { headword => pairs.map(&:first) }
          next keyed unless scope

          shelves = scope.map { |code| DictionaryLanguage.filter(@catalog, code) }.reduce { |a, b| Sequel.|(a, b) }
          Sequel.&(keyed, shelves)
        end
        clauses.reduce { |left, right| Sequel.|(left, right) }
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
