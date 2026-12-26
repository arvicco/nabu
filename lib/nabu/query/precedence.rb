# frozen_string_literal: true

require_relative "../store/same_sentence_links"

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
    # artifact (an inscription's or papyrus's own date — the text existed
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
      # The date classes that date a TEXT, best first; an edition's print
      # year ("edition") never does.
      DATE_CLASSES = [COMPOSITION, "artifact", "attributed", "silver"].freeze
      # A plain-word query: letters, marks, digits and spaces only, once
      # balanced phrase quotes are dropped. Phrase quotes only bind the
      # words together — the very claim the rule tests — so "μῆνιν ἄειδε"
      # quoted and unquoted order alike. Other FTS syntax (prefix stars,
      # operators, parentheses, an unbalanced quote) is the reader's own
      # request and is left alone.
      PLAIN_QUERY = /\A[\p{L}\p{M}\p{N}\s]+\z/
      PHRASE_QUOTE = '"'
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

      # document id => the year that dates its text (absent when nothing
      # does). One read of the documents' own rows, one of their works'.
      def points(catalog, document_ids)
        ids = document_ids.compact.uniq
        return {} if ids.empty? || !catalog.table_exists?(:document_axes)

        candidates = Hash.new { |hash, key| hash[key] = [] }
        dated_rows(catalog, ids).each { |id, klass, year| candidates[id] << [klass, year] }
        work_rows(catalog, ids).each { |id, year| candidates[id] << [COMPOSITION, year] }
        candidates.transform_values do |rows|
          best = rows.min_by { |klass, _| DATE_CLASSES.index(klass) }.first
          rows.select { |klass, _| klass == best }.map(&:last).min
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
      # over the same catalog (copies of one passage date together).
      def search_order(results, query:, lang:, catalog:, copies:)
        phrase = phrase(query, lang)
        return results if phrase.nil? || results.size < 2

        urns = results.map(&:urn)
        roots = copies.components(urns)
        documents = copies.document_ids(urns)
        dates = component_points(roots, documents, points(catalog, documents.values))
        held = phrase_holders(catalog, urns, phrase).map { |urn| roots[urn] }.uniq
        earliest = held.filter_map { |root| dates[root] }.min
        return results if earliest.nil?

        sources, rest = results.partition do |result|
          root = roots[result.urn]
          held.include?(root) && dates[root] == earliest
        end
        sources + rest
      end

      # root => the earliest point among the component's members.
      def component_points(roots, document_ids, by_document)
        roots.each_with_object({}) do |(urn, root), out|
          point = by_document[document_ids[urn]]
          next if point.nil?

          out[root] = [out[root], point].compact.min
        end
      end

      # The query's folded words as one space-joined phrase, or nil when the
      # query is not two or more plain words (balanced phrase quotes
      # dropped first).
      def phrase(query, lang)
        forms = Nabu::Normalize.query_forms(query.to_s, language: lang)
        form = unquoted(forms.first.to_s)
        return nil unless form&.match?(PLAIN_QUERY)

        words = Store::SameSentenceLinks.key_text(form).split
        words.size < 2 ? nil : words.join(" ")
      end

      # +form+ with its phrase quotes dropped, or nil when they do not pair.
      def unquoted(form)
        return form unless form.include?(PHRASE_QUOTE)
        return nil if form.count(PHRASE_QUOTE).odd?

        form.delete(PHRASE_QUOTE)
      end

      # The urns whose stored search form holds +phrase+ as consecutive
      # words (punctuation dropped, the same-sentence key fold).
      def phrase_holders(catalog, urns, phrase)
        needle = " #{phrase} "
        catalog[:passages].where(urn: urns).select_map(%i[urn text_search]).filter_map do |urn, text|
          urn if " #{Store::SameSentenceLinks.key_text(text)} ".include?(needle)
        end
      end

      def dated_rows(catalog, ids)
        catalog[:document_axes].where(document_id: ids, date_class: DATE_CLASSES)
                               .exclude(not_before: nil, not_after: nil)
                               .select_map([:document_id, :date_class,
                                            Sequel.function(:coalesce, :not_before, :not_after).as(:year)])
      end

      # [document id, year] for every composition date of an edition or
      # excerpt of a work the document holds (the registry; none when it is
      # not built).
      def work_rows(catalog, ids)
        holdings = Store::WorkRegistry::HOLDINGS
        return [] unless Store::WorkRegistry.available?(catalog)

        mine = catalog[holdings].where(document_id: ids).exclude(role: "witness").select(:document_id, :work_id)
        catalog.from(mine.as(:mine))
               .join(Sequel[holdings].as(:them), work_id: Sequel[:mine][:work_id])
               .join(:document_axes, document_id: Sequel[:them][:document_id])
               .where(Sequel[:them][:role] => WORK_ROLES, Sequel[:document_axes][:date_class] => COMPOSITION)
               .exclude(Sequel[:document_axes][:not_before] => nil, Sequel[:document_axes][:not_after] => nil)
               .select_map([Sequel[:mine][:document_id],
                            Sequel.function(:coalesce, Sequel[:document_axes][:not_before],
                                            Sequel[:document_axes][:not_after]).as(:year)])
      end
    end
  end
end
