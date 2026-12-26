# frozen_string_literal: true

# The full entrypoint, not a partial tree: the rail-freshness probe reads
# the ledger through Store, whose require graph (indexer, timeline
# builders, adapters) only loads in nabu.rb's order.
require_relative "../../nabu"

module Nabu
  module Ops
    # The acquisition segment's half of `rake boards:check` (the P169–P171
    # rail-slice omission class: three slates running forgot the rail
    # because nothing machine-checked the duty). Two probes, both LOCAL
    # (boards and the ledger are instance state — a public clone or a lane
    # worktree skips cleanly):
    #
    # 1. SEGMENT PRESENCE — the CURRENT phase plan doc (the highest
    #    .docs/p<N>-plan.md outside old-phases) must carry its alternating
    #    segment (odd N = acquisition, even N = outreach) as a named
    #    section/mention, or an explicit carries-none justification
    #    ("carries no acquisition …" / "carries no outreach …"). A
    #    justified empty is honest; a silent empty flags.
    #
    # 2. RAIL FRESHNESS — every paced-crawl source declaring a per-phase
    #    schedule (found by its `cadence: :per_phase` declaration in
    #    lib/nabu/adapters — the declarations are the roster, never a
    #    remembered list) must have a sync run in the ledger NEWER than
    #    the previous phase's merge date (the second-newest phase row's
    #    merge stamp in the phase register): a source quiet across a whole
    #    phase cycle owes slices and flags. A crawl ledgers a run only when
    #    it loads, so its own activity counts too (given +crawl_activity+:
    #    running now, a crawl card, a logged event or slice). A source
    #    whose Schedule is declared suspended owes nothing (given
    #    +suspensions+), nor one declared parked on the operator's word
    #    (given +parkings+, the same map shape: Ops::RailPlan.parkings).
    #    A source whose read waits on an open run request (given
    #    +open_requests+, slug => the request's name and state:
    #    AcquisitionCheck.open_requests) owes nothing the loop can give:
    #    it is named in a NOTE with the request, never a finding.
    #
    # 3. ROSTER SUSPENSION — given +suspensions+ ({slug => reason or nil},
    #    the code's Schedule declarations: Ops::RailPlan.suspensions), the
    #    rail roster table on the acquisition board (acquisition/plan.md,
    #    the "rail roster" section's table) must agree with them both
    #    ways: a row whose Schedule cell says SUSPENDED needs a declaration
    #    carrying `suspended:`, and a suspended declaration needs a
    #    SUSPENDED row. Either mismatch is a finding; no board file, no
    #    roster section or no suspensions map skips the probe.
    class AcquisitionCheck
      PLAN = /\Ap(\d+)-plan\.md\z/
      MERGED = /\bmerged\b[^\d\n]{0,40}?(\d{4}-\d{2}-\d{2})/i
      PHASE_ROW = /^## P\d+\b/
      TIME_LINE = "**Time"
      PER_PHASE = /cadence:\s*:per_phase/
      JUSTIFIED = { odd: /carries no acquisition/i, even: /carries no outreach/i }.freeze
      SEGMENT = { odd: /acquisition segment/i, even: /outreach segment/i }.freeze
      ACQUISITION_PLAN = File.join("acquisition", "plan.md")
      ROSTER_HEADING = /\A#+ .*rail roster/i
      SUSPENDED = /\bSUSPENDED\b/

      Report = Data.define(:skipped, :findings, :notes) do
        def initialize(skipped:, findings:, notes: []) = super
        def clean? = findings.empty?
      end

      # +crawl_activity+: slug → the Date the source's paced crawl last
      # did anything, nil when never (AcquisitionCheck.crawl_activity). A
      # crawl writes the run ledger only when it loads, so a crawl that has
      # fetched for days without a load is seen through this alone; nil =
      # the ledger only.
      def initialize(boards_dir:, adapters_dir:, ledger_path:, suspensions: nil, parkings: nil, crawl_activity: nil,
                     open_requests: nil)
        @boards_dir = boards_dir
        @open_requests = open_requests || {}
        @adapters_dir = adapters_dir
        @ledger_path = ledger_path
        @suspensions = suspensions
        @parkings = parkings
        @crawl_activity = crawl_activity
      end

      # The crawl-activity reader over what the run roster and the run
      # cards already hold (both read from state files, no scan): a crawl
      # running now (its roster row, or a live crawl card) is active
      # +today+, and so is a complete one (every cone exhausted — it owes
      # nothing); otherwise the newest of its roster row's last event (the
      # log's last stamped line or the last ledgered slice) and its crawl
      # cards' start, heartbeat and finish. +rows+: objects answering slug,
      # state and last_event_at (RunRoster::Row); +cards+: RunCards::Card.
      def self.crawl_activity(rows:, cards:, today: Date.today)
        crawls = cards.select { |card| card.kind == "crawl" }
        lambda do |slug|
          row = rows.find { |each| each.slug == slug }
          mine = crawls.select { |card| card.scope == slug }
          next today if row&.state == "running" || mine.any?(&:live?)
          # A complete crawl has nothing left to fetch: no slice can be owed.
          next today if row&.state == "complete"

          times = [row&.last_event_at, *mine.flat_map { |card| [card.started_at, card.heartbeat_at, card.finished_at] }]
          times.compact.max&.utc&.to_date
        end
      end

      # The open run requests a read may wait on, from the cards the
      # requests register reads (Ops::RunApprovals#all — what `nabu
      # requests` prints): a crawl or load request asked and not answered,
      # or answered and not started, as slug => "NAME (asked DAY)" /
      # "NAME (answered, not started)". A running request is the crawl's
      # own activity, already counted.
      def self.open_requests(cards)
        cards.each_with_object({}) do |card, open|
          next unless %w[crawl load].include?(card.kind)

          case card.state
          when "asked" then open[card.scope] ||= "#{card.name} (asked #{card.asked.day})"
          when "answered" then open[card.scope] ||= "#{card.name} (answered, not started)"
          end
        end
      end

      def run
        return Report.new(skipped: true, findings: []) unless File.directory?(@boards_dir)

        @notes = []
        findings = segment_findings + rail_findings + roster_findings
        Report.new(skipped: false, findings: findings, notes: @notes)
      end

      private

      def segment_findings
        name, number = current_plan
        return [] unless name

        parity = number.odd? ? :odd : :even
        text = File.read(File.join(@boards_dir, name), encoding: Encoding::UTF_8)
        return [] if text.match?(SEGMENT[parity]) || text.match?(JUSTIFIED[parity])

        kind = parity == :odd ? "acquisition" : "outreach"
        ["#{name}: P#{number} is #{parity} but the plan doc names no #{kind} segment " \
         "and no carries-none justification (the segment duties, private-agreements)"]
      end

      def current_plan
        plans = Dir.children(@boards_dir).sort.filter_map do |entry|
          match = entry.match(PLAN)
          [entry, match[1].to_i] if match
        end
        plans.max_by { |(_, number)| number }
      end

      # The previous phase's merge date: the SECOND-newest phase row's merge
      # (the newest may be the phase just closed). ONE date per phase row —
      # the first merge stamp on its Time line, whatever its case or what
      # stands between the word and the date ("MERGED by the owner
      # 2026-12-10", "MERGED 2026-12-11T13:59:30Z") — so a sister merge on
      # the same line, or a merge named in a row's body, never counts as a
      # phase of its own. A row whose pull request is still open has none.
      # Fewer than two dated rows: too young a register to judge, skip.
      def previous_merge_date
        path = File.join(@boards_dir, "phase-register.md")
        return nil unless File.file?(path)

        rows = File.read(path, encoding: Encoding::UTF_8).split(PHASE_ROW).drop(1)
        dates = rows.filter_map do |row|
          time_line = row.lines.find { |line| line.start_with?(TIME_LINE) }
          stamp = time_line&.match(MERGED)
          Date.parse(stamp[1]) if stamp
        end
        dates.sort.reverse[1]
      end

      def rail_slugs
        Dir.glob(File.join(@adapters_dir, "*.rb")).filter_map do |path|
          slug = File.basename(path, ".rb").tr("_", "-")
          next if @suspensions&.fetch(slug, nil) || @parkings&.fetch(slug, nil)

          slug if File.read(path, encoding: Encoding::UTF_8).match?(PER_PHASE)
        end.sort
      end

      def roster_findings
        rows = roster_rows
        return [] if @suspensions.nil? || rows.nil?

        marked = rows.select { |_, suspended| suspended }.keys
        declared = @suspensions.select { |_, reason| reason }.keys
        (marked - declared).map do |slug|
          "rail roster row #{slug} is marked SUSPENDED but its Schedule declaration is not suspended " \
            "(declare suspended: \"<reason>\" in code, or re-mark the row)"
        end + (declared - marked).map do |slug|
          seen = rows.key?(slug) ? "its rail roster row is not marked SUSPENDED" : "it has no rail roster row"
          "#{slug} declares suspended: #{@suspensions[slug].inspect} in code but #{seen}"
        end
      end

      # {slug => marked SUSPENDED?} from the roster section's table, nil
      # when the board or the section is absent.
      def roster_rows
        path = File.join(@boards_dir, ACQUISITION_PLAN)
        return nil unless File.file?(path)

        lines = File.readlines(path, chomp: true, encoding: Encoding::UTF_8)
        start = lines.index { |line| line.match?(ROSTER_HEADING) }
        return nil unless start

        section = lines[(start + 1)..].take_while { |line| !line.match?(/\A#+ /) }
        table = section.drop_while { |line| !line.start_with?("|") }.take_while { |line| line.start_with?("|") }
        return nil if table.size < 2

        cells = ->(line) { line.delete_prefix("|").delete_suffix("|").split("|").map(&:strip) }
        column = cells.call(table.first).index { |cell| cell.match?(/\Aschedule\z/i) }
        table.drop(2).to_h do |line|
          row = cells.call(line)
          slug = row.first.to_s.delete("*`").strip
          [slug, (column ? row[column].to_s : row.drop(1).join(" ")).match?(SUSPENDED)]
        end
      end

      def rail_findings
        cutoff = previous_merge_date
        return [] unless cutoff && File.file?(@ledger_path)

        db = Nabu::Store.connect(@ledger_path, readonly: true)
        begin
          return [] unless db.table_exists?(:runs)

          rail_slugs.filter_map do |slug|
            last = db[:runs].where(source_slug: slug).max(:started_at)
            last_day = [last && Date.parse(last.to_s), @crawl_activity&.call(slug)].compact.max
            next if last_day && last_day >= cutoff

            if (request = @open_requests[slug])
              @notes << "rail source #{slug} waits on run request #{request}, not on a slice"
              next
            end

            seen = last_day ? "last ran #{last_day}" : "has never run"
            "rail source #{slug} #{seen} — before the previous phase's merge (#{cutoff}); " \
              "it owes slices (the per-phase schedule it declares in code)"
          end
        ensure
          db.disconnect
        end
      end
    end
  end
end
