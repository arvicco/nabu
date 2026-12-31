# frozen_string_literal: true

require "json"

require_relative "../normalize"
require_relative "../store/indexer"
require_relative "../store/lemma_frequencies"
require_relative "language_aliases"
require_relative "lemma_key_scope"
require_relative "../lemma_keys"

module Nabu
  module Query
    # `nabu collocates LEMMA --lang L`: the lemmas that keep company with a
    # node lemma, ranked by logDice (Rychlý 2008, "A lexicographer-friendly
    # association score"): 14 + log2(2·f_xy / (f_x + f_y)), where f_x is the
    # number of passages carrying the node, f_y those carrying the
    # collocate and f_xy those carrying both. The score is bounded above by
    # 14, does not depend on the size of the corpus, and stays comparable
    # between nodes; that is why it is the measure here and not the
    # log-likelihood, which needs a corpus total in the same unit (the
    # count of lemmatized passages of the language), not precompiled.
    #
    # == What "together" means: the passage, not a word window
    #
    # Co-occurrence is read from the lemma index (passage_lemmas: one row
    # per distinct lemma in a passage), so two lemmas are together when one
    # passage carries both — a verse, a sentence, a section, whatever the
    # source's passage is. That is wider than the ±5-word span of the
    # standard tools; the command says so on every answer.
    #
    # == Cost: indexed reads only, and a stated sample for a common node
    #
    # Every read is indexed: the node's passages come off the postings
    # index (lemma, tier, passage, language — covering), each read
    # passage's lemmas off the passage index, the collocates' own passage
    # counts off the precompiled lemma_frequencies table. The middle read
    # grows with the node: λόγος stands in 74,000 Greek passages holding 3.1
    # million lemma rows, 14 s on a cold cache; one slice of 2,000 of its
    # passages read 0.5–0.8 s on the live library (2026-12-26, an index
    # writer running beside it). So past READ_CEILING node
    # passages the command reads an evenly spread sample of them (every
    # k-th in passage order, so every source is drawn from) and scales
    # f_xy by the share read; the answer names both numbers. A missing
    # lemma index or frequency table is a +status+, never a scan.
    #
    # == A chapter is not a context: the long passage left out
    #
    # Some sources cut their text by chapter or page, and once their
    # machine lemmas were indexed (the Latin projection, 2026-12-30: 81
    # million rows over 2.9 million passages, Corpus Corporum's averaging
    # 2,300 characters) a passage could hold two hundred lemmas — every
    # frequent word of the language. Beside a common node those words then
    # outranked its true company: res stood with quod, ipse, sed, possum at
    # logDice 12.1 and publicus at row 105, though res publica is the
    # noun's commonest phrase (Lewis and Short II.K); read over passages of
    # at most 80 lemmas, publicus ranks first, with causa in the twenty. So
    # a passage carrying more than LONG_PASSAGE distinct lemmas (of the
    # tiers and languages read) is left out of "together" and of the
    # node's count f_x (estimated from the share of the read passages
    # kept); f_y stays the collocate's passages in the whole language, as
    # the precompiled table counts them. The answer names how many of the
    # passages read it left out. Measured beside it: λόγος keeps λέγω and
    # ἔχω among its twenty, Ἀχιλλεύς ὠκύς.
    #
    # == Opening the lines
    #
    # #lines lists the passages carrying both lemmas (the node's passages
    # probed for the collocate on the postings index), so every row of the
    # ranking can be opened: `nabu collocates λόγος --lang grc --with θεός`.
    class Collocates
      # const: the node passages read before sampling — sized so a cold read stays inside the reader budget
      READ_CEILING = 10_000
      # const: the passage-id slice of one indexed read (the Indexer's own slice)
      SLICE = 2_000
      DEFAULT_LIMIT = 20
      # const: the default floor on passages together — a reading choice, not a corpus claim
      DEFAULT_MIN = 5
      # const: the most lemmas a passage may carry and still count as a context — a long sentence, not a chapter
      LONG_PASSAGE = 80
      # const: logDice's additive constant (Rychlý 2008), part of the measure's definition
      LOG_DICE_BASE = 14
      # const: the tiers a reading counts by default — equivalence keys are never attestation
      READ_TIERS = %w[gold silver].freeze
      TIERS = READ_TIERS

      # One collocate: its spelling, folded key, passages together (in the
      # passages read), its own passage count, and logDice.
      Row = Data.define(:lemma, :key, :together, :frequency, :log_dice)

      # +status+ :ok | :no_index (no lemma index) | :no_frequencies (the
      # index predates its frequency table) | :unattested. +left_out+: the
      # passages read that carry more than +long_passage+ lemmas (class
      # note), counted in none of the three numbers but f_y.
      Result = Data.define(:status, :node, :language, :tiers, :node_passages, :read_passages, :min, :rows,
                           :seconds, :left, :right, :left_out, :long_passage) do
        def initialize(left: nil, right: nil, left_out: 0, long_passage: nil, **) = super
        def sampled? = read_passages < node_passages
        def window? = !left.nil?
      end

      # const: node passages whose annotations are read for a word window before sampling — sized to the reader budget
      WINDOW_CEILING = 2_000

      # A passage carrying both lemmas, with its source.
      Line = Data.define(:urn, :language, :text, :source, :license_class)
      Lines = Data.define(:status, :node, :partner, :language, :total, :lines)

      def initialize(catalog:, fulltext:, read_ceiling: READ_CEILING, long_passage: LONG_PASSAGE)
        @catalog = catalog
        @fulltext = fulltext
        @read_ceiling = read_ceiling
        @long_passage = long_passage
      end

      # +left+/+right+ (words before and after; nil = the whole passage):
      # together then means within that many words of the node in its
      # passage, read from the passages' lemma annotations (token order,
      # punctuation not counted) — still counted once per passage, so the
      # three counts keep the passage unit.
      def run(lemma, language:, tier: nil, min: DEFAULT_MIN, limit: DEFAULT_LIMIT, left: nil, right: nil)
        started = clock
        @left = left
        @right = right
        @left_out = 0
        tiers = tier ? [tier] : READ_TIERS
        empty = ->(status) { result(status, lemma, language, tiers, 0, 0, min, [], started) }
        return empty.call(:no_index) unless lemma_index?
        return empty.call(:no_frequencies) unless Store::LemmaFrequencies.available?(@fulltext)

        languages = LanguageAliases.variants(language)
        keys = node_keys(lemma, language)
        ids = node_ids(keys, languages, tiers)
        return empty.call(:unattested) if ids.empty?

        read = sample(ids, left ? [WINDOW_CEILING, @read_ceiling].min : @read_ceiling)
        together = left ? window_co_occurrences(read, keys, language) : co_occurrences(read, keys, languages, tiers)
        kept = read.size - @left_out
        rows = rank(together, keys, languages, tiers, node: ids.size, read: read.size, kept: kept, min: min)
               .first(limit)
        result(:ok, lemma, language, tiers, ids.size, read.size, min, spell(rows, languages), started)
      end

      # The passages carrying both +lemma+ and +with+: the exact count, and
      # the first +limit+ in passage order. +exclude_licenses+ leaves out
      # passages of those licence classes (the assistant's default screen).
      def lines(lemma, with:, language:, tier: nil, limit: DEFAULT_LIMIT, exclude_licenses: [])
        tiers = tier ? [tier] : READ_TIERS
        head = { node: lemma, partner: with, language: language }
        return Lines.new(status: :no_index, total: 0, lines: [], **head) unless lemma_index?

        languages = LanguageAliases.variants(language)
        ids = node_ids(node_keys(lemma, language), languages, tiers)
        return Lines.new(status: :unattested, total: 0, lines: [], **head) if ids.empty?

        shared = shared_ids(ids, node_keys(with, language), languages, tiers)
        Lines.new(status: :ok, total: shared.size, lines: passage_lines(shared, limit, exclude_licenses), **head)
      end

      private

      def result(status, lemma, language, tiers, node, read, min, rows, started)
        Result.new(status: status, node: lemma, language: language, tiers: tiers, node_passages: node,
                   read_passages: read, min: min, rows: rows, seconds: clock - started, left: @left, right: @right,
                   left_out: @left_out, long_passage: (@long_passage unless @left))
      end

      def lemma_index?
        !@fulltext.nil? && @fulltext.table_exists?(Store::Indexer::LEMMA_TABLE)
      end

      def lemma_table = @fulltext[Store::Indexer::LEMMA_TABLE]

      # The folded keys the lemma is indexed under (the search --lemma fold).
      def node_keys(lemma, language)
        LemmaKeyScope.keys(lemma, language: language).keys
      end

      # The node's distinct passages, in passage order, off the postings
      # index. The language is matched here, not in the query: a language
      # condition beside a passage or lemma condition can draw SQLite's
      # planner onto the bare language index — every row of the language
      # (13 s for one slice of 2,000 Greek passages, measured).
      def node_ids(keys, languages, tiers)
        lemma_table.where(lemma_folded: keys, tier: tiers).select(:passage_id, :language)
                   .filter_map { |row| row[:passage_id] if languages.include?(row[:language]) }.uniq.sort
      end

      # Every passage up to the ceiling; past it, an evenly spread sample.
      def sample(ids, ceiling = @read_ceiling)
        return ids if ids.size <= ceiling

        Array.new(ceiling) { |i| ids[i * ids.size / ceiling] }
      end

      # { folded key => passages read holding it within the window of a
      # node token } — the annotations' word tokens in order (a lemma with
      # no letter or digit is no word and takes no place).
      def window_co_occurrences(ids, keys, language)
        counts = Hash.new(0)
        return counts if @catalog.nil?

        ids.each_slice(SLICE) do |slice|
          @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                             .join(:sources, id: Sequel[:documents][:source_id])
                             .where(Sequel[:passages][:id] => slice)
                             .select(Sequel[:passages][:annotations_json], Sequel[:sources][:slug])
                             .each { |row| window_keys(row, keys, language).each { |key| counts[key] += 1 } }
        end
        counts
      end

      def window_keys(row, keys, language)
        tokens = begin
          JSON.parse(row[:annotations_json].to_s)["tokens"]
        rescue JSON::ParserError
          nil
        end
        return [] unless tokens.is_a?(Array)

        spec = LemmaKeys.spec_for(row[:slug])
        words = tokens.filter_map do |token|
          folded = LemmaKeys.lemmas(token, spec).map { |lemma| LemmaKeys.fold(lemma, language: language) }
          folded = folded.grep(Store::Indexer::WORD_LEMMA)
          folded unless folded.empty?
        end
        found = Set.new
        words.each_with_index do |token_keys, i|
          next unless token_keys.intersect?(keys)

          ([i - @left, 0].max..[i + @right, words.size - 1].min).each do |j|
            words[j].each { |key| found << key if j != i && collocate?(key, keys) }
          end
        end
        found
      end

      # { folded key => passages together } over the passages read: each
      # slice grouped on the passage index alone, language and tier kept
      # here (the planner note on #node_ids). One index row is one lemma in
      # one passage, so a group's row count is its passages. A passage
      # carrying more than the cap of lemmas is left out (class note) and
      # counted into @left_out.
      def co_occurrences(ids, keys, languages, tiers)
        counts = Hash.new(0)
        ids.each_slice(SLICE) do |slice|
          slice = short_passages(slice, languages, tiers)
          next if slice.empty?

          lemma_table.where(passage_id: slice)
                     .group(:lemma_folded, :language, :tier)
                     .select(:lemma_folded, :language, :tier, Sequel.function(:count).*.as(:together))
                     .each do |row|
                       next unless languages.include?(row[:language]) && tiers.include?(row[:tier])
                       next unless collocate?(row[:lemma_folded], keys)

                       counts[row[:lemma_folded]] += row[:together]
                     end
        end
        counts
      end

      # The passages of +slice+ carrying at most the cap of lemmas of the
      # languages and tiers read (one grouped read on the passage index).
      def short_passages(slice, languages, tiers)
        sizes = Hash.new(0)
        lemma_table.where(passage_id: slice).group(:passage_id, :language, :tier)
                   .select(:passage_id, :language, :tier, Sequel.function(:count).*.as(:lemmas))
                   .each do |row|
                     next unless languages.include?(row[:language]) && tiers.include?(row[:tier])

                     sizes[row[:passage_id]] += row[:lemmas]
                   end
        short = slice.select { |id| sizes[id] <= @long_passage }
        @left_out += slice.size - short.size
        short
      end

      # A collocate is a word other than the node: a punctuation lemma (",",
      # "·") carries no letter or digit — the Indexer's running-word rule.
      def collocate?(key, keys)
        !keys.include?(key) && Store::Indexer::WORD_LEMMA.match?(key)
      end

      # f_xy scales by the share read; f_x is the node's passages kept
      # (all of them, less the long ones' estimated share).
      def rank(together, _keys, languages, tiers, node:, read:, kept:, min:)
        candidates = together.select { |_, count| count >= min }
        frequencies = frequencies(candidates.keys, languages, tiers)
        scale = node.to_f / read
        counted = node * kept.to_f / read
        rows = candidates.map do |key, count|
          frequency = [frequencies.fetch(key, 0), count].max
          estimate = [count * scale, counted, frequency].min
          Row.new(lemma: key, key: key, together: count, frequency: frequency,
                  log_dice: LOG_DICE_BASE + Math.log2(2 * estimate / (counted + frequency)))
        end
        rows.sort_by { |row| [-row.log_dice, -row.together, row.key] }
      end

      # The collocates' own passage counts, from the precompiled table.
      def frequencies(keys, languages, tiers)
        counts = Hash.new(0)
        keys.each_slice(SLICE) do |slice|
          @fulltext[Store::LemmaFrequencies::TABLE]
            .where(lemma_folded: slice, language: languages, tier: tiers)
            .select(:lemma_folded, :passage_count)
            .each { |row| counts[row[:lemma_folded]] += row[:passage_count] }
        end
        counts
      end

      # The shown rows carry an indexed spelling of their lemma (the index
      # keeps the folded key and the upstream spelling side by side).
      def spell(rows, languages)
        rows.map do |row|
          raw = lemma_table.where(lemma_folded: row.key, language: languages).get(:lemma_raw)
          raw ? row.with(lemma: Nabu::Normalize.nfc(raw)) : row
        end
      end

      # The node's passages that also carry the collocate, probing the
      # postings index slice by slice.
      def shared_ids(ids, keys, languages, tiers)
        ids.each_slice(SLICE).flat_map do |slice|
          lemma_table.where(lemma_folded: keys, tier: tiers, passage_id: slice).select(:passage_id, :language)
                     .filter_map { |row| row[:passage_id] if languages.include?(row[:language]) }
        end.uniq.sort
      end

      def passage_lines(ids, limit, exclude_licenses)
        return [] if ids.empty? || @catalog.nil?

        lines = []
        ids.each_slice(SLICE) do |slice|
          ds = @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                  .join(:sources, id: Sequel[:documents][:source_id])
                                  .where(Sequel[:passages][:id] => slice, Sequel[:passages][:withdrawn] => false)
          ds = ds.exclude(Sequel[:sources][:license_class] => exclude_licenses) unless exclude_licenses.empty?
          ds.order(Sequel[:passages][:id])
            .select(Sequel[:passages][:urn], Sequel[:passages][:language], Sequel[:passages][:text],
                    Sequel[:sources][:slug], Sequel[:sources][:license_class])
            .limit(limit - lines.size)
            .each do |row|
              lines << Line.new(urn: row[:urn], language: row[:language], text: row[:text], source: row[:slug],
                                license_class: row[:license_class])
            end
          break if lines.size >= limit
        end
        lines
      end

      def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
