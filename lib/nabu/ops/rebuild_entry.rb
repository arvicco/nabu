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
    # - #form_tables!: the close's derived side-file (define's form tables);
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

      # The close's derived side-file: define's precompiled form tables
      # (Query::FormTables) — f(canonical) only and self-stamped, so the
      # close rebuilds exactly the lanes whose canonical file or shaping
      # code moved and keeps the rest. Run here, not in Rebuild#run, for
      # the reason this module exists. Returns the #ensure! result.
      def form_tables!(config:)
        Query::FormTables.ensure!(path: config.form_tables_path, canonical_dir: config.canonical_dir)
                         .merge(Query::PublishedFormLemma.ensure!(path: config.form_tables_path,
                                                                  canonical_dir: config.canonical_dir))
      end

      # The close's second read path: the form-keyed index on the lemma
      # surface-form table (Query::LemmaFormIndex — `nabu lemma tulit` →
      # fero), which the index rebuild re-creates bare. Kept out of the
      # index derivation for the same reason as above (an edit there
      # re-derives the whole fulltext index). :built, :present or
      # :no_table (no fulltext file or no table — nothing is created).
      def lemma_form_index!(config:)
        return :no_table unless File.file?(config.fulltext_path)

        fulltext = Store.connect_fulltext(config.fulltext_path)
        Query::LemmaFormIndex.ensure!(fulltext)
      ensure
        fulltext&.disconnect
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
