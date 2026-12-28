# frozen_string_literal: true

require_relative "../../query/keywords"
require_relative "../../query/document_keywords"
require_relative "../../query/word_classes"
require_relative "../../query/record_labels"
require_relative "../../query/language_stage"
require_relative "../../lects"
require_relative "../tool_json"

# Nabu::CLI — `nabu keywords` (keyness: one subcorpus against another).
# A partial of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "keywords --lang CODE [--century N] --against N",
         "The vocabulary that marks one subcorpus off from another (keyness, log-likelihood)"
    long_desc <<~HELP, wrap: false
      Keywords of subcorpus A against subcorpus B: the lemmas commoner in A
      than in B, ranked by log-likelihood. A is --lang CODE, narrowed by
      --century N (signed: -4 is the fourth century BCE) and --source SLUG;
      B is named by --against N (a century of the same language),
      --against-lang CODE (another language, or the same one) and
      --against-source SLUG, which compose. A century is the midpoint of
      the document's date range, as on the `lemma` card; undated
      documents belong to no century.

      THE MEASURES. G² (log-likelihood, Dunning 1993, in the form of
      Rayson & Garside 2000) says how sure the difference is: 3.84 is p <
      0.05, 10.83 p < 0.001, 15.13 p < 0.0001. The log ratio (Hardie 2014)
      says how big it is: log2 of A's rate over B's, so 1 is twice as
      frequent in A and 3 eight times (a lemma absent from B is counted as
      half an occurrence there).

      THE READING RULES (each printed under the list). A list ranked by G²
      alone is led by function words and by lemmas one lemmatizer spells
      its own way, so, as Hardie (2014) recommends, significance and effect
      size are read together:
      - Like for like by lemmatizer: only the lemmatizing sources (source
        and grade) holding #{Nabu::Query::Keywords::STRATUM_FLOOR} words or more on both sides are compared,
        and B's rate of each lemma is re-weighted to A's mix of them. With
        none shared (two languages, two sources) the two are compared
        whole, and the answer says so.
      - A lemma must be at least --min-ratio times more frequent in A by
        log ratio (default 1: twice as frequent) and reach --min
        attestations in A (default #{Nabu::Query::Keywords::DEFAULT_MIN}).
      - Closed-class words are left out: one-letter lemmas (letters,
        numerals) by their form, and by part of speech where the library
        holds one for the language (Latin, through the LiLa form table).
        --all-words keeps them.
      - What passes is ranked by G², on A's count against B's re-weighted
        count; the "in B" column shows B's own count.

      WHAT IS COUNTED. Both subcorpora are read from the precompiled lemma
      rollup, never the passages, so the answer is quick at any size. Until
      the next full rebuild of the lemma index the unit is the passage: a
      lemma repeated inside one passage counts once, on both sides alike.
      When the index carries running-word counts, every word counts and the
      answer says so. Gold (checked by hand) and silver (automatic) lemmas
      are read together unless --tier names one.

      DOCUMENTS AGAINST DOCUMENTS. --of URN (repeatable) names the
      documents of A and --against-of URN those of B; their lemmas are read
      from the lemma index, every passage, the unit the lemma attestation
      as above. --measure ll (default) ranks by G², logratio by the log
      ratio among the lemmas whose G² reaches 3.84.

      Examples:
        nabu keywords --lang grc --century -4 --against 2
        nabu keywords --of urn:nabu:sblgnt:john --against-of urn:nabu:sblgnt:mark
        nabu keywords --lang gmh --against-lang goh
        nabu keywords --lang lat --source perseus --against-source proiel
    HELP
    option :lang, type: :string, banner: "CODE", desc: "A's language (required): grc, lat…"
    option :century, type: :numeric, banner: "N", desc: "A's century (signed: -4 = 4th c. BCE)"
    option :source, type: :string, banner: "SLUG", desc: "A's source"
    option :against, type: :numeric, banner: "N", desc: "B's century (signed)"
    option :against_lang, type: :string, banner: "CODE", desc: "B's language (default: A's)"
    option :against_source, type: :string, banner: "SLUG", desc: "B's source"
    option :tier, type: :string, banner: "gold|silver", desc: "Read one lemma tier only (default: both)"
    option :min, type: :numeric, default: Nabu::Query::Keywords::DEFAULT_MIN,
                 desc: "Leave out lemmas with fewer attestations in A"
    option :min_ratio, type: :numeric, default: Nabu::Query::Keywords::DEFAULT_MIN_RATIO,
                       desc: "Leave out lemmas under this log ratio (1 = twice as frequent in A)"
    option :all_words, type: :boolean, default: false,
                       desc: "Keep closed-class words (one-letter lemmas; prepositions, conjunctions… where held)"
    option :limit, type: :numeric, default: Nabu::Query::Keywords::DEFAULT_LIMIT, desc: "Rows shown"
    option :of, type: :string, repeatable: true, banner: "URN", desc: "A's documents (repeatable)"
    option :against_of, type: :string, repeatable: true, banner: "URN", desc: "B's documents (repeatable)"
    option :measure, type: :string, enum: Nabu::Query::Association::KEYNESS_MEASURES,
                     desc: "With --of: rank by ll (G², default) or logratio"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    def keywords
      return print_tool_json("keywords", nil) if options[:json]

      return document_keywords if options[:of] || options[:against_of]

      a, b = keyword_sides
      tier = options[:tier]
      raise Thor::Error, "keywords: --tier is gold or silver" if tier && !Nabu::Query::Keywords::GRADES.include?(tier)

      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "keywords: no catalog — run nabu sync or nabu rebuild" if catalog.nil?

      fulltext = open_fulltext(config)
      classes = Nabu::Query::WordClasses.load_for(a.language, config: config) unless options[:all_words]
      result = Nabu::Query::Keywords.new(catalog: catalog, fulltext: fulltext, word_classes: classes)
                                    .run(target: a, reference: b, grade: tier, min: options[:min].to_i,
                                         min_ratio: options[:min_ratio].to_f, all_words: options[:all_words],
                                         limit: options[:limit].to_i)
      print_keywords(result, catalog)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    no_commands do
      def document_keywords
        of = Array(options[:of])
        against = Array(options[:against_of])
        if of.empty? || against.empty?
          raise Thor::Error,
                "keywords: --of and --against-of each name one document or more"
        end

        config = Nabu::Config.load
        catalog = open_catalog(config)
        fulltext = open_fulltext(config)
        raise Thor::Error, "keywords: no index — run nabu sync or nabu rebuild" unless catalog && fulltext

        measure = options[:measure] || "ll"
        alignments = Nabu::AlignmentRegistry.load(config.alignments_path)
        result = Nabu::Query::DocumentKeywords.new(catalog: catalog, fulltext: fulltext, alignments: alignments)
                                              .run(of: of, against: against, measure: measure,
                                                   min: options[:min].to_i, limit: options[:limit].to_i)
        print_document_keywords(result)
      ensure
        catalog&.disconnect
        fulltext&.disconnect
      end

      # One line per edition that gave lemmas for a document with none.
      def document_keyword_stand_ins(result)
        result.lemmas_from.group_by { |_, choice| choice.label }.map do |label, pairs|
          "lemmas of #{pairs.map(&:first).join(', ')} read in #{label} (#{pairs.map { |_, c| c.urn }.join(', ')}): " \
            "the same books in the alignment registry, an edition that carries lemmas where the one named has none"
        end
      end

      def print_document_keywords(result)
        raise Thor::Error, "keywords: no document #{result.missing.join(', ')}" if result.status == :missing
        return say("keywords: a side holds no lemmatized passage — nothing to compare") if result.status == :empty

        ranked = result.measure == "logratio" ? "the log ratio (G² 3.84 or more)" : "log-likelihood (G²)"
        words = result.unit == :words
        what = words ? "word forms (no lemma layer covers these documents)" : "gold + silver lemmas"
        say "keywords of A against B — #{what}, ranked by #{ranked}, with the log ratio beside it"
        [[:a, "A"], [:b, "B"]].each do |key, name|
          side = result.public_send(key)
          say "  #{name}: #{side.urns.join(', ')} — #{commafy(side.passages)} passages, " \
              "#{commafy(side.attestations)} #{words ? 'running words' : 'lemma attestations'}"
        end
        unit = if words
                 "counted in running words, as the search index tokenizes the text"
               else
                 "counted per passage: one attestation = one lemma in one passage"
               end
        say "  #{unit}; every passage read"
        document_keyword_stand_ins(result).each { |line| say "  #{line}" }
        say ""
        width = [result.rows.map { |row| Nabu::Display.width(row.lemma) }.max.to_i, 5].max
        say "    #{Nabu::Display.ljust(words ? 'word' : 'lemma',
                                       width)}  #{'in A'.rjust(7)}  #{'A /M'.rjust(8)}  #{'in B'.rjust(7)}  " \
            "#{'B /M'.rjust(8)}  #{'G²'.rjust(8)}  log ratio"
        result.rows.each do |row|
          say "    #{Nabu::Display.ljust(row.lemma, width)}  #{commafy(row.count_a).rjust(7)}  " \
              "#{format('%.0f', row.rate_a).rjust(8)}  #{commafy(row.count_b).rjust(7)}  " \
              "#{format('%.0f', row.rate_b).rjust(8)}  #{format('%.1f', row.log_likelihood).rjust(8)}  " \
              "#{format('%.2f', row.log_ratio).rjust(9)}"
        end
        say ""
        say "  #{result.rows.size} shown of #{commafy(result.candidates)} #{words ? 'words' : 'lemmas'} commoner " \
            "in A, #{result.min} or more times there · /M = per million #{words ? 'words' : 'attestations'} · " \
            "#{result.seconds.round(1)}s"
      end
    end

    KEYWORD_STATES = {
      absent: "this catalog predates the lemma rollups — the next nabu rebuild builds them",
      unbuilt: "the lemma rollup is not built yet — run `bundle exec rake builders:refresh` " \
               "(or the next nabu rebuild)"
    }.freeze

    no_commands do
      def keyword_sides
        language = options[:lang].to_s.strip
        raise Thor::Error, "keywords: name A's language with --lang (grc, lat…)" if language.empty?

        a = Nabu::Query::Keywords::Side.new(language: language, century: keyword_century(options[:century]),
                                            source: options[:source])
        named = %i[against against_lang against_source].any? { |key| options[key] }
        unless named
          raise Thor::Error, "keywords: name subcorpus B with --against CENTURY, --against-lang CODE " \
                             "or --against-source SLUG"
        end

        if Nabu::Query::LanguageStage.staged?(options[:against_lang])
          raise Thor::Error, "keywords: #{Nabu::Query::LanguageStage.refusal(options[:against_lang])}"
        end

        b = Nabu::Query::Keywords::Side.new(language: options[:against_lang] || language,
                                            century: keyword_century(options[:against]),
                                            source: options[:against_source])
        raise Thor::Error, "keywords: A and B are the same subcorpus (#{a.label})" if a == b

        [a, b]
      end

      def keyword_century(value)
        return nil if value.nil?

        century = value.to_i
        raise Thor::Error, "keywords: there is no century 0 (-1 is the 1st c. BCE, 1 the 1st c. CE)" if century.zero?

        century
      end

      def keyword_side_label(side, labels)
        name = labels&.language_name(side.language)
        language = name ? "#{name} (#{side.language})" : side.language
        [language, *side.label.split(" · ").drop(1)].join(" · ")
      end

      def print_keywords(result, catalog)
        state = KEYWORD_STATES[result.status]
        raise Thor::Error, "keywords: #{state}" if state
        raise Thor::Error, "keywords: no source #{result.detail}" if result.status == :unknown_source

        labels = keyword_labels(catalog)
        a = keyword_side_label(result.a, labels)
        b = keyword_side_label(result.b, labels)
        if result.status == :empty
          return say("keywords: #{result.detail} holds no lemmatized words — nothing to compare")
        end

        say "keywords of A against B — #{result.grades.join(' + ')} lemmas, ranked by log-likelihood (G²)"
        say "  A: #{a} — #{commafy(result.size_a)} #{keyword_unit(result)} compared"
        say "  B: #{b} — #{commafy(result.size_b)} #{keyword_unit(result)} compared"
        say "  #{keyword_unit_note(result)}"
        unless result.rows.empty?
          say ""
          print_keyword_table(result)
        end
        say ""
        say "  #{result.rows.size} shown of #{commafy(result.candidates)} lemmas that pass the rules · " \
            "#{result.seconds.round(1)}s"
        print_keyword_rules(result, labels)
      end

      # The reading rules, every one stated under the list.
      def print_keyword_rules(result, labels)
        reading = result.reading
        say "  reading rules:"
        say "  · #{keyword_strata_rule(reading)}"
        say "  · kept: a log ratio of #{format('%.1f', reading.min_ratio)} or more (1 = twice as frequent in A; " \
            "--min-ratio) and #{pluralize(result.min, keyword_unit_word(result))} or more in A (--min); " \
            "then ranked by G² (10.83 = p < 0.001)"
        say "  · #{keyword_closed_rule(result, labels)}"
        say "  · log ratio = log2(A's rate ÷ B's rate); the \"in B\" column is B's own count, " \
            "the measures use it re-weighted"
      end

      def keyword_strata_rule(reading)
        floor = commafy(Nabu::Query::Keywords::STRATUM_FLOOR)
        if reading.strata
          "compared like for like: B's rates re-weighted to A's mix of lemmatizing sources " \
            "(#{reading.strata.join(', ')}), each holding #{floor} words or more on both sides"
        else
          "compared whole: no lemmatizing source holds #{floor} words on both sides, so a lemma one " \
            "source spells its own way can rank on that difference"
        end
      end

      def keyword_closed_rule(result, labels)
        return "closed-class words kept (--all-words)" if result.reading.all_words

        name = labels&.language_name(result.a.language) || result.a.language
        classes = if result.reading.classes
                    " and by part of speech (prepositions, conjunctions, determiners, pronouns, particles, " \
                      "numerals, interjections)"
                  else
                    "; no part of speech is held for #{name}, so other function words stay unless the " \
                      "log-ratio floor removes them"
                  end
        "closed-class words left out: one-letter lemmas (letters, numerals) by form#{classes} — " \
          "#{pluralize(result.reading.closed, 'lemma')} left out of this list; --all-words keeps them"
      end

      def keyword_labels(catalog)
        Nabu::Query::RecordLabels.new(catalog: catalog, lects: Nabu::Lects.load_default)
      rescue Nabu::Error
        nil
      end

      def keyword_unit(result)
        result.unit == :tokens ? "running words" : "lemma attestations"
      end

      def keyword_unit_word(result) = result.unit == :tokens ? "word" : "attestation"

      def keyword_unit_note(result)
        if result.unit == :tokens
          "counted in running words: every word, a lemma repeated inside a passage counted each time"
        else
          "counted per passage: one attestation = one lemma in one passage (a repeat inside a passage " \
            "counts once); running-word counts arrive with the next full rebuild of the lemma index"
        end
      end

      def print_keyword_table(result)
        width = [result.rows.map { |row| Nabu::Display.width(row.lemma) }.max, 5].max
        say "    #{Nabu::Display.ljust('lemma', width)}  #{'in A'.rjust(9)}  #{'in B'.rjust(9)}  " \
            "#{'G²'.rjust(9)}  log ratio"
        result.rows.each do |row|
          say "    #{Nabu::Display.ljust(row.lemma, width)}  #{commafy(row.count_a).rjust(9)}  " \
              "#{commafy(row.count_b).rjust(9)}  #{format('%.1f', row.g2).rjust(9)}  " \
              "#{format('%.2f', row.log_ratio).rjust(9)}"
        end
      end
    end
  end
end
