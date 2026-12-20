# frozen_string_literal: true

module Nabu
  module Query
    # Wildcard patterns in a search query, read honestly: what each search
    # lane CAN do with a pattern, and a plain refusal for what it cannot —
    # never a silent rewrite into a different query.
    #
    # == Why this exists
    #
    # The word index (passages_fts, unicode61) matches whole words and,
    # with a trailing *, word BEGINNINGS (FTS5 prefix queries). It has no
    # way to reach a word's END or middle: a leading * is an FTS5 syntax
    # error, and the literal-quoting retry that rescues hyphenated words
    # then tokenized "*λογια" to the plain word λογια — a suffix search
    # silently became a whole-word search for a different word. The same
    # retry turned "λ.γος" into the two-word phrase "λ γος", and "λ?γος"
    # likewise. Suffix and infix fragments ARE reachable through the
    # trigram fragment index (Query::Fuzzy, `search --fuzzy`), but that
    # index covers only the documentary sources flagged `fuzzy_index`
    # (papyri and inscriptions), and no index of distinct word forms
    # exists that could expand a suffix library-wide without scanning the
    # term dictionary (fts5vocab over the whole index — not a desk-speed
    # read). So word search REFUSES these patterns and names what works;
    # fragment search runs suffix/prefix anchors over its own index.
    #
    # == The grammar
    #
    # Word search: a trailing * (θεολογ*) is a prefix and stays the FTS5
    # prefix query it always was. Anything else — a leading * (*λογια),
    # a * inside a word (λ*γος, *λογ*), a ? followed by a letter (λ?γος)
    # or a dot between letters (λ.γος) — is a pattern the word index
    # cannot answer, refused by #word_refusal.
    #
    # Fragment search: `*x` = x at the END of a word, `x*` = x at the
    # START of a word, `*x*` or plain `x` = x anywhere (the fragment
    # default). A * elsewhere, a ? or a dot pattern is refused by
    # #fragment.
    #
    # Abbreviation dots stay plain text: a token whose dot-separated parts
    # are all at most two letters (D.M., H.S.E.) is an epigraphic
    # abbreviation, never a pattern — searched exactly as before.
    module Pattern
      # A pattern the lane cannot answer; the message says what IS supported.
      class Unsupported < Nabu::Error; end

      # A fragment-search pattern: the literal +core+ and where it must sit
      # in a word (:start, :end, or nil = anywhere), plus the one-line
      # +note+ the surface prints when a * was read as an anchor (nil when
      # the fragment carried no *).
      Fragment = Data.define(:core, :anchor, :note)

      LETTER = /\p{L}/
      SINGLE_WILDCARD = /\?\p{L}/
      PATTERN_DOT = /\p{L}\.\p{L}/
      # const: an abbreviation part is at most this many letters (D.M., H.S.E., IMP.CAES needs spaces)
      ABBREVIATION_PART = 2
      # FTS5 syntax that may wrap a word token: phrase quotes, grouping
      # parentheses, the ^ initial-token anchor.
      TOKEN_WRAPPERS = /\A[("^]+|[)"]+\z/

      SUPPORTED = "Word search matches whole words, or word beginnings with a trailing * " \
                  "(%<core>s* = words beginning with %<core>s); it cannot match the end or the " \
                  "middle of a word."
      FRAGMENT_ROUTE = "Fragment search can — %<call>s \"*%<core>s\" (words ending in %<core>s) " \
                       "or \"%<core>s\" (anywhere in a word) — but only over the documentary " \
                       "sources its fragment index covers (papyri and inscriptions; %<lists>s), " \
                       "not the literary corpus."
      # How each surface spells the fragment lane, and where it lists the
      # fragment index's sources.
      FRAGMENT_CALL = {
        cli: { call: "search --fuzzy", lists: "--fuzzy lists them" },
        mcp: { call: "fuzzy: true with query", lists: "its coverage lists them" }
      }.freeze
      NO_REGEX = "Single-character wildcards (? or .) and regular expressions are not supported."

      module_function

      # The refusal message for a word-search +query+ that carries a
      # pattern the word index cannot answer, or nil when every token is a
      # plain word or a trailing-* prefix. Pure — no DB — so a surface can
      # refuse before opening anything (the word_refusal_for precedent).
      # +surface+ (:cli or :mcp) spells the fragment-lane pointer the way
      # that surface takes it.
      def word_refusal(query, surface: :cli)
        token, kind = first_pattern(query)
        return nil unless token

        core = token.delete("*")
        lead = "#{token.inspect} is #{description(kind, core)}."
        example = %i[suffix infix].include?(kind) ? core : token[/\A\p{L}+/] || core
        route = if %i[suffix infix].include?(kind)
                  " #{format(FRAGMENT_ROUTE, core: core, **FRAGMENT_CALL.fetch(surface))}"
                else
                  ""
                end
        "#{lead} #{format(SUPPORTED, core: example)}#{route} #{NO_REGEX}"
      end

      # The fragment-search reading of +text+ (a Fragment), or raise
      # Unsupported for a pattern the fragment index cannot answer.
      def fragment(text)
        text = text.to_s
        leading = text.start_with?("*")
        trailing = text.end_with?("*")
        core = text.sub(/\A\*+/, "").sub(/\*+\z/, "")
        refuse_fragment!(text, core)
        anchor = if leading && !trailing then :end
                 elsif trailing && !leading then :start
                 end
        Fragment.new(core: core, anchor: anchor, note: fragment_note(text, core, anchor, leading || trailing))
      end

      def refuse_fragment!(text, core)
        kind = if core.include?("*") then :inner_star
               else
                 core.split.filter_map { |token| dot_or_single(token) }.first
               end
        return unless kind

        raise Unsupported,
              "#{text.inspect} is #{description(kind, core.delete('*'))}. Fragment search supports " \
              "*x (x at the end of a word), x* (x at the start of a word) and x or *x* (x anywhere). " \
              "#{NO_REGEX}"
      end

      def fragment_note(text, core, anchor, starred)
        return nil unless starred

        where = { end: "at the end of a word", start: "at the start of a word" }.fetch(anchor, "anywhere in a word")
        "pattern #{text.inspect}: the fragment #{core.inspect} #{where}"
      end

      # [token, kind] for the first token of +query+ that is a pattern
      # (kinds: :suffix, :infix, :inner_star, :single, :dot), or nil.
      def first_pattern(query)
        query.to_s.split.each do |raw|
          token = raw.gsub(TOKEN_WRAPPERS, "")
          kind = star_kind(token) || dot_or_single(token)
          return [token, kind] if kind
        end
        nil
      end

      def star_kind(token)
        stem = token.sub(/\*+\z/, "")
        return nil unless stem.include?("*")
        return :suffix if stem.start_with?("*") && !stem.delete_prefix("*").include?("*") && stem == token
        return :infix if stem.start_with?("*") && token.end_with?("*") && !stem.sub(/\A\*+/, "").include?("*")

        :inner_star
      end

      def dot_or_single(token)
        return :single if token.match?(SINGLE_WILDCARD)
        return :dot if token.match?(PATTERN_DOT) && !abbreviation?(token)

        nil
      end

      def abbreviation?(token)
        token.split(".").reject(&:empty?).all? { |part| part.length <= ABBREVIATION_PART }
      end

      def description(kind, core)
        case kind
        when :suffix then "a suffix pattern (words ending in #{core.delete('*')})"
        when :infix then "an infix pattern (#{core} anywhere inside a word)"
        when :inner_star then "a pattern with a * inside a word"
        when :single then "a pattern with a single-character wildcard (?)"
        when :dot then "a pattern with a dot inside a word (for punctuated text, separate the parts with spaces)"
        end
      end
    end
  end
end
