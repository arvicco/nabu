# frozen_string_literal: true

require "strscan"

require_relative "../lemma_keys"
require_relative "../normalize"
require_relative "../store"
require_relative "catalog_join"
require_relative "fork_map"
require_relative "../store/array_rows"
require_relative "../store/source_aggregates"
require_relative "../store/source_words"
require_relative "name_texts"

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
      # const: stored text (bytes) below which the snippets are placed in
      # one process — a fork costs more than it saves there; a speed
      # choice, not a corpus claim.
      SNIPPET_FORK_FLOOR = 2_000_000
      # const: union size from which the visible rows are read in forked shares — a speed choice
      VISIBLE_FORK_FLOOR = 2_000
      # const: ids dealt to a share at a time — a speed choice, never a corpus claim
      SHARE_RUN = 100
      # const: the processes the command line places a large card's snippets in — measured on the live library
      SNIPPET_WORKERS = 6

      # Whether a name can be asked by form at all: letters (with marks),
      # spaces, apostrophes and hyphens, at least three letters. Authority
      # keys (tgn,7002681, pers:…) and short substrings stay marked-only.
      WORDLIKE = /\A[\p{L}\p{M}][\p{L}\p{M}'’ -]*\z/

      # +others+: the other documents holding the same text (the texts
      # table of a folded card, Query::NameTexts; 0 otherwise).
      Document = Data.define(:urn, :title, :source, :passages, :others) do
        def initialize(others: 0, **) = super
      end
      Hit = Data.define(:urn, :text, :language, :source, :license_class, :lanes)
      # +once+ / +documents_once+: the passages and documents with copies of
      # a text held elsewhere left out (#run; nil when not folded), and
      # +documents+ then lists each text the once-count holds, once, under
      # the edition a reader cites (Query::NameTexts) — +texts_total+ of
      # them.
      Result = Data.define(:names, :forms, :forms_clipped, :lemma_passages, :lemma_sources,
                           :form_passages, :marked_passages, :total, :withheld, :documents,
                           :document_total, :hits, :once, :documents_once, :texts_total) do
        def initialize(once: nil, documents_once: nil, texts_total: nil, **) = super

        def empty? = total.zero?

        def folded? = !once.nil?
      end

      def self.askable?(name)
        folded = Nabu::Normalize.fold_diacritics(name.to_s.strip)
        folded.match?(WORDLIKE) && folded.scan(/\p{L}/).size >= 3
      end

      # +snippet_workers+: processes the hits' snippets are placed in when
      # their stored texts pass +snippet_fork_floor+ bytes
      # (Query::ForkMap); 1 places them here. The snippets are the same
      # either way.
      # +indexed_live+: whether a form-lane passage of a source whose
      # index slice is current is taken as live without reading its row
      # (#indexed_rows; the same rows either way).
      def initialize(catalog:, fulltext:, snippet_workers: 1, snippet_fork_floor: SNIPPET_FORK_FLOOR,
                     visible_fork_floor: VISIBLE_FORK_FLOOR, indexed_live: true)
        @catalog = catalog
        @fulltext = fulltext
        @snippet_workers = snippet_workers.to_i
        @snippet_fork_floor = snippet_fork_floor
        @visible_fork_floor = visible_fork_floor
        @indexed_live = indexed_live
      end

      # +names+: the name and any further forms or other-language names of
      # the same person. +marked+: a callable, terms → the entity index's
      # passage ids for any of them (nil = no marked lane).
      # +exclude_licenses+: effective licence classes left out (counted as
      # withheld — the assistant's default for restricted material).
      def run(names, marked: nil, source: nil, exclude_licenses: [], limit: 20,
              document_limit: DOCUMENT_LIMIT)
        names = Array(names).map { |name| name.to_s.strip }.reject(&:empty?)
        variants = names.flat_map { |name| Nabu::LemmaKeys.query_variants(name) }.uniq.reject(&:empty?)
        all_forms = form_list(names, variants)
        forms = all_forms.first(MAX_FORMS)
        form_ids, (marked_ids, lemma_ids) = form_and_marked(
          forms, -> { [marked ? marked.call((names + forms).uniq) : [], lemma_passage_ids(variants)] }
        )

        lanes = { marked: Set.new(marked_ids), lemma: Set.new(lemma_ids), form: Set.new(form_ids) }
        union = (lanes[:marked] | lanes[:lemma] | lanes[:form]).to_a.sort
        rows = visible_rows(union, source: source, indexed: lanes[:form])
        kept = exclude_licenses.empty? ? rows : rows.reject { |row| exclude_licenses.include?(row[:license_class]) }
        kept_ids = Set.new(kept.map { |row| row[:id] })
        once = source ? nil : without_copies(kept, exclude_licenses)
        texts, texts_total = once && NameTexts.texts(@catalog, kept, once, limit: document_limit)

        Result.new(
          names: names, forms: forms, forms_clipped: all_forms.size > forms.size,
          lemma_passages: lanes[:lemma].count { |id| kept_ids.include?(id) },
          lemma_sources: kept.select { |row| lanes[:lemma].include?(row[:id]) }.map { |row| row[:source] }.uniq.size,
          form_passages: lanes[:form].count { |id| kept_ids.include?(id) },
          marked_passages: lanes[:marked].count { |id| kept_ids.include?(id) },
          total: kept.size, withheld: rows.size - kept.size,
          documents: texts ? text_documents(texts, document_limit) : documents(kept, document_limit),
          document_total: kept.map { |row| row[:document_id] }.uniq.size,
          hits: hits(kept.first(limit), lanes, forms),
          once: once&.size, documents_once: once&.map { |row| row[:document_id] }&.uniq&.size,
          texts_total: texts_total
        )
      end

      # +rows+ less the passages Store::SourceWords keeps as copies of a
      # text another holding carries — the work registry's other editions
      # of a work, the same-sentence copies that are not the counted ones —
      # when the holding copied is itself readable here (its licence not
      # left out) and the copy's source is as the table counted it; nil
      # when the copies are not built. A tally of a name then counts each
      # text once, as the word commands do. +rows+ come in id order
      # (#visible_rows), walked against the copy runs as they stand.
      def without_copies(rows, exclude_licenses)
        return nil unless Store::SourceWords.built?(@catalog)

        current = Store::SourceWords.current_source_ids(@catalog)
        readable = @catalog[:sources].exclude(license_class: exclude_licenses).select_map(:id).to_set
        held = @catalog[:sources].where(slug: rows.map { |row| row[:source] }.uniq).select_map(:id)
        ranges = Store::SourceWords.ranges(@catalog, source_ids: current & held, copied: readable)
        Store::SourceWords.outside(rows, ranges) { |row| row[:id] }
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

      # [the form lane's ids, what +beside+ returns]. With workers given and
      # the index on disk, the form lane's MATCH runs in a forked process
      # on its own connection while +beside+ (the marked and lemma lanes)
      # is read here.
      def form_and_marked(forms, beside)
        path = @fulltext&.opts&.dig(:database).to_s
        forkable = @snippet_workers > 1 && !forms.empty? && ForkMap.available? && !path.empty? && File.file?(path)
        return [form_passage_ids(forms), beside.call] unless forkable

        pending = ForkMap.start([forms]) do |share|
          @fulltext = Store.connect_fulltext(path, readonly: true)
          form_passage_ids(share)
        end
        read_here = begin
          beside.call
        rescue StandardError
          pending.abandon
          raise
        end
        [pending.finish.first, read_here]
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
      # effective licence class), read in chunks by primary key. Reading a
      # passage's withdrawn flag reads its row, the whole text of a
      # book-length passage with it, so a large union is read in
      # +snippet_workers+ forked shares at once (the disk serves them side
      # by side), each on its own read-only connection.
      def visible_rows(ids, source:, indexed: Set.new)
        shares = visible_shares(ids)
        return visible_share(ids, source, indexed) if shares.one?

        path = @catalog.opts[:database].to_s
        pending = ForkMap.start(shares.drop(1)) do |share|
          @catalog = Store.connect(path, readonly: true)
          packed_rows(visible_share(share, source, indexed))
        end
        first = begin
          visible_share(shares.first, source, indexed)
        rescue StandardError
          pending.abandon
          raise
        end
        rows = first + pending.finish.flat_map { |packed| unpacked_rows(packed) }
        rows.sort_by! { |row| row[:id] }
      end

      # A share's rows as they cross back from its process (as JSON,
      # Query::ForkMap): the ids and their documents as two lists of
      # numbers, each document's source and licence once — a row per
      # passage carrying its two strings cost as much to send as to read.
      def packed_rows(rows)
        documents = rows.uniq { |row| row[:document_id] }
                        .map { |row| row.values_at(:document_id, :source, :license_class) }
        [rows.map { |row| row[:id] }, rows.map { |row| row[:document_id] }, documents]
      end

      def unpacked_rows((ids, document_ids, documents))
        about = documents.to_h { |document_id, source, license_class| [document_id, [source, license_class]] }
        ids.zip(document_ids).map do |id, document_id|
          source, license_class = about.fetch(document_id)
          { id: id, document_id: document_id, source: source, license_class: license_class }
        end
      end

      # One share's visible rows in id order: the form-lane passages of
      # current sources without their rows (#indexed_rows), the rest read.
      def visible_share(ids, source, indexed)
        quick, rest = indexed_rows(ids, indexed, source)
        rows = visible_chunk(rest, source)
        quick.empty? ? rows : (quick + rows).sort_by { |row| row[:id] }
      end

      # [the visible rows of the form-lane passages read without their
      # passage rows, the ids left to read]. A source whose index slice is
      # recorded current holds the live passages of live documents only
      # (Query::CenturyCounts' note), so a passage the index MATCHed there
      # is live: its document comes off the passage → document index and
      # the rest off its document. Read whole as before: every other id,
      # a source not recorded current, and a document either edition rule
      # of the visibility test may apply to (a retired CTS edition, or a
      # Perseus-family one with a higher edition of its work held — the
      # rules read the passage's urn; CatalogJoin#edition_rule_may_apply).
      def indexed_rows(ids, indexed, source)
        return [[], ids] unless @indexed_live && !indexed.empty? && indexed_reads?

        current = Set.new(@catalog[Store::SourceAggregates::TABLE].where(fts_behind: false).select_map(:source_id))
        candidates, rest = ids.partition { |id| indexed.include?(id) }
        documents = passage_documents(candidates)
        meta = document_meta(documents.values.uniq)
        quick = []
        candidates.each do |id|
          doc = meta[documents[id]]
          next rest << id if doc.nil? || !current.include?(doc[:source_id]) || doc[:edition]
          next if doc[:withdrawn] || (source && doc[:source] != source)

          quick << { id: id, document_id: documents[id], source: doc[:source], license_class: doc[:license_class] }
        end
        [quick, rest.sort]
      end

      def indexed_reads?
        Store::SourceAggregates.available?(@catalog) &&
          @catalog.indexes(:passages).key?(:passages_id_document_index)
      end

      # { passage id => document id } off the passage → document index:
      # the ids handed over as one JSON array bound as a parameter
      # (json_each) rather than an IN list per chunk, so a share's tens of
      # thousands of ids cost one statement and no SQL text to parse, read
      # as plain arrays (Store::ArrayRows) — a row hash each was a third of
      # the read for a common name.
      def passage_documents(ids)
        return {} if ids.empty?

        dataset = @catalog.from(Sequel.function(:json_each, ids.to_json).as(:j))
                          .join(Sequel.lit("passages AS p INDEXED BY passages_id_document_index"),
                                Sequel[:p][:id] => Sequel[:j][:value])
                          .select(Sequel[:p][:id], Sequel[:p][:document_id])
        {}.tap { |out| Store::ArrayRows.each(dataset) { |id, document_id| out[id] = document_id } }
      end

      def document_meta(ids)
        documents = Sequel[:documents]
        sources = Sequel[:sources]
        edition = edition_rule_may_apply(documents)
        ids.each_slice(ID_CHUNK).with_object({}) do |chunk, out|
          @catalog[:documents].join(:sources, id: documents[:source_id]).where(documents[:id] => chunk)
                              .select(documents[:id], documents[:source_id], documents[:withdrawn],
                                      sources[:slug].as(:source), license_expr.as(:license_class),
                                      Sequel.case([[edition, true]], false).as(:edition))
                              .each do |row|
                                out[row[:id]] =
                                  row.merge(edition: flag?(row[:edition]), withdrawn: flag?(row[:withdrawn]))
                              end
        end
      end

      def flag?(value) = [true, 1].include?(value)

      # The shares dealt round in runs of SHARE_RUN ids at most (each share
      # in id order): the passages read by urn — an edition's, a source behind
      # its index — stand together in id order, and dealt in slices they
      # all fell to one process; a run keeps a document's passages
      # together, so a document is looked up by one share or few.
      def visible_shares(ids)
        path = @catalog.opts[:database].to_s
        forkable = @snippet_workers > 1 && ids.size >= @visible_fork_floor && ForkMap.available? &&
                   !path.empty? && File.file?(path)
        return [ids] unless forkable

        run = [SHARE_RUN, (ids.size.to_f / @snippet_workers).ceil].min
        shares = Array.new(@snippet_workers) { [] }
        ids.each_slice(run).with_index { |slice, index| shares[index % @snippet_workers].concat(slice) }
        shares.reject(&:empty?)
      end

      def visible_chunk(ids, source)
        ids.each_slice(ID_CHUNK).flat_map do |chunk|
          visible_passages(lang: nil, license: nil, source: source)
            .where(Sequel[:passages][:id] => chunk)
            .select(Sequel[:passages][:id], Sequel[:passages][:document_id],
                    Sequel[:sources][:slug].as(:source), license_expr.as(:license_class))
            .order(Sequel[:passages][:id]).all
        end
      end

      def documents(rows, limit)
        counts = rows.map { |row| row[:document_id] }.tally
        top = counts.sort_by { |id, count| [-count, id] }.first(limit)
        meta = listed_meta(top.map(&:first))
        top.map do |id, count|
          row = meta.fetch(id)
          Document.new(urn: row[:urn], title: row[:title], source: row[:slug], passages: count)
        end
      end

      # The texts table (Query::NameTexts), each text under its shown
      # document.
      def text_documents(texts, limit)
        meta = listed_meta(texts.map(&:document_id))
        texts.first(limit).map do |text|
          row = meta.fetch(text.document_id)
          Document.new(urn: row[:urn], title: row[:title], source: row[:slug], passages: text.passages,
                       others: text.others)
        end
      end

      # { document id => its urn, title and source slug } of the listed.
      def listed_meta(ids)
        return {} if ids.empty?

        @catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                            .where(Sequel[:documents][:id] => ids)
                            .select(Sequel[:documents][:id], Sequel[:documents][:urn],
                                    Sequel[:documents][:title], Sequel[:sources][:slug])
                            .to_h { |row| [row[:id], row] }
      end

      def hits(rows, lanes, forms)
        return [] if rows.empty?

        # The search form the index reads (text_search): a passage whose
        # form is stored as a sentinel (the text itself, or its ASCII lower
        # case) is placed from its form like any other, not walked word by
        # word.
        texts = @catalog[:passages].where(id: rows.map { |row| row[:id] })
                                   .select_hash(:id, %i[urn text language text_search])
        entries = rows.map { |row| texts.fetch(row[:id]) }
        rows.zip(entries, snippets(entries, forms)).map do |row, (urn, _, language, _), snippet|
          on = lanes.keys.select { |lane| lanes[lane].include?(row[:id]) }
          Hit.new(urn: urn, text: snippet, language: language, source: row[:source],
                  license_class: row[:license_class], lanes: on)
        end
      end

      # Each entry's snippet, in order: placed here, or — when the texts
      # are large and workers are given — in contiguous shares of about
      # equal text, the first share here while the others run forked.
      def snippets(entries, forms)
        shares = snippet_shares(entries)
        return place(entries, forms) if shares.one?

        pending = ForkMap.start(shares.drop(1)) { |share| place(share, forms) }
        first = begin
          place(shares.first, forms)
        rescue StandardError
          pending.abandon
          raise
        end
        first + pending.finish.flatten(1)
      end

      def place(entries, forms)
        finder = SnippetFinder.new(forms)
        entries.map { |_, text, language, folded| finder.snippet(text, language, folded: folded) }
      end

      def snippet_shares(entries)
        sizes = entries.map { |_, text, _, _| text.to_s.bytesize }
        total = sizes.sum
        return [entries] if @snippet_workers <= 1 || total < @snippet_fork_floor || !ForkMap.available?

        share = total.fdiv(@snippet_workers)
        running = 0
        indexed = entries.zip(sizes).map do |entry, size|
          index = [(running / share).floor, @snippet_workers - 1].min
          running += size
          [index, entry]
        end
        indexed.chunk_while { |a, b| a.first == b.first }.map { |chunk| chunk.map(&:last) }
      end

      # The stored text around the first word whose fold is a listed form
      # (else its opening) — the pristine glyphs, never the folded skeleton,
      # whitespace runs shown as one space. One finder serves a whole run, and
      # a hit can be a whole book stored as one passage (over a million
      # characters), so nothing walks or rewrites the whole text when it need
      # not: the search form (passages.text_search) is searched for a listed form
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
          at = found.byteoffset(0).first
          scanner = word_at(text, folded, at) or return nil
          scanner.skip(NON_WORD)
          offset = text.byteslice(0, scanner.pos).length
          word = scanner.scan(WORD) or return nil
          @wanted.include?(fold(word, language)) ? offset : nil
        end

        # A scanner on +text+ at the word the form's byte +at+ falls in
        # (before any gap): the same byte when the two have one shape,
        # else as many words in as the form has before +at+; nil when the
        # text has fewer words.
        def word_at(text, folded, at)
          scanner = StringScanner.new(text)
          return scanner.tap { scanner.pos = at } if same_shape?(text, folded)

          advance_words(scanner, count_words(folded.byteslice(0, at)))
        end

        # The search form is the text itself or its ASCII lower case (the
        # two forms the catalog stores as a sentinel): every word stands at
        # the same byte in both, so the form's offset is the text's and no
        # word need be counted.
        def same_shape?(text, folded)
          folded.bytesize == text.bytesize && (folded == text || folded == text.tr("A-Z", "a-z"))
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
