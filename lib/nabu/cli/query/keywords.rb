# frozen_string_literal: true

require_relative "../../query/keywords"
require_relative "../../query/record_labels"
require_relative "../../query/language_stage"
require_relative "../../lects"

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
      half an occurrence there). Rows are ranked by G²; a lemma under --min
      attestations in A is left out.

      WHAT IS COUNTED. Both subcorpora are read from the precompiled lemma
      rollup, never the passages, so the answer is quick at any size. Until
      the next full rebuild of the lemma index the unit is the passage: a
      lemma repeated inside one passage counts once, on both sides alike.
      When the index carries running-word counts, every word counts and the
      answer says so. Gold (checked by hand) and silver (automatic) lemmas
      are read together unless --tier names one. Different sources may
      spell one lemma differently; such a lemma can show as a keyword of
      the subcorpus whose sources use that spelling.

      Examples:
        nabu keywords --lang grc --century -4 --against 2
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
    option :limit, type: :numeric, default: Nabu::Query::Keywords::DEFAULT_LIMIT, desc: "Rows shown"
    def keywords
      a, b = keyword_sides
      tier = options[:tier]
      raise Thor::Error, "keywords: --tier is gold or silver" if tier && !Nabu::Query::Keywords::GRADES.include?(tier)

      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "keywords: no catalog — run nabu sync or nabu rebuild" if catalog.nil?

      fulltext = open_fulltext(config)
      result = Nabu::Query::Keywords.new(catalog: catalog, fulltext: fulltext)
                                    .run(target: a, reference: b, grade: tier, min: options[:min].to_i,
                                         limit: options[:limit].to_i)
      print_keywords(result, catalog)
    ensure
      catalog&.disconnect
      fulltext&.disconnect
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
        say "  A: #{a} — #{commafy(result.size_a)} #{keyword_unit(result)}"
        say "  B: #{b} — #{commafy(result.size_b)} #{keyword_unit(result)}"
        say "  #{keyword_unit_note(result)}"
        if result.rows.empty?
          return say("  no lemma is commoner in A with #{pluralize(result.min, keyword_unit_word(result))} or more")
        end

        say ""
        print_keyword_table(result)
        say ""
        say "  log ratio = log2(A's rate ÷ B's rate): 1 = twice as frequent in A; G² 10.83 = p < 0.001"
        say "  #{result.rows.size} of #{commafy(result.candidates)} lemmas commoner in A " \
            "(#{pluralize(result.min, keyword_unit_word(result))} or more in A) · #{result.seconds.round(1)}s"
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
