# frozen_string_literal: true

require "time"
require_relative "query/status_batch"

module Nabu
  # Renders `nabu status`. The DEFAULT is the COMPACT v2 (P40-s, owner-designed):
  # one dense row per registered row, GROUPED BY KIND (modules → shelves →
  # sources). Each row is
  #
  #     slug   col2   [MARK]   holdings   MM-DD HH:MM   +A ~U -W !E
  #
  # where col2 FUSES kind + the wired marker + cadence (`module` | `shelf` |
  # bare `a`/`m`/`f` for a WIRED source | `unwired(a)`/`unwired(m)`/
  # `unwired(f)` when the adapter awaits its first-sync verification — the
  # word "source" never prints); the liveness cell is SILENT
  # when healthy/implied and prints a MARK only for exceptions (`OLD(Nd)`,
  # `DOWN`, `?REPROBE`, `UNPROBED`); holdings is one fused, humanized,
  # right-aligned column (`1.4K/395K` docs/passages, a single humanized number
  # for entry-/shelf-shaped rows, `—` never-synced, nothing for modules); the
  # stamp drops the clock past 24h and the year in the current year; and the
  # delta zero-suppresses (nothing when all four are zero).
  #
  # The DETAIL lives behind `nabu status <source>` (a full labeled block, incl.
  # healthy liveness, exact thousands-separated counts, license class, errors)
  # and `nabu status --long` (the same extended detail as a labeled table for
  # every row). Pure string building over the registry plus (optionally) the
  # catalog db and the history ledger, so it is unit-testable without the CLI.
  module StatusReport
    module_function

    # An upstream-probe cache older than this reads as `?REPROBE` (v2) /
    # `stale` (detail): whatever the cached "ok" said, it is too old to base a
    # sync decision on. Two weeks tracks the weekly maintenance cadence
    # (docs/ops.md §1). A cached BEHIND stays loud regardless (an alarm does
    # not go stale), and an already-indeterminate verdict keeps its age.
    STALE_AFTER_DAYS = 14

    # The kind groups, in the owner's render order (P39-0).
    GROUP_ORDER = %w[module shelf source].freeze

    # A source's cadence letter (P39-0/P40-s): a=auto, m=manual, f=frozen.
    CADENCE_LETTER = { "auto" => "a", "manual" => "m", "frozen" => "f" }.freeze

    # The cadence spelled out for the detail views.
    CADENCE_WORD = { "auto" => "auto", "manual" => "manual", "frozen" => "frozen" }.freeze

    # Pre-computed COMPACT column widths (global, so alignment is stable across
    # groups) plus the per-slug mark/holdings maps and the db/ledger handles.
    Layout = Data.define(:slug_w, :col2_w, :tier_w, :mark_w, :holdings_w, :marks, :holdings, :db, :ledger, :batch)
    private_constant :Layout

    # Pre-computed LONG-table column widths + per-slug label/count/license maps.
    LongLayout = Data.define(:slug_w, :enable_w, :kind_w, :up_w, :counts_w, :license_w,
                             :labels, :counts, :licenses, :db, :ledger, :batch)
    private_constant :LongLayout

    # `nabu status` (COMPACT v2 default) / `nabu status --long` (labeled detail
    # table). Rows are GROUPED BY KIND (modules → shelves → sources) with global
    # column widths so alignment holds across the groups.
    #
    # +canonical_dir+ (module rows): where a kind: module's seam census is
    # read from (Nabu::ModuleCensus); nil = no census, the pin fallback.
    def render(registry:, db:, ledger:, long: false, canonical_dir: nil)
      return "No sources registered." if registry.empty?
      return render_long(registry: registry, db: db, ledger: ledger, canonical_dir: canonical_dir) if long

      layout = layout_for(registry, db, ledger)
      grouped_entries(registry).map { |entry| render_entry(entry, layout) }.join("\n")
    end

    # `status --axis` (P35-1): the SAME compact rows as #render, grouped under
    # the research axes (config/axes.yml) instead of by kind. +axes+ is the
    # pre-resolved, ordered Axis list; +tag_note+ the once-stated tag-semantics
    # line. Column widths are global across every source, so alignment holds.
    def render_grouped(registry:, db:, ledger:, axes:, tag_note:)
      return "No sources registered." if registry.empty?

      layout = layout_for(registry, db, ledger)
      lines = [tag_note]
      axes.each do |axis|
        lines << ""
        lines << "#{axis.name} — #{axis.persona}"
        members = registry.each_source.select { |entry| registry.axis_or_set_member?(axis.name, entry.slug) }
        if members.empty?
          lines << "  (no sources on this axis)"
        else
          members.each { |entry| lines << "  #{render_entry(entry, layout)}" }
        end
      end
      lines.join("\n")
    end

    # `nabu status <source>`: the full labeled detail block for ONE row — kind,
    # wired, cadence spelled out, liveness INCLUDING healthy states, exact
    # thousands-separated counts, license class, full timestamp, full delta,
    # last-run status. Returns nil for an unregistered slug (the CLI owns the
    # not-found error, mirroring `list SOURCE`).
    def render_source(registry:, db:, ledger:, slug:, canonical_dir: nil)
      entry = registry[slug]
      return nil if entry.nil?

      source = db && Store::Source.first(slug: slug)
      lines = ["#{slug}  (#{entry_name(entry)})"]
      lines << detail_line("kind", entry.kind)
      # P45-r2: the desks this row serves, registry order. A row without
      # axes (only possible while no axis definitions exist) renders no
      # line — honest absence over a blank.
      lines << detail_line("axes", entry.axes.join(", ")) unless entry.axes.empty?
      # The dependency picture (P77-r3): what this row functionally needs,
      # and what needs it — both absent when the chain doesn't touch it.
      lines << detail_line("requires", entry.requires.join(", ")) unless entry.requires.empty?
      dependents = registry.required_by(slug)
      lines << detail_line("needed by", dependents.join(", ")) unless dependents.empty?
      lines << detail_line("wired", wired_word(entry))
      lines << detail_line("cadence", cadence_word(entry))
      lines << detail_line("liveness", liveness_detail(entry, db, ledger))
      lines << detail_line("holds", module_summary(entry, source, canonical_dir)) if entry.feature_module? && db
      count_pairs(entry, source).each { |label, value| lines << detail_line(label, group_thousands(value)) }
      lines << detail_line("license", license_class(entry, source))
      lines << detail_line("tier", "#{entry.tier} — #{SourceRegistry::TIER_LABELS.fetch(entry.tier)}") if entry.source?
      if entry.text_quality
        lines << detail_line("text", "#{entry.text_quality} — #{TextQuality.label(entry.text_quality)}")
      end
      lines << detail_line("last sync", last_run_detail(slug, ledger))
      lines << detail_line("status", run_status_word(slug, ledger))
      lines.join("\n")
    end

    # Entries reordered into the kind groups (modules, shelves, sources); each
    # group keeps registration order within it.
    def grouped_entries(registry)
      entries = registry.each_source.to_a
      GROUP_ORDER.flat_map { |kind| entries.select { |entry| entry.kind == kind } }
    end

    # -- COMPACT v2 --------------------------------------------------------------

    def layout_for(registry, db, ledger)
      entries = registry.each_source.to_a
      cache = probe_cache(ledger)
      marks = {}
      holdings = {}
      # The table's per-row reads, made once (Query::StatusBatch).
      batch = Query::StatusBatch.read(db: db, ledger: ledger) if db
      if db
        entries.each do |entry|
          code, age = upstream_verdict(entry, cache[entry.slug], ledger, batch: batch)
          marks[entry.slug] = liveness_mark(code, age) || ""
          holdings[entry.slug] = holdings_compact(entry, batch.sources[entry.slug], batch: batch)
        end
      end
      Layout.new(
        slug_w: entries.map { |entry| entry.slug.length }.max,
        col2_w: entries.map { |entry| col2(entry, ledger).length }.max,
        # The tier column shows only while a shown row is print (the
        # zero-signal rule: an all-core table reads as it always did).
        tier_w: entries.any?(&:print_tier?) ? "print".length : 0,
        mark_w: marks.values.map(&:length).max || 0,
        holdings_w: holdings.values.map(&:length).max || 0,
        marks: marks, holdings: holdings, db: db, ledger: ledger, batch: batch
      )
    end

    def render_entry(entry, layout)
      head = "#{entry.slug.ljust(layout.slug_w)}  #{col2(entry, layout.ledger).ljust(layout.col2_w)}"
      return "#{head}  no database (run nabu sync)" if layout.db.nil?

      cells = [head]
      cells << (entry.print_tier? ? "print" : "").ljust(layout.tier_w) if layout.tier_w.positive?
      cells << layout.marks[entry.slug].ljust(layout.mark_w) if layout.mark_w.positive?
      cells << layout.holdings[entry.slug].rjust(layout.holdings_w) if layout.holdings_w.positive?
      cells << last_run_compact(entry.slug, layout.ledger, batch: layout.batch)
      cells.join("  ")
    end

    # col2 (P40-s, renamed P44-r4): kind fused with the wired marker +
    # cadence. A shelf reads `shelf`, a module `module` (wiring + cadence are
    # moot). A SOURCE reads a BARE cadence letter when wired (the unmarked
    # default) or `unwired(letter)` while the adapter awaits its first-sync
    # verification — the word "source" never prints. NOT the enable/disable
    # profile state (that governs visibility, not this column).
    def col2(entry, ledger)
      return entry.kind unless entry.source?
      # A grant-gated private source: `granted` once its grant is acknowledged
      # on this box (P44-i2 — it IS available here; "blocked" on a source the
      # owner enabled and syncs was a contradiction, owner report 2026-07-24),
      # `blocked` while unacknowledged (the P44-r3b --all reveal — existence
      # discoverable, availability not claimed).
      return grant_acknowledged?(entry, ledger) ? "granted" : "blocked" if entry.blocked?

      letter = CADENCE_LETTER.fetch(entry.sync_policy, "?")
      entry.wired ? letter : "unwired(#{letter})"
    end

    # Is this source's fetch grant acknowledged on THIS box (the P42-r1 ledger
    # record)? Drives blocked → granted in both status tables.
    def grant_acknowledged?(entry, ledger)
      return false if ledger.nil?

      GrantGate.new(ledger: ledger).acknowledged?(entry.slug)
    end

    # The COMPACT liveness MARK, or nil when the row is SILENT (healthy or
    # structurally implied). The exception vocabulary, mapped from every real
    # verdict code (P40-s):
    #   :module :local :frozen :ok        → nil (silent)
    #   :behind                           → OLD(Nd)   (upstream moved past our pin)
    #   :stale :reprobe                   → ?REPROBE  (a verdict too old/answered to trust)
    #   :indeterminate                    → DOWN      (probed, no usable verdict)
    #   :unprobed :unprobed_synced        → UNPROBED  (a live upstream never probed)
    def liveness_mark(code, age)
      case code
      when :module, :local, :frozen, :ok then nil
      when :behind then "OLD(#{age}d)"
      when :stale, :reprobe then "?REPROBE"
      when :indeterminate then "DOWN"
      when :unprobed, :unprobed_synced then "UNPROBED"
      end
    end

    # The fused, humanized, right-aligned holdings cell (P40-s). A corpus reads
    # `docs/passages`; an entry-/shelf-shaped row a single humanized number;
    # a never-loaded row of ANY content kind `—`; a module nothing. The
    # shelf kinds (language/notes/source) count a catalog-wide table, so
    # without this row's own sources row a fresh catalog would print their
    # zero as if the shelf held nothing — absence must read as absence.
    def holdings_compact(entry, source, batch: nil)
      return "" if entry.feature_module?
      return "—" if source.nil?

      case content_kind(entry)
      when :dictionary then humanize(dictionary_entry_count(source, batch: batch))
      when :language then humanize(language_record_count)
      when :notes then humanize(urn_note_count)
      when :source then humanize(source_record_count)
      else
        counts = corpus_counts(source, batch: batch)
        "#{humanize(counts.fetch(:docs))}/#{humanize(counts.fetch(:passages))}"
      end
    end

    # Humanize a count (P40-s, the owner's approved rule): under 1000 verbatim;
    # otherwise K/M with ONE decimal ONLY when the leading digit is single
    # (1.4K, 16K, 3.0M). Rounding is half-up in integer tenths (no float drift);
    # a value that rounds up to ten units drops the decimal (9950 → 10K), and a
    # sub-1M value that rounds to 1000K stays K-tier (999949 → 1000K).
    def humanize(count)
      return count.to_s if count < 1000

      div, suffix = count >= 1_000_000 ? [1_000_000, "M"] : [1_000, "K"]
      tenths = ((count * 10) + (div / 2)) / div # nearest tenth-of-a-unit, integer math
      if tenths < 100 # under ten units → single leading digit → one decimal
        "#{tenths / 10}.#{tenths % 10}#{suffix}"
      else
        "#{(tenths + 5) / 10}#{suffix}" # ten+ units → whole number
      end
    end

    # The bare compact stamp + zero-suppressed delta (P40-s). A non-succeeded
    # run keeps its status word INLINE so errors show on the row.
    def last_run_compact(slug, ledger, batch: nil)
      return "no run history" if ledger.nil?

      run = latest_run(slug, batch)
      return "never" if run.nil?

      parts = [timestamp(run.finished_at || run.started_at)]
      delta = delta_compact(run)
      parts << delta unless delta.empty?
      parts << run.status unless run.status == "succeeded"
      parts.join(" ")
    end

    # `MM-DD HH:MM`, always — one column, one format (P46-r5; the P40-s
    # drop-the-clock-after-24h compaction made fresh and old rows speak two
    # registers, and the mix read as a defect). The year is prefixed only
    # when it is not the current year.
    def timestamp(at)
      time = at.is_a?(Time) ? at : Time.parse(at.to_s)
      stamp = time.strftime("%m-%d %H:%M")
      time.year == Time.now.year ? stamp : "#{time.year}-#{stamp}"
    end

    # Zero-suppressed delta: only the non-zero components (`+1418 !27`); the
    # empty string when all four are zero (the caller prints nothing).
    def delta_compact(run)
      parts = []
      parts << "+#{run.added}" if run.added.nonzero?
      parts << "~#{run.updated}" if run.updated.nonzero?
      parts << "-#{run.withdrawn_count}" if run.withdrawn_count.nonzero?
      parts << "!#{run.errored}" if run.errored.nonzero?
      parts.join(" ")
    end

    # -- LONG detail table -------------------------------------------------------

    # `nabu status --long`: the extended detail for EVERY row as a labeled
    # table (enablement spelled with cadence, kind, the verbose up= label incl.
    # healthy states, exact thousands-separated labeled counts, license class,
    # and the full stamp + full delta with zeros + status). Grouped by kind.
    def render_long(registry:, db:, ledger:, canonical_dir: nil)
      layout = long_layout_for(registry, db, ledger, canonical_dir)
      grouped_entries(registry).map { |entry| render_entry_long(entry, layout) }.join("\n")
    end

    def long_layout_for(registry, db, ledger, canonical_dir = nil)
      entries = registry.each_source.to_a
      cache = probe_cache(ledger)
      labels = {}
      counts = {}
      licenses = {}
      batch = Query::StatusBatch.read(db: db, ledger: ledger) if db
      if db
        entries.each do |entry|
          source = batch.sources[entry.slug]
          code, age = upstream_verdict(entry, cache[entry.slug], ledger, batch: batch)
          labels[entry.slug] = "up=#{upstream_label(code, age)}"
          counts[entry.slug] =
            if entry.feature_module? then module_summary(entry, source, canonical_dir)
            else counts_long(entry, source, batch: batch)
            end
          licenses[entry.slug] = license_class(entry, source)
        end
      end
      LongLayout.new(
        slug_w: entries.map { |entry| entry.slug.length }.max,
        enable_w: entries.map { |entry| enablement(entry, ledger).length }.max,
        kind_w: entries.map { |entry| entry.kind.length }.max,
        up_w: labels.values.map(&:length).max || 0,
        counts_w: counts.values.map(&:length).max || 0,
        license_w: licenses.values.map(&:length).max || 0,
        labels: labels, counts: counts, licenses: licenses, db: db, ledger: ledger, batch: batch
      )
    end

    def render_entry_long(entry, layout)
      head = "#{entry.slug.ljust(layout.slug_w)}  #{enablement(entry, layout.ledger).ljust(layout.enable_w)}  " \
             "#{entry.kind.ljust(layout.kind_w)}"
      return "#{head}  no database (run nabu sync)" if layout.db.nil?

      cells = [head, layout.labels[entry.slug].ljust(layout.up_w)]
      cells << layout.counts[entry.slug].ljust(layout.counts_w) if layout.counts_w.positive?
      cells << layout.licenses[entry.slug].ljust(layout.license_w) if layout.license_w.positive?
      cells << last_run_long(entry.slug, layout.ledger, batch: layout.batch)
      cells.join("  ")
    end

    # col2 for the LONG table (P39-0, renamed P44-r4): the wired marker fused
    # with cadence — a source reads wired(a)/unwired(m)/…; a shelf or module
    # reads "-" (wiring is moot).
    # Grant-gated: granted(letter) once acknowledged on this box (P44-i2),
    # else the P44-r3b --all reveal.
    def enablement(entry, ledger)
      return "-" unless entry.source?

      if entry.blocked?
        return "granted(#{CADENCE_LETTER.fetch(entry.sync_policy, '?')})" if grant_acknowledged?(entry, ledger)

        return "blocked · grant required"
      end

      "#{entry.wired ? 'wired' : 'unwired'}(#{CADENCE_LETTER.fetch(entry.sync_policy, '?')})"
    end

    # The labeled, thousands-separated counts string for the long table (a
    # module's cell is its module_summary instead — it mints no catalog rows).
    def counts_long(entry, source, batch: nil)
      count_pairs(entry, source, batch: batch).map { |label, value| "#{label}=#{group_thousands(value)}" }.join(" ")
    end

    # The full stamp + full delta (all four components, zeros included) + a
    # non-succeeded status word, for the long table.
    # A kind: module's one-cell descriptor (detail + long views): its seam
    # census read from canonical/<slug> when the seam has one, else the pin
    # the catalog holds it at (Nabu::ModuleCensus.summary) — never "empty".
    def module_summary(entry, source, canonical_dir)
      klass = begin
        entry.adapter_class
      rescue Nabu::Error
        nil
      end
      ModuleCensus.descriptor(klass, slug: entry.slug, canonical_dir: canonical_dir,
                                     pin: source&.last_sync_sha)
    end

    def last_run_long(slug, ledger, batch: nil)
      return "no run history" if ledger.nil?

      run = latest_run(slug, batch)
      return "never synced" if run.nil?

      at = (run.finished_at || run.started_at).strftime("%Y-%m-%d %H:%M")
      delta = "(+#{run.added} ~#{run.updated} -#{run.withdrawn_count} !#{run.errored})"
      run.status == "succeeded" ? "#{at} #{delta}" : "#{at} #{delta} #{run.status}"
    end

    # -- detail block (status <source>) ------------------------------------------

    def entry_name(entry)
      entry.manifest.name
    rescue Nabu::Error
      entry.slug
    end

    def detail_line(label, value)
      "  #{"#{label}:".ljust(11)}#{value}"
    end

    def wired_word(entry)
      return "n/a (#{entry.kind})" unless entry.source?

      entry.wired ? "yes" : "no"
    end

    def cadence_word(entry)
      return "local (no upstream)" if entry.shelf?
      return "n/a (module)" if entry.feature_module?

      CADENCE_WORD.fetch(entry.sync_policy, entry.sync_policy)
    end

    # The detail liveness cell: the verbose up= label INCLUDING healthy states.
    def liveness_detail(entry, db, ledger)
      return "no database (run nabu sync)" if db.nil?

      code, age = upstream_verdict(entry, probe_cache(ledger)[entry.slug], ledger)
      "up=#{upstream_label(code, age)}"
    end

    def last_run_detail(slug, ledger)
      return "no run history" if ledger.nil?

      run = Store::Run.where(source_slug: slug).order(Sequel.desc(:id)).first
      return "never synced" if run.nil?

      at = (run.finished_at || run.started_at).strftime("%Y-%m-%d %H:%M")
      "#{at}  (+#{run.added} ~#{run.updated} -#{run.withdrawn_count} !#{run.errored})"
    end

    def run_status_word(slug, ledger)
      return "no run history" if ledger.nil?

      run = Store::Run.where(source_slug: slug).order(Sequel.desc(:id)).first
      run ? run.status : "never synced"
    end

    # -- the upstream verdict (shared by compact marks + detail labels) ---------

    # The upstream freshness verdict as [code, age_or_nil]. Structural verdicts
    # come from KIND/policy (no probe); the live ones from the ledger's probe
    # cache — never a live probe. Codes:
    #   :module :local :frozen         structural (silent in compact)
    #   :ok :stale :behind             a CURRENT/BEHIND probe (age = probe age)
    #   :reprobe                       BEHIND but synced since (verdict answered)
    #   :indeterminate                 probed, drift not computable (age = probe age)
    #   :unprobed_synced               never probed but a last successful sync (age)
    #   :unprobed                      never probed AND never synced
    def upstream_verdict(entry, probe, ledger, batch: nil)
      return [:module, nil] if entry.feature_module?
      return [:local, nil] if entry.shelf?
      return [:frozen, nil] if entry.sync_policy == "frozen"
      return unprobed_verdict(entry, ledger, batch: batch) if probe.nil?

      age = age_days(probe.checked_at)
      case probe.drift
      when "behind"
        synced_since?(entry.slug, probe.checked_at, ledger, batch: batch) ? [:reprobe, nil] : [:behind, age]
      when "current"
        age > STALE_AFTER_DAYS ? [:stale, age] : [:ok, age]
      else
        [:indeterminate, age]
      end
    end

    def unprobed_verdict(entry, ledger, batch: nil)
      age = last_contact_age(entry.slug, ledger, batch: batch)
      age ? [:unprobed_synced, age] : [:unprobed, nil]
    end

    # The verbose up= label (detail + long views): the P39-0 vocabulary, so the
    # detail views keep the healthy verdicts the compact view falls silent on.
    def upstream_label(code, age)
      case code
      when :module then "module"
      when :local then "local"
      when :frozen then "frozen"
      when :ok then "ok(#{age}d)"
      when :stale then "stale(#{age}d)"
      when :behind then "BEHIND(#{age}d)"
      when :reprobe then "?(re-probe)"
      when :indeterminate, :unprobed_synced then "?(#{age}d)"
      when :unprobed then "?(unprobed)"
      end
    end

    # The age of the last successful sync (its last contact with upstream).
    # Runs live in the ledger (P7-1), so this must not touch Store::Run when
    # there is no ledger: no ledger means no known contact.
    def last_contact_age(slug, ledger, batch: nil)
      return nil if ledger.nil?

      run = if batch&.latest_ok_runs then batch.latest_ok_runs[slug]
            else Store::Run.where(source_slug: slug, status: %w[succeeded ok]).order(Sequel.desc(:id)).first
            end
      run && age_days(run.finished_at || run.started_at)
    end

    # True when the source has a SUCCEEDED run newer than the probe.
    def synced_since?(slug, checked_at, ledger, batch: nil)
      return false unless ledger&.table_exists?(:runs)

      probe_time = checked_at.is_a?(Time) ? checked_at : Time.parse(checked_at.to_s)
      last_ok = if batch&.latest_ok_runs then batch.latest_ok_runs[slug]&.finished_at
                else
                  ledger[:runs].where(source_slug: slug, status: %w[ok succeeded])
                               .order(Sequel.desc(:id)).get(:finished_at)
                end
      return false unless last_ok

      (last_ok.is_a?(Time) ? last_ok : Time.parse(last_ok.to_s)) > probe_time
    end

    def age_days(checked_at)
      time = checked_at.is_a?(Time) ? checked_at : Time.parse(checked_at.to_s)
      [((Time.now - time) / 86_400).floor, 0].max
    end

    # { slug => Store::Probe } from the ledger. Empty when there is no ledger
    # or the ledger predates the source_probes table.
    def probe_cache(ledger)
      return {} unless ledger&.table_exists?(:source_probes)

      Store::Probe.all.to_h { |probe| [probe.source_slug, probe] }
    end

    # -- counts (shared shape for compact/long/detail) --------------------------

    # The ordered [label, exact_count] pairs for this row, shaped by the
    # source's content_kind (P11-10). Empty for a module. A passage source
    # keeps the docs/passages pair, plus retired when non-zero (P5-2).
    def count_pairs(entry, source, batch: nil)
      return [] if entry.feature_module?

      case content_kind(entry)
      when :dictionary
        return [["entries", 0]] if source.nil?

        [["dicts", dictionary_count(source, batch: batch)],
         ["entries", dictionary_entry_count(source, batch: batch)]]
      when :language then [["records", language_record_count]]
      when :notes then [["notes", urn_note_count]]
      when :source then [["records", source_record_count]]
      else passage_pairs(source, batch: batch)
      end
    end

    def passage_pairs(source, batch: nil)
      return [["docs", 0], ["pass", 0]] if source.nil?

      counts = corpus_counts(source, batch: batch)
      pairs = [["docs", counts.fetch(:docs)], ["pass", counts.fetch(:passages)]]
      pairs << ["retired", counts.fetch(:retired)] if counts.fetch(:retired).positive?
      # A dictionary lane (dcs-shaped): the dicts/entries pair rides beside
      # docs/pass; a source holding no dictionary is unchanged.
      dicts = dictionary_count(source, batch: batch)
      pairs.push(["dicts", dicts], ["entries", dictionary_entry_count(source, batch: batch)]) if dicts.positive?
      pairs
    end

    # P42-0: a passage source's holdings come from the source_stats derived
    # table (maintained at write time — the doctrine: read time is for
    # probes), never from a per-invocation aggregate over 60M+ passages. A
    # catalog predating migration 019 falls back to the live aggregates with
    # identical semantics.
    def corpus_counts(source, batch: nil)
      db = Store::Source.db
      if batch&.stats || (batch.nil? && Store::SourceStats.available?(db))
        stats = batch ? batch.stats_row(source.id) : Store::SourceStats.fetch(db, source.id)
        { docs: stats.fetch(:live_documents), passages: stats.fetch(:live_passages),
          retired: stats.fetch(:retired_documents) }
      else
        live = Store::Document.where(source_id: source.id, withdrawn: false)
        { docs: live.count, passages: passage_count(source.id),
          retired: live.where(retired_upstream: true).count }
      end
    end

    def content_kind(entry)
      entry.adapter_class.content_kind
    rescue Nabu::Error
      :passages
    end

    def license_class(entry, source)
      return source.license_class if source&.license_class

      entry.manifest.license_class
    rescue Nabu::Error
      "?"
    end

    # Thousands-separated integer for the labeled views (12000090 → 12,000,090).
    def group_thousands(count)
      count.to_s.reverse.gsub(/(\d{3})(?=\d)/, '\\1,').reverse
    end

    # Derived rows in language_records (the local-language shelf is their only
    # writer). A catalog predating migration 014 reads 0, honestly.
    def language_record_count
      db = Store::LanguageRecord.db
      return 0 unless db&.table_exists?(:language_records)

      Store::LanguageRecord.count
    end

    def urn_note_count
      db = Store::UrnNote.db
      return 0 unless db&.table_exists?(:urn_notes)

      Store::UrnNote.count
    end

    def source_record_count
      db = Store::SourceRecord.db
      return 0 unless db&.table_exists?(:source_records)

      Store::SourceRecord.count
    end

    # The precompiled dictionary_stats rows (refreshed by every
    # dictionary-bearing sync and both rebuild flavors). The P42-0 decision
    # to count live dated from ~1.3M entries; at 7.2M the live counts walked
    # every entry row (withdrawn is not in the index) and cost the bare
    # table ~11 s. A source whose rows were never derived still counts live.
    def dictionary_entry_count(source, batch: nil)
      return 0 if source.nil?

      stats = if batch then batch.dictionary_entries&.[](source.id)
              else Store::DictionaryStats.source_entries(Store::Dictionary.db, source.id)
              end
      return stats if stats

      dictionaries = Store::Dictionary.where(source_id: source.id).select(:id)
      Store::DictionaryEntry.where(dictionary_id: dictionaries, withdrawn: false).count
    end

    # The library's holdings in words, under the bare table: documents,
    # passages, dictionary entries, sources — summed from the precompiled
    # aggregates only (source_stats, dictionary_stats; never a scan). nil
    # without a catalog or on one predating source_stats.
    def totals_line(db)
      return nil unless Store::SourceStats.available?(db)

      totals = Store::SourceStats.rollup(db)
      parts = [counted(totals.fetch(:live_documents), "document"),
               counted(totals.fetch(:live_passages), "passage")]
      if db.table_exists?(:dictionary_stats)
        parts << counted(Store::DictionaryStats.entries_by_source(db).values.sum, "dictionary entry",
                         "dictionary entries")
      end
      parts << counted(db[:sources].count, "source")
      "library: #{parts.join(' · ')}"
    end

    def counted(count, singular, plural = "#{singular}s")
      "#{group_thousands(count)} #{count == 1 ? singular : plural}"
    end

    def dictionary_count(source, batch: nil)
      return batch.dictionaries.fetch(source.id, 0) if batch&.dictionaries

      Store::Dictionary.where(source_id: source.id).count
    end

    # The latest run of +slug+ (the batch's when it read the runs).
    def latest_run(slug, batch)
      return batch.latest_runs[slug] if batch&.latest_runs

      Store::Run.where(source_slug: slug).order(Sequel.desc(:id)).first
    end

    # The pre-019 fallback for #corpus_counts (and nothing else).
    def passage_count(source_id)
      live_documents = Store::Document.where(source_id: source_id, withdrawn: false).select(:id)
      Store::Passage.where(withdrawn: false).where(document_id: live_documents).count
    end
  end
end
