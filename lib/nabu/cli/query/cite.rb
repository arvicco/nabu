# frozen_string_literal: true

require_relative "../../query/cite"
require_relative "../../query/changelog"
require_relative "../../ops/library_state"
require_relative "../../ops/rebuild_entry"
require_relative "../../ops/run_cards"

# Nabu::CLI — `nabu cite` (a passage or document as a citation) and
# `nabu changelog` (a source's recorded syncs). A partial of
# lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "cite URN", "Cite a passage or document: credit, licence, upstream pin, Nabu version, library state"
    long_desc <<~HELP, wrap: false
      Print a citation of one passage or one whole document: its author
      (the document's author facet, when it names one), urn and title,
      the content hash of the text it resolves to and its revision;
      the source's name, its own licence wording and class, and its credit
      line; the upstream address, the pinned upstream revision and the date
      it was retrieved; the Nabu version and the LIBRARY STATE — a short
      identifier of what this library's texts were derived from, with the
      date that state was first recorded. Quote the state with the urn and
      a reader can tell whether their library holds the same text.

      Dates only: no rendering carries a time of day.

      Formats (--format): text (default), bibtex (@misc, with urldate and
      version), csl-json (a one-item CSL-JSON array, type dataset; the
      facts without a CSL field ride "custom").

      A Perseus-family text (perseus-greek, perseus-latin, perseus-anglit,
      perseus-farsilit, first1k-greek, csel) also names the printed edition
      it was keyed from: editors, edition title, place, publisher, year and
      series from its TEI header (else the CTS catalogue's description of
      it, verbatim). With a printed imprint, bibtex is the print's @book
      (@incollection when the edition's title is not the work's: booktitle)
      with editor, edition, volume, series, address, publisher and year,
      and csl-json a book (or chapter, container-title) with editor,
      publisher, publisher-place and issued; the digital source rides the
      note (bibtex) and "source" (csl-json).

      A pin fetched before the ledger dated its pins has no retrieval date:
      the last sync's date stands in and says so.

      Examples:
        nabu cite urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1
        nabu cite urn:cts:greekLit:tlg0012.tlg001.perseus-grc2 --format bibtex
        nabu cite urn:nabu:oshb:gen:1:1 --format csl-json
    HELP
    option :format, type: :string, default: "text", banner: "FORMAT", desc: "text, bibtex or csl-json"
    def cite(urn)
      format = options[:format].to_s
      unless Nabu::Query::CiteFormat::FORMATS.include?(format)
        raise Thor::Error, "cite: --format must be one of #{Nabu::Query::CiteFormat::FORMATS.join(', ')}"
      end

      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "no catalog — run nabu sync or nabu rebuild" unless catalog

      ledger = open_readonly_ledger(config)
      citation = Nabu::Query::Cite.new(catalog: catalog, ledger: ledger).run(urn.strip)
      raise Thor::Error, "urn not found: #{urn} (cite takes a passage or document urn)" if citation.nil?

      $stdout.write(Nabu::Query::CiteFormat.render(citation, format))
    ensure
      catalog&.disconnect
      ledger&.disconnect
    end

    desc "changelog [SOURCE]", "A source's recorded syncs from the ledger: counts per sync and what the last one found"
    long_desc <<~HELP, wrap: false
      List the syncs the history ledger recorded for SOURCE, newest first:
      the date, then how many documents/passages each sync added, revised
      and withdrawn. Only successful syncs are listed. A rebuild's replay
      re-reads the whole source into a fresh catalog and is not a change:
      it is listed as "rebuild replay" with how many it re-read and how
      many it quarantined, and its findings stand under it like a sync's.
      A sync that changed nothing is listed with zero counts. When the newest attempt did not succeed (a fetch that
      failed, a breaker that aborted), a line above the list says so with
      its reason.

      Under the newest sync stand its FINDINGS, failures first: each file
      that quarantined with its error, each document withdrawn with its
      reason, each collision, and each stage held or deferred with its
      reason. At most 100 are kept per kind and run; the rest are counted
      ("… and N more"). Findings are recorded from the sync that brings
      this feature on; older syncs have none.

      --last N prints the findings under the newest N syncs; --run ID
      prints one recorded sync (any status) with its findings. A failed
      sync records no findings: under it stand the class of the error
      that ended it and the run log that holds it (read from the run
      card that ran it; a sync typed at a terminal printed its error
      there, and the line says so).

      --batch (no SOURCE) reads the newest batch of syncs — the sources a
      `sync --all` ran in one process — every source with its counts and
      its findings, failures first.

      Examples:
        nabu changelog perseus-greek
        nabu changelog perseus-greek --limit 5
        nabu changelog perseus-latin --last 3
        nabu changelog --run 4211
        nabu changelog --batch
    HELP
    option :limit, type: :numeric, default: 50, desc: "How many syncs to list (newest first)"
    option :last, type: :numeric, default: 1, desc: "Print the findings under the newest N syncs (0: none)"
    option :run, type: :numeric, desc: "Print one recorded sync by its ledger id, with its findings"
    option :batch, type: :boolean, default: false,
                   desc: "The newest sync batch (one sync --all): every source, failures first"
    def changelog(slug = nil)
      config = Nabu::Config.load
      ledger = open_readonly_ledger(config)
      cards = -> { Nabu::Ops::RunCards.new(dir: Nabu::Ops::RunCards.dir(config.local_dir)).all }
      log = Nabu::Query::Changelog.new(ledger, cards: cards)
      return changelog_batch(log) if options[:batch]
      return changelog_run(log, slug, options[:run]) if options[:run]
      raise Thor::Error, "changelog: name a SOURCE, or pass --batch or --run ID" if slug.nil?

      changelog_source(log, slug)
    ensure
      ledger&.disconnect
    end

    no_commands do
      def open_readonly_ledger(config)
        return nil unless File.exist?(config.history_path)

        Nabu::Store.connect(config.history_path, readonly: true)
      end

      def changelog_source(log, slug)
        runs = log.succeeded(slug)
        raise Thor::Error, "no recorded syncs for #{slug}" if runs.empty?

        shown = runs.first([options[:limit].to_i, 1].max)
        more = shown.size < runs.size ? ", showing #{shown.size}" : ""
        say "#{slug} — #{changelog_tally(log, runs)} (newest first; dates only#{more})"
        latest = log.latest(slug)
        say "  latest attempt: #{log.failure_line(latest)}" if latest && latest[:status] != "succeeded"
        with_findings = [options[:last].to_i, 0].max
        shown.each_with_index do |run, index|
          say "  #{log.counts_line(run)}"
          log.finding_lines(run, indent: "    ").each { |line| say line } if index < with_findings
        end
      end

      # "3 recorded syncs, 1 rebuild replay" — the replays named only when
      # there are some.
      def changelog_tally(log, runs)
        replays = runs.count { |run| log.replay?(run) }
        syncs = runs.size - replays
        tally = "#{syncs} recorded #{syncs == 1 ? 'sync' : 'syncs'}"
        return tally if replays.zero?

        "#{tally}, #{replays} rebuild #{replays == 1 ? 'replay' : 'replays'}"
      end

      def changelog_run(log, slug, id)
        run = log.run(id)
        raise Thor::Error, "no recorded sync with id #{id}" if run.nil?
        raise Thor::Error, "sync #{id} is of #{run[:source_slug]}, not #{slug}" if slug && run[:source_slug] != slug

        noun = log.replay?(run) ? "rebuild replay" : "sync"
        say "#{run[:source_slug]} — #{noun} #{run[:id]} (#{run[:status]}; dates only)"
        say "  #{run[:status] == 'succeeded' ? log.counts_line(run) : log.failure_line(run)}"
        log.finding_lines(run, indent: "    ").each { |line| say line }
      end

      def changelog_batch(log)
        rows = log.batch
        raise Thor::Error, "no recorded sync batch (no sync row carries its process id)" if rows.empty?

        failed = rows.count { |row| row[:status] != "succeeded" }
        say "sync batch of #{log.date(rows.map { |row| row[:started_at] }.min)} — #{rows.size} source(s), " \
            "#{failed} not succeeded (failures first; dates only)"
        rows.each do |row|
          state = row[:status] == "succeeded" ? log.counts_line(row) : log.failure_line(row)
          say "  #{row[:source_slug]}  #{state}"
          log.finding_lines(row, indent: "    ").each { |line| say line }
        end
      end

      # The library state, recorded at the end of a rebuild (either
      # flavor): one ledger row when the state moved, and one line saying
      # which state the library is now in.
      def record_library_state(config, trigger:)
        state = Nabu::Ops::RebuildEntry.record_state!(config: config, trigger: trigger)
        say "library state #{state.label}" if state
      end
    end
  end
end
