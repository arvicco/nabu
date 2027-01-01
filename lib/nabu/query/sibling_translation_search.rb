# frozen_string_literal: true

require "json"

require_relative "catalog_join"
require_relative "stored_snippet"
require_relative "language_aliases"
require_relative "sibling_families"
require_relative "sibling_edition"

module Nabu
  module Query
    # The SIBLING-EDITION arm of `nabu search --translations`: the query is
    # matched against the translations a source keeps as their own
    # documents beside the original (registry `translations: true` — the
    # Perseus English beside the Greek and Latin, the -en/-it/-de variants
    # of the epigraphic corpora), and each hit is served as the ORIGINAL
    # passage the matching translation line is aligned to, with that line
    # shown under it. TranslationSearch is the other arm (translations held
    # inside the originals' annotations); the surfaces print both.
    #
    # == The pairing is show --parallel's
    #
    # A translation edition and its original are the same work in the
    # registry-declared sibling families (SiblingFamilies, SiblingEdition —
    # the resolution Query::Parallel uses), and a translation line aligns at
    # its own citation, or at its upstream "corresp" anchor when it carries
    # one. The hit is the original passage at that citation; a line whose
    # citation the original lacks (a preface, a translator's note) aligns
    # to nothing and is not served. The line's COVERAGE is the span
    # `show --parallel` draws: from its anchor up to the next translation
    # line that anchors in the original (exclusive), or to the original's
    # end — a card-cited prose translation (Butler's Iliad card 1.1) covers
    # many lines; a verse-for-verse one covers its own verse.
    #
    # == Desk rule: precompiled data only
    #
    # The translation lines are found in the main fulltext index
    # (passages_fts) with the translation sources riding INSIDE the MATCH
    # as the source sentinel column; the window is bm25-ranked when the
    # filtered match set is small enough to rank (RANK_CEILING, one cheap
    # FTS count) and then served by work (#by_work), corpus order
    # otherwise. Everything after is primary-key and unique-index probes for
    # the displayed page: the hit rows, each work's editions (a urn RANGE,
    # never a LIKE scan of documents), the original passages by urn, and a
    # bounded look-ahead for the coverage. The coverage line reads the
    # precompiled source statistics. A line in the original's own language
    # drops out on the page, not in the MATCH: `NOT language : grc` merges
    # every Greek posting and cost 0.65 s against 0.14 s without it
    # (measured 2026-12-24), and an original-language line rarely carries
    # a translation-language query word at all.
    #
    # Same query grammar as TranslationSearch: words AND, "double quotes" a
    # phrase, word* a prefix; user text reaches SQL only as the bound MATCH
    # parameter with every word re-quoted.
    class SiblingTranslationSearch
      include CatalogJoin

      # One hit: the ORIGINAL passage (urn, language, its stored text), the
      # translation line that matched (its urn, language, a stored-text
      # snippet with the earliest matched term bracketed) and the span of
      # the original that line covers (citations, as `show --parallel`
      # labels them; covers_last nil when the look-ahead was cut).
      # translator: who made the matching translation, as its document
      # states (Perseus#translator_names), nil where none is stated.
      Result = Data.define(:urn, :language, :text, :translation_urn, :translation_language, :snippet,
                           :covers_first, :covers_last, :document_title, :license_class, :credit, :translator)

      # The candidate over-fetch: --lang (a work whose original is in
      # another language — kyprianos' Coptic, irt's Latin), --license and a
      # translation line with no original thin the window; exhaustion is
      # announced via incomplete_hint. MEASURED 2026-12-24: "the" --lang grc
      # paired 13 of a 200-line window (kyprianos and irt lead its bm25
      # order), so the window is wide — one ranked read costs the same at
      # 1,000 rows as at 200 (the scoring of every match dominates) — and
      # the lines pair in chunks, stopping once the page is full.
      # const: over-fetch factors on a page window, exhaustion announced — a
      # read bound, not a corpus claim
      INNER_LIMIT_FACTOR = 50
      PAIR_CHUNK_FACTOR = 5

      # MEASURED 2026-12-24 on the live index (a load is running): the
      # ranked window over the translation sources costs 0.27 s for
      # "wrath" (938 matches) and 1.33 s for "the" (199,396 matches, the
      # worst word there is) — about 6.5 µs a match; the count that decides
      # costs 0.06 s. Above this many matches (about 0.65 s of ranking) the
      # page is served in corpus order, announced: a word that common
      # ranks as noise anyway.
      # census: 199396, 2026-12-24, matches of the commonest word ("the")
      # across the translation sources — the worst ranked read the ceiling
      # guards
      RANK_CEILING = 100_000

      # How far past a hit the coverage look-ahead reads the translation
      # for the next line that anchors in the original. A translation
      # whose next anchor lies further on renders "covers 1.1 onward".
      # const: a read bound on a display label, not a corpus census
      LOOKAHEAD = 12

      # The work order's catalogue read, in chunks of primary-key probes.
      # const: a statement-size bound, not a corpus census
      WORK_READ_CHUNK = 10_000

      RANK_SKIP_NOTE = "the term is too common in the translations to rank — corpus order"

      WORK_ORDER_NOTE = "works come by how often their translation uses the term, each from its first use"

      WORD = /[\p{L}\p{N}\p{M}]+/

      # The language each CTS namespace is the literature of — the
      # language of its works' originals, the Perseus adapter's own table
      # (Adapters::Perseus::LANGUAGES, pinned equal by the test).
      # const: a transcription of upstream's namespace naming, not a census
      CTS_ORIGINALS = { "greekLit" => "grc", "latinLit" => "lat", "angLit" => "ang",
                        "farsiLit" => "fas" }.freeze

      # +translation_sources+: the registry slugs whose sibling editions
      # are translations (`translations: true`). +families+: the declared
      # sibling grammar (SiblingFamilies.default — the shipped registry).
      def initialize(catalog:, fulltext:, translation_sources:, families: SiblingFamilies.default)
        @catalog = catalog
        @fulltext = fulltext
        @translation_sources = Array(translation_sources).uniq
        @families = families
      end

      # The order the last #run served: WORK_ORDER_NOTE (#by_work), or
      # RANK_SKIP_NOTE when its window was read in corpus order; nil
      # before a run or when nothing matched.
      attr_reader :rank_note

      # [[slug, translation documents]] for the sources a search with
      # these filters reads: with +lang+ the sources holding documents in
      # that language, counted by their documents in OTHER languages; with
      # no +lang+ every translation source, the count nil (the original's
      # language is not named, so neither side can be counted).
      def scope(lang: nil, source: nil, sources: nil)
        slugs = searched_sources(source, sources)
        return [] if slugs.empty?

        stats = @catalog[:source_stats_languages]
                .join(:sources, id: :source_id)
                .where(Sequel[:sources][:slug] => slugs)
                .select_map([Sequel[:sources][:slug], Sequel[:source_stats_languages][:language],
                             Sequel[:source_stats_languages][:documents]])
        return slugs.sort.map { |slug| [slug, nil] } unless lang

        originals = LanguageAliases.variants(lang)
        by_slug = stats.group_by(&:first)
        by_slug.keys.sort.filter_map do |slug|
          rows = by_slug.fetch(slug)
          next unless rows.any? { |_, language, documents| originals.include?(language) && documents.positive? }

          [slug, rows.sum { |_, language, documents| originals.include?(language) ? 0 : documents }]
        end
      end

      # +exclude_licenses+: licence classes of the originals left out as
      # the page is read.
      def run(query, lang: nil, license: nil, source: nil, sources: nil, limit: 20, exclude_licenses: nil)
        @incomplete_hint = nil
        @rank_note = nil
        match = expression(query)
        return [] if match.nil?

        slugs = scope(lang: lang, source: source, sources: sources).map(&:first)
        return [] if slugs.empty?

        match = "(#{match}) AND #{source_filter(slugs)}"
        # the completed walk (CatalogJoin#walked_page): lines that pair with
        # no original are read past until the page fills or the lines run
        # out; a ranked read already holds every line (RANK_CEILING)
        whole = nil
        page = walked_page(limit: limit, window: limit * INNER_LIMIT_FACTOR, filtered: true,
                           read: lambda { |size|
                             next whole if whole

                             @rank_note = nil
                             ids = hits(match, size)
                             ranked = @rank_note.nil?
                             ids = by_work(ids) if ranked
                             whole = ids if ranked
                             ids
                           },
                           keep: lambda { |slice|
                             slice.each_slice(limit * PAIR_CHUNK_FACTOR).with_object([]) do |chunk, kept|
                               kept.concat(pair(chunk, lang: lang, license: license,
                                                       exclude_licenses: exclude_licenses))
                               break kept if kept.size >= limit
                             end
                           })
        terms = query.to_s.scan(WORD)
        @phrases = StoredSnippet.phrases(query)
        page.map { |pairing| build_result(pairing, terms) }
      end

      private

      # The translation sources a search reads: the registry set, narrowed
      # by --source and the --axis members when given.
      def searched_sources(source, sources)
        slugs = @translation_sources
        slugs &= [source] if source
        listed = Array(sources)
        slugs &= listed unless listed.empty?
        slugs
      end

      def expression(query)
        folded = Store::TranslationIndex.fold(query.to_s)
        parts = []
        rest = folded.gsub(/"([^"]*)"/) do
          parts << quoted(Regexp.last_match(1).scan(WORD))
          " "
        end
        rest.split(/\s+/).each do |token|
          phrase = quoted(token.scan(WORD))
          parts << (phrase && token.end_with?("*") ? "#{phrase}*" : phrase)
        end
        parts = parts.compact
        parts.empty? ? nil : parts.join(" ")
      end

      def quoted(words) = words.empty? ? nil : %("#{words.join(' ')}")

      def source_filter(slugs)
        tokens = slugs.map { |slug| %("#{Store::Indexer.source_token(slug)}") }
        "source : (#{tokens.join(' OR ')})"
      end

      # The translation lines' passage ids: bm25-ranked when the filtered
      # match set is rankable (RANK_CEILING), corpus order otherwise. The
      # raw MATCH/bm25 fragments are the standing FTS exception.
      # A rankable match set is read WHOLE (at most RANK_CEILING lines; the
      # scoring of every match dominates the read, so the whole costs about
      # what its head did): the work order counts every match, and the
      # pairing then reads the first +inner_limit+ lines of that order.
      def hits(match, inner_limit)
        dataset = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("passages_fts MATCH ?", match))
        ranked = dataset.select(Sequel.lit("rowid")).limit(RANK_CEILING + 1).count <= RANK_CEILING
        @rank_note = RANK_SKIP_NOTE unless ranked
        dataset.order(ranked ? Sequel.lit("bm25(passages_fts)") : :rowid)
               .limit(ranked ? RANK_CEILING : inner_limit)
               .select_map(Store::Indexer.fts_passage_id_expression(@fulltext))
      end

      # == The order of the page: works by how often they use the term
      #
      # bm25 normalizes by line length, and the translations are cut very
      # unevenly: a verse line or an epigram is a handful of words, a
      # Loeb prose card a page (Murray's Iliad card 1.1, 350 words, "The
      # wrath sing, goddess …"). Ranked line by line, every short line
      # that uses the word once comes before any card — the Iliad's own
      # wrath never reached the first page (measured 2026-12-26: Butler's
      # Iliad cards ranked 700th of 725 matches for "wrath"). The window
      # (the bm25 top INNER_LIMIT_FACTOR × limit lines, every match for a
      # word of a few hundred) is therefore served by WORK: translation
      # documents ordered by how many of their lines match (the best
      # bm25 place breaks a tie), each opened at its first matching line
      # in its own order, then round by round — the first page names the
      # works that use the word most, each where it first does. One
      # primary-key read of the window's lines.
      def by_work(ids)
        place = ids.each_with_index.to_h
        lines = ids.each_slice(WORK_READ_CHUNK).flat_map do |chunk|
          @catalog[:passages].where(id: chunk).select_map(%i[id document_id sequence])
        end
        works = lines.group_by { |line| line[1] }.values.map do |work|
          work.sort_by(&:last).map(&:first)
        end
        works = works.sort_by { |work| [-work.size, work.map { |id| place.fetch(id) }.min] }
        @rank_note = WORK_ORDER_NOTE unless works.empty?
        (0...(works.map(&:size).max || 0)).flat_map { |round| works.filter_map { |work| work[round] } }
      end

      # Each translation line → its original passage, in window order. A
      # line in the original's language, one whose work has no edition in
      # it, or one whose citation the original lacks drops out.
      def pair(ids, lang:, license:, exclude_licenses: nil)
        lines = translation_lines(ids)
        originals = {}
        wanted = ids.filter_map do |id|
          line = lines[id] or next
          next if lang && LanguageAliases.variants(lang).include?(line.fetch(:language))

          edition = (originals[line.fetch(:document_urn)] ||= original_edition(line, lang) || false)
          next unless edition

          [line, edition, "#{edition.fetch(:urn)}:#{anchor(line)}"]
        end
        rows = original_rows(wanted.map(&:last), license, exclude_licenses)
        wanted.filter_map do |line, edition, urn|
          row = rows[urn] or next
          { line: line, edition: edition, original: row }
        end
      end

      # The translation rows of the window, by passage id (visible only).
      def translation_lines(ids)
        visible_passages(lang: nil, license: nil)
          .where(Sequel[:passages][:id] => ids)
          .select(Sequel[:passages][:id].as(:passage_id), Sequel[:passages][:urn], Sequel[:passages][:language],
                  Sequel[:passages][:text], Sequel[:passages][:sequence], Sequel[:passages][:annotations_json],
                  Sequel[:documents][:id].as(:document_id), Sequel[:documents][:urn].as(:document_urn),
                  Sequel[:documents][:metadata_json].as(:document_metadata),
                  Sequel[:documents][:language].as(:document_language), Sequel[:sources][:slug])
          .to_hash(:passage_id)
      end

      # The original edition of a translation line's work (SiblingEdition's
      # choice — the work's own document first, else the highest version):
      # in +lang+ when named. With no +lang+, the urn:nabu families'
      # original is the bare work document (any language but the line's);
      # a CTS work has no bare document, so its original is the edition in
      # the language its CTS namespace is the literature of (greekLit's
      # Greek, latinLit's Latin — CTS_ORIGINALS). The source's most-held
      # language is only the fallback for a namespace not listed there: it
      # is no proof of the originals' language — perseus-greek holds more
      # English documents than Greek, and every English line then had no
      # original. A document that IS its work's own document is an
      # original, never a translation.
      def original_edition(line, lang)
        document = { id: line.fetch(:document_id), urn: line.fetch(:document_urn),
                     language: line.fetch(:document_language) }
        resolver = SiblingEdition.new(catalog: @catalog, families: @families)
        return nil if resolver.work_document?(document)
        return resolver.find(document, languages: LanguageAliases.variants(lang)) if lang

        if resolver.cts?(document)
          original = CTS_ORIGINALS[line.fetch(:document_urn).split(":")[2]] || dominant_language(line.fetch(:slug))
          return nil if line.fetch(:language) == original

          resolver.find(document, languages: [original])
        else
          resolver.find(document, except_languages: LanguageAliases.variants(document.fetch(:language)),
                                  work_only: true)
        end
      end

      # The language a source holds the most documents in (its originals'
      # language for a translations-bearing CTS source), from the
      # precompiled source statistics; memoized per search.
      def dominant_language(slug)
        (@dominant ||= {}).fetch(slug) do
          @dominant[slug] = @catalog[:source_stats_languages]
                            .join(:sources, id: :source_id)
                            .where(Sequel[:sources][:slug] => slug)
                            .reverse(Sequel[:source_stats_languages][:documents])
                            .get(Sequel[:source_stats_languages][:language])
        end
      end

      # The citation a translation line aligns at: its upstream corresp
      # anchor, else its own (Parallel's rule).
      def anchor(line)
        corresp = JSON.parse(line.fetch(:annotations_json) || "{}")["corresp"]
        corresp || line.fetch(:urn).delete_prefix("#{line.fetch(:document_urn)}:")
      end

      # The original passages by urn (one unique-index probe), visible and
      # under --license.
      def original_rows(urns, license, exclude_licenses = nil)
        return {} if urns.empty?

        visible_passages(lang: nil, license: license, exclude_licenses: exclude_licenses)
          .where(Sequel[:passages][:urn] => urns.uniq)
          .select(*catalog_columns, Sequel[:passages][:sequence], Sequel[:passages][:document_id])
          .to_hash(:urn)
      end

      def build_result(pairing, terms)
        line = pairing.fetch(:line)
        original = pairing.fetch(:original)
        first = anchor(line)
        Result.new(urn: original.fetch(:urn), language: original.fetch(:language), text: original.fetch(:text),
                   translation_urn: line.fetch(:urn), translation_language: line.fetch(:language),
                   snippet: StoredSnippet.build(text: line.fetch(:text), language: nil, terms: terms,
                                                preferred: @phrases),
                   covers_first: first, covers_last: covers_last(line, pairing.fetch(:edition), original),
                   document_title: original.fetch(:document_title), license_class: original.fetch(:license_class),
                   credit: original.fetch(:credit),
                   translator: JSON.parse(line.fetch(:document_metadata) || "{}")["translator"])
      end

      # The last original citation the line covers (class note): the
      # original passage before the next translation line that anchors in
      # the original, or the original's last passage when the translation
      # ends first; nil when the look-ahead is cut before either.
      def covers_last(line, edition, original)
        following = @catalog[:passages]
                    .where(document_id: line.fetch(:document_id))
                    .where { sequence > line.fetch(:sequence) }
                    .order(:sequence).limit(LOOKAHEAD + 1)
                    .select(:urn, :annotations_json)
                    .all
        next_sequence = nil
        following.first(LOOKAHEAD).each do |row|
          probe = row.merge(document_urn: line.fetch(:document_urn))
          found = @catalog[:passages].where(urn: "#{edition.fetch(:urn)}:#{anchor(probe)}")
                                     .get(:sequence)
          next if found.nil? || found <= original.fetch(:sequence)

          next_sequence = found
          break
        end
        return nil if next_sequence.nil? && following.size > LOOKAHEAD

        last_before(original.fetch(:document_id), next_sequence, edition)
      end

      def last_before(document_id, next_sequence, edition)
        dataset = @catalog[:passages].where(document_id: document_id)
        dataset = dataset.where { sequence < next_sequence } if next_sequence
        urn = dataset.reverse(:sequence).get(:urn)
        urn&.delete_prefix("#{edition.fetch(:urn)}:")
      end
    end
  end
end
