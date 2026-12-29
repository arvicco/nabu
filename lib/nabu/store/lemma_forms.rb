# frozen_string_literal: true

require_relative "../normalize"
require_relative "stale_aggregates"
require_relative "builder_write"

# Loaded by store/indexer.rb (Indexer::LEMMA_TABLE is read at call time).

module Nabu
  module Store
    # The lemma surface-form table: per FOLDED lemma, its attested FOLDED
    # surface forms with their passage counts — the precompiled answer to
    # "every spelling of λέγω", which `search --lemma X --near Y` expands
    # its anchor into (Query::Proximity). Without it the expansion reads
    # every passage_lemmas row of the lemma for its surface_forms column
    # (λέγω: 175,000 rows scattered across a 76-million-row table — the
    # measured ~3 s cold read); with it, the expansion is one index range
    # of a few hundred rows.
    #
    # == Shape
    #
    # One row per (lemma_folded, form_folded, language), carrying the
    # number of passage_lemmas rows (one per passage per folded lemma) of
    # that language whose surface_forms hold that form. A form is folded by
    # ITS row's language (Normalize.search_form) — exactly how the reader
    # folded it before, and how the FTS index folded the text the form is
    # then matched against. The language is a key so a reader can count a
    # spelling in one language (Query::FormOf: tulit under fero in Latin,
    # not in every language); tiers are NOT keys, and the near expansion
    # unions every language (Query::Proximity#lemma_surface_forms says
    # why). A table built before the language key (#language_keyed? false)
    # keeps its two-column key: every write collapses the language for it,
    # so the sync slice's deltas keep it exact until its rebuild. The count
    # makes the table exactly maintainable (a form leaves when its last
    # attesting row does) and orders a clipped expansion by attestation.
    # The natural key is the primary key, WITHOUT ROWID: the table is its
    # own read index.
    #
    # == Lifecycle (the LemmaFrequencies mirror)
    #
    # - WHOLESALE (#rebuild!): Indexer.rebuild! derives it from the freshly
    #   built passage_lemmas — one rowid-order pass, forms folded in Ruby
    #   (a memo per (surface_forms, language)), tallies flushed as additive
    #   upserts every FLUSH_KEYS keys so memory stays bounded.
    # - INCREMENTAL (#snapshot / #apply_delta): Indexer.refresh_source!
    #   snapshots the slice's contribution before and after its lemma
    #   rewrite and applies the difference in the same transaction — the
    #   same passage-keyed grain the frequency census uses, so the cost
    #   follows the delta. Where that grain cannot vouch for the base (a
    #   bulk slice, a heal of unrecorded shape) the table is flagged stale
    #   (Store::StaleAggregates) and `nabu index maintain` re-derives it.
    # - A silver projection (SilverLemmaIndexer) adds its rows' forms.
    #
    # Readers feature-detect (#usable?): an absent table (a fulltext file
    # built before this table existed) or a stale flag sends the reader to
    # the old live read, so behaviour is identical before the next rebuild.
    # Derived-of-derived, never migrated (the Indexer class note); NOT in
    # Indexer.incremental_ready? — a missing table must never turn a sync
    # into a full rebuild.
    module LemmaForms
      TABLE = :lemma_forms

      # The StaleAggregates name (scope "corpus").
      AGGREGATE = "lemma_forms"

      # const: engine knob — tally keys held in memory before an additive
      # flush during the wholesale derivation (bounds memory, not output)
      FLUSH_KEYS = 500_000

      # const: engine knob — fold-memo entries before the memo is cleared
      MEMO_KEYS = 200_000

      # const: engine knob — rows per rowid page of the wholesale pass
      PAGE_ROWS = 50_000

      # The passage-keyed snapshot slice (the Indexer's batch size).
      BATCH_SIZE = 2_000

      module_function

      def available?(fulltext)
        !fulltext.nil? && fulltext.table_exists?(TABLE)
      end

      # Present AND not flagged stale — the reader's gate.
      def usable?(fulltext)
        available?(fulltext) && !StaleAggregates.stale?(fulltext, aggregate: AGGREGATE, scope: "corpus")
      end

      def create_table!(fulltext)
        fulltext.create_table(TABLE, without_rowid: true) do
          String :lemma_folded, null: false
          String :form_folded, null: false
          String :language, null: false
          Integer :passage_count, null: false
          primary_key %i[lemma_folded form_folded language]
        end
      end

      # Whether the table carries the language key (one built before it
      # does not, until its rebuild).
      def language_keyed?(fulltext)
        available?(fulltext) && fulltext[TABLE].columns.include?(:language)
      end

      # -- wholesale -----------------------------------------------------------

      # Drop and re-derive the whole table from passage_lemmas; clears any
      # stale flag (the table is exact by construction). Returns the row
      # count. One transaction in the write window (BuilderWrite): no
      # passage_lemmas where the table held rows keeps them (and the flag)
      # and fails; an empty passage_lemmas is an honest empty.
      def rebuild!(fulltext)
        BuilderWrite.replace!(fulltext, builder: "lemma forms", rows: -> { BuilderWrite.rows_of(fulltext, TABLE) },
                                        allow_empty: fulltext.table_exists?(Indexer::LEMMA_TABLE)) do
          fulltext.drop_table?(TABLE)
          create_table!(fulltext)
          derive!(fulltext)
          StaleAggregates.clear!(fulltext, aggregate: AGGREGATE, scope: "corpus")
        end
        fulltext[TABLE].count
      end

      # Rowid-keyed pages (never an OFFSET walk, never a read cursor held
      # open across the flushes' writes). +page_rows+ / +flush_keys+
      # override the knobs (tests force several pages and flushes).
      def derive!(fulltext, page_rows: PAGE_ROWS, flush_keys: FLUSH_KEYS)
        return unless fulltext.table_exists?(Indexer::LEMMA_TABLE)

        tally = Hash.new(0)
        memo = {}
        last = 0
        loop do
          page = fulltext[Indexer::LEMMA_TABLE].where { rowid > last }.order(:rowid).limit(page_rows)
                                               .select(:rowid, :lemma_folded, :language, :surface_forms).all
          break if page.empty?

          page.each { |row| add_row!(tally, row, memo) }
          last = page.last.fetch(:rowid)
          flush!(fulltext, tally, at: flush_keys)
        end
        flush!(fulltext, tally, at: 0)
      end

      # Additively write +tally+ and empty it once it holds +at+ keys or
      # more (at: 0 — whatever it holds).
      def flush!(fulltext, tally, at: FLUSH_KEYS)
        return if tally.empty? || tally.size < at

        add_counts!(fulltext, tally)
        tally.clear
      end

      # -- incremental ---------------------------------------------------------

      # The contribution of +ids+' lemma rows: { [lemma_folded, form_folded,
      # language] => rows }, read through the passage_id B-tree in slices.
      def snapshot(fulltext, ids:)
        tally = Hash.new(0)
        memo = {}
        ids.to_a.each_slice(BATCH_SIZE) do |batch|
          fulltext[Indexer::LEMMA_TABLE].where(passage_id: batch)
                                        .select(:lemma_folded, :language, :surface_forms)
                                        .each { |row| add_row!(tally, row, memo) }
        end
        tally
      end

      # Apply a before→after difference; rows reaching zero are pruned, so
      # the table stays row-identical to a wholesale derivation.
      def apply_delta(fulltext, before:, after:)
        (before.keys | after.keys).each do |key|
          delta = after.fetch(key, 0) - before.fetch(key, 0)
          upsert(fulltext, key, delta) unless delta.zero?
        end
      end

      def upsert(fulltext, key, delta)
        folded, form, language = key
        where = { lemma_folded: folded, form_folded: form }
        where[:language] = language if language_keyed?(fulltext)
        scope = fulltext[TABLE].where(where)
        current = scope.get(:passage_count)
        total = (current || 0) + delta
        if total <= 0
          scope.delete
        elsif current
          scope.update(passage_count: total)
        else
          fulltext[TABLE].insert(where.merge(passage_count: total))
        end
      end

      # Additive bulk upsert of positive counts (the wholesale flush and the
      # silver projection's increments).
      def add_counts!(fulltext, tally)
        return if tally.empty?

        keys = language_keyed?(fulltext) ? %i[lemma_folded form_folded language] : %i[lemma_folded form_folded]
        rows = Hash.new(0)
        tally.each { |key, n| rows[key.first(keys.size)] += n }
        dataset = fulltext[TABLE].insert_conflict(
          target: keys,
          update: { passage_count: Sequel[:passage_count] + Sequel[:excluded][:passage_count] }
        )
        fulltext.transaction do
          rows.map { |key, n| key + [n] }.each_slice(BATCH_SIZE) do |slice|
            dataset.import(keys + [:passage_count], slice)
          end
        end
      end

      # Tally one passage_lemmas row (a Hash with lemma_folded, language,
      # surface_forms): each distinct folded form counts once, under the
      # row's language.
      def add_row!(tally, row, memo = nil)
        language = row.fetch(:language)
        folded_forms(row.fetch(:surface_forms), language, memo).each do |form|
          tally[[row.fetch(:lemma_folded), form, language.to_s]] += 1
        end
      end

      # The distinct non-empty folded forms of a ", "-joined surface_forms
      # value, each folded by +language+.
      def folded_forms(surface_forms, language, memo = nil)
        return fold(surface_forms, language) if memo.nil?

        memo.clear if memo.size >= MEMO_KEYS
        memo[[surface_forms, language]] ||= fold(surface_forms, language)
      end

      def fold(surface_forms, language)
        surface_forms.to_s.split(", ").map { |form| Nabu::Normalize.search_form(form, language: language) }
                                      .reject(&:empty?).uniq
      end

      # -- reader --------------------------------------------------------------

      # The distinct folded forms of the folded +variants+, most-attested
      # first (ties by form) — one primary-key range per variant.
      def forms(fulltext, variants)
        fulltext[TABLE].where(lemma_folded: variants)
                       .group(:form_folded)
                       .select(:form_folded, Sequel.function(:sum, :passage_count).as(:n))
                       .order(Sequel.desc(:n), :form_folded)
                       .map { |row| row.fetch(:form_folded) }
      end
    end
  end
end
