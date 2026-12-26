# frozen_string_literal: true

require_relative "../../query/cite"
require_relative "../../ops/library_state"
require_relative "../../ops/rebuild_entry"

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

    desc "changelog SOURCE", "A source's recorded syncs from the ledger: added/revised/withdrawn per sync"
    long_desc <<~HELP, wrap: false
      List the syncs the history ledger recorded for SOURCE, newest first:
      the date, then how many documents/passages each sync added, revised
      and withdrawn. Only successful syncs are listed; a rebuild's replay
      re-adds the whole source into a fresh catalog and is not a change,
      so replays are left out. A sync that changed nothing is listed with
      zero counts.

      Example:
        nabu changelog perseus-greek
        nabu changelog perseus-greek --limit 5
    HELP
    option :limit, type: :numeric, default: 50, desc: "How many syncs to list (newest first)"
    def changelog(slug)
      config = Nabu::Config.load
      ledger = open_readonly_ledger(config)
      runs = ledger ? changelog_runs(ledger, slug) : []
      raise Thor::Error, "no recorded syncs for #{slug}" if runs.empty?

      shown = runs.first([options[:limit].to_i, 1].max)
      noun = runs.size == 1 ? "sync" : "syncs"
      more = shown.size < runs.size ? ", showing #{shown.size}" : ""
      say "#{slug} — #{runs.size} recorded #{noun} (newest first; dates only#{more})"
      shown.each do |run|
        say "  #{run_date(run[:finished_at])}  +#{run[:added]} added  ~#{run[:updated]} revised  " \
            "-#{run[:withdrawn_count]} withdrawn"
      end
    ensure
      ledger&.disconnect
    end

    no_commands do
      def open_readonly_ledger(config)
        return nil unless File.exist?(config.history_path)

        Nabu::Store.connect(config.history_path, readonly: true)
      end

      def changelog_runs(ledger, slug)
        return [] unless ledger.table_exists?(:runs)

        ledger[:runs].where(source_slug: slug, kind: "sync", status: "succeeded").exclude(finished_at: nil)
                     .order(Sequel.desc(:finished_at), Sequel.desc(:id))
                     .select(:finished_at, :added, :updated, :withdrawn_count).all
      end

      def run_date(value)
        (value.is_a?(Time) ? value : Time.parse(value.to_s)).to_date.iso8601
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
