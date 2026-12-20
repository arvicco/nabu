# frozen_string_literal: true

require_relative "library_state"

module Nabu
  module Ops
    # The one entry a full rebuild is built and closed through, shared by
    # `nabu rebuild` and the restore drill (Ops::Drill), so the drill
    # rehearses the rebuild the command runs rather than a hand-built one:
    #
    # - #rebuilder: the Rebuild with the box's parse-worker setting
    #   (rebuild.parse_workers) unless the caller names a count;
    # - #record_state!: the close — the citable library state
    #   (Ops::LibraryState) recorded in the ledger, a row only when it moved.
    #
    # Lives outside lib/nabu/rebuild.rb on purpose: the rebuild is shared
    # derivation core, and an edit there dirties every source stamp.
    module RebuildEntry
      module_function

      def rebuilder(config:, registry:, full_links: false, parse_workers: nil)
        Rebuild.new(config: config, registry: registry, full_links: full_links,
                    parse_workers: parse_workers || config.parse_workers)
      end

      # The State recorded (nil on a ledger that predates the state table).
      def record_state!(config:, trigger:)
        catalog = Store.connect(config.catalog_path)
        ledger = Store::Ledger.open!(config.history_path)
        LibraryState.record!(catalog: catalog, ledger: ledger, trigger: trigger)
      ensure
        catalog&.disconnect
        ledger&.disconnect
      end
    end
  end
end
