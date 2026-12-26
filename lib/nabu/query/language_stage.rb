# frozen_string_literal: true

require_relative "../errors"
require_relative "../lects"
require_relative "language_aliases"
require_relative "record_labels"

module Nabu
  module Query
    # A language filter that names a stage: `lat:med`, `zho/lit`.
    #
    # The reader's language box takes a lect id as readily as a bare code,
    # and a stage typed there must never be read as the bare language in
    # silence (Medieval Latin asked, every period of Latin served). Two
    # answers, nothing between them:
    #
    # - the text readers that already filter by lect (search, the lemma and
    #   proximity lanes, the concordance) HONOUR it (#resolve): the stage is
    #   applied exactly as the lect filter applies it (this lect id or a
    #   more specific one under it, LectFilter#lect_matches_target?), and
    #   the language part keeps the passages in that language;
    # - every other reader REFUSES it with a sentence (#refusal) naming the
    #   language alone and the readers that take a stage.
    #
    # Only a stage, a variety or an orthography makes a value staged; a
    # script claim alone (san~latn) is a spelling of the language and keeps
    # its old reading (LanguageAliases).
    module LanguageStage
      # One honoured stage: the lect id the filter applies, the language
      # code that narrows the passages (nil when no one code covers the
      # stage's languages — the stage filter alone then decides), and the
      # stage's name as a reader reads it.
      Resolution = Data.define(:lect, :lang, :name)

      # A stage a reader cannot take: refused (#refusal), unknown to the
      # registry, or given twice. The surfaces answer it as a usage error.
      class Refused < Nabu::Error; end

      module_function

      # Whether +value+ names a stage (or a variety, or an orthography) of
      # a language. A comma list is staged when any member is.
      def staged?(value)
        return false if value.nil?

        value.to_s.split(",").any? do |part|
          match = Nabu::Lects.parse_id(part.strip.downcase)
          match && (match[:stage] || match[:variety] || match[:ortho]) ? true : false
        end
      end

      # The language part of +value+ (the anchor before the stage).
      def code(value)
        match = Nabu::Lects.parse_id(value.to_s.strip.downcase)
        match ? match[:anchor] : value.to_s.strip
      end

      # The sentence a reader that takes no stage answers with.
      def refusal(value)
        bare = value.to_s.split(",").map { |part| code(part) }.join(",")
        "the language \"#{value}\" names a stage of a language, and this reads the language alone: " \
          "give \"#{bare}\" — a search or a concordance takes the stage in its language filter"
      end

      # Raise the refusal (Refused) when +value+ is staged.
      def refuse!(value)
        raise Refused, refusal(value) if staged?(value)
      end

      # The Resolution of a staged +value+ against the registry +lects+
      # (Nabu::Lects) and +catalog+ (the held (source, language) pairs,
      # source_stats_languages). An id the registry does not hold is
      # refused naming the stages it does hold.
      #
      # The narrowing language: the held codes that can stand under the
      # stage are those whose (language, source) resolution IS the stage
      # or lies under it, or is the language the stage belongs to (a
      # document ruled into a stage one by one keeps its source's code) —
      # when one code's spellings (LanguageAliases) cover them all, that
      # code narrows the passages index-side; otherwise none does and the
      # stage filter alone decides (exact, read through the catalog).
      def resolve(value, lects:, catalog: nil)
        id = value.to_s.strip.downcase
        record = lects.lect(id) or raise Refused, unknown(id, lects)

        Resolution.new(lect: id, lang: narrowing_code(id, record.anchor, lects, catalog), name: name(record, lects))
      end

      # The stage's name as it reads alone ("Medieval Latin"; "Old
      # Babylonian Akkadian" — RecordLabels' rule).
      def name(record, lects)
        RecordLabels.new(catalog: nil, lects: lects).lect_name(record)
      end

      def unknown(id, lects)
        anchor = code(id)
        known = lects.stages_of(anchor).map { |record| "#{record.id} (#{record.name})" }
        return %(the language registry holds no "#{id}") if known.empty?

        %(the language registry holds no "#{id}" — the stages it holds are #{known.join(', ')})
      end

      def narrowing_code(id, anchor, lects, catalog)
        held = held_pairs(catalog)
        return anchor if held.nil?

        codes = held.filter_map do |language, slug|
          resolved = lects.resolve(language, source: slug)
          language if under?(resolved, id) || under?(id, resolved)
        end.uniq
        return anchor if codes.empty?

        ([anchor] + codes).find { |code| (codes - LanguageAliases.variants(code)).empty? }
      end

      # [[language, source slug], …] the catalog holds, or nil without the
      # per-source language census.
      def held_pairs(catalog)
        return nil unless catalog&.table_exists?(:source_stats_languages)

        catalog[:source_stats_languages].join(:sources, id: :source_id)
                                        .select_map([Sequel[:source_stats_languages][:language],
                                                     Sequel[:sources][:slug]])
      end

      # +resolved+ is +target+ or a more specific lect under it.
      def under?(resolved, target)
        return true if resolved == target
        return false unless resolved.start_with?(target)

        %w[: / ~ @].include?(resolved[target.length])
      end
    end
  end
end
