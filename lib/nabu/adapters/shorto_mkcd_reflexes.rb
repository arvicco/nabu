# frozen_string_literal: true

require_relative "../normalize"
require_relative "../model/dictionary_entry"

module Nabu
  module Adapters
    module ShortoMkcdParser
      # The reflexes of one supporting etymology ("A: (Khmuic, Palaungic)
      # Kammu-Yuan ìʔ, Palaung ɛ, Riang-Lang ¯eʔ, …"): each bold form is
      # given to the roman language names standing before it. A list of
      # names shares the next form ("Chrau, Bunör, Central Rölöm, Biat,
      # Bahnar mat 'eye'"); a name keeps its forms until a gloss or a new
      # name ("Stieng ɔːu, ɒːu"). After Shorto's arrow "→" (loanword into)
      # or "←" (loanword from) the names to the next semicolon are loans;
      # a "?" by a name marks the comparison doubtful. Not reflexes:
      # asterisked intermediate forms ("(*cnʔaʔ >) Palaung səŋa"), phonemic
      # readings in slashes (Old Mon ca /caʔ/), entry numbers of
      # cross-references, a form standing just inside a parenthesis (the
      # compound frame "Biat taːə (oːi —)"), and forms of a pre-stage
      # ("Pre-Khmer ʔ[c]iʔ").
      class Reflexes
        Result = Data.define(:branches, :reflexes, :orphans)

        # Shorto's language names that carry a code of their own: the
        # registry's nodes (Old and Middle Mon, Old/Middle/Modern Khmer,
        # Vietnamese) and the ISO 639-3 codes of the well-identified modern
        # languages. Every other name is display-only under the namespaced
        # shorto-mkcd-<name>. Middle and Late Middle Mon carry mkh-mmn, the
        # code the registry's codemap sends to its Middle Mon stage (a lect id
        # is not a reflex language tag): Shorto cites both from his
        # dictionary of the Mon inscriptions of the sixth to sixteenth
        # centuries (1971), the division the stage's band follows.
        CODES = {
          "Old Mon" => "omx", "Late Old Mon" => "omx", "Dvaravati Mon" => "omx",
          "Middle Mon" => "mkh-mmn", "Late Middle Mon" => "mkh-mmn",
          "Old Khmer" => "okz", "Middle Khmer" => "xhm",
          "Khmer" => "khm", "Modern Khmer" => "khm", "Mod Khmer" => "khm", "Vietnamese" => "vie",
          "Modern Mon" => "mnw", "Mon" => "mnw", "Literary Mon" => "mnw", "Khasi" => "kha",
          "Mương" => "mtq", "Bahnar" => "bdq", "Stieng" => "sti", "Chrau" => "crw", "Sre" => "kpm",
          "Jeh" => "jeh", "Halang" => "hal", "Kuy" => "kdt", "Bru" => "bru", "Pacoh" => "pac",
          "Sedang" => "sed", "Semai" => "sea", "Temiar" => "tea", "Semelai" => "sza",
          "Kensiu" => "kns", "Jehai" => "jhi", "Che’ Wong" => "cwg", "Cheʼ Wong" => "cwg",
          "Che Wong" => "cwg", "Nancowry" => "ncb", "Central Nicobarese" => "ncb",
          "Nyah Kur" => "cbn", "Riang-Lang" => "ril", "Riang Lang" => "ril", "Praok" => "prk",
          "Kammu-Yuan" => "kjg", "Kammu" => "kjg", "Mlabri" => "mra", "Jarai" => "jra",
          "Old Burmese" => "obr", "Burmese" => "mya", "Modern Burmese" => "mya", "Thai" => "tha",
          "Shan" => "shn", "Lao" => "lao", "Pali" => "pli", "Sanskrit" => "san",
          "Sora" => "srb", "Santali" => "sat", "Kharia" => "khr", "Acehnese" => "ace", "Javanese" => "jav"
        }.freeze

        NAME_WORD = /\A['‘’"]?\p{Lu}[\p{L}\p{M}’'\-.]*['‘’"]?\z/
        AUTHOR = /\A[\p{Lu}\-&’'.]{2,}\z/
        NUMERAL = /\A(?:I|II|III|IV)\z/
        STOP = %w[Cf Cf. Connect Note Add See Connection Compare From Hardly Or Perhaps Probably Possibly
                  Not Also The With In If As Contrast Rather Doubtful Unless Here Cp. For But Sep.].freeze

        def initialize(runs)
          @runs = runs
        end

        def call
          runs = @runs.dup
          @prelude = false
          branches = take_branches!(runs)
          @names = []
          @consumed = false
          @loan = false
          @depth = @prelude ? 1 : 0
          @loan_depth = 0
          @blocked = false
          @orphans = 0
          @out = []
          previous = ""
          runs.each do |run|
            case run.style
            when :r
              roman(run.text)
              previous = run.text
            when :b, :bi
              form(run.text, previous)
              previous = ""
            else
              previous = ""
            end
          end
          Result.new(branches: branches, reflexes: @out, orphans: @orphans)
        end

        private

        # "(Khmuic, Palaungic, Central Aslian)" opening the paragraph. When
        # the list runs on into a remark ("(Palaungic, Khasi; ~ *[k]nra[ ]h
        # >?) Riang-Lang …") the rest of the parenthesis is a prelude: no
        # names, no reflexes until it closes.
        def take_branches!(runs)
          first = runs.index { |r| !r.text.strip.empty? } or return []
          run = runs[first]
          text = run.text.lstrip
          return [] unless run.style == :r && text.start_with?("(")

          stop = text.index(/[);]/) or return []
          names = text[1...stop].split(/,\s*/).map { |n| n.delete("?").strip }
          return [] unless names.any? && names.all? { |n| n.match?(/\A\p{Lu}/) }

          if text[stop] == ")"
            runs[first] = run.with(text: text[(stop + 1)..])
          else
            runs[first] = run.with(text: text[stop..])
            @prelude = true
          end
          names
        end

        # Roman text cut at commas and semicolons; the loan scope of an arrow
        # closes at the next semicolon of its own level or at the parenthesis
        # that encloses it.
        def roman(text)
          text.split(/([,;()])/).each do |piece|
            case piece
            when "(" then @depth += 1
            when ")"
              @depth -= 1
              @prelude = false if @depth <= 0
              @loan = false if @loan && @depth < @loan_depth
            when ";" then @loan = false if @depth <= @loan_depth
            when ","
              nil
            else
              segment(piece)
            end
          end
        end

        def segment(piece)
          return if @prelude

          # A parenthesis opened after names still waiting for their form is
          # their annotation ("Stieng (Azémar 1886) dak", "Stieng (or C?) jɒːŋ").
          return if @names.any? && !@consumed && @depth > @names_depth

          if piece.match?(/[→←]/)
            @loan = true
            @loan_depth = @depth
          end
          uncertain = piece.include?("?")
          cleaned = piece.gsub(/[~→←&<>=≠!?\[\]:]/, " ")
          words = cleaned.gsub("&c.", " ").split
          words.pop while words.any? && %w[dialect dialects].include?(words.last)
          return if words.empty?

          tail = []
          words.reverse_each do |word|
            break unless name_word?(word)

            tail.unshift(word)
          end
          tail.shift while tail.any? && (STOP.include?(tail.first) || tail.first.match?(NUMERAL))
          prefix = words.size - tail.size
          if tail.empty?
            reset if cleaned.match?(/\p{L}/)
            return
          end
          if tail.first.match?(/\A(?:Pre|Proto)-/)
            reset
            @blocked = true
            return
          end
          reset if prefix.positive? || @consumed
          @blocked = false
          name = tail.join(" ").delete("‘’\"").sub(/\A'|'\z/, "").sub(/\.\z/, "")
          @names_depth = @depth if @names.empty?
          @names << { name: name, borrowed: @loan, uncertain: uncertain }
        end

        def name_word?(word)
          return true if word.match?(NUMERAL)

          word.match?(NAME_WORD) && !word.match?(AUTHOR)
        end

        def reset
          @names = []
          @consumed = false
        end

        def form(text, previous)
          word = text.strip.sub(/[,;:.]+\z/, "").sub(/\s*\((?:!|\?|!\?)\)\z/, "").strip
          return if word.empty? || !word.match?(/\p{L}/)
          return if word.start_with?("*") || word.match?(%r{\A/.*/\z})
          return if word.match?(/\A[AB]?\d+[a-z]?(?:\z|\s+\*)/) || word.match?(/\A[A-H]\z/)
          return if previous.rstrip.end_with?("(")
          return if @blocked || @prelude

          if @names.empty?
            @orphans += 1
            return
          end
          @names.each { |n| @out << reflex(n, word) }
          @consumed = true
        end

        def reflex(name, word)
          code = CODES[name[:name]]
          language = code
          word = Normalize.nfc(word)
          Nabu::DictionaryReflex.new(
            lang_code: code || "shorto-mkcd-#{slug(name[:name])}", language: language,
            word: word, word_folded: fold(word, language),
            borrowed: name[:borrowed], uncertain: name[:uncertain],
            lang_name: Normalize.nfc(name[:name])
          )
        end

        def slug(name)
          Normalize.search_form(name, language: nil).gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
        end

        # The reflex's search form: a bracketed compound partner, register
        # and tone marks set before the form (¯ ˉ _), doubt and irregularity
        # marks dropped.
        def fold(word, language)
          key = word.gsub(/\[[^\]]*\]/, " ").delete("¯ˉ_!?()").tr("Ɂɂ", "ʔʔ").strip.sub(/\A-|-\z/, "")
          key = key.split.first.to_s
          return nil if key.empty?

          folded = Normalize.search_form(key, language: language || Minter::LANGUAGE).strip
          folded.empty? ? nil : folded
        end
      end
    end
  end
end
