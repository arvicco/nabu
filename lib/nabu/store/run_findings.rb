# frozen_string_literal: true

module Nabu
  module Store
    # What one sync found, document by document (ledger migration 018,
    # table run_findings): the files that quarantined and why, the
    # documents withdrawn and why, the within-pass collisions, and the
    # stages held or deferred with their reason. A sync records them
    # beside its runs row; `nabu changelog` prints them. Before this, the
    # counts on the row were all that survived a sync — the names went to
    # the terminal and were lost.
    #
    # Bounded: at most CAP findings per run and kind are kept; the rest is
    # counted (List#omitted) and stored as one tally row (subject NULL,
    # omitted = N), so a reader prints "… and N more" honestly. A detail
    # longer than DETAIL_MAX characters is cut, with an ellipsis.
    #
    # Recording is a REPLACE per (run, kind): writing a run's findings of a
    # kind again (a retried post-load step, a test re-run) never doubles
    # them; each new sync is a new run row with its own findings.
    module RunFindings
      TABLE = :run_findings
      # const: findings kept per run and kind (a mass withdrawal names its
      # first hundred and counts the rest)
      CAP = 100
      # const: characters of an error message or reason kept per finding
      DETAIL_MAX = 300
      # The kinds, in the order a reader sees them: failures first;
      # "oversized" names a passage over Store::PassageLengths::THRESHOLD,
      # loaded whole; "renumbered" names a passage id upstream repeats in
      # one document, kept under the numbering rule (Nabu::Document).
      # Both are notices, like a withdrawal, not failures.
      KINDS = %w[quarantined collided held deferred withdrawn oversized renumbered].freeze
      # The kinds that report and do not fail a run.
      NOTICES = %w[withdrawn oversized renumbered].freeze
      UNFAILING_KINDS = NOTICES

      # One finding: +kind+ (KINDS), +subject+ (a file reference, a
      # document urn, a stage's name) and +detail+ (the error or reason;
      # nil when there is none).
      Finding = Data.define(:kind, :subject, :detail)

      # A run's findings: +items+ (frozen Array of Finding, at most CAP per
      # kind) and +omitted+ (frozen Hash kind => how many more were found).
      List = Data.define(:items, :omitted) do
        def self.empty = new(items: [].freeze, omitted: {}.freeze)

        def empty? = items.empty? && omitted.empty?

        # The findings of +kind+, in the order they were found.
        def of(kind) = items.select { |finding| finding.kind == kind }

        # How many findings of +kind+ were found in all (kept + omitted).
        def count(kind) = of(kind).size + omitted.fetch(kind, 0)

        # The kinds present, failures first (KINDS order; unknown kinds last).
        def kinds
          present = (items.map(&:kind) + omitted.keys).uniq
          present.sort_by { |kind| [KINDS.index(kind) || KINDS.size, kind] }
        end

        # Two lists as one (a source's passages load plus its dictionary
        # lane), still bounded per kind.
        def +(other)
          collector = Collector.new
          [self, other].each do |list|
            list.items.each { |finding| collector.add(finding.kind, finding.subject, finding.detail) }
            list.omitted.each { |kind, more| collector.count_omitted(kind, more) }
          end
          collector.list
        end
      end

      # Gathers findings during a load, keeping at most +cap+ per kind and
      # counting the rest.
      class Collector
        def initialize(cap: CAP)
          @cap = cap
          @items = []
          @kept = Hash.new(0)
          @omitted = Hash.new(0)
        end

        def add(kind, subject, detail = nil)
          kind = kind.to_s
          if @kept[kind] >= @cap
            @omitted[kind] += 1
          else
            @kept[kind] += 1
            @items << Finding.new(kind: kind, subject: subject&.to_s, detail: RunFindings.truncate(detail))
          end
          self
        end

        def count_omitted(kind, more)
          @omitted[kind.to_s] += more if more.positive?
          self
        end

        def list = List.new(items: @items.dup.freeze, omitted: @omitted.to_h.freeze)
      end

      module_function

      def truncate(text)
        return nil if text.nil?

        text = text.to_s.gsub(/\s+/, " ").strip
        text.length > DETAIL_MAX ? "#{text[0, DETAIL_MAX - 1]}…" : text
      end

      def table?(db) = db.table_exists?(TABLE)

      # Write +findings+ (a List) for the run row +run_id+ into the ledger
      # +db+, replacing whatever that run already holds for the same kinds.
      # A ledger without the table (not yet migrated) records nothing.
      def record!(db, run_id:, findings:)
        return if db.nil? || run_id.nil? || findings.nil? || findings.empty? || !table?(db)

        kinds = findings.kinds
        db.transaction do
          db[TABLE].where(run_id: run_id, kind: kinds).delete
          rows = findings.items.map do |finding|
            { run_id: run_id, kind: finding.kind, subject: finding.subject, detail: finding.detail, omitted: 0 }
          end
          findings.omitted.each do |kind, more|
            rows << { run_id: run_id, kind: kind, subject: nil, detail: nil, omitted: more } if more.positive?
          end
          db[TABLE].multi_insert(rows)
        end
      end

      # The List a run recorded (empty when none, or no table).
      def for_run(db, run_id)
        return List.empty if db.nil? || !table?(db)

        collector_items = []
        omitted = {}
        db[TABLE].where(run_id: run_id).order(:id).each do |row|
          if row[:subject].nil? && row[:omitted].to_i.positive?
            omitted[row[:kind]] = omitted.fetch(row[:kind], 0) + row[:omitted]
          else
            collector_items << Finding.new(kind: row[:kind], subject: row[:subject], detail: row[:detail])
          end
        end
        List.new(items: collector_items.freeze, omitted: omitted.freeze)
      end

      # The reader's lines for +list+, each prefixed by +indent+: one
      # heading per kind with its total, one line per finding, and the
      # honest "… and N more". Empty for an empty list.
      def lines(list, indent: "    ")
        list.kinds.flat_map do |kind|
          heading = ["#{indent}#{kind} #{list.count(kind)}:"]
          body = list.of(kind).map do |finding|
            text = finding.detail ? "#{finding.subject} — #{finding.detail}" : finding.subject.to_s
            "#{indent}  #{text}"
          end
          more = list.omitted.fetch(kind, 0)
          body << "#{indent}  … and #{more} more" if more.positive?
          heading + body
        end
      end
    end
  end
end
