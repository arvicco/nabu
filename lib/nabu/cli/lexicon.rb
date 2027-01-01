# frozen_string_literal: true

# Nabu::CLI — lexical desks: align, define, etym, lemma. Carved out of
# lib/nabu/cli.rb, the registry that loads it.
module Nabu
  class CLI < Thor
    desc "align REF", "Render one citation across every witness of a registered work (the alignment hub)"
    long_desc <<~HELP, wrap: false
      Cross-source alignment (architecture §10): one citation of a registered
      WORK rendered in every witness the alignment registry
      (config/alignments.yml) names — the same verse in Greek, Latin, Gothic,
      Classical Armenian, and Old Church Slavonic, in one screen. Witnesses
      render in registry order, each with its language and its EFFECTIVE
      license class (the five NT witnesses are all nc — mind the labels when
      quoting).

      REF is a citation in the work's scheme — for the `nt` work,
      BOOK chapter.verse ("MARK 2.3"; quote it or let Thor join the words).
      Matching is forgiving: case, extra spaces, and chapter:verse colons all
      normalize ("mark 2:3" finds MARK 2.3). REF may also be a PASSAGE URN
      (pivot from a show/search hit): the sentence's verse is looked up and
      aligned across the other witnesses.

      Alignment is at citation grain over the treebanks' verse annotations,
      and sentence≠verse: a witness's sentence that spans a verse boundary is
      shown once, labeled with everything it covers. Honesty rules: a witness
      that simply lacks the verse (the Armenian sample holds only scattered
      chapters; Gothic is fragmentary) reads "not attested"; a registered
      witness whose source was never synced reads "not synced". Compact
      output folds those witnesses into one header line, named and grouped
      by reason ("not attested at this ref: …; not synced: …") — the range
      view's fold, so a hub of mostly-fragmentary manuscripts keeps its
      attesting rows readable. A long list names the first few, gives the
      count and points at --long; --long lists every witness in full (on a
      range, it names every absent witness). Adding a
      witness (say, the ISWOC Old English Mark) is a registry entry, not code.

      --work names the work explicitly. Without it, a ref resolves through
      the index: when exactly one registered work attests it, that work is
      picked automatically (nt for "MARK 2.3", ot for "GEN 1.1"); a ref
      several works attest asks you to pick among the attesters.

      ANY HELD WORK (the work registry, `rake builders:works`): when the
      alignment registry cannot answer, REF is read as "<work> <citation>"
      — the work by any title or identifier its holdings carry ("Iliad",
      "Ilias", "tlg0012.tlg001", "toh1-1"), or by --work KEY — and the
      citation renders in every edition, translation and excerpt the
      library holds of it, each labeled with its source and role. A
      holding cited at another grain answers from the passage that runs
      over the citation (an English prose card, a treebank sentence),
      labeled "1.1 ff."; witnesses (papyri, tablets) cite their own lines
      and are not aligned. One citation at a time.

      RENDERINGS (--renderings LEMMA, no REF): how every witness of the
      work renders one lemma of the base witness across the whole work —
      for Greek λόγος in the New Testament, Gothic waurd, Old Church
      Slavonic слово, Latin verbum and sermo. Read off the stored gold
      lemmas: in the verses where the base has LEMMA, the lemmas each
      other witness writes, ranked by the Dice score over verses
      (2 × shared / (verses with LEMMA + verses with the lemma), 1.00 =
      exactly the same verses), each with the verses it shares. The
      alignment is by verse, so the first rows are the renderings and
      the rest are company; a witness with no stored lemmas says so.
      --base names another witness to read LEMMA in, --witness narrows
      the others, --long shows #{Nabu::Query::AlignRenderings::LONG_SHOWN} rows each.

      Examples:
        nabu align MARK 2.3                 # the paralytic, five ways
        nabu align "mark 2:3"               # same — refs normalize
        nabu align urn:nabu:proiel:marianus:36421
                                            # pivot: this OCS sentence, aligned
        nabu align MATT 5.25 --work nt      # explicit work id
        nabu align Iliad 1.1                # every holding of the Iliad at 1.1
        nabu align 1.1 --work tlg0012.tlg001
        nabu align --renderings λόγος --work nt
                                            # λόγος in Gothic, Slavonic, Latin…
        nabu align --renderings λόγος --work nt --witness gothic-nt,marianus

      Use cases: read the Vorlage beside the translation (THE working method
      of comparative philology); check how each witness renders a
      construction; learn OCS/Gothic against the Greek you can already read.
    HELP
    option :work, type: :string, banner: "ID",
                  desc: "Alignment work id from config/alignments.yml (optional when only one is registered), " \
                        "or a held work's key, title or identifier (the work registry)"
    option :collate, type: :boolean, default: false,
                     desc: "Diff the witnesses instead of listing them: an apparatus per (language, script) " \
                           "group — base reading, then per witness only its real differences (substitution, " \
                           "omission, addition, transposition), counted; words are compared after the search " \
                           "fold (case, accents, breathings, final sigma, the nu overline, punctuation) but " \
                           "printed as written; a case-significant transcription (Helsinki) is compared " \
                           "verbatim; cross-script witnesses rendered undiffed, honestly"
    option :orthography, type: :boolean, default: false,
                         desc: "With --collate: also list the spelling-only differences the fold hides " \
                               "(orth. base ≈ witness)"
    option :base, type: :string, banner: "LABEL",
                  desc: "With --collate: the base witness (label or document urn) each group diffs " \
                        "against (default: the first witness in registry order); with --renderings: the " \
                        "witness whose lemma is read"
    option :renderings, type: :string, banner: "LEMMA",
                        desc: "Instead of one REF: how every witness of the work renders this lemma of the " \
                              "base — the lemmas standing in the same verses, each with the verses it shares " \
                              "and its Dice score (verse co-occurrence over the stored gold lemmas; no REF)"
    option :witness, type: :string, banner: "LABEL[,LABEL...]",
                     desc: "With --renderings: read only these witnesses beside the base"
    option :long, type: :boolean, default: false,
                  desc: "Lift the #{Nabu::Query::Align::MAX_REFS}-ref range ceiling and render every ref " \
                        "(compact clips a huge range by default) and name every absent witness; on a " \
                        "single ref, list every witness " \
                        "in full instead of folding the absent ones into one summary line; with " \
                        "--collate, also print each witness's full tokens instead of only its divergences"
    display_option
    def align(*ref_parts)
      ref = ref_parts.join(" ").strip
      return align_renderings(ref) if options[:renderings]
      raise Thor::Error, "align: --witness only applies with --renderings" if options[:witness]
      raise Thor::Error, "align: give a citation ref (e.g. MARK 2.3) or a passage urn" if ref.empty?

      display_mode
      config = Nabu::Config.load
      catalog = open_catalog(config)
      fulltext = open_fulltext(config)
      raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog && fulltext

      registry = Nabu::AlignmentRegistry.load(config.alignments_path)
      if options[:collate]
        result = Nabu::Query::Collation.new(catalog: catalog, fulltext: fulltext, registry: registry)
                                       .run(ref, work: options[:work], base: options[:base], long: options[:long])
        print_collation(result, long: options[:long], orthography: options[:orthography])
      else
        raise Thor::Error, "align: --base only applies with --collate or --renderings" if options[:base]
        raise Thor::Error, "align: --orthography only applies with --collate" if options[:orthography]

        result = Nabu::Query::Align.new(catalog: catalog, fulltext: fulltext, registry: registry)
                                   .run(ref, work: options[:work], long: options[:long])
        print_align(result, long: options[:long])
      end
      print_display_footer
    rescue Nabu::Query::Align::Error, Nabu::ValidationError => e
      raise Thor::Error, e.message
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    desc "define LEMMA", "Look up a lemma in the dictionary shelf (LSJ, L&S, Bosworth-Toller, MW, Wiktionary-OCS)"
    long_desc <<~HELP, wrap: false
      The dictionary shelf (architecture §11): look a dictionary form up in
      the lexica the corpus holds locally — LSJ (A Greek-English Lexicon,
      grc) and Lewis & Short (A Latin Dictionary, lat), both CC BY-SA from
      the Perseus Digital Library, Bosworth-Toller (An Anglo-Saxon
      Dictionary, ang; CC BY 4.0, LINDAT dump), Monier-Williams (A
      Sanskrit-English Dictionary, san; CC BY-NC-SA 3.0, Cologne CDSL —
      SLP1 transcoded to IAST, so aṃśa and amsa both reach the entry, and
      RV./BhP. citations resolve into the GRETIL shelf), and Wiktionary Old
      Church Slavonic (chu; kaikki.org extract, CC-BY-SA + GFDL —
      etymologies with their Proto-Slavic/PIE chains kept in the body).
      Entries print whole:
      headword, short gloss, then the full entry body as structured plain
      text with sense labels on their own lines (the MCP nabu_define surface
      is the bounded sibling).

      Matching folds like lemma search (conventions §9): diacritics optional
      (μηνις finds μῆνις), final sigma both ways (λόγος/λογοσ), Latin v/u j/i
      merged, Old English æ/þ/ð typeable in ASCII (aethele finds æðele,
      thing finds þing). Homographs are separate entries and all print (volo
      the verb, volo the flyer). LEMMA must be a dictionary form —
      `nabu search --lemma` finds the attestations, and its hits carry these
      glosses.

      Citations inside an entry stay as text; those that point at a work THIS
      corpus holds are additionally resolved to passage urns and listed at
      the end of the entry — `nabu show <urn>` opens the cited line. LSJ
      cites editions we may not hold (perseus-grc1 vs our grc2); resolution
      re-anchors to the in-catalog edition of the same work, preferring the
      original language over translations. Unresolvable citations (works not
      ingested, inscriptions, fragment collections) are honest misses, not
      links.

      The reconstruction shelves (P14-1, architecture §12) join in with the
      comparativist's asterisk: `define '*bogъ'` (quote the star — zsh globs
      a bare `*`) scopes to the Wiktionary Proto-Slavic/PIE/Proto-Germanic
      extracts (sla-pro/ine-pro/gem-pro), and a reconstruction entry also
      lists its descendant reflexes — with corpus attestation counts where
      the reflex is a gold lemma here. Proto headwords fold to ASCII (§9:
      ʰ→h, ʷ→w), so `define '*gʷʰew-'` and `define '*gwhew-'` reach the same
      root. `nabu etym` walks the same crosswalk from the attested side.

      An entry that STATES its etymology (the Wiktionary inherited /
      derived / borrowed templates) prints an "etymon:" line under the
      headword — its ascent, each arrow labeled with its relation, climbing
      through any etymon the shelf holds as an entry of its own (--long:
      one step per line, with that entry's urn).

      The same word in its other stages: after the entries, the card
      joins the word to the dictionaries of its earlier and later stages
      (Old English cyning → Middle English king → the early modern
      glossaries), headword, dictionary, urn and gloss, each with the edge
      that joined it — an entry's own stated "inherited from", or a
      descendant list. Only those stated edges join (no spelling guess),
      only along the lect registry's line of descent, at most three
      entries per stage (--long: all). --dictionary leaves the section out.

      --lang grc|lat|ang|san|chu|sla-pro|ine-pro|gem-pro restricts to one
      language; its kin in the language registry answer after it — the
      nearest ancestor's and the descendants' dictionaries, each entry
      labelled with the language whose dictionary it is (--lang xtg,
      Transalpine Gaulish, also reads the Gaulish dictionaries); --limit
      caps the entries.

      Order (config/define_ranking.yml, each line reasoned): every match
      is ranked before any is cut — the standard dictionary of a language
      first (LSJ for Greek, Lewis & Short for Latin, Bosworth-Toller for
      Old English), common nouns before proper names, exact case and
      accent before folded spellings. When more than one entry matches,
      a grouped overview leads. Its first line counts, in words, the
      entries, dictionaries and languages. Then YOUR WORD (the headwords
      spelled as typed, case and marks aside) and each SIMILAR WORD a
      lookup rule also reached, named with its rule — the Sanskrit form
      table (arhat read as a form of arha, arhant, arh), the Sanskrit
      stem/nominative rule, the Tibetan verb table, the Latin spelling
      variants; there is no prefix or truncation matching. A rule's table
      answers for its own language only (the Sanskrit tables reach
      Sanskrit shelves, the Tibetan table Tibetan ones); the same letters
      in another language answer when typed as they are. Inside a word,
      its languages: one family's languages and a language's stages
      together. Inside a
      language, its senses: glosses equal or contained in one another
      (case, marks, punctuation and parenthesised remarks aside) are one
      row with every dictionary giving it ("every month — 3 oracc
      dictionaries"); a sense bank's division (dcs-senses) leads; each
      row names the headword it matched, with the shelf's Latin spelling
      where the headword has no Latin letters; an entry without a short
      gloss shows its opening words "(from the entry)". Four senses per
      language print, the rest counted (--long prints all). A dictionary's homographs
      print three at a time (the rest counted; --long or --dictionary
      lifts the cap), and a supplement entry (Toller's additions) prints
      under the main entry it amends.

      --dictionary SLUG keeps one dictionary (the slug its urns print —
      jastrow, lsj, bdb-full) or every dictionary of one source (the
      source slug — lexica holds LSJ and Lewis & Short); a slug no
      dictionary carries misses, and the miss line names it.

      --facet NAME=PATTERN (repeatable, each must hold) keeps only entries
      the dictionary-entry facet surface tags: JMdict's domain / usage /
      dialect / loan_source labels, WOLD's semantic_field / word_class /
      borrowed_status, TLS's concept. The pattern matches the value or its
      ref, case-insensitively; LIKE patterns pass through. Every card prints
      the entry's own facets on a "facets:" line (refs too under --long).

      --root ROOT looks up a consonantal ROOT instead of a headword — the
      entries a root-keyed shelf (Lane's Lexicon) files under it. ROOT is
      Arabic script (رحم), Buckwalter as the Quranic Arabic Corpus writes
      it (rHm, Amn, Elm) or DMG as Corpus Coranicum writes it (rḥm, ʾmn,
      ʿlm); the notation is detected (--scheme overrides). Both sides fold
      alike: vowel signs dropped, hamza seats and alif one hamza, a doubled
      final radical collapsed (rbb → رب); only on a miss do weak radicals
      w/y/hamza interchange and C1C2C1C2 reduplication collapse (zlzl → زل),
      and the header says that looser key answered. `nabu show URN --roots`
      lists a Quranic passage's tokens with the root each steps to.

      --senses (or --attest) prints, in place of each entry's body, its
      ATTESTATIONS BY SENSE: every sense the dictionary numbers (LSJ and
      Lewis & Short) with the count of the citations it makes under that
      sense, how many reach a passage the library holds, the earliest of
      those with its date, and those passages oldest first, each with its
      date — the first three with a snippet of their text, 25 listed, the
      rest counted (--long: every passage, every snippet). A dated passage
      is placed by the midpoint of its date; one dated only by its
      edition's print year shows that year but sorts with the undated. A dictionary that attaches its citations to no sense gives
      one list under the entry, and says so. Each entry closes with its
      coverage: citations made, resolved, and the rest by reason — work
      not held, reference not parsed (no work or place read from it),
      passage not in the held edition. Entries citing nothing are named
      in one line.

      --meaning WORD --lang L looks up BY MEANING: the headwords of L
      whose definition carries WORD — "which Akkadian words mean king"
      (šarru, malku), "which Greek headwords are defined as anger" (χόλος,
      μῆνις, ὀργή). What is read is each entry's short gloss and the first
      lines of its body (its leading senses), never the citation run deep
      in an article; WORD matches whole words, case and diacritics folded
      ("king" never finds "kingship"). Headwords print one line each, with
      every dictionary that carries the word, in three tiers: DEFINED AS
      (the gloss's first sense or the first numbered sense IS the word —
      ORACC's malku ‘prince’ whose sense 1 is king), AMONG THE SENSES
      (‘wrath, anger’; a verb's ‘to anger’), and MENTIONS (‘vehement
      anger’, ‘N. of a king’). The closing line names the dictionaries
      searched and how many matched: dictionaries define in their own
      language (Bailly French, PW German), so an English word is honestly
      a miss there. --lang narrows to one language's shelf, its stage
      glossaries included (akk reaches ORACC's akk-x-neoass); without it
      every dictionary is searched and each headword names its language —
      that needs the meaning index, built by the reference rebuild (or
      `bundle exec rake index:meaning`); until it is built, --lang is
      required. A word in more than 35,000 entries' leading senses ("of")
      is refused as too common. --limit caps the headwords, --long lists
      them all.

      Examples:
        nabu define μῆνις              # LSJ: wrath — with Il. 1.1 resolved
        nabu define λόγος              # the long one, whole
        nabu define μῆνις --lang grc --senses  # each sense with its held, dated passages
        nabu define virtus --lang lat  # Lewis & Short only
        nabu define אב --dictionary jastrow  # Jastrow's entries only
        nabu define aethele --lang ang # Bosworth-Toller: æðele, noble
        nabu define amsa --lang san    # Monier-Williams: aṃśa/aṃsa, RV. resolved into GRETIL
        nabu define богъ --lang chu    # Wiktionary-OCS: god, ex Proto-Slavic *bogъ
        nabu define '*bogъ'            # the reconstruction, with its reflexes (quote *)
        nabu define 経 --facet domain=Buddhism  # JMdict's Buddhist-domain senses only
        nabu define --root rHm         # Lane's رحم article (QAC Buckwalter root)
        nabu define --root ʿlm         # the same lookup from a DMG root
        nabu define --meaning king --lang akk    # šarru, malku … — words that MEAN king
        nabu define --meaning anger --lang grc   # χόλος, μῆνις, ὀργή …
        nabu define --meaning king               # every language's words for king
    HELP
    option :lang, type: :string,
                  desc: "Restrict to one dictionary language (any language on the live " \
                        "shelf — the miss message lists what is held)"
    option :limit, type: :numeric, default: Nabu::Query::Define::DEFAULT_LIMIT,
                   desc: "Maximum entries printed (homographs are separate entries)"
    option :long, type: :boolean, default: false,
                  desc: "Expand every truncated reflex list in full, grouped by language " \
                        "(compact is the default; MCP nabu_define stays bounded)"
    option :lect, type: :string, banner: "LECT-ID",
                  desc: "Restrict to shelves whose (language, source) RESOLUTION is this lect id " \
                        "or under it (P59-3; per-source overrides included — derom's la-vul " \
                        "scopes under roa, never lat); errors if the nabu-lects module is not synced"
    option :facet, type: :string, repeatable: true, banner: "NAME=PATTERN",
                   desc: "Entry facet filter — domain=medicine, usage=archaic, semantic_field=Kinship, " \
                         "concept=WORLD: matches value or ref, LIKE patterns pass through; repeatable (AND)"
    option :dictionary, type: :string, banner: "SLUG",
                        desc: "Restrict to one dictionary (its slug, e.g. jastrow, lsj — any case; common " \
                              "names like L&S or Monier-Williams resolve) or every dictionary of one " \
                              "source (its source slug, e.g. lexica)"
    option :root, type: :string, banner: "ROOT",
                  desc: "Look up a consonantal root instead of a headword — Arabic script, Buckwalter (rHm) " \
                        "or DMG (rḥm): the entries Lane files under it"
    option :scheme, type: :string, enum: %w[buckwalter dmg arabic],
                    desc: "With --root: the root's notation (default: detected from its characters)"
    option :meaning, type: :string, banner: "WORD",
                     desc: "Look up by MEANING instead of a headword: the --lang headwords whose short gloss or " \
                           "leading senses carry WORD (whole word) — defined as WORD first, then among the " \
                           "senses, then mentions; every language without --lang once the meaning index is built"
    option :senses, type: :boolean, default: false, aliases: "--attest",
                    desc: "Each entry's senses with the held passages its own citations reach: per sense the " \
                          "count of citations and of those resolved, the earliest dated passage, the passages " \
                          "oldest first, the first three with snippets (--long: all); then the coverage, the " \
                          "unresolved by reason"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    def define(*lemma_parts)
      return print_tool_json("define", lemma_parts.join(" ")) if options[:json]

      lemma = lemma_parts.join(" ").strip
      return define_by_meaning(options[:meaning], lemma: lemma) if options[:meaning]

      root = options[:root].to_s.strip
      raise Thor::Error, "define: give a lemma or --root, not both" if !root.empty? && !lemma.empty?
      raise Thor::Error, "define: --scheme needs --root" if options[:scheme] && root.empty?
      raise Thor::Error, "define: give a lemma (e.g. λόγος, virtus)" if lemma.empty? && root.empty?

      facets = facet_specs(command: "define", example: "domain=Buddhism")
      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog
      unless catalog.table_exists?(:dictionary_entries)
        raise Thor::Error, "no dictionary shelf in this catalog yet — run nabu sync lexica " \
                           "(or nabu rebuild after one)"
      end
      return define_by_root(root, catalog: catalog, config: config) unless root.empty?

      # --dictionary takes the names readers use (LSJ, L&S, Lewis & Short,
      # Monier-Williams), resolved to the slug the shelf files them under;
      # an unknown name is refused with its three nearest names.
      dictionary = define_dictionary_scope(catalog)

      # P106-3: the header answers from the dictionary_stats census when
      # one is derived (the desk-commands law); the live distinct scan
      # stays the pre-036/underived fallback, byte-identical.
      shelf_langs, shelf_count =
        if catalog.table_exists?(:dictionary_stats) && !catalog[:dictionary_stats].empty?
          [catalog[:dictionary_stats].distinct.order(:language).select_map(:language),
           catalog[:dictionary_stats].count]
        else
          [catalog[:dictionaries].distinct.order(:language).select_map(:language),
           catalog[:dictionaries].count]
        end
      # Scoped to one dictionary, the miss names that scope alone — the
      # shelf's whole language list (hundreds of codes) answers a question
      # nobody asked.
      @shelf_summary = if dictionary then "searched dictionary #{dictionary} only"
                       else
                         "the shelf holds #{shelf_count} dictionaries (#{shelf_langs.join(', ')})"
                       end
      unless facets.empty?
        @shelf_summary += "; entry facets #{facets.map { |name, pattern| "#{name}=#{pattern}" }.join(', ')}"
      end
      if options[:lang] && !Nabu::Query::DictionaryLanguage.held?(catalog, options[:lang], shelf_langs)
        # A language served by a dictionary filed under another code
        # (config/dictionary_pointers.yml) is pointed to it.
        pointer = Nabu::Query::DictionaryPointers.default.line(catalog, options[:lang])
        raise Thor::Error, "define: #{pointer}" if pointer

        raise Thor::Error, "define: --lang must name a language the shelf can answer " \
                           "(#{shelf_langs.join(', ')}; spelling variants and entry-level " \
                           "languages fold)"
      end

      fulltext = open_fulltext(config)
      @languages = Nabu::Languages.new(catalog: catalog)
      # Fetch every matching shelf, cap at render (P34-r2): with the CJK
      # shelves live a Han headword matches 6+ dictionaries, and the old
      # fetch-time cap hid the tail silently (the gate found `define 棄`
      # missing tls-words). --long lifts the cap; compact announces it.
      # Every match is ranked before any is cut (config/define_ranking.yml):
      # the overview names each dictionary holding the headword, then the
      # entries print, a dictionary's homographs capped (--long, or
      # --dictionary naming one, lifts the cap) and the rest counted.
      ranking = Nabu::Query::DefineRanking.default
      per_dictionary = options[:long] || dictionary ? nil : ranking.homograph_cap
      lookup = Nabu::Query::Define.new(catalog: catalog, fulltext: fulltext, ranking: ranking,
                                       scan_anchors: Nabu::Query::ScanAnchors.load_default(config: config))
                                  .lookup(lemma, lang: options[:lang], lect: options[:lect], facets: facets,
                                                 dictionary: dictionary, per_dictionary: per_dictionary,
                                                 limit: options[:long] ? nil : options[:limit].to_i)
      if options[:senses] && !lookup.entries.empty?
        print_define_attestations(catalog, lookup.entries)
        print_define_hidden(lookup, cap: per_dictionary)
        return
      end

      print_define_overview(lookup, catalog: catalog)
      print_define_results(lemma, lookup.entries, catalog: catalog)
      print_define_lemma_bank(lookup)
      print_define_hidden(lookup, cap: per_dictionary)
      # The stages are joined from the language asked for: a kin shelf's
      # entry above stays in the stage section with its stated relation.
      print_define_stages(catalog, lookup.entries.reject(&:kin)) unless dictionary
      # A precompiled form table absent or stale: the answer stands, and
      # the card names the whole-file read it paid for (Query::FormTables).
      lookup.hints.each { |hint| say "note: #{hint}" }
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    desc "etym LEMMA", "Walk an attested lemma to its reconstructions and cognates (architecture §12)"
    long_desc <<~HELP, wrap: false
      The comparativist's walk: from an ATTESTED lemma (богъ, guþ, deus) to
      every reconstruction whose descendants name it — the Wiktionary proto
      shelves (Proto-Slavic, Proto-Indo-European, Proto-Germanic, and
      (P17-3) Proto-Balto-Slavic, Proto-West Germanic, Proto-Italic,
      Proto-Indo-Iranian; kaikki.org extracts, CC-BY-SA + GFDL) and every
      other shelf carrying reflex edges (StarLing bases, MW comparanda —
      the miss message lists what is live) — then UP the ancestor chain, one indent
      per shelf hop (each shelf enters a walk once, so the chain is bounded
      and cycle-safe): прьстъ reaches *pьrstъ ← *pírštan ← *per- end to
      end. A loan-flagged edge labels its arrow "←(loan)", and a
      loan-flagged cognate reads "(loan)" (the P17-3 borrowed flag; rows
      not yet reparsed carry no label — honest unknown, not a claim).
      Each entry that states its own etymology also prints its "etymon:"
      ascent line (the `nabu define` line, relation-labeled arrows).

      Every cognate reflex that is a gold lemma in this catalog carries its
      attestation count (searchable via `nabu search --lemma`); the rest
      are listed honestly as "not attested here". Romanization bridges
      scripts — guþ reaches *gudą through Gothic 𐌲𐌿𐌸 — and the folding is
      the conventions §9 contract (diacritics optional).

      An unstarred lemma that names no descendant FALLS BACK to a
      reconstruction-headword lookup, so the proto form itself resolves —
      typed with its phonetic superscripts (`etym bʰewgʰ`) or in pure ASCII
      (`etym bhewgh`, the §9 fold ʰ→h/ʷ→w), root hyphen optional. A quoted
      leading asterisk looks a reconstruction up directly (`etym '*bogъ'`,
      like `define '*bogъ'`) — quote the star, zsh globs a bare `*`; the
      bare-form fallback makes it mostly unnecessary. --lang scopes the
      attested match; --limit caps the entries. The MCP sibling is nabu_etym
      (bounded); this CLI prints everything.

      A lemma with NO crosswalk path at all falls back once more (P24-2) —
      to the same lookup `nabu define` runs: a prose etymological article
      (Vasmer's Russian dictionary carries no reflex edges) still answers,
      rendered in the define format under an honest "no reconstruction
      path in the crosswalk" header. A genuine total miss enumerates the
      crosswalk's live shelves, derived from the catalog.

      Examples:
        nabu etym богъ --lang chu     # Zographensis god → *bogъ → *bʰeh₂g-
        nabu etym guþ --lang got      # Gothic → *gudą → *ǵʰutós
        nabu etym bhewgh              # bare ASCII proto form → *bʰewgʰ-
        nabu etym '*kaisaraz'         # direct lookup (quoted — zsh globs *)
    HELP
    option :lang, type: :string, banner: "chu|orv|got|grc|lat|…",
                  desc: "Scope the attested-lemma match to one language"
    option :limit, type: :numeric, default: Nabu::Query::Etym::DEFAULT_LIMIT,
                   desc: "Maximum reconstruction entries printed"
    option :long, type: :boolean, default: false,
                  desc: "Expand every truncated cognate list in full, grouped by language " \
                        "(compact is the default; MCP nabu_etym stays bounded)"
    option :descent, type: :boolean, default: false,
                     desc: "Also print the line of descent as a tree (the Descent screen's drawing)"
    option :entry, type: :string, banner: "URN",
                   desc: "Draw the line of descent from this entry (implies --descent)"
    option :expand, type: :string, banner: "NODE",
                    desc: "Open one node's further descendants in the line of descent (a node id; " \
                          "implies --descent)"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    def etym(*lemma_parts)
      return print_tool_json("etym", lemma_parts.join(" ")) if options[:json]

      lemma = lemma_parts.join(" ").strip
      raise Thor::Error, "etym: give a lemma (e.g. богъ, guþ) or *reconstruction" if lemma.empty?

      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog
      unless catalog.table_exists?(:dictionary_reflexes)
        raise Thor::Error, "no reconstruction shelf in this catalog yet — run " \
                           "nabu sync wiktionary-recon (or nabu rebuild after one)"
      end

      fulltext = open_fulltext(config)
      @languages = Nabu::Languages.new(catalog: catalog)
      @lects = Nabu::Lects.load_default(config: config)
      query = Nabu::Query::Etym.new(catalog: catalog, fulltext: fulltext)
      results = query.run(lemma, lang: options[:lang], limit: options[:limit].to_i)
      if results.empty?
        # P24-2 coordination (owner incident 2026-07-16: define found the
        # Vasmer сигать article, etym missed flat): on a crosswalk miss,
        # fall back to the SAME Query::Define lookup the define command
        # runs — one execution path, rendered in the define house format.
        # Fallback fires ONLY on a miss: etym's primary contract stays the
        # walk, hits are never mixed.
        entries = Nabu::Query::Define.new(catalog: catalog, fulltext: fulltext,
                                          scan_anchors: Nabu::Query::ScanAnchors.load_default(config: config))
                                     .run(lemma, lang: options[:lang], limit: options[:limit].to_i)
        # The crosswalk's languages are named only on a total miss; reading
        # them walks every reflex row, so a shelf answer does not.
        print_etym_fallback(lemma, entries, shelves: entries.empty? ? query.crosswalk_shelves : [])
      else
        print_etym_results(results)
        print_etym_descent(catalog, fulltext, results) if options[:descent] || options[:entry] || options[:expand]
      end
    ensure
      catalog&.disconnect
      fulltext&.disconnect
    end

    desc "lemma FORM", "A lemma's attestation profile: first/last century, the gold/silver curve, sources"
    long_desc <<~HELP, wrap: false
      Reads the precompiled lemma rollup (built at rebuild and by
      `rake builders:refresh`, refreshed per source after every sync) — never
      the passages themselves, so the card is instant at any corpus size.

      - FIRST / LAST attested century, each with its date basis: "artifact"
        (the object/witness date the source asserts), "composition"
        (the work's date or attributed era) or "lifetime" (the author's
        life span). A document's century is the MIDPOINT of its
        date envelope (300–30 BCE buckets as 2nd c. BCE).
      - The per-century curve, gold (verified annotation) and silver
        (automatic lemmatization) kept apart: attestations / documents per
        century, then one sparkline row per grade on a shared scale.
        Undated attestations close the table.
      - PER MILLION: beside each century's counts, the attestations per
        million lemmatized words of the same language, century and grade
        (gold, silver, and both together), with the denominator itself —
        so a bigger holding never reads as a commoner word. Then the same
        by language STAGE (the attesting document's lect stage, grc:koi,
        lat:cla…; unstaged = none resolved). A word is one lemma
        attestation, the numerator's own grain: one distinct lemma in one
        passage. The footer states the share of words in dated documents.
        The denominators are precompiled with the rollup.
      - The top sources, and the dictionary shelves carrying the form.

      An attestation is one passage attesting the lemma (the lemma-index
      grain). FORM folds like `search --lemma`; --lang scopes to one
      language (every stored spelling of the code).

      --earliest N prints, after the span line, the N earliest attesting
      PASSAGES themselves — oldest first, each document in the century the
      card gives it, then by its dated row — each with its date and the
      date's basis (composition, author's lifetime, artifact, edition's
      print year, silver estimate…) and a
      caution where the reading rests on automatic (silver) lemmatization.
      Attestations in undated documents sort last and are counted. The
      same order as `search --lemma FORM --sort date`.

      FROM A FORM TO ITS LEMMA. A word that is no lemma but an inflected
      form (tulit) is answered with the lemma(s) it is a form of — each with
      the passages whose lemma rows carry that spelling, the lemma's own
      attestations in the language (gold / silver) and its top sources —
      and the command to open the lemma's card. Read from the lemma index's
      precompiled form lookup (and, for Sanskrit, Ancient Greek, Old Norse
      and Old Irish, the published nabu-data form–lemma tables with their
      part of speech); an ambiguous form lists every lemma, and lemmatizer
      noise is set aside by rule and named in a note. Under --lang, a lemma some source verified (gold) comes
      before one only a lemmatizer proposed (silver), then the most
      passages spelled so, taken in the lemma's share of the language (the
      spelling counts are kept across every language); with no --lang the
      lemmas are grouped under the language attesting each. A word that IS a lemma but whose spelling also belongs to
      other lemmas gets one "also a form of" line under its card. On a box
      whose index predates the form lookup the answer names
      `bundle exec rake index:lemma_form_index`, never a scan.

        nabu lemma hostis --lang lat
        nabu lemma tulit --lang lat
        nabu lemma λόγος --lang grc
        nabu lemma λόγος --lang grc --earliest 5
    HELP
    option :lang, type: :string, aliases: ["--language"], banner: "CODE",
                  desc: "Scope to one language (lat, grc…; --language is an alias)"
    option :earliest, type: :numeric, banner: "N",
                      desc: "Print the N earliest attesting passages (date and basis on each) instead of the curve"
    option :json, type: :boolean, default: false, desc: Nabu::CLI::ToolJson::OPTION_HELP
    option :save, type: :string, banner: "NAME",
                  desc: "Save the result set as NAME (query, filters, library state, total, addresses): nabu rerun NAME"
    def lemma(form)
      return print_tool_json("lemma", form) if options[:json]

      earliest = options[:earliest]&.to_i
      raise Thor::Error, "lemma: --earliest takes a positive count" if earliest && !earliest.positive?

      config = Nabu::Config.load
      catalog = open_catalog(config)
      raise Thor::Error, "lemma: no catalog — run nabu sync or nabu rebuild" if catalog.nil?

      result = Nabu::Query::LemmaProfile.new(catalog: catalog).run(form, language: options[:lang])
      return print_lemma_form_of(result, config: config, catalog: catalog) if result.status == :unattested

      unless earliest
        print_lemma_profile(result)
        return print_also_form_of(result, config: config, catalog: catalog)
      end

      print_lemma_earliest(result, config: config, catalog: catalog, limit: earliest)
    ensure
      catalog&.disconnect
    end

    SPARK_LEVELS = %w[▁ ▂ ▃ ▄ ▅ ▆ ▇ █].freeze

    RATE_HEADER = "per million gold · silver · all"
    WORDS_HEADER = "words gold / silver"

    ROLLUP_REFRESH_HINT = "run `bundle exec rake builders:refresh` (or the next nabu rebuild)"

    ROLLUP_MIGRATION_HINT = "this catalog predates the lemma rollups (migration 038) — " \
                            "the next nabu rebuild builds them"

    # Held citations `define` shows under each sense (--long shows all).
    # const: a compact-display cap (three addresses read at a glance), not a census
    SENSE_CITATIONS_SHOWN = 3

    no_commands do
      # The --dictionary filter as the slug the shelf files it under (nil
      # when not given); an unknown name is a refusal naming its nearest.
      def define_dictionary_scope(catalog)
        name = options[:dictionary].to_s.strip
        return nil if name.empty?

        Nabu::Query::ShelfNames.new(catalog: catalog).scope_slug!(name)
      rescue Nabu::ValidationError => e
        raise Thor::Error, "define: #{e.message}"
      end

      # The honest hints of the absent/unbuilt rollup (the desk law: a hint,
      # never a scan).
      def rollup_status_error(command, status)
        case status
        when :absent then raise Thor::Error, "#{command}: #{ROLLUP_MIGRATION_HINT}"
        when :unbuilt then raise Thor::Error, "#{command}: the rollup is not built yet — #{ROLLUP_REFRESH_HINT}"
        end
      end

      def print_lemma_profile(result)
        rollup_status_error("lemma", result.status)
        scope = result.language ? " [#{result.language}]" : ""
        if result.status == :unattested
          say "lemma #{result.form}#{scope}: not attested in the lemma rollup (gold or silver)"
          print_lemma_dictionary(result.dictionary)
          return say("lemma: 0 attestations (#{format_duration(result.seconds)})")
        end

        say "lemma #{result.form}#{scope_label(result)} — #{lemma_span(result)}"
        print_lemma_curve(result.curve)
        print_lemma_rates(result)
        print_lemma_sources(result.sources)
        print_lemma_dictionary(result.dictionary)
        total = result.curve.sum { |point| point.gold[:occurrences] + point.silver[:occurrences] }
        say "lemma: #{commafy(total)} attestations · " \
            "#{dated_centuries(result.curve.count(&:century))} " \
            "(#{format_duration(result.seconds)})"
      end

      def dated_centuries(count) = "#{count} dated #{count == 1 ? 'century' : 'centuries'}"

      # The typed word is no lemma of the rollup: ask the precompiled form
      # index which lemma(s) it is a form of (Query::FormOf). A miss there
      # too keeps the old line and says so; an unbuilt index is a hint.
      def print_lemma_form_of(result, config:, catalog:)
        fulltext = open_fulltext(config)
        found = if fulltext
                  Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext,
                                          form_tables: Nabu::Query::FormTables.load_default(config: config))
                                     .run(result.form, language: result.language)
                end
        return print_lemma_profile(result) if found.nil?
        return print_form_of_miss(result, found) unless found.found?

        scope = result.language ? " [#{result.language}]" : ""
        say "lemma #{result.form}#{scope}: not a lemma — #{result.form} is a form of:"
        print_form_of_candidates(found, catalog: catalog)
        found.notes.each { |note| say "  note: #{note}" }
        first = found.lemmas.first
        say "  the lemma's card: nabu lemma #{first}#{" --lang #{result.language}" if result.language}"
        say "lemma: #{found.lemmas.size} #{found.lemmas.size == 1 ? 'lemma' : 'lemmas'} " \
            "(#{format_duration(result.seconds + found.seconds)})"
      ensure
        fulltext&.disconnect
      end

      # The typed word IS a lemma; when the same spelling is also a form of
      # other lemmas (an ambiguous form, or an automatic lemmatizer filing
      # a form under itself), name them. Silent without the form index.
      def print_also_form_of(result, config:, catalog:)
        fulltext = open_fulltext(config) or return
        return unless Nabu::Query::LemmaFormIndex.present?(fulltext)

        found = Nabu::Query::FormOf.new(catalog: catalog, fulltext: fulltext).run(result.form,
                                                                                  language: result.language)
        others = found.others
        return if others.empty?

        listing = if result.language
                    found.listing(others)
                  else
                    names = Nabu::Languages.new(catalog: catalog)
                    groups = found.by_language(others)
                    groups.map { |code, group| "#{form_of_language(names, code)}: #{found.listing(group)}" }.join("; ")
                  end
        say "  spelled #{result.form}, also a form of: #{listing} — nabu lemma #{others.first.lemma}" \
            "#{" --lang #{result.language}" if result.language}"
      ensure
        fulltext&.disconnect
      end

      def print_form_of_miss(result, found)
        print_lemma_profile(result)
        say "  no lemma in the lemma index carries the spelling #{result.form} either" if found.status == :not_held
        found.notes.each { |note| say "  note: #{note}" }
      end

      def print_form_of_candidates(found, catalog: nil)
        width = found.lemmas.map(&:length).max
        if found.language
          found.candidates.each do |candidate|
            say "  #{candidate.lemma.ljust(width)}  #{form_of_line(candidate, found)}"
          end
        else
          # No language given: the lemmas under the language attesting each.
          names = Nabu::Languages.new(catalog: catalog)
          found.by_language.each do |code, group|
            say "  #{form_of_language(names, code)}:"
            group.each { |candidate| say "    #{candidate.lemma.ljust(width)}  #{form_of_line(candidate, found)}" }
          end
        end
        found.published.each do |row|
          say "  #{row.lemma.ljust(width)}  #{row.pos || 'pos not given'} · #{commafy(row.count)} " \
              "in the published table #{row.table}"
        end
        return if found.candidates.empty?

        counted = found.counted_in ? "in #{found.counted_in} only" : "in every language"
        say "  source: the lemma index of the lemmatized texts — \"passages spelled\" counts the spelling under " \
            "that lemma #{counted}; attestations are the lemma's own (gold = verified annotation, " \
            "silver = automatic)"
      end

      # "Latin (lat)", or the bare code when the library holds no name for it.
      def form_of_language(names, code)
        return "not in the lemma rollup" if code.empty?

        name = names.name(code)
        name ? "#{name} (#{code})" : code
      end

      def form_of_line(candidate, found)
        spelled = "#{commafy(candidate.passages)} #{candidate.passages == 1 ? 'passage' : 'passages'} " \
                  "spelled #{found.form}"
        total = candidate.gold + candidate.silver
        return "#{spelled} · the lemma has no attestation in the rollup" if total.zero?

        grades = [("#{commafy(candidate.gold)} gold" if candidate.gold.positive?),
                  ("#{commafy(candidate.silver)} silver" if candidate.silver.positive?)].compact.join(" · ")
        "#{spelled} · the lemma: #{commafy(total)} #{total == 1 ? 'attestation' : 'attestations'} " \
          "[#{candidate.languages.sort.join(', ')}] (#{grades}) · from #{candidate.sources.join(', ')}"
      end

      # `lemma FORM --earliest N`: the card's span line, then the N earliest
      # attesting passages (LemmaSearch sort: :date — the curve's own
      # century buckets), each with its date and basis; the undated count
      # and the silver caution close it.
      def print_lemma_earliest(result, config:, catalog:, limit:)
        rollup_status_error("lemma", result.status)
        if result.status == :unattested
          return say "lemma #{result.form}#{" [#{result.language}]" if result.language}: not attested in " \
                     "the lemma rollup (gold or silver)"
        end

        say "lemma #{result.form}#{scope_label(result)} — #{lemma_span(result)}"
        fulltext = open_fulltext(config)
        unless fulltext&.table_exists?(Nabu::Store::Indexer::LEMMA_TABLE)
          raise Thor::Error, "lemma: --earliest reads the lemma index — none here (run nabu sync or nabu rebuild)"
        end

        searcher = Nabu::Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext)
        hits = searcher.run(result.form, lang: earliest_language(result), limit: limit, sort: :date)
        say "  earliest #{hits.size} attesting #{hits.size == 1 ? 'passage' : 'passages'}, oldest first:"
        hits.each do |hit|
          tier = hit.tier == "gold" ? "" : " [#{hit.tier}]"
          say "  #{hit.urn}#{" [#{hit.language}]" if hit.language}#{tier}  #{earliest_date(hit.date)}  " \
              "#{hit.lemma} → #{hit.surface_forms}"
          say "    #{display_snippet(Nabu::Query::LemmaSnippet.render(hit.text, hit.surface_forms), hit.language)}"
        end
        print_earliest_footer(hits, searcher.undated_count)
      ensure
        fulltext&.disconnect
      end

      # The language the earliest passages keep to: the asked one, else —
      # when the typed script decided the card (Query::LemmaKeyScope: a
      # Tibetan-script lemma is a Tibetan word) and the card holds one
      # language — that language, so the passages match the card.
      def earliest_language(result)
        return result.language if result.language
        return nil unless Nabu::Query::LemmaKeyScope.languages(result.form)

        result.languages.first if result.languages.one?
      end

      def earliest_date(date)
        return "undated" if date.nil? || !date.dated?

        "#{date.span || Nabu::Timeline.century_label(date.century)} (#{Nabu::Query::DateBasis.label(date.date_class)})"
      end

      def print_earliest_footer(hits, undated)
        if undated.to_i.positive?
          say "  #{commafy(undated)} attesting #{undated == 1 ? 'passage sits' : 'passages sit'} in undated " \
              "documents and #{undated == 1 ? 'sorts' : 'sort'} after every dated one"
        end
        silver = hits.count { |hit| hit.tier == "silver" }
        return if silver.zero?

        say "  caution: #{silver} of #{hits.size} rest on automatic (silver) lemmatization — check the reading " \
            "before citing one as an early attestation (`search --lemma … --sort date --gold-only` keeps " \
            "verified annotation only)"
      end

      def scope_label(result)
        result.language ? " [#{result.language}]" : " [#{result.languages.join(', ')}]"
      end

      def lemma_span(result)
        return "no dated attestation (every attestation is undated)" unless result.first

        words = ->(point) { point.bases.map { |basis| Nabu::Query::DateBasis.label(basis) }.join(", ") }
        edge = ->(point) { "#{point.label}#{" (#{words.call(point)})" if point.bases.any?}" }
        return "attested in #{edge.call(result.first)} only" if result.first.century == result.last.century

        "first attested #{edge.call(result.first)} · last #{edge.call(result.last)}"
      end

      def print_lemma_curve(curve)
        width = (curve.map { |point| point.label.length } + [7]).max
        unit = count_label(curve)
        say "  #{'century'.ljust(width)}  #{"gold #{unit}/docs".rjust(16)}  #{"silver #{unit}/docs".rjust(16)}" \
            "#{rate_header(curve)}"
        curve.each do |point|
          say "  #{point.label.ljust(width)}  #{grade_cell(point.gold, point.unit).rjust(16)}  " \
              "#{grade_cell(point.silver, point.unit).rjust(16)}#{rate_cells(point)}"
        end
        dated = curve.reject { |point| point.century.nil? }
        return if dated.empty?

        peak = dated.flat_map { |point| [count_of(point.gold, point.unit), count_of(point.silver, point.unit)] }.max
        %i[gold silver].each do |grade|
          next if dated.all? { |point| point.public_send(grade)[:occurrences].zero? }

          say "  #{grade.to_s.ljust(6)} #{sparkline(dated, grade, peak)}  " \
              "(#{dated.first.label} → #{dated.last.label}, one cell per century)"
        end
      end

      def grade_cell(tally, unit)
        count = count_of(tally, unit)
        count.zero? ? "—" : "#{commafy(count)} / #{commafy(tally[:documents])}"
      end

      # The count a row shows: the running words (tokens) when the card's
      # unit is tokens, else the passage attestations — always the
      # numerator its rate divides.
      def count_of(tally, unit)
        unit == :tokens ? tally[:tokens].to_i : tally[:occurrences]
      end

      def count_label(points)
        points.first&.unit == :tokens ? "tok" : "att"
      end

      # -- relative frequency (per million lemmatized words) ----------------

      # The rate columns ride only when the denominators are built (a row
      # without +words+ prints the counts alone; the footer says why).
      def rate_header(rows)
        return "" if rows.empty? || rows.first.words.nil?

        "  #{RATE_HEADER.rjust(36)}  #{WORDS_HEADER.rjust(24)}"
      end

      def rate_cells(row)
        return "" if row.words.nil?

        rates = %i[gold silver all].map { |grade| rate_cell(row.per_million(grade)) }.join(" · ")
        "  #{rates.rjust(36)}  #{"#{commafy(row.words[:gold])} / #{commafy(row.words[:silver])}".rjust(24)}"
      end

      def rate_cell(rate)
        return "—" if rate.nil?

        whole, tenth = format("%.1f", rate).split(".")
        "#{commafy(whole.to_i)}.#{tenth}"
      end

      # The per-stage view and the basis of every rate: what a word is,
      # what the denominator covers, which words are dated.
      def print_lemma_rates(result)
        case result.denominators
        when :absent
          return say("  per million: this catalog predates the denominators (migration 067) — " \
                     "the next nabu rebuild or `bundle exec rake builders:refresh` derives them")
        when :unbuilt
          return say("  per million: the denominators are not built yet — #{ROLLUP_REFRESH_HINT}")
        end

        print_lemma_stages(result.stages)
        say "  #{rate_basis_line(result)}"
        say "  dated = the document's date envelope, bucketed at its midpoint; #{dated_share_line(result)} " \
            "of the lemmatized words sit in dated documents — the rest form the undated row."
      end

      # What the rate counts, in the card's unit (Query::LemmaProfile::Rate).
      def rate_basis_line(result)
        scope = result.language ? [result.language] : result.languages
        cell = "the same language#{'s' if scope.size > 1} (#{scope.join(', ')}), century or stage and grade, " \
               "every source"
        if result.unit == :tokens
          return "per million = the lemma's tokens ÷ the running words × 1,000,000, the running words being " \
                 "every lemmatized token of #{cell}: every token counts, a lemma repeated inside a passage " \
                 "each time; punctuation is not a word."
        end

        "per million = passage attestations ÷ lemmatized words × 1,000,000, the words counted in #{cell}. " \
          "A word here is one lemma attestation: one distinct lemma in one passage (a lemma repeated inside " \
          "a passage counts once, on both sides of the ratio) — the token counts arrive with the next full " \
          "rebuild of the lemma index and the lemma rollups after it."
      end

      def dated_share_line(result)
        shares = %i[gold silver].filter_map do |grade|
          share = result.dated_share(grade)
          "#{format('%.1f', share * 100)}% #{grade}" if share
        end
        shares.empty? ? "none" : shares.join(" · ")
      end

      def print_lemma_stages(stages)
        return if stages.empty?

        width = (stages.map { |point| point.label.length } + [5]).max
        say "  by stage (the attesting document's lect stage; unstaged = no stage resolved):"
        unit = count_label(stages)
        say "  #{'stage'.ljust(width)}  #{"gold #{unit}".rjust(10)}  #{"silver #{unit}".rjust(10)}" \
            "#{rate_header(stages)}"
        stages.each do |point|
          counts = [point.gold, point.silver].map do |tally|
            count = count_of(tally, point.unit)
            count.zero? ? "—" : commafy(count)
          end
          say "  #{point.label.ljust(width)}  #{counts[0].rjust(10)}  #{counts[1].rjust(10)}#{rate_cells(point)}"
        end
      end

      # One cell per century across the contiguous dated span (no century
      # 0 — the signed index skips it), on a scale shared by both grades so
      # the rows compare; "·" = no attestation that century.
      def sparkline(dated, grade, peak)
        by_century = dated.to_h { |point| [point.century, count_of(point.public_send(grade), point.unit)] }
        (dated.first.century..dated.last.century).reject(&:zero?).map do |century|
          count = by_century.fetch(century, 0)
          next "·" if count.zero?

          SPARK_LEVELS[((count.to_f / peak) * (SPARK_LEVELS.size - 1)).round]
        end.join
      end

      def print_lemma_sources(sources)
        return if sources.empty?

        cells = sources.map do |share|
          grades = []
          grades << "#{commafy(share.gold)} gold" if share.gold.positive?
          grades << "#{commafy(share.silver)} silver" if share.silver.positive?
          "#{share.slug} #{grades.join(' + ')}"
        end
        say "  top sources: #{cells.join(' · ')}"
      end

      def print_lemma_dictionary(links)
        return if links.empty?

        say "  dictionaries (nabu define for the full entry):"
        links.each do |link|
          gloss = link.gloss ? " — #{truncate_line(link.gloss, 70)}" : ""
          say "    #{link.slug}: #{link.headword}#{gloss}  #{link.urn}"
          say "      (#{link.note})" if link.note
        end
      end

      # -- align (P11-3) ----------------------------------------------------

      # Render the cross-source alignment: the ref + work header with an
      # honest attestation count, then one block per witness in registry
      # order — title, language, license label, and the sentences (urn line,
      # text line), a multi-verse sentence labeled with its full span.
      # `align --renderings LEMMA` (Query::AlignRenderings): the whole work,
      # no REF; its printed answer is the one `export align --renderings`
      # prints beside its files.
      def align_renderings(ref)
        raise Thor::Error, "align: --renderings reads the whole work: give no REF" unless ref.empty?
        raise Thor::Error, "align: --collate does not combine with --renderings" if options[:collate]

        config = Nabu::Config.load
        catalog = open_catalog(config)
        fulltext = open_fulltext(config)
        raise Thor::Error, "no corpus — run nabu sync or nabu rebuild" unless catalog && fulltext

        registry = Nabu::AlignmentRegistry.load(config.alignments_path)
        limit = options[:long] ? Nabu::Query::AlignRenderings::LONG_SHOWN : Nabu::Query::AlignRenderings::SHOWN
        result = Nabu::Query::AlignRenderings.new(catalog: catalog, fulltext: fulltext, registry: registry)
                                             .run(options[:renderings], work: options[:work], base: options[:base],
                                                                        witnesses: options[:witness].to_s.split(","),
                                                                        limit: limit)
        languages = Nabu::Languages.new(catalog: catalog)
        Nabu::Query::AlignRenderings.lines(result, long: options[:long], name: lambda { |code|
          code && languages.name(code)
        })
                                    .each { |line| say line }
      rescue Nabu::Query::AlignRenderings::Error, Nabu::ValidationError => e
        raise Thor::Error, "align: #{e.message}"
      ensure
        catalog&.disconnect
        fulltext&.disconnect
      end

      # A single ref: the header count, then — compact — the witnesses with
      # nothing at this ref folded into the range view's summary line (the
      # 189-manuscript nt hub is mostly absent at any verse); --long lists
      # every witness in full, misses and all.
      def print_align(result, long: false)
        return print_align_range(result, long: long) if result.is_a?(Nabu::Query::Align::RangeResult)

        attesting = result.witnesses.count { |witness| witness.status == :ok }
        say "#{result.ref} — #{result.title}"
        say "  #{attesting} of #{result.witnesses.size} witnesses attest this ref"
        shown = result.witnesses
        unless long
          group = Nabu::Query::Align::RefGroup.new(ref: result.ref, witnesses: shown)
          (present,), absent = Nabu::Query::Align.lift_absent_witnesses([group])
          say "  #{absent_range_summary(absent, scope: 'at this ref')}" unless absent.empty?
          shown = present.witnesses
        end
        shown.each { |witness| print_align_witness(witness, result.ref) }
      end

      # A range/chapter query (P11-8): the query header, a one-line witness
      # legend (title/lang/license shown ONCE, not repeated per ref), then one
      # compact block per ref in document order — ref line, then one line per
      # witness (its text, or an honest not-attested/not-synced dash).
      def print_align_range(result, long: false)
        say "#{result.query} — #{result.title}"
        say "  #{result.total} refs; witnesses: #{align_range_legend(result).join('; ')}"
        say "  #{absent_range_summary(result.absent, long: long)}" unless result.absent.empty?
        if result.truncated
          say "  showing first #{result.groups.size} of #{result.total} refs " \
              "(cap #{Nabu::Query::Align::MAX_REFS}) — narrow the range, or pass --long to render all"
        end
        result.groups.each { |group| print_align_range_group(group) }
      end

      # P11-9: witnesses absent from every rendered ref are summarized here once
      # (grouped by reason) rather than dashed on every ref line — the owner's
      # readability fix. Partially-attested witnesses stay in the per-ref blocks.
      # +scope+ names the slice ("in this range"; the single-verse fold passes
      # "at this ref").
      # Unless +long+, each reason names at most Query::Align::ABSENT_NAMED
      # witnesses and counts the rest; a capped line says how to see them all.
      def absent_range_summary(absent, scope: "in this range", long: false)
        by_reason = absent.group_by(&:reason)
        parts = []
        if (rows = by_reason[:not_attested])
          parts << "not attested #{scope}#{absent_named(rows, long)}"
        end
        if (rows = by_reason[:not_synced])
          parts << "not synced#{absent_named(rows, long)}"
        end
        capped = !long && by_reason.values.any? { |rows| rows.size > Nabu::Query::Align::ABSENT_NAMED }
        "#{parts.join('; ')}#{' — pass --long to name every witness' if capped}"
      end

      def absent_named(rows, long)
        cap = Nabu::Query::Align::ABSENT_NAMED
        labels = rows.map(&:label)
        return ": #{labels.join(', ')}" if long || labels.size <= cap

        " (#{labels.size}): #{labels.first(cap).join(', ')} and #{labels.size - cap} more"
      end

      # One legend entry per witness (registry order): its language + license
      # from the richest view across the shown refs, or "not synced" when the
      # witness holds no data anywhere in the range.
      def align_range_legend(result)
        result.groups.first.witnesses.map(&:label).map do |label|
          views = result.groups.map { |group| group.witnesses.find { |witness| witness.label == label } }
          synced = views.find { |witness| witness.status != :not_synced }
          if synced
            "#{label} [#{synced.language}] license: #{synced.license_class}#{align_numbering_note(synced)}"
          else
            "#{label} not synced"
          end
        end
      end

      def print_align_range_group(group)
        say ""
        say group.ref
        group.witnesses.each { |witness| print_align_range_witness(witness, group.ref) }
      end

      def print_align_range_witness(witness, ref)
        case witness.status
        when :not_synced then say "    #{witness.label} — not synced"
        when :no_match   then say "    #{witness.label} — not attested"
        else
          witness.sentences.each do |sentence|
            say "    #{witness.label}  #{display_text(sentence.text, witness.language)}" \
                "#{align_native_note(witness, sentence)}#{align_span_note(sentence, ref)}"
          end
        end
      end

      def print_align_witness(witness, ref)
        say ""
        if witness.status == :not_synced
          # A nil urn = a multi-book witness whose map lacks this ref's book;
          # naming an unrelated book's urn would mislead — phrase neutrally.
          detail = if witness.document_urn
                     "#{witness.document_urn} is registered but not in the catalog"
                   else
                     "its registered documents are not in the catalog"
                   end
          say "#{witness.label} — not synced (#{detail})"
          return
        end

        # A multi-document witness misses without a book to name — no title.
        say "#{witness.label}#{" — #{witness.title}" if witness.title} [#{witness.language}]   " \
            "license: #{witness.license_class}#{align_numbering_note(witness)}"
        return say "  not attested (this witness lacks #{ref})" if witness.status == :no_match

        witness.sentences.each do |sentence|
          say "  #{sentence.urn}#{align_native_note(witness, sentence)}#{align_span_note(sentence, ref)}"
          say "    #{display_text(sentence.text, witness.language)}"
        end
      end

      # "  · Hebrew (Masoretic) numbering" — flags a witness whose psalter is
      # numbered in a different system than the work vocabulary (P13-5), so the
      # reader knows its refs were remapped to align.
      def align_numbering_note(witness)
        witness.numbering ? "   · #{witness.numbering} numbering" : ""
      end

      # "  [Hebrew (Masoretic): PSA 23.1]" — the witness's OWN ref for this
      # sentence, shown only when its numbering diverges from the queried ref.
      def align_native_note(witness, sentence)
        return "" unless sentence.native_ref

        "  [#{witness.numbering}: #{sentence.native_ref}]"
      end

      # "  [covers MARK 2.3, MARK 2.4]" — only when the sentence spans beyond
      # the queried ref (sentence≠verse, stated honestly).
      def align_span_note(sentence, ref)
        return "" if sentence.refs == [ref]

        "  [covers #{sentence.refs.join(', ')}]"
      end

      # -- align --collate (P15-4) ------------------------------------------------

      # The collation apparatus (intertext-design §2): the query/work header,
      # then one block per ref — each (language, script) cell as a base reading
      # plus the per-witness divergences, uncollated cross-script/sole witnesses
      # rendered undiffed and honestly, and any missing witnesses named once.
      def print_collation(result, long:, orthography: false)
        say "#{result.query} — #{result.title} · collation"
        if result.truncated
          say "  showing first #{result.refs.size} of #{result.total} refs " \
              "(cap #{Nabu::Query::Align::MAX_REFS}) — narrow the range, or pass --long to render all"
        end
        result.refs.each do |ref_collation|
          say ""
          say ref_collation.ref if result.refs.size > 1
          print_collation_ref(ref_collation, long: long, orthography: orthography)
        end
        return if orthography || long || !collation_hides_spellings?(result)

        say ""
        say "  spelling-only differences (accents, case, final sigma, punctuation…) are hidden — " \
            "--orthography lists them"
      end

      def collation_hides_spellings?(result)
        result.refs.any? do |ref_collation|
          ref_collation.cells.any? { |cell| cell.readings.any? { |reading| reading.orthography.any? } }
        end
      end

      def print_collation_ref(ref_collation, long:, orthography:)
        say "  no witness attests this ref" if ref_collation.cells.empty? && ref_collation.asides.empty?
        ref_collation.cells.each { |cell| print_collation_cell(cell, long: long, orthography: orthography) }
        ref_collation.asides.each { |aside| print_collation_aside(aside) }
        print_collation_missing(ref_collation.missing)
      end

      # One collated cell: the header (with how its words were compared), the
      # base line in full, then each other witness — its full tokens under
      # --long, "(agrees with base)" when it has no real difference, else its
      # apparatus of differences (agreements elided) and their count; under
      # --orthography the spelling-only differences follow, uncounted.
      def print_collation_cell(cell, long:, orthography:)
        base = cell.readings.find(&:is_base)
        comparison = if cell.comparison == :verbatim
                       "compared verbatim (case-significant transcription)"
                     else
                       "compared after the search fold"
                     end
        say "  [#{cell.language}/#{cell.script}] #{cell.readings.size} witnesses, base #{cell.base_label} " \
            "· #{comparison}"
        say "    = #{base.label}  #{display_text(base.tokens.join(' '), cell.language)}"
        cell.readings.reject(&:is_base).each do |reading|
          body = collation_reading_body(reading, long: long, language: cell.language, orthography: orthography)
          say "      #{reading.label}  #{body}"
        end
      end

      def collation_reading_body(reading, long:, language:, orthography:)
        return display_text(reading.tokens.join(" "), language) if long

        marks = reading.edits.map { |edit| format_collation_edit(edit, language) }
        marks = ["(agrees with base)"] if marks.empty?
        marks += reading.orthography.map { |edit| format_collation_edit(edit, language) } if orthography
        body = marks.join("; ")
        count = reading.edits.size
        count.zero? ? body : "#{body}  [#{count} variant#{'s' unless count == 1}]"
      end

      # Apparatus marks: a substitution as "base → variant", an omission as
      # "om. base" (the witness lacks it), an insertion as "add. variant", a
      # transposition as "transp. variant (after word)", a spelling-only
      # difference as "orth. base ≈ variant". Every token is as written.
      def format_collation_edit(edit, language)
        base = display_text(edit.base.join(" "), language)
        witness = display_text(edit.witness.join(" "), language)
        case edit.op
        when :sub then "#{base} → #{witness}"
        when :del then "om. #{base}"
        when :ins then "add. #{witness}"
        when :move
          "transp. #{witness} (#{edit.after ? "after #{display_text(edit.after, language)}" : 'at the start'})"
        when :orth then "orth. #{base} ≈ #{witness}"
        end
      end

      # An uncollated witness: rendered undiffed, its reason stated plainly —
      # cross-script (the fold cannot bridge the transcription systems) or the
      # sole witness of its language here.
      def print_collation_aside(aside)
        reason = if aside.reason == :cross_script
                   "not collated — different transcription system, the fold cannot bridge it"
                 else
                   "not collated — sole witness of its language here"
                 end
        say "  [#{aside.language}/#{aside.script}] #{aside.label}  license: #{aside.license_class}  (#{reason})"
        say "    #{display_text(aside.text, aside.language)}"
      end

      def print_collation_missing(missing)
        no_match = missing.select { |witness| witness.status == :no_match }.map(&:label)
        not_synced = missing.select { |witness| witness.status == :not_synced }.map(&:label)
        withheld = missing.select { |witness| witness.status == :withheld }.map(&:label)
        say "  not attested here: #{no_match.join(', ')}" unless no_match.empty?
        say "  not synced: #{not_synced.join(', ')}" unless not_synced.empty?
        say "  license-withheld: #{withheld.join(', ')}" unless withheld.empty?
      end

      # The overview before the bodies (Query::DefineGroups — the same
      # groups the define tool's record and the Dictionary screen carry):
      # the count line in plain words, then your word and each similar
      # word by name with the rule that reached it; inside a word its
      # languages, inside a language its senses — rows that say the same
      # thing merged, each with the headword it matched and the
      # dictionaries giving it. SENSES_SHOWN senses per language unless
      # --long. Printed when the lookup matched more than one entry; a
      # single entry needs no overview.
      def print_define_overview(lookup, catalog:)
        return if lookup.total < 2

        labels = Nabu::Query::RecordLabels.new(catalog: catalog, lects: Nabu::Lects.load_default)
        groups = Nabu::Query::DefineGroups.new(labels: labels).build(lookup, limit: define_group_limit)
        say groups.summary
        groups.words.each do |word|
          say ""
          say word.match == "exact" ? "Your word: #{word.headword}" : "Similar word: #{word.headword} — #{word.rule}"
          word.languages.each { |language| print_define_language(language) }
        end
        if groups.hidden.positive?
          say ""
          say "… #{groups.hidden} more #{groups.hidden == 1 ? 'entry is' : 'entries are'} not in this overview " \
              "(raise --limit, or leave it out, to group them all)"
        end
        say ""
      end

      # A --limit the reader gave bounds the overview as it bounds the
      # entries; the untouched default (Define::DEFAULT_LIMIT, the
      # define_by_meaning precedent) and --long group every match.
      def define_group_limit
        limit = options[:limit].to_i
        return nil if options[:long] || limit == Nabu::Query::Define::DEFAULT_LIMIT

        limit
      end

      # A matched headword: its own script, the shelf's Latin spelling, and
      # how it was reached when not by its headword.
      def define_head(head)
        text = head.romanized ? "#{head.headword} (#{head.romanized})" : head.headword
        head.matched ? "#{text} [#{head.matched}]" : text
      end

      # One language of a word: its name and code (a look-alike says so),
      # its counts, then its senses numbered.
      def print_define_language(language)
        name = language.lect_name || language.language_name || language.language
        alike = language.look_alike ? " — same letters in another language" : ""
        alike += " — #{language.kin}" if language.kin
        count = language.entries == 1 ? "1 entry" : "#{language.entries} entries"
        count += ", #{language.dictionaries.size} dictionaries" if language.dictionaries.size > 1
        say "  #{name} [#{language.language}]#{alike} — #{count}"
        shown = options[:long] ? language.senses : language.senses.first(Nabu::Query::DefineGroups::SENSES_SHOWN)
        shown.each_with_index do |sense, i|
          gloss = truncate_gloss(sense.gloss, width: 120)
          gloss = "(from the entry) #{gloss}" if sense.from_body
          heads = sense.headwords.map { |h| define_head(h) }.join(", ")
          say "    #{i + 1}. #{gloss} — #{heads} · #{sense.cited_by}"
        end
        more = language.senses.size - shown.size
        say "    … #{more} more #{more == 1 ? 'sense' : 'senses'} (--long prints them)" if more.positive?
      end

      # One overview gloss on one line, at most +width+ characters.
      def truncate_gloss(gloss, width: 72)
        flat = gloss.to_s.gsub(/\s+/, " ").strip
        flat.length > width ? "#{flat[0, width - 1]}…" : flat
      end

      # What the caps held back: the per-dictionary homograph cap (named
      # per dictionary, with the flag that shows them) and --limit.
      def print_define_hidden(lookup, cap:)
        hidden = lookup.total - lookup.entries.size
        return unless hidden.positive?

        say format("… %<n>d more %<verb>s (--long shows all; --limit raises the cap)",
                   n: hidden, verb: hidden == 1 ? "entry matches" : "entries match")
        return if lookup.capped.empty?

        held = lookup.capped.map { |slug, n| "#{slug} +#{n}" }.join(", ")
        say "  homographs capped at #{cap} per dictionary: #{held} (--dictionary SLUG prints one whole)"
      end

      # The same word in the dictionaries of its other stages
      # (Query::WordStages): each joined entry's header in the define house
      # format, its gloss, and the edge that joined it; a stage's further
      # entries counted with the lookup that prints them.
      def print_define_stages(catalog, entries)
        return if entries.empty?

        per_language = options[:long] ? nil : Nabu::Query::WordStages::PER_LANGUAGE
        stages = Nabu::Query::WordStages.new(catalog: catalog, per_language: per_language)
                                        .for_urns(entries.map(&:urn))
        return if stages.empty?

        say ""
        say "the same word in its other stages (joined by the etymologies and descendant lists the dictionaries state):"
        stages.each do |stage|
          next print_define_rung(stage) if stage.entries.empty?

          stage.entries.each do |entry|
            say "#{entry.headword} [#{entry.language}] — #{entry.dictionary_title} " \
                "[#{entry.license_class}]  #{entry.urn}"
            say "  gloss: #{entry.gloss}" if entry.gloss
            say "  #{stage.direction} stage: #{stage_basis(entry, stage.direction)}"
          end
          next unless stage.more.positive?

          say "  … #{stage.more} more [#{stage.language}] #{stage.more == 1 ? 'entry' : 'entries'} " \
              "(#{stage.words.join(', ')}) — nabu define #{stage.words.first} --lang #{stage.language}"
        end
      end

      # A rung of the line the shelf names but holds no entry for (Middle
      # High German künec between kuning and König): the stated spellings,
      # said plainly to have no entry, and the statement that names them.
      def print_define_rung(stage)
        words = "#{stage.spellings.join(', ')} [#{stage.language}]"
        from = "#{stage.named_by[:word]} [#{stage.named_by[:language]}]"
        plural = stage.spellings.size > 1
        say "#{words} — no entry held"
        statement = case [stage.named_by[:basis], stage.direction]
                    in ["inherited", :later] then "#{plural ? 'are' : 'is'} named as the source of #{from}"
                    in ["inherited", :earlier] then "#{plural ? 'are' : 'is'} named as inherited from #{from}"
                    in [_, :later] then "#{plural ? 'are' : 'is'} listed among the descendants of #{from}"
                    in [_, :earlier] then "#{plural ? 'list' : 'lists'} #{from} among its descendants"
                    end
        say "  #{stage.direction} stage: #{words} #{statement}"
      end

      # The edge that joined a stage entry, worded from the stage word's
      # side: the statement is the shelf's (one entry's etymology or
      # descendant list), the join is by the stage word, not by this entry.
      def stage_basis(entry, direction)
        word = "#{entry.headword} [#{entry.language}]"
        from = "#{entry.from_word} [#{entry.from_language}]"
        case [entry.basis, direction]
        in ["inherited", :later] then "#{word} is inherited from #{from} (a stated etymology)"
        in ["inherited", :earlier] then "#{from} is inherited from #{word} (a stated etymology)"
        in [_, :later] then "#{word} is listed among the descendants of #{from}"
        in [_, :earlier] then "#{from} is listed among the descendants of #{word}"
        end
      end

      # Render dictionary entries whole (the CLI is the unbounded surface):
      # header with license label, gloss, the structured body, then the
      # resolved citations as show-able urns. Unresolved citations already
      # read inline in the body text.
      # +catalog+ (P24-1): when given, each entry's owner notes render after
      # its body — the note lane on the dictionary surface.
      # A Greek miss the Greek lemma bank knows: one line per bank record.
      def print_define_lemma_bank(lookup)
        lookup.lemma_bank.each do |record|
          say "the Greek lemma bank (LiGre) holds it: #{Nabu::Query::Define.lemma_bank_line(record)}"
        end
      end

      def print_define_results(lemma, results, catalog: nil)
        if results.empty?
          return say("no dictionary entry for #{lemma} — #{@shelf_summary}; " \
                     "give a dictionary form (search --lemma finds attestations)")
        end

        crosswalk = define_crosswalk(results)
        # The owner notes of every entry, one read (Notes#for_urns).
        notes = catalog ? Nabu::Query::Notes.new(catalog: catalog).for_urns(results.map(&:urn)) : {}
        results.each_with_index do |result, index|
          say "" if index.positive?
          print_define_entry(result)
          print_define_crosswalk(result, crosswalk, catalog)
          print_owner_notes(notes.fetch(result.urn, []))
        end
      end

      # P96 rider (the owner's 2026-09-04 challenge): the entry
      # crosswalk's value surfaces ON the card, not behind `nabu links`.
      # Per entry: a "first attested" line whenever a reference edge
      # carries one, and a "=" crosslink ONLY when the counterpart's
      # folded headword DIFFERS (the fold-invisible pairs — balzam↔bolzam
      # — where the curated identity does what no string search can;
      # same-headword pairs stay silent, define already shows them).
      # Absent links db = absent section, never an error.
      def define_crosswalk(results)
        config = Nabu::Config.load
        return {} unless File.exist?(config.links_path)

        journal = Nabu::Store::LinksJournal.connect(config.links_path, readonly: true)
        urns = results.map(&:urn)
        edges = journal[:links]
                .where(kind: "reference")
                .where(Sequel.|({ from_urn: urns }, { to_urn: urns }))
                .select(:from_urn, :to_urn, :detail).all
        edges.group_by { |e| urns.include?(e[:from_urn]) ? e[:from_urn] : e[:to_urn] }
      rescue Sequel::Error
        {}
      ensure
        journal&.disconnect
      end

      def print_define_crosswalk(result, crosswalk, catalog)
        own_folded = Nabu::Normalize.search_form(result.headword, language: result.language)
        Array(crosswalk[result.urn]).each do |edge|
          other = edge[:from_urn] == result.urn ? edge[:to_urn] : edge[:from_urn]
          if (attested = edge[:detail].to_s[/first attested: (.+)\z/, 1])
            say "  first attested: #{attested.strip}"
          end
          counterpart = dict_entry_headword(catalog, other)
          next unless counterpart && counterpart[:headword_folded] != own_folded

          say "  = #{counterpart[:headword]} — #{other} (the crosswalk joins spellings " \
              "no string search connects)"
        end
      end

      def dict_entry_headword(catalog, urn)
        return nil unless catalog

        @define_headwords ||= {}
        return @define_headwords[urn] if @define_headwords.key?(urn)

        @define_headwords[urn] =
          catalog[:dictionary_entries].where(urn: urn).select(:headword, :headword_folded).first
      end

      # One entry, the define house format — shared verbatim by `show` on a
      # dictionary-entry urn (P22-2), where a withdrawn entry reads honestly.
      # The language code rides the header (P46-r6, owner report: a WOLD hit
      # named no language — obvious for LSJ, load-bearing for the
      # multi-language shelves), the etym-entry style.
      def print_define_entry(result)
        lang = result.language.to_s.empty? ? "" : " [#{result.language}]"
        say "#{result.headword}#{lang} — #{result.dictionary_title} [#{result.license_class}]" \
            "#{' (withdrawn)' if result.withdrawn}  #{result.urn}"
        say "  gloss: #{result.gloss}" if result.gloss
        # Reached through another script or spelling: the key that matched.
        say "  #{result.matched}" if result.matched
        say "  #{result.kin}" if result.kin
        print_entry_facets(result.facets)
        print_etymon_line(result.etymons)
        say ""
        say result.body
        print_define_supplements(result)
        print_reflexes(result.reflexes)
        print_etymon_ascent(result.etymons) if options[:long]
        print_resolved_citations(result)
        print_scan_anchors(result)
        print_crossrefs(result)
      end

      # The supplement entries the ranking rule joins to this main entry
      # (Toller's additions to a Bosworth entry), each under its own urn,
      # printed whole after the main body.
      def print_define_supplements(result)
        Array(result.supplements).each do |supplement|
          say ""
          say "supplement — #{supplement.urn}"
          say supplement.body
          print_resolved_citations(supplement)
        end
      end

      # The entry's own facets (the dictionary-entry facet surface — JMdict
      # domain/usage labels, WOLD semantic fields, TLS concepts), one line in
      # the search card's "facets: name=value · …" idiom; an authority ref
      # (the TLS concept uuid) rides in parentheses under --long only. nil
      # is the honest unknown — the catalog lacks the entry_id index — and
      # says so rather than scanning; no facets, no line.
      def print_entry_facets(facets)
        return say("  facets: not indexed in this catalog yet — the next sync or rebuild migrates it") if facets.nil?
        return if facets.empty?

        rendered = facets.map do |facet|
          ref = options[:long] && facet.ref ? " (#{facet.ref})" : ""
          "#{facet.facet}=#{facet.value}#{ref}"
        end
        say "  facets: #{rendered.join(' · ')}"
      end

      # The etymon line: the entry's OWN stated etymology (the typed UP
      # edges — inherited / derived / borrowed / learned-borrowing) climbed
      # up the shelf (Query::EtymonAscent), one compact line under the
      # headword, each arrow labeled with its relation — the etym chain's
      # "←(loan)" idiom. Compact by default (house rule): the first
      # six steps, the tail counted; --long lists every step with
      # its held entry's urn below the body instead. No stated etymology,
      # no line.
      def print_etymon_line(etymons, indent: "")
        etymons = Array(etymons)
        return if etymons.empty? || options[:long]

        shown = etymons.first(6)
        line = shown.map { |step| "#{etymon_arrow(step)} #{etymon_form(step)} [#{step.lang_code}]" }.join(" ")
        rest = etymons.size - shown.size
        line += " … and #{rest} more (--long shows all)" if rest.positive?
        say "#{indent}  etymon: #{line}"
      end

      # --long: one step per line, indented by climb hop, the code named
      # (reflex_group_label — the --long reflex groups' label), a held
      # etymon's own entry urn beside it.
      def print_etymon_ascent(etymons)
        etymons = Array(etymons)
        return if etymons.empty?

        say ""
        say "etymon (stated ascent):"
        etymons.each do |step|
          urn = step.urn ? "  #{step.urn}" : ""
          say "#{'  ' * (step.hop + 1)}#{etymon_arrow(step)} #{etymon_form(step)} " \
              "#{reflex_group_label(step.lang_code)}#{urn}"
        end
      end

      def etymon_arrow(step) = "←(#{step.relation})"

      def etymon_form(step) = step.roman && step.roman != step.word ? "#{step.word} (#{step.roman})" : step.word

      # P123-1: entry→entry cross-references — a resolved pointer names
      # its target entry's urn (one `nabu show` away); an unresolved one
      # renders as its verbatim text, never a dead link. Compact cap like
      # the citations; --long shows all.
      def print_crossrefs(result)
        crossrefs = Array(result.crossrefs)
        return if crossrefs.empty?

        say ""
        say "cross-references:"
        shown = options[:long] ? crossrefs : crossrefs.first(12)
        shown.each do |crossref|
          line = "  #{crossref.label} (#{crossref.kind})"
          line += " → #{crossref.resolved_headword} #{crossref.resolved_urn}" if crossref.resolved_urn
          say line
        end
        rest = crossrefs.size - shown.size
        say "  … and #{rest} more (--long shows all)" if rest.positive?
      end

      # A reconstruction entry's descendant reflexes (P14-1): attested-here
      # cognates first with their gold-lemma passage counts, then an honest
      # one-line summary of the rest (the full tree is in the data; the
      # attested ones are the actionable ones).
      #
      # The tier rule (P26-0): attested_count IS the gold count — a silver
      # (automatic-lemmatization) count renders beside it as "(+N silver)",
      # and a silver-ONLY reflex gets its own labeled section, "silver N
      # passages". NEVER a bare number that could read as gold. The
      # equivalence tier (P34-3) rides the same contract with its own name:
      # "(+N equivalence)" beside gold, an equivalence-only section below —
      # scholar-curated Classical-Latin equivalents on non-Latin passages,
      # never attestation.
      def print_reflexes(reflexes)
        return if reflexes.empty?

        attested, uncounted = reflexes.partition(&:attested_count)
        silver_only, unattested = uncounted.partition(&:silver_count)
        equivalence_only, rest = unattested.partition(&:equivalence_count)
        unless attested.empty?
          say ""
          say "attested in this corpus (nabu search --lemma):"
          attested.sort_by { |r| -r.attested_count }.each do |r|
            say "  [#{r.language}] #{reflex_form(r)} — #{r.attested_count} " \
                "#{r.attested_count == 1 ? 'passage' : 'passages'}#{tier_suffixes(r)}"
          end
        end
        unless silver_only.empty?
          say ""
          say "silver-only (automatic lemmatization — not gold-attested; nabu search --lemma):"
          silver_only.sort_by { |r| -r.silver_count }.each do |r|
            say "  [#{r.language}] #{reflex_form(r)} — silver #{r.silver_count} " \
                "#{r.silver_count == 1 ? 'passage' : 'passages'}"
          end
        end
        unless equivalence_only.empty?
          say ""
          say "equivalence-only (scholar-curated Classical-Latin equivalents on non-Latin " \
              "passages — not attested in this language; nabu search --lemma):"
          equivalence_only.sort_by { |r| -r.equivalence_count }.each do |r|
            say "  [#{r.language}] #{reflex_form(r)} — equivalence #{r.equivalence_count} " \
                "#{r.equivalence_count == 1 ? 'passage' : 'passages'}"
          end
        end
        return if rest.empty?

        say ""
        options[:long] ? print_reflexes_expanded(rest) : print_reflexes_capped(rest)
      end

      # The labeled non-gold riders on a gold-attested line (P26-0 silver,
      # P34-3 equivalence) — each tier under its own name, never summed.
      def tier_suffixes(reflex)
        suffix = reflex.silver_count ? " (+#{reflex.silver_count} silver)" : ""
        suffix += " (+#{reflex.equivalence_count} equivalence)" if reflex.equivalence_count
        suffix
      end

      # Compact default (house compact-CLI rule): the first ten non-attested
      # reflexes inline, the tail honestly summarised as "… and N more".
      def print_reflexes_capped(rest)
        say "other reflexes (not attested here): " \
            "#{rest.first(10).map { |r| "[#{r.lang_code}] #{reflex_form(r)}" }.join(', ')}" \
            "#{" … and #{rest.size - 10} more" if rest.size > 10}"
      end

      # --long (P14-11): the WHOLE non-attested list, grouped by language so a
      # long tail (a Proto-Slavic root can name 25+ descendants) stays readable
      # — languages in first-seen (stored depth-first) order, forms within a
      # language in stored order. Nothing is elided under the flag.
      # P18-4 render verdict: each group header carries the code's NAME
      # inline when the library knows one ("[gkm · Medieval Greek]") — one
      # name per LINE, so the compact rule holds exactly where the owner's
      # pain was; the capped default stays code-only (ten names inline would
      # blow the line) and etym's footer points at `nabu language` instead.
      # P57-4: when Nabu::Lects is present the label prefers the RESOLVED
      # lect id + its composed registry name ("[grc:byz · Byzantine Greek]"
      # for gkm — the codemap default) over the old kaikki-census reading;
      # absent Lects, or a resolved id with no registry entry, unchanged.
      def print_reflexes_expanded(rest)
        say "other reflexes (not attested here) — all #{rest.size}, grouped by language:"
        rest.group_by(&:lang_code).each do |lang_code, group|
          say "  #{reflex_group_label(lang_code)} #{group.map { |r| reflex_form(r) }.join(', ')}"
        end
      end

      def reflex_group_label(lang_code)
        if @lects
          resolved = @lects.resolve(lang_code)
          lect = @lects.lect(resolved)
          return "[#{resolved} · #{lect.name}]" if lect
        end
        name = @languages&.name(lang_code)
        name ? "[#{lang_code} · #{name}]" : "[#{lang_code}]"
      end

      # P17-3: the per-edge loan label — a borrowed-flagged reflex reads
      # "(loan)"; unflagged and not-yet-reparsed (NULL) edges stay bare.
      # P76 U-6: the kaikki doubt tag appends " (uncertain)" — the WOLD
      # idiom, upstream word verbatim (conventions §12).
      def reflex_form(reflex)
        base = reflex.roman && reflex.roman != reflex.word ? "#{reflex.word} (#{reflex.roman})" : reflex.word
        base = "#{base} (loan)" if reflex.borrowed
        base = "#{base} (uncertain)" if reflex.respond_to?(:uncertain) && reflex.uncertain
        base
      end

      # etym (P14-1; multi-hop P17-3): one block per entry — where the walk
      # entered (matched reflex → *headword), the entry's own reflex list,
      # then the ancestor CHAIN, indented one step per shelf hop (the
      # shelf-visited walk: богъ → *bogъ ← *bogù ← *bʰag-). A loan edge
      # labels its arrow: "←(loan)". --long expands the cognate lists; the
      # chain itself is already bounded (each shelf enters once per walk).
      # --descent / --entry / --expand: the line of descent the Descent
      # screen draws (Query::EtymDescent), as an indented tree.
      def print_etym_descent(catalog, fulltext, results)
        tree = Nabu::Query::EtymDescent.new(catalog: catalog, fulltext: fulltext, lects: @lects)
                                       .build(results, expand: options[:expand], entry: options[:entry])
        return if tree.nil?

        say ""
        Nabu::Query::EtymDescent.text_lines(tree).each { |line| say line }
      end

      def print_etym_results(results)
        results.each_with_index do |result, index|
          say "" if index.positive?
          print_etym_entry(result, 0)
        end
        # P18-4: one footer line, the desk-reference pointer — the compact
        # render keeps raw codes, this names the way out.
        say ""
        say "codes: nabu language CODE — name, context, and what this library holds"
      end

      # P24-2: the crosswalk-miss path. When the dictionary shelf holds the
      # lemma (Vasmer's prose etymologies carry no reflex edges), render
      # those entries in the define house format under an honest header —
      # print_define_entry, zero renderer divergence. A genuine total miss
      # enumerates the crosswalk shelves DB-DRIVEN (Query::Etym
      # #crosswalk_shelves — the P11 DEFINE_LANGS hardcoded-list lesson),
      # keeping the '*form' quoting hint.
      def print_etym_fallback(lemma, entries, shelves:)
        if entries.empty?
          covered = shelves.empty? ? "no shelves yet (run nabu sync wiktionary-recon)" : shelves.join(", ")
          return say("no reconstruction names #{lemma} as a descendant, no reconstruction " \
                     "headword matches it, and no dictionary entry defines it — the crosswalk " \
                     "covers #{covered} (nabu language CODE explains any). Try the lemma's " \
                     "dictionary form, or a quoted '*form' for a direct lookup (quote the " \
                     "star — zsh expands a bare *)")
        end

        say "no reconstruction path in the crosswalk for #{lemma} — the dictionary shelf holds:"
        entries.each do |result|
          say ""
          print_define_entry(result)
        end
      end

      def print_etym_entry(result, depth)
        indent = "  " * depth
        arrow = if depth.positive?
                  result.edge_borrowed ? "←(loan) " : "← "
                else
                  ""
                end
        say "#{indent}#{arrow}#{etym_entry_line(result)}  #{result.urn}"
        say "#{indent}  gloss: #{result.gloss}" if result.gloss
        print_etymon_line(result.etymons, indent: indent)
        print_reflexes(result.cognates)
        print_etymon_ascent(result.etymons) if options[:long]
        result.ancestors.each do |ancestor|
          say ""
          print_etym_entry(ancestor, depth + 1)
        end
      end

      def etym_entry_line(result)
        via = result.matched_reflex
        prefix =
          if via
            "#{via.word} [#{lect_bracket(via.language, via.lect_id, via.lect_name)}]" \
              "#{' (loan)' if via.borrowed}#{' (uncertain)' if via.uncertain} → "
          else
            ""
          end
        "#{prefix}#{result.headword} [#{lect_bracket(result.language, result.lect_id, result.lect_name)}] — " \
          "#{result.dictionary_title} [#{result.license_class}]"
      end

      # P57-4 (etym display through the mapping): when Nabu::Lects is
      # present AND the resolved id has a registry entry, render "id ·
      # name" instead of the bare stored code — display-only, the raw code
      # is never touched. Absent either condition, the bracket is exactly
      # the raw code, unchanged.
      def lect_bracket(code, lect_id, lect_name)
        lect_id && lect_name ? "#{lect_id} · #{lect_name}" : code
      end

      # Compact default (house compact-CLI rule, the print_reflexes
      # precedent's inline-cap shape): TLS attestation citations (P34-4)
      # put thousands of resolved rows on common words (之 carries 2,587
      # attestations), so the first 12 print inline and the tail is
      # summarised; --long expands every one. LSJ/MW-scale entries sit
      # under the cap and never see it.
      def print_resolved_citations(result)
        resolved = result.citations.select(&:resolved_urn)
        return if resolved.empty?
        return print_sense_attestations(result) unless Nabu::Query::Define.held_senses(result).empty?

        say ""
        say "resolved citations (in this corpus — nabu show <urn>):"
        shown = options[:long] ? resolved : resolved.first(12)
        shown.each { |citation| say "  #{citation.label} → #{citation.resolved_urn}" }
        rest = resolved.size - shown.size
        say "  … and #{rest} more (--long shows all)" if rest.positive?
      end

      # An entry whose dictionary numbers its senses (LSJ, Lewis & Short)
      # reads its held citations sense by sense, in the dictionary's order:
      # each sense that holds a resolved citation — itself or below it —
      # prints its numeral and opening words, indented by depth, with its
      # own held passages under it (SENSE_CITATIONS_SHOWN, then a count of
      # the rest). Citations standing before the first sense print first.
      def print_sense_attestations(result)
        say ""
        say "attestations by sense (held passages — nabu show <urn>):"
        opening = result.citations.select { |citation| citation.sense.nil? && citation.resolved_urn }
        print_sense_citations(opening, indent: "  ")
        Nabu::Query::Define.held_senses(result).each do |sense, held|
          depth = sense.path.count(".") + 1
          say "#{'  ' * depth}#{sense.label || '–'}. #{sense.gloss}".rstrip
          print_sense_citations(held, indent: "  " * (depth + 1))
        end
      end

      def print_sense_citations(citations, indent:)
        shown = options[:long] ? citations : citations.first(SENSE_CITATIONS_SHOWN)
        shown.each { |citation| say "#{indent}· #{citation.label} → #{citation.resolved_urn}" }
        rest = citations.size - shown.size
        say "#{indent}· … and #{rest} more (--long shows all)" if rest.positive?
      end

      # The define → reference-scan bridge: each print citation a configured
      # reference work claims (config/scan_anchors.yml — BDB pages, Wb
      # page.line), pointed at the held local-library scan and its leaf, or
      # the honest state when the scan is not there yet (the desk law: a
      # hint line, never an error). Same inline cap as resolved citations.
      def print_scan_anchors(result)
        anchored = result.citations.select(&:scan)
        return if anchored.empty?

        say ""
        say "reference scans (nabu show <urn>):"
        shown = options[:long] ? anchored : anchored.first(12)
        shown.each { |citation| say "  #{citation.label} → #{citation.scan.pointer}" }
        rest = anchored.size - shown.size
        say "  … and #{rest} more (--long shows all)" if rest.positive?
      end
    end
  end
end
