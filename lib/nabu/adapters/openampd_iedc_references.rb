# frozen_string_literal: true

require "json"
require_relative "../store/links_journal"
require_relative "../version"

module Nabu
  module Adapters
    # The openampd → iedc crosswalk (the reference producer Openampd
    # declares): OpenAMPD edits Middle Persian documents that the Invisible
    # East Digital Corpus (iedc) also holds as catalogue records, both
    # citing each object by the same published siglum — "Tab. 21", "Berk.
    # 22"; Berlin's documents read "Berlin 15" in OpenAMPD and "Berl. 15"
    # in the catalogue. After every openampd load, each edited document
    # whose siglum (or, failing that, its shelfmark) names an iedc record's
    # shelfmark gains a kind=reference edge to that record, so `nabu links`
    # walks from the edition to the catalogue's dates, places and grades
    # and back.
    #
    # Census (both canonical trees, 2026-12-23): 76 of OpenAMPD's 151
    # fetched files match iedc's Middle Persian records (78 edges: a
    # siglum can name two records), one of them the text-less Berlin 24
    # that is never loaded; the rest
    # (the papyri of European collections, the ostraca, Berkeley documents
    # iedc does not list) have no record there and are counted
    # skipped_unmatched, never guessed. A pure function of the loaded
    # catalog rows of both sources: an iedc load after the openampd one
    # shows here at the next openampd sync.
    class OpenampdIedcReferences
      PRODUCER = "openampd"
      KIND = "reference"
      CODE_VERSION = "openampd-iedc-references/1 nabu/#{VERSION}".freeze
      CATALOGUE = "iedc"

      Result = Data.define(:scope, :run_id, :edges_written, :edges_refreshed,
                           :superseded_runs, :superseded_edges, :skipped_unmatched)

      # The comparison key of a siglum or shelfmark: a parenthetical gloss
      # dropped ("Berk. 230 (= Tehran I)"), the series abbreviations
      # spelled one way (Berl./Berlin, Berk., Tab.), case and punctuation
      # folded. Nil for an empty value.
      def self.key(value)
        text = value.to_s.gsub(/\([^)]*\)/, " ").downcase
        text = text.gsub(/\bberl(?:in)?\b\.?/, "berlin ").gsub(/\bberk\b\.?/, "berk ").gsub(/\btab\b\.?/, "tab ")
        folded = text.gsub(/[^\p{Alnum}]+/, " ").strip
        folded.empty? ? nil : folded
      end

      def initialize(catalog:, journal:)
        @catalog = catalog
        @journal = journal
      end

      # Re-derive every edge for +slug+ (openampd), superseding the prior
      # (producer, scope) run. +workdir+ rides the producer seam; the
      # crosswalk reads only catalog rows.
      def run(slug, workdir: nil) # rubocop:disable Lint/UnusedMethodArgument
        counts = Hash.new(0)
        records = catalogue_records
        run_id = superseded = nil
        @journal.transaction do
          superseded = Store::LinksJournal.supersede!(@journal, producer: PRODUCER, scope: slug)
          run_id = Store::LinksJournal.record_run!(@journal, producer: PRODUCER, scope: slug,
                                                             params: { kind: KIND }, code_version: CODE_VERSION)
          documents(slug).each { |urn, metadata| write_edges(urn, metadata, records, run_id, counts) }
        end
        Result.new(scope: slug, run_id: run_id, edges_written: counts[:inserted], edges_refreshed: counts[:refreshed],
                   superseded_runs: superseded[0], superseded_edges: superseded[1],
                   skipped_unmatched: counts[:unmatched])
      end

      private

      def write_edges(urn, metadata, records, run_id, counts)
        cited = [metadata["siglum"], metadata["shelfmark"]].compact
        matches = cited.lazy.map { |value| records[self.class.key(value)] }.find { |found| found }
        if matches.nil?
          counts[:unmatched] += 1
          return
        end

        matches.each do |record_urn, shelfmark|
          detail = "#{cited.first} = #{CATALOGUE} shelfmark #{shelfmark}"
          outcome = Store::LinksJournal.write_edge!(@journal, from_urn: urn, to_urn: record_urn, kind: KIND,
                                                              score: nil, run_id: run_id, detail: detail)
          counts[outcome == :inserted ? :inserted : :refreshed] += 1
        end
      end

      # key → [[iedc urn, shelfmark], ...] over the catalogue's live records.
      def catalogue_records
        documents(CATALOGUE).each_with_object({}) do |(urn, metadata), index|
          key = self.class.key(metadata["shelfmark"]) or next
          (index[key] ||= []) << [urn, metadata["shelfmark"]]
        end
      end

      # [urn, metadata] of +slug+'s live documents, urn-ordered.
      def documents(slug)
        @catalog[:documents]
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:sources][:slug] => slug, Sequel[:documents][:withdrawn] => false)
          .order(Sequel[:documents][:urn])
          .select_map([Sequel[:documents][:urn], Sequel[:documents][:metadata_json]])
          .map { |urn, json| [urn, json ? JSON.parse(json) : {}] }
      end
    end
  end
end
