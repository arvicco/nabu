# frozen_string_literal: true

require_relative "../normalize"
require_relative "../timeline"
require_relative "date_basis"
require_relative "match_mark"
require_relative "record_labels"

module Nabu
  module Query
    # The attestations of each sense of a dictionary entry: for every sense
    # the dictionary numbers, the citations it makes under that sense, how
    # many of them resolve to a held passage, the earliest of those by the
    # passage's own date, and the passages themselves oldest first with a
    # snippet of their text — closed by the entry's coverage (citations
    # made, resolved, and why the rest did not resolve).
    #
    # Read from what Query::Define already resolved (each CitationView
    # carries its sense path and, when it missed, the class of the miss);
    # this class adds only the passages' documents, their dates and the
    # shown passages' text — read for ALL the entries of one answer at
    # once, a fixed number of statements however many citations there are.
    #
    # An entry whose dictionary attaches no citation to a sense (a flat
    # list, every shelf but LSJ and Lewis & Short today) is ONE group
    # under the entry (+sensed+ false) — never a guessed sense assignment.
    # Citations a sensed entry makes before its first sense form a group
    # of their own (path nil).
    #
    # Dates are the passage's document's primary dated row
    # (RecordLabels#documents — composition first, a work's date carried to its
    # other editions). An edition's print year is shown as what it is but
    # never orders a passage: it is not the text's date, and a passage
    # dated only by it sorts with the undated ones, after every dated one.
    # A dated passage is placed by the midpoint of its span (as
    # DateBasis.century places it): a work dated 430–424 BCE comes before
    # one dated only to 500–301 BCE, whose span merely opens earlier.
    class SenseAttestations
      # const: the attestations a group shows with snippets by default.
      SHOWN = 3
      # const: the snippet's reach on either side of the matched word, in
      # characters, before it is cut to a word boundary.
      SNIPPET_REACH = 45
      # const: the opening words shown when the headword is not found in
      # the passage (a form too far from the headword's spelling).
      SNIPPET_OPENING = 90
      # const: the passages one statement reads (SQLite's variable limit
      # is far above it).
      SLICE = 900

      # Why a citation did not resolve, in a reader's words.
      MISS_LABELS = {
        work_not_held: "work not held",
        unparsed: "reference not parsed",
        passage_not_found: "passage not in the held edition"
      }.freeze

      # One resolved citation: its label as the dictionary prints it, the
      # held passage (or document) it reaches, the passage's date (the
      # RecordLabels date Hash, nil when undated) and a snippet (nil when
      # not shown).
      Attestation = Data.define(:label, :urn, :date, :snippet) do
        def year
          return nil if date.nil? || date[:basis] == DateBasis::EDITION

          from = date[:not_before]
          to = date[:not_after]
          from && to ? (from + to) / 2.0 : from || to
        end
      end

      # One sense (or the entry's flat list, or the citations before its
      # first sense): the sense's numeral, path, depth and opening words;
      # how many citations stand in it and how many resolve; the earliest
      # dated attestation; the attestations oldest first.
      Group = Data.define(:label, :path, :level, :gloss, :cited, :resolved, :earliest, :attestations)

      # The report of one entry. +unresolved+ is {miss class => count} in
      # MISS_LABELS order, present classes only.
      Report = Data.define(:urn, :sensed, :groups, :total, :resolved, :unresolved) do
        def unresolved_count = unresolved.values.sum
      end

      def initialize(catalog:)
        @catalog = catalog
      end

      # { entry urn => Report } for +results+ (Query::Define::Result
      # values). +shown+: snippets per group (nil = every attestation).
      def reports(results, shown: SHOWN)
        resolved = results.flat_map { |result| result.citations.filter_map(&:resolved_urn) }.uniq
        documents = document_ids(resolved)
        facts = documents.empty? ? {} : RecordLabels.new(catalog: @catalog).documents(documents.values.uniq)
        dated = documents.transform_values { |id| facts.dig(id, :date) }
        drafts = results.to_h { |result| [result.urn, draft(result, dated)] }
        snippets = snippets_for(results, drafts, shown)
        drafts.transform_values { |report| finish(report, snippets, shown) }
      end

      # The report of one entry.
      def report(result, shown: SHOWN) = reports([result], shown: shown).fetch(result.urn)

      def self.miss_label(klass) = MISS_LABELS.fetch(klass, klass.to_s.tr("_", " "))

      private

      # { resolved urn => document id }: a passage urn through its passage,
      # a document urn (a document-grain resolution) through itself.
      def document_ids(urns)
        found = {}
        urns.each_slice(SLICE) do |slice|
          found.merge!(@catalog[:passages].where(urn: slice).select_hash(:urn, :document_id))
        end
        rest = urns - found.keys
        rest.each_slice(SLICE) do |slice|
          found.merge!(@catalog[:documents].where(urn: slice).select_hash(:urn, :id))
        end
        found
      end

      def draft(result, dated)
        senses = Array(result.senses)
        groups = if senses.empty?
                   [group(nil, result.citations, dated)]
                 else
                   opening = result.citations.select { |citation| citation.sense.nil? }
                   lead = opening.empty? ? [] : [group(nil, opening, dated)]
                   lead + senses.map { |sense| group(sense, sense.citations, dated) }
                 end
        misses = result.citations.reject(&:resolved_urn).map { |citation| citation.miss || :unparsed }
        unresolved = MISS_LABELS.keys.filter_map { |klass| [klass, misses.count(klass)] if misses.include?(klass) }.to_h
        Report.new(urn: result.urn, sensed: !senses.empty?, groups: groups, total: result.citations.size,
                   resolved: result.citations.count(&:resolved_urn), unresolved: unresolved)
      end

      def group(sense, citations, dated)
        held = citations.select(&:resolved_urn).map do |citation|
          Attestation.new(label: citation.label, urn: citation.resolved_urn, date: dated[citation.resolved_urn],
                          snippet: nil)
        end
        ordered = oldest_first(held)
        Group.new(label: sense&.label, path: sense&.path, level: sense&.level, gloss: sense&.gloss,
                  cited: citations.size, resolved: held.size, earliest: ordered.first&.year ? ordered.first : nil,
                  attestations: ordered)
      end

      # Dated attestations by year (the entry's order breaking ties), then
      # the undated in the entry's order.
      def oldest_first(attestations)
        dated, undated = attestations.each_with_index.partition { |attestation, _| attestation.year }
        dated.sort_by { |attestation, index| [attestation.year, index] }.map(&:first) + undated.map(&:first)
      end

      # { [entry urn, attestation urn] => snippet } for the attestations
      # each group shows: one read of their passages' text.
      def snippets_for(results, drafts, shown)
        headwords = results.to_h { |result| [result.urn, result.headword] }
        wanted = drafts.flat_map do |urn, report|
          report.groups.flat_map { |g| (shown ? g.attestations.first(shown) : g.attestations).map { |a| [urn, a.urn] } }
        end
        texts = {}
        wanted.map(&:last).uniq.each_slice(SLICE) do |slice|
          @catalog[:passages].where(urn: slice).select(:urn, :text, :language).each { |row| texts[row[:urn]] = row }
        end
        wanted.to_h do |entry_urn, urn|
          row = texts[urn]
          [[entry_urn, urn], row && snippet(row[:text].to_s, headwords.fetch(entry_urn), row[:language])]
        end
      end

      def finish(report, snippets, shown)
        groups = report.groups.map do |g|
          count = shown || g.attestations.size
          attestations = g.attestations.each_with_index.map do |attestation, index|
            index < count ? attestation.with(snippet: snippets[[report.urn, attestation.urn]]) : attestation
          end
          earliest = g.earliest && attestations.find { |attestation| attestation.urn == g.earliest.urn }
          g.with(attestations: attestations, earliest: earliest)
        end
        report.with(groups: groups)
      end

      # The passage's words around the first word that begins with the
      # headword's stem (folded as the passage's language folds), that
      # word marked; the passage's opening when no word does.
      def snippet(text, headword, language)
        text = text.gsub(/\s+/, " ").strip
        return nil if text.empty?

        folded, map = Normalize.fold_with_map(text, language: language.to_s)
        stem = stem_of(headword, language)
        at = stem && folded.index(/(?<![\p{L}\p{M}])#{Regexp.escape(stem)}/)
        return opening(text) if at.nil?

        chars = Normalize.nfc(text).chars
        start = map[at]
        finish = start
        finish += 1 while finish < chars.size && chars[finish].match?(/[\p{L}\p{M}]/)
        window(chars, start, finish)
      end

      def stem_of(headword, language)
        folded = Normalize.search_form(headword.to_s.delete("*"), language: language.to_s)
                          .gsub(/[^\p{L}]/, "")
        return nil if folded.length < 2

        folded[0, [3, folded.length - 2].max]
      end

      def window(chars, start, finish)
        from = [start - SNIPPET_REACH, 0].max
        to = [finish + SNIPPET_REACH, chars.size].min
        from += 1 while from.positive? && from < start && chars[from - 1].match?(/\S/)
        to -= 1 while to < chars.size && to > finish && chars[to].match?(/\S/)
        before = chars[from...start].join
        after = chars[finish...to].join
        "#{'…' if from.positive?}#{before}#{MatchMark.wrap(chars[start...finish].join)}#{after}" \
        "#{'…' if to < chars.size}".strip
      end

      def opening(text)
        return text if text.length <= SNIPPET_OPENING

        cut = text[0, SNIPPET_OPENING]
        "#{cut.sub(/\s\S*\z/, '')}…"
      end
    end
  end
end
