# frozen_string_literal: true

require_relative "../normalize"
require_relative "../errors"
require_relative "../model/validation"
require_relative "../model/dictionary_entry"
require_relative "source_read"

module Nabu
  module Adapters
    # One entry file of the Madras Tamil Lexicon's GitHub copy
    # (TamilLexiconDictionary/docs/<headword>) → a DictionaryEntry.
    #
    # == The file (census of all 107,450 files, commit 00ad68c4, 2026-12-30)
    #
    #   ## சென்னைப் பல்கலைக்கழகத் தமிழ்ப் பேரகராதி     the Lexicon's title, every file
    #   தாங்கு-தல்                                       the headword (40 files add a final ".")
    #   --
    #   - tāṅku-,                                        the Lexicon's transliteration
    #   - 5 v. tr.                                       grammar, then "<</>" and the etymology
    #   - 1. [K. tāṅgu, M. tāṅgu, M. tāṅṅu.] To uphold. bear up, support;
    #   - ஆதரித்தல். எம்பிரா னென்னைத் … (திருவாச. 6, 1).
    #   …
    #
    # One "- " line per printed block, English sense then its Tamil sense
    # (definition, quotations, sources). The copy writes the Lexicon's
    # "<" (derived from) as "<</>" — the opening sign of an italic run cut
    # off with its tag — and every file ends in a lone CR. 740 grammar
    # lines (0.7 %) carry no recognised part of speech; there the line is
    # read as the first sense.
    #
    # == What is mined (all of it also stays in the body, line for line)
    #
    # - transliteration → `romanization` (the trailing comma and verb
    #   hyphen dropped; the facet map projects it as romanization keys, so
    #   `define kōṇ` reaches கோண்);
    # - grammar → `grammar` verbatim, `pos` (noun, verb, adverb …),
    #   `verb_class` (the Lexicon's conjugation class, 1–13; "11 & 12 v."
    #   gives both) and `transitivity`;
    # - the etymology after "<" → `etymology` verbatim; a donor-language
    #   label (U., Arab., T., E., Hind., Pkt., Persn., Mhr., Port., K., Fr.,
    #   M., Malay. …, LOAN_LABELS) → `loan` + `loan_source` and a borrowed
    #   donor reflex; an unlabelled Latin-letter etymon is Sanskrit — the
    #   Lexicon prints Sanskrit etyma unlabelled, in italic (ghōṇa, jalada,
    #   višva-rūpa) — a borrowed `san` reflex per "+"-joined part; a Tamil
    #   etymon (காதல்1) → an `etym` cross-reference into this dictionary;
    #   "id." (the etymon of the preceding printed entry) names nothing
    #   this copy can resolve, so it stays verbatim only. "prob."/"perh."
    #   before the sign mark the reflex uncertain;
    # - Dravidian cognates in brackets ("[K. tāṅgu, M. tāṅgu]", "[T.K.M.
    #   idi.]") → `cognate` reflexes (Telugu, Kannada, Malayalam, Tulu,
    #   Kurukh);
    # - senses: a numbered English line opens a sense (its gloss: the
    #   English text, the cognate bracket and final semicolon taken off); a
    #   restart at 1 (the "-intr." / "-tr. caus." half of a verb) opens a
    #   second block, path "II.1"; an unnumbered entry has one sense;
    # - "See X" / "cf. X" with a Tamil target → `see` / `cf.` cross-
    #   references (a homograph digit kept in the target, dropped from the
    #   resolution key); a "See" closing an English line points at the
    #   first word of the Tamil line under it;
    # - regional and register labels (Colloq., Loc., Tinn., Madr., Pond.,
    #   Tj., Mod., Vul., Poet., Chr., Muham., Jaina, Buddh. …) → `labels`;
    # - a homograph digit in the file name (14 files: தீவகம்1) →
    #   `homograph`, the headword shown without it.
    #
    # Declared coarse: the Tamil definitions, quotations and source sigla
    # ("(பாரத. பன்னிரண்டாம்போ.44)", "(W.)" for Winslow) are kept in the body
    # only — the cited works carry no machine-readable reference to resolve.
    # The headword key of a verb is its stem (தாங்கு-தல் → தாங்கு, the form
    # the Tamil Wiktionary files), not the verbal noun.
    #
    # == Text
    #
    # The body is the file from the headword down, each line as upstream
    # writes it (CRs dropped), byte for byte: the copy is stored unaltered
    # (the source is on Normalize::NFC_EXEMPT_SOURCES). Its transliteration
    # writes combining marks (n + U+0323 beside a precomposed ō, "kōṇ") in
    # 91,028 of the 107,450 files — NFC would compose them; the Tamil text
    # of every file is NFC already (census of the same commit). What the
    # parser reads out of the copy (the romanization, etymology and other
    # annotations, senses, reflexes, cross-references, the keys) is NFC,
    # as the entry model requires of readings. Nothing else is touched — the
    # copy's U+009D for ñ, its "<</>" and its typos stay.
    class MadrasLexiconParser
      LANGUAGE = "ta"
      SOURCE = "madras-lexicon"
      TITLE_LINE = "## சென்னைப் பல்கலைக்கழகத் தமிழ்ப் பேரகராதி"
      SEPARATOR = "--"
      SIGN = "<</>"

      # The grammar line's head: an optional conjugation class ("5", "11 &
      # 12", "11."), the part of speech, transitivity. Census: 99.3 % of the
      # grammar lines open so.
      GRAMMAR = /\A(?:(?<class>\d+(?:\s*&\s*\d+)?)[.,]?\s*)?
                 (?<pos>n|v|adv|adj|part|int|pron|conj|interrog\.\s*pron|inter\.\s*pron|demonstr\.\s*adj|pple|fin\.\s*v)
                 (?=[.,\s]|\z)\.?,?\s*
                 (?<trans>(?:intr|tr)\.?(?:\s*&\s*(?:intr|tr)\.?)?)?/x
      POS_NAMES = {
        "n" => "noun", "v" => "verb", "adv" => "adverb", "adj" => "adjective", "part" => "particle",
        "int" => "interjection", "pron" => "pronoun", "conj" => "conjunction", "pple" => "participle",
        "fin. v" => "finite verb", "interrog. pron" => "interrogative pronoun",
        "inter. pron" => "interrogative pronoun", "demonstr. adj" => "demonstrative adjective"
      }.freeze

      # The Lexicon's donor-language labels (census of the etymologies:
      # U. 1,387 · T. 348 · Arab. 347 · E. 306 · Hind. 149 · Pkt. 117 ·
      # Persn. 103 · Mhr. 70 · Port. 45 · K. 42 · Fr. 33 · M. 22 · Malay. 20 ·
      # Sinh. 9 · Lat. 7 · Hindi. 7 · Gr. 6 · Heb. 4 …) → [code, name].
      LOAN_LABELS = {
        "U." => %w[urd Urdu], "Arab." => %w[ara Arabic], "T." => %w[tel Telugu], "E." => %w[eng English],
        "Hind." => %w[hin Hindustani], "Hindi." => %w[hin Hindustani], "Pkt." => %w[pra Prakrit],
        "Persn." => %w[fas Persian], "Pers." => %w[fas Persian], "Mhr." => %w[mar Marathi],
        "Port." => %w[por Portuguese], "K." => %w[kan Kannada], "Fr." => %w[fra French],
        "M." => %w[mal Malayalam], "Malay." => %w[msa Malay], "Sinh." => %w[sin Sinhala],
        "Lat." => %w[lat Latin], "L." => %w[lat Latin], "Gr." => %w[grc Greek], "Heb." => %w[heb Hebrew],
        "Dutch." => %w[nld Dutch], "Dut." => %w[nld Dutch], "Turk." => %w[tur Turkish],
        "Syr." => %w[syc Syriac], "Chin." => %w[zho Chinese]
      }.freeze
      SANSKRIT = %w[san Sanskrit].freeze
      # The label a Sanskrit reflex carries: the Lexicon prints none.
      SANSKRIT_LABEL = "Skt."
      # Dravidian cognate labels inside the brackets.
      COGNATE_LABELS = { "T" => "tel", "K" => "kan", "M" => "mal", "Tu" => "tcy", "Kur" => "kru" }.freeze
      COGNATE_BRACKET = /\[(?<inner>(?:T|K|M|Tu|Kur)\.[^\]]*)\]/
      COGNATE_ITEM = /\A(?<labels>(?:(?:T|K|M|Tu|Kur)\.\s*)+)(?<word>[^\s.,;\]]+)/
      LABELS = %w[Colloq. Loc. Tinn. Madr. Pond. Tj. Mod. Vul. Poet. Chr. Muham. Jaina Buddh. Mus. Gram.
                  Astron. Fig. Rare.].freeze
      LABEL_PATTERN = /(?<![\p{L}.])(?:#{LABELS.map { |label| Regexp.escape(label) }.join('|')})(?!\p{L})/
      TAMIL = /\p{Tamil}/
      TAMIL_WORD = /\p{Tamil}[\p{Tamil}\p{M}\d-]*/
      SEE = /\b(?<kind>See|cf\.)\s+(?<targets>#{TAMIL_WORD}(?:(?:\s*,\s*|\s+or\s+|\s+and\s+)#{TAMIL_WORD})*)/
      NUMBERED = /\A(?<n>\d+)\.\s*(?<text>.*)\z/m
      ROMAN = %w[I II III IV V VI].freeze

      Skip = Data.define(:file, :note)

      # The entry of the file at +path+ named +name+ (the file name, NFC),
      # or a Skip naming why the file holds no entry.
      def entry(path, name:)
        lines = SourceRead.utf8_file(path, label: "madras-lexicon").split("\n").map { |line| line.delete("\r") }
        reason = malformed(lines)
        return Skip.new(file: name, note: "docs/#{name}: #{reason}") if reason

        build(name, lines)
      end

      # Why +lines+ (a file's lines) hold no entry, or nil.
      def self.malformed(lines)
        return "no title line — not an entry file of the Lexicon copy" unless lines[0]&.strip == TITLE_LINE
        return "no headword line" if lines[1].to_s.strip.empty?
        return "no separator line under the headword" unless lines[2]&.strip == SEPARATOR

        nil
      end

      private

      def malformed(lines) = self.class.malformed(lines)

      def build(name, lines)
        key_raw = lines[1].strip
        homograph = name[/(\d+)(?=-|\z)/, 1]
        headword = squish(key_raw.delete_suffix(".").sub(/(?<=\p{Tamil}|\p{M})\d+(?=-|\z)/, ""))
        items = lines[3..].map { |line| line.sub(/\A-\s?/, "").strip }
        roman = items.shift
        grammar_line = items.first.to_s
        grammar = grammar_line.match(GRAMMAR)
        items.shift if grammar
        state = { annotations: {}, reflexes: [], crossrefs: [] }
        read_grammar(grammar_line, grammar, state) if grammar
        senses = read_senses(items, state)
        annotations = state[:annotations]
        annotations["romanization"] = romanization(roman) if romanization(roman)
        annotations["homograph"] = homograph.to_i if homograph
        labels = lines[3..].join("\n").scan(LABEL_PATTERN).uniq
        annotations["labels"] = labels unless labels.empty?

        Nabu::DictionaryEntry.new(
          entry_id: nfc(name), key_raw: nfc(key_raw), language: LANGUAGE,
          headword: headword, headword_folded: headword_key(headword, roman),
          gloss: senses.first&.gloss, body: verbatim(lines[1..].join("\n").rstrip),
          senses: senses, reflexes: state[:reflexes], crossrefs: state[:crossrefs].uniq,
          annotations: annotations, source: SOURCE
        )
      end

      # --- grammar and etymology ---------------------------------------------

      def read_grammar(line, match, state)
        annotations = state[:annotations]
        head, etymology = line.split(SIGN, 2)
        annotations["grammar"] = squish(head.sub(/\s*\[.*\z/m, "")) if squish(head)
        pos = match[:pos].downcase.gsub(/\.\s*/, ". ")
        annotations["pos"] = POS_NAMES.fetch(pos)
        annotations["verb_class"] = match[:class].scan(/\d+/).map(&:to_i) if match[:class]
        annotations["transitivity"] = squish(match[:trans]).delete(".") if match[:trans]
        cognates(line, state)
        return unless etymology

        annotations["etymology"] = squish(etymology)
        uncertain = head.match?(/\b(?:prob|perh)\./)
        read_etymology(squish(etymology).to_s, uncertain, state)
      end

      def read_etymology(text, uncertain, state)
        label = LOAN_LABELS.keys.find { |key| text.start_with?("#{key} ") || text == key }
        if label
          code, language = LOAN_LABELS.fetch(label)
          words = etymon_words(text.delete_prefix(label))
          state[:annotations]["loan_source"] = language
          state[:annotations]["loan"] = { "from" => label, "form" => words.first }.compact
          words.first(1).each { |word| state[:reflexes] << donor(label, code, word, uncertain) }
        elsif text.match?(/\A\p{Tamil}/)
          target = text[TAMIL_WORD]
          state[:crossrefs] << crossref("etym", "< #{target}", target)
        elsif text.match?(/\A\p{L}/) && !text.match?(/\Aid\b/i)
          words = etymon_words(text)
          return if words.empty?

          state[:annotations]["loan_source"] = SANSKRIT.last
          state[:annotations]["loan"] = { "from" => SANSKRIT_LABEL, "form" => words.join(" + ") }
          words.each { |word| state[:reflexes] << donor(SANSKRIT_LABEL, SANSKRIT.first, word, uncertain) }
        end
      end

      # The Latin-letter words of an etymon up to its first stop: "+"-joined
      # parts each, a Tamil part or "id." left out.
      def etymon_words(text)
        stem = text.split(%r{\s*(?:<</>|\[|\(|\bcf\.)}, 2).first.to_s
        stem = stem.split(/\.(?:\s|\z)/, 2).first.to_s
        stem.split("+").map { |part| part.strip.delete_suffix(".").strip }.select { |part| etymon_word?(part) }
      end

      def etymon_word?(part)
        part.match?(/\p{L}/) && !part.match?(TAMIL) && !part.match?(/\Aid\.?\z/i)
      end

      def donor(label, code, word, uncertain)
        word = nfc(word)
        folded = Normalize.search_form(word.delete_suffix("-"), language: code)
        Nabu::DictionaryReflex.new(lang_code: label, language: code, word: word,
                                   word_folded: folded.strip.empty? ? nil : folded,
                                   borrowed: true, uncertain: uncertain, relation: "borrowed")
      end

      def cognates(text, state)
        text.scan(COGNATE_BRACKET) do
          Regexp.last_match[:inner].split(/\s*,\s*/).each do |item|
            parts = item.strip.match(COGNATE_ITEM) or next
            word = nfc(parts[:word])
            parts[:labels].scan(/(T|K|M|Tu|Kur)\./).flatten.each do |label|
              code = COGNATE_LABELS.fetch(label)
              folded = Normalize.search_form(word, language: code)
              state[:reflexes] << Nabu::DictionaryReflex.new(
                lang_code: "#{label}.", language: code, word: word,
                word_folded: folded.strip.empty? ? nil : folded, relation: "cognate"
              )
            end
          end
        end
      end

      # --- senses -----------------------------------------------------------

      def read_senses(items, state)
        senses = []
        block = 1
        previous = nil
        items.each_with_index do |item, index|
          next if item.empty? || item == "."

          if tamil?(item)
            see_forward(items, index, state) if previous&.match?(/\bSee\z/)
          else
            cognates(item, state) if senses.empty?
            numbered = item.match(NUMBERED)
            if numbered
              number = numbered[:n].to_i
              block += 1 if senses.any? && number <= senses.last.label.to_i
              senses << sense(numbered[:n], block, numbered[:text])
            elsif senses.empty?
              senses << sense(nil, block, item)
            end
          end
          see_targets(item, state)
          previous = item
        end
        senses
      end

      def sense(label, block, text)
        path = block == 1 ? (label || "1") : "#{ROMAN.fetch(block - 1, block.to_s)}.#{label || 1}"
        gloss = squish(text.gsub(COGNATE_BRACKET, "").sub(/[;.,\s]+\z/, ""))
        Nabu::DictionarySense.new(label: label, path: path, level: 1, gloss: gloss)
      end

      def tamil?(item) = item.match?(/\A[\[(]?\p{Tamil}/)

      def see_targets(item, state)
        item.scan(SEE) do
          match = Regexp.last_match
          kind = match[:kind] == "See" ? "see" : "cf."
          match[:targets].scan(TAMIL_WORD).each do |target|
            state[:crossrefs] << crossref(kind, "#{match[:kind]} #{target}", target)
          end
        end
      end

      # "… See" at the end of an English line: the target opens the Tamil
      # line under it.
      def see_forward(items, index, state)
        target = items[index][/\A#{TAMIL_WORD}/o] or return
        state[:crossrefs] << crossref("see", "See #{target}", target)
      end

      def crossref(kind, label, target)
        target = nfc(target.delete_suffix("-"))
        Nabu::DictionaryCrossref.new(kind: kind, label: nfc(label), target: target,
                                     target_folded: fold(target.gsub(/\d+/, "").delete("-")))
      end

      # --- keys -------------------------------------------------------------

      def romanization(roman)
        text = squish(roman.to_s.sub(/[\s,.;]+\z/, "").delete_suffix("-"))
        text&.match?(/\p{L}/) ? text : nil
      end

      # The lookup key: a verb (its transliteration ends in the stem
      # hyphen, "tāṅku-") by its stem, everything else by the headword with
      # its hyphens, brackets and homograph digits taken out.
      def headword_key(headword, roman)
        base = headword.gsub(/\s*\[[^\]]*\]/, "").delete("()")
        base = base.split("-", 2).first if base.include?("-") && roman.to_s.sub(/[\s,.;]+\z/, "").end_with?("-")
        fold(base.gsub(/\d+/, "").delete("-")) || fold(headword) || headword
      end

      def fold(text)
        folded = Normalize.search_form(text.to_s, language: LANGUAGE).strip
        folded.empty? ? nil : folded
      end

      def nfc(text) = Normalize.nfc(text)

      # The copy's bytes as written (the source's NFC exemption).
      def verbatim(text) = SourceRead.nfc(text, language: LANGUAGE, source: SOURCE)

      def squish(value)
        return nil if value.nil?

        text = nfc(value.to_s).gsub(/\s+/, " ").strip
        text.empty? ? nil : text
      end
    end
  end
end
