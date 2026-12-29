# frozen_string_literal: true

require_relative "../../query/person"

# Nabu::MCP::Tools — the nabu_entity tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      ENTITY_DESCRIPTION =
        "Every passage that NAMES a person or place, across the name's forms, with an EXACT count " \
        "— the CLI's `nabu entity NAME`. Three precompiled lanes are unioned by passage: MARKED " \
        "(names an edition marks inside its text — most Greek and Latin editions mark none), " \
        "LEMMA (every passage of a lemmatized text whose lemma layer carries the name, whatever " \
        "the inflected form: Κροῖσος finds Κροίσου, Κροίσῳ, Κροῖσε), and FORM (every other " \
        "passage holding one of the name's listed forms as a whole word, case and accents " \
        "folded — the form asked plus every form a lemma layer attests). The payload states " \
        "`covers` and `cannot_cover` — quote them: an unlemmatized text using a form no lemma " \
        "layer attests is missed; another script or language is its own name (pass it in " \
        "`also`: name Κροῖσος, also [\"croesus\"]); a form matches the name, not the person " \
        "(namesakes count). `documents` lists the documents with the most attestations; " \
        "`passages` lists the first `limit` in catalog order, each with urn, language, " \
        "license_class and source — PRESERVE them when quoting; read a passage whole with " \
        "nabu_show. research_private/restricted material is withheld and counted apart unless " \
        "include_restricted is true."

      ENTITY_SCHEMA = {
        type: "object",
        properties: {
          name: { type: "string",
                  description: "The name as written in one language: a word of three letters or more " \
                               "(Κροῖσος, croesus, \"macarius of egypt\")." },
          also: { type: "array", items: { type: "string" },
                  description: "Further forms or other-language names of the same person, unioned " \
                               "(for Κροῖσος: [\"croesus\"])." },
          source: { type: "string", description: "Only this source's passages (a source slug)." },
          limit: { type: "integer", minimum: 1, maximum: 100, default: 20,
                   description: "Passages listed (counts always cover all)." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        required: ["name"],
        additionalProperties: false
      }.freeze

      ENTITY_LIMIT_MAX = 100

      # const: a render bound on the people listed beside the passages, not a corpus claim
      ENTITY_PEOPLE_MAX = 10

      NOT_A_NAME_NOTE = "a name is asked as a word (three letters or more); authority keys, " \
                        "short substrings and type filters are answered at the command line " \
                        "(`nabu entity`)"

      private

      def entity(args)
        names = entity_names(args)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        fulltext = resolve(@fulltext) or return note(NO_CORPUS_NOTE)
        return note(REBUILDING_NOTE) unless fulltext.table_exists?(Store::Indexer::TABLE)

        source = string_arg(args, "source")
        validate_entity_source!(catalog, source)
        include_restricted = args["include_restricted"] == true
        marked = Query::Entities.new(catalog: catalog)
        result = Query::NameForms.new(catalog: catalog, fulltext: fulltext).run(
          names, marked: ->(terms) { marked.passage_ids(terms, source: source) }, source: source,
                 exclude_licenses: include_restricted ? [] : EXCLUDED_LICENSE_CLASSES,
                 limit: clamp(args["limit"], default: 20, max: ENTITY_LIMIT_MAX)
        )
        json(entity_payload(names, result).merge(entity_people(catalog, names)))
      end

      # The people the held person data (the person index `nabu person`
      # reads) names exactly so, with their life dates — only those whose
      # data carries a year, at most ENTITY_PEOPLE_MAX; {} when none.
      def entity_people(catalog, names)
        people = names.flat_map do |name|
          Query::Person.new(catalog: catalog).run(name).cards
        rescue Query::Person::Error
          []
        end
        dated = people.uniq { |card| [card.authority, card.person_id] }
                      .select { |card| card.birth_year || card.death_year }.first(ENTITY_PEOPLE_MAX)
        return {} if dated.empty?

        { people: dated.map do |card|
          { name: card.name, name_han: card.name_han, authority: card.authority, person_id: card.person_id,
            birth_year: card.birth_year, death_year: card.death_year, dynasty: card.dynasty }.compact
        end }
      end

      def entity_names(args)
        name = string_arg(args, "name") or raise InvalidArguments, "nabu_entity needs a name (Κροῖσος, croesus)"
        also = args["also"]
        unless also.nil? || (also.is_a?(Array) && also.all?(String))
          raise InvalidArguments, "also must be an array of strings"
        end

        names = [name] + Array(also).map(&:strip).reject(&:empty?)
        raise InvalidArguments, NOT_A_NAME_NOTE unless names.all? { |n| Query::NameForms.askable?(n) }

        names
      end

      def validate_entity_source!(catalog, source)
        Query::SourceScope.validate_source!(catalog, source)
      rescue Query::SourceScope::Error => e
        raise InvalidArguments, e.message
      end

      def entity_copies_note(result)
        return "a text held in several sources is counted in each of them" unless result.folded?

        "total_once leaves out #{result.total - result.once} passages that copy a text held elsewhere (another " \
          "edition of a work, a treebank's copy of a sentence); documents lists each text once (texts_total of " \
          "them), under the edition to cite, with that edition's own passages and other_documents the other " \
          "documents holding the same text"
      end

      def entity_payload(names, result)
        {
          type: "entity", names: names, total: result.total, documents_total: result.document_total,
          withheld: result.withheld, total_once: result.once, documents_total_once: result.documents_once,
          texts_total: result.texts_total,
          copies: entity_copies_note(result),
          lanes: { marked: result.marked_passages, lemma: result.lemma_passages,
                   lemma_sources: result.lemma_sources, form: result.form_passages },
          forms: result.forms, forms_clipped: result.forms_clipped,
          covers: "the names editions mark; every text with a lemma layer, by lemma, whatever the " \
                  "form; all other text by the listed forms only",
          cannot_cover: "an unlemmatized text using a form no lemma layer attests (an unlisted " \
                        "inflection or spelling); the name in another script or language unless " \
                        "given in `also`; a mention without the name. A form matches the name, not " \
                        "the person: namesakes are counted",
          documents: result.documents.map do |doc|
            { urn: doc.urn, title: doc.title, source: doc.source, passages: doc.passages,
              other_documents: doc.others }
          end,
          passages: result.hits.map do |hit|
            { urn: hit.urn, language: hit.language, license_class: hit.license_class, source: hit.source,
              lanes: hit.lanes.map(&:to_s), text: truncate(hit.text) }
          end,
          note: "total is exact (a passage in two lanes counts once); passages lists " \
                "#{result.hits.size} of #{result.total} in catalog order"
        }
      end
    end
  end
end
