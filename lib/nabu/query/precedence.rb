# frozen_string_literal: true

require_relative "../store/same_sentence_links"
require_relative "date_basis"
require_relative "language_stage"

module Nabu
  module Query
    # The one ordering rule the reading surfaces share: the source before
    # its quotations.
    #
    # == The rule
    #
    # When two passages hold the same words, the one composed earlier is
    # the source and the later one quotes it — a text cannot quote what
    # was written after it. So a passage of an earlier-composed work ranks
    # ahead of the passages that hold its words later; within each tier the
    # engine's own relevance order stands. Applied in two places:
    #
    # - `parallels`: the hits composed BEFORE the anchor are the candidate
    #   sources of its words (Matthew 4:4 quoting Deuteronomy 8:3) and lead;
    #   the rest — the anchor's reception — follow, each tier by score.
    # - `search` (a query of two or more plain words): the hits that hold
    #   the query as one phrase share its words; the earliest-composed of
    #   them is the work itself (Iliad 1.1 for "μῆνιν ἄειδε") and leads,
    #   the later holders — quotations — follow in rank order. A single word
    #   is not a quotation, and a query whose words stand apart in a hit is
    #   co-occurrence, not shared text: neither reorders anything.
    #
    # == The date of a passage
    #
    # The composition date of its work, never an edition's print year: the
    # document's own dated rows (document_axes), ranked composition, then
    # the author's lifetime, then artifact (an inscription's or papyrus's own date — the text existed
    # by then), then attributed (a reference work's date of the manuscript —
    # the same claim, a third party's), then the silver estimate, the earliest bound
    # (coalesce(not_before, not_after)) of the best class present. A
    # document that carries no composition date takes its work's (the work
    # registry: the composition dates of the work's editions and excerpts),
    # so an undated edition (SBLGNT's Matthew) dates with its work. Copies
    # of one passage (Query::PassageCopies) date together: the earliest of
    # their members. An undated passage is never a source — it keeps its
    # relevance place among the rest, and an undated anchor reorders
    # nothing.
    module Precedence
      COMPOSITION = "composition"
      LIFETIME = DateBasis::LIFETIME
      # The date classes that date a TEXT, best first; an edition's print
      # year ("edition") never does. An author's lifetime bounds the text
      # (after a composition date, before a copy's own date).
      DATE_CLASSES = [COMPOSITION, LIFETIME, "artifact", "attributed", "silver"].freeze
      # The author-anchored tiers whose span may overlap the work it dates
      # (an author's life, a corpus's era code): never earlier than a work
      # date it overlaps.
      SPAN_TIERS = [COMPOSITION, LIFETIME].freeze
      # The tiers a candidate year ranks by: the cited work date (the work's
      # own year — DateBasis::WORK_AXIS_SOURCE) before every other
      # composition row, which may date only the author (a life span: the
      # earliest bound would be a birth year), then the classes above.
      WORK_TIER = "work"
      # const: an aligned verse's date (PassageCopies#aligned_points) — a
      # copy's own claim, never an author-era span.
      ALIGNED_TIER = "aligned"
      DATE_TIERS = [WORK_TIER, *DATE_CLASSES].freeze
      # A plain-word query: letters, marks, digits and spaces only, once
      # balanced phrase quotes are dropped. Phrase quotes only bind the
      # words together — the very claim the rule tests — so "μῆνιν ἄειδε"
      # quoted and unquoted order alike. Other FTS syntax (prefix stars,
      # operators, parentheses, an unbalanced quote) is the reader's own
      # request and is left alone.
      PLAIN_QUERY = /\A[\p{L}\p{M}\p{N}\s]+\z/
      PHRASE_QUOTE = '"'
      QUOTED = /"([^"]*)"/
      QUOTED_PUNCTUATION = /[\p{P}\p{S}]/
      # The sentence marks that are no search syntax between unquoted
      # words: comma, full stop, semicolon, the exclamation and question
      # marks, and the Greek question mark and raised dot.
      SENTENCE_PUNCTUATION = /[,.;!?;··]/
      # const: the holders past the ranked page are looked up only when the
      # page's match selects at most this many passages — an index-read
      # bound (ids only; measured 2026-12-26 on the live library: 2,242
      # matches of "in principio erat verbum" read and dated in under a
      # second), not a corpus census. A commoner phrase keeps the page rule.
      HOLDER_CAP = 3000
      # const: the earliest-dated matches past the page checked for the
      # phrase, and the holders at the earliest point built as hits — read
      # bounds, not a census.
      BEYOND_CHECKED = 200
      BEYOND_SHOWN = 20
      # const: urns or ids per catalog read (an IN-list bound)
      SLICE = 500
      # const: a `search` reads this many ranked hits per shown hit before the
      # rule picks the source: the work itself may rank below its
      # quotations (a fetch multiplier, not a corpus census).
      SEARCH_FETCH = 5
      # The note a search page carries when the rule moved its head.
      SEARCH_NOTE = "the earliest-composed text holding these words as one phrase leads " \
                    "(the work itself before the later texts that quote it); the rest keep their rank"
      # const: the roles whose composition date is the work's (a
      # translation's or a witness's own date is not) — a fixed vocabulary.
      WORK_ROLES = %w[edition excerpt].freeze

      module_function

      # One document's dating for the rule: the earliest year of its best
      # tier, the tier, and the latest bound of that tier's rows (an
      # author-era span's end).
      Point = Data.define(:year, :tier, :last)

      # document id => the year that dates its text (absent when nothing
      # does). One read of the documents' own rows, one of their works'.
      def points(catalog, document_ids) = point_details(catalog, document_ids).transform_values(&:year)

      # document id => its Point (absent when nothing dates it).
      def point_details(catalog, document_ids)
        ids = document_ids.compact.uniq
        return {} if ids.empty? || !catalog.table_exists?(:document_axes)

        candidates = Hash.new { |hash, key| hash[key] = [] }
        dated_rows(catalog, ids).each do |id, klass, lane, year, last|
          candidates[id] << [tier(klass, lane), year, last]
        end
        work_rows(catalog, ids).each { |id, klass, lane, year, last| candidates[id] << [tier(klass, lane), year, last] }
        candidates.transform_values do |rows|
          best = rows.min_by { |klass, _, _| DATE_TIERS.index(klass) }.first
          mine = rows.select { |klass, _, _| klass == best }
          Point.new(year: mine.map { |_, year, _| year }.min, tier: best,
                    last: mine.map { |_, year, last| last || year }.max)
        end
      end

      # +items+ reordered by the rule: those whose point (the block) is
      # earlier than +before+ first, each tier in its given order. Nothing
      # moves when +before+ is unknown.
      def sources_first(items, before:)
        return items if before.nil?

        sources, rest = items.partition do |item|
          point = yield(item)
          point && point < before
        end
        sources + rest
      end

      # The search tier: +results+ (ranked hits) with the earliest-composed
      # holders of +query+ as a phrase first. +copies+ is a PassageCopies
      # over the same catalog (copies of one passage date together — the
      # hub's aligned copies of a verse from the whole library, not only
      # the page's). +searcher+ (the Query::Search that served the page)
      # reaches the holders the ranked page did not: the work's own line
      # can rank below a page of its quotations (#beyond). +admit+ keeps
      # out a holder the page itself would not show (a restricted class).
      def search_order(results, query:, lang:, catalog:, copies:, searcher: nil, admit: nil)
        keys = phrases(query, lang)
        return results if keys.empty? || results.empty?

        extra = beyond(results, keys, catalog: catalog, copies: copies, searcher: searcher)
        extra = extra.select(&admit) if admit
        pool = results + extra
        return results if pool.size < 2

        lead = leading(pool, keys, catalog: catalog, copies: copies)
        return results if lead.empty?

        led = lead.to_set(&:urn)
        lead + results.reject { |result| led.include?(result.urn) }
      end

      # The search tier on any page +searcher+ served: a ranked page whole
      # (#search_order); a page too common to rank whose leading hits hold
      # the query as one phrase (Search#phrase_lead) on those hits only,
      # the sample after them as drawn; any other sampled page as it is.
      def page_order(results, searcher:, **)
        lead = searcher.respond_to?(:phrase_lead) ? searcher.phrase_lead : nil
        return search_order(results, searcher: searcher, **) if searcher.rank_note.nil?
        return results unless lead&.positive?

        head = search_order(results.first(lead), searcher: searcher, **)
        shown = head.to_set(&:urn)
        head + results.drop(lead).reject { |result| shown.include?(result.urn) }
      end

      # The earliest-composed holders in +pool+, the work's own line first
      # (#own_line_first); [] when no holder is dated.
      def leading(pool, keys, catalog:, copies:)
        urns = pool.map(&:urn)
        roots = copies.components(urns)
        documents = copies.document_ids(urns)
        dates = component_points(roots, documents, point_details(catalog, documents.values),
                                 copies.aligned_points(urns))
        held = phrase_holders(catalog, urns, keys).map { |urn| roots[urn] }.uniq
        keyed = lead_keys(dates.slice(*held))
        earliest = keyed.values.min
        return [] if earliest.nil?

        lead = pool.select do |result|
          root = roots[result.urn]
          held.include?(root) && keyed[root] == earliest
        end
        own_line_first(lead, catalog: catalog, documents: documents, copies: copies)
      end

      # Copies of one passage share its date, so the earliest tier can hold
      # an edition, a treebank's excerpt of it and a manuscript
      # transcription at once. The work's own line leads: a document the
      # work registry files as the work's edition first, then a passage the
      # alignment hub places at its verse; within each, the given order.
      def own_line_first(lead, catalog:, documents:, copies:)
        return lead if lead.size < 2

        editions = edition_documents(catalog, lead.filter_map { |result| documents[result.urn] })
        aligned = copies.aligned_points(lead.map(&:urn))
        lead.each_with_index.sort_by do |result, index|
          [editions.include?(documents[result.urn]) ? 0 : 1, aligned.key?(result.urn) ? 0 : 1, index]
        end.map(&:first)
      end

      # The document ids among +ids+ that the work registry files as a
      # work's edition (none when the registry is not built).
      def edition_documents(catalog, ids)
        return Set.new if ids.empty? || !Store::WorkRegistry.available?(catalog)

        catalog[Store::WorkRegistry::HOLDINGS].where(document_id: ids, role: "edition")
                                              .select_map(:document_id).to_set
      end

      # Holders past the ranked page, as results: every passage the page's
      # own match selects (Search#phrase_match_ids — ids only, under the
      # page's filters, none when more than HOLDER_CAP match) is dated by
      # key, the earliest are checked for the phrase, and those at the
      # earliest dated point are built. [] without a searcher.
      def beyond(results, keys, catalog:, copies:, searcher:)
        ids = searcher.respond_to?(:phrase_match_ids) ? searcher.phrase_match_ids(cap: HOLDER_CAP) : nil
        return [] if ids.nil? || ids.empty?

        shown = results.to_set(&:urn)
        rows = ids.each_slice(SLICE).flat_map do |slice|
          catalog[:passages].where(id: slice).select_map(%i[id urn document_id])
        end
        rows.reject! { |_, urn, _| shown.include?(urn) }
        candidates = earliest_candidates(rows, catalog: catalog, copies: copies)
        verified = phrase_holders(catalog, candidates.map(&:last), keys).to_set
        found = candidates.select { |_, _, urn| verified.include?(urn) }
        return [] if found.empty?

        first = found.first.first
        searcher.results_for(found.take_while { |point, _, _| point == first }.first(BEYOND_SHOWN).map { _2 })
      end

      # [point, id, urn] for the earliest-dated of +rows+ ([id, urn,
      # document id]), earliest first: the document's own date or its
      # aligned verse's, at most BEYOND_CHECKED of them.
      def earliest_candidates(rows, catalog:, copies:)
        return [] if rows.empty?

        dates = points(catalog, rows.map(&:last))
        aligned = copies.aligned_points(rows.map { |_, urn, _| urn })
        dated = rows.filter_map do |id, urn, document_id|
          point = [dates[document_id], aligned[urn]].compact.min
          [point, id, urn] if point
        end
        dated.min(BEYOND_CHECKED) { |left, right| left.first(2) <=> right.first(2) }
      end

      # root => the Point of the component's members (their documents'
      # dates and, by urn, their aligned verses'): the work's own date when
      # a member carries it — the members are copies of one passage, so
      # the work's year dates them all — else the earliest.
      def component_points(roots, document_ids, by_document, by_urn = {})
        members = Hash.new { |hash, key| hash[key] = [] }
        roots.each do |urn, root|
          members[root] << by_document[document_ids[urn]] if by_document[document_ids[urn]]
          members[root] << Point.new(year: by_urn[urn], tier: ALIGNED_TIER, last: by_urn[urn]) if by_urn[urn]
        end
        members.transform_values do |points|
          work = points.select { |point| point.tier == WORK_TIER }
          (work.empty? ? points : work).min_by(&:year)
        end
      end

      # root => its sort key [year, demoted]: the earliest wins. A work's
      # own date (the work-date lane) is the better claim than an author-era
      # composition span (an author's life, a corpus's era code) that
      # overlaps it: such a span is not earlier than the work, so it sorts
      # after the earliest work date; a span ending before it still leads
      # (the older author the later work quotes).
      def lead_keys(dates)
        work_start = dates.values.select { |point| point.tier == WORK_TIER }.map(&:year).min
        dates.transform_values do |point|
          if work_start && SPAN_TIERS.include?(point.tier) && point.last >= work_start
            [work_start, 1]
          else
            [point.year, 0]
          end
        end
      end

      # The query's folded words as one space-joined phrase, or nil when the
      # query is not two or more plain words (balanced phrase quotes
      # dropped first).
      def phrase(query, lang) = phrases(query, lang).first

      # Every fold of the query (Normalize.query_forms: the generic form and
      # each language's) as a phrase key: the index matched any of them, so
      # a passage holding any one holds the phrase — the Greek fold's final
      # σ ("λογοσ") is not the generic form's ς.
      def phrases(query, lang)
        lang = LanguageStage.code(lang) if LanguageStage.staged?(lang) # the fold is the language's
        Nabu::Normalize.query_forms(query.to_s, language: lang).filter_map do |form|
          form = unquoted(form)
          next unless form&.match?(PLAIN_QUERY)

          words = Store::SameSentenceLinks.key_text(form).split
          words.join(" ") if words.size >= 2
        end.uniq
      end

      # +form+ with its phrase quotes dropped, or nil when they do not pair.
      # Inside a pair, punctuation is part of the quoted text, which the
      # index drops ("Catilina, patientia nostra"); outside, it is syntax —
      # except the sentence marks between unquoted words (a line pasted
      # from an edition), which are no search syntax and drop alike.
      def unquoted(form)
        return form.gsub(SENTENCE_PUNCTUATION, " ") unless form.include?(PHRASE_QUOTE)
        return nil if form.count(PHRASE_QUOTE).odd?

        form.gsub(QUOTED) { " #{Regexp.last_match(1).gsub(QUOTED_PUNCTUATION, ' ')} " }
      end

      # The urns whose stored search form holds any of +keys+ (or one
      # phrase) as consecutive words (punctuation dropped, the
      # same-sentence key fold).
      def phrase_holders(catalog, urns, keys)
        needles = Array(keys).map { |key| " #{key} " }
        urns.each_slice(SLICE).flat_map do |slice|
          catalog[:passages].where(urn: slice).select_map(%i[urn text_search]).filter_map do |urn, text|
            folded = " #{Store::SameSentenceLinks.key_text(text)} "
            urn if needles.any? { |needle| folded.include?(needle) }
          end
        end
      end

      def dated_rows(catalog, ids)
        catalog[:document_axes].where(document_id: ids, date_class: DATE_CLASSES)
                               .exclude(not_before: nil, not_after: nil)
                               .select_map([:document_id, :date_class, :axis_source,
                                            Sequel.function(:coalesce, :not_before, :not_after).as(:year),
                                            Sequel.function(:coalesce, :not_after, :not_before).as(:last)])
      end

      # A candidate's tier: the work-date lane's rows apart from the rest of
      # their class.
      def tier(klass, lane) = lane == DateBasis::WORK_AXIS_SOURCE ? WORK_TIER : klass

      # [document id, class, lane, year, last] for every composition or lifetime date of an edition or
      # excerpt of a work the document holds (the registry; none when it is
      # not built).
      def work_rows(catalog, ids)
        holdings = Store::WorkRegistry::HOLDINGS
        return [] unless Store::WorkRegistry.available?(catalog)

        mine = catalog[holdings].where(document_id: ids).exclude(role: "witness").select(:document_id, :work_id)
        catalog.from(mine.as(:mine))
               .join(Sequel[holdings].as(:them), work_id: Sequel[:mine][:work_id])
               .join(:document_axes, document_id: Sequel[:them][:document_id])
               .where(Sequel[:them][:role] => WORK_ROLES, Sequel[:document_axes][:date_class] => SPAN_TIERS)
               .exclude(Sequel[:document_axes][:not_before] => nil, Sequel[:document_axes][:not_after] => nil)
               .select_map([Sequel[:mine][:document_id], Sequel[:document_axes][:date_class],
                            Sequel[:document_axes][:axis_source],
                            Sequel.function(:coalesce, Sequel[:document_axes][:not_before],
                                            Sequel[:document_axes][:not_after]).as(:year),
                            Sequel.function(:coalesce, Sequel[:document_axes][:not_after],
                                            Sequel[:document_axes][:not_before]).as(:last)])
      end
    end
  end
end
