# frozen_string_literal: true

require "fileutils"
require_relative "../run_cards"
require_relative "../run_approvals"
require_relative "../trickle"

module Nabu
  module Ops
    module Reconstruction
      # Long runs across a box transfer. A run's RESUMABLE POSITION is
      # what it has already written — a crawl's canonical tree (held
      # payloads + the engine's ledger), an enrichment's own store — so it
      # travels in the copy and the run resumes on the other box from the
      # point reached. What must NOT travel live is the run's process: a
      # copy of local/ taken mid-run carries cards that say "running" with
      # a pid of the origin box, approval entries still open, crawl pid
      # files and stop flags. Carry rewrites the COPY (never this box's
      # own local/) through the gateways that own those files:
      #
      #   * every run card recorded running or stopping → "stopped", pid
      #     stripped, its result line naming the command that resumes it
      #     on the destination (RunCards#carry!);
      #   * every approval entry still open → closed "carried", pid
      #     stripped, charged as a died run (RunApprovals#carry_open_runs!)
      #     — the approval's terms and consumption travel unchanged;
      #   * crawl pid files, stop flags and this box's seen-position marks
      #     (local/trickle/) → removed (the export already leaves them
      #     behind; a copy assembled otherwise is scrubbed the same way).
      #
      # A scoped copy that does not take the whole instance still carries
      # each copied crawl source's own state (#state_files): its approvals
      # (crawl and load of that source) and its run cards.
      module Carry
        RESUMABLE_KINDS = %w[crawl load embed lemma reuse maintain].freeze
        STRIPPED = %w[*.pid *.stop *.seen.json].freeze

        # Scrub the copy of local/ at +local_dir+; returns
        # { cards: [ids carried], approvals: [ids rewritten], removed: [files] }.
        def self.scrub!(local_dir:)
          dead = ->(_pid) { false }
          cards = RunCards.new(dir: RunCards.dir(local_dir), alive: dead)
          live = cards.all.select { |card| %w[running stopping].include?(card.recorded_state) }
          carried = live.select { |card| cards.carry!(card.id, result: resume_line(card)) }.map(&:id)
          approvals = RunApprovals.new(dir: RunApprovals.dir(local_dir), alive: dead).carry_open_runs!
          trickle = File.join(local_dir, Trickle::DIRNAME)
          removed = STRIPPED.flat_map { |pattern| Dir.glob(File.join(trickle, pattern)) }.sort
          FileUtils.rm_f(removed)
          { cards: carried, approvals: approvals, removed: removed }
        end

        # The one line a carried card says on the destination.
        def self.resume_line(card)
          head = "carried to another box while #{card.recorded_state}"
          case card.kind
          when "crawl"
            "#{head}; its crawl position travels in canonical/#{card.scope}/ — resume there: " \
            "bin/nabu runs start crawl #{card.scope}"
          when "load" then "#{head} — run it there: bin/nabu runs start load #{card.scope}"
          when *RESUMABLE_KINDS
            "#{head} — resume there (it continues from what it wrote): bin/nabu runs start #{card.kind} #{card.scope}"
          else "#{head} — re-run it there"
          end
        end

        # The files of +slug+'s crawl state under +local_dir+ — the
        # approvals of a crawl or load of it, and its run cards of either
        # kind — for a scoped copy that does not take the whole instance.
        def self.state_files(local_dir:, slug:)
          approvals = RunApprovals.new(dir: RunApprovals.dir(local_dir)).all
                                  .select { |a| %w[crawl load].include?(a.kind) && a.scope == slug }.map(&:path)
          cards = RunCards.new(dir: RunCards.dir(local_dir)).all
                          .select { |c| %w[crawl load].include?(c.kind) && c.scope == slug }.map(&:path)
          (approvals + cards).sort
        end
      end
    end
  end
end
