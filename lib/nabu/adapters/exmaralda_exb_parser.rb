# frozen_string_literal: true

require "nokogiri"

require_relative "../errors"
require_relative "../normalize"
require_relative "source_read"

module Nabu
  module Adapters
    # The EXMARaLDA basic-transcription parser family (.exb) — the
    # partitur format of the Hamburg corpora (first consumer the INEL
    # corpora, Universität Hamburg). One file is one recorded or written
    # text: a common timeline of points (<tli>), and per speaker a set of
    # tiers whose events span timeline intervals.
    #
    # == The tier layout (read on the INEL files, 2026-12-23)
    #
    # Every tier carries a +category+ and a +speaker+ (multi-speaker
    # files suffix the tier id, ref-NVP / ref-KIP; the category is the
    # same). Per speaker:
    #
    # - ref: one event per SENTENCE, labeled "<text>.<n> (<global n>)"
    #   (single speaker) or "<text>.<SPEAKER>.<n> (<global n>)" — the
    #   sentence grain. The citation is the label with the text's own
    #   name cut off ("001", "NVP.001"): unique in the file by upstream's
    #   construction. A few labels carry typos after the order — "(002)
    #   np.h:S" typed in, "(004.007))", two labels merged into one event
    #   whose next sentence upstream renumbered — and cite by their first
    #   label (4 texts of Kamas and Nenets, read 2026-12-23).
    # - SENTENCE tiers, events spanning a ref event exactly: ts (the
    #   sentence's transcription — the passage text), stl/st (older
    #   transcriptions: an edition's phonetic text, a Cyrillic source
    #   text), fe/fr/fg/fh (free translations into English, Russian,
    #   German, Hungarian), ltg/ltr (literal translations), nt/nto
    #   (notes — these may also span only part of a sentence).
    # - tx (type "t"): one event per WORD — the token grain.
    # - every other annotation tier (mb, mp, ge, gr, mc, ps, SeR, SyF,
    #   IST, BOR, CS, …): events aligned to a word's own interval; an
    #   event spanning several words (a constituent label) attaches to its
    #   first word and records how many it covers.
    #
    # Tier names ride verbatim as keys (adapters never rename upstream
    # fields); empty events and empty tiers mint nothing.
    class ExmaraldaExbParser
      Sentence = Data.define(:speaker, :citation, :ref, :order, :start, :tiers, :notes, :tokens)
      Transcription = Data.define(:name, :speakers, :sentences)

      # Sentence-grain tiers: their events are the sentence's own text
      # layers. nt/nto are notes, collected as a list (they may cover part
      # of a sentence).
      SENTENCE_TIERS = %w[ts st stl fe fr fg fh ltg ltr lth].freeze
      NOTE_TIERS = %w[nt nto].freeze
      REF = "ref"
      WORD = "tx"
      # The label and the first parenthesized order; whatever follows is
      # upstream residue (a typed-in annotation "(002)np.h:S", a doubled
      # ")", a second label merged into the event) — ignored here, the
      # ref itself rides verbatim.
      REF_LABEL = /\A(?<label>[^\s()]+)(?:\s*\((?<order>[^)]*)\))?/

      def self.parse(path) = new(path).parse

      def initialize(path)
        @path = path
      end

      def parse
        xml = Nokogiri::XML(SourceRead.utf8_file(@path, label: "exb")) { |config| config.strict.nonet }
        name = text_of(xml.at_xpath("/basic-transcription/head/meta-information/transcription-name"))
        index = xml.xpath("//common-timeline/tli").each_with_index.to_h { |tli, i| [tli["id"], i] }
        tiers = xml.xpath("//basic-body/tier").map { |tier| tier_of(tier, index) }
        speakers = xml.xpath("//speakertable/speaker").map { |speaker| speaker["id"] }
        sentences = tiers.group_by { |tier| tier[:speaker] }
                         .flat_map { |speaker, own| sentences_of(name, speaker, own) }
        sentences.sort_by! { |sentence| [sentence.start, sentence.order.to_s, sentence.citation] }
        Transcription.new(name: name, speakers: speakers, sentences: sentences)
      rescue Nokogiri::XML::SyntaxError => e
        raise Nabu::ParseError, "#{@path}: not well-formed EXMARaLDA (#{e.message})"
      end

      private

      def tier_of(tier, index)
        events = tier.xpath("event").filter_map do |event|
          from = index[event["start"]]
          to = index[event["end"]]
          unless from && to
            raise Nabu::ParseError, "#{@path}: event outside the timeline (#{event['start']}–#{event['end']})"
          end

          value = Normalize.nfc(event.text).strip
          value.empty? ? nil : { from: from, to: to, value: value }
        end
        { category: tier["category"].to_s, speaker: tier["speaker"].to_s, events: events }
      end

      def sentences_of(name, speaker, tiers)
        by_category = tiers.group_by { |tier| tier[:category] }
                           .transform_values { |list| list.flat_map { _1[:events] } }
        words = by_category.fetch(WORD, []).sort_by { |event| event[:from] }
        Array(by_category[REF]).map do |ref|
          sentence_of(name, speaker, ref, by_category, words)
        end
      end

      def sentence_of(name, speaker, ref, by_category, words)
        match = REF_LABEL.match(ref[:value])
        raise Nabu::ParseError, "#{@path}: unreadable ref #{ref[:value].inspect}" unless match

        label = match[:label]
        citation = name && label.start_with?("#{name}.") ? label.delete_prefix("#{name}.") : label
        inside = ->(event) { event[:from] >= ref[:from] && event[:to] <= ref[:to] }
        own_words = words.select(&inside)
        Sentence.new(
          speaker: speaker, citation: citation, ref: ref[:value], order: match[:order], start: ref[:from],
          tiers: sentence_tiers(by_category, inside),
          notes: NOTE_TIERS.flat_map { |cat| Array(by_category[cat]).select(&inside).map { _1[:value] } },
          tokens: tokens(own_words, by_category, inside)
        )
      end

      def sentence_tiers(by_category, inside)
        SENTENCE_TIERS.each_with_object({}) do |category, layers|
          values = Array(by_category[category]).select(&inside).map { |event| event[:value] }
          layers[category] = values.join(" ") unless values.empty?
        end
      end

      def tokens(words, by_category, inside)
        tokens = words.map { |word| { "form" => word[:value] } }
        starts = words.each_with_index.to_h { |word, i| [word[:from], i] }
        ends = words.each_with_index.to_h { |word, i| [word[:to], i] }
        by_category.each do |category, events|
          next if [REF, WORD].include?(category) || SENTENCE_TIERS.include?(category) || NOTE_TIERS.include?(category)

          events.select(&inside).each do |event|
            first = starts[event[:from]]
            last = ends[event[:to]]
            next unless first && last && last >= first

            token = tokens[first]
            token[category] = event[:value]
            token["#{category}_span"] = last - first + 1 if last > first
          end
        end
        tokens
      end

      def text_of(node)
        return nil if node.nil?

        text = Normalize.nfc(node.text).strip
        text.empty? ? nil : text
      end
    end
  end
end
