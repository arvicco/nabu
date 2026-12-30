# frozen_string_literal: true

# Nabu::CLI — `nabu vocab` (lemma-frequency profiles).
# A partial of lib/nabu/cli/query.rb, which loads it.
module Nabu
  class CLI < Thor
    desc "vocab URN", "Lemma-frequency profile of a document/range vs the corpus (annotated or layer-lemmatized text)"
    long_desc <<~HELP, wrap: false
      Profile the gold-lemma vocabulary of one document, a citation range, or a
      single passage (P14-3, improvements §1.7): total tokens carrying a gold
      lemma, how many distinct lemmas, the most DISTINCTIVE vocabulary, and the
      in-document hapax legomena (lemmas attested exactly once).

      "Distinctive" means over-represented HERE versus the whole corpus, ranked
      by a log-odds-ratio with an informative Dirichlet prior (Monroe et al.
      2008) — the z-score damps rare-lemma noise a plain frequency ratio would
      let blow up, so the list is the text's real subject vocabulary, not its
      accidental singletons (those get their own hapax line). Each row shows the
      lemma's document token count and its corpus passage-frequency.

      Gold lemmas exist only for the treebank shelves (PROIEL, TOROT, ISWOC, the
      UD treebanks) and the ORACC cuneiform layer — about 8% of the corpus. A
      document without gold lemmas (Perseus, First1K, the papyri, ASPR poetry)
      is not an error: it says so plainly and lists the gold-bearing languages
      so you can profile something that works. --limit caps both the distinctive
      list and the hapax spellings printed (default #{Nabu::Query::Vocab::DEFAULT_LIMIT}).

      A text whose own annotation carries no lemma but which a lemma LAYER
      lemmatizes (the Derge Kangyur's automatic Tibetan lemmas, the Pali
      canon's lemma layer) profiles too, labelled: the layer gives each
      passage its lemmas, not each word, so the profile counts PASSAGES ("in
      3 passages here") and compares them with the passages of the same
      language carrying the same layer across the library — never with the
      gold corpus of other languages.

      DIACHRONY (--by-century): instead of one document's lemmas, plot the DATED
      corpus across centuries (P15-2, the timeline). Bare, it is the shape
      of your dated holdings — one row per century (BCE/CE), the document count.
      With a text QUERY it becomes "plot this word across centuries": how many
      dated documents attest the term in each century. Composes with --lang,
      --license, --from/--to/--century, and --place; counts are per DOCUMENT and
      bucketed by EARLIEST year (a papyrus dated 301–500 lands in the 4th century),
      so the footer names how many span two centuries. A range over two
      centuries ("I - VI") is counted in no century: it gets a row of its own,
      "not placed in a century", with the fragment collections, testimonia and
      doubtful works the TLG canon dates only by their author's era, and the few
      documents config/century_placement.yml names (a stone whose date is that of
      an erased earlier text). They stay in the total. Most of the corpus is
      undated (papyri via HGV, Slovene goo300k/IMP carry dates); undated
      documents are simply absent here, never an error. Under --lang, a
      reference work about the language written in another (a grammar,
      dictionary or word list on the kind axis, dated from 1500 on, filed
      with a second language: Wright's Gothic grammar of 1910) is no text
      of its century: it is left out, its words out of the rate too, and a
      line says how many.

      Per million words: for a query of one word, or one prefix (στρατηγ*
      counts every word beginning with στρατηγ), each century also shows the
      matching words — a word repeated in a passage counted each time — and
      their rate per million words: those words ÷ every word of the dated
      documents of that century in the same language (and licence, under
      --license) × 1,000,000. Both are counted as the full-text index counts
      words. The century's word counts are built ahead of time with the
      library's other derived tables; where they are not built yet the
      command says so and shows the documents only. No rate is given for a
      phrase, under --place, or for a century the date window cuts.

      TIERS: --by-century counts the core library by default — everything
      outside the printed books of 1500–1800; --tier print counts those
      books alone, --tier all both. The words of the most frequent words are
      counted ahead for the whole library only, so under core or print such
      a word is counted at question time; the answer is the same either way.

      Examples:
        nabu vocab urn:nabu:proiel:caes-gal          # Caesar's Gallic War
        nabu vocab urn:nabu:proiel:cic-off --limit 30
        nabu vocab urn:nabu:proiel:hdt:1.1-1.100     # a citation range
        nabu vocab --by-century                      # the dated corpus over time
        nabu vocab --by-century στρατηγ --lang grc   # a word plotted across centuries
        nabu vocab --by-century 'στρατηγ*' --lang grc  # every στρατηγ- word, per million
        nabu vocab --by-century --place oxyrhynch%   # Oxyrhynchus, century by century
    HELP
    option :limit, type: :numeric, default: Nabu::Query::Vocab::DEFAULT_LIMIT,
                   desc: "Cap the distinctive list and hapax spellings printed"
    option :long, type: :boolean, default: false,
                  desc: "List every hapax legomenon (and every gold-bearing language) in full, " \
                        "escaping the --limit display cap (the distinctive ranking stays top-N)"
    option :by_century, type: :boolean, default: false,
                        desc: "Diachronic mode: bucket the DATED corpus (or a text query) by century"
    option :lang, type: :string, desc: "With --by-century: restrict to a language (grc, lat, …)"
    option :license, type: :string, desc: "With --by-century: restrict to an exact license class"
    option :from, type: :numeric, banner: "YEAR", desc: "With --by-century: earliest year (negative = BCE)"
    option :to, type: :numeric, banner: "YEAR", desc: "With --by-century: latest year"
    option :century, type: :numeric, banner: "N", desc: "With --by-century: one century's window (6, -2)"
    option :place, type: :string, banner: "PATTERN", desc: "With --by-century: provenance place LIKE filter"
    option :tier, type: :string, enum: Nabu::Query::TierScope::TIERS,
                  desc: "With --by-century: which part of the library is counted — core (the default: " \
                        "everything outside the printed books of 1500–1800), print (those books alone) or all"
    option :chars, type: :boolean, default: false,
                   desc: "Character-grain profile (P72-4): per-document Han character frequencies " \
                         "— the sinograph instrument for unlemmatized documents (kanripo/cbeta/aozora)"
    option :coverage, type: :string, banner: "CHARS",
                      desc: "With --chars: coverage of the document against this character set " \
                            "(fold-aware) — occurrence %, distinct split, and the top strangers"
    option :json, type: :boolean, default: false,
                  desc: "With --chars: emit the frozen machine contract instead of the card"
    def vocab(urn = nil)
      urn = urn.to_s.strip
      return vocab_by_century(urn) if options[:by_century]
      raise Thor::Error, "vocab: --tier chooses what --by-century counts; a urn profiles its own text" if
        options[:tier]
      raise Thor::Error, "vocab: give a document, range, or passage urn" if urn.empty?
      return char_vocab(urn) if options[:chars]
      raise Thor::Error, "vocab: --coverage/--json ride the --chars profile" if options[:coverage] || options[:json]

      config = Nabu::Config.load
      catalog = open_catalog(config)
      fulltext = open_fulltext(config)
      raise Thor::Error, "no index — run nabu sync or nabu rebuild" unless catalog && fulltext
      unless fulltext.table_exists?(Nabu::Store::Indexer::LEMMA_TABLE)
        raise Thor::Error, "no lemma index (the fulltext index predates lemma search) — " \
                           "run nabu sync or nabu rebuild"
      end

      profile = Nabu::Query::Vocab.new(catalog: catalog, fulltext: fulltext)
                                  .run(urn, limit: options[:limit].to_i)
      print_vocab(profile, catalog: catalog)
    rescue Nabu::Query::Vocab::NotFound, Nabu::Query::Range::Error => e
      raise Thor::Error, e.message
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    no_commands do
      # Render a vocab profile (P14-3): the header (urn, title, language, scope),
      # then either the gold-lemma summary + distinctive table + hapax line, or
      # the honest no-gold-lemmas notice naming the gold-bearing languages.
      def print_vocab(profile, catalog: nil)
        header = "#{profile.urn}#{" — #{profile.title}" if profile.title}"
        header += " [#{profile.language}]" if profile.language
        say header
        say "  #{profile.kind}, #{pluralize(profile.passages, 'passage')}"
        return print_vocab_no_gold(profile) if profile.total_tokens.zero?

        # The tier label (P26-4): a silver document profiles, but its counts
        # never render under the gold name — the line SAYS silver, plus an
        # explicit automatic-lemmatization warning. Gold (and pre-tier nil)
        # keeps the exact pre-tier render.
        return print_vocab_layer(profile, catalog: catalog) if profile.unit == :passage

        silver = profile.lemma_tier == "silver"
        say "  #{silver ? 'silver' : 'gold'} lemmas: #{commafy(profile.total_tokens)} tokens · " \
            "#{commafy(profile.distinct_lemmas)} distinct lemmas · " \
            "#{commafy(profile.hapax_count)} hapax legomena " \
            "(#{profile.annotated_passages} of #{profile.passages} passages annotated)"
        if silver
          say "  lemma tier: silver (automatic lemmatization — token counts are not gold " \
              "attestation; corpus reference frequencies stay gold-only)"
        end
        print_vocab_distinctive(profile.distinctive)
        print_vocab_hapax(profile.hapax, profile.hapax_count)
      end

      # A layer profile (Query::Vocab#layer_profile): the lemmas an automatic
      # layer lays on the passages, counted once per passage on both sides,
      # compared with the same language and tier across the library.
      def print_vocab_layer(profile, catalog:)
        language, tiers = profile.reference
        automatic = tiers.to_s.split("+").any? { |tier| tier != Nabu::Store::Indexer::GOLD_TIER }
        name = catalog && Nabu::Query::RecordLabels.new(catalog: catalog, lects: Nabu::Lects.load_default)
                                                   .language_name(language)
        name = name ? "#{name} (#{language})" : language
        say "  #{automatic ? 'automatic' : 'gold'} lemmas from a lemma layer: " \
            "#{commafy(profile.distinct_lemmas)} distinct lemmas · " \
            "#{commafy(profile.total_tokens)} lemma-passage pairs · " \
            "#{commafy(profile.hapax_count)} in one passage only " \
            "(#{profile.annotated_passages} of #{profile.passages} passages lemmatized)"
        unchecked = "; the lemmas are automatic, not checked by hand" if automatic
        say "  counted once per passage: the layer gives each passage its lemmas, not each word, " \
            "so a lemma used twice in one passage counts once#{unchecked}"
        say "  compared with: #{name} passages carrying the same layer's lemmas across the library"
        print_vocab_layer_distinctive(profile.distinctive)
        print_vocab_hapax(profile.hapax, profile.hapax_count, label: "in one passage only")
      end

      def print_vocab_layer_distinctive(distinctive)
        return if distinctive.empty?

        say ""
        say "  distinctive vocabulary (log-odds vs the library, top #{distinctive.size}):"
        width = distinctive.map { |e| Nabu::Display.width(e.lemma) }.max
        distinctive.each do |entry|
          say "    #{Nabu::Display.ljust(entry.lemma, width)}  in #{entry.doc_count} " \
              "#{entry.doc_count == 1 ? 'passage' : 'passages'} here · " \
              "#{commafy(entry.corpus_freq)} in the library  (z=#{format('%.1f', entry.score)})"
        end
      end

      # The distinctive-vocabulary table: lemma, its token count here, its corpus
      # passage-frequency, and the log-odds z-score, most distinctive first.
      def print_vocab_distinctive(distinctive)
        return if distinctive.empty?

        say ""
        say "  distinctive vocabulary (log-odds vs corpus, top #{distinctive.size}):"
        # Pad the lemma column by display cells (P35-7): a lzh/ojp lemma of Han
        # is two cells per ideograph, so char-count ljust would drift the table.
        width = distinctive.map { |e| Nabu::Display.width(e.lemma) }.max
        distinctive.each do |entry|
          say "    #{Nabu::Display.ljust(entry.lemma, width)}  #{entry.doc_count}× here · " \
              "#{commafy(entry.corpus_freq)}× corpus  (z=#{format('%.1f', entry.score)})"
        end
      end

      # The hapax legomena line: attested exactly once in this document. The full
      # count, then up to --limit spellings (they can number in the hundreds) —
      # or, under --long (house rule P15-8), every spelling with no "(+N more)"
      # tail. The full list already rides in the profile; --limit only caps the
      # print, so --long is a pure render concern here.
      def print_vocab_hapax(hapax, hapax_count, label: "hapax legomena")
        return if hapax_count.zero?

        say ""
        shown = options[:long] ? hapax : hapax.first(options[:limit].to_i)
        more = hapax_count - shown.size
        tail = more.positive? ? " (+#{commafy(more)} more)" : ""
        once = label == "hapax legomena" ? ", once each" : ""
        say "  #{label} (#{commafy(hapax_count)}#{once}): #{shown.join(', ')}#{tail}"
      end

      # `vocab --by-century` (P15-2): the diachronic histogram of the dated
      # corpus, optionally filtered by a text query (plot a word across
      # centuries) and by --lang/--license/date/--place.
      # P72-4: the character-grain profile + coverage instrument.
      def char_vocab(urn)
        config = Nabu::Config.load
        catalog = open_catalog(config)
        raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog

        profile = Nabu::Query::CharVocab.new(catalog: catalog)
                                        .run(urn, limit: options[:limit].to_i,
                                                  coverage: options[:coverage])
        if options[:json]
          say JSON.pretty_generate(Nabu::Query::CharVocab.json_payload(urn, profile))
          return
        end
        raise Thor::Error, "vocab: no document #{urn}" unless profile

        print_char_vocab(profile)
      rescue Nabu::Error => e
        raise Thor::Error, e.message
      ensure
        catalog&.disconnect
      end

      def print_char_vocab(profile)
        say "#{profile.urn}  #{profile.title}  [#{profile.language}]"
        if profile.total.zero?
          say "  no Han characters in this document — the char-grain profile is for sinograph texts"
          return
        end
        say "  #{profile.total} Han character occurrences · #{profile.distinct} distinct · " \
            "#{profile.passages} passages · #{profile.hapax_count} hapax"
        say ""
        say "  top characters:"
        profile.top.each { |row| say format("    %<char>s  %<count>6d", char: row.char, count: row.count) }
        say ""
        say "  hapax (once only): #{profile.hapax.join(' ')}#{' …' if profile.hapax_count > profile.hapax.size}"
        return unless profile.coverage

        c = profile.coverage
        say ""
        say "  coverage vs #{c.charset_size}-character set: #{c.occurrence_pct}% of occurrences · " \
            "#{c.distinct_covered}/#{c.distinct_total} distinct characters inside"
        return if c.strangers.empty?

        strangers = c.strangers.map { |row| "#{row.char} #{row.count}" }.join("  ·  ")
        say "  top strangers (teach next): #{strangers}"
      end

      def vocab_by_century(query)
        validate_license!(options[:license])
        from, to = date_window
        config = Nabu::Config.load
        catalog = open_catalog(config)
        raise Thor::Error, "no catalog — run nabu sync or nabu rebuild" unless catalog

        require_timeline!(catalog)
        fulltext = open_fulltext(config) unless query.empty?
        raise Thor::Error, "no index — run nabu sync or nabu rebuild" if !query.empty? && fulltext.nil?

        registry = Nabu::TierList.load(config.sources_path)
        tier = search_tier_scope(registry)
        century = { query: query.empty? ? nil : query, lang: options[:lang], license: options[:license],
                    from: from, to: to, place: options[:place] }
        result = Nabu::Query::Century.new(catalog: catalog, fulltext: fulltext).run(**century, tier: tier)
        language = options[:lang] && Nabu::Query::RecordLabels.new(catalog: catalog, lects: Nabu::Lects.load_default)
                                                              .language_name(options[:lang])
        print_century(result, language_name: language)
        say_lane_tier(tier, registry, short: result.rows.empty?) do |other|
          Nabu::Query::Century.new(catalog: catalog, fulltext: fulltext).run(**century, tier: other).rows.any?
        end
        say_window_left_out(license: options[:license], place: options[:place])
      ensure
        catalog&.disconnect
        fulltext&.disconnect
      end

      def print_century(result, language_name: nil)
        say(if result.query
              "diachrony of #{result.query.inspect} (dated documents by century" \
                "#{', with words per million' if result.rate == :given})"
            else
              "dated corpus by century"
            end)
        rows = result.rows
        if rows.empty?
          say "  no dated documents match"
          return century_bare_word_hint(result)
        end

        width = rows.map { |bucket| bucket.label.length }.max
        documents = rows.map { |bucket| century_documents(bucket.documents) }
        doc_width = documents.map(&:length).max
        rows.zip(documents).each do |bucket, docs|
          say "  #{bucket.label.ljust(width)}  #{docs}#{century_rate(bucket, doc_width - docs.length)}".rstrip
        end
        multi = result.multi_century.positive? ? "; #{commafy(result.multi_century)} span two centuries" : ""
        say "  #{commafy(result.total_documents)} dated documents (a range counts in its earliest century#{multi})"
        print_century_unplaced(result.unplaced)
        print_century_reference_works(result.reference_works)
        print_century_year_zero(result.year_zero)
        print_century_rate_basis(result, language_name)
      end

      # What the "not placed in a century" row holds (Store::CenturyPlacement).
      def print_century_unplaced(unplaced)
        return unless unplaced

        say "  not placed in a century: a range over two centuries, a fragment collection, testimonia or " \
            "doubtful work dated only by its author's era, or a document whose date is another text's"
      end

      # The modern reference works about the language left out
      # (Query::ReferenceWorks), counted.
      def print_century_reference_works(count)
        return unless count.positive?

        say "  #{commafy(count)} #{count == 1 ? 'reference work' : 'reference works'} about the language left out " \
            "(a grammar, dictionary or word list from 1500 on, written in another language: no text of its century)"
      end

      # The documents a date row of year 0 left out (Query::Century), counted.
      def print_century_year_zero(count)
        return unless count.positive?

        say "  #{commafy(count)} #{count == 1 ? 'document' : 'documents'} left out: dated to year 0, which the " \
            "calendar does not have (1 BCE is followed by 1 CE)"
      end

      def century_documents(count)
        "#{commafy(count)} #{count == 1 ? 'document' : 'documents'}"
      end

      # The words and rate columns of one century row ("" without a rate).
      def century_rate(bucket, pad)
        return "" if bucket.words.nil?

        words = "#{commafy(bucket.words)} #{bucket.words == 1 ? 'word' : 'words'}"
        "#{' ' * pad}  #{words.rjust(14)}  #{rate_cell(bucket.per_million).rjust(12)} per million"
      end

      # What the rate counts and divides by — or, plainly, why it is absent.
      def print_century_rate_basis(result, language_name)
        case result.rate
        when :given
          say "  per million = #{century_counted(result.terms)} ÷ every word of the dated " \
              "#{century_language_scope(language_name)} of the same century#{century_license_scope} × 1,000,000; " \
              "words as the full-text index counts them, a repeat counted each time"
          if result.rows.any? { |bucket| bucket.per_million.nil? }
            say "  — = no rate: the date window cuts that century, or it holds no counted words"
          end
        when :unbuilt
          say "  per million: not shown — the word counts per century are not built in this library yet; " \
              "they come with the next refresh of its derived tables"
        when :earlier
          say "  per million: not shown — the word counts per century were made under the earlier dating rule " \
              "(every range in its earliest century); they are counted again with the next refresh of the " \
              "library's derived tables"
        when :phrase
          say "  per million: given for one word or one prefix (στρατηγ* counts every word beginning " \
              "with στρατηγ), not for a phrase or several words"
        when :place
          say "  per million: not given under a place filter — the words are not counted by place"
        end
        century_bare_word_hint(result)
      end

      def century_counted(terms)
        prefixes, words = terms.partition { |term| term.end_with?("*") }
        parts = []
        stems = prefixes.map { |term| term.chomp("*") }.uniq
        parts << "the words beginning with #{stems.join(' or ')}" if stems.any?
        parts << "the word #{words.join(' or ')}" if words.any?
        "#{parts.join(' and ')} in those documents"
      end

      def century_language_scope(name)
        code = options[:lang]
        return "documents, every language," if code.nil?

        "#{name ? "#{name} (#{code})" : code} documents"
      end

      def century_license_scope
        options[:license] ? " under the licence class #{options[:license]}" : ""
      end

      # A bare word counts the whole word only: say how to count its family.
      def century_bare_word_hint(result)
        return if result.terms.empty? || result.terms.any? { |term| term.end_with?("*") }

        word = result.query.strip
        say "  #{word} counts that whole word only; #{word}* counts every word beginning with it"
      end

      # A document with no gold lemmas: say so plainly and name the gold-bearing
      # languages (from the lemma index) so the user can profile something real.
      def print_vocab_no_gold(profile)
        say "  no gold lemmas — this document is not linguistically annotated " \
            "(0 of #{pluralize(profile.passages, 'passage')} carry one)."
        say "  Gold lemmas come from the treebank shelves (PROIEL, TOROT, ISWOC, " \
            "Universal Dependencies) and the ORACC cuneiform layer."
        # --long (house rule P15-8) lists every gold-bearing language; the compact
        # default shows the first eight with a "…" elision marker.
        shown = options[:long] ? profile.gold_languages : profile.gold_languages.first(8)
        langs = shown.map { |lang, count| "#{lang} (#{commafy(count)})" }
        ellipsis = profile.gold_languages.size > shown.size ? ", …" : ""
        say "  gold-bearing languages: #{langs.join(', ')}#{ellipsis}"
        say "  Try e.g. nabu vocab urn:nabu:proiel:caes-gal"
      end
    end
  end
end
