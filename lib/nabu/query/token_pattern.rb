# frozen_string_literal: true

require "strscan"

require_relative "../errors"
require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "morph_facets"
require_relative "token_view"

module Nabu
  module Query
    # The token query's pattern (`search --tokens`): the bracket notation
    # corpus linguists know from CQP, Sketch Engine and the corpus query
    # language of most concordancers — one bracket per word, the words
    # adjacent in the sentence:
    #
    #   [lemma="sa" & case="dat"] [pos="NOUN"]
    #
    # == One position
    #
    # A bracket holds conditions on one word, joined by & (and), | (or)
    # and ! (not), grouped with parentheses; [] is any word. A condition is
    # NAME="value" or NAME!="value":
    #
    # - word (or form): the word as written. A plain value folds both
    #   sides the way every text search folds (accents and case optional:
    #   "LIUGNAPRAUFETUM" finds liugnapraufetum).
    # - lemma: the dictionary form, folded both sides as `search --lemma`
    #   folds it.
    # - pos: a Universal Dependencies part of speech (NOUN, VERB, ADJ, DET,
    #   PRON, ADP …), either case (Query::TokenView maps PROIEL and AGDT tags
    #   onto it).
    # - tag: the treebank's own part-of-speech tag, verbatim (Nb, V-,
    #   v3saia---).
    # - a morphological feature, in the names of `--morph` (case, number,
    #   gender, person, tense, mood, voice, …; KNOWN_FEATURES), its value
    #   lowercased with the same aliases (pl → plur, sg → sing). A token
    #   whose analysis is ambiguous matches when one of its readings
    #   satisfies the whole bracket.
    #
    # A value holding a regular-expression character (. * + ? [ ] ( ) { }
    # | ^ $ \) is a regular expression over the WHOLE stored value — the
    # CQP rule — read as written (no fold); %c after the closing quote
    # makes it ignore case: [lemma="liugna.*"], [word="Iesu.*"%c]. A
    # backslash escapes a character (a lemma written with a star is
    # [lemma="braiþs\*"]), \" a quote.
    #
    # == A sequence
    #
    # Up to MAX_POSITIONS brackets, each the next word of the same sentence
    # (a passage: the treebanks store one sentence per passage), so a match
    # never runs across a sentence boundary. At least one bracket must hold
    # a condition. Repetition ({n,m}), named anchors and the head and
    # relation of the dependency tree are not part of this notation yet.
    module TokenPattern
      # A malformed pattern or an unknown name: the reader's to fix, so the
      # surfaces report it as a usage error.
      class Error < Nabu::Error; end

      # const: the notation's bound on a sequence — a short pattern, so a
      # walk stays a pass over each sentence, never a search of its subsets
      MAX_POSITIONS = 6

      # The word attributes (the feature names follow).
      # const: the notation's attribute names — code, not a corpus census
      WORD_ATTRIBUTES = %w[word lemma pos tag].freeze
      ATTRIBUTE_ALIASES = { "form" => "word" }.freeze

      # The morphological feature names a condition may use: the Universal
      # Dependencies universal features; the names the morphology façade
      # adds for the Semitic and Egyptian tagsets (state, stem,
      # conjugation); and the language-specific UD features the held
      # treebanks carry, censused over the 71 UD treebank samples in
      # test/fixtures/ud (2026-12-30; layered features such as
      # Number[psor] are not in the notation, and UD's language-specific
      # Form is not either — form is word's other name here).
      # const: UD's documented feature inventory plus a dated census of held samples
      KNOWN_FEATURES = (
        %w[prontype numtype poss reflex foreign abbr typo extpos gender animacy nounclass number case
           definite deixis deixisref degree verbform mood tense aspect voice evident polarity person polite
           clusivity] +
        %w[state stem conjugation] +
        %w[inflclass adptype nametype compound numform advtype nounbase hebbinyan style subcat analyt variant
           parttype strength clitic rel pronclass verbstem puncttype derivation verbclass nomzr verbtype
           statprep connegative proper int conjug partform infform numvalue nountype nonfoc emph position
           prefix subordinative ventive nominal nisba conjtype red punctside priv negationtype intens incorp
           dev corf]
      ).uniq.freeze

      # A value carrying any of these is a regular expression.
      REGEX_CHARS = /[.*+?\[\](){}|^$\\]/

      # One condition: +name+ (a WORD_ATTRIBUTES name or a feature),
      # +negated+ (!=), +value+ (as typed, or canonical for a feature) and
      # +regex+ (a Regexp, or nil for a plain value).
      Condition = Data.define(:name, :negated, :value, :regex) do
        def holds?(view, reading, folds)
          result = regex ? pattern_hit?(view, reading) : value_hit?(view, reading, folds)
          negated ? !result : result
        end

        def literal_lemma? = name == "lemma" && !negated && regex.nil?

        private

        def value_hit?(view, reading, folds)
          case name
          when "word" then view.folded_word == folds.word(value, view.language)
          when "lemma" then view.folded_lemmas.include?(folds.lemma(value, view.language))
          when "pos" then view.pos.include?(value)
          when "tag" then view.tag == value
          else reading.fetch(name, []).include?(value)
          end
        end

        def pattern_hit?(view, reading)
          values = case name
                   when "word" then [view.word]
                   when "lemma" then view.lemmas
                   when "pos" then view.pos
                   when "tag" then [view.tag].compact
                   else reading.fetch(name, [])
                   end
          values.any? { |stored| regex.match?(stored) }
        end
      end

      # Conjunction, disjunction and negation of conditions.
      All = Data.define(:parts) do
        def holds?(view, reading, folds) = parts.all? { |part| part.holds?(view, reading, folds) }
      end
      Any = Data.define(:parts) do
        def holds?(view, reading, folds) = parts.any? { |part| part.holds?(view, reading, folds) }
      end
      Not = Data.define(:part) do
        def holds?(view, reading, folds) = !part.holds?(view, reading, folds)
      end

      # The query side's folds, memoized per (value, language): a value is
      # folded once per language however many tokens it is compared with.
      class Folds
        def initialize
          @words = {}
          @lemmas = {}
        end

        def word(value, language)
          @words[[value, language]] ||= Normalize.search_form(value, language: language)
        end

        def lemma(value, language)
          @lemmas[[value, language]] ||= LemmaKeys.fold(value, language: language)
        end
      end

      # One bracket: +node+ is its condition tree, nil for [] (any word).
      Position = Data.define(:node) do
        # Does the word +view+ satisfy this bracket? With morphology, one
        # reading must satisfy the whole tree (so "masc acc | neut nom"
        # never answers masc and nom together); a word with none is read
        # with no features.
        def match?(view, folds = Folds.new)
          return true if node.nil?

          readings = view.readings
          (readings.empty? ? [{}] : readings).any? { |reading| node.holds?(view, reading, folds) }
        end

        def any? = node.nil?
      end

      # A parsed pattern: the +text+ as given and its +positions+.
      Pattern = Data.define(:text, :positions) do
        def size = positions.size

        # The lemmas every match must carry: each plain lemma="…" of a
        # bracket's top-level conjunction, in pattern order. The walk reads
        # only the passages the lemma index lists for the rarest of them
        # (Query::TokenSearch).
        def anchor_lemmas
          positions.flat_map do |position|
            node = position.node
            conditions = case node
                         when Condition then [node]
                         when All then node.parts.grep(Condition)
                         else []
                         end
            conditions.select(&:literal_lemma?).map(&:value)
          end
        end

        # The first of #anchor_lemmas, nil when there is none.
        def anchor_lemma = anchor_lemmas.first
      end

      module_function

      # Parse +text+ into a Pattern, or raise Error saying what is wrong.
      def parse(text)
        source = text.to_s.strip
        raise Error, "empty token pattern — give one bracket per word, e.g. [lemma=\"sa\" & case=\"dat\"]" if
          source.empty?

        Parser.new(source).pattern
      end

      # The names a condition may use, for the unknown-name answer.
      def known_names = WORD_ATTRIBUTES + KNOWN_FEATURES

      # A recursive-descent reader over the pattern text.
      class Parser
        def initialize(text)
          @text = text
          @scanner = StringScanner.new(text)
        end

        def pattern
          positions = []
          loop do
            skip_space
            break if @scanner.eos?

            fail_at("each word of the pattern is a bracket: [lemma=\"…\"]") unless @scanner.scan("[")
            positions << position
            if positions.size > MAX_POSITIONS
              raise Error, "a token pattern holds at most #{MAX_POSITIONS} brackets (words)"
            end
          end
          if positions.all?(&:any?)
            raise Error, "a token pattern needs at least one condition (a bracket such as [pos=\"NOUN\"])"
          end

          Pattern.new(text: @text, positions: positions.freeze)
        end

        private

        def position
          skip_space
          return Position.new(node: nil) if @scanner.scan("]")

          node = disjunction
          skip_space
          fail_at("expected a closing ] after the conditions") unless @scanner.scan("]")
          Position.new(node: node)
        end

        def disjunction
          parts = [conjunction]
          parts << conjunction while space_then?(/\|/)
          parts.size == 1 ? parts.first : Any.new(parts: parts.freeze)
        end

        def conjunction
          parts = [unary]
          parts << unary while space_then?(/&/)
          parts.size == 1 ? parts.first : All.new(parts: parts.freeze)
        end

        def unary
          skip_space
          return Not.new(part: unary) if @scanner.scan(/!(?!=)/)

          if @scanner.scan("(")
            node = disjunction
            fail_at("expected a closing )") unless space_then?(/\)/)
            return node
          end
          condition
        end

        def condition
          skip_space
          name = @scanner.scan(/[A-Za-z_]+/) or fail_at("expected a name such as lemma, pos or case")
          name = canonical_name(name.downcase)
          skip_space
          operator = @scanner.scan(/!=|=/) or fail_at("expected = or != after #{name}")
          skip_space
          value = quoted_value
          flag = @scanner.scan("%c")
          build_condition(name, operator == "!=", value, ignore_case: !flag.nil?)
        end

        def canonical_name(name)
          name = ATTRIBUTE_ALIASES.fetch(name, name)
          return name if WORD_ATTRIBUTES.include?(name) || KNOWN_FEATURES.include?(name)

          raise Error, "unknown attribute #{name.inspect} — the token query reads: " \
                       "#{WORD_ATTRIBUTES.join(', ')} (form is word's other name), and the morphological " \
                       "features #{KNOWN_FEATURES.join(', ')}"
        end

        def quoted_value
          quote = @scanner.scan(/["']/) or fail_at("expected a quoted value")
          value = +""
          until @scanner.scan(/#{quote}/)
            raise Error, "unterminated value in #{@text.inspect} — close it with #{quote}" if @scanner.eos?

            # \" (or \') is the quote itself; any other backslash stays, so
            # \* is a literal star inside a regular expression.
            value << (@scanner.scan(/\\#{quote}/) ? quote : @scanner.getch)
          end
          Normalize.nfc(value)
        end

        def build_condition(name, negated, value, ignore_case:)
          raise Error, "an empty value for #{name} — give a value, or [] for any word" if value.empty?

          if value.match?(REGEX_CHARS)
            regex = compile(value, ignore_case: ignore_case)
            return Condition.new(name: name, negated: negated, value: value, regex: regex)
          end
          regex = (compile(Regexp.escape(value), ignore_case: true) if ignore_case)
          Condition.new(name: name, negated: negated, value: canonical_value(name, value), regex: regex)
        end

        def compile(source, ignore_case:)
          Regexp.new("\\A(?:#{source})\\z", ignore_case ? Regexp::IGNORECASE : nil)
        rescue RegexpError => e
          raise Error, "not a regular expression: #{source.inspect} (#{e.message})"
        end

        def canonical_value(name, value)
          case name
          when "word", "lemma", "tag" then value
          when "pos" then value.upcase
          else
            lowered = value.downcase
            MorphFacets::VALUE_ALIASES.fetch(lowered, lowered)
          end
        end

        def skip_space = @scanner.skip(/\s+/)

        def space_then?(pattern)
          skip_space
          !@scanner.scan(pattern).nil?
        end

        def fail_at(message)
          raise Error, "#{message} (at character #{@scanner.pos + 1} of #{@text.inspect})"
        end
      end
    end
  end
end
