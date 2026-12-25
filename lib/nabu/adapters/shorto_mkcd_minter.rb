# frozen_string_literal: true

require_relative "../normalize"
require_relative "../model/dictionary_entry"
require_relative "shorto_mkcd_parser"
require_relative "shorto_mkcd_reflexes"

module Nabu
  module Adapters
    module ShortoMkcdParser
      # Records → DictionaryEntry values (the shape is documented on the
      # adapter, Nabu::Adapters::ShortoMkcd).
      class Minter
        LANGUAGE = "mkh-pro"
        # A reconstruction as printed: brackets (uncertain segments, gaps
        # "[ ]") and parentheses (optional segments) inside the form.
        FORM = /\*(?:\[[^\]]*\]|\([^()\s]*\)|[^\s,;()\[\]])+/
        NUMBER = /[AB]?\d+[a-z]?(?:\((?:I|II|III)\))?/
        XREF = /(?<![\p{L}\d*])(#{NUMBER})\s+(#{FORM})/
        SEE = /(#{FORM}(?:,\s*#{FORM})*)(?:\s+&c\.)?\s+see(\s+also)?\s+(?:(#{NUMBER})\s+)?(#{FORM})/

        attr_reader :census

        def initialize(appendix: nil)
          @appendix = appendix
          @census = Hash.new(0)
        end

        # The entry of an etymon record.
        def entry(record, ids)
          head_lines, paragraphs = split(record)
          head_runs = join_runs(head_lines)
          head_text = squeeze(head_runs.map(&:text).join)
          number = record.number
          forms = reconstructions(head_runs, number)
          if forms.empty?
            @census[:heads_without_form] += 1
            return nil
          end

          ids[number] += 1
          id = ids[number] == 1 ? number : "#{number}:#{ids[number]}"
          etymologies, = classify(paragraphs)
          reflexes = []
          branches = []
          etymologies.map(&:last).each do |runs|
            found = Reflexes.new(runs).call
            branches.concat(found.branches)
            reflexes.concat(found.reflexes)
            @census[:orphan_forms] += found.orphans
          end
          @census[:reflexes] += reflexes.size
          headword = forms.first.delete_prefix("*")
          body_lines = [head_text, *paragraphs.map { |runs| squeeze(runs.map(&:text).join) }, "p. #{record.page}"]
          Nabu::DictionaryEntry.new(
            entry_id: id, key_raw: Normalize.nfc(head_text), language: LANGUAGE,
            headword: Normalize.nfc(headword), headword_folded: Minter.fold(headword) || Normalize.nfc(headword),
            gloss: gloss(head_runs), body: Normalize.nfc(body_lines.reject(&:empty?).join("\n")),
            reflexes: reflexes.uniq { |r| [r.lang_code, r.word] },
            crossrefs: crossrefs(paragraphs, id),
            annotations: {
              "number" => number,
              "reconstructions" => forms.size > 1 ? forms.map { Normalize.nfc(_1) } : nil,
              "etymologies" => etymologies.map(&:first),
              "branches" => branches.uniq.empty? ? nil : branches.uniq.map { Normalize.nfc(_1) },
              "munda" => head_text.start_with?("†", "†‡") || nil,
              "austronesian" => head_text[0, 3].include?("‡") || nil,
              "appendix" => @appendix,
              "page" => record.page
            }.compact
          )
        end

        # The cross-reference entries of a pointer block: one per variant
        # form ("(*tiəʔ see 182 *tiəs blind.)"); returns [entry, …].
        def pointers(record, ids)
          text = squeeze(record.lines.map(&:text).join(" "))
          found = text.scan(SEE)
          @census[:pointer_blocks_without_target] += 1 if found.empty?
          found.flat_map do |list, also, number, target|
            target = target.sub(/[.…]+\z/, "")
            list.scan(FORM).map do |form|
              key = "see:#{form}"
              ids[key] += 1
              id = ids[key] == 1 ? key : "#{key}:#{ids[key]}"
              headword = form.delete_prefix("*")
              pointer = [also ? "see also" : "see", number, target].compact.join(" ")
              Nabu::DictionaryEntry.new(
                entry_id: Normalize.nfc(id), key_raw: Normalize.nfc(form), language: LANGUAGE,
                headword: Normalize.nfc(headword), headword_folded: Minter.fold(headword) || Normalize.nfc(headword),
                body: Normalize.nfc("#{form} #{pointer}\np. #{record.page}"),
                crossrefs: [Nabu::DictionaryCrossref.new(
                  kind: also ? "cf." : "see", label: Normalize.nfc(pointer), target: Normalize.nfc(target),
                  target_folded: number ? nil : Minter.fold(target), target_id: number
                )],
                annotations: { "shape" => "cross-reference", "page" => record.page }
              )
            end
          end
        end

        # The search form of a reconstruction: the asterisk, the brackets of
        # uncertain segments, the parentheses of optional ones, the dot of an
        # unknown presyllable and the gaps dropped.
        def self.fold(form)
          key = form.to_s.delete("*[]()").sub(/\A[.\s]+/, "").gsub(/\s+/, "").sub(/[.,;:!?]+\z/, "")
          key = key.tr("Ɂɂ", "ʔʔ") # the appendices' capital glottal stop is Shorto's ʔ
          folded = Normalize.search_form(Normalize.nfc(key), language: LANGUAGE).strip
          folded.empty? ? nil : folded
        end

        private

        # Head lines (the head and its runovers) and paragraphs (runs each).
        def split(record)
          margin = record.margin
          head = [record.lines.first]
          rest = record.lines.drop(1)
          rest = rest.drop_while do |line|
            next false if line.x0 < margin + ShortoMkcdParser::RUNOVER || label?(line)

            head << line
            true
          end
          paragraphs = rest.slice_before do |line|
            line.x0 < margin + ShortoMkcdParser::RUNOVER || label?(line)
          end
          [head, paragraphs.map { |lines| join_runs(lines) }]
        end

        def label?(line) = line.text.strip.match?(ShortoMkcdParser::LABEL)

        # The runs of several lines as one flow: a line ending in a hyphen
        # runs on without a space ("1959-" "63"), others with one.
        def join_runs(lines)
          flow = lines.each_with_index.flat_map do |line, i|
            runs = line.runs.dup
            next runs if i.zero?

            previous = lines[i - 1].text.rstrip
            previous.end_with?("-") ? runs : [Run.new(style: :r, text: " "), *runs]
          end
          merge(flow)
        end

        def merge(runs)
          runs.each_with_object([]) do |run, out|
            if out.any? && (out.last.style == run.style || run.text.strip.empty?)
              out[-1] = out.last.with(text: out.last.text + run.text)
            else
              out << run
            end
          end
        end

        # Etymology paragraphs ([label, runs]) and remarks (runs).
        def classify(paragraphs)
          labeled = paragraphs.select { |runs| runs.map(&:text).join.strip.match?(ShortoMkcdParser::LABEL) }
          unless labeled.empty?
            return [labeled.map do |runs|
              [runs.map(&:text).join.strip[ShortoMkcdParser::LABEL].delete(":"), drop_label(runs)]
            end, paragraphs - labeled]
          end

          first = paragraphs.first
          if first && first.map(&:text).join.strip.start_with?("(")
            @census[:unlabeled_etymologies] += 1
            return [[["A", first]], paragraphs.drop(1)]
          end
          @census[:entries_without_etymology] += 1
          [[], paragraphs]
        end

        def drop_label(runs)
          text = runs.map(&:text).join
          cut = text.index(":") + 1
          consumed = 0
          runs.each_with_object([]) do |run, out|
            from = consumed
            consumed += run.text.length
            next if consumed <= cut

            out << (from < cut ? run.with(text: run.text[(cut - from)..]) : run)
          end
        end

        # The bold forms of the head after the number: the reconstructions
        # (asterisked) or, failing those, the first bold form.
        def reconstructions(runs, number)
          bold = runs.select { |r| %i[b bi].include?(r.style) }.map { |r| r.text.delete("†‡") }
          tokens = bold.join(" ; ").sub(/\A\s*#{Regexp.escape(number)}/, "")
                       .split(/\s*;\s*/).map { |t| t.strip.sub(/[.,:]+\z/, "") }.reject(&:empty?)
          stars = tokens.flat_map { |t| t.scan(FORM) }.map { |t| t.sub(/[.,:]+\z/, "") }
          stars.empty? ? tokens.first(1) : stars.uniq
        end

        def gloss(runs)
          text = squeeze(runs.select { |r| r.style == :i }.map(&:text).join(" ")).sub(/[.\s]+\z/, "")
          text.empty? ? nil : Normalize.nfc(text)
        end

        def crossrefs(paragraphs, own)
          text = paragraphs.map { |runs| runs.map(&:text).join }.join(" ")
          text.scan(XREF).filter_map do |number, form|
            next if number == own

            form = form.sub(/[.?!…]+\z/, "")
            next if form.length < 2

            Nabu::DictionaryCrossref.new(kind: "cf.", label: Normalize.nfc("#{number} #{form}"),
                                         target: Normalize.nfc(form), target_id: number)
          end.uniq(&:target_id)
        end

        def squeeze(text) = text.gsub(/[ \t ]+/, " ").strip
      end
    end
  end
end
