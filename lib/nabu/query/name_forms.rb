# frozen_string_literal: true

require "strscan"

require_relative "../normalize"
require_relative "../store"
require_relative "catalog_join"

module Nabu
  module Query
    # Every passage that NAMES someone, across the name's forms — the
    # answer `nabu entity NAME` (and the assistant's nabu_entity) adds
    # beside the marked-name index. Most Greek and Latin editions mark no
    # names, so the marked lane alone cannot say where Herodotus names
    # Croesus. Three precompiled lanes are unioned by passage:
    #
    # - MARKED: the passages the entity index holds for the name or any
    #   listed form (the caller hands in a lookup, terms → ids;
    #   Query::Entities#passage_ids) — Athenaeus marks Κροίσου, not Κροῖσος.
    # - LEMMA: every passage whose lemma layer carries the name as a lemma
    #   (passage_lemmas, one indexed range on lemma_folded) — whatever
    #   inflected form the text uses (Κροίσῳ, Κροῖσε …).
    # - FORM: every passage whose folded text holds one of the name's
    #   LISTED forms as a whole word (one FTS5 MATCH). The list is the
    #   form(s) asked plus every surface form a lemma layer attests for
    #   the name (Store::LemmaForms), so a text with no lemma layer is
    #   found by the forms the lemmatized texts use.
    #
    # The limits are stated with the answer, never hidden: an unlemmatized
    # text is searched by the listed forms only (an inflection or spelling
    # no lemma layer attests is missed); another script or language is its
    # own name (`also:` unions them); a form matches the name, not the
    # person (homonyms count); a mention without the name is not found.
    #
    # Counts are exact: the union of the lanes' ids, counted through the
    # catalog's visibility rule (passage and document live) and the
    # optional source and licence-class filters. Nothing is scanned at
    # question time — every read is an index range.
    class NameForms
      include CatalogJoin

      # const: a guard on the FTS query's size, not a corpus claim — a
      # clipped list is announced in the answer.
      MAX_FORMS = 200
      # const: id-list chunk for the catalog side (SQLite variable limit).
      ID_CHUNK = 5_000
      # const: a render cap — the documents listed by attestation; the
      # total always counts all.
      DOCUMENT_LIMIT = 10
      SNIPPET = 110

      # Whether a name can be asked by form at all: letters (with marks),
      # spaces, apostrophes and hyphens, at least three letters. Authority
      # keys (tgn,7002681, pers:…) and short substrings stay marked-only.
      WORDLIKE = /\A[\p{L}\p{M}][\p{L}\p{M}'’ -]*\z/

      Document = Data.define(:urn, :title, :source, :passages)
      Hit = Data.define(:urn, :text, :language, :source, :license_class, :lanes)
      Result = Data.define(:names, :forms, :forms_clipped, :lemma_passages, :lemma_sources,
                           :form_passages, :marked_passages, :total, :withheld, :documents,
                           :document_total, :hits) do
        def empty? = total.zero?
      end

      def self.askable?(name)
        folded = Nabu::Normalize.fold_diacritics(name.to_s.strip)
        folded.match?(WORDLIKE) && folded.scan(/\p{L}/).size >= 3
      end

      def initialize(catalog:, fulltext:)
        @catalog = catalog
        @fulltext = fulltext
      end

      # +names+: the name and any further forms or other-language names of
      # the same person. +marked+: a callable, terms → the entity index's
      # passage ids for any of them (nil = no marked lane).
      # +exclude_licenses+: effective licence classes left out (counted as
      # withheld — the assistant's default for restricted material).
      def run(names, marked: nil, source: nil, exclude_licenses: [], limit: 20,
              document_limit: DOCUMENT_LIMIT)
        names = Array(names).map { |name| name.to_s.strip }.reject(&:empty?)
        variants = names.flat_map { |name| Nabu::Normalize.query_forms(name) }.uniq.reject(&:empty?)
        lemma_ids = lemma_passage_ids(variants)
        all_forms = form_list(names, variants)
        forms = all_forms.first(MAX_FORMS)
        form_ids = form_passage_ids(forms)
        marked_ids = marked ? marked.call((names + forms).uniq) : []

        lanes = { marked: Set.new(marked_ids), lemma: Set.new(lemma_ids), form: Set.new(form_ids) }
        union = (lanes[:marked] | lanes[:lemma] | lanes[:form]).to_a.sort
        rows = visible_rows(union, source: source)
        kept = rows.reject { |row| exclude_licenses.include?(row[:license_class]) }
        kept_ids = Set.new(kept.map { |row| row[:id] })

        Result.new(
          names: names, forms: forms, forms_clipped: all_forms.size > forms.size,
          lemma_passages: lanes[:lemma].count { |id| kept_ids.include?(id) },
          lemma_sources: kept.select { |row| lanes[:lemma].include?(row[:id]) }.map { |row| row[:source] }.uniq.size,
          form_passages: lanes[:form].count { |id| kept_ids.include?(id) },
          marked_passages: lanes[:marked].count { |id| kept_ids.include?(id) },
          total: kept.size, withheld: rows.size - kept.size,
          documents: documents(kept, document_limit),
          document_total: kept.map { |row| row[:document_id] }.uniq.size,
          hits: hits(kept.first(limit), lanes, forms)
        )
      end

      private

      # -- the lanes -------------------------------------------------------

      def lemma_table?
        !@fulltext.nil? && @fulltext.table_exists?(Store::Indexer::LEMMA_TABLE)
      end

      def lemma_passage_ids(variants)
        return [] if variants.empty? || !lemma_table?

        @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants).distinct.select_map(:passage_id)
      end

      # The asked forms first, then the lemma layers' attested forms by
      # attestation — each reduced to the FTS tokens it is matched as.
      def form_list(names, variants)
        asked = names.flat_map { |name| Nabu::Normalize.query_forms(name) }
        (asked + attested_forms(variants)).filter_map { |form| fts_form(form) }.uniq
      end

      def attested_forms(variants)
        return [] if variants.empty? || !lemma_table?
        return Store::LemmaForms.forms(@fulltext, variants) if Store::LemmaForms.usable?(@fulltext)

        @fulltext[Store::Indexer::LEMMA_TABLE].where(lemma_folded: variants)
                                              .select(:surface_forms, :language).distinct.all
                                              .flat_map do |row|
          row.fetch(:surface_forms).to_s.split(", ").map do |form|
            Nabu::Normalize.search_form(form, language: row.fetch(:language))
          end
        end
      end

      # A folded form as the FTS tokenizer will read it: punctuation
      # dropped, words joined by one space (a multi-word name is a phrase).
      def fts_form(form)
        words = form.to_s.scan(/[\p{L}\p{M}\p{N}]+/)
        words.empty? ? nil : words.join(" ")
      end

      def form_passage_ids(forms)
        return [] if forms.empty? || @fulltext.nil? || !@fulltext.table_exists?(Store::Indexer::TABLE)

        match = forms.map { |form| %("#{form.gsub('"', '""')}") }.join(" OR ")
        @fulltext[Store::Indexer::TABLE].where(Sequel.lit("passages_fts MATCH ?", match))
                                        .select(Store::Indexer.fts_passage_id_expression(@fulltext))
                                        .map { |row| row.fetch(:passage_id) }
      end

      # -- the catalog side ------------------------------------------------

      # The union's live rows in catalog order (id, document, source,
      # effective licence class), read in chunks by primary key.
      def visible_rows(ids, source:)
        ids.each_slice(ID_CHUNK).flat_map do |chunk|
          visible_passages(lang: nil, license: nil, source: source)
            .where(Sequel[:passages][:id] => chunk)
            .select(Sequel[:passages][:id], Sequel[:passages][:document_id],
                    Sequel[:sources][:slug].as(:source), license_expr.as(:license_class))
            .order(Sequel[:passages][:id]).all
        end
      end

      def documents(rows, limit)
        counts = rows.group_by { |row| row[:document_id] }.transform_values(&:size)
        top = counts.sort_by { |id, count| [-count, id] }.first(limit)
        return [] if top.empty?

        meta = @catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                                   .where(Sequel[:documents][:id] => top.map(&:first))
                                   .select(Sequel[:documents][:id], Sequel[:documents][:urn],
                                           Sequel[:documents][:title], Sequel[:sources][:slug])
                                   .to_h { |row| [row[:id], row] }
        top.map do |id, count|
          row = meta.fetch(id)
          Document.new(urn: row[:urn], title: row[:title], source: row[:slug], passages: count)
        end
      end

      def hits(rows, lanes, forms)
        return [] if rows.empty?

        texts = @catalog[:passages].where(id: rows.map { |row| row[:id] })
                                   .select_hash(:id, %i[urn text language text_normalized])
        finder = SnippetFinder.new(forms)
        rows.map do |row|
          urn, text, language, folded = texts.fetch(row[:id])
          on = lanes.keys.select { |lane| lanes[lane].include?(row[:id]) }
          Hit.new(urn: urn, text: finder.snippet(text, language, folded: folded), language: language,
                  source: row[:source],
                  license_class: row[:license_class], lanes: on)
        end
      end

      # The stored text around the first word whose fold is a listed form
      # (else its opening) — the pristine glyphs, never the folded skeleton,
      # whitespace runs shown as one space. One finder serves a whole run, and
      # a hit can be a whole book stored as one passage (over a million
      # characters), so nothing walks or rewrites the whole text when it need
      # not: the stored fold (text_normalized) is searched for a listed form
      # as a whole word and the stored word at the same word index is taken —
      # kept only when that word folds to a listed form on its own; otherwise
      # the word-by-word walk decides, each distinct word folded once per run.
      # Offsets are counted as the scanner goes (Regexp#match from a character
      # position and StringScanner#charpos re-count the prefix: quadratic).
      class SnippetFinder
        WORD = /[\p{L}\p{M}]+/
        NON_WORD = /[^\p{L}\p{M}]+/
        LEAD = SNIPPET / 3
        # Words are skipped and counted in strides inside the regex engine (a
        # name deep in a book-length passage is thousands of words in);
        # possessive, so a stride never splits a word or backtracks.
        STRIDES = [1000, 100, 10, 1].to_h { |n| [n, /(?:[^\p{L}\p{M}]*+[\p{L}\p{M}]++){#{n}}/] }.freeze

        def initialize(forms)
          @wanted = Set.new(forms)
          @pattern = /(?<![\p{L}\p{M}])#{Regexp.union(@wanted.to_a)}(?![\p{L}\p{M}])/ unless @wanted.empty?
          @folds = Hash.new { |by_language, language| by_language[language] = {} }
        end

        def snippet(text, language, folded: nil)
          text = text.to_s
          at = indexed_offset(text, folded, language) || first_listed(text, language)
          at ? clip(text, at) : opening(text)
        end

        private

        # The shown piece, as if the whole text were flattened and stripped:
        # LEAD characters before the word, SNIPPET in all, "…" where more
        # text stands either side. Only a window round the word is flattened.
        def clip(text, at)
          lead, cut = lead_before(text, at)
          rest = SNIPPET - lead.length
          tail, more = tail_from(text, at, rest)
          "#{'…' if cut}#{lead}#{tail}#{'…' if more}"
        end

        def opening(text)
          tail, more = tail_from(text, 0, SNIPPET, strip_start: true)
          "#{tail}#{'…' if more}"
        end

        # [the last LEAD flat characters before +at+, whether more stand before]
        def lead_before(text, at)
          span = LEAD * 4
          loop do
            from = [at - span, 0].max
            flat = text[from...at].gsub(/\s+/, " ")
            flat = flat.lstrip if from.zero?
            return [flat[-LEAD..], true] if flat.length > LEAD
            return [flat, false] if from.zero?

            span *= 2
          end
        end

        # [up to +size+ flat characters from +at+, whether more text follows]
        def tail_from(text, at, size, strip_start: false)
          span = size * 4
          loop do
            raw = text[at, span]
            flat = raw.gsub(/\s+/, " ")
            flat = flat.lstrip if strip_start
            ends = at + raw.length >= text.length
            flat = flat.rstrip if ends
            if flat.length > size || ends
              more = flat.length > size || (!ends && text.index(/\S/, at + raw.length))
              return [flat[0, size], more ? true : false]
            end

            span *= 2
          end
        end

        def indexed_offset(text, folded, language)
          return nil unless @pattern && folded.is_a?(String) && folded.length > 1

          found = @pattern.match(folded) or return nil
          scanner = StringScanner.new(text)
          advance_words(scanner, count_words(folded[0, found.begin(0)])) or return nil
          scanner.skip(NON_WORD)
          offset = text.byteslice(0, scanner.pos).length
          word = scanner.scan(WORD) or return nil
          @wanted.include?(fold(word, language)) ? offset : nil
        end

        def count_words(text)
          scanner = StringScanner.new(text)
          STRIDES.sum do |n, stride|
            count = 0
            count += n while scanner.skip(stride)
            count
          end
        end

        def advance_words(scanner, count)
          STRIDES.each do |n, stride|
            while count >= n
              scanner.skip(stride) or return nil
              count -= n
            end
          end
          scanner
        end

        def first_listed(text, language)
          each_word(text) { |offset, word| return offset if @wanted.include?(fold(word, language)) }
          nil
        end

        def fold(word, language)
          cache = @folds[language]
          cache.fetch(word) { cache[word] = Nabu::Normalize.search_form(word, language: language) }
        end

        def each_word(text)
          scanner = StringScanner.new(text)
          offset = 0
          until scanner.eos?
            gap = scanner.scan(NON_WORD)
            offset += gap.length if gap
            word = scanner.scan(WORD) or break
            yield offset, word
            offset += word.length
          end
        end
      end
    end
  end
end
