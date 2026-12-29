# frozen_string_literal: true

require_relative "../store/source_words"

module Nabu
  module Query
    # The texts a name card lists (Query::NameForms, the documents table
    # when the copies are folded): each text once, under the edition a
    # reader can open and cite.
    #
    # The counted-once tally (Store::SourceWords' copy runs) keeps, of the
    # copies of one text, whichever holding the table counted — and the
    # copies chain: Perseus' Herodotus is a copy of GLAUx's (the registry's
    # fullest edition by a few hundred tokens), and GLAUx's sentences are
    # copies of PROIEL's by the same-sentence link. Listing the documents
    # of the counted passages therefore shows a text under its treebanks
    # and leaves out the edition a reader cites. Here every passage that
    # names the name is placed in its TEXT, and each text the counted-once
    # tally holds is shown once:
    #
    # - a document the work registry files as an edition or excerpt of
    #   exactly one work is that work in its language;
    # - a linked same-sentence copy is the text of its sentence group: the
    #   one work the group's holdings are registry editions of;
    # - any other passage of a document whose linked passages all fall in
    #   one work is that work too (a treebank of one text: its unlinked
    #   sentences are the same text); otherwise the document is its own
    #   text (a translation, a manuscript, a text the registry does not
    #   know).
    #
    # A text is listed under the holding a reader cites first: a registry
    # edition before any other holding, one with a CTS urn before one
    # without, then the one with the most passages naming the name. The
    # row's count is that document's own passages; +others+ counts the
    # other documents that hold the same text.
    module NameTexts
      CTS = "urn:cts:"

      # One text: the document it is shown under, that document's
      # passages naming the name, and the other documents holding it.
      Text = Data.define(:document_id, :passages, :others)

      module_function

      # +rows+: the card's passages ({id:, document_id:, source:}); +once+:
      # those of them the counted-once tally keeps. [the first +limit+
      # texts of +once+ by the shown document's passages (ties by document
      # id), how many texts there are].
      def texts(catalog, rows, once, limit:)
        docs = rows.map { |row| row[:document_id] }.uniq
        works, editions = registry(catalog, docs)
        unfiled = rows.reject { |row| works.key?(row[:document_id]) }
        key_of = key_of(rows, works, group_works(catalog, linkable(catalog, unfiled), works))
        counted = once.to_set(&key_of)
        own = Hash.new(0)
        folded = Hash.new { |hash, key| hash[key] = Hash.new(0) }
        rows.each do |row|
          key = key_of.call(row)
          next unless counted.include?(key)

          key.is_a?(Integer) ? own[key] += 1 : folded[key][row[:document_id]] += 1
        end
        [top(catalog, own, folded, editions, limit), own.size + folded.size]
      end

      # The first +limit+ texts: the documents that are their own text
      # (+own+, document id => passages) and the folded ones (+folded+,
      # text => { document id => passages }) under their shown document.
      def top(catalog, own, folded, editions, limit)
        shared = folded.values.flat_map(&:keys)
        urns = shared.empty? ? {} : catalog[:documents].where(id: shared).select_hash(:id, :urn)
        texts = folded.values.map { |counts| shown(counts, editions, urns) }
        rank = ->(passages, doc) { (-passages << 40) + doc }
        texts.concat(own.min_by(limit) { |doc, passages| rank.call(passages, doc) }
                        .map { |doc, passages| Text.new(document_id: doc, passages: passages, others: 0) })
        texts.min_by(limit) { |text| rank.call(text.passages, text.document_id) }
      end

      # [{ document id => [work id, language] } of the documents among
      # +docs+ the registry files as an edition or excerpt of exactly one
      # work, the set of those it files as editions].
      def registry(catalog, docs)
        return [{}, Set.new] if docs.empty? || !catalog.table_exists?(:work_documents)

        filed = docs.each_slice(Store::SourceWords::SLICE).flat_map do |slice|
          catalog[:work_documents].where(document_id: slice, role: roles).select_map(%i[document_id work_id role])
        end
        editions = filed.filter_map { |doc, _, role| doc if role == Store::SourceWords::EDITION }.to_set
        single = filed.group_by(&:first).select { |_, rows| rows.size == 1 }
        languages = catalog[:documents].where(id: single.keys).select_hash(:id, :language)
        [single.to_h { |doc, ((_, work, _))| [doc, [work, languages[doc].to_s]] }, editions]
      end

      # { document id => [work id, language] } (#registry).
      def registry_works(catalog, docs) = registry(catalog, docs).first

      def roles = [Store::SourceWords::EDITION, Store::SourceWords::EXCERPT]

      # The ids of +rows+ ({id:, source:}) a linked same-sentence row can
      # hold. A link row carries its passage's own source, and only the
      # gold treebanks have any, so past one slice of ids the rows of the
      # other sources are left unread: a common name's tens of thousands
      # of print and inscription passages cost one read of the link
      # table's sources instead of a lookup slice by slice. The same ids
      # come out of #group_works either way.
      def linkable(catalog, rows)
        return [] if rows.empty? || !catalog.table_exists?(:same_sentence_links)
        return rows.map { |row| row[:id] } if rows.size <= Store::SourceWords::SLICE

        linked = Sequel[:same_sentence_links]
        slugs = catalog[:same_sentence_links].join(:sources, id: linked[:source_id]).where(linked[:linked] => true)
                                             .distinct.select_map(Sequel[:sources][:slug]).to_set
        rows.filter_map { |row| row[:id] if slugs.include?(row[:source]) }
      end

      # { passage id => [work id, language] } of the linked same-sentence
      # copies among +ids+ whose group's holdings are registry editions of
      # one work.
      def group_works(catalog, ids, works)
        table = :same_sentence_links
        return {} if ids.empty? || !catalog.table_exists?(table)

        linked = ids.each_slice(Store::SourceWords::SLICE).flat_map do |slice|
          catalog[table].where(passage_id: slice, linked: true).select_map(%i[passage_id language group_key])
        end
        return {} if linked.empty?

        group_of = linked.to_h { |id, language, key| [id, [language, key]] }
        members = group_members(catalog, group_of.values.uniq)
        member_works = registry_works(catalog, members.values.flatten.uniq).merge(works)
        by_group = members.transform_values do |member_docs|
          found = member_docs.filter_map { |doc| member_works[doc] }.uniq
          found.one? ? found.first : nil
        end
        group_of.filter_map { |id, group| (work = by_group[group]) && [id, work] }.to_h
      end

      # { [language, group key] => the documents of its linked holdings }.
      def group_members(catalog, groups)
        links = Sequel[:same_sentence_links]
        groups.group_by(&:first).each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |(language, pairs), out|
          pairs.map(&:last).each_slice(Store::SourceWords::SLICE) do |keys|
            catalog[:same_sentence_links].join(:passages, id: links[:passage_id])
                                         .where(links[:language] => language, links[:group_key] => keys,
                                                links[:linked] => true)
                                         .select_map([links[:group_key], Sequel[:passages][:document_id]])
                                         .each { |key, doc| out[[language, key]] << doc }
          end
        end
      end

      # A row's text key (class note): a [work id, language] pair, or the
      # document id itself for a document that is its own text — as a
      # callable, row → key, read off the few linked passages and the
      # documents rather than a table of every passage.
      def key_of(rows, works, groups)
        linked = groups.empty? ? {} : rows.select { |row| groups.key?(row[:id]) }.group_by { |row| row[:document_id] }
        found = linked.transform_values { |held| held.map { |row| groups[row[:id]] }.uniq }
        adopted = found.select { |_, works_found| works_found.one? }.transform_values(&:first)
        lambda do |row|
          doc = row[:document_id]
          works[doc] || groups[row[:id]] || adopted[doc] || doc
        end
      end

      # The text shown under the holding a reader cites first (class note).
      def shown(counts, editions, urns)
        doc, passages = counts.min_by do |id, count|
          [editions.include?(id) ? 0 : 1, urns[id].to_s.start_with?(CTS) ? 0 : 1, -count, id]
        end
        Text.new(document_id: doc, passages: passages, others: counts.size - 1)
      end
    end
  end
end
