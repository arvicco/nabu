# frozen_string_literal: true

# Nabu::MCP::Tools — the nabu_search tool. A partial of
# lib/nabu/mcp/tools.rb, the registry that loads it.
module Nabu
  module MCP
    class Tools
      SEARCH_DESCRIPTION =
        "Search nabu, a local corpus of ancient texts (polytonic Greek, Latin, Old Church " \
        "Slavonic, Gothic, and more: literary editions, documentary papyri, gold treebanks, " \
        "parallel English translations). Give EXACTLY ONE of: `query` — full-text FTS5 " \
        "(words AND by default, \"quoted phrase\", prefix*; diacritics optional, μηνιν finds " \
        "μῆνιν) — or `lemma` — exact dictionary form over the lemma index, every tier it holds: " \
        "gold treebank annotation unlabeled, silver/equivalence hits labeled by a `lemma_tier` field " \
        "(λέγω finds εἶπας, " \
        "εἰπεῖν, every inflection; add `morph` — e.g. \"case=dat,number=pl\" — to keep only " \
        "attestations with that morphology, each hit showing the decoded evidence). Add `near` " \
        "for PROXIMITY — keep only hits where that term sits within `window` words (default " \
        "#{SEARCH_DEFAULT_WINDOW}, 0=adjacent) of query (or lemma, expanded to its surface " \
        "forms) in the SAME passage, order-independent; both matched terms are marked ⟪so⟫ in the " \
        "snippet (near does not compose with morph). The date, place, kind, facet, lect and script " \
        "filters compose with query, lemma and near alike; `sort: \"date\"` serves lemma hits " \
        "oldest first, each with its document's `date`. Hits are " \
        "relevance-ranked and bounded (default " \
        "#{SEARCH_DEFAULT_LIMIT}, max #{SEARCH_MAX_LIMIT}) with an honest 'showing k' note; " \
        "each carries urn, language, license_class, and source — PRESERVE the license fields " \
        "when quoting — `elsewhere` when some query words stand in the passage outside the snippet's " \
        "window — `beside` [{ref, urn, text}] on a note written beside another passage (a " \
        "Masorah note's verse) — and, when its document is dated, `date` {span, basis, century, the signed " \
        "not_before/not_after, and `edition` — the print year — when the date is the text's}. " \
        "`meter`/`meter_pattern` (text search only) restrict hits to metrically " \
        "SCANNED passages — the pedecerto (Latin) / hypotactic (Greek) meter enrichment layer; " \
        "the note names that layer or explains an empty one. `words` (text search only) is the " \
        "Tibetan word-grain filter: keep only hits whose match aligns with word boundaries per " \
        "the nabu-data segmentation dataset (degrades honestly for non-Tibetan queries or an " \
        "unsynced module). Four further LANES replace the ranked text search (each composes " \
        "with the args its schema line names, nothing else): `fuzzy: true` — substring/fragment " \
        "search over the documentary trigram index (]μηνιν αει[, the CLI's --fuzzy); " \
        "`translations: true` — the query matched against the translations held in passage " \
        "annotations, hits being the ORIGINAL passages with the matched `layer` (the CLI's " \
        "--translations); `annotations: true` — the query matched against the DECLARED " \
        "annotation layers (standardized/regularized spellings, readings, margin notes, footnotes, " \
        "editors' notes), hits being the passages with the matched `layer` (the CLI's " \
        "--annotations); `sense` — the word-sense desk (a DCS WordSem id or sense name → the " \
        "passages whose tokens cite it, each with its citing tokens; the CLI's `nabu sense`). " \
        "`tokens` (with lang or source) is the token query: words, or a short run of adjacent words, " \
        "in CQP brackets over the treebanks' annotation ([pos=\"ADP\"] [case=\"dat\" & number=\"pl\"]). " \
        "`betacode: true` reads query/lemma/near as TLG Beta Code (mh=nin → μῆνιν). " \
        "A filtered page is never a false empty: when filters thin the ranked draw, the page is " \
        "completed by walking the matches through them (the note says if that walk was bounded; " \
        "`scan: true` walks every match); `count: true` returns the exact total instead. " \
        "Use nabu_show with a hit's urn for " \
        "the full passage, nabu_status for what the corpus covers.".freeze

      # The `lang` argument of the two tools that take a stage in it
      # (Query::LanguageStage).
      LANG_STAGE_DESCRIPTION =
        "ISO-639-3 passage language filter: grc, lat, chu, got, orv, eng, … — or a language with its " \
        "stage (lat:med, grc:koi): that language's passages in documents of that stage or one under it, " \
        "the stage applied as `lect` applies it (the text, lemma, near, scan and count lanes; the other " \
        "lanes refuse a stage)"

      SEARCH_SCHEMA = {
        type: "object",
        properties: {
          query: { type: "string",
                   description: "Full-text query. Mutually exclusive with lemma." },
          similar_to: { type: "string",
                        description: "A passage URN: return its SEMANTIC neighbors instead of a " \
                                     "text search (same-language cross-edition retrieval over " \
                                     "the local vector store — other witnesses of a verse, " \
                                     "passages saying the same thing). Banded close/near/loose, " \
                                     "never raw scores; same-language ONLY (cross-language " \
                                     "measured unreliable and not served); model named in the " \
                                     "payload — statistical similarity, never a curated " \
                                     "alignment (nabu_align/nabu_parallels serve those). " \
                                     "Replaces query/lemma; composes with limit/include_restricted/" \
                                     "lang only (lang must be the anchor's own language — another " \
                                     "is answered with a same-language note); any other filter " \
                                     "is refused." },
          lemma: { type: "string",
                   description: "Dictionary form for exact-lemma search over the lemma index " \
                                "(every lemma tier; non-gold hits carry `lemma_tier`). Mutually exclusive " \
                                "with query. An inflected form (tulit) misses and returns `form_of`: " \
                                "the lemmas it belongs to, with counts." },
          morph: { type: "string",
                   description: "Morphology facets WITH lemma, or alone WITH lang or source (every passage " \
                                "of that language or source holding such a token, whatever its lemma; " \
                                "a long walk stops and says so): comma-joined key=value in " \
                                "Universal Dependencies vocabulary (case, number, gender, person, " \
                                "tense, mood, voice, degree; values dat, pl/sg, masc, aor, opt, " \
                                "sub…), all required. E.g. \"case=dat,number=pl\". UD treebanks " \
                                "match on feats; PROIEL/TOROT positional tags, GLAUx's AGDT " \
                                "postags, Diorisis analyses, BHSA/DSS (ETCBC/Abegg) features, " \
                                "OSHB morph codes, CorA msd (ReM/ReN) and morph (REF), IMP msd (goo300k), " \
                                "Menota msa, CEIPoM AGDT pos_code (via its Latin-equivalent lemmas), " \
                                "HeliPaD pos^morph tags, CorPH analyses, AES/TraCES explicit fields, " \
                                "tla-hf grammatical glossing, the chansons de geste's Cattex msd, " \
                                "the Heiser–Penner tags of the Apocalypse of Daniel and " \
                                "Coptic Scriptorium pos tags (polarity, prontype, " \
                                "definite, verbform) are decoded to the same names (Hebrew/Aramaic add " \
                                "state, stem, conjugation: e.g. \"stem=piel,conjugation=wayq\"); " \
                                "ORACC has no inflectional morphology so these facets never match it." },
          tokens: { type: "string",
                    description: "Token query (the CLI's search --tokens), WITH lang or source: a word, or up " \
                                 "to #{Query::TokenPattern::MAX_POSITIONS} adjacent words of one sentence, in " \
                                 "the CQP bracket notation — one bracket per word, conditions on word, lemma, " \
                                 "pos (UPOS: NOUN, VERB, ADP…), tag (the treebank's own) and the morph " \
                                 "features (case, number…), joined with & | ! and parentheses; = or !=; [] " \
                                 "any word; a value with . * + ? [ ] ( ) | is a regular expression over the " \
                                 "whole value. E.g. '[pos=\"ADP\"] [case=\"dat\" & number=\"pl\"]'. Each " \
                                 "match carries the snippet with the matched words marked ⟪so⟫, `ref` (the " \
                                 "treebank's own reference, JOHN 1.1, where it stores one) and `words` " \
                                 "[{form, lemma, pos, tag, morph}]; count: true totals matches and passages; " \
                                 "scan: true lifts the walk's ceiling. An unknown name is refused naming the " \
                                 "known ones. Composes with lang, source, license, limit, count, scan only." },
          gloss: { type: "string",
                   description: "Token-gloss filter WITH lemma: keep attestations whose upstream " \
                                "token gloss contains this word (whole word, case-insensitive) — " \
                                "bhsa/achemenet/ceipom (English), aes/tlhdig (German). E.g. lemma \"דבר\" + " \
                                "gloss \"word\" splits BHSA's consonantal homograph from \"speak\". " \
                                "Composes with morph; not with near. Lemma hits from those sources " \
                                "always carry token_gloss. WITHOUT lemma (and no query): the gloss " \
                                "lane — every WORD some source glosses this (\"king\" → BHSA מלך, " \
                                "achemenet šarru, …) across lemmas; words AND, \"phrase\", prefix*, " \
                                "diacritic-insensitive. Each hit is a word {lemma, form, gloss, " \
                                "source, language, tokens, passages} with urn = its first " \
                                "attestation; `coverage` lists the indexed sources. Composes with " \
                                "lang/license/limit only." },
          near: { type: "string",
                  description: "Proximity: keep only hits where this term occurs within `window` " \
                               "words of query (or lemma) in the SAME passage. FTS5 NEAR over the " \
                               "folded search forms, order-independent; expands a lemma anchor to " \
                               "its attested surface forms first. Does NOT compose with morph." },
          window: { type: "integer", minimum: 0, maximum: SEARCH_MAX_WINDOW,
                    default: SEARCH_DEFAULT_WINDOW,
                    description: "With near: max words between the two terms (default " \
                                 "#{SEARCH_DEFAULT_WINDOW}; 0 = adjacent)." },
          lang: { type: "string",
                  description: LANG_STAGE_DESCRIPTION },
          license: { type: "string", enum: LICENSE_CLASSES,
                     description: "Exact effective license class filter." },
          source: { type: "string",
                    description: "Scope hits to ONE source, by its source slug (the `source` field every " \
                                 "hit carries; nabu_status lists the held slugs) — the CLI's --source. " \
                                 "Composes with every lane except similar_to; an unknown slug is refused " \
                                 "naming the held ones (never an empty page)." },
          tier: { type: "string", enum: Query::TierScope::TIERS,
                  description: "Which part of the library a search reads: core (the default — " \
                               "everything outside the printed books of 1500–1800, such as EEBO and the " \
                               "early-print collections), print (those printed books alone) or all. A named " \
                               "source reads its own tier. Every lane: text, lemma, near, scan, count, " \
                               "fuzzy, translations, annotations, gloss, similar_to; the note names the " \
                               "tier read." },
          quality: { type: "string",
                     description: "Keep the sources whose text quality is one of these, comma-joined: " \
                                  "edited, transcribed, corrected-ocr, machine-read, raw-ocr, " \
                                  "machine-translated — the CLI's --quality. A hit not edited carries " \
                                  "`text_quality`. Text, lemma, near, scan and count lanes." },
          min_quality: { type: "string", enum: TextQuality::VALUES,
                         description: "Keep the sources at this quality or better, on the ladder edited > " \
                                      "transcribed > corrected-ocr > machine-read > raw-ocr > " \
                                      "machine-translated — the CLI's --min-quality." },
          axis: { type: "string",
                  description: "Scope hits to the member sources of a research axis (config/axes.yml — " \
                               "the library's desks, e.g. classical, slavic, epigraphy) or a functional " \
                               "set (core, signs, quickstart); comma-join several names for their union " \
                               "(\"slavic,celtic\") — the CLI's --axis, the multi-source generalization of " \
                               "source. Composes with every lane except sense/similar_to; an unknown name " \
                               "is refused naming the known axes." },
          from: { type: "integer",
                  description: "Earliest date: signed HISTORICAL year, negative = BCE, no year 0 " \
                               "(-300 = 300 BCE, 14 = 14 CE). Filters the document timeline — the " \
                               "dated documents of most sources, every date class (see date_basis to " \
                               "pick one); a document the timeline does not date is absent under a " \
                               "date filter. Composes with query, lemma and near." },
          to: { type: "integer",
                description: "Latest date: signed historical year; composes with from." },
          century: { type: "integer",
                     description: "Shorthand for one century's from/to (6 = 6th c. CE, -2 = 2nd c. " \
                                  "BCE); mutually exclusive with from/to." },
          date_basis: { type: "string",
                        description: "Date-basis filter (CLI --date-basis parity; query, lemma or near): " \
                                     "keep only documents whose PRIMARY dated row is of one of these " \
                                     "classes, comma-joined — artifact (the source's own artifact/" \
                                     "typed date), attributed (a reference work's date of the " \
                                     "object, e.g. a manuscript list's century), composition " \
                                     "(the work's own date or attributed era), lifetime (the " \
                                     "author's life span — it bounds the work, never its date), " \
                                     "edition (a print/edition year), silver (a model ESTIMATE, " \
                                     "never an upstream claim). Composes with from/to/century: " \
                                     "`date_basis: \"artifact\"` holds out author-era datings. An " \
                                     "unknown class is refused naming the known set." },
          place: { type: "string",
                   description: "Provenance filter: a namespaced place ref (tm:2810, " \
                                "cigs:GIR) matches identity claims on the document's place_ref " \
                                "axis; a place NAME resolves through the derived place index and " \
                                "registry decisions (name recall kept); a LIKE pattern " \
                                "(oxyrhynch%) stays the name lane. The note names the lane that " \
                                "answered. Localized documents only." },
          script: { type: "string",
                    description: "Script filter, ISO 15924-style registry tag (latn, " \
                                 "xsux, egyd): keeps documents whose held text carries the " \
                                 "~script lect axis OR whose artifact-script axis claims the tag " \
                                 "(\"Latin-script Gaulish\"). Composes with query, lemma and near." },
          kind: { type: "string",
                  description: "Document-kind filter (query, lemma or near): the ruled " \
                               "cross-corpus classification classes (config/kind_classes.yml — " \
                               "funerary, letter, literary, divination, …). FAMILY matching at " \
                               "any depth: a path prefix matches its whole family (funerary ⊇ " \
                               "funerary/epitaph; literary/narrative ⊇ literary/narrative/epic), " \
                               "a full path narrows, an explicit % pattern matches as " \
                               "given. The honesty buckets are first-class values: `unknown` " \
                               "(upstream's own \"cannot determine\") and `unmapped` (a raw " \
                               "value awaiting a fold rule). Only classified documents can " \
                               "match — most of the corpus carries no kind facet and falls " \
                               "out under the filter (`nabu kind census` lists the classes)." },
          facets: { type: "object", additionalProperties: { type: "string" },
                    description: "Facet filters (query, lemma or near), an object of facet name → " \
                                 "pattern, all required (AND): any facet the catalog carries, at " \
                                 "document grain (genre, province, material, collection, author…) " \
                                 "or passage grain (sillok subject, itkc genre) — " \
                                 "{\"subject\": \"왕실-%\"}. The pattern matches the value or its " \
                                 "ref case-insensitively; LIKE % patterns pass through. At most " \
                                 "#{MAX_FACET_FILTERS} pairs; composes with kind (both must hold). " \
                                 "Unfaceted documents fall out under it." },
          meter: { type: "string",
                   description: "Meter facet: only passages carrying a meter enrichment " \
                                "(the pedecerto/hypotactic scansion layer) whose meter code/name " \
                                "matches case-insensitively (pedecerto codes H, P, …; hypotactic " \
                                "names like 'dactylic hexameter'). Text search only (not lemma/" \
                                "near); most of the corpus is unscanned and absent under it. The " \
                                "note names the source layer, or explains an empty/unknown one." },
          meter_pattern: { type: "string",
                           description: "Meter facet: exact foot/scansion pattern, case-insensitive " \
                                        "(pedecerto DSDS, hypotactic '-u u -uu …'); composes with " \
                                        "meter or stands alone. Text search only." },
          words: { type: "boolean", default: false,
                   description: "Tibetan word-grain filter (text search only): Tibetan is " \
                                "indexed at syllable grain, so a multi-syllable query also matches " \
                                "an accidental syllable run crossing a word boundary — words: true " \
                                "keeps only hits whose matched span aligns with word boundaries per " \
                                "the nabu-data xct/segmentation dataset (present-only word_grain " \
                                "key when applied). Non-Tibetan queries or an unsynced module " \
                                "degrade to plain search with a word_grain_note, never an error." },
          exact: { type: "boolean", default: false,
                   description: "Glyph-literal matching (text search only): the default fold matches " \
                                "variant forms (学 finds 學); exact keeps only hits holding the query's " \
                                "own glyphs." },
          word: { type: "boolean", default: false,
                  description: "Whole-word matching (text search only, composes with exact): the query " \
                               "must land on a word boundary (ἦ finds ἦ, not ἦμαρ); refused for " \
                               "spaceless CJK and kana." },
          gold_only: { type: "boolean", default: false,
                       description: "With lemma (not near): keep only gold, hand-verified lemma attestations; " \
                                    "the silver and equivalence rows are left out." },
          loans: { type: "string",
                   description: "Loan-origin filter: only passages with a token borrowed from this code " \
                                "(grc, hbo, arc, lat, egy — the Coptic Scriptorium layer); query or lemma." },
          within: { type: "string",
                    description: "Geo-radius filter \"LAT,LON,KM\" (59.86,17.64,50) over the find-locations " \
                                 "sources assert (rundata); documents without coordinates fall out." },
          fold: { type: "boolean", default: false,
                  description: "Fold the marks that are consonants in Ugaritic and like transliterations: " \
                               "ḫlm then also finds hlm and ḥlm (by default a hit keeps the consonants as " \
                               "typed, the others counted in the note; count and total count the same way). " \
                               "Text query only." },
          **SHAPE_SEARCH_SCHEMA,
          lect: { type: "string",
                  description: "Lect filter (nabu-lects module; query, lemma or near): keep only " \
                               "hits whose (language, source) resolves to this lect id or a more " \
                               "specific one under it — prefix semantics over the nabu-lects " \
                               "anchor[:stage][/variety][@ortho] grammar (lect: \"lat\" matches " \
                               "lat:med; lect: \"lat:med\" matches lat:med and lat:med/xyz, not " \
                               "lat:cla). Errors if the nabu-lects module is not synced on this box." },
          fuzzy: { type: "boolean", default: false,
                   description: "Fragment lane (the CLI's search --fuzzy): `query` is a literal " \
                                "substring/fragment matched over the documentary trigram index " \
                                "(editorial [ ] stripped, diacritics folded, at least 3 characters " \
                                "after folding) — not FTS syntax. A * anchors it: \"*λογια\" = at the " \
                                "end of a word, \"λογ*\" = at the start, \"*λογ*\" = anywhere; the " \
                                "present-only `pattern` key says how a starred fragment was read. " \
                                "Plain (non-fuzzy) text search refuses a leading/inner * or a ? " \
                                "wildcard as a usage error. Hits carry a folded `snippet` " \
                                "with the match marked ⟪so⟫; `coverage` lists the sources the index " \
                                "covers. Composes with lang/license/from/to/century/date_basis/" \
                                "place/kind/facets/limit only." },
          translations: { type: "boolean", default: false,
                          description: "Translations lane (the CLI's search --translations): " \
                                       "`query` (words AND, \"phrase\", prefix*) is matched " \
                                       "against the translations held in passage ANNOTATIONS " \
                                       "(coptic, cdli/ebl #tr, hittite-glossed trans_de, corph, …); " \
                                       "hits are the ORIGINAL passages, each naming the matched " \
                                       "`layer` with a `snippet` of it, the match marked ⟪so⟫ — AND against the " \
                                       "translations held as SIBLING EDITIONS (the Perseus English " \
                                       "beside the Greek/Latin, the -en editions of the inscription " \
                                       "and papyrus corpora): `edition_matches` are the ORIGINAL " \
                                       "passages each matching translation line aligns to (the " \
                                       "pairing nabu_show `parallel` draws), with `translation_urn`, " \
                                       "`translation_language`, a `snippet` of the line (matches marked ⟪so⟫) and " \
                                       "`covers_first`/`covers_last` (the span of the original it " \
                                       "covers); `edition_coverage` lists the sources searched. Give " \
                                       "lang (the original's language). Composes with lang/license/" \
                                       "source/axis/limit only." },
          annotations: { type: "boolean", default: false,
                         description: "Annotation-layer lane (the CLI's search --annotations): " \
                                      "`query` (words AND, \"phrase\", prefix*) is matched against " \
                                      "the searchable text layers sources keep in passage " \
                                      "ANNOTATIONS, declared per source (cantus standardized " \
                                      "spellings, regularized/normalized/diplomatic spellings, " \
                                      "margin notes, footnotes, editors' notes — each folded by " \
                                      "its own language); hits are the passages, each naming the " \
                                      "matched `layer` with a `snippet` of it, matches marked ⟪so⟫. Composes " \
                                      "with lang (the passage's language)/license/limit only." },
          sense: { type: "string",
                   description: "Sense desk (the CLI's `nabu sense TERM`): a sense id (59344, or " \
                                "comma-joined ids) or a sense NAME matched case-insensitively " \
                                "against the sense shelf (finger; LIKE wildcards: circum%). " \
                                "Returns the matched senses (id, headword, gloss, passage count) " \
                                "and the passages citing them, each with its citing tokens " \
                                "(form, lemma, ids). Replaces query/lemma; composes with " \
                                "sense_gloss/limit only." },
          sense_gloss: { type: "boolean", default: false,
                         description: "With sense: also match the term inside the sense's gloss " \
                                      "(\"linear measure\")." },
          betacode: { type: "boolean", default: false,
                      description: "Beta Code input (the CLI's search --betacode): query, lemma and " \
                                   "near are TLG Beta Code, transliterated to Greek before matching " \
                                   "(mh=nin → μῆνιν; case-blind, *capitals, FTS quotes and prefix* " \
                                   "pass through). The decoded terms come back in a present-only " \
                                   "`betacode` object. A deliberate flag — never auto-detected; " \
                                   "not with sense/similar_to." },
          scan: { type: "boolean", default: false,
                  description: "Filter-first walk (the CLI's search --scan): EVERY match of query " \
                               "(or lemma) is walked in passage order (the order each source was " \
                               "loaded; a lemma scan scoped to a per-book Bible edition reads its books " \
                               "in the verse hub's order) through the filters — " \
                               "deterministic, never sampled, no ceiling. Needs a filter. Without it " \
                               "a filtered page is already completed by a bounded walk; use scan when " \
                               "the note says that walk stopped. Not with near/words." },
          count: { type: "boolean", default: false,
                   description: "Return the exact total of matching passages under the filters " \
                                "(the CLI's search --count) as `count` instead of a page — every " \
                                "match counted, never sampled; restricted license classes stay out " \
                                "of the total unless include_restricted. Query or lemma; not with " \
                                "near/words/scan." },
          by_work: { type: "boolean", default: false,
                     description: "One hit per passage held (the CLI's search --by-work): the hits a " \
                                  "work's other editions, translations and excerpts give at the same " \
                                  "citation, the same aligned verse in another witness and the same gold " \
                                  "sentence in another treebank fold under the first, listed in its " \
                                  "present-only `also_held_in`. Plain text search only (query, not lemma/" \
                                  "near/scan/count/words or a lane)." },
          sort: { type: "string", enum: %w[date],
                  description: "With lemma only (not near/scan/count): \"date\" serves the hits oldest " \
                               "first — each document in the century the lemma card (the CLI's `nabu " \
                               "lemma`) gives it, then by its dated row — each hit carrying a `date` " \
                               "object {span, basis, century}; attestations in undated documents sort " \
                               "last and the note counts them; the note cautions when hits rest on " \
                               "automatic (silver) lemmatization." },
          limit: { type: "integer", minimum: 1, maximum: SEARCH_MAX_LIMIT,
                   default: SEARCH_DEFAULT_LIMIT, description: "Maximum hits returned." },
          offset: { type: "integer", minimum: 0, default: 0,
                    description: "Hits to skip first, in the page's order (the next page: offset + limit). " \
                                 "Query or lemma; not with count." },
          total: { type: "boolean", default: false,
                   description: "Also return `total`, the exact number of matching passages under the " \
                                "filters (as count gives it), beside the page. Query or lemma; not with " \
                                "near/words/scan/count." },
          include_restricted: INCLUDE_RESTRICTED_SCHEMA
        },
        additionalProperties: false
      }.freeze

      # nabu_search reads this many ranked hits per shown hit under
      # by_work before folding them one per passage held (the CLI's
      # BY_WORK_FETCH): a fetch multiplier, not a corpus census.
      SEARCH_BY_WORK_FETCH = 5

      # How long the exact total beside a page may count before it is
      # stopped and said instead (the `count` lane has no limit).
      # const: a response-time budget for a page, not a corpus claim
      TOTAL_BUDGET_S = 5

      # The count beside a page ran past TOTAL_BUDGET_S (raised into the
      # counting thread by the watchdog, rescued at once).
      class TotalOverBudget < Nabu::Error; end

      # The by_work note clause: what folded and how.
      BY_WORK_NOTE = "by_work: one hit per passage held — the copies other sources hold (the same work at the " \
                     "same citation, the same aligned verse, the same gold sentence) are listed under also_held_in"

      # The search lanes (fuzzy / translations / sense): each composes with
      # exactly the args its CLI flag composes with (the MCP-available
      # subset) — anything else is a usage error, never a silent drop.
      # const: argument vocabularies mirroring the CLI flags, not corpus claims
      FUZZY_ARGS = %w[fuzzy query lang license source axis tier from to century date_basis place kind facets
                      limit include_restricted].freeze
      # const: the --translations composition set
      TRANSLATIONS_ARGS = %w[translations query lang license source axis tier limit include_restricted].freeze
      # const: the sibling-editions lane's label in its edition_note
      EDITIONS_LANE = "sibling translation editions (the translation-beside pairing); hits are the original " \
                      "passages each matching translation line aligns to"
      # const: the --annotations composition set
      ANNOTATIONS_ARGS = %w[annotations query lang license source axis tier limit include_restricted].freeze
      # const: the --gloss-alone composition set (gloss with no lemma)
      GLOSS_ARGS = %w[gloss lang license source axis tier limit include_restricted].freeze
      # const: the sense desk composition set (`nabu sense` takes --source, not --axis)
      SENSE_ARGS = %w[sense sense_gloss source limit include_restricted].freeze
      # const: the similar_to composition set — the neighbor scan is
      # same-language and unscoped, so lang (checked against the anchor's
      # pinned language) is the only filter it can honor; every other
      # search filter is refused, never silently dropped
      SIMILAR_ARGS = %w[similar_to limit include_restricted lang tier].freeze
      # The filters a scan walk honors — lemma: lang/license/source/axis and
      # the document filters (facets checked beside them).
      # const: argument vocabularies mirroring the CLI flags, not corpus claims
      LEMMA_WALK_FILTERS = %i[lang license source from to place kind lect script date_basis loans within].freeze
      # const: the text walk's filter set (axis and facets checked beside it)
      TEXT_WALK_FILTERS = %i[lang license source from to place kind meter meter_pattern lect script
                             date_basis loans within].freeze

      # The lanes of nabu_search that read the language alone (a stage in
      # `lang` is refused there in a sentence, never dropped); the text,
      # lemma, near, scan and count lanes take it (Query::LanguageStage).
      STAGELESS_SEARCH_LANES = {
        "similar_to" => ->(args) { args["similar_to"] }, "sense" => ->(args) { !args["sense"].nil? },
        "translations" => ->(args) { args["translations"] == true },
        "annotations" => ->(args) { args["annotations"] == true }, "fuzzy" => ->(args) { args["fuzzy"] == true },
        "gloss" => ->(args) { !args["gloss"].nil? && args["lemma"].nil? },
        "charset" => ->(args) { !args["charset"].nil? }, "signset" => ->(args) { !args["signset"].nil? },
        "the character filters" => ->(args) { %w[radical strokes char_component].any? { |key| !args[key].nil? } },
        "gloss_lines" => ->(args) { args["gloss_lines"] == true },
        "tokens" => ->(args) { !args["tokens"].nil? }
      }.freeze

      # const: the arguments the token lane takes (the CLI's --tokens lane)
      TOKEN_ARGS = %w[tokens lang source license limit count scan include_restricted].freeze

      private

      # -- handlers --------------------------------------------------------------

      # The betacode flag (contract bump 2026-10-22, the CLI's --betacode)
      # wraps every search lane: decode query/lemma/near from Beta Code,
      # run the lane on the Greek, and echo the decode in a present-only
      # `betacode` key (flag off: the frozen payload, byte-identical).
      def search(args)
        fallback = held_language(args)
        return held_language_note(search(args.merge("lang" => fallback.code)), fallback) if fallback

        decoded = betacode_terms(args)
        return search_lanes(args) if decoded.nil?

        echo_betacode(search_lanes(args.merge(decoded).except("betacode")), decoded)
      end

      # A lang the library holds no text in reads the language it descends
      # from (Query::HeldLanguage, as the command line does); nil otherwise.
      def held_language(args)
        lang = args["lang"]
        return nil unless lang.is_a?(String) && !lang.strip.empty?

        catalog = resolve(@catalog) or return nil
        Query::HeldLanguage.fallback(catalog, lang)
      end

      # The fallback said in a present-only `language_note` key (a
      # plain-text answer is prefixed instead).
      def held_language_note(result, fallback)
        text = result[:content].fetch(0).fetch(:text)
        payload = JSON.parse(text)
        return result unless payload.is_a?(Hash)

        json(payload.merge("language_note" => fallback.note))
      rescue JSON::ParserError
        note("#{fallback.note} — #{text}")
      end

      # {term key => Greek} for a betacode: true call, nil when the flag is
      # off. Sense ids and similar_to urns are not Greek text: refused.
      def betacode_terms(args)
        flag = args["betacode"]
        return nil if flag.nil? || flag == false
        raise InvalidArguments, "betacode must be a boolean" unless flag == true
        if !args["sense"].nil? || args["similar_to"]
          raise InvalidArguments, "betacode decodes query/lemma/near — not sense or similar_to"
        end

        terms = %w[query lemma near].filter_map { |key| (raw = string_arg(args, key)) && [key, raw] }.to_h
        raise InvalidArguments, "betacode needs a query, lemma or near term to decode" if terms.empty?

        terms.transform_values { |raw| Betacode.decode_query(raw) }
      end

      # Merge the decode into a JSON payload; a plain-text note (a corpus
      # state) is prefixed instead, so the decode is never lost.
      def echo_betacode(result, decoded)
        text = result[:content].fetch(0).fetch(:text)
        payload = JSON.parse(text)
        return result unless payload.is_a?(Hash)

        json(payload.merge("betacode" => decoded))
      rescue JSON::ParserError
        echo = decoded.map { |key, greek| "#{key}=#{greek}" }.join(", ")
        note("beta code decoded: #{echo} — #{text}")
      end

      def refuse_staged_lane!(args)
        return unless Query::LanguageStage.staged?(args["lang"])

        lane = STAGELESS_SEARCH_LANES.find { |_name, test| test.call(args) }&.first or return
        raise InvalidArguments, "#{Query::LanguageStage.refusal(args['lang'])} (#{lane} reads the language alone)"
      end

      def search_lanes(args)
        refuse_staged_lane!(args)
        return similar_neighbors(args) if args["similar_to"]
        return sense_search(args) unless args["sense"].nil?
        return token_search(args) unless args["tokens"].nil?

        shape = shape_lane(args)
        return shape_search(shape, args) if shape
        raise InvalidArguments, "sense_gloss applies with sense only" if args["sense_gloss"] == true
        return translations_search(args) if args["translations"] == true
        return annotations_search(args) if args["annotations"] == true
        return fuzzy_search(args) if args["fuzzy"] == true
        return gloss_search(args) if !args["gloss"].nil? && args["lemma"].nil?
        return morph_walk_search(args) if !args["morph"].nil? && args["lemma"].nil? && args["query"].nil?

        term, mode = search_term(args)
        morph = search_morph(args, mode)
        gloss = search_gloss(args, mode)
        near = search_near(args, morph || gloss)
        refuse_word_patterns!([(term if mode == :text), near])
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        if license && EXCLUDED_LICENSE_CLASSES.include?(license) && !include_restricted
          return note("license class #{license} is excluded by default from this surface " \
                      "(it must never leak casually); pass include_restricted: true to " \
                      "search it deliberately")
        end

        from, to, place = search_date(args)
        date_basis = search_date_basis(args)
        kind = search_kind(args)
        facets = search_facets(args)
        meter, meter_pattern = search_meter(args, mode, near)
        words = search_words?(args, mode, near)
        lect, lects = search_lect(args)
        script = search_script(args)
        sort = search_sort(args, mode, near)
        walk = search_walk(args, near: near, words: words)
        offset, with_total = search_paging(args, walk: walk, near: near, words: words)
        exact, word, gold_only = search_match_flags(args, term, mode, near: near, words: words, walk: walk,
                                                                      with_total: with_total)
        loans = string_arg(args, "loans")
        within = search_within(args)
        fold = search_fold(args, mode, near: near)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, sources = search_scope(args, catalog)
        fulltext = search_index(mode) or return note(mode == :lemma ? LEMMA_REBUILDING_NOTE : REBUILDING_NOTE)

        filters = { lang: args["lang"], license: license, morph: morph, gloss: gloss, from: from, to: to,
                    place: place, kind: kind, facets: facets, meter: meter, meter_pattern: meter_pattern,
                    lect: lect, lects: lects, script: script, date_basis: date_basis, source: source,
                    sources: sources, loans: loans, within: within, gold_only: gold_only, fold: fold }
        left_out = window_left_out(catalog, filters, include_restricted: include_restricted)
        if walk == :count
          return count_search(mode, term, catalog: catalog, fulltext: fulltext,
                                          include_restricted: include_restricted, filters: filters,
                                          left_out: left_out, tier_scope: lane_tier_scope(args, source, catalog))
        end
        scan_filter_required!(filters, mode) if walk == :scan

        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        window = clamp(args["window"], default: SEARCH_DEFAULT_WINDOW, max: SEARCH_MAX_WINDOW, min: 0)
        plain = mode == :text && near.nil? && walk.nil? && !words
        by_work = search_by_work?(args, plain)
        tier_scope = lane_tier_scope(args, source, catalog, bounded: !plain)
        precedence = plain && !exact && !word && Query::Precedence.phrase(term, args["lang"])
        fetch = (offset + limit + 1) *
                [by_work ? SEARCH_BY_WORK_FETCH : 1, precedence ? Query::Precedence::SEARCH_FETCH : 1].max
        # The hits past the page are read for the rule only: on a ranked
        # page alone (a sampled page is never reordered), and their
        # snippets are built for the hits shown (Search#with_snippets).
        deferred = precedence && !by_work
        fetch = offset + limit + 1 if deferred
        results, incomplete, rank_note, meter_note, words_note, word_grain, place_note, date_note, searcher =
          run_search(mode, term, catalog: catalog, fulltext: fulltext, near: near, snippets: !deferred,
                                 reach: deferred ? Query::Precedence::SEARCH_FETCH : 1,
                                 window: window, lang: args["lang"], license: license,
                                 limit: fetch, morph: morph, from: from, to: to, place: place,
                                 kind: kind, facets: facets, meter: meter, meter_pattern: meter_pattern, words: words,
                                 lect: lect, lects: lects, script: script, date_basis: date_basis, gloss: gloss,
                                 source: source, sources: sources, scan: walk == :scan, sort: sort,
                                 exclude: include_restricted ? [] : EXCLUDED_LICENSE_CLASSES,
                                 tier_scope: held_out_scope(tier_scope, include_restricted),
                                 exact: exact, word: word, gold_only: gold_only,
                                 loans: loans, within: within, fold: fold)
        # (the scope leaves them out as the page is read; this keeps the
        # rule on a lane that reads no catalogue)
        admit = ->(result) { !EXCLUDED_LICENSE_CLASSES.include?(result.license_class) } unless include_restricted
        results = results.select(&admit) if admit
        # A document declared the same text as one answering on the page
        # gives way to it (Query::DeclaredTwins; the CLI's plain path).
        twins = (Query::DeclaredTwins.fold(catalog, results) if plain)
        results = twins.results if twins
        ordered = precedence && (rank_note.nil? || searcher.phrase_lead)
        results, groups, moved = order_and_fold(results, term: term, lang: args["lang"], catalog: catalog,
                                                         fulltext: fulltext, limit: offset + limit,
                                                         precedence: ordered, by_work: by_work,
                                                         searcher: searcher, admit: admit)
        results = results.drop(offset)
        results = searcher.with_snippets(results) if deferred
        groups = groups&.drop(offset)
        if with_total
          counted_tier = plain ? lane_tier_scope(args, source, catalog) : tier_scope
          total = budgeted_total(catalog, fulltext) do
            exact_total(mode, term, catalog: catalog, fulltext: fulltext, include_restricted: include_restricted,
                                    filters: filters, tier_scope: counted_tier)
          end
        end
        return past_last_page(offset, total, left_out) if offset.positive? && results.empty?

        miss = mode == :lemma && near.nil? && results.empty?
        form_of = (lemma_form_of(term, args["lang"], catalog, fulltext) if miss)
        page = render_search(results, limit: limit, catalog: catalog, incomplete: incomplete, rank_note: rank_note,
                                      meter_note: meter_note, word_grain: word_grain, word_grain_note: words_note,
                                      place_note: place_note, groups: groups, precedence: moved,
                                      date_note: date_note, form_of: form_of, left_out: left_out,
                                      twin_note: twins && Query::DeclaredTwins.note(twins.folds),
                                      tier: tier_record(tier_scope, searcher, short: results.size < limit,
                                                                              source: source, catalog: catalog,
                                                                              probe: lane_probe(mode, term, near,
                                                                                                window, args,
                                                                                                catalog, fulltext)))
        with_page_keys(page, offset: offset, total: total)
      rescue Query::MorphFacets::Error, Query::TokenGlosses::Error => e
        raise InvalidArguments, e.message
      end

      # The similar_to lane (P93-5): URN-anchored semantic neighbors from
      # the vector store — no model at serve time, one sqlite-vec scan.
      # Every absent-machinery case (store unbuilt, anchor unembedded,
      # extension missing, lane unconfigured) answers as an honest NOTE the
      # model can act on, never a protocol error. Restricted license
      # classes are excluded exactly as the text-search page excludes them.
      def similar_neighbors(args)
        raise InvalidArguments, "similar_to replaces query/lemma — give exactly one" if args["query"] || args["lemma"]

        lane_conflicts!(args, "similar_to", SIMILAR_ARGS)
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        vectors = resolve(@vectors)
        if vectors.nil?
          return note("no vector store on this box — `nabu embed` builds it " \
                      "(docs/manual/embed-venv.md); similar_to serves nothing until then")
        end

        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        include_restricted = args["include_restricted"] == true
        finder = Query::Similar.new(catalog: catalog, vectors: vectors)
        tier = lane_tier_scope(args, nil, catalog, bounded: false)
        page = finder.run(args["similar_to"], limit: limit, language: string_arg(args, "lang"), tier_scope: tier)
        results = page.results
        results = results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) } unless include_restricted
        sources = sources_by_urn(catalog, results.map(&:urn))
        record = lane_tier_record(tier, catalog, short: results.size < limit, source: nil) do |other|
          finder.run(args["similar_to"], limit: 1, language: string_arg(args, "lang"), tier_scope: other)
                .results.any?
        end
        payload = {
          anchor: page.anchor_urn, language: page.language, model: page.model,
          note: "banded semantic similarity (close/near/loose), same-language only — " \
                "statistical, never a curated alignment",
          results: results.map do |result|
            {
              urn: result.urn, language: result.language, band: result.band,
              snippet: result.snippet, document_title: result.document_title,
              license_class: result.license_class, source: sources[result.urn],
              credit: result.credit
            }.compact
          end
        }
        json(with_tier(payload, record))
      rescue InvalidArguments
        raise # the server's isError contract — never folded into a note
      rescue Nabu::Error => e
        note(e.message)
      end

      # The fragment lane (the CLI's search --fuzzy, Query::Fuzzy): literal
      # substring matching over the documentary trigram index, with the
      # CLI's composition set. An index-less fulltext is a corpus STATE
      # (note); a sub-trigram fragment is a usage error.
      def fuzzy_search(args)
        lane_conflicts!(args, "fuzzy", FUZZY_ARGS)
        fragment = string_arg(args, "query") or raise InvalidArguments, "fuzzy needs a query (the fragment)"
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        refused = restricted_license_note(license, include_restricted) and return refused

        from, to, place = search_date(args)
        date_basis = search_date_basis(args)
        kind = search_kind(args)
        facets = (search_facets(args) || {}).merge(kind ? { "kind" => kind } : {})
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, sources = search_scope(args, catalog)
        fulltext = resolve(@fulltext)
        return note(NO_FUZZY_INDEX_NOTE) unless fulltext&.table_exists?(Store::Indexer::TRIGRAM_TABLE)

        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        searcher = Query::Fuzzy.new(catalog: catalog, fulltext: fulltext)
        tier = lane_tier_scope(args, source, catalog, bounded: false)
        lane = { lang: args["lang"], license: license, from: from, to: to, place: place, date_basis: date_basis,
                 facets: facets.empty? ? nil : facets, source: source, **held_out_licenses(include_restricted) }
        read = tier_lane_read(tier, Array(searcher.scope), sources)
        results = read[:sources] == [] ? [] : searcher.run(fragment, **lane, **read, limit: limit + 1)
        results = results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) } unless include_restricted
        shown = results.first(limit)
        sources = sources_by_urn(catalog, shown.map(&:urn))
        payload = {
          matches: shown.map do |result|
            { urn: result.urn, language: result.language, license_class: result.license_class,
              source: sources[result.urn], document: result.document_title, text: truncate(result.text),
              snippet: result.snippet }
          end,
          note: lane_note(results, limit, "fuzzy substring; snippets are diacritic-folded",
                          searcher.incomplete_hint),
          coverage: searcher.scope || []
        }
        payload = with_tier(payload, lane_tier_record(tier, catalog, short: results.size < limit,
                                                                     source: source) do |other|
          across = tier_lane_read(other, Array(searcher.scope), sources)
          across[:sources] != [] && searcher.run(fragment, **lane, **across, limit: 1).any?
        end)
        # Present-only: how a starred fragment was read (Query::Pattern).
        payload[:pattern] = searcher.pattern_note if searcher.pattern_note
        json(payload)
      rescue Query::Fuzzy::QueryTooShort, Query::Pattern::Unsupported => e
        raise InvalidArguments, e.message
      end

      # The translations lane (the CLI's search --translations,
      # Query::TranslationSearch): the annotation-held translations, hits
      # the ORIGINAL passages. Desk rule: an unbuilt lane is the honest
      # build-hint note, never a scan.
      def translations_search(args)
        lane_conflicts!(args, "translations", TRANSLATIONS_ARGS)
        query = string_arg(args, "query") or raise InvalidArguments, "translations needs a query"
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        refused = restricted_license_note(license, include_restricted) and return refused

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, sources = search_scope(args, catalog)
        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        fulltext = resolve(@fulltext)
        searcher = Query::TranslationSearch.new(catalog: catalog, fulltext: fulltext)
        edition_slugs = translation_source_slugs
        editions = Query::SiblingTranslationSearch.new(catalog: catalog, fulltext: fulltext,
                                                       translation_sources: edition_slugs)
        tier = lane_tier_scope(args, source, catalog, bounded: false)
        lane_slugs = Array(searcher.scope).map(&:first)
        lane_read = tier_lane_read(tier, lane_slugs, sources)
        edition_sources = tier_lane_sources(tier, edition_slugs, sources)
        edition_scope = []
        edition_scope = editions.scope(lang: args["lang"], source: source, sources: edition_sources) unless
          edition_sources == []
        filters = { lang: args["lang"], license: license, source: source, limit: limit + 1,
                    **held_out_licenses(include_restricted) }
        lane_missing = nil
        begin
          results = lane_read[:sources] == [] ? [] : searcher.run(query, **filters, **lane_read)
        rescue Query::TranslationSearch::IndexMissing => e
          lane_missing = e.message
          results = []
        end
        return note(lane_missing) if lane_missing && edition_scope.empty?

        edition_results = edition_sources == [] ? [] : editions.run(query, **filters, sources: edition_sources)
        unless include_restricted
          results = results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) }
          edition_results = edition_results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) }
        end
        shown = results.first(limit)
        shown_editions = edition_results.first(limit)
        slugs = sources_by_urn(catalog, (shown + shown_editions).map(&:urn))
        edition_notes = [editions.incomplete_hint, editions.rank_note].compact
        payload = { matches: shown.map do |result|
          { urn: result.urn, language: result.language, license_class: result.license_class,
            source: slugs[result.urn], document: result.document_title, layer: result.layer,
            snippet: result.snippet, text: truncate(result.text) }.merge(credit_field(result))
        end,
                    edition_matches: shown_editions.map { |result| edition_match(result, slugs) },
                    note: lane_note(results, limit, "annotation-held translations; hits are the original passages",
                                    searcher.incomplete_hint),
                    edition_note: lane_note(edition_results, limit, EDITIONS_LANE,
                                            edition_notes.empty? ? nil : edition_notes.join("; ")),
                    coverage: (lane_missing ? [] : searcher.scope).map do |slug, passages|
                      { source: slug, passages: passages }
                    end,
                    edition_coverage: edition_scope.map do |slug, documents|
                      { source: slug, translation_documents: documents }.compact
                    end }
        payload[:lane_missing] = lane_missing if lane_missing
        record = lane_tier_record(tier, catalog, short: (results + edition_results).size < limit,
                                                 source: source) do |other|
          across = tier_lane_read(other, lane_slugs, sources)
          across_editions = tier_lane_sources(other, edition_slugs, sources)
          probe = filters.merge(limit: 1)
          (across[:sources] != [] && !lane_missing && searcher.run(query, **probe, **across).any?) ||
            (across_editions != [] && editions.run(query, **probe, sources: across_editions).any?)
        end
        json(with_tier(payload, record))
      end

      # One sibling-edition hit: the ORIGINAL passage (the hit), the
      # matching translation line (urn, language, bracketed snippet) and
      # the span of the original that line covers (show --parallel's
      # labels; covers_last null when the look-ahead was cut).
      def edition_match(result, slugs)
        match = { urn: result.urn, language: result.language, license_class: result.license_class,
                  source: slugs[result.urn], document: result.document_title,
                  translation_urn: result.translation_urn, translation_language: result.translation_language,
                  snippet: result.snippet, covers_first: result.covers_first, covers_last: result.covers_last,
                  text: truncate(result.text) }
        match[:translator] = result.translator if result.translator
        match.merge(credit_field(result))
      end

      # The registry slugs whose sibling editions are translations
      # (`translations: true`); none without a registry handle.
      def translation_source_slugs
        registry = resolve(@registry)
        return [] unless registry

        slugs = []
        registry.each_source { |entry| slugs << entry.slug if entry.translations }
        slugs
      end

      # The annotation-layer lane (the CLI's search --annotations,
      # Query::AnnotationSearch): the declared searchable layers held in
      # passage annotations, hits the passages themselves. Desk rule: an
      # unbuilt lane is the honest build-hint note, never a scan.
      def annotations_search(args)
        lane_conflicts!(args, "annotations", ANNOTATIONS_ARGS)
        query = string_arg(args, "query") or raise InvalidArguments, "annotations needs a query"
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        refused = restricted_license_note(license, include_restricted) and return refused

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, sources = search_scope(args, catalog)
        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        searcher = Query::AnnotationSearch.new(catalog: catalog, fulltext: resolve(@fulltext))
        tier = lane_tier_scope(args, source, catalog, bounded: false)
        lane = { lang: args["lang"], license: license, source: source, **held_out_licenses(include_restricted) }
        lane_slugs = Array(searcher.scope).map(&:first)
        read = tier_lane_read(tier, lane_slugs, sources)
        results = read[:sources] == [] ? [] : searcher.run(query, **lane, **read, limit: limit + 1)
        results = results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) } unless include_restricted
        shown = results.first(limit)
        slugs = sources_by_urn(catalog, shown.map(&:urn))
        payload = {
          matches: shown.map do |result|
            { urn: result.urn, language: result.language, license_class: result.license_class,
              source: slugs[result.urn], document: result.document_title, layer: result.layer,
              snippet: result.snippet, text: truncate(result.text) }.merge(credit_field(result))
          end,
          note: lane_note(results, limit, "declared annotation layers; hits are the layer-bearing passages",
                          searcher.incomplete_hint),
          coverage: searcher.scope.map { |slug, passages| { source: slug, passages: passages } }
        }
        json(with_tier(payload, lane_tier_record(tier, catalog, short: results.size < limit,
                                                                source: source) do |other|
          across = tier_lane_read(other, lane_slugs, sources)
          across[:sources] != [] && searcher.run(query, **lane, **across, limit: 1).any?
        end))
      rescue Query::AnnotationSearch::IndexMissing => e
        note(e.message)
      end

      # The token-gloss lane (the CLI's search --gloss WORD with no query,
      # Query::GlossSearch): every word upstream glosses WORD, across
      # lemmas — one hit per word with its first attestation. Desk rule: an
      # unbuilt lane is the honest build-hint note, never a scan.
      def gloss_search(args)
        lane_conflicts!(args, "gloss", GLOSS_ARGS)
        gloss = string_arg(args, "gloss") or raise InvalidArguments, "gloss needs a word, e.g. king"
        license = license_arg(args)
        include_restricted = args["include_restricted"] == true
        refused = restricted_license_note(license, include_restricted) and return refused

        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, sources = search_scope(args, catalog)
        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        searcher = Query::GlossSearch.new(catalog: catalog, fulltext: resolve(@fulltext))
        tier = lane_tier_scope(args, source, catalog, bounded: false)
        lane = { lang: args["lang"], license: license, source: source, **held_out_licenses(include_restricted) }
        lane_slugs = Array(searcher.scope).map(&:first)
        read = tier_lane_read(tier, lane_slugs, sources)
        results = read[:sources] == [] ? [] : searcher.run(gloss, **lane, **read, limit: limit + 1)
        results = results.reject { |r| EXCLUDED_LICENSE_CLASSES.include?(r.license_class) } unless include_restricted
        payload = {
          matches: results.first(limit).map do |result|
            { lemma: result.lemma, form: result.form, gloss: result.gloss, source: result.source,
              language: result.language, tokens: result.tokens, passages: result.passages, urn: result.urn,
              license_class: result.license_class, document: result.document_title }.merge(credit_field(result))
          end,
          note: lane_note(results, limit, "upstream token glosses across lemmas; urn = the word's first " \
                                          "attestation — every attestation: lemma + gloss",
                          searcher.incomplete_hint),
          coverage: searcher.scope.map { |slug, words, tokens| { source: slug, words: words, tokens: tokens } }
        }
        json(with_tier(payload, lane_tier_record(tier, catalog, short: results.size < limit,
                                                                source: source) do |other|
          across = tier_lane_read(other, lane_slugs, sources)
          across[:sources] != [] && searcher.run(gloss, **lane, **across, limit: 1).any?
        end))
      rescue Query::GlossSearch::IndexMissing => e
        note(e.message)
      end

      # The sense desk (the CLI's `nabu sense TERM`, Query::Senses): the
      # matched senses and the passages citing them, each hit with its
      # citing tokens. Precompiled pairs only — an unbuilt index or an
      # absent shelf is a corpus STATE (note), never a scan.
      def sense_search(args)
        lane_conflicts!(args, "sense", SENSE_ARGS)
        term = string_arg(args, "sense") or raise InvalidArguments, "sense needs a sense id or a sense name"
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        return note(NO_FACET_MAP_NOTE) unless @facet_map

        include_restricted = args["include_restricted"] == true
        limit = clamp(args["limit"], default: Query::Senses::DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        source, = search_scope(args, catalog)
        result = Query::Senses.new(catalog: catalog, facet_map: @facet_map)
                              .run(term, gloss: args["sense_gloss"] == true, source: source, limit: limit)
        licenses = licenses_by_urn(catalog, result.hits.map(&:urn))
        hits = result.hits.reject { |hit| withhold?(licenses[hit.urn], include_restricted) }
        json(type: "sense", query: result.query, sense_total: result.sense_total,
             passage_total: result.passage_total,
             senses: result.senses.map do |sense|
               { id: sense.id, shelf: sense.shelf, urn: sense.urn, headword: sense.headword,
                 gloss: sense.gloss, passages: sense.passages }
             end,
             matches: hits.map do |hit|
               { urn: hit.urn, language: hit.language, license_class: licenses[hit.urn], source: hit.source,
                 text: truncate(hit.text), tokens: hit.tokens.map { |token| sense_token_row(token) } }
             end,
             note: sense_note(result, hits))
      rescue Query::Senses::Error => e
        note(e.message)
      end

      # -- search internals --------------------------------------------------------

      # The scan/count flags (the CLI's --scan/--count): :scan, :count or
      # nil. Neither composes with near/words (their own paths), nor with
      # each other (a count already walks every match).
      def search_walk(args, near:, words:)
        scan = args["scan"] == true
        count = args["count"] == true
        return nil unless scan || count
        raise InvalidArguments, "count totals every match already — give scan or count, not both" if scan && count
        if near || words
          raise InvalidArguments, "#{scan ? 'scan walks' : 'count totals'} plain query or lemma search — " \
                                  "not near/words"
        end

        scan ? :scan : :count
      end

      # scan needs a filter (the CLI's --scan rule): an unfiltered term is
      # plain search's job.
      def scan_filter_required!(filters, mode)
        keys = mode == :lemma ? LEMMA_WALK_FILTERS : TEXT_WALK_FILTERS
        return if keys.any? { |key| filters[key] } || Array(filters[:sources]).any? || filters[:facets]&.any?

        raise InvalidArguments, "scan is the filter-first walk — give a filter (#{keys.join('/')}/axis" \
                                "/facets); an unfiltered term is plain search's job"
      end

      # The count payload (count: true): the exact total under the filters.
      # Restricted license classes are held out of the total unless
      # include_restricted — subtracted class by class, so the number never
      # reveals what the page would withhold.
      def count_search(mode, term, catalog:, fulltext:, include_restricted:, filters:, left_out: nil,
                       tier_scope: nil)
        @counted_consonants = nil
        parts = tier_parts(tier_scope, catalog) do |part|
          exact_total(mode, term, catalog: catalog, fulltext: fulltext, include_restricted: include_restricted,
                                  filters: filters, tier_scope: part)
        end
        total = parts&.values&.sum ||
                exact_total(mode, term, catalog: catalog, fulltext: fulltext, include_restricted: include_restricted,
                                        filters: filters, tier_scope: tier_scope)
        held_out = include_restricted ? "" : " (restricted license classes held out)"
        stage = @counted_stage
        within = " in #{stage.name}" if stage
        note = if @counted_floor
                 "at least #{total} matching #{total == 1 ? 'passage' : 'passages'}#{within}#{held_out} — " \
                   "#{@counted_floor}"
               else
                 "#{total} matching #{total == 1 ? 'passage' : 'passages'}#{within} — every match counted under " \
                   "the filters, never sampled#{held_out}"
               end
        note += "; #{@counted_copies}" if @counted_copies
        note += "; #{@counted_consonants}" if @counted_consonants
        counted_note = @counter.respond_to?(:tier_note) ? @counter.tier_note : nil
        payload = with_tier({ count: total, note: note },
                            lane_tier_record(tier_scope, catalog, short: false, source: nil, note: counted_note))
        payload[:count_bounded] = true if @counted_floor
        payload[:stage] = { lect: stage.lect, name: stage.name } if stage
        if parts
          payload[:parts] = parts
          payload[:note] = "#{payload[:note]} — of them in the core #{parts['core']}, " \
                           "in the print tier #{parts['print']}"
        end
        json(with_left_out(payload, left_out))
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # The exact total under the filters (count: true, and total: true
      # beside a page). Restricted license classes are held out unless
      # include_restricted; @counted_floor is set when only a floor could
      # be counted.
      def exact_total(mode, term, catalog:, fulltext:, include_restricted:, filters:, tier_scope: nil)
        exclude = include_restricted ? [] : EXCLUDED_LICENSE_CLASSES
        @total_tier = tier_scope
        total = search_total(mode, term, catalog: catalog, fulltext: fulltext, filters: filters, exclude: exclude)
        @counted_stage = @counter.language_stage
        @counted_copies = @counter.respond_to?(:copies_note) ? @counter.copies_note : nil
        @counted_floor = @counter.respond_to?(:count_note) ? @counter.count_note : nil
        return total if mode == :lemma

        # The lemma count holds the classes out itself (layer rows by their
        # own class, LemmaSearch#count); the text count subtracts them here,
        # tally by tally under the consonant judge (Query::Search#count).
        tally = @counter.consonant_tally
        held = []
        if !include_restricted && filters[:license].nil?
          held = EXCLUDED_LICENSE_CLASSES.map do |klass|
            search_total(mode, term, catalog: catalog, fulltext: fulltext, filters: filters.merge(license: klass))
            @counter.consonant_tally
          end
        end
        counted_consonants(tally, held)
      end

      # The text count's total under the consonant judge, as `search
      # --count` gives it: the matches that keep the consonants as typed,
      # the fold when none does; @counted_consonants is the note. A like
      # word set aside in a held-out class is not named by its forms — the
      # count never says what it holds out.
      def counted_consonants(tally, held)
        whole = held.reduce(tally) { |sum, part| sum - part }
        note = if held.any? { |part| part.set_aside.positive? } && whole.set_aside.positive?
                 "the consonants as typed: passages holding only a like word under the fold set aside — " \
                   "fold: true includes them"
               else
                 whole.note
               end
        # Over the core and the print tier, the first part that sets a
        # like word aside names it.
        @counted_consonants ||= note
        whole.total
      end

      # offset/total (the paging pair): [offset, total wanted?]. Offset
      # pages any query or lemma page but a count (a count has no rows);
      # total is the count beside a page, so it goes where count goes.
      def search_paging(args, walk:, near:, words:)
        offset = int_arg(args, "offset") || 0
        raise InvalidArguments, "offset is a whole number of 0 or more" if offset.negative?
        raise InvalidArguments, "count answers a number, not a page — drop offset" if offset.positive? && walk == :count

        with_total = args["total"] == true
        if with_total && (walk || near || words)
          raise InvalidArguments, "total counts plain query or lemma search beside its page — not near/words/" \
                                  "scan, and count already answers the total"
        end
        [offset, with_total]
      end

      # A page past the last match: no matches here, the total when asked.
      def past_last_page(offset, total, left_out)
        payload = { matches: [], offset: offset, note: "no matches past the first #{offset}" }
        payload[:total] = total if total
        payload[:total_note] = @total_note if @total_note
        json(with_left_out(payload, left_out))
      end

      # The exact total beside a page, counted within TOTAL_BUDGET_S: a
      # count that would take longer (a common word over a large
      # language) is stopped and said in `total_note`, so a page never
      # waits minutes for its number; `count` counts it with no limit.
      def budgeted_total(*databases, &)
        @total_note = nil
        connections = databases.compact.uniq
        with_deadline(connections, TOTAL_BUDGET_S, &)
      rescue Sequel::DatabaseError, TotalOverBudget => e
        raise unless e.is_a?(TotalOverBudget) || e.message.match?(/interrupt/i)

        @total_note = "the exact total takes longer than #{TOTAL_BUDGET_S} seconds to count here — " \
                      "count: true counts it on its own"
        nil
      end

      # Runs the block on this thread's connections of +databases+; past
      # +seconds+ a watchdog interrupts whatever statement runs on them,
      # again every 50 ms (a count walks in many statements, and an
      # interrupt stops only the one running), until the block ends.
      def with_deadline(databases, seconds, held = [], &)
        if databases.empty?
          finished = false
          counting = Thread.current
          watchdog = Thread.new do
            sleep seconds
            stop_at = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 1
            until finished
              held.each { |connection| connection.interrupt if connection.respond_to?(:interrupt) }
              # Work between statements (ids gathered and summed in Ruby)
              # is stopped too, a second after the statements are.
              if Process.clock_gettime(Process::CLOCK_MONOTONIC) > stop_at
                counting.raise(TotalOverBudget, "total over budget")
                break
              end
              sleep 0.05
            end
          end
          begin
            return yield
          ensure
            finished = true
            watchdog.kill
            watchdog.join
          end
        end

        head, *rest = databases
        head.synchronize { |connection| with_deadline(rest, seconds, held + [connection], &) }
      end

      # The paging keys on a page (present-only: offset when positive,
      # total when asked), and the matches' place in the whole on the note.
      def with_page_keys(result, offset:, total:)
        return result unless offset.positive? || total || @total_note

        payload = JSON.parse(result[:content].fetch(0).fetch(:text))
        return result unless payload.is_a?(Hash) && payload["matches"].is_a?(Array)

        shown = payload["matches"].size
        if offset.positive? && shown.positive?
          payload["note"] = "matches #{offset + 1}–#{offset + shown} — #{payload['note']}"
          payload["offset"] = offset
        end
        if total
          payload["total"] = total
          payload["total_bounded"] = true if @counted_floor
        end
        payload["total_note"] = @total_note if @total_note
        json(payload)
      rescue JSON::ParserError
        result
      end

      def search_total(mode, term, catalog:, fulltext:, filters:, exclude: [])
        facets = (filters[:facets] || {}).merge(filters[:kind] ? { "kind" => filters[:kind] } : {})
        if mode == :lemma
          @counter = Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext, lects: filters[:lects] || :auto)
          @counter.tier_scope = @total_tier
          return @counter.count(term, **filters.slice(:lang, :license, :morph, :gloss, :source, :sources,
                                                      :from, :to, :place, :lect, :script, :date_basis,
                                                      :loans, :within),
                                      gold_only: filters[:gold_only] == true,
                                      facets: facets.empty? ? nil : facets, exclude: exclude)
        end

        @counter = Query::Search.new(catalog: catalog, fulltext: fulltext, lects: filters[:lects] || :auto)
        @counter.tier_scope = @total_tier
        @counter.count(term, **filters.slice(:lang, :license, :from, :to, :place, :meter, :meter_pattern,
                                             :lect, :script, :date_basis, :source, :sources, :loans, :within),
                             facets: facets.empty? ? nil : facets, consonants: filters[:fold] != true)
      end

      # [term, :text | :lemma], enforcing the XOR.
      # Split note: also read by nabu_concord (tools/concord.rb); kept with its primary user.
      # Suffix/infix/single-character patterns the word index cannot answer
      # (Query::Pattern) are a usage error naming what works — the CLI's
      # refusal, never a silent rewrite into a different query.
      def refuse_word_patterns!(terms)
        terms.compact.each do |term|
          message = Query::Pattern.word_refusal(term, surface: :mcp)
          raise InvalidArguments, message if message
        end
      end

      def search_term(args)
        query = string_arg(args, "query")
        lemma = string_arg(args, "lemma")
        unless [query, lemma].compact.size == 1
          raise InvalidArguments, "give exactly one of query (full-text) or lemma (dictionary form)"
        end

        lemma ? [lemma, :lemma] : [query, :text]
      end

      # Morphology with no lemma and no query: one language's (or one
      # source's) annotated passages walked for the morphology, whatever the
      # lemma (Query::LemmaSearch#morph_scan) — the command line's
      # `search --morph ... --lang ...`, one code path. Composes with lang,
      # source, license, limit, count and include_restricted only.
      def morph_walk_search(args)
        others = %w[near gloss sense translations annotations fuzzy similar_to scan from to century place kind
                    facets meter lect script sort words by_work exact word gold_only loans within fold]
                 .select { |key| !args[key].nil? && args[key] != false }
        unless others.empty?
          raise InvalidArguments, "morph without lemma composes with lang, source, license, limit and count " \
                                  "only — not #{others.join(', ')}"
        end
        morph = string_arg(args, "morph")
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, = search_scope(args, catalog)
        unless args["lang"] || source
          raise InvalidArguments, "morph without lemma needs lang or source: the walk reads one language's " \
                                  "or one source's annotated passages"
        end
        fulltext = search_index(:lemma) or return note(LEMMA_REBUILDING_NOTE)
        license = license_arg(args)
        exclude = args["include_restricted"] == true ? [] : EXCLUDED_LICENSE_CLASSES
        searcher = Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext)
        scope = { lang: args["lang"], source: source, license: license, exclude: exclude }
        if args["count"] == true
          total = searcher.morph_scan_count(morph, **scope)
          return json({ count: total, note: "#{total} matching #{total == 1 ? 'passage' : 'passages'} — every " \
                                            "annotated passage of the scope walked, never sampled" })
        end

        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        results = searcher.morph_scan(morph, limit: limit, **scope)
        render_search(results, limit: limit, catalog: catalog, incomplete: searcher.incomplete_hint)
      rescue Query::MorphFacets::Error, Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # The token query (Query::TokenSearch): the command line's `search
      # --tokens … --lang …`, one code path. Each match is a hit with the
      # matched words marked in its snippet and their analyses in `words`.
      def token_search(args)
        others = args.keys.reject { |key| TOKEN_ARGS.include?(key) || args[key].nil? || args[key] == false }
        unless others.empty?
          raise InvalidArguments, "tokens composes with lang, source, license, limit, count and scan only — " \
                                  "not #{others.join(', ')}"
        end
        pattern = string_arg(args, "tokens")
        catalog = resolve(@catalog) or return note(NO_CORPUS_NOTE)
        source, = search_scope(args, catalog)
        unless args["lang"] || source
          raise InvalidArguments, "tokens needs lang or source: the walk reads one language's or one source's " \
                                  "annotated passages"
        end

        fulltext = search_index(:lemma) or return note(LEMMA_REBUILDING_NOTE)
        exclude = args["include_restricted"] == true ? [] : EXCLUDED_LICENSE_CLASSES
        searcher = Query::TokenSearch.new(catalog: catalog, fulltext: fulltext)
        scope = { lang: args["lang"], source: source, license: license_arg(args), exclude: exclude,
                  ceiling: args["scan"] == true ? nil : Query::TokenSearch::WALK_CEILING }
        return json(token_total_payload(searcher.count(pattern, **scope))) if args["count"] == true

        limit = clamp(args["limit"], default: SEARCH_DEFAULT_LIMIT, max: SEARCH_MAX_LIMIT)
        hits = searcher.run(pattern, limit: limit, **scope)
        json(token_page_payload(hits, limit: limit, incomplete: searcher.incomplete_hint))
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      def token_total_payload(total)
        read = if total.complete
                 "every annotated passage of the scope read"
               else
                 "the walk read the first #{total.read} passages and stopped (scan: true reads every one)"
               end
        { count: total.matches, passages: total.passages, complete: total.complete,
          note: "#{'at least ' unless total.complete}#{total.matches} matches in #{total.passages} passages " \
                "— #{read}" }
      end

      def token_page_payload(hits, limit:, incomplete:)
        matches = hits.map do |hit|
          payload = { urn: hit.urn, language: hit.language, license_class: hit.license_class,
                      source: hit.source, document: hit.document_title, ref: hit.ref,
                      snippet: "#{hit.left}#{Query::MatchMark.wrap(hit.match)}#{hit.right}",
                      words: hit.words.map { |word| word.to_h.reject { |_, value| value.nil? || value == "" } } }
          payload.delete(:ref) unless hit.ref
          payload[:credit] = hit.credit if hit.credit
          hit.tier == "gold" ? payload : payload.merge(lemma_tier: hit.tier)
        end
        note = if hits.empty?
                 "no matches"
               elsif hits.size >= limit
                 "#{hits.size} #{hits.size == 1 ? 'match' : 'matches'} in passage order, the page full — " \
                   "count: true totals the scope"
               else
                 "#{hits.size} #{hits.size == 1 ? 'match' : 'matches'} in passage order"
               end
        note = "#{note} — #{incomplete}" if incomplete
        { matches: matches, note: note }
      end

      # The morph facet string beside a lemma (morph with neither lemma nor
      # query is #morph_walk_search; beside a text query it is refused). nil
      # when absent. Malformed facets raise via the query layer (rescued in #search).
      def search_morph(args, mode)
        morph = string_arg(args, "morph")
        return nil if morph.nil?
        unless mode == :lemma
          raise InvalidArguments, "morph goes with lemma, or alone with lang or source (a morphology walk) — " \
                                  "not with a text query"
        end

        morph
      end

      # The token-gloss word (Query::TokenGlosses), only valid WITH a lemma —
      # it filters the lemma-anchored token pass, exactly like morph.
      def search_gloss(args, mode)
        gloss = string_arg(args, "gloss")
        return nil if gloss.nil?
        raise InvalidArguments, "gloss requires lemma (the gloss filter is anchored on a lemma)" unless mode == :lemma

        gloss
      end

      # The proximity term (P14-8), or nil. Composes with query OR lemma anchor
      # but NOT with the token filters (morph/gloss: token-narrowed proximity
      # is out of scope), so such a combination is a clear usage error like
      # the CLI's.
      def search_near(args, token_filter)
        near = string_arg(args, "near")
        return nil if near.nil?
        if token_filter
          raise InvalidArguments,
                "near does not compose with morph/gloss (token-narrowed proximity is out of scope)"
        end

        near
      end

      # The fulltext handle when the index this mode needs is present; nil
      # during the mid-reindex window (Indexer.rebuild! drops the tables first).
      # Split note: also read by nabu_concord and nabu_parallels; kept with its primary user.
      def search_index(mode)
        fulltext = resolve(@fulltext)
        return nil unless fulltext&.table_exists?(Store::Indexer::TABLE)
        return nil if mode == :lemma && !fulltext.table_exists?(Store::Indexer::LEMMA_TABLE)

        fulltext
      end

      # Resolve the timeline args (P15-2) — for query, lemma and near alike
      # (one CatalogJoin filter under every lane). `century` is shorthand for
      # a from/to window; year 0 and from>to are rejected with a clear
      # message (the reviewed guards).
      def search_date(args)
        from = int_arg(args, "from")
        to = int_arg(args, "to")
        century = int_arg(args, "century")
        place = string_arg(args, "place")
        return [nil, nil, nil] unless from || to || century || place

        if century
          raise InvalidArguments, "century is shorthand for from/to — use one or the other" if from || to
          raise InvalidArguments, "there is no century 0 (1st c. CE is 1, 1st c. BCE is -1)" if century.zero?

          from, to = Nabu::Timeline.century_bounds(century)
        end
        raise InvalidArguments, "there is no year 0 (1 BCE is -1, 1 CE is 1)" if from&.zero? || to&.zero?
        raise InvalidArguments, "from #{from} is after to #{to} (BCE years are negative)" if from && to && from > to

        [from, to, place]
      end

      # The date-basis arg (P123-4, the P122-1 CLI --date-basis's exact
      # semantics) — every lane the timeline filters. The class list is
      # parsed once here, so an unknown (or empty) class is refused as an
      # argument error naming the known set, never a silent empty page.
      def search_date_basis(args)
        value = string_arg(args, "date_basis")
        return nil if value.nil?

        Query::DateBasis.parse(value)
      rescue InvalidArguments
        raise
      rescue Nabu::Error => e
        raise InvalidArguments, e.message
      end

      # The kind facet arg (P100-5, the P99 CLI --kind's exact semantics).
      # Threaded as the facets hash entry the CLI's facet_filters builds, so
      # the family matching lives once, in CatalogJoin#kind_exists.
      def search_kind(args) = string_arg(args, "kind")

      # The generic facet filter (the CLI search --facet parity). Threaded
      # into the same facets hash kind rides (run_search), so the
      # document-or-passage grain matching lives once, in CatalogJoin.
      def search_facets(args) = facets_arg(args)

      # The script filter arg (P75 C-2); tag shape/fold is enforced once in
      # Search#script_code.
      def search_script(args) = string_arg(args, "script")

      # [exact, word, gold_only], each refused where the command line
      # refuses its flag: exact and word filter the words of a plain text
      # query (not near, words, scan or a count); gold_only narrows a
      # lemma page (not near).
      def search_match_flags(args, term, mode, near:, words:, walk:, with_total:)
        exact = args["exact"] == true
        word = args["word"] == true
        gold_only = args["gold_only"] == true
        if exact || word
          named = [("exact" if exact), ("word" if word)].compact.join(" and ")
          if mode != :text || near || words || walk || with_total
            raise InvalidArguments, "#{named} filter the words of a plain text query — not lemma, near, words, " \
                                    "scan, count or total"
          end
          message = (Query::Search.word_refusal_for(term) if word)
          raise InvalidArguments, message if message
        end
        if gold_only && (mode != :lemma || near)
          raise InvalidArguments, "gold_only narrows a lemma search to its gold rows — it needs lemma, not near"
        end

        [exact, word, gold_only]
      end

      # The consonant fold (the CLI's --fold): a text query's page, scan,
      # count or total, as Query::Search takes it.
      def search_fold(args, mode, near:)
        return false unless args["fold"] == true
        return true if mode == :text && near.nil?

        raise InvalidArguments, "fold reads the consonants of a text query's hits — not lemma or near"
      end

      # The geo-radius filter "LAT,LON,KM" as three numbers, or nil — the
      # ranges Query::Search#within_spec enforces, refused here in words.
      def search_within(args)
        spec = string_arg(args, "within") or return nil
        lat, lon, km = values = spec.split(",").map { |part| Float(part.strip, exception: false) }
        return values if values.size == 3 && values.none?(&:nil?) && lat.abs <= 90 && lon.abs <= 180 && km.positive?

        raise InvalidArguments, "within takes \"LAT,LON,KM\" — latitude −90..90, longitude −180..180, a positive " \
                                "radius in km (59.86,17.64,50) — got #{spec.inspect}"
      end

      # The sort arg: "date" orders lemma hits oldest first
      # (Query::LemmaSearch sort: :date) — lemma only, a page (not near,
      # scan or count).
      def search_sort(args, mode, near)
        value = string_arg(args, "sort")
        return nil if value.nil?
        raise InvalidArguments, "sort takes \"date\" (oldest first) — got #{value.inspect}" unless value == "date"
        if mode != :lemma || near || args["scan"] == true || args["count"] == true
          raise InvalidArguments, "sort: \"date\" orders lemma hits by their documents' dates — it needs " \
                                  "lemma and does not compose with near, scan or count"
        end

        :date
      end

      # Returns [results, incomplete_hint, rank_note] — the hint is the query
      # layer's exhausted-inner-window announcement (P35-6), nil on an honest
      # page; rank_note (P42-2) is Search's skipped-rank clause when the term
      # was too common to rank (plain text mode only — the other searchers
      # never guard, so theirs is always nil).
      def run_search(mode, term, catalog:, fulltext:, lang:, license:, limit:, near: nil, window: nil, morph: nil,
                     from: nil, to: nil, place: nil, kind: nil, facets: nil, meter: nil, meter_pattern: nil,
                     words: false, lect: nil, lects: nil, script: nil, date_basis: nil, gloss: nil,
                     source: nil, sources: nil, scan: false, sort: nil, exclude: [], tier_scope: nil, snippets: true,
                     reach: 1, exact: false, word: false, gold_only: false, loans: nil, within: nil, fold: false)
        # kind is one more named facet (the CLI's facet_filters shape); an
        # explicit kind arg wins over a facets "kind" key.
        facets = (facets || {}).merge(kind ? { "kind" => kind } : {})
        documents = { from: from, to: to, place: place, facets: facets.empty? ? nil : facets, lect: lect,
                      script: script, date_basis: date_basis, loans: loans, within: within }
        results, searcher =
          if near
            searcher = Query::Proximity.new(catalog: catalog, fulltext: fulltext, lects: lects || :auto)
            searcher.tier_scope = tier_scope
            [searcher.run(query: mode == :lemma ? nil : term, lemma: mode == :lemma ? term : nil,
                          near: near, window: window, lang: lang, license: license, limit: limit,
                          source: source, sources: sources, **documents), searcher]
          elsif mode == :lemma
            # The scan walks a per-book edition in the verse hub's book order.
            book_order = Query::BookOrder.from_registry(resolve(@alignments)) if scan
            searcher = Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext, lects: lects || :auto,
                                              book_order: book_order)
            searcher.tier_scope = tier_scope
            walk = scan ? { walk_ceiling: nil } : {}
            [searcher.run(term, lang: lang, license: license, limit: limit, morph: morph, gloss: gloss,
                                source: source, sources: sources, sort: sort, exclude: exclude, **documents,
                                gold_only: gold_only, **walk), searcher]
          elsif scan
            searcher = Query::Search.new(catalog: catalog, fulltext: fulltext, lects: lects || :auto)
            searcher.tier_scope = tier_scope
            [searcher.run_scan(term, lang: lang, license: license, limit: limit,
                                     from: from, to: to, place: place, script: script, date_basis: date_basis,
                                     facets: facets.empty? ? nil : facets, meter: meter,
                                     meter_pattern: meter_pattern, lect: lect, source: source,
                                     sources: sources, loans: loans, within: within, fold: fold), searcher]
          else
            searcher = Query::Search.new(catalog: catalog, fulltext: fulltext,
                                         tibetan_words: words ? tibetan_words_seam : nil,
                                         lects: lects || :auto)
            searcher.tier_scope = tier_scope
            [searcher.run(term, lang: lang, license: license, limit: limit,
                                from: from, to: to, place: place, script: script, date_basis: date_basis,
                                facets: facets.empty? ? nil : facets,
                                meter: meter, meter_pattern: meter_pattern, words: words, lect: lect,
                                source: source, sources: sources, snippets: snippets, reach: reach,
                                exact: exact, word: word, loans: loans, within: within, fold: fold), searcher]
          end
        rank_note = searcher.respond_to?(:rank_note) ? searcher.rank_note : nil
        meter_note = searcher.respond_to?(:meter_note) ? searcher.meter_note : nil
        words_note = searcher.respond_to?(:words_note) ? searcher.words_note : nil
        word_grain = searcher.respond_to?(:word_grain) ? searcher.word_grain : nil
        place_note = searcher.respond_to?(:place_note) ? searcher.place_note : nil
        # the query's script reading and the consonants set aside ride the
        # same free-text note clause (no new key)
        reading = %i[script_note consonant_note].filter_map do |name|
          searcher.public_send(name) if searcher.respond_to?(name)
        end
        place_note = [*reading, place_note].compact.join(" — ") unless reading.empty?
        date_note = (lemma_date_note(searcher.undated_count, results) if sort)
        [results, searcher.incomplete_hint, rank_note, meter_note, words_note, word_grain, place_note, date_note,
         searcher]
      end

      # The date-ordered page's note clause: the order, the undated count
      # (never dropped silently) and the silver caution.
      def lemma_date_note(undated, results)
        note = "sorted by date, oldest first (each document in the century the lemma card gives it, then by " \
               "its dated row)"
        note += "; #{undated} attesting passage(s) in undated documents sort last" if undated.to_i.positive?
        silver = results.count { |result| result.tier == "silver" }
        if silver.positive?
          note += "; caution: #{silver} hit(s) rest on automatic (silver) lemmatization — check the reading " \
                  "before citing one as an early attestation"
        end
        note
      end

      # The word-grain seam behind nabu_search's words flag (P54-4): resolve
      # :auto lazily and memoize only a LOADED seam (the class comment on
      # @tibetan_words — re-detect while absent, load the CSV once).
      def tibetan_words_seam
        return @tibetan_words unless @tibetan_words == :auto

        loaded = Nabu::TibetanWords.load_default
        @tibetan_words = loaded if loaded
        loaded
      end

      # The meter facet args (P45-5), text mode only — the lemma/proximity
      # query classes do not carry the filter, so it is refused, never
      # silently ignored (the refusal-parity rule).
      def search_meter(args, mode, near)
        meter = string_arg(args, "meter")
        pattern = string_arg(args, "meter_pattern")
        return [nil, nil] unless meter || pattern

        raise InvalidArguments, "meter/meter_pattern compose with text search only, not lemma/near" if
          mode == :lemma || near

        [meter, pattern]
      end

      # The Tibetan word-grain flag (P54-4), text mode only — refusal parity
      # with the meter facet.
      def search_words?(args, mode, near)
        return false unless args["words"] == true

        raise InvalidArguments, "words composes with text search only, not lemma/near" if mode == :lemma || near

        true
      end

      # The lect filter arg (P57-4) — every lane. Resolves the module HERE
      # (not inside the query layer) so an absent module is a clean
      # caller-fixable InvalidArguments, mirroring the CLI's require_lects!
      # pre-check; returns [lect, lects] so run_search never re-resolves
      # the seam.
      def search_lect(args)
        lect = string_arg(args, "lect")
        staged = Query::LanguageStage.staged?(args["lang"])
        return [nil, nil] unless lect || staged

        lects = lects_seam
        unless lects
          raise InvalidArguments, "#{lect ? 'lect' : 'a stage in lang'} needs the language registry — " \
                                  "nabu-lects module not synced"
        end

        [lect, lects]
      end

      # by_work (the CLI's --by-work): plain text search only — refused,
      # never ignored, on a lemma/near/scan/words call.
      def search_by_work?(args, plain)
        return false unless args["by_work"] == true
        raise InvalidArguments, "by_work groups plain text search hits — not lemma/near/scan/words" unless plain

        true
      end

      # The ranked page under the precedence rule (Query::Precedence: the
      # earliest-composed holder of a quoted phrase first) and, with
      # by_work, folded one per passage held (Query::PassageCopies).
      # Returns [results cut to limit + 1, groups or nil, whether the rule
      # moved the head of the page].
      def order_and_fold(results, term:, lang:, catalog:, fulltext:, limit:, precedence:, by_work:, searcher: nil,
                         admit: nil)
        return [results.first(limit + 1), nil, false] unless precedence || by_work

        copies = Query::PassageCopies.new(catalog: catalog, fulltext: fulltext)
        ordered = if precedence
                    Query::Precedence.page_order(results, query: term, lang: lang, catalog: catalog,
                                                          copies: copies, searcher: searcher, admit: admit)
                  else
                    results
                  end
        groups = by_work ? copies.group(ordered).first(limit + 1) : nil
        shown = groups ? groups.map(&:hit) : ordered.first(limit + 1)
        [shown, groups, shown.first&.urn != results.first&.urn]
      end

      # The tier facts of the page: the tier read, the searched clause (with
      # the note when the tier could not be bounded), and — on a short page
      # — one bounded probe of the other tier: the searcher's own when it
      # has one (text search and scan), else the lane read again for one
      # hit (lemma, near).
      def tier_record(scope, searcher, short:, source:, catalog:, probe: nil)
        note = searcher.respond_to?(:tier_note) ? searcher.tier_note : nil
        lane_tier_record(scope, catalog, short: short, source: source, note: note) do |other|
          if searcher.respond_to?(:other_tier_match?)
            searcher.other_tier_match?(other)
          elsif probe
            probe.call(other)
          end
        end
      end

      # The lemma and near lanes' probe of another tier: the lane read
      # again under +other+ for one hit.
      def lane_probe(mode, term, near, window, args, catalog, fulltext)
        lambda do |other|
          filters = { lang: args["lang"], license: license_arg(args), limit: 1 }
          if near
            probe = Query::Proximity.new(catalog: catalog, fulltext: fulltext)
            probe.tier_scope = other
            probe.run(query: mode == :lemma ? nil : term, lemma: mode == :lemma ? term : nil, near: near,
                      window: window, **filters).any?
          else
            probe = Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext)
            probe.tier_scope = other
            probe.run(term, **filters).any?
          end
        end
      end

      def render_search(results, limit:, catalog:, incomplete: nil, rank_note: nil, meter_note: nil,
                        word_grain: nil, word_grain_note: nil, place_note: nil, groups: nil, precedence: false,
                        date_note: nil, form_of: nil, left_out: nil, tier: nil, twin_note: nil)
        # P54-4, present-only keys (additive to the frozen shape): word_grain
        # marks a page the Tibetan word-grain filter actually thinned
        # (filtered-out hits are simply absent); word_grain_note mirrors the
        # CLI degrade note when the flag could not filter.
        extra = {}
        extra[:word_grain] = true if word_grain
        extra[:word_grain_note] = word_grain_note if word_grain_note
        # The index tier read (present only when the library has a print
        # tier): its name, and in the note what it is and the other
        # tier's pointer.
        extra[:tier] = tier[:tier] if tier
        tier_clauses = tier ? [tier[:searched], tier[:pointer]].compact : []
        if results.empty?
          # form_of: present only when the missed lemma is an inflected form
          # the precompiled form index knows (lemma_form_of).
          extra[:form_of] = form_of[:rows] if form_of && !form_of[:rows].empty?
          return json(with_left_out({ matches: [],
                                      note: [tier ? "no matches in #{tier[:label]}" : "no matches",
                                             tier&.dig(:pointer), form_of&.dig(:clause), rank_note, meter_note,
                                             place_note,
                                             date_note, incomplete,
                                             "looking for a work by name? #{CLARIFY_HINT}"].compact.join(" — "),
                                      coverage: coverage_hint(catalog) }.merge(extra), left_out))
        end

        # The parallel corpus's file-id titles name the held editions
        # (Query::HeldTitles).
        shown = Query::HeldTitles.retitle(catalog, results.first(limit))
        sources = sources_by_urn(catalog, shown.map(&:urn))
        authors = Query::Show.authors_by_passage_urn(catalog, shown.map(&:urn))
        # The page's label facts in one keyed read set (Query::RecordLabels):
        # each hit's document date, lect, kind and place, never a read per hit.
        labels = record_labels(catalog)
        facts = labels.passages(shown.map(&:urn))
        anchors = Query::HitAnchors.for(catalog, shown.map(&:urn))
        note = if results.size > limit
                 "more than #{limit} matches, showing #{limit} — raise limit " \
                   "(max #{SEARCH_MAX_LIMIT}) or refine"
               else
                 "#{shown.size} matches, showing #{shown.size}"
               end
        # P42-2: the skipped-rank clause rides the existing free-text note —
        # additive, the frozen response shape gains no key. The meter facet's
        # source line (P45-5) rides the same way.
        note = "#{note} — #{rank_note}" if rank_note
        note = "#{note} — #{meter_note}" if meter_note
        note = "#{note} — #{place_note}" if place_note
        note = "#{note} — #{date_note}" if date_note
        note = "#{note} — #{incomplete}" if incomplete
        note = "#{note} — #{Query::Precedence::SEARCH_NOTE}" if precedence
        note = "#{note} — #{twin_note}" if twin_note
        note = "#{note} — #{BY_WORK_NOTE}" if groups
        tier_clauses.each { |clause| note = "#{note} — #{clause}" }
        folded = groups.to_a.to_h { |group| [group.hit.urn, group.others.map(&:urn)] }
        matches = shown.map do |result|
          payload = match_payload(result, sources)
          # author: present only when the hit's document names one (one
          # read for the page — the show card's author line).
          payload = payload.merge(author: authors[result.urn]) if authors[result.urn]
          # title: the work the hit comes from (the document's title, as
          # +document+ carries it), present only when held.
          title = Query::Search.held_title(result.document_title, result.urn)
          payload = payload.merge(title: title) if title
          # date: present only when the hit's document is dated (a sort:
          # "date" page already set it, undated included).
          fact = facts.fetch(result.urn, {})
          payload = payload.merge(date: fact[:date]) if fact[:date] && !payload.key?(:date)
          # The labels (present-only): language and lect by name, family,
          # kind, place.
          payload = payload.merge(hit_label_fields(labels, result.language, fact))
          # beside: present only on a hit that stands beside another passage
          # (a Masorah note's verse): its reference, urn and opening words.
          if anchors[result.urn]
            payload = payload.merge(beside: anchors[result.urn].map { |anchor| anchor.to_h.compact })
          end
          also = folded[result.urn]
          also.nil? || also.empty? ? payload : payload.merge(also_held_in: also)
        end
        json(with_left_out({ matches: matches, note: note }.merge(extra), left_out))
      end

      # How many documents the date window left out by their one known
      # bound (Query::OpenBounds — the CLI footer's count), under the
      # call's document filters and with the held-out licence classes off
      # unless include_restricted; nil with no window.
      # Split note: also read by nabu_concord (tools/concord.rb).
      def window_left_out(catalog, filters, include_restricted:)
        return nil unless filters[:from] || filters[:to]

        facets = (filters[:facets] || {}).merge(filters[:kind] ? { "kind" => filters[:kind] } : {})
        Query::OpenBounds.new(catalog: catalog, lects: filters[:lects] || :auto).left_out(
          from: filters[:from], to: filters[:to], lang: filters[:lang], lect: filters[:lect],
          hold_out: include_restricted ? nil : EXCLUDED_LICENSE_CLASSES, license: filters[:license],
          source: filters[:source], sources: filters[:sources], place: filters[:place],
          date_basis: filters[:date_basis], facets: facets.empty? ? nil : facets,
          script: filters[:script]&.strip&.downcase
        )
      end

      # +payload+ with the left-out count (present only when the window set
      # documents apart) and its sentence on the note.
      def with_left_out(payload, left_out)
        return payload unless left_out&.positive?

        payload.merge(window_left_out: left_out,
                      note: "#{payload[:note]} — #{Query::OpenBounds.sentence(left_out)}")
      end

      # A lemma miss on an inflected form (tulit): the lemmas the spelling
      # belongs to, from the precompiled form index (Query::FormOf — the
      # CLI's `lemma` / `search --lemma` parity). { rows:, clause: } or nil
      # when the word is itself a lemma there or nothing carries it; an
      # unbuilt index is a clause naming the build, never a scan.
      def lemma_form_of(term, lang, catalog, fulltext)
        lang = Query::LanguageStage.code(lang) if Query::LanguageStage.staged?(lang) # spellings are the language's
        found = Query::FormOf.new(catalog: catalog, fulltext: fulltext).run(term, language: lang)
        return { rows: [], clause: found.notes.last } if found.status == :unindexed
        return nil unless found.found?

        candidates = found.others
        return { rows: [], clause: Query::FormOf.filtered_lemma_clause(found) } if found.itself_a_lemma?
        return nil if candidates.empty?

        rows = candidates.map do |candidate|
          { lemma: candidate.lemma, passages_spelled: candidate.passages,
            attestations: candidate.attestations.transform_values(&:to_h), sources: candidate.sources }
        end
        { rows: rows,
          clause: "#{term} is not a lemma here — it is a form of #{found.listing(candidates)} " \
                  "(passages whose lemma rows carry the spelling, " \
                  "#{found.counted_in ? "in #{found.counted_in} only" : 'every language'}): search lemma: " \
                  "\"#{candidates.first.lemma}\"" }
      end

      def match_payload(result, sources)
        base = {
          urn: result.urn, language: result.language, license_class: result.license_class,
          source: sources[result.urn], document: result.document_title,
          text: truncate(result.text)
        }.merge(credit_field(result))
        if result.respond_to?(:lemma)
          # gloss (P11-4): the dictionary-shelf short gloss, nil-honest.
          # morph (P13-6): decoded morphology evidence, present only on a
          # --morph-filtered hit (nil otherwise, so ordinary lemma hits are
          # unchanged).
          # tier (P26-0, P34-3): present only on NON-gold hits — the CLI
          # mirror (silver/equivalence labeled per hit, gold unlabeled as
          # ever).
          # snippet: the stored text around the token carrying the lemma,
          # the token bracketed (Query::LemmaSnippet) — +text+ opens the
          # passage and may not reach the word.
          lemma_hit = base.merge(lemma: result.lemma, surface_forms: result.surface_forms,
                                 snippet: Query::LemmaSnippet.render(result.text, result.surface_forms),
                                 gloss: result.gloss)
          # lemma_tier: silver (automatic) or another non-gold lemma tier;
          # `tier` is its old spelling, kept beside it for one release.
          lemma_hit = lemma_hit.merge(lemma_tier: result.tier, tier: result.tier) unless result.tier == "gold"
          # token_gloss: upstream's own token-level gloss, present only for a
          # source carrying a registered gloss layer (Query::TokenGlosses).
          lemma_hit = lemma_hit.merge(token_gloss: result.token_gloss) if result.token_gloss
          # date: present only on a sort: "date" page — the document's dated
          # row ({span, basis, century}; an undated document's hit carries
          # span nil).
          lemma_hit = lemma_hit.merge(date: date_payload(result.date)) if result.date
          # passage_license_class: present only where the lemma row's class
          # (license_class) is stricter than its passage's own — a lemma
          # layer of another licence laid on the text (Store::LemmaLayers).
          if result.respond_to?(:passage_license_class) && result.passage_license_class
            lemma_hit = lemma_hit.merge(passage_license_class: result.passage_license_class)
          end
          result.morph ? lemma_hit.merge(morph: result.morph) : lemma_hit
        else
          # reading: present only on a hit held in Parra's colonial Mayan
          # letters — the snippet spelled out in the standard letters (the
          # CLI's "in standard letters" line).
          reading = Nabu::Query::ColonialSpelling.parra_reading(result.snippet)
          hit = base.merge(snippet: result.snippet)
          # elsewhere: the query's words in the passage that the snippet's
          # window does not show, present only when there are some.
          hit = hit.merge(elsewhere: result.elsewhere) if result.respond_to?(:elsewhere) && result.elsewhere.any?
          reading ? hit.merge(reading: reading) : hit
        end
      end

      def date_payload(date)
        return { span: nil, basis: nil, century: nil } unless date.dated?

        payload = { span: date.span, basis: date.date_class || "artifact",
                    basis_label: Nabu::Query::DateBasis.label(date.date_class),
                    century: Nabu::Timeline.century_label(date.century) }
        # the signed bounds beside the span, as on every text hit's date
        payload[:not_before] = date.not_before if date.not_before
        payload[:not_after] = date.not_after if date.not_after
        payload
      end

      # One line that makes "no matches" interpretable without a second call.
      # It reads the precompiled per-source census (source_stats, composed
      # as nabu_status composes it — milliseconds), never an aggregate over
      # the passages: that GROUP BY took minutes on the full library and
      # held the server. A catalog whose census is not built (no rows, or
      # override counts not derived yet) answers a short line saying so.
      # Split note: also read by nabu_concord (tools/concord.rb); kept with its primary user.
      def coverage_hint(catalog)
        unless coverage_census?(catalog)
          return "no matches here — the corpus census is not built, so coverage is not listed (nabu_status " \
                 "shows it once `nabu rebuild` or a sync derives it); the term may be absent, in an uncovered " \
                 "language, or spelled differently"
        end

        census = stats_census(catalog)
        languages = census.fetch(:languages).keys.compact.sort
        "corpus: #{catalog[:sources].count} sources, #{census.dig(:totals, :passages)} passages; " \
          "languages: #{languages.join(', ')} — the term may be absent, in an uncovered " \
          "language, or spelled differently; nabu_status shows full coverage"
      end

      # Is the census complete enough to compose without a live read: the
      # stats rows present, and every row's override passage counts derived?
      def coverage_census?(catalog)
        return false unless Store::SourceStats.available?(catalog) && !catalog[Store::SourceStats::TABLE].empty?

        stored = Store::SourceStats.override_passages(catalog)
        !stored.nil? && stored.values.none?(&:nil?)
      end

      def sense_note(result, hits)
        return "no indexed sense matches #{result.query.inspect} (an id, or a sense name)" if result.sense_total.zero?

        parts = ["#{result.sense_total} sense(s), #{result.passage_total} passage(s)"]
        listed = result.senses.size
        parts << "showing the #{listed} most-attested senses" if listed < result.sense_total
        parts << "showing #{result.hits.size} passage(s) — raise limit" if result.hits.size < result.passage_total
        withheld = result.hits.size - hits.size
        parts << "#{withheld} withheld (restricted license class)" if withheld.positive?
        parts.join(" — ")
      end

      # The lane composition check: any arg outside +allowed+ that is
      # actually set (not nil/false) is refused, named.
      def lane_conflicts!(args, lane, allowed)
        clash = args.reject { |key, value| allowed.include?(key) || value.nil? || value == false }.keys
        return if clash.empty?

        raise InvalidArguments, "#{lane} composes with #{(allowed - [lane]).join('/')} only (not #{clash.join(', ')})"
      end

      def restricted_license_note(license, include_restricted)
        return nil unless license && EXCLUDED_LICENSE_CLASSES.include?(license) && !include_restricted

        note("license class #{license} is excluded by default from this surface (it must never leak " \
             "casually); pass include_restricted: true to search it deliberately")
      end

      def lane_note(results, limit, lane, incomplete)
        line = if results.empty?
                 "no matches (#{lane})"
               elsif results.size > limit
                 "more than #{limit} matches, showing #{limit} — raise limit (max #{SEARCH_MAX_LIMIT}) or refine " \
                   "(#{lane})"
               else
                 "#{results.size} matches, showing #{results.size} (#{lane})"
               end
        incomplete ? "#{line} — #{incomplete}" : line
      end

      # Effective license class per passage urn (override beats source).
      def licenses_by_urn(catalog, urns)
        return {} if urns.empty?

        catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .join(:sources, id: Sequel[:documents][:source_id])
          .where(Sequel[:passages][:urn] => urns)
          .select(Sequel[:passages][:urn].as(:urn), license_expr.as(:license_class))
          .as_hash(:urn, :license_class)
      end
    end
  end
end
