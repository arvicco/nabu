# frozen_string_literal: true

require_relative "../normalize"
require_relative "define_ranking"

module Nabu
  module Query
    # The grouped overview of a define lookup (Query::Define#lookup's
    # +matches+): one code path for the command line's overview, the
    # assistants' define record (its +groups+) and the Dictionary screen
    # of `nabu server`.
    #
    # == Words
    #
    # First YOUR WORD — the headwords the typed word reaches by its own
    # fold (case, marks, final sigma, script folds: Define's :exact rule)
    # — then each SIMILAR WORD by name: the headwords a table reached
    # (Define::MATCH_RULES — the Sanskrit stem rule, the Sanskrit
    # form→lemma table, the Tibetan verb table, the LiLa Latin variants),
    # one group per folded headword, each saying which rule reached it.
    # Similar words follow in order of the letters they share with the
    # typed word.
    #
    # == Languages
    #
    # Inside a word, one group per language (its stage apart: Vedic,
    # Buddhist Hybrid Sanskrit), named by Query::RecordLabels. A rule
    # that reads one language (the Sanskrit tables read Sanskrit) reaches
    # that language's shelves only (Define keeps no other row); a row of
    # another language under such a rule would be a LOOK-ALIKE, flagged
    # and set after it, and a word with no row of the rule's own language
    # is never named by that rule's text. Otherwise the order is the
    # closeness of the spelling (DefineRanking.match_grade), one family's
    # languages kept together (the family by its closest language), and a
    # language's stages next to each other.
    #
    # == Senses
    #
    # Inside a language, rows that say the same thing are one row, judged
    # only by the entries' own glosses: two glosses equal once case,
    # marks, punctuation and parenthesised remarks are set aside, or one
    # contained whole-word in the other, are one sense, listing every
    # dictionary that gives it. A sense bank's entries (DefineRanking
    # sense_shelves — each entry one sense) lead; then the senses most
    # dictionaries give; then the rest in rank order (the standard
    # dictionary first). An entry with no
    # usable short gloss shows the first words of its body instead,
    # marked +from_body+ — never a blank row. No meaning is guessed: two
    # glosses the words do not join stay two rows.
    class DefineGroups
      # const: the excerpt length an entry without a short gloss shows — a
      # reading bound on one overview line, not a corpus census.
      EXCERPT_CHARS = 90
      # const: the shortest folded gloss that may join a longer one by
      # containment — "ved" or "c" inside a long article is no agreement.
      CONTAINED_MIN = 4
      # const: a short gloss with fewer letters than this ("c〉", "1〉")
      # is a sense number cut loose, not a gloss: the body speaks instead.
      GLOSS_MIN_LETTERS = 2
      # const: the senses an overview prints per language before counting
      # the rest (the record carries them all).
      SENSES_SHOWN = 4
      # const: dictionaries of one source listed by count instead of by
      # name from this many on ("3 oracc dictionaries").
      SOURCE_COUNT_FROM = 3
      # The languages a rule reads (Define::MATCH_RULES): a table of one
      # language answers for that language only.
      # const: the subtags Define's expansion lanes are gated on — a
      # mirror of SANSKRIT/TIBETAN/LILA language constants there.
      RULE_LANGUAGES = {
        stem: %w[san], form_table: %w[san], verb_table: %w[xct bod otb], spelling_variant: %w[lat]
      }.freeze

      # const: the suffix that names a proto language in a language code —
      # Define's convention, its reconstructions shown with their asterisk.
      PROTO_SUFFIX = "-pro"

      # +entries+ counts the rows grouped; +hidden+ the matched rows a limit
      # held back (0 without one).
      Overview = Data.define(:term, :words, :entries, :languages, :dictionaries, :summary, :hidden) do
        def initialize(hidden: 0, **) = super
      end
      Word = Data.define(:key, :headword, :match, :rule, :languages, :entries, :dictionaries)
      # +kin+ is nil for the language asked for (or when none was named),
      # else the label of the kin shelf the rows came from (Define::Result
      # #kin); such a language stands after the direct ones.
      Language = Data.define(:language, :lect, :language_name, :lect_name, :family, :branch, :look_alike,
                             :senses, :entries, :dictionaries, :urns, :kin) do
        def initialize(kin: nil, **) = super
      end
      Sense = Data.define(:gloss, :from_body, :sense_record, :headwords, :dictionaries, :cited_by, :urns)
      # +matched+ is the lookup's note when the row was reached through a
      # romanization, a transliteration or a final-letter spelling
      # (Define::Result#matched), in words; nil for a headword match.
      Headword = Data.define(:headword, :romanized, :matched)

      # +labels+ answers #names(language, lect:) and #shelf_lects(slugs)
      # (Query::RecordLabels); nil names every language by its code.
      def initialize(labels:, ranking: DefineRanking.default)
        @labels = labels
        @ranking = ranking
      end

      # +limit+ (nil = all) bounds the overview as it bounds the entries:
      # the first +limit+ matched rows in rank order are grouped, the rest
      # counted in +hidden+.
      def build(lookup, limit: nil)
        rows = lookup.matches
        hidden = limit ? [rows.size - limit, 0].max : 0
        rows = rows.first(limit) if limit
        term = lookup.term.to_s
        lects = rows.empty? || @labels.nil? ? {} : @labels.shelf_lects(rows.map { |r| r.fetch(:dictionary_slug) }.uniq)
        words = word_groups(rows, term, lects)
        Overview.new(term: term, words: words, entries: rows.size,
                     languages: words.flat_map(&:languages).map { |l| language_key(l) }.uniq.size,
                     dictionaries: rows.map { |r| r.fetch(:dictionary_slug) }.uniq.size,
                     summary: summary(term, words, rows), hidden: hidden)
      end

      # The first words of an entry's body (+row+: :headword, :body), its
      # leading headword dropped, cut at a word boundary within
      # EXCERPT_CHARS — a sense row's words where the entry has no short
      # gloss, and the define overview line's gloss where its dictionary
      # gives none (Define#overview_line).
      def self.excerpt(row)
        body = row.fetch(:body).to_s.gsub(/\s+/, " ").strip
        head = row.fetch(:headword).to_s
        body = body.delete_prefix(head).sub(/\A[\s,.;:—–-]+/, "") if body.start_with?(head) && body.length > head.length
        return "(the entry has no text)" if body.empty?
        return body if body.length <= EXCERPT_CHARS

        cut = body[0, EXCERPT_CHARS]
        cut = cut[0, cut.rindex(" ")] if cut.rindex(" ").to_i > EXCERPT_CHARS / 2
        "#{cut.rstrip}…"
      end

      private

      # -- words --------------------------------------------------------------------

      def word_groups(rows, term, lects)
        exact, similar = rows.partition { |row| row[:match_rule] == :exact }
        words = []
        words << word(exact, key: fold(term), reference: term, match: "exact", rule: nil, lects: lects) \
          unless exact.empty?
        typed = fold(term)
        similar.group_by { |row| row[:headword_folded] || fold(row.fetch(:headword)) }
               .sort_by { |key, _| [-shared_prefix(key, typed), (key.length - typed.length).abs, key] }
               .each do |key, members|
                 rule = members.first[:match_rule]
                 words << word(members, key: key, reference: key, match: "similar", rule: rule, lects: lects,
                                        term: term)
               end
        words
      end

      def word(rows, key:, reference:, match:, rule:, lects:, term: nil)
        languages = language_groups(rows, reference: reference, rule: rule, lects: lects)
        lead = languages.reject(&:look_alike).first || languages.first
        headword = match == "exact" ? typed_headword(rows, reference) : lead_headword(rows, lead, reference)
        # A rule's text names its language only over a row of it.
        own_rule = rule if languages.any? { |language| !language.look_alike }
        Word.new(key: key, headword: headword, match: match,
                 rule: match == "exact" ? nil : rule_text(own_rule, term),
                 languages: languages, entries: rows.size,
                 dictionaries: rows.map { |r| r.fetch(:dictionary_slug) }.uniq.size)
      end

      # Your word as typed — with its asterisk when every row is a
      # reconstruction.
      def typed_headword(rows, term)
        recon = rows.all? { |row| row.fetch(:language).to_s.end_with?(PROTO_SUFFIX) }
        recon && !term.start_with?("*") ? "*#{term}" : term
      end

      # A similar word's name: the closest spelling among its leading language's
      # rows, a reconstruction with its asterisk.
      def lead_headword(rows, lead, reference)
        pool = rows.select { |row| lead.urns.include?(row.fetch(:urn)) }
        pool = rows if pool.empty?
        best = pool.each_with_index.min_by { |row, i| [DefineRanking.match_grade(reference, row.fetch(:headword)), i] }
        display_headword(best.first)
      end

      RULE_TEXT = {
        stem: "the same Sanskrit word in its other citation form (stem or nominative) of ‘%<term>s’",
        form_table: "the annotated Sanskrit texts read ‘%<term>s’ as a form of this word",
        verb_table: "the Tibetan verb tables give ‘%<term>s’ as a stem of this verb",
        spelling_variant: "the Latin lemma bank gives ‘%<term>s’ as a spelling of this word"
      }.freeze
      private_constant :RULE_TEXT

      def rule_text(rule, term)
        format(RULE_TEXT.fetch(rule, "the same letters as ‘%<term>s’ once marks are set aside"), term: term)
      end

      # -- languages ------------------------------------------------------------------

      def language_groups(rows, reference:, rule:, lects:)
        read = RULE_LANGUAGES[rule]
        groups = rows.group_by do |row|
          lect = lects[row.fetch(:dictionary_slug)]
          names = names(row.fetch(:language), lect)
          [names[:language_name] || row.fetch(:language), names[:lect_name]]
        end
        built = groups.map do |_, members|
          language_group(members, lects: lects, read: read)
        end
        order(built, rows, reference)
      end

      def language_group(members, lects:, read:)
        lead = members.first
        lect = lects[lead.fetch(:dictionary_slug)]
        names = names(lead.fetch(:language), lect)
        look_alike = read ? !read.include?(primary(lead.fetch(:language))) : false
        Language.new(language: lead.fetch(:language), lect: lect,
                     language_name: names[:language_name], lect_name: names[:lect_name],
                     family: names[:family], branch: names[:branch], look_alike: look_alike,
                     senses: senses(members), entries: members.size,
                     dictionaries: members.map { |r| r.fetch(:dictionary_slug) }.uniq,
                     urns: members.map { |r| r.fetch(:urn) }, kin: lead[:kin])
      end

      # The rule's own language first, look-alikes after; inside each,
      # families by their closest language (one family's languages
      # together), inside a family the languages by closeness, a
      # language's stages together (the plain language first). Ties fall
      # to the dictionary rank.
      def order(groups, rows, reference)
        grade = rows.to_h { |r| [r.fetch(:urn), DefineRanking.match_grade(reference, r.fetch(:headword))] }
        rank = rows.each_with_index.to_h { |r, i| [r.fetch(:urn), i] }
        best = ->(g) { [g.urns.map { |u| grade.fetch(u) }.min, g.urns.map { |u| rank.fetch(u) }.min] }
        base = ->(g) { [g.look_alike ? 1 : 0, g.language_name || g.language] }
        family = ->(g) { [g.look_alike ? 1 : 0, g.family || base.call(g).last] }
        family_best = groups.group_by(&family).transform_values { |gs| gs.map(&best).min }
        base_best = groups.group_by(&base).transform_values { |gs| gs.map(&best).min }
        groups.sort_by do |g|
          [g.look_alike ? 1 : 0, g.kin ? 1 : 0, family_best.fetch(family.call(g)), family.call(g).last,
           base_best.fetch(base.call(g)), base.call(g).last, g.lect_name ? 1 : 0, g.lect_name.to_s]
        end
      end

      def names(language, lect)
        return {} unless @labels

        @labels.names(language, lect: lect)
      end

      def language_key(group) = [group.language_name || group.language, group.lect_name]

      def primary(language) = language.to_s.split(%r{[-:/]}).first

      # -- senses -----------------------------------------------------------------------

      Item = Struct.new(:row, :text, :folded, :from_body, :sense_record, :rank)
      private_constant :Item

      def senses(members)
        items = members.each_with_index.map { |row, i| item(row, i) }
        clusters = []
        items.each do |item|
          home = clusters.find { |cluster| cluster.any? { |other| agree?(item, other) } }
          home ? home << item : clusters << [item]
        end
        clusters.sort_by { |cluster| sense_key(cluster) }.map { |cluster| sense(cluster) }
      end

      def item(row, rank)
        gloss = row[:gloss].to_s.gsub(/\s+/, " ").strip
        from_body = gloss.scan(/\p{L}/).size < GLOSS_MIN_LETTERS
        text = from_body ? excerpt(row) : gloss
        Item.new(row, text, fold(text), from_body, @ranking.sense_shelf?(row.fetch(:dictionary_slug)), rank)
      end

      # Two rows agree when their glosses are equal once folded, or one is
      # contained whole-word in the other; a body excerpt agrees only with
      # an equal excerpt.
      def agree?(item, other)
        return item.folded == other.folded if item.from_body || other.from_body
        return true if item.folded == other.folded
        # Two entries of a sense bank are two senses by the bank's own division.
        return false if item.sense_record && other.sense_record

        short, long = [item.folded, other.folded].sort_by(&:length)
        short.length >= CONTAINED_MIN && " #{long} ".include?(" #{short} ")
      end

      def sense_key(cluster)
        [cluster.any?(&:sense_record) ? 0 : 1, -cluster.map { |i| i.row.fetch(:dictionary_slug) }.uniq.size,
         cluster.map(&:rank).min]
      end

      # The row's words: a sense bank's own gloss, else the longest gloss —
      # the one holding the others' words, so merging loses none of them.
      def sense(cluster)
        shown = cluster.find(&:sense_record) || cluster.min_by { |i| [-i.folded.length, i.rank] }
        dictionaries = cluster.map { |i| i.row.fetch(:dictionary_slug) }.uniq
        Sense.new(gloss: shown.text, from_body: cluster.all?(&:from_body),
                  sense_record: cluster.any?(&:sense_record),
                  headwords: cluster.map { |i| headword(i.row) }.uniq,
                  dictionaries: dictionaries, cited_by: cited_by(cluster),
                  urns: cluster.map { |i| i.row.fetch(:urn) })
      end

      # The dictionaries giving a sense, those of one source counted from
      # SOURCE_COUNT_FROM on.
      def cited_by(cluster)
        pairs = cluster.map { |i| [i.row.fetch(:source_slug), i.row.fetch(:dictionary_slug)] }.uniq
        pairs.group_by(&:first).flat_map do |source, own|
          own.size >= SOURCE_COUNT_FROM ? ["#{own.size} #{source} dictionaries"] : own.map(&:last)
        end.join(", ")
      end

      # The matched headword in its own script, with the Latin spelling
      # the shelf files it under when the headword has no Latin letters.
      def headword(row)
        shown = display_headword(row)
        folded = row[:headword_folded].to_s
        latin = !shown.match?(/\p{Latin}/) && folded.match?(/\p{Latin}/) && !folded.match?(/[^\p{Latin}\P{L}]/)
        Headword.new(headword: shown, romanized: latin ? folded : nil, matched: row[:matched])
      end

      def display_headword(row)
        headword = row.fetch(:headword)
        recon = row.fetch(:language).to_s.end_with?(PROTO_SUFFIX) && !headword.start_with?("*")
        recon ? "*#{headword}" : headword
      end

      # The first words of the entry's body, its leading headword dropped,
      # cut at a word boundary within EXCERPT_CHARS.
      def excerpt(row) = self.class.excerpt(row)

      # -- folding ------------------------------------------------------------------------

      def fold(text)
        DefineRanking.bare(text.to_s.gsub(/\([^)]*\)/, " ")).gsub(/[^\p{L}\p{N}]+/, " ").strip
      end

      def shared_prefix(left, right)
        left.each_char.zip(right.each_char).take_while { |a, b| a == b }.size
      end

      # -- the count line -------------------------------------------------------------------

      def summary(term, words, rows)
        return "no dictionary holds ‘#{term}’" if rows.empty?

        dictionaries = rows.map { |r| r.fetch(:dictionary_slug) }.uniq.size
        parts = []
        exact = words.find { |w| w.match == "exact" }
        if exact
          parts << "your word #{exact.headword} in #{languages_phrase(exact.languages)} " \
                   "(#{count(exact.entries, 'entry', 'entries')})"
        end
        similar = words.reject { |w| w.match == "exact" }
        unless similar.empty?
          langs = similar.flat_map(&:languages).map { |l| language_key(l) }.uniq
          entries = similar.sum(&:entries)
          named = similar.map(&:headword).join(", ")
          lead = similar.size == 1 ? "1 similar word, #{named}," : "#{similar.size} similar words — #{named} —"
          parts << "#{lead} in #{count(langs.size, 'language', 'languages')} (#{count(entries, 'entry', 'entries')})"
        end
        lead = exact ? "" : "no dictionary spells ‘#{term}’ itself; "
        "#{count(rows.size, 'entry', 'entries')} in #{count(dictionaries, 'dictionary', 'dictionaries')}: " \
          "#{lead}#{parts.join('; ')}."
      end

      def languages_phrase(languages)
        names = languages.map { |l| l.lect_name || l.language_name || l.language }.uniq
        names.size <= 3 ? names.join(", ") : count(names.size, "language", "languages")
      end

      def count(number, one, many) = "#{number} #{number == 1 ? one : many}"
    end
  end
end
