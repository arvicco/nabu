# frozen_string_literal: true

# Nabu::CLI — `define --senses`: an entry's attestations sense by sense
# (Query::SenseAttestations, the record the define tool's `attest` and the
# Dictionary page carry). Carved out of lib/nabu/cli.rb, the registry that
# loads it.
module Nabu
  class CLI < Thor
    # const: the passages listed under one sense before the rest are
    # counted (LSJ μῆνις lists all 17 of its one sense; λόγος's fullest
    # sense resolves 40-odd); --long lists every one.
    SENSE_PASSAGES_LISTED = 25

    # The listing cap (a method, so a test can lower it).
    def self.sense_passages_listed = SENSE_PASSAGES_LISTED

    no_commands do
      # Each entry of the lookup as its attestation report — the entry's
      # body is not printed — then one line naming the entries that cite
      # nothing. Each sense lists its passages (SENSE_PASSAGES_LISTED, the
      # rest counted), snippets under the first SenseAttestations::SHOWN;
      # --long lists every passage with its snippet.
      def print_define_attestations(catalog, results)
        cited, silent = results.partition { |result| result.citations.any? }
        reports = Nabu::Query::SenseAttestations.new(catalog: catalog)
                                                .reports(cited, shown: options[:long] ? nil : attest_shown)
        cited.each_with_index do |result, index|
          say "" if index.positive?
          print_attestation_report(result, reports.fetch(result.urn))
        end
        return if silent.empty?

        say "" unless cited.empty?
        say "no citations recorded in #{silent_entries(silent)}"
      end

      def attest_shown = Nabu::Query::SenseAttestations::SHOWN

      def silent_entries(results)
        results.group_by(&:dictionary_title).map do |title, entries|
          entries.size == 1 ? "#{title} (#{entries.first.urn})" : "#{title} (#{entries.size} entries)"
        end.join("; ")
      end

      def print_attestation_report(result, report)
        lang = result.language.to_s.empty? ? "" : " [#{result.language}]"
        say "attestations by sense — #{result.headword}#{lang}, #{result.dictionary_title} " \
            "[#{result.license_class}]  #{result.urn}"
        unless report.sensed
          say "  this dictionary does not attach its citations to senses: they are listed under the entry"
        end
        report.groups.each { |group| print_attestation_group(group, result.language, report.sensed) }
        say attestation_coverage(report)
      end

      def print_attestation_group(group, language, sensed)
        depth = group.path ? group.path.count(".") + 1 : 1
        indent = "  " * depth
        head = if group.path then "#{indent}#{group.label || '–'}. #{group.gloss}".rstrip
               elsif sensed then "#{indent}before the first sense"
               else "#{indent}the entry's citations"
               end
        return say(head) if group.cited.zero?

        say "#{head} — #{attestation_counts(group)}"
        print_attestation_passages(group, language, indent: "#{indent}  ")
      end

      def attestation_counts(group)
        counts = "#{group.cited} #{group.cited == 1 ? 'citation' : 'citations'}, " \
                 "#{group.resolved.zero? ? 'none' : group.resolved} in held passages"
        return counts unless group.earliest

        "#{counts}; earliest #{group.earliest.label} (#{attestation_date(group.earliest)})"
      end

      def print_attestation_passages(group, language, indent:)
        listed = self.class.sense_passages_listed
        shown = options[:long] ? group.attestations : group.attestations.first(listed)
        shown.each do |attestation|
          date = attestation.date ? " (#{attestation_date(attestation)})" : ""
          say "#{indent}· #{attestation.label}#{date} → #{attestation.urn}"
          say "#{indent}  #{display_snippet(attestation.snippet, language)}" if attestation.snippet
        end
        rest = group.attestations.size - shown.size
        say "#{indent}· … and #{rest} more (--long shows all)" if rest.positive?
      end

      # The date as its span, its basis named where the span alone
      # misleads (an author's lifetime, an edition's print year).
      def attestation_date(attestation)
        date = attestation.date
        return date[:span] if date[:basis] == Nabu::Query::DateBasis::COMPOSITION

        "#{date[:span]}, #{date[:basis_label]}"
      end

      def attestation_coverage(report)
        missed = report.unresolved.map do |klass, count|
          "#{Nabu::Query::SenseAttestations.miss_label(klass)} #{count}"
        end
        line = "coverage: #{report.total} citations — #{report.resolved} resolved to held passages, " \
               "#{report.unresolved_count} not"
        missed.empty? ? line : "#{line} (#{missed.join(', ')})"
      end
    end
  end
end
