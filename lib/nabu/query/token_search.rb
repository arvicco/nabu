# frozen_string_literal: true

require "json"

require_relative "../errors"
require_relative "../lemma_keys"
require_relative "../store/indexer"
require_relative "catalog_join"
require_relative "language_aliases"
require_relative "language_stage"
require_relative "token_pattern"
require_relative "token_view"

module Nabu
  module Query
    # The token query (`search --tokens '[…] […]' --lang L`): every place
    # in one language's — or one source's — annotated sentences where a
    # word, or a short run of adjacent words, satisfies a bracket pattern
    # (Query::TokenPattern) over the stored token annotations: word form,
    # lemma, part of speech, the treebank's own tag and the morphology,
    # read through one reader (Query::TokenView) whatever family wrote
    # them. A hit is one match: the passage, the matched words cut from
    # the passage text as written, the words around them, and each matched
    # word's lemma, part of speech and decoded morphology.
    #
    # == How it reads, and what bounds it
    #
    # The token annotations live in each passage's annotations_json; the
    # only index over them is the lemma index (Store::Indexer, the passage
    # ids per folded lemma). So:
    #
    # - A pattern with a plain lemma in a bracket's top-level conjunction
    #   (TokenPattern::Pattern#anchor_lemma) reads only the passages the
    #   lemma index lists for that lemma (and language) — a lemma's
    #   attestations, the cost of `search --lemma … --morph …`.
    # - Any other pattern walks the scope's passages in passage order — one
    #   language's (the passages' language index) or one source's — reading
    #   and decoding their annotations TOKEN_SLICE at a time, as `search
    #   --morph` without a lemma does. The scope is required.
    #
    # Either way the page stops the walk once it is full, so a common
    # pattern costs a page; a rare one walks further. The walk reads at
    # most +ceiling+ passages (WALK_CEILING; nil reads every one — `--scan`)
    # and says so when it stops there (#incomplete_hint), and a total read
    # to the ceiling is a floor (Total#complete false). Gothic's few
    # thousand annotated sentences are read whole in a second or two;
    # a language with hundreds of thousands (Ancient Greek, Latin) meets
    # the ceiling on a rare pattern. What would make the walk an index
    # read is written in docs/token-query.md (a token-feature postings
    # table, built at a full rebuild) — not built.
    #
    # The head and relation of the dependency tree are not read yet: the
    # pattern's conditions are word-level, and #passage_matches is the
    # seam a relation condition will widen.
    class TokenSearch
      include CatalogJoin

      # One matched word: its form, its first lemma, its UPOS alternatives
      # ("/"-joined), its own tag and its decoded morphology.
      Word = Data.define(:form, :lemma, :pos, :tag, :morph)

      # One match. +left+ / +match+ / +right+ cut the passage text as
      # written around the matched words (or, when the words cannot be
      # found in it in order, the tokens' forms spaced); +words+ the
      # matched Word values; +tier+ the passage's lemma tier ("gold" or
      # "silver" — automatic annotation is labelled, never mistaken for
      # verified).
      # +ref+ the passage's reference as the treebank stores it (TokenView#ref
      # of the matched words, "first–last" when they differ; else a
      # passage-level "citation" annotation), nil when nothing stored names
      # one.
      Hit = Data.define(:urn, :language, :license_class, :document_title, :credit, :source, :text,
                        :left, :match, :right, :words, :tier, :ref)

      # A total: +matches+ and the distinct +passages+ holding them, the
      # passages +read+, and whether the walk read the whole scope.
      Total = Data.define(:matches, :passages, :read, :complete)

      # const: engine knob — passages read per catalog probe (the lemma
      # search's token pass grain)
      TOKEN_SLICE = 500

      # const: engine knob — the walk's first catalog probe (#walk), so a
      # page found in the scope's first sentences pays for a few dozen
      FIRST_PROBE = 32

      # const: engine knob — the passages a walk reads before it stops and
      # says so; sized so a walk over a large language ends in seconds
      WALK_CEILING = 50_000

      # const: engine knob — anchored ids kept to a source per catalog probe
      SOURCE_PROBE = 5_000

      # const: display — characters of context kept on each side of a match
      CONTEXT_CHARS = 60

      # Why the last run read what it read: :lemma (the lemma index's
      # passages) or :scope (the language's or source's passages).
      attr_reader :read_by

      # nil, or the sentence saying the last walk stopped at its ceiling.
      attr_reader :incomplete_hint

      # The candidate passages the last #run read before its page was full
      # (or the scope ended, or the ceiling cut it).
      attr_reader :passages_read

      def initialize(catalog:, fulltext:, token_slice: TOKEN_SLICE)
        @catalog = catalog
        @fulltext = fulltext
        @token_slice = token_slice
      end

      # The first +limit+ matches of +text+ (a TokenPattern) in passage
      # order, in +lang+ or +source+ (one is required), under +license+;
      # +exclude+ drops the licence classes held out (the assistant's
      # default view).
      def run(text, lang: nil, source: nil, license: nil, limit: 20, ceiling: WALK_CEILING, exclude: [])
        pattern = prepare(text, lang: lang, source: source)
        hits = []
        return hits if limit <= 0

        @passages_read, = walk(pattern, lang: lang, source: source, license: license, ceiling: ceiling,
                                        exclude: exclude) do |hit|
          hits << hit
          :stop if hits.size >= limit
        end
        hits
      end

      # Every match in the scope, counted (the walk reads to +ceiling+).
      def count(text, lang: nil, source: nil, license: nil, ceiling: WALK_CEILING, exclude: [])
        pattern = prepare(text, lang: lang, source: source)
        matches = 0
        passages = Set.new
        read, complete = walk(pattern, lang: lang, source: source, license: license, ceiling: ceiling,
                                       exclude: exclude) do |hit|
          matches += 1
          passages << hit.urn
          nil
        end
        Total.new(matches: matches, passages: passages.size, read: read, complete: complete)
      end

      private

      def prepare(text, lang:, source:)
        @anchor_ids = nil
        @incomplete_hint = nil
        @read_by = nil
        raise Nabu::Error, "a token pattern needs a language or a source to walk (--lang or --source)" unless
          lang || source
        raise Nabu::Error, LanguageStage.refusal(lang) if LanguageStage.staged?(lang)

        TokenPattern.parse(text)
      end

      # Walk the candidates, yielding each hit; the block answers :stop to
      # end the walk. Returns [passages read, whole scope read?].
      #
      # The catalog is probed FIRST_PROBE passages first, each probe four
      # times the last up to TOKEN_SLICE: a probe costs about a millisecond
      # a passage (the visibility rules' edition checks), so a page found in
      # the scope's first sentences reads a few dozen of them, not 500.
      def walk(pattern, lang:, source:, license:, ceiling:, exclude:, &)
        @walk = { folds: TokenPattern::Folds.new, read: 0, probe: [FIRST_PROBE, @token_slice].min,
                  pending: [], filters: { lang: lang, source: source, license: license }, pattern: pattern,
                  ceiling: ceiling, exclude: exclude }
        candidate_slices(pattern, lang: lang, source: source) do |slice|
          @walk[:pending].concat(slice)
          while @walk[:pending].size >= @walk[:probe]
            outcome = walk_probe(@walk[:pending].shift(@walk[:probe]), &)
            return outcome if outcome
          end
        end
        outcome = walk_probe(@walk[:pending], &) unless @walk[:pending].empty?
        outcome || [@walk[:read], true]
      end

      # Read one probe of candidate ids; [read, false] when the walk ends
      # here (the page is full, or the ceiling is reached), else nil.
      def walk_probe(ids)
        state = @walk
        read = state[:read]
        ceiling = state[:ceiling]
        ids = ids.first(ceiling - read) if ceiling
        rows = annotated_rows(ids, **state[:filters])
        tiers = passage_tiers(ids)
        ids.each_with_index do |id, index|
          row = rows[id]
          next unless row && !state[:exclude].include?(row[:license_class])

          hits = passage_matches(row, state[:pattern], state[:folds], tier: tiers[id])
          return [read + index + 1, false] if hits.any? { |hit| yield(hit) == :stop }
        end
        state[:read] = read += ids.size
        state[:probe] = [state[:probe] * 4, @token_slice].min
        return nil unless ceiling && read >= ceiling

        @incomplete_hint = "the walk read the first #{read} #{read == 1 ? 'passage' : 'passages'} of the scope " \
                           "in passage order and stopped — later passages were not read (--scan reads them all)"
        [read, false]
      end

      # The candidate passage ids, a slice at a time, in passage order: the
      # anchor lemma's passages from the lemma index, or the scope's — a
      # source's document by document (the narrower read when a language
      # is given too; the catalog then keeps that language's), else the
      # language's.
      #
      # The anchor is the RAREST plain lemma of the pattern (the fewest
      # passages in the index), and under --source the lemma's passages are
      # first kept to that source's documents — so the walk's ceiling is
      # spent on passages of the scope, never on a common lemma's
      # attestations elsewhere (`[lemma="ἐν"] [lemma="ἀρχή"] --source
      # proiel` once read 50,000 Greek passages of other sources first and
      # answered no matches). A lemma the index lists nowhere is walked for
      # instead: the index cannot answer it, so the bounded walk does.
      def candidate_slices(pattern, lang:, source:, &)
        anchor = (rarest_anchor(pattern.anchor_lemmas, lang) if lemma_index?)
        if anchor
          @read_by = :lemma
          return anchored_slices(anchor, lang, source, &)
        end

        @read_by = :scope
        return source_slices(source, lang, &) if source

        last = 0
        loop do
          ids = language_ids(lang, after: last)
          break if ids.empty?

          last = ids.last
          yield ids
        end
      end

      def lemma_index?
        !@fulltext.nil? && @fulltext.table_exists?(Store::Indexer::LEMMA_TABLE)
      end

      # The lemma of +lemmas+ with the fewest passages in the index (in
      # +lang+), or nil when there is none or the index lists none of them.
      def rarest_anchor(lemmas, lang)
        lemma, ids = lemmas.uniq.map { |name| [name, anchor_ids(name, lang)] }.min_by { |_, found| found.size }
        lemma if ids && !ids.empty?
      end

      # The passages the lemma index lists for +lemma+ (in +lang+'s stored
      # codes), sorted, read once per run: its folded keys, and the same
      # keys with a homograph number after them (PROIEL's volo#1, εἰμί#1 —
      # the range "key#" up to "key$"). Each is its own read on the
      # postings index (lemma_folded first): OR-ed together under the
      # language test, the planner took the language index instead and
      # scanned a language's every row. The numbered range is read without
      # the language test (its rows are few) and kept to the language here.
      def anchor_ids(lemma, lang)
        @anchor_ids ||= {}
        @anchor_ids[[lemma, lang]] ||= begin
          table = @fulltext[Store::Indexer::LEMMA_TABLE]
          languages = (LanguageAliases.variants(lang) if lang)
          variants = LemmaKeys.query_variants(lemma)
          exact = table.where(lemma_folded: variants)
          exact = exact.where(language: languages) if languages
          ids = exact.distinct.select_map(:passage_id)
          variants.reject { |key| key.include?("#") }.each do |key|
            table.where(Sequel[:lemma_folded] >= "#{key}#").where(Sequel[:lemma_folded] < "#{key}$")
                 .select_map(%i[passage_id language])
                 .each { |id, language| ids << id if languages.nil? || languages.include?(language) }
          end
          ids.uniq.sort
        end
      end

      # The anchor's passages in passage order, kept to +source+'s
      # documents when one is named, TOKEN_SLICE at a time.
      def anchored_slices(lemma, lang, source, &)
        ids = anchor_ids(lemma, lang)
        return ids.each_slice(@token_slice, &) unless source

        documents = @catalog[:documents].join(:sources, id: :source_id).where(Sequel[:sources][:slug] => source)
                                        .select_map(Sequel[:documents][:id])
        pending = []
        ids.each_slice(SOURCE_PROBE) do |probe|
          pending.concat(@catalog[:passages].where(id: probe, document_id: documents).order(:id).select_map(:id))
          yield pending.shift(@token_slice) while pending.size >= @token_slice
        end
        yield pending unless pending.empty?
      end

      # The next slice of one language's passage ids after +after+ (the
      # passages' language index).
      def language_ids(lang, after:)
        @catalog[:passages].where(Sequel[:passages][:id] > after)
                           .where(Sequel[:passages][:language] => LanguageAliases.variants(lang))
                           .order(Sequel[:passages][:id]).limit(@token_slice).select_map(Sequel[:passages][:id])
      end

      # One source's passage ids, document by document (each read on the
      # passages' document index), yielded TOKEN_SLICE at a time.
      # With +lang+, only that language's passages are candidates: a source
      # holding other languages first (PROIEL's Greek, Gothic and Old Church
      # Slavonic before its Latin) is never read through them to reach the
      # asked one.
      def source_slices(source, lang)
        documents = @catalog[:documents].join(:sources, id: :source_id).where(Sequel[:sources][:slug] => source)
                                        .order(Sequel[:documents][:id]).select_map(Sequel[:documents][:id])
        languages = (LanguageAliases.variants(lang) if lang)
        pending = []
        documents.each do |document|
          passages = @catalog[:passages].where(document_id: document)
          passages = passages.where(language: languages) if languages
          pending.concat(passages.order(:id).select_map(:id))
          yield pending.shift(@token_slice) while pending.size >= @token_slice
        end
        yield pending unless pending.empty?
      end

      # { passage id => row } for the visible passages among +ids+ under
      # the filters, with their annotations and source slug.
      def annotated_rows(ids, lang:, source:, license:)
        visible_passages(lang: lang, license: license, source: source)
          .where(Sequel[:passages][:id] => ids)
          .select(*catalog_columns, Sequel[:passages][:annotations_json].as(:annotations_json),
                  Sequel[:sources][:slug].as(:source_slug))
          .all.to_h { |row| [row.fetch(:passage_id), row] }
      end

      # { passage id => tier } from the lemma index; a passage holding rows
      # of several tiers carries its non-gold one; absent = gold.
      def passage_tiers(ids)
        return {} unless lemma_index? && @fulltext[Store::Indexer::LEMMA_TABLE].columns.include?(:tier)

        rows = Store::Indexer.lemma_rows_of_passages(@fulltext, ids: ids).distinct.select(:passage_id, :tier).all
        rows.group_by { |row| row.fetch(:passage_id) }.transform_values do |group|
          tiers = group.map { |row| row.fetch(:tier) }.uniq
          (tiers - [Store::Indexer::GOLD_TIER]).min || tiers.first
        end
      end

      # The hits in one passage: each start where every bracket matches the
      # next word. The words are the passage's own (one sentence), so a
      # match never runs across a sentence boundary.
      def passage_matches(row, pattern, folds, tier:)
        words, citation = passage_words(row)
        size = pattern.size
        return [] if words.size < size

        (0..(words.size - size)).filter_map do |start|
          next unless pattern.positions.each_with_index.all? do |position, offset|
            position.match?(words[start + offset], folds)
          end

          build_hit(row, words, start, size, tier: tier, citation: citation)
        end
      end

      # [the passage's words (TokenView), its passage-level citation or nil].
      def passage_words(row)
        json = row[:annotations_json]
        return [[], nil] if json.nil? || !json.include?("\"tokens\"")

        annotations = JSON.parse(json)
        tokens = annotations["tokens"]
        return [[], nil] unless tokens.is_a?(Array)

        slug = row[:source_slug]
        spec = LemmaKeys.spec_for(slug)
        words = tokens.select { |token| TokenView.word?(token) }
                      .map { |token| TokenView.new(token, source: slug, language: row[:language], spec: spec) }
        citation = annotations["citation"]
        [words, citation.is_a?(String) && !citation.strip.empty? ? citation : nil]
      rescue JSON::ParserError
        [[], nil]
      end

      def build_hit(row, words, start, size, tier:, citation:)
        left, match, right = cut(row[:text].to_s, words, start, size)
        matched = words[start, size]
        Hit.new(urn: row[:urn], language: row[:language], license_class: row[:license_class],
                document_title: row[:document_title], credit: row[:credit], source: row[:source_slug],
                text: row[:text], left: left, match: match, right: right,
                words: matched.map { |view| word(view) }, tier: tier || Store::Indexer::GOLD_TIER,
                ref: hit_ref(matched) || citation)
      end

      def hit_ref(views)
        refs = views.filter_map(&:ref).uniq
        refs.size > 1 ? "#{refs.first}–#{refs.last}" : refs.first
      end

      def word(view)
        Word.new(form: view.word, lemma: view.lemmas.first, pos: view.pos.empty? ? nil : view.pos.join("/"),
                 tag: view.tag, morph: view.morph)
      end

      # [left, match, right]: the matched words found in the passage text
      # in order (every word before them too, so a repeated word is cut at
      # the right place), the context trimmed to CONTEXT_CHARS a side; the
      # tokens' forms spaced when the text does not hold them in order.
      def cut(text, words, start, size)
        cursor = 0
        spans = words[0, start + size].map do |view|
          at = text.index(view.word, cursor) or return spaced(words, start, size)
          cursor = at + view.word.length
          [at, cursor]
        end
        from = spans[start].first
        to = spans.last.last
        [trim_left(text[0...from]), text[from...to], trim_right(text[to..])]
      end

      def spaced(words, start, size)
        forms = words.map(&:word)
        left = forms[0...start].join(" ")
        right = forms[(start + size)..].join(" ")
        [trim_left(left.empty? ? "" : "#{left} "), forms[start, size].join(" "),
         trim_right(right.empty? ? "" : " #{right}")]
      end

      def trim_left(text)
        text.length > CONTEXT_CHARS ? "…#{text[-CONTEXT_CHARS..]}" : text
      end

      def trim_right(text)
        text.length > CONTEXT_CHARS ? "#{text[0, CONTEXT_CHARS]}…" : text
      end
    end
  end
end
