# frozen_string_literal: true

# Nabu::MCP::Tools — what the aligned-witnesses screen of Nabu Server reads
# beside the nabu_align columns, on the one path the assistants use too: the
# label fields of each witness (its language by name, its date), the
# renderings of a lemma across the witnesses (`renderings`, the command
# line's `nabu align --renderings`), and the cognate words' languages by
# name. A partial of lib/nabu/mcp/tools.rb, the registry that loads it.
# Additive: every key is present only when held, existing keys untouched.
module Nabu
  module MCP
    class Tools
      # const: the reasons a witness gives no renderings, in the order the
      # command line prints them (Query::AlignRenderings::ABSENT_REASONS).
      RENDERINGS_ABSENT = %i[no_lemmas not_synced no_shared].freeze

      private

      # -- the label fields of a witness ---------------------------------------------

      # Each witness column of an align payload (single ref or range) with
      # its document's label facts: language and lect by name, family and
      # branch, date, kind and place — one read set for the page.
      def with_witness_labels(catalog, payload)
        columns = payload[:witnesses] || []
        columns += Array(payload[:refs]).flat_map { |group| group[:witnesses] }
        return payload if columns.empty?

        labels = record_labels(catalog)
        ids = catalog[:documents].where(urn: columns.filter_map { |column| column[:document_urn] }.uniq)
                                 .select_hash(:urn, :id)
        facts = labels.documents(ids.values.uniq)
        columns.each do |column|
          fact = facts.fetch(ids[column[:document_urn]], {})
          column[:date] = fact[:date] if fact[:date]
          column.merge!(hit_label_fields(labels, column[:language], fact)) { |_key, held, _new| held }
        end
        payload
      end

      # -- renderings ----------------------------------------------------------------

      # `renderings: LEMMA` on nabu_align (Query::AlignRenderings): how every
      # witness of the work renders one lemma of the base. A witness held
      # under a restricted licence is withheld bodily — label, status and
      # licence class only — unless include_restricted; the base itself
      # held so is refused in words.
      def align_renderings(args)
        if string_arg(args, "ref")
          raise InvalidArguments, "renderings reads the whole work: give a ref or renderings, not both"
        end
        raise InvalidArguments, "renderings does not combine with collate" if args["collate"] == true

        named = args["witnesses"]
        unless named.nil? || (named.is_a?(Array) && named.all?(String))
          raise InvalidArguments, "witnesses is a list of witness labels"
        end

        registry = resolve(@alignments)
        return note(NO_ALIGNMENTS_NOTE) if registry.nil? || registry.empty?

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext)
        return note(ALIGN_REBUILDING_NOTE) unless fulltext&.table_exists?(Store::AlignmentIndexer::TABLE)

        long = args["long"] == true
        result = Query::AlignRenderings.new(catalog: catalog, fulltext: fulltext, registry: registry)
                                       .run(string_arg(args, "renderings"), work: string_arg(args, "work"),
                                                                            base: string_arg(args, "base"),
                                                                            witnesses: Array(named),
                                                                            limit: renderings_limit(long))
        include_restricted = args["include_restricted"] == true
        if withhold?(renderings_base_licence(catalog, registry, result), include_restricted)
          return tool_error("the base witness #{result.base} is held under a licence this view leaves out — " \
                            "name another witness as the base")
        end

        json(renderings_payload(record_labels(catalog), result, include_restricted: include_restricted, long: long))
      rescue Query::AlignRenderings::Error => e
        tool_error(e.message)
      end

      def renderings_limit(long) = long ? Query::AlignRenderings::LONG_SHOWN : Query::AlignRenderings::SHOWN

      # The base witness's licence class, read from its documents.
      def renderings_base_licence(catalog, registry, result)
        witness = registry.work(result.work)&.witnesses&.find { |each| each.label == result.base }
        return nil unless witness

        catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                           .where(Sequel[:documents][:urn] => witness.document_urns)
                           .get(Sequel.function(:coalesce, Sequel[:documents][:license_override],
                                                Sequel[:sources][:license_class]))
      end

      def renderings_payload(labels, result, include_restricted:, long:)
        answering, absent = result.witnesses.partition { |witness| witness.status == :ok }
        named = long ? absent : absent.first(Query::Align::ABSENT_NAMED)
        { type: "renderings", work: result.work, title: result.title, lemma: result.lemma,
          base: result.base, base_language: result.base_language,
          base_language_name: labels.language_name(result.base_language),
          base_lemmas: result.base_lemmas, verses: result.verses,
          witnesses: answering.map { |witness| renderings_witness(labels, witness, include_restricted) },
          absent_witnesses: named.map { |witness| { label: witness.label, reason: witness.status.to_s } },
          absent_counts: RENDERINGS_ABSENT.to_h { |status| [status, absent.count { |w| w.status == status }] }
                                          .merge(total: absent.size),
          absent_truncated: named.size < absent.size,
          note: renderings_note(result, absent, named) }.compact
      end

      def renderings_witness(labels, witness, include_restricted)
        row = { label: witness.label, language: witness.language, source: witness.source_slug,
                license_class: witness.license_class }.merge(labels.names(witness.language))
        if withhold?(witness.license_class, include_restricted)
          return row.merge(status: "withheld", shared: nil, attested: nil, renderings: [])
        end

        row.merge(status: "ok", shared: witness.shared, attested: witness.attested,
                  renderings: witness.renderings.map do |each|
                    { lemma: each.lemma, verses: each.verses, dice: each.dice }
                  end)
      end

      def renderings_note(result, absent, named)
        stored = result.base_lemmas == [result.lemma] ? "" : " (stored as #{result.base_lemmas.join(', ')})"
        note = "#{result.lemma} stands in #{result.verses} verse#{'s' unless result.verses == 1} of " \
               "#{result.base}#{stored}. Under each witness: the lemmas standing in the same verses, with the " \
               "verses each shares with #{result.lemma} and its Dice score (1.00 = exactly the same verses). " \
               "The alignment is by verse; no word is linked to a word, so the first rows are the renderings " \
               "and the rest are company."
        return note if absent.empty?

        rest = absent.size - named.size
        uncounted = rest.positive? ? "; #{rest} of them counted, not named" : ""
        "#{note} #{absent.size} witness#{'es' unless absent.size == 1} give no renderings (no lemmas stored, " \
          "not in the catalogue, or none of these verses held)#{uncounted}."
      end

      # A refusal of the alignment queries, said for a page and an
      # assistant: the queries word it for the command line ("pick one with
      # --work"), and the tools take the work as the `work` argument.
      def align_refusal(message)
        message.gsub(/pick (?:one|a work) with --work(?: KEY)?/, "name the work")
      end

      # -- cognates ------------------------------------------------------------------

      # The cognate groups with each witness word's language by name (and
      # family, for the page's colours) and the root's shelf by name.
      def with_cognate_labels(catalog, payload)
        groups = payload[:groups] || []
        return payload if groups.empty?

        labels = record_labels(catalog)
        groups.each do |group|
          shelf = labels.language_name(group.dig(:root, :shelf))
          group[:root][:shelf_name] = shelf if shelf
          group[:witnesses].each do |witness|
            witness.merge!(labels.names(witness[:language])) { |_key, held, _new| held }
          end
        end
        payload
      end
    end
  end
end
