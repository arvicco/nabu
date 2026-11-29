# frozen_string_literal: true

module Nabu
  module Ops
    # The CHEAP embed census (the long-run embed kind's price and its
    # share-of-whole measure, Ops::LongRuns): how many live passages of the
    # embed scope hold no vector for the model — counts only, read off
    # indexes, no passage text touched. `nabu embed --status` stays the
    # exact fresh / stale / missing census (a full text walk, hour-class at
    # core scale); this is its O(sources) + one key-count shadow:
    #
    #   live      the scope's live passages — summed from source_aggregates
    #             (maintained at write time, O(#sources)), else counted off
    #             the passages (document_id, sequence) index on a catalog
    #             predating that table
    #   embedded  the model's vector rows — a count over the vectors'
    #             (model, urn) primary key
    #
    # unembedded = live − embedded, floored at 0: a LOWER BOUND by
    # construction (vector rows for urns outside the scope or no longer
    # live are subtracted too; a stale vector counts as embedded). A share
    # limit taken of it can only be tighter than the true share.
    #
    # Lives in ops/ (outside the derivation fingerprint), the EmbedCensus
    # precedent: it reads, and writes nothing.
    module EmbedBacklog
      VECTORS_TABLE = :vectors # Nabu::Embed::VECTORS_TABLE

      Count = Data.define(:live, :embedded, :unembedded, :basis)

      module_function

      # +vectors+: a handle on vectors.sqlite3 (nil = none yet: nothing
      # embedded).
      def count(catalog:, vectors:, slugs:, model: Nabu::Embed::MODEL)
        ids = catalog[:sources].where(slug: slugs).select_map(:id)
        live, basis = live_passages(catalog, ids)
        embedded = vectors&.table_exists?(VECTORS_TABLE) ? vectors[VECTORS_TABLE].where(model: model).count : 0
        Count.new(live: live, embedded: embedded, unembedded: [live - embedded, 0].max, basis: basis)
      end

      def live_passages(catalog, ids)
        if Store::SourceAggregates.available?(catalog)
          return [catalog[Store::SourceAggregates::TABLE].where(source_id: ids).sum(:passages_count).to_i,
                  "source_aggregates"]
        end

        count = catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                                  .where(Sequel[:documents][:source_id] => ids,
                                         Sequel[:documents][:withdrawn] => false,
                                         Sequel[:passages][:withdrawn] => false)
                                  .count
        [count, "passages"]
      end
    end
  end
end
