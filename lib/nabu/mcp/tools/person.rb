# frozen_string_literal: true

require_relative "../../query/person"

# Nabu::MCP::Tools — the nabu_person tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      PERSON_DESCRIPTION =
        "The person desk — the CLI's `nabu person NAME|REF`: a person looked up in the library's derived " \
        "person index (the prosopographies the library holds: CBDB for Chinese history, EDH's Latin " \
        "inscription persons, DPRR's Roman Republican elite, PNA's Neo-Assyrian persons, Syriaca.org's " \
        "authors and saints, the Aozora and kokubunken author indexes, the NIKH Korean annals indexes, " \
        "Elephantine's persons). Give a name in any script the authority keys (王安石, \"Wang Anshi\", " \
        "\"Iulius Optatus\") or an authority ref (cbdb:1762, edh:HD000001/3, pna:Bēl-ibni_18). Matching " \
        "is exact under the shared fold, never fuzzy; homonyms give several cards. Each card carries " \
        "the authority and its id, the names, life or index years, dynasty, the authority's own fields " \
        "and links, and its texts: the publications the authority cites, a held one with the document's " \
        "urn, license_class and source — PRESERVE them when quoting; nabu_show opens a document. A name " \
        "also lists its CATALOGUE MENTIONS: document facets (ruler, author, translator, recipient…) " \
        "whose value is the name or continues it (\"Sargon\" → \"Sargon II\"), each with the sources " \
        "cataloguing it and their document counts — catalogue strings, not persons. For the passages " \
        "naming a person, ask nabu_entity. research_private/restricted documents are not named unless " \
        "include_restricted is true."

      PERSON_SCHEMA = {
        type: "object",
        properties: {
          name: { type: "string",
                  description: "A name in any script (王安石, \"Wang Anshi\", Esarhaddon) or an authority ref " \
                               "(cbdb:1762, edh:HD000001/3)." },
          limit: { type: "integer", minimum: 1, maximum: 50, default: 10,
                   description: "Cards listed (homonyms; the total is given beside)." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        required: ["name"],
        additionalProperties: false
      }.freeze

      # census: 200000, 2026-12-29, tokens — model-context norms (H5/H6, tools.rb)
      PERSON_DEFAULT_LIMIT = 10
      PERSON_MAX_LIMIT = 50
      # The texts listed per card (the rest counted beside); the command
      # line shows ten as well.
      # census: 200000, 2026-12-29, tokens — model-context norms (H5/H6, tools.rb)
      PERSON_TEXTS_SHOWN = 10

      private

      def person(args)
        name = string_arg(args, "name") or
          raise InvalidArguments, "nabu_person needs a name (王安石, Esarhaddon) or an authority ref (cbdb:1762)"
        if %w[mine candidates].include?(name.split.first)
          raise InvalidArguments, "nabu_person looks a person up; the name scans (`nabu person mine`, " \
                                  "`nabu person candidates`) are the command line's own"
        end
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)

        result = Query::Person.new(catalog: catalog).run(name)
        limit = clamp(args["limit"], default: PERSON_DEFAULT_LIMIT, max: PERSON_MAX_LIMIT)
        json(person_payload(catalog, name, result, limit: limit,
                                                   include_restricted: args["include_restricted"] == true))
      rescue Query::Person::Error => e
        note(e.message)
      end

      def person_payload(catalog, name, result, limit:, include_restricted:)
        cards = result.cards.first(limit)
        held = person_held_documents(catalog, cards)
        payload = { type: "person", name: name, total: result.cards.size,
                    cards: cards.map { |card| person_card(card, held, include_restricted) } }
        payload[:note] = "showing #{cards.size} of #{result.cards.size} cards" if cards.size < result.cards.size
        payload[:mentions] = result.mentions.map do |mention|
          { facet: mention.facet, value: mention.value,
            sources: mention.sources.map { |slug, count| { source: slug, documents: count } } }
        end
        payload[:mentions_truncated] = true if result.mentions_truncated
        payload[:mentions_note] = "catalogue values naming the person (document facets), not persons" unless
          result.mentions.empty?
        payload
      end

      def person_card(card, held, include_restricted)
        row = { authority: card.authority, person_id: card.person_id, ref: "#{card.authority}:#{card.person_id}",
                name: card.name, name_han: card.name_han, birth_year: card.birth_year,
                death_year: card.death_year, index_year: card.index_year, dynasty: card.dynasty,
                dynasty_han: card.dynasty_han }.compact
        row[:female] = true if card.female
        row[:refs] = card.refs unless card.refs.to_s.strip.empty?
        row[:attributes] = card.attributes if card.attributes && !card.attributes.empty?
        texts = Store::PersonIndex.held_first(card.texts)
        return row if texts.empty?

        row.merge(texts_total: texts.size, texts_held: texts.count(&:urn),
                  texts: texts.first(PERSON_TEXTS_SHOWN).map { |text| person_text(text, held, include_restricted) })
      end

      # One text the authority cites: the publication, and — held — the
      # document with its licence and source; a restricted one is named
      # only as withheld unless the caller asked for it.
      def person_text(text, held, include_restricted)
        row = { publication: text.publication }
        document = text.urn && held[text.urn]
        return row unless document
        return row.merge(withheld: document[:license_class]) if withhold?(document[:license_class],
                                                                          include_restricted)

        row.merge(urn: text.urn, title: document[:title], language: document[:language],
                  license_class: document[:license_class], source: document[:source])
      end

      # urn → { title, language, license_class, source } for the held
      # texts of the cards shown (one query).
      def person_held_documents(catalog, cards)
        urns = cards.flat_map do |card|
          Store::PersonIndex.held_first(card.texts).first(PERSON_TEXTS_SHOWN).filter_map(&:urn)
        end.uniq
        return {} if urns.empty?

        catalog[:documents].join(:sources, id: Sequel[:documents][:source_id])
                           .where(Sequel[:documents][:urn] => urns)
                           .select(Sequel[:documents][:urn], Sequel[:documents][:title],
                                   Sequel[:documents][:language], Sequel[:sources][:slug],
                                   license_expr.as(:license_class))
                           .to_h do |row|
          [row[:urn], { title: row[:title], language: row[:language], license_class: row[:license_class],
                        source: row[:slug] }]
        end
      end
    end
  end
end
