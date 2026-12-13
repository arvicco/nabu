# frozen_string_literal: true

require_relative "tree_check"
require_relative "../store/reuse_postings"
require_relative "../ops/run_cards"
require_relative "../ops/proof_cadence"
require_relative "../ops/trickle"
require_relative "../ops/rebuild_census"

module Nabu
  class Backup
    # The non-derivable homes under local/, named from the gateways that
    # write them. The backup copies local/ whole, so every one of them
    # rides in every generation whatever this list says; the list exists so
    # each run can STATE what it carried (the run's ledger row and its
    # report name each home, present or not, with its size) and so a test
    # can prove each lands in the copy.
    module InstanceHomes
      # +writer+: the gateway or command that writes the home.
      Home = Data.define(:name, :path, :writer, :present, :bytes)

      module_function

      def for(config)
        local = config.local_dir
        rows(config, local).map do |name, path, writer|
          present = File.exist?(path)
          Home.new(name: name, path: path, writer: writer, present: present,
                   bytes: present ? TreeCheck.measure(path).bytes : 0)
        end
      end

      def rows(config, local)
        [
          ["the history ledger", File.join(local, Config::HISTORY_DB_FILENAME),
           "Store::Ledger (sync, rebuild, runs, backup)"],
          ["the semantic vectors", VectorsHome.home_path(local), "nabu embed"],
          ["the mined link layers", config.mined_links_path, "Store::MinedLinks (nabu links mine)"],
          ["the language shelf", LanguageShelf.dir(config), "LanguageShelf (nabu ingest)"],
          ["the library shelf", LibraryShelf.dir(config), "LibraryShelf (nabu ingest)"],
          ["the source shelf", SourceShelf.dir(config), "SourceShelf (nabu ingest)"],
          ["the notes shelf", NoteShelf.dir(config), "NoteShelf (nabu note)"],
          ["the lemma shelf", LemmaShelf.dir(config), "LemmaShelf"],
          ["the place shelf", config.source_workdir(PlaceDossiers::DIRNAME), "PlaceDossiers"],
          ["the instance config", config.local_config_dir,
           "lect assign, grants, accept-creep, the link CLIs, runs approve, settings"],
          ["the silver lemma cache", Store::SilverLemmaCache.default_path(config), "the lemma lane (paid compute)"],
          ["the reuse postings", Store::ReusePostings.root(config), "nabu reuse"],
          ["the run cards", Ops::RunCards.dir(local), "the long-run commands"],
          ["the standing proofs", Ops::ProofCadence.dir(local), "ops:drill, fixtures:check"],
          ["the crawl state", File.join(local, Ops::Trickle::DIRNAME), "the trickle runner"],
          ["the rebuild census", Ops::RebuildCensus.dir(local), "nabu rebuild"]
        ]
      end
      private_class_method :rows
    end
  end
end
