# frozen_string_literal: true

require "json"

require_relative "../languages"
require_relative "language_aliases"

module Nabu
  module Query
    # The cross-source arm of `show --parallel` (P48-r2): pairing over a
    # links-journal `kind=translation` edge at Degé FOLIO/PAGE grain.
    #
    # == Why this exists (the superseded grain verdict)
    #
    # The P48-6 crosswalk pinned "the two citation systems share no
    # vocabulary" and stopped the Kangyur↔84000 connection at document-grain
    # edges. The owner's first live pairing attempt refuted the pinned
    # wording: 84000 TEI embeds INLINE Degé folio anchors
    # (`<ref cRef="F.3.b" type="folio"/>`, ~33k across the 396 published
    # Kangyur files, plus `V<n>` volume refs on multi-volume texts carrying
    # the actual eKangyur volume numbers) — exactly the page vocabulary the
    # Esukhia shelves cite (`…derge-kangyur:toh846a:3b.1`;
    # `…toh1-6:2.1b.3` volume-prefixed). The E84000TeiParser captures them
    # per chunk ("folios" / "folios_by_toh" annotations); this class joins
    # the two sides on those tokens. Edges stay document grain — the page
    # pairing is read-time derivation, nothing new is minted.
    #
    # == The pairing (page-run blocks, both directions)
    #
    # Passages pair per Degé PAGE through the existing Parallel span-group
    # shapes: the woodblock lines of a page (or of consecutive pages beside
    # the very same chunks) render first, then the English chunks that run
    # over them once, joined, with an honest coverage label (:block) and
    # the grain in words (Group#label: "folio 72b", "paragraphs
    # 7.137–7.139"). A chunk straddling a page break is shown beside both
    # pages; it never chains pages into one run (the note on
    # #original_left_groups). A page no chunk covers renders one-sided; a chunk whose
    # folios the queried document lacks renders one-sided after the runs;
    # chunks with no folio annotation at all (front matter — summary,
    # introduction) translate nothing of the woodblock and are omitted from
    # the Kangyur-side view, while from the English side they are the
    # queried text and stay honest one-sided rows. Direction works both
    # ways; the edge's from side (the 84000 publication) is always the
    # translation side.
    #
    # == Edge resolution
    #
    # The queried document's urn is probed in both edge directions; a Derge
    # SUBTEXT (toh1-6) additionally reaches the edge minted on its toh1
    # container parent (the toh_base join lands there), picking the
    # publication whose slug matches its own. In the other direction an
    # edge pointing at a passage-less container refines to the
    # passage-bearing subtext named by the publication's own "toh" keys.
    # A multi-Toh publication pairs its primary witness (own slug) and
    # selects that witness's keyed folio stream.
    #
    # == Language semantics
    #
    # The edge has exactly ONE counterpart per direction, so `--parallel
    # LANG` is honored iff LANG names that counterpart's language
    # (ISO 639 B/T/two-letter variants folded, and the historical Tibetan
    # stages xct/otb folded to bod so `--parallel bo` reaches the xct
    # shelf); otherwise Parallel::TranslationMismatch names the language
    # that would work — an honest error, never a silent miss.
    class FolioParallel
      KIND = "translation"

      # Historical-stage fold for --parallel matching ONLY (stored codes
      # never change): Classical/Old Tibetan answer to the modern bo/bod.
      STAGE_FOLD = { "xct" => "bod", "otb" => "bod" }.freeze

      # The resolved counterpart document row plus the built groups.
      Pairing = Data.define(:counterpart, :groups)

      # +names+: anything answering #language_name(code), for the words of
      # a refusal; nil falls back to the library's own names.
      def initialize(catalog:, journal:, names: nil)
        @catalog = catalog
        @journal = journal
        @names = names
        @counterparts = {}
        @marks = {}
      end

      # Pair +document+ (a Parallel#locate row) against its translation-edge
      # counterpart. Returns a Pairing, or nil when no edge/counterpart
      # exists (the caller keeps the honest right-nil Result). Raises
      # Parallel::TranslationMismatch when the edge exists but +lang+ does
      # not name the counterpart's language.
      def pair(document, lang:)
        counterpart, direction = counterpart(document)
        return nil if counterpart.nil?

        ensure_language!(document, counterpart, lang, direction)
        groups = if direction == :translation_left
                   translation_left_groups(document, counterpart)
                 else
                   original_left_groups(document, counterpart)
                 end
        Pairing.new(counterpart: counterpart, groups: groups)
      end

      # [counterpart document row, :translation_left | :original_left] —
      # the other side of +document+'s stored translation link, before any
      # language is chosen — or nil when there is no link (or no journal).
      def counterpart(document)
        return nil if @journal.nil?

        key = document.fetch(:urn)
        return @counterparts[key] if @counterparts.key?(key)

        edge, direction = edge_for(document)
        row = edge && resolve_counterpart(document, edge, direction)
        @counterparts[key] = row && [row, direction]
      end

      private

      # -- edge resolution ---------------------------------------------------

      # [edge row, :translation_left | :original_left], or nil. Determinism:
      # the edge whose far side matches the document's own slug wins, then
      # urn order.
      def edge_for(document)
        urn = document.fetch(:urn)
        rows = edges(from_urn: urn)
        return [pick_edge(rows, urn, :to_urn), :translation_left] unless rows.empty?

        rows = edges(to_urn: urn)
        rows = parent_edges(document) if rows.empty?
        return nil if rows.empty?

        [pick_edge(rows, urn, :from_urn), :original_left]
      end

      def edges(criteria)
        @journal[:links].where(kind: KIND).where(criteria).all
      end

      # The container hop: a derge subtext's edge lives on its parent (the
      # toh_base join) — reach it through the document's own "parent"
      # metadata, never by guessing slugs.
      def parent_edges(document)
        parent = parent_urn(document)
        parent ? edges(to_urn: parent) : []
      end

      def pick_edge(rows, urn, far_side)
        own = slug_of(urn)
        rows.min_by { |row| [slug_of(row.fetch(far_side)) == own ? 0 : 1, row.fetch(far_side)] }
      end

      def parent_urn(document)
        parent = document_metadata(document.fetch(:id))["parent"]
        return nil unless parent.is_a?(String) && !parent.empty?

        urn = document.fetch(:urn)
        "#{urn[0..urn.rindex(':')]}#{parent}"
      end

      # The counterpart document row. When the queried side is the
      # translation and the edge lands on a passage-less container, refine
      # to the subtext the publication's own "toh" keys name (class note).
      def resolve_counterpart(document, edge, direction)
        other = direction == :translation_left ? edge.fetch(:to_urn) : edge.fetch(:from_urn)
        row = document_row(other)
        return row unless direction == :translation_left
        return row if row && passages?(row)

        prefix = other[0..other.rindex(":")]
        document_metadata(document.fetch(:id)).fetch("toh", []).each do |key|
          candidate = document_row("#{prefix}#{key}")
          return candidate if candidate && passages?(candidate)
        end
        row
      end

      def passages?(row)
        !passages_of(row).empty?
      end

      def document_row(urn)
        @catalog[:documents].where(urn: urn).select(:id, :urn, :title, :language).first
      end

      def document_metadata(document_id)
        json = @catalog[:documents].where(id: document_id).get(:metadata_json)
        parsed = json && JSON.parse(json)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end

      # -- language ----------------------------------------------------------

      # The refusal is read on the page as well as the command line, so it
      # speaks in words: the languages by name, no flags, no addresses.
      def ensure_language!(document, counterpart, lang, direction)
        stored = counterpart.fetch(:language).to_s
        return if expand(lang).intersect?(expand(stored))

        role = direction == :translation_left ? "original" : "translation"
        own = language_words(document.fetch(:language).to_s)
        raise Parallel::TranslationMismatch.new(
          "This #{own} text is paired with its #{role} in #{language_words(stored)} only; " \
          "nothing in #{language_words(lang)} is paired with it. Name no language to see " \
          "the #{role} beside it.", counterpart_language: stored
        )
      end

      # "Classical Tibetan (xct)": the language's name with its code, or
      # the code alone when no name is held.
      def language_words(code)
        name = @names ? @names.language_name(code) : Nabu::Languages.new(catalog: @catalog).name(code)
        name && name != code ? "#{name} (#{code})" : code
      end

      def expand(code)
        variants = Nabu::Query::LanguageAliases.variants(code)
        variants | variants.filter_map { |c| STAGE_FOLD[c] }
      end

      # -- the page-run pairing ----------------------------------------------

      # Kangyur side queried: pages of the woodblock lines drive; each run
      # of pages an English chunk-set covers renders as one :block.
      #
      # The grain is the page: each page shows beside it the chunks that run
      # over it, and consecutive pages beside the very same chunks merge
      # into one block. A chunk that straddles a page break is shown beside
      # both pages — it never pulls the next page, and that page's chunks
      # the page after, into one run: prose paragraphs straddle nearly
      # every break, and the old transitive run chained a whole work into
      # a single block (every passage shown beside the opening lines).
      def original_left_groups(left_doc, right_doc)
        pages, page_lines, page_index = page_map(passage_lines(left_doc))
        chunks = renumbered(folio_chunks(right_doc, stream_slugs(left_doc.fetch(:urn)), bare_aliases(pages)), pages)
                 .reject { |c| c[:folios].nil? }
        on_page = Hash.new { |hash, key| hash[key] = [] }
        orphans = []
        chunks.each do |chunk|
          held = chunk[:folios].select { |token| page_index.key?(token) }
          held.empty? ? orphans << chunk : held.each { |token| on_page[token] << chunk }
        end

        groups = []
        merge_runs(pages) { |page| on_page.fetch(page, []).map { |c| c[:seq] } }.each do |run, seqs|
          originals = run.flat_map { |page| page_lines[page] }
          if seqs.empty?
            originals.each { |line| groups << one_sided_original(line) }
          else
            members = on_page.fetch(run.first)
            groups << block(originals, joined_line(members.map { |m| m[:line] }), chunk_span_label(members),
                            label: paragraph_label(members))
          end
        end
        orphans.each { |chunk| groups << one_sided_translation(chunk[:line]) }
        groups
      end

      # English side queried: the chunks drive; each chunk is shown beside
      # the pages it runs over, and consecutive chunks over the very same
      # pages merge, their pages' woodblock lines rendered once, joined.
      # Folio-less chunks (front matter) stay honest one-sided left rows.
      # (The page grain note on #original_left_groups: a straddle never
      # chains.)
      def translation_left_groups(left_doc, right_doc)
        pages, page_lines, page_index = page_map(passage_lines(right_doc))
        chunks = renumbered(folio_chunks(left_doc, stream_slugs(right_doc.fetch(:urn)), bare_aliases(pages)), pages)

        groups = []
        covered = {}
        runs = merge_runs(chunks) do |chunk|
          (chunk[:folios] || []).select { |token| page_index.key?(token) }.sort_by { |token| page_index[token] }
        end
        runs.each do |members, tokens|
          if tokens.empty?
            members.each { |chunk| groups << one_sided_original(chunk[:line]) }
            next
          end
          tokens.each { |token| covered[token] = true }
          lines = tokens.flat_map { |token| page_lines[token] }
          groups << block(members.map { |m| m[:line] }, joined_line(lines), page_span_label(tokens),
                          label: folio_label(tokens))
        end
        pages.reject { |token| covered[token] }.each do |token|
          page_lines[token].each { |line| groups << one_sided_translation(line) }
        end
        groups
      end

      # Consecutive +items+ whose key (the block given) is equal, merged:
      # [[items, key], …] in order.
      def merge_runs(items)
        runs = []
        items.each do |item|
          key = yield(item)
          if runs.last && runs.last[1] == key
            runs.last[0] << item
          else
            runs << [[item], key]
          end
        end
        runs
      end

      # "folio 72b", "folios 72a–72b", "volume 2, folio 1b".
      def folio_label(tokens)
        words = tokens.map { |token| folio_words(token) }
        words.size == 1 ? "folio #{words.first}" : "folios #{words.first}–#{words.last}"
      end

      def folio_words(token)
        volume, page = token.include?(".") ? token.split(".", 2) : [nil, token]
        words = volume ? "#{page} (volume #{volume})" : page
        (mark = @marks[token]) ? "#{words} (#{mark} in the translation)" : words
      end

      # The translation numbers the folios otherwise than the held block
      # (84000's toh509 marks 41b–42b where the held lines run 24b–25b;
      # toh583 and toh1066 are one folio apart): when none of its marks
      # meets a held page, and its marks, in reading order, run over as
      # many pages as the held text holds, the n-th marked page is the n-th
      # held page. Each mapped page keeps the translation's own mark for
      # its label (#folio_words). Otherwise the chunks stand as marked.
      def renumbered(chunks, pages)
        marked = chunks.flat_map { |chunk| chunk[:folios] || [] }.uniq
        return chunks if marked.empty? || marked.size != pages.size || marked.intersect?(pages)

        map = marked.zip(pages).to_h
        map.each { |mark, page| @marks[page] = mark }
        chunks.map { |chunk| chunk[:folios] ? chunk.merge(folios: chunk[:folios].map { |token| map[token] }) : chunk }
      end

      # "paragraph 7.139", "paragraphs 7.137–7.139".
      def paragraph_label(members)
        first = members.first[:line].suffix.delete_prefix(":")
        last = members.last[:line].suffix.delete_prefix(":")
        first == last ? "paragraph #{first}" : "paragraphs #{first}–#{last}"
      end

      # -- row shaping ---------------------------------------------------------

      # [Line] in sequence order (the Parallel shape; anchor unused here).
      def passage_lines(document)
        urn = document.fetch(:urn)
        passages_of(document).map { |row| line(row, urn) }
      end

      # All passages with their folio span for the selected witness stream:
      # the keyed stream matching a slug when one exists, else the unkeyed
      # main stream. nil folios = a chunk before any anchor (front matter).
      # +aliases+ (#bare_aliases) carries a bare folio mark onto the
      # volume-prefixed page of the same number.
      def folio_chunks(document, slugs, aliases = {})
        urn = document.fetch(:urn)
        passages_of(document).each_with_index.map do |row, seq|
          annotations = parse_annotations(row[:annotations_json])
          keyed = annotations["folios_by_toh"]
          folios = slugs.filter_map { |slug| keyed && keyed[slug] }.first || annotations["folios"]
          folios = folios.map { |token| aliases.fetch(token, token) }.uniq if folios.is_a?(Array)
          { line: line(row, urn), folios: folios, seq: seq }
        end
      end

      # { "129a" => "50.129a" } — a Degé text whose lines run into a second
      # volume cites every page volume-prefixed (toh112: one stray line of
      # volume 51 after 2,344 of volume 50), while 84000's English, inside
      # one volume, marks its folios bare. A bare mark meets the page of
      # that number in the first volume (in reading order) that holds it;
      # a bare page the text itself holds is never re-aimed. Where the
      # English carries its own volume marks its tokens are prefixed and
      # match directly.
      def bare_aliases(pages)
        held = pages.to_h { |token| [token, true] }
        pages.each_with_object({}) do |token, aliases|
          volume, page = token.split(".", 2)
          next if page.nil? || held.key?(page)

          aliases[page] ||= token unless volume.nil?
        end
      end

      def passages_of(document)
        @catalog[:passages]
          .where(document_id: document.fetch(:id))
          .order(:sequence)
          .select(:urn, :text, :withdrawn, :annotations_json)
      end

      def line(row, document_urn)
        Parallel::Line.new(
          suffix: row.fetch(:urn).delete_prefix(document_urn), urn: row.fetch(:urn),
          text: row.fetch(:text), withdrawn: [true, 1].include?(row.fetch(:withdrawn)), anchor: nil
        )
      end

      def parse_annotations(json)
        return {} if json.nil? || json.empty?

        parsed = JSON.parse(json)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end

      # -- pages and labels ----------------------------------------------------

      # [ordered page tokens, token → lines, token → position].
      def page_map(lines)
        pages = []
        page_lines = {}
        lines.each do |line|
          token = page_of(line.suffix)
          (page_lines[token] ||= (pages << token; [])) << line # rubocop:disable Style/Semicolon
        end
        [pages, page_lines, pages.each_with_index.to_h]
      end

      # A derge suffix's page component in the folio-token vocabulary:
      # ":3b.4" → "3b"; ":1.277b.6" (multi-volume) → "1.277b"; a ":bN"
      # collision counter never reaches the page.
      def page_of(suffix)
        citation = suffix.delete_prefix(":").split(":").first.to_s
        segments = citation.split(".")
        if segments[0]&.match?(/\A\d+\z/) && segments[1]&.match?(/\A\d+x?[ab]\z/)
          "#{segments[0]}.#{segments[1]}"
        else
          segments[0].to_s
        end
      end

      # The folio streams a derge document answers to: its own slug and,
      # for a subtext, the base Toh number (the parser's toh_base rule —
      # part suffixes strip, letter suffixes stay).
      def stream_slugs(urn)
        slug = slug_of(urn)
        [slug, slug.sub(/-\d+\z/, "")].uniq
      end

      def slug_of(urn)
        urn.split(":").last.to_s
      end

      def chunk_span_label(members)
        first = members.first[:line].suffix
        last = members.last[:line].suffix
        first == last ? first : "#{first}–#{last}"
      end

      def page_span_label(tokens)
        tokens.size == 1 ? ":#{tokens.first}" : ":#{tokens.first}–:#{tokens.last}"
      end

      # -- group builders (the Parallel shapes) --------------------------------

      def block(originals, translation, anchor, label: nil)
        Parallel::Group.new(
          kind: :block, anchor: anchor,
          covers_first: originals.first.suffix, covers_last: originals.last.suffix,
          originals: originals, translation: translation,
          clipped: false, shown_first: originals.first.suffix, shown_last: originals.last.suffix,
          label: label
        )
      end

      def joined_line(lines)
        Parallel::Line.new(
          suffix: lines.first.suffix, urn: lines.first.urn,
          text: lines.map(&:text).join(" "), withdrawn: lines.any?(&:withdrawn), anchor: nil
        )
      end

      def one_sided_original(line)
        Parallel::Group.new(
          kind: :original, anchor: nil, covers_first: line.suffix, covers_last: line.suffix,
          originals: [line], translation: nil,
          clipped: false, shown_first: line.suffix, shown_last: line.suffix
        )
      end

      def one_sided_translation(line)
        Parallel::Group.new(
          kind: :translation, anchor: line.suffix, covers_first: nil, covers_last: nil,
          originals: [], translation: line,
          clipped: false, shown_first: nil, shown_last: nil
        )
      end
    end
  end
end
