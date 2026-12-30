# frozen_string_literal: true

require_relative "../../query/form_of"
require_relative "../../query/lemma_form_index"
require_relative "../../query/lemma_key_scope"
require_relative "../../query/lemma_search"
require_relative "../../query/lemma_snippet"
require_relative "../../query/record_labels"
require_relative "../../store/lemma_forms"

# Nabu::MCP::Tools — the fields nabu_lemma adds beside the card for the
# lemma page of the local web front end (`nabu server`) and any assistant
# that wants them: the lemma's spellings, the dictionaries that hold it,
# the language names, a typed form resolved to its lemma(s), and — only
# when asked — the earliest attesting passages. A partial of
# lib/nabu/mcp/tools.rb, loaded by tools/lemma.rb. Additive: the card's
# keys are untouched, and each key here is present only when held.
module Nabu
  module MCP
    class Tools
      # const: the earliest passages a call may ask for — a page's worth, not a corpus claim
      LEMMA_EARLIEST_MAX = 20

      # const: render ceiling for the spellings listed (the total is said beside them)
      LEMMA_FORMS_SHOWN = 40

      # How many more dated hits are read than shown, so that a held-out
      # passage dropped from the page does not leave it short.
      # const: engine knob — read-ahead over the asked count
      LEMMA_EARLIEST_SLACK = 5

      # const: verified (gold) rows read for the spellings they attest — bounds the read for the commonest lemmas
      LEMMA_FORMS_GOLD_READ = 5_000

      LEMMA_FORMS_NOTE = "the spellings the lemma index holds under this lemma, as the index folds them " \
                         "(accents and case set aside), with the passages that carry each, every language " \
                         "and every source counted"

      LEMMA_FORMS_GOLD_NOTE = "; those verified annotation attests come first, marked gold (read from up to " \
                              "#{LEMMA_FORMS_GOLD_READ.to_s.gsub(/\B(?=(\d{3})+\z)/, ',')} of the " \
                              "lemma's verified passages), then those only a lemmatizer proposed".freeze

      private

      def lemma_page_earliest_arg(args)
        value = args["earliest"]
        return nil if value.nil?
        return value if value.is_a?(Integer) && value.between?(1, LEMMA_EARLIEST_MAX)

        raise InvalidArguments, "earliest takes a whole number from 1 to #{LEMMA_EARLIEST_MAX}"
      end

      # The page fields for +result+ (a Query::LemmaProfile::Result).
      def lemma_page_fields(catalog, result, args)
        earliest = lemma_page_earliest_arg(args)
        fulltext = resolve(@fulltext)
        labels = record_labels(catalog)
        fields = { language_names: lemma_page_language_names(labels, result),
                   dictionaries: lemma_page_dictionaries(catalog, labels, result) }
        fields.merge!(lemma_page_forms(fulltext, result)) if fulltext
        if result.status == :unattested
          fields[:form_of] = lemma_page_form_of(catalog, fulltext, result) if fulltext
        elsif earliest && fulltext
          fields.merge!(lemma_page_earliest(catalog, fulltext, labels, result, earliest))
        end
        fields.compact
      end

      def lemma_page_language_names(labels, result)
        codes = (result.languages + [result.language]).compact.uniq
        codes.to_h { |code| [code, labels.language_name(code)] }.compact
      end

      # Every dictionary that holds the form (Query::LemmaProfile#shelves —
      # the card's own keys, one row per shelf with its first entry and the
      # number of its entries the form opens), named by title and licence
      # class; a shelf of a held-out class is left out, as define leaves it
      # out.
      def lemma_page_dictionaries(catalog, labels, result)
        shelves = Query::LemmaProfile.new(catalog: catalog).shelves(result.form, language: result.language)
        shelves.reject { |shelf| EXCLUDED_LICENSE_CLASSES.include?(shelf.license_class) }.map do |shelf|
          { dictionary: shelf.slug, title: shelf.title, license_class: shelf.license_class, language: shelf.language,
            headword: shelf.headword, gloss: shelf.gloss, urn: shelf.urn, entries: shelf.entries }
            .compact.merge(labels.names(shelf.language).slice(:language_name))
        end
      end

      # The lemma's spellings off the surface-form table (Store::LemmaForms:
      # one range of its primary key per folded lemma key), most attested
      # first — those verified annotation attests before those only a
      # lemmatizer proposed. The table counts every tier together, and the
      # lemmatizer's errors can outnumber a lemma's rarer true forms: with
      # the Latin machine lemmas in, fero's forty most attested spellings
      # were led by ferveo's, ferio's and ferreus's (feruet, feriunt,
      # ferreum) while its participle (lata, latum) fell below the cut.
      # A table absent or flagged stale says nothing rather than a wrong
      # count.
      def lemma_page_forms(fulltext, result)
        return {} unless Store::LemmaForms.usable?(fulltext)

        keys = Query::LemmaKeyScope.keys(result.form, language: result.language).map(&:first).uniq
        rows = fulltext[Store::LemmaForms::TABLE].where(lemma_folded: keys).group(:form_folded)
                                                 .select(:form_folded, Sequel.function(:sum, :passage_count).as(:n))
                                                 .order(Sequel.desc(:n), :form_folded).all
        return {} if rows.empty?

        gold = lemma_page_gold_forms(fulltext, keys)
        gold = nil if gold && gold.empty?
        ranked = gold ? rows.partition { |row| gold.include?(row[:form_folded]) }.flatten(1) : rows
        forms = ranked.first(LEMMA_FORMS_SHOWN).map do |row|
          { form: row[:form_folded], passages: row[:n], gold: (true if gold&.include?(row[:form_folded])) }.compact
        end
        { forms: forms, forms_total: rows.size,
          forms_note: gold ? LEMMA_FORMS_NOTE + LEMMA_FORMS_GOLD_NOTE : LEMMA_FORMS_NOTE }
      end

      # The folded spellings the lemma's verified (gold) index rows carry —
      # at most LEMMA_FORMS_GOLD_READ of them, in passage order — folded as
      # the surface-form table folds them; nil on an index without tiers.
      def lemma_page_gold_forms(fulltext, keys)
        table = fulltext[Store::Indexer::LEMMA_TABLE]
        return nil unless table.columns.include?(:tier)

        memo = {}
        table.where(lemma_folded: keys, tier: Store::Indexer::GOLD_TIER).limit(LEMMA_FORMS_GOLD_READ)
             .select(:surface_forms, :language).each_with_object(Set.new) do |row, forms|
          forms.merge(Store::LemmaForms.folded_forms(row[:surface_forms], row[:language].to_s, memo))
        end
      end

      # A typed form that is no lemma: the lemma(s) it is a form of, most
      # attested first, gold before silver (Query::FormOf, the command
      # line's own read); +language+ is the language attesting it most.
      def lemma_page_form_of(catalog, fulltext, result)
        found = Query::FormOf.new(catalog: catalog, fulltext: fulltext).run(result.form, language: result.language)
        found.candidates.map do |candidate|
          { lemma: candidate.lemma, passages: candidate.passages, gold: candidate.gold, silver: candidate.silver,
            languages: candidate.languages.sort, language: candidate.main_language,
            sources: candidate.sources }.compact
        end
      end

      # The N earliest attesting passages, oldest first — the order of
      # `nabu lemma FORM --earliest N` (Query::LemmaSearch sort: :date);
      # a held-out passage is never among them; the undated count is said.
      def lemma_page_earliest(catalog, fulltext, labels, result, limit)
        searcher = Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext)
        hits = searcher.run(result.form, lang: lemma_page_earliest_language(result),
                                         limit: limit + LEMMA_EARLIEST_SLACK, sort: :date,
                                         exclude: EXCLUDED_LICENSE_CLASSES)
        shown = hits.reject { |hit| EXCLUDED_LICENSE_CLASSES.include?(hit.license_class) }.first(limit)
        sources = sources_by_urn(catalog, shown.map(&:urn))
        facts = labels.passages(shown.map(&:urn))
        rows = shown.map do |hit|
          row = match_payload(hit, sources).except(:text)
          row = row.merge(lemma_tier: hit.tier, tier: hit.tier) unless row.key?(:lemma_tier)
          row.merge(hit_label_fields(labels, hit.language, facts.fetch(hit.urn, {})))
        end
        undated = searcher.undated_count.to_i
        { earliest: rows, earliest_undated: undated,
          earliest_undated_note: lemma_page_undated_note(result, undated) }.compact
      end

      # Said only when the curve's undated row and the earliest passages'
      # undated count differ: what each counts (the row is the lemma
      # tables' last build; the count reads today's dates, and only the
      # passages the page may show).
      def lemma_page_undated_note(result, undated)
        row = result.curve.find { |point| point.century.nil? }
        table = row ? row.gold.fetch(:occurrences, 0) + row.silver.fetch(:occurrences, 0) : 0
        return nil if table == undated

        "the table's undated row counts #{table} attestations, as the lemma tables were last built; " \
          "this count reads the documents' dates as they stand now, and only the passages this page may show"
      end

      # The command line's rule (Nabu::CLI#earliest_language): the asked
      # language, else the one language a script-typed lemma keeps to.
      def lemma_page_earliest_language(result)
        return result.language if result.language
        return nil unless Query::LemmaKeyScope.languages(result.form)

        result.languages.first if result.languages.one?
      end
    end
  end
end
