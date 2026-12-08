# frozen_string_literal: true

require "digest"
require "yaml"

require_relative "indexer"

module Nabu
  module Store
    # The same-sentence link (migration 057): groups of GOLD sentences held
    # in DIFFERENT sources of the SAME language whose normalized text is
    # identical. A collector corpus takes over hand-annotated sentences from
    # older treebanks the library also holds (GLAUx absorbed PROIEL, AGDT,
    # Gorman, Pedalion and Harrington trees; ud's PROIEL treebanks are
    # conversions of proiel), so the same sentence is held two or three
    # times. Nothing is deduplicated across sources: every source keeps and
    # shows its own copy, and search and per-source counts read every copy.
    # What this table serves is LIBRARY-WIDE gold totals and the published
    # gold-lemma frequency tables, which count a linked sentence ONCE — under
    # its primary copy (lemma_rollup's *_once columns, the site census, the
    # nabu-data frequency builders).
    #
    # == What a gold sentence is
    #
    # A live passage carrying at least one passage_lemmas row of tier gold
    # (fulltext.sqlite3) — the Indexer's own marking, so a source-level gold
    # tier and GLAUx's per-sentence declaration ("lemma_tier" => "gold" on
    # its analysis="manual" sentences) both count, and an automatic GLAUx
    # sentence never links.
    #
    # == The key: the stored search fold, punctuation dropped
    #
    # The passage's stored search form (passages.text_search — the
    # language's own fold, minted once at the adapter boundary: NFC, case,
    # diacritics, the language's extra rules), then every punctuation and
    # symbol character (\p{P}, \p{S}, plus the modifier-letter apostrophe
    # some Greek editions use for elision) replaced by a space and runs of
    # whitespace collapsed. Treebanks differ in punctuation (PROIEL
    # tokenizes none of it; GLAUx and UD keep it), never in the words. The
    # group is (language, sha256 of the key): the passage's language code,
    # falling back to its document's — two codes for one language (lat vs
    # la) stay apart, exactly as their folds do.
    #
    # == The length floor
    #
    # A group links only when its key holds at least MIN_WORDS words. Short
    # formulas recur independently across unrelated texts ("λέγει αὐτῷ ὁ
    # Ἰησοῦς", "et dixit eis", "ταῦτα εἰπών"), so an identical one- to
    # four-word sentence in two sources is weak evidence of a copied
    # sentence; at five words and up an identical sentence in two treebanks
    # is the same sentence. Short cross-source matches are still RECORDED
    # (linked = false, every copy counted), so the report shows what the
    # floor leaves double-counted. Words are whitespace tokens: a script
    # written without spaces measures as one word and never links —
    # deliberate coarseness (no gold corpus in such a script is held twice
    # today).
    #
    # == The primary copy: a declared precedence
    #
    # config/same_sentence.yml lists sources from origin treebank to
    # collector (proiel over ud's copy of PROIEL over glaux); unlisted
    # sources rank below the listed ones in slug order. Within a group the
    # copies of the top-ranked source all count. A lower-ranked source's
    # copies are discounted up to the largest copy count already counted,
    # its extra copies stay counted (lowest passage ids are matched first):
    # the group counts max(copies per source) sentences, so a source that
    # holds a sentence twice its rival holds once keeps one counted copy.
    #
    # == Cost
    #
    # One keyset-paged pass over the gold rows of passage_lemmas (passage_id
    # index), one primary-key hop per gold passage for its text, one Ruby
    # fold + sha256 per passage into a connection-scoped temp table, then a
    # grouped query on that table: linear in the gold sentences, no pairwise
    # compare. Rows are written only for the cross-source groups.
    #
    # Derived by construction: f(catalog + fulltext + config) — rebuilt
    # wholesale at the head of every lemma-rollup rebuild (full and
    # incremental rebuild, builders:refresh, rake builders:same_sentence).
    # A sync re-derives its source's rollup rows against the standing links.
    module SameSentenceLinks
      TABLE = :same_sentence_links
      MIN_WORDS = 5
      CONFIG_PATH = File.expand_path("../../../config/same_sentence.yml", __dir__)

      FULLTEXT_ALIAS = :same_sentence_fulltext
      KEYS_TABLE = :same_sentence_keys
      PAGE = 5_000
      KEY_STRIP = /[\p{P}\p{S}ʼ]/
      COLUMNS = %i[passage_id source_id language group_key words gold_lemmas linked counted].freeze

      Summary = Data.define(:groups, :linked_sentences, :discounted_sentences, :short_groups, :seconds)
      ReportRow = Data.define(:language, :groups, :linked_sentences, :discounted_sentences,
                              :discounted_words, :discounted_gold_lemmas, :short_groups, :short_sentences)

      module_function

      def available?(catalog) = catalog.table_exists?(TABLE)

      # The declared source precedence (an ordered slug list).
      def load_precedence(path = CONFIG_PATH)
        return [] unless File.file?(path)

        Array(YAML.safe_load_file(path)&.fetch("precedence", nil)).map(&:to_s)
      end

      # The group key text of a stored search form.
      def key_text(folded)
        folded.to_s.gsub(KEY_STRIP, " ").split.join(" ")
      end

      # Wholesale drop-and-reproject. +precedence+ nil reads the config.
      def rebuild!(catalog:, fulltext_path:, precedence: nil)
        started = clock
        return empty_summary(started) unless available?(catalog)

        ranks = rank_table(catalog, precedence || load_precedence)
        catalog.synchronize do
          catalog[TABLE].delete
          next empty_summary(started) unless attachable?(fulltext_path)

          with_keys(catalog, fulltext_path) do
            write_links!(catalog, ranks)
            summarize(catalog, started)
          end
        end
      end

      # Gold passage_lemmas rows of discounted copies — what a library-wide
      # gold-lemma total subtracts to count each linked sentence once.
      def discounted_gold_lemmas(catalog)
        return 0 unless available?(catalog)

        catalog[TABLE].where(counted: false).sum(:gold_lemmas).to_i
      end

      # The measure, per language: linked groups and sentences, discounted
      # copies with their words and gold lemma rows (no longer
      # double-counted), and the short cross-source matches the length
      # floor leaves unlinked.
      def report(catalog)
        return [] unless available?(catalog)

        stats = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        catalog[TABLE].group(:language, :linked, :counted)
                      .select(:language, :linked, :counted, Sequel.function(:count).*.as(:n),
                              Sequel.function(:sum, :words).as(:words),
                              Sequel.function(:sum, :gold_lemmas).as(:lemmas))
                      .each { |row| tally_report(stats[row[:language]], row) }
        catalog[TABLE].group(:language, :linked)
                      .select(:language, :linked,
                              Sequel.function(:count, :group_key).distinct.as(:groups))
                      .each { |row| stats[row[:language]][row[:linked] ? :groups : :short_groups] = row[:groups] }
        stats.keys.sort.map { |language| report_row(language, stats[language]) }
      end

      def report_lines(catalog)
        report(catalog).map do |row|
          "#{row.language}: #{row.groups} group(s), #{row.linked_sentences} linked sentences, " \
            "#{row.discounted_sentences} copies counted once — #{row.discounted_words} words / " \
            "#{row.discounted_gold_lemmas} gold lemma rows no longer double-counted; " \
            "below the #{MIN_WORDS}-word floor (not linked): #{row.short_groups} short group(s), " \
            "#{row.short_sentences} sentences"
        end
      end

      # -- the build ------------------------------------------------------

      def rank_table(catalog, precedence)
        listed = precedence.each_with_index.to_h
        slugs = catalog[:sources].select_hash(:id, :slug)
        ordered = slugs.sort_by { |_id, slug| [listed.fetch(slug, listed.size), slug] }
        ordered.each_with_index.to_h { |(id, _slug), rank| [id, rank] }
      end

      # ATTACH the fulltext file, fill the connection-scoped key table from
      # every live gold passage, run the block, drop and detach after.
      def with_keys(catalog, fulltext_path)
        catalog.run(Sequel.lit("ATTACH DATABASE ? AS #{FULLTEXT_ALIAS}", fulltext_path.to_s))
        catalog.drop_table?(KEYS_TABLE)
        catalog.create_table(KEYS_TABLE, temp: true) do
          Integer :passage_id, primary_key: true
          Integer :source_id, null: false
          String :language, null: false
          String :group_key, null: false
          Integer :words, null: false
          Integer :gold_lemmas, null: false
          index %i[language group_key]
        end
        fill_keys!(catalog) if lemma_table?(catalog)
        yield
      ensure
        catalog.drop_table?(KEYS_TABLE)
        catalog.run("DETACH DATABASE #{FULLTEXT_ALIAS}")
      end

      def fill_keys!(catalog)
        last = 0
        loop do
          page = gold_page(catalog, last)
          break if page.empty?

          last = page.last[:passage_id]
          lemmas = page.to_h { |row| [row[:passage_id], row[:n]] }
          catalog[KEYS_TABLE].import(%i[passage_id source_id language group_key words gold_lemmas],
                                     key_rows(catalog, lemmas))
        end
      end

      # The next page of gold passages after +last+, with their gold row
      # counts (passage_id index order).
      def gold_page(catalog, last)
        catalog[Sequel[FULLTEXT_ALIAS][Indexer::LEMMA_TABLE]]
          .where(tier: Indexer::GOLD_TIER)
          .where(Sequel[:passage_id] > last)
          .group(:passage_id).order(:passage_id).limit(PAGE)
          .select(:passage_id, Sequel.function(:count).*.as(:n)).all
      end

      def key_rows(catalog, lemmas)
        language = Sequel.function(:coalesce, Sequel[:passages][:language], Sequel[:documents][:language])
        catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                          .where(Sequel[:passages][:id] => lemmas.keys, Sequel[:passages][:withdrawn] => false,
                                 Sequel[:documents][:withdrawn] => false)
                          .exclude(language => nil)
                          .select(Sequel[:passages][:id], Sequel[:documents][:source_id], language.as(:language),
                                  Sequel[:passages][:text_search])
                          .map do |row|
          text = key_text(row[:text_search])
          [row[:id], row[:source_id], row[:language], Digest::SHA256.hexdigest(text)[0, 32],
           text.count(" ") + (text.empty? ? 0 : 1), lemmas.fetch(row[:id])]
        end
      end

      # Every member of a cross-source group, group by group, decided and
      # written in one transaction.
      def write_links!(catalog, ranks)
        groups = catalog[KEYS_TABLE].group(:language, :group_key)
                                    .having(Sequel.function(:count, :source_id).distinct > 1)
                                    .select(:language, :group_key)
        members = catalog[KEYS_TABLE].join(groups.as(:g), language: :language, group_key: :group_key)
                                     .select(Sequel[KEYS_TABLE].*)
                                     .order(Sequel[KEYS_TABLE][:language], Sequel[KEYS_TABLE][:group_key],
                                            Sequel[KEYS_TABLE][:passage_id])
                                     .all
        rows = members.chunk_while { |a, b| a.values_at(:language, :group_key) == b.values_at(:language, :group_key) }
                      .flat_map { |group| decide(group, ranks) }
        catalog.transaction { catalog[TABLE].import(COLUMNS, rows) }
      end

      # One group's rows: linked when long enough; then copies counted per
      # the precedence rule (class note).
      def decide(group, ranks)
        linked = group.first[:words] >= MIN_WORDS
        by_source = group.group_by { |row| row[:source_id] }.sort_by { |source_id, _| ranks.fetch(source_id) }
        counted_so_far = 0
        by_source.flat_map do |_source_id, copies|
          discount = linked ? [copies.size, counted_so_far].min : 0
          counted_so_far = [counted_so_far, copies.size].max
          copies.each_with_index.map do |row, index|
            [row[:passage_id], row[:source_id], row[:language], row[:group_key], row[:words],
             row[:gold_lemmas], linked, index >= discount]
          end
        end
      end

      def summarize(catalog, started)
        linked = catalog[TABLE].where(linked: true)
        Summary.new(groups: linked.distinct.select(:language, :group_key).count,
                    linked_sentences: linked.count,
                    discounted_sentences: linked.where(counted: false).count,
                    short_groups: catalog[TABLE].where(linked: false).distinct.select(:language, :group_key).count,
                    seconds: clock - started)
      end

      def tally_report(stats, row)
        if row[:linked]
          stats[:linked_sentences] += row[:n]
          return if row[:counted]

          stats[:discounted_sentences] += row[:n]
          stats[:discounted_words] += row[:words].to_i
          stats[:discounted_gold_lemmas] += row[:lemmas].to_i
        else
          stats[:short_sentences] += row[:n]
        end
      end

      def report_row(language, stats)
        ReportRow.new(language: language, groups: stats[:groups], linked_sentences: stats[:linked_sentences],
                      discounted_sentences: stats[:discounted_sentences],
                      discounted_words: stats[:discounted_words],
                      discounted_gold_lemmas: stats[:discounted_gold_lemmas],
                      short_groups: stats[:short_groups], short_sentences: stats[:short_sentences])
      end

      def empty_summary(started)
        Summary.new(groups: 0, linked_sentences: 0, discounted_sentences: 0, short_groups: 0,
                    seconds: clock - started)
      end

      def attachable?(path) = !path.nil? && File.file?(path.to_s)

      def lemma_table?(catalog)
        catalog[Sequel[FULLTEXT_ALIAS][:sqlite_master]].where(type: "table", name: Indexer::LEMMA_TABLE.to_s).any?
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      private_class_method :rank_table, :with_keys, :fill_keys!, :gold_page, :key_rows, :write_links!, :decide,
                           :summarize, :tally_report, :report_row, :empty_summary, :attachable?, :lemma_table?,
                           :clock
    end
  end
end
