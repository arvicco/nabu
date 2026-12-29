# frozen_string_literal: true

# Nabu::CLI — the inline-entity readers: the `nabu entity` desk (the
# precompiled Store::EntityIndex) and the `show --entities` listing (the
# shown passages' own "entities" annotation). Carved out of lib/nabu/cli.rb,
# the registry that loads it.
module Nabu
  class CLI < Thor
    desc "entity [NAME]", "Passages that name a person or place — marked names, lemma layers and the name's forms"
    long_desc <<~HELP, wrap: false
      Every passage that NAMES someone, across the name's forms, counted
      exactly. Three precompiled lanes answer together and a passage in
      two lanes counts once:

      MARKED — the names an edition marks inside its text: the
      persName/placeName/name spans of the Perseus EpiDoc editions, Coptic
      Scriptorium's entity spans (with their Wikification identities), the
      DHARMA Deccan inscriptions' person/place tags, and the token-grain
      names of the cuneiform corpora (ORACC and Achemenet by the qpn
      proper-noun POS — PN, DN, GN, RN …; TLHdig by a resolved morph
      class). This lane alone cannot answer for Greek and Latin:
      most Greek and Latin editions mark no names at all (the Greek
      Herodotus marks none).

      LEMMA — every passage of a lemmatized text whose lemma layer carries
      the name as a lemma, whatever the form: `entity Κροῖσος` finds
      Κροίσου, Κροίσῳ, Κροῖσον and the vocative Κροῖσε in the GLAUx
      Herodotus.

      FORM — every other passage whose text holds one of the name's
      LISTED forms as a whole word (case and accents folded): the form
      asked plus every form a lemma layer attests for the name. This is
      how the Greek Herodotus of the Perseus edition, which has no lemma
      layer and marks no names, is found.

      The answer states what it cannot cover: an unlemmatized text using a
      form no lemma layer attests (an unlisted inflection or spelling); the
      name in another script or language (add it with --also: `entity
      Κροῖσος --also croesus` unions the Latin and English); a mention
      without the name. A form matches the name, not the person: namesakes
      are counted with him. The form and lemma lanes need a word (three
      letters or more); authority keys, short substrings and --type read
      the marked names only, as plain-text search does not know types.

      MARKED NAME matches as a SUBSTRING of a record's surface, identity,
      key or ref, with case and diacritics folded on both sides (Κροισ
      finds the Κροίσου Athenaeus marks; macarius finds ⲁⲡⲁ ⲙⲁⲕⲁⲣⲓⲟⲥ
      through its identity). The fold is language-neutral: no Latin v/u or
      i/j merge.

      With no NAME, the census of marked names: names and passages per
      source and type.

      Reads precompiled indexes only — the entity index (built by every
      rebuild, by `bundle exec rake builders:refresh` and per source after
      a sync; its roster is config/entity_index.yml), the lemma index and
      the full-text index; an unbuilt index is a hint, never a scan. To
      see one passage's (or document's) marked names, use `nabu show URN
      --entities`; for the bare word with ranking and filters, `nabu
      search`.

      Examples:
        nabu entity Κροῖσος                   # every passage naming Croesus in Greek
        nabu entity Κροῖσος --also croesus    # … and in Latin and English
        nabu entity Κροισ                     # a marked-name substring (Athenaeus marks Κροίσου)
        nabu entity athens --type place       # marked places only
        nabu entity tgn,7002681               # by TGN key (Attica)
        nabu entity "macarius of egypt"       # a Coptic Wikification identity
        nabu entity puḷumāvi --source dharma-deccan
        nabu entity idrimi --type RN          # a royal name on the ORACC tokens
        nabu entity muršili --source tlhdig   # a Hittite king by his glossary name
        nabu entity                           # the marked-name census
    HELP
    option :type, type: :string, banner: "TYPE",
                  desc: "Only records of this upstream type (person, place, ethnic, …)"
    option :source, type: :string, banner: "SLUG", desc: "Only this source's records"
    option :also, type: :array, banner: "NAME …",
                  desc: "Further forms or other-language names of the same person, unioned (--also croesus)"
    option :limit, type: :numeric, default: Nabu::Query::Entities::DEFAULT_LIMIT,
                   desc: "Passages listed (the totals always count all)"
    display_option
    def entity(*name_parts)
      display_mode
      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "no catalog — run nabu sync or nabu rebuild" unless catalog

      query = Nabu::Query::Entities.new(catalog: catalog)
      name = name_parts.join(" ").strip
      return print_entity_census(query.census) if name.empty?

      fulltext = open_fulltext(config) if name_forms_askable?(name)
      return print_named_passages(name, query, catalog, fulltext) if fulltext

      print_entity_result(query.run(name, type: options[:type], source: options[:source],
                                          limit: options[:limit].to_i))
      print_display_footer
    rescue Nabu::Query::Entities::Error => e
      raise Thor::Error, e.message
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    ENTITY_SNIPPET = 100

    # One stored "entities" record as `show --entities` lists it.
    EntityRecord = Data.define(:type, :text, :identity, :key, :ref, :subtype) do
      def label = text || identity || key || ref
    end

    no_commands do
      # The lemma and form lanes answer a word (and every --also) without
      # --type: plain text knows no types, and a key is not a word.
      def name_forms_askable?(name)
        !options[:type] && ([name] + Array(options[:also])).all? { |n| Nabu::Query::NameForms.askable?(n) }
      end

      # The three-lane answer (Query::NameForms): exact total, each lane's
      # share, the listed forms, what it covers and cannot, the documents
      # by attestation, then the passages in catalog order.
      def print_named_passages(name, query, catalog, fulltext)
        names = [name] + Array(options[:also])
        marked = ->(terms) { query.passage_ids(terms, source: options[:source]) }
        result = Nabu::Query::NameForms.new(catalog: catalog, fulltext: fulltext,
                                            snippet_workers: Nabu::Query::NameForms::SNIPPET_WORKERS)
                                       .run(names, marked: marked, source: options[:source],
                                                   limit: options[:limit].to_i)
        print_named_header(names, result)
        print_named_coverage(result)
        print_named_documents(result)
        print_named_hits(result)
        print_display_footer
      end

      def print_named_header(names, result)
        asked = names.map(&:inspect).join(" + ")
        scope = options[:source] ? " in #{options[:source]}" : ""
        if result.empty?
          say "entity #{asked}#{scope}: no passage names it (exact count 0)"
        else
          say "entity #{asked}#{scope}: #{entity_tally(result.total, 'passage')} name it " \
              "(exact count, #{entity_tally(result.document_total, 'document')})"
          print_named_once(result)
        end
        say "  marked by an edition  #{entity_tally(result.marked_passages, 'passage')}"
        say "  by lemma              #{entity_tally(result.lemma_passages, 'passage')} in " \
            "#{entity_tally(result.lemma_sources, 'lemmatized source')}, any form"
        say "  by listed form        #{entity_tally(result.form_passages, 'passage')}, whole words, " \
            "case and accents folded"
        say "  (a passage in two lanes counts once)"
      end

      # The tally with each text counted once (Query::NameForms#without_copies).
      def print_named_once(result)
        return say("  copies: a text held in several sources is counted in each of them") unless result.folded?

        left = result.total - result.once
        say "  counted once: #{entity_tally(result.once, 'passage')} in " \
            "#{entity_tally(result.documents_once, 'document')} — #{entity_tally(left, 'passage')} that copy " \
            "a text held elsewhere (another edition of a work, a treebank's copy of a sentence) left out"
      end

      def print_named_coverage(result)
        clip = result.forms_clipped ? " (the list is clipped; rarer forms are not searched)" : ""
        say_wrapped("forms searched (#{result.forms.size}): #{result.forms.join(' ')}#{clip}", indent: 2)
        say_wrapped("covers: the names editions mark; every text with a lemma layer, by lemma, whatever " \
                    "the form; all other text by the listed forms only.", indent: 2)
        say_wrapped("cannot cover: an unlemmatized text using a form no lemma layer attests (an unlisted " \
                    "inflection or spelling); the name in another script or language (add it with --also); " \
                    "a mention without the name. A form matches the name, not the person: namesakes " \
                    "count.", indent: 2)
      end

      def print_named_documents(result)
        return if result.documents.empty?

        say ""
        if result.folded?
          say "texts (#{result.documents.size} of #{commas(result.texts_total)}, each once under the edition " \
              "to cite, by that edition's passages):"
        else
          say "documents (#{result.documents.size} of #{commas(result.document_total)}, by passages):"
        end
        width = result.documents.map { |doc| doc.source.length }.max
        result.documents.each do |doc|
          others = doc.others.positive? ? "  (also in #{entity_tally(doc.others, 'other document')})" : ""
          say "  #{commas(doc.passages).rjust(6)}  #{doc.source.ljust(width)}  #{doc.urn}  " \
              "#{truncate_line(doc.title.to_s, 50)}#{others}"
        end
      end

      def print_named_hits(result)
        return if result.hits.empty?

        say ""
        say "passages (#{result.hits.size} of #{commas(result.total)}, catalog order):"
        result.hits.each do |hit|
          say "#{hit.urn}  [#{hit.lanes.join(' · ')}]"
          say "  #{display_text(hit.text, hit.language)}"
        end
        return unless result.hits.size < result.total

        say "  (showing #{result.hits.size} of #{commas(result.total)} passages — raise --limit)"
      end

      def print_entity_result(result)
        scope = options[:type] ? " [#{options[:type]}]" : ""
        return print_entity_no_match(result, scope) if result.name_total.zero?

        say "entity #{result.query.inspect}#{scope}: #{entity_tally(result.name_total, 'name')} · " \
            "#{entity_tally(result.passage_total, 'passage')}"
        print_entity_names(result)
        say ""
        result.hits.each do |hit|
          say "#{hit.urn}  #{hit.names.map { |name| "#{name.type || 'untyped'} #{name.label}" }.uniq.join(' · ')}"
          say "  #{display_text(entity_snippet(hit.text), hit.language)}"
        end
        return unless result.hits.size < result.passage_total

        say "  (showing #{result.hits.size} of #{result.passage_total} passages — raise --limit)"
      end

      # No marked name matched — which is not the word being absent: most
      # Greek and Latin editions mark no names (the help's ONLY WHAT THE
      # EDITION MARKS), so the answer hands over the plain-text search.
      def print_entity_no_match(result, scope)
        say "entity #{result.query.inspect}#{scope}: no names match (folded substring of surface, " \
            "identity, key or ref)"
        say "  only names an edition marks are indexed, and most Greek and Latin editions mark no names " \
            "(the Greek Herodotus among them) — for the word itself: nabu search #{result.query}"
      end

      def print_entity_names(result)
        width = result.names.map { |name| (name.type || "untyped").length }.max
        result.names.each do |name|
          say "  #{(name.type || 'untyped').ljust(width)}  #{name.label}#{entity_details(name)}  " \
              "#{name.source}  #{entity_tally(name.passages, 'passage')}"
        end
        hidden = result.name_total - result.names.size
        say "  … #{entity_tally(hidden, 'more name')} (narrow with --type/--source)" if hidden.positive?
      end

      def print_entity_census(rows)
        return say "entity index: empty — no listed source carries inline entities" if rows.empty?

        sources = rows.map(&:source).uniq.size
        say "entity index: #{entity_tally(rows.sum(&:names), 'name')} across #{entity_tally(sources, 'source')}"
        source_width = rows.map { |row| row.source.length }.max
        type_width = rows.map { |row| (row.type || "untyped").length }.max
        rows.each do |row|
          say "  #{row.source.ljust(source_width)}  #{(row.type || 'untyped').ljust(type_width)}  " \
              "#{entity_tally(row.names, 'name')}  #{entity_tally(row.passages, 'passage')}"
        end
      end

      def entity_tally(count, noun) = "#{commas(count)} #{noun}#{'s' unless count == 1}"

      def entity_snippet(text)
        flat = text.to_s.gsub(/\s+/, " ").strip
        flat.length > ENTITY_SNIPPET ? "#{flat[0, ENTITY_SNIPPET]}…" : flat
      end

      # The record's fields beyond its label, verbatim: " [key … · identity …]".
      def entity_details(record)
        fields = { "key" => record.key, "identity" => record.identity, "ref" => record.ref,
                   "subtype" => record.subtype }
        label = record.label
        parts = fields.filter_map { |field, value| "#{field} #{value}" if value && value != label }
        parts.empty? ? "" : "  [#{parts.join(' · ')}]"
      end

      # -- show --entities ---------------------------------------------------

      # The shown passage's (or each listed passage's) stored "entities"
      # records, verbatim — read straight off the annotations the show
      # already loaded, so no index is needed.
      def print_show_entities(result)
        case result
        when Nabu::Query::Show::PassageResult then print_passage_entities(result)
        when Nabu::Query::Show::DocumentResult, Nabu::Query::Show::RangeResult
          print_document_entities(result)
        end
      end

      def print_passage_entities(result)
        return say ANNOTATIONS_UNREADABLE_NOTE if annotations_unreadable?(result)

        records = entity_records(result.annotations, result.source_slug)
        return say "no inline entities stored for this passage" if records.empty?

        say "entities (#{records.size}):"
        print_entity_records(records, indent: "  ")
      end

      def print_document_entities(result)
        listed = result.passages.filter_map do |line|
          records = entity_records(line.annotations, result.source_slug)
          [line, records] unless records.empty?
        end
        return say "no inline entities stored for these passages" if listed.empty?

        say "entities (#{listed.sum { |_line, records| records.size }} in #{entity_tally(listed.size, 'passage')}):"
        listed.each do |line, records|
          say "  #{passage_label(result, line)}"
          print_entity_records(records, indent: "    ")
        end
      end

      def print_entity_records(records, indent:)
        width = records.map { |record| record.type.length }.max
        records.each { |record| say "#{indent}#{record.type.ljust(width)}  #{record.label}#{entity_details(record)}" }
      end

      # The inline span records, then (for a TOKEN_SHAPES source) the
      # token-grain names the index projects from the same annotations.
      def entity_records(annotations, slug = nil)
        return [] unless annotations.is_a?(Hash)

        raw = annotations[Nabu::Store::EntityIndex::ANNOTATION]
        spans = raw.is_a?(Array) ? raw.filter_map { |element| span_record(element) } : []
        tokens = Nabu::Store::EntityIndex.token_records(annotations[Nabu::Store::EntityIndex::TOKENS],
                                                        Nabu::Store::EntityIndex::TOKEN_SHAPES[slug])
        spans + tokens.uniq.map { |values| EntityRecord.new(**Nabu::Store::EntityIndex::FIELDS.map(&:to_sym).zip(values).to_h) }
      end

      def span_record(element)
        return nil unless element.is_a?(Hash)

        fields = Nabu::Store::EntityIndex::FIELDS.to_h do |field|
          value = element[field]
          [field.to_sym, value.is_a?(String) && !value.strip.empty? ? value : nil]
        end
        fields[:type] ||= "untyped"
        record = EntityRecord.new(**fields)
        record if record.label
      end
    end
  end
end
