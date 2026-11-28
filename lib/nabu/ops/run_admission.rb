# frozen_string_literal: true

require_relative "run_cards"

module Nabu
  module Ops
    # The OVERLAP TABLE (architecture §20): which runs may share the box. One
    # module, asked at a run's start point: given the kind about to start
    # and the live runs (run cards, plus whatever a start point's own
    # detector found), it answers admit — with notes — or refuse with one
    # line naming the live run in the way.
    #
    # Every run kind maps to ONE resource class (CLASSES); the table (RULES)
    # is written over classes, starting class × live class:
    #
    #   :yes          shares the box
    #   :queue        admitted — the catalog write window (CatalogWriteLock)
    #                 serializes the two; the table never queues by itself
    #   :no           refused
    #   :other_scope  refused for the same scope (one fetcher per source —
    #                 the FetchLock's rule), admitted for another
    #   :other_store  refused for the same side store (vectors, lemma
    #                 shelf, reuse postings), admitted for another
    #
    # The table decides; it locks nothing and waits for nothing. The locks
    # that already exist (FetchLock, CatalogWriteLock, the store's write
    # probe) stay where they are and keep doing the serializing.
    module RunAdmission
      RESOURCE_CLASSES = %i[fetch_only catalog_writer index_writer side_store rebuild].freeze

      CLASSES = {
        "crawl" => :fetch_only,
        "sync" => :catalog_writer,
        "load" => :catalog_writer,
        "index" => :index_writer,
        "maintain" => :index_writer,
        "embed" => :side_store,
        "lemma" => :side_store,
        "reuse" => :side_store,
        "rebuild" => :rebuild
      }.freeze

      STORES = { "embed" => "vectors", "lemma" => "lemma shelf", "reuse" => "reuse postings" }.freeze

      # starting class → live class → rule. A side-store run beside a
      # rebuild is refused outright: a card cannot tell which part of the
      # rebuild's run has the catalog dropped, so the whole run counts.
      RULES = {
        fetch_only: { fetch_only: :other_scope, catalog_writer: :yes, index_writer: :yes, side_store: :yes,
                      rebuild: :yes },
        catalog_writer: { fetch_only: :yes, catalog_writer: :queue, index_writer: :queue, side_store: :yes,
                          rebuild: :no },
        index_writer: { fetch_only: :yes, catalog_writer: :queue, index_writer: :no, side_store: :yes,
                        rebuild: :no },
        side_store: { fetch_only: :yes, catalog_writer: :yes, index_writer: :yes, side_store: :other_store,
                      rebuild: :no },
        rebuild: { fetch_only: :yes, catalog_writer: :no, index_writer: :no, side_store: :no, rebuild: :no }
      }.freeze

      CLASS_NOUNS = {
        fetch_only: "a fetch-only run", catalog_writer: "a catalog writer", index_writer: "an index writer",
        side_store: "a side-store writer", rebuild: "a rebuild"
      }.freeze

      # One live run as the table sees it. +label+: the words a start
      # point's own detector used for it (kept verbatim in a refusal, so a
      # guard routed through the table keeps its message); nil for a card.
      LiveRun = Data.define(:kind, :scope, :pid, :label) do
        def self.from_card(card)
          run = new(kind: card.kind, scope: card.scope, pid: card.pid, label: nil)
          run.with(label: "#{run.subject} is running (pid #{card.pid}, run card #{card.id})")
        end

        def describe = label || "#{subject} is running#{" (pid #{pid})" if pid}"

        def subject = "#{RunAdmission.article(kind)} #{kind == 'rebuild' ? 'rebuild' : "#{kind} of #{scope}"}"
      end

      Verdict = Data.define(:admit, :reason, :notes, :blocker) do
        def admit? = admit
      end

      module_function

      def class_of(kind)
        CLASSES.fetch(kind) { raise ArgumentError, "unknown run kind #{kind.inspect} (#{CLASSES.keys.join(', ')})" }
      end

      # The verdict for starting +kind+ over +scope+ beside +live+ (LiveRun,
      # or a RunCards::Card, which converts).
      def decide(kind:, live:, scope: nil)
        starting = class_of(kind)
        notes = []
        Array(live).each do |run|
          run = LiveRun.from_card(run) if run.is_a?(RunCards::Card)
          live_class = CLASSES[run.kind]
          if live_class.nil?
            notes << "a live run of unknown kind #{run.kind.inspect} is not judged by the table"
            next
          end

          case cell(starting, live_class, kind, scope, run)
          when :refuse then return refusal(kind, starting, live_class, run, notes)
          when :queue then notes << "queues behind #{run.describe} on the catalog write window"
          when :named then notes << "#{run.describe} — fetch-only beside a rebuild: named, not blocking"
          end
        end
        Verdict.new(admit: true, reason: nil, notes: notes, blocker: nil)
      end

      # Class-level answer (no scopes): may a +starting+ kind run beside a
      # live holder of +live_class+? The rebuild preflight's writer probes
      # find holders by class, not by card.
      def admits_class?(starting:, live_class:)
        %i[yes queue].include?(RULES.fetch(class_of(starting)).fetch(live_class))
      end

      def article(word) = word.match?(/\A[aeiou]/i) ? "an" : "a"

      def cell(starting, live_class, kind, scope, run)
        case RULES.fetch(starting).fetch(live_class)
        when :yes then live_class == :rebuild ? :named : :admit
        when :queue then :queue
        when :no then :refuse
        when :other_scope then run.scope.to_s == scope.to_s ? :refuse : :admit
        when :other_store then STORES[run.kind] == STORES[kind] ? :refuse : :admit
        end
      end

      def refusal(kind, starting, live_class, run, notes)
        rule = if starting == live_class && live_class == :fetch_only
                 "one fetcher per source"
               elsif starting == live_class && live_class == :side_store
                 "one run per #{STORES[kind]} store"
               else
                 "#{kind} is #{CLASS_NOUNS.fetch(starting)}, which may not start beside " \
                   "#{CLASS_NOUNS.fetch(live_class)}"
               end
        Verdict.new(admit: false, reason: "#{run.describe} — #{rule}", notes: notes, blocker: run)
      end
      private_class_method :cell, :refusal
    end
  end
end
