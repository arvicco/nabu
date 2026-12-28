# frozen_string_literal: true

require "json"

require_relative "works"
require_relative "precedence"
require_relative "../store/sentence_identity"
require_relative "../store/same_sentence_links"
require_relative "../store/alignment_indexer"

module Nabu
  module Query
    # Copies of one passage across the documents that hold it. The library
    # holds Matthew 4:4 in SBLGNT, Nestle 1904, OpenGNT, the STEPBible
    # TAGNT, PROIEL and its UD conversion, GLAUx, Diorisis, two CTS
    # editions and five CNTR manuscript transcriptions; a reader asking who
    # quotes the verse, or where a line stands, wants each of them once.
    # Shared by `parallels` (the anchor's copies fold into one line, each
    # hit's copies under it) and `search --by-work` (one hit per passage
    # held).
    #
    # == Which passages are copies
    #
    # Two passages are copies when the held data says they are the same
    # passage — never because their words match. Three derived identities,
    # each already built for its own surface, joined transitively:
    # - the work registry (Store::WorkRegistry): the same work at the same
    #   citation (Query::Works#citations; a witness tablet or papyrus that
    #   holds part of a work is not filed as its copy, as in #work_of);
    # - the alignment hub (Store::AlignmentIndexer, config/alignments.yml):
    #   the same verse reference of one aligned work ("MATT 4.4" in SBLGNT,
    #   the TAGNT, PROIEL and the CNTR manuscripts);
    # - the same-sentence link (Store::SameSentenceLinks): identical gold
    #   sentences in two sources that are one text — the stored group key
    #   AND a shared identity token (Store::SentenceIdentity), since one key
    #   group can hold several texts (an Iliad line repeated in the
    #   Odyssey is two passages).
    # A passage none of them places stands alone.
    #
    # Declared coarseness, inherited from the identities: a PROIEL sentence
    # that spans two verses carries both references and joins both; two
    # identical sentences of one declared text (two verses of the New
    # Testament worded alike) are one sentence to the same-sentence link
    # and fold here too.
    class PassageCopies
      # Folded parallels: the anchor's copies, the remaining hits one per
      # passage (Works::Group, best first by the precedence rule), the
      # lemma echoes with the anchor's copies removed, and which hit groups
      # were composed before the anchor.
      # +contemporaries+: the hit groups composed at the anchor's own date
      # (its sibling witnesses), which follow the earlier ones.
      FoldedParallels = Data.define(:anchor_copies, :groups, :lemma_echoes, :earlier, :contemporaries) do
        def initialize(contemporaries: [], **fields)
          super
        end
      end

      # const: `parallels` (command line and MCP) reads this many document-grain
      # hits per shown hit before folding: a fetch multiplier, not a corpus
      # census — the anchor's own copies can fill the first page (Matthew
      # 4:4 is held in thirteen other documents).
      FOLD_FETCH = 3

      def initialize(catalog:, fulltext: nil, identity: nil)
        @catalog = catalog
        @fulltext = fulltext
        @identity = identity
        @works = Works.new(catalog: catalog)
        @facts = {}
        @keys = {}
        @labels = {}
      end

      # urn => document id, for the urns that are live passages.
      def document_ids(urns)
        load(urns)
        urns.each_with_object({}) { |urn, out| (fact = @facts[urn]) && out[urn] = fact.last }
      end

      # urn => the earliest point (Precedence.points) among every passage
      # the alignment hub places at the urn's verse — the library's copies
      # of that verse, not only +urns+ — or nil when none is dated. A urn
      # the hub does not place is absent. The Leningrad codex's Genesis 1:1
      # is undated; the Septuagint's, aligned with it, is not, and a text
      # cannot be translated before it exists. Three indexed reads.
      def aligned_points(urns)
        table = Store::AlignmentIndexer::TABLE
        return {} if urns.empty? || @fulltext.nil? || !@fulltext.table_exists?(table)

        placed = urns.uniq.each_slice(500).flat_map do |slice|
          @fulltext[table].where(passage_urn: slice).select_map(%i[passage_urn work ref])
        end
        return {} if placed.empty?

        verses = verse_points(placed.map { |_, work, ref| [work, ref] }.uniq)
        placed.each_with_object({}) do |(urn, work, ref), out|
          out[urn] = [out[urn], verses[[work, ref]]].compact.min
        end
      end

      # urn => its component's root urn; copies share a root, a passage no
      # identity places (or an unknown urn) is its own root.
      def components(urns)
        load(urns)
        list = urns.uniq
        parent = list.to_h { |urn| [urn, urn] }
        root = lambda do |urn|
          urn = parent[urn] = parent[parent[urn]] while parent[urn] != urn
          urn
        end
        first = {}
        list.each do |urn|
          @keys.fetch(urn, []).each do |key|
            if (seen = first[key]) then parent[root.call(urn)] = root.call(seen)
            else first[key] = urn
            end
          end
        end
        list.to_h { |urn| [urn, root.call(urn)] }
      end

      # +hits+ (anything with #urn) one per passage held, in hit order: the
      # first hit of a component stands for it, the later ones are its
      # others. The label names the work and citation (the registry) or
      # the aligned reference (the hub) when one is known.
      def group(hits, roots: components(hits.map(&:urn)))
        groups = {}
        hits.each do |hit|
          root = roots.fetch(hit.urn, hit.urn)
          if (existing = groups[root]) then existing.others << hit
          else groups[root] = new_group(hit)
          end
        end
        groups.values.map { |group| relabel(group) }
      end

      # A Query::Parallels result folded: the anchor's copies out of the
      # hits and echoes, the rest one per passage, then the precedence rule
      # (hits composed before the anchor first), then the hits of the
      # anchor's own date — its contemporaries, sibling witnesses of a
      # shared tradition (Luke and Mark beside Matthew), which cannot be
      # its later reception — before the rest; each tier by score.
      def fold_parallels(result)
        hits = result.hits
        echoes = result.lemma_echoes
        roots = components([result.anchor_urn, *hits.map(&:urn), *echoes.map(&:urn)])
        anchor = roots[result.anchor_urn]
        copies, rest = hits.partition { |hit| roots[hit.urn] == anchor }
        groups = group(rest, roots: roots)
        points = group_points(groups, [result.anchor_urn, *copies.map(&:urn)])
        before = points.delete(:anchor)
        earlier, same, rest = date_tiers(groups, points, before)
        FoldedParallels.new(anchor_copies: copies, groups: earlier + same + rest,
                            lemma_echoes: echoes.reject { |echo| roots[echo.urn] == anchor },
                            earlier: earlier.map { |group| group.hit.urn },
                            contemporaries: same.map { |group| group.hit.urn })
      end

      private

      # [earlier, contemporaries, rest] by each group's point against the
      # anchor's +before+ (nil: an undated anchor reorders nothing).
      def date_tiers(groups, points, before)
        return [[], [], groups] if before.nil?

        earlier = groups.select { |group| (point = points[group.hit.urn]) && point < before }
        same = groups.select { |group| points[group.hit.urn] == before }
        [earlier, same, groups - earlier - same]
      end

      # Each group's earliest point by its stand-in's urn, and the anchor
      # component's under :anchor.
      def group_points(groups, anchor_urns)
        members = groups.to_h { |group| [group.hit.urn, [group.hit.urn, *group.others.map(&:urn)]] }
        members[:anchor] = anchor_urns
        documents = document_ids(members.values.flatten)
        dates = Precedence.points(@catalog, documents.values)
        members.transform_values { |urns| urns.filter_map { |urn| dates[documents[urn]] }.min }
      end

      def new_group(hit)
        Works::Group.new(hit: hit, key: nil, title: nil, citation: nil, others: [])
      end

      # The label of the first member that carries one.
      def relabel(group)
        label = [group.hit, *group.others].lazy.filter_map { |hit| @labels[hit.urn] }.first
        label ? group.with(**label) : group
      end

      # [work, ref] => the earliest point of the documents the hub places at
      # that verse (absent when none is dated).
      def verse_points(verses)
        wanted = verses.to_set
        members = verses.each_slice(500).flat_map do |slice|
          @fulltext[Store::AlignmentIndexer::TABLE].where(work: slice.map(&:first).uniq, ref: slice.map(&:last).uniq)
                                                   .select_map(%i[work ref document_urn])
        end
        members.select! { |work, ref, _| wanted.include?([work, ref]) }
        ids = members.map(&:last).uniq.each_slice(500).with_object({}) do |slice, out|
          out.merge!(@catalog[:documents].where(urn: slice).select_hash(:urn, :id))
        end
        dates = Precedence.points(@catalog, ids.values)
        members.each_with_object({}) do |(work, ref, document_urn), out|
          point = dates[ids[document_urn]] or next
          out[[work, ref]] = [out[[work, ref]], point].compact.min
        end
      end

      # -- the identities -----------------------------------------------------

      def load(urns)
        fresh = urns.uniq - @facts.keys
        return if fresh.empty?

        facts = passage_facts(fresh)
        fresh.each do |urn|
          @facts[urn] = facts[urn]
          @keys[urn] = []
        end
        registry_keys(facts)
        alignment_keys(facts.keys)
        sentence_keys(facts)
      end

      # urn => [passage id, document id] for the live passages.
      def passage_facts(urns)
        urns.each_slice(500).with_object({}) do |slice, out|
          @catalog[:passages].where(urn: slice, withdrawn: false)
                             .select_map(%i[urn id document_id])
                             .each { |urn, id, document_id| out[urn] = [id, document_id] }
        end
      end

      def registry_keys(facts)
        return unless @works.available?

        cited = @works.citations(facts.keys)
        held = @works.works_of(cited.values.map(&:first))
        cited.each do |urn, (document_id, citation)|
          work = held[document_id]
          next if work.nil? || citation.nil?

          @keys[urn] << "work:#{work.id}@#{citation}"
          @labels[urn] ||= { key: work.key, title: work.title, citation: citation }
        end
      end

      def alignment_keys(urns)
        table = Store::AlignmentIndexer::TABLE
        return if urns.empty? || @fulltext.nil? || !@fulltext.table_exists?(table)

        @fulltext[table].where(passage_urn: urns).select_map(%i[passage_urn work ref]).each do |urn, work, ref|
          @keys[urn] << "align:#{work}|#{ref}"
          @labels[urn] ||= { key: work, title: nil, citation: ref }
        end
      end

      def sentence_keys(facts)
        table = Store::SameSentenceLinks::TABLE
        return if facts.empty? || !@catalog.table_exists?(table)

        by_id = facts.to_h { |urn, (id, _)| [id, urn] }
        rows = @catalog[table].where(passage_id: by_id.keys, linked: true).select_map(%i[passage_id language group_key])
        return if rows.empty?

        tokens = identity_tokens(rows.map(&:first))
        rows.each do |id, language, group_key|
          tokens.fetch(id, []).each { |token| @keys[by_id[id]] << "sentence:#{language}|#{group_key}|#{token}" }
        end
      end

      # passage id => its identity tokens, read as the same-sentence build
      # reads them (SentenceIdentity::Copy: the document metadata and the
      # two annotation fields only for the sources whose rules read them).
      def identity_tokens(ids)
        slug = Sequel[:sources][:slug]
        @catalog[:passages].join(:documents, id: Sequel[:passages][:document_id])
                           .join(:sources, id: Sequel[:documents][:source_id])
                           .where(Sequel[:passages][:id] => ids)
                           .select(Sequel[:passages][:id], Sequel[:passages][:urn],
                                   Sequel[:passages][:annotations_json],
                                   Sequel[:documents][:urn].as(:document), Sequel[:documents][:title],
                                   Sequel[:documents][:metadata_json], slug.as(:source))
                           .all.to_h { |row| [row[:id], Store::SentenceIdentity.tokens(copy(row), identity)] }
      end

      def copy(row)
        source = row[:source]
        metadata = Store::SentenceIdentity::METADATA_SOURCES.include?(source) ? parse(row[:metadata_json]) : {}
        notes = Store::SentenceIdentity::ANNOTATION_SOURCES.include?(source) ? parse(row[:annotations_json]) : {}
        Store::SentenceIdentity::Copy.new(source: source, document: row[:document], title: row[:title],
                                          metadata: metadata, passage: row[:urn],
                                          div_title: notes["div_title"], newdoc_id: notes["newdoc_id"])
      end

      def parse(json)
        parsed = JSON.parse(json.to_s)
        parsed.is_a?(Hash) ? parsed : {}
      rescue JSON::ParserError
        {}
      end

      def identity = @identity ||= Store::SentenceIdentity.load_table
    end
  end
end
