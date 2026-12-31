# frozen_string_literal: true

module Nabu
  module MCP
    # The short text `tools/list` serves for each tool, and the help call
    # behind it. An assistant reads every tool's description and every
    # parameter's description before its first call, so what it reads there
    # is kept to what it needs to pick the tool and fill the arguments: the
    # routing line (the opening of the tool's full description, kept as it
    # is written there), the parameters, and one or two examples. The full
    # text — every lane's grammar, each edge case, every field of the
    # answer — stays in the tool's own constants (Tools::TOOLS) and is
    # served whole by `help: true` on any tool (Tools#help_answer).
    #
    # A parameter not named here is served with its own description, so a
    # parameter added to a tool's schema shows up at once; the suite's size
    # check (test/mcp/tool_briefs_test.rb) holds the total to the budget.
    module ToolBriefs
      # The ceiling on what `tools/list` makes an assistant read: every
      # tool's description plus every parameter description, in characters
      # (measured 2026-12-27 before the cut: 64,243 in all, nabu_search
      # alone 15,792). Set at 24,000 for twenty-one tools (23,960 used);
      # raised 2026-12-29 when nabu_vocab, nabu_person and nabu_kind joined
      # and the command line's remaining search, list, census, fold and
      # sense options became tool arguments, the briefs trimmed to fit.
      # const: a budget the project sets for the assistant's reading, not a corpus claim
      TOTAL_BUDGET = 27_500
      # const: a budget the project sets for the assistant's reading, not a corpus claim
      TOOL_BUDGET = 4_000

      HELP_PROPERTY = {
        type: "boolean",
        description: "true: answer with this tool's full guide (every parameter, every field) instead of " \
                     "running it; other arguments are ignored."
      }.freeze

      HELP_HINT = "help: true gives the full guide."

      LANG = "Language code (grc, lat, chu…)."
      LANG_STAGE = "Language code (grc, lat…), or a language with its stage (lat:med, grc:koi)."
      LICENSE = "Exact licence class."
      SOURCE = "One source slug (nabu_status lists them)."
      AXIS = "Research axes (classical, slavic, epigraphy…) or sets; comma-join for a union."
      FROM = "Earliest year, signed (-300 = 300 BCE)."
      TO = "Latest year, signed."
      CENTURY = "One century, signed (6 = 6th CE, -2 = 2nd BCE)."
      DATE_BASIS = "Date classes, comma-joined: artifact, attributed, composition, edition, silver."
      PLACE = "Provenance: a place ref (tm:2810), a name, or a LIKE pattern (oxyrhynch%)."
      SCRIPT = "Script tag (latn, xsux, egyd)."
      KIND = "Document kind, a family prefix (funerary, literary/narrative) or unknown/unmapped."
      FACETS = "{facet: pattern}, all must hold (e.g. {\"genre\": \"hymn%\"})."
      LECT = "Lect id; matches it and every lect under it (lat matches lat:med)."
      LOANS = "Words borrowed from this code (grc, hbo, arc, lat, egy)."
      QUALITY = "Text quality kept, e.g. \"edited,transcribed\" (no raw-ocr, machine-read)."
      MIN_QUALITY = "Keep this text quality or better."
      RESTRICTED = "Also serve private/restricted texts; only when the requester will honour the restriction."
      LEMMA_TIER = "gold or silver; `tier` gold/silver is its old name, read for one release."

      BRIEFS = {
        "nabu_search" => {
          description:
            "Search nabu, a local corpus of ancient texts (polytonic Greek, Latin, Old Church Slavonic, " \
            "Gothic, and more: literary editions, documentary papyri, gold treebanks, parallel English " \
            "translations). Give `query` (full text: words AND, \"phrase\", prefix*; accents optional) or " \
            "`lemma` (a dictionary form: every inflected attestation; add `morph`), then any filters. Lanes " \
            "that replace the ranked search: fuzzy, translations, annotations, sense, similar_to, gloss " \
            "without lemma. Hits are ranked and bounded, each with urn, language, license_class and source " \
            "— PRESERVE the licence fields when quoting; nabu_show opens a hit. E.g. {\"query\": \"μηνιν " \
            "αειδε\"}; {\"lemma\": \"λέγω\", \"morph\": \"mood=part\", \"lang\": \"grc\"}. #{HELP_HINT}",
          params: {
            query: "Full-text query; not with lemma.",
            similar_to: "A passage urn: its same-language semantic neighbours instead of a text search.",
            lemma: "Dictionary form: every attestation over the lemma index; not with query.",
            morph: "Morphology with lemma (or alone with lang/source): \"case=dat,number=pl\".",
            tokens: "With lang/source: words in CQP brackets, '[pos=\"ADP\"] [case=\"dat\"]'.",
            gloss: "With lemma: attestations whose token gloss holds this word; alone: words glossed so.",
            near: "Keep hits where this term is within `window` words of query or lemma.",
            window: "With near: words between the terms (0 = adjacent).",
            lang: LANG_STAGE, license: LICENSE, source: SOURCE, axis: AXIS, from: FROM, to: TO,
            century: CENTURY, date_basis: DATE_BASIS, place: PLACE, script: SCRIPT, kind: KIND,
            facets: FACETS, lect: LECT,
            meter: "Scanned passages of this meter (H, 'dactylic hexameter'); text search only.",
            meter_pattern: "Scanned passages of this foot pattern; text search only.",
            words: "Tibetan: keep hits that fall on word boundaries.",
            exact: "Text: its own glyphs, no fold.", word: "Text: whole words only.",
            gold_only: "With lemma: gold rows only.", loans: LOANS,
            within: "\"LAT,LON,KM\" geo radius.",
            sign: "Cuneiform sign (𒀝, AK, a value); it is the query.",
            charset: "Han text within this character set.",
            signset: "Cuneiform text within this sign set.",
            max_foreign: "Charset/signset: strangers allowed.",
            min_chars: "Charset: minimum distinct characters.",
            radical: "Han: a KangXi radical (1–214).",
            strokes: "Han: strokes N or A-B.", char_component: "Han: containing this component.",
            gloss_lines: "Search query in upstream token glosses.",
            fold: "Fold Ugaritic consonant marks (ḫlm ~ hlm).",
            fuzzy: "Fragment lane: query is a literal fragment (]μηνιν αει[; * anchors it).",
            translations: "Match query against the translations held; hits are the originals.",
            annotations: "Match query against annotation layers (spellings, notes); hits are the passages.",
            sense: "Word-sense lane: a sense id or name; passages citing it.",
            sense_gloss: "With sense: also match inside the sense's gloss.",
            betacode: "Read query, lemma and near as TLG Beta Code (mh=nin → μῆνιν).",
            scan: "Walk every match through the filters (when the note says the walk stopped).",
            count: "Return the exact total under the filters instead of a page.",
            by_work: "One hit per passage held; copies listed in also_held_in.",
            tier: "Every lane reads core by default; print = the printed books of 1500–1800; all = both.",
            quality: QUALITY, min_quality: MIN_QUALITY,
            sort: "With lemma: \"date\" serves the oldest attestations first.",
            limit: "Hits returned.",
            offset: "Hits to skip first (the next page).",
            total: "Also return the exact total beside the page.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_show" => {
          description:
            "Read the nabu corpus by urn: one passage, a whole document, an inclusive range, or a " \
            "parallel-aligned translation. Urns: passage urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1 · " \
            "document (drop the citation) · range <document-urn>:1.1-1.10 · a citation prefix lists " \
            "everything under it. Every passage carries urn, language and license_class — preserve them " \
            "when quoting; records add author, licence, upstream, works and citation where held. E.g. " \
            "{\"urn\": \"urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1\", \"parallel\": true}. #{HELP_HINT}",
          params: {
            urn: "Passage, document, range or citation-prefix urn.",
            parallel: "Align the same work's other-language edition line by line.",
            parallel_lang: "With parallel: the language of the other side.",
            max_passages: "Passages listed at most.",
            segmented: "Tibetan: add a word-segmented rendering.",
            senses: "Add each passage's token senses.",
            roots: "Quranic: word roots and headings.",
            context: "On a passage urn: also the N lines before and after it.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_concord" => {
          description:
            "Concordance (KWIC — keyword-in-context) over the local nabu corpus: one row per hit as left " \
            "context / matched keyword / right context, the keyword located in the PRISTINE edition text " \
            "(accents intact). Give `query` (as nabu_search) or `lemma`; the filters are nabu_search's. " \
            "Rows in corpus order unless `sort`; `total` counts the matching passages (a floor when " \
            "total_bounded); every payload carries a citable `manifest`. Each row carries urn, language, " \
            "license_class and source — PRESERVE them when quoting. E.g. {\"query\": \"μῆνιν\", \"lang\": " \
            "\"grc\", \"sort\": \"right1\"}. #{HELP_HINT}",
          params: {
            query: "Full-text query; not with lemma.",
            lemma: "Dictionary form; the keyword is each inflected form.",
            lang: LANG_STAGE, license: LICENSE, source: SOURCE, axis: AXIS, from: FROM, to: TO,
            century: CENTURY, date_basis: DATE_BASIS, place: PLACE, script: SCRIPT, kind: KIND,
            facets: FACETS, lect: LECT, loans: LOANS,
            fold: "Fold Ugaritic consonant marks.",
            sense: "One word sense (id or name) instead of query.",
            tier: "Lines and total from core by default; print = the printed books of 1500–1800; all = both.",
            quality: QUALITY, min_quality: MIN_QUALITY,
            sort: "left1/left2/right1/right2 (word before/after the keyword), date or source.",
            sample: "Draw this many rows at random.",
            seed: "The sample's seed.",
            format: "Also serialize the rows (csv or jsonl) under `export`.",
            limit: "Rows returned.",
            offset: "Rows skipped first (the next page).",
            width: "Context characters per side.",
            include_restricted: RESTRICTED,
            by_century: "Also the attesting documents per century, with rates per million words."
          }
        },
        "nabu_align" => {
          description:
            "Cross-source alignment over the local nabu corpus: one citation of a registered work rendered " \
            "across EVERY witness the alignment registry names — e.g. the same New Testament verse in Greek, " \
            "Latin, Gothic, Classical Armenian, and Old Church Slavonic at once. `ref` is a verse, chapter, " \
            "verse range or a passage urn; witnesses with nothing at the ref are folded into " \
            "absent_witnesses. Each witness carries its language and license_class — PRESERVE them when " \
            "quoting. `renderings` (no ref) gives how every witness renders one lemma of the base across the " \
            "work. E.g. {\"ref\": \"MARK 2.3\"}; {\"ref\": \"JON 1.1-1.16\", \"collate\": true}; " \
            "{\"renderings\": \"λόγος\", \"work\": \"nt\"}. #{HELP_HINT}",
          params: {
            ref: "Verse (\"MARK 2.3\"), chapter (\"JON 1\"), range (\"JON 1.1-1.16\") or a passage urn.",
            work: "Registered work id (when several exist).",
            collate: "Diff the witnesses into an apparatus instead of listing them.",
            base: "With collate or renderings: the base witness.",
            orthography: "With collate: also the spelling-only differences.",
            long: "List every registered witness in full, absent ones included; with renderings, 20 rows each.",
            renderings: "Instead of a ref: a lemma of the base witness; each witness's lemmas in the same verses, " \
                        "ranked by Dice score.",
            witnesses: "With renderings: only these witnesses beside the base.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_define" => {
          description:
            "Look up a lemma (dictionary form) in the dictionary shelves nabu holds locally — hundreds of " \
            "lexica across many languages (LSJ, Lewis & Short, Bosworth-Toller, the Wiktionary extracts, " \
            "and far more; the `lang` enum in this schema is the LIVE set of shelf languages, nabu_status " \
            "counts the entries). A leading asterisk reads the reconstruction shelves (*bogъ). Each entry " \
            "carries headword, dictionary, licence fields (PRESERVE them when quoting), gloss, a bounded " \
            "body and its citations resolved to held passages; `overview` lists every dictionary holding " \
            "the word. Or look up by `meaning` (an English word) or by Arabic `root`. E.g. {\"lemma\": " \
            "\"λόγος\", \"lang\": \"grc\"}; {\"meaning\": \"king\", \"lang\": \"ang\"}. #{HELP_HINT}",
          params: {
            lemma: "Dictionary form (λόγος, virtus); accents optional.",
            lang: "Dictionary language (the live set of shelves).",
            limit: "Entries returned.",
            lect: "Shelves whose lect is this id or one under it.",
            dictionary: "One dictionary (lsj, lewis-short, \"L&S\") or one source's dictionaries.",
            facets: "Entry labels, {facet: pattern} (e.g. {\"domain\": \"Buddhism\"}).",
            root: "Instead of lemma: an Arabic root (رحم, rHm, rḥm) in Lane's Lexicon.",
            scheme: "With root: its notation.",
            meaning: "Instead of lemma: headwords whose gloss carries this word (king, anger).",
            attest: "Each sense with the held passages its citations reach, dated, and the coverage.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_etym" => {
          description:
            "Walk the reconstruction crosswalk (the comparativist's join): give an ATTESTED lemma (богъ, " \
            "guþ, deus) and get every reconstructed ancestor whose Wiktionary descendants name it — " \
            "Proto-Slavic, PIE, Proto-Germanic, Proto-Balto-Slavic, Proto-West Germanic, Proto-Italic, " \
            "Proto-Indo-Iranian (kaikki.org extracts, CC-BY-SA + GFDL; PRESERVE license fields when " \
            "quoting). Each entry carries the chain of ancestors, cognates with their attestation counts " \
            "here, and a drawable `descent` tree; a word with no path falls back to the dictionaries. E.g. " \
            "{\"lemma\": \"pater\", \"lang\": \"lat\"}; {\"lemma\": \"*bogъ\"}. #{HELP_HINT}",
          params: {
            lemma: "An attested lemma, or *reconstruction for a direct lookup.",
            lang: "The attested word's language (chu, got, lat…).",
            limit: "Reconstruction entries returned.",
            expand: "A descent node id (\"lat|pater\") whose sisters to open.",
            entry: "The entry urn the descent tree is drawn from.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_parallels" => {
          description:
            "Passage-anchored intertext over the local nabu corpus: give ONE passage urn and get the " \
            "passages that QUOTE or ECHO it — reception discovery, not translation alignment (that is " \
            "nabu_align). Hits are documents ranked by shared rare phrases, each with its best passage, the " \
            "shared spans, urn, language, license_class and source — PRESERVE the licence fields when " \
            "quoting; `lemma_echoes` adds passages sharing rare lemmas. E.g. {\"urn\": " \
            "\"urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1\"}. #{HELP_HINT}",
          params: {
            urn: "The anchor passage urn.",
            lang: "Candidates' language.",
            license: "Candidates' licence class.",
            limit: "Hits per signal.",
            lect: "Candidates' lect (this id or one under it).",
            explain: "Add each hit's score decomposition.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_cognates" => {
          description:
            "Cognates-in-parallel over the local nabu corpus: verses of a registered alignment work where " \
            "witnesses in TWO OR MORE languages use reflexes of the SAME reconstruction root — Gothic salt ~ " \
            "OCS соль under PIE *sḗh₂l in the salt saying (Luke 14:34). Each group carries the verse, the " \
            "root with its licence (PRESERVE it when quoting) and each language's words; a `borrowed` flag " \
            "marks a loan. No hit is absence of evidence. E.g. {\"target\": \"LUKE 14.34\"}; {\"target\": " \
            "\"nt\", \"langs\": [\"got\", \"chu\"]}. #{HELP_HINT}",
          params: {
            target: "A work id (nt, ot, psalms) or a verse, chapter or book ref (\"LUKE 14.34\").",
            work: "Work id, when a ref is ambiguous.",
            langs: "At least two languages ([\"got\",\"chu\"]).",
            all: "Also the common-word matches suppressed by default.",
            limit: "Groups returned.",
            lect: "Scope that lect's language's witnesses to the lect.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_links" => {
          description:
            "Batch-mined cross-reference edges touching a passage/document urn — the links journal " \
            "(kind=parallel from `nabu parallels --batch`; kind=formula from `formulas --batch`; kind=cognate " \
            "from `cognates --batch`; kind=reuse from the KITAB text-reuse import). It reads only what a " \
            "batch run saved: for discovery use nabu_parallels; an empty answer means no batch " \
            "covered the urn. Edges come grouped by kind and direction, each counterpart with title, " \
            "language, license_class and source — PRESERVE the licence fields when quoting. E.g. " \
            "{\"urn\": \"urn:cts:greekLit:tlg0012.tlg001.perseus-grc2:1.1\"}. #{HELP_HINT}",
          params: {
            urn: "The passage or document urn.",
            limit: "Edges per kind.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_char" => {
          description:
            "The sign/character desk card: ONE glyph or sign identity in, the full held identity out — the " \
            "same cards `nabu char --json` prints. A cuneiform glyph, name, value or list number gives the " \
            "Oracc Sign List card; an Egyptian hieroglyph or Gardiner code the Unikemet card; a Han " \
            "character the Han card; a Han reading every character read so; any other character the Unicode " \
            "card. Every card names its source and licence — PRESERVE them when quoting. E.g. {\"query\": " \
            "\"𒊬\"}; {\"query\": \"qi\", \"as\": \"han-reading\", \"tone\": 4}. #{HELP_HINT}",
          params: {
            query: "A glyph, sign name or value, list number, Gardiner code, Han reading, U+ code or Unicode name.",
            as: "The lens to read the query in (default any: every lens that answers).",
            limit: "Han reading lists: characters per page.",
            offset: "Han reading lists: characters skipped.",
            tone: "Han reading lists: one pinyin tone (5 = neutral).",
            descent: "true: the letter's descent across scripts (parents up, children down, each step's source)."
          }
        },
        "nabu_place" => {
          description:
            "The place desk: one ancient place — resolved through the LOCAL Pleiades gazetteer dump or the " \
            "derived multi-gazetteer place index — plus the library's holdings AT that place, per source. " \
            "Exact titles only, no fuzzy matching; counts only (read the texts with nabu_search). A card " \
            "carries the gazetteer's `attribution` — PRESERVE it when quoting. E.g. {\"query\": \"Segesta\"}; " \
            "{\"query\": \"462281\"}. #{HELP_HINT}",
          params: {
            query: "A Pleiades id, a pleiades.stoa.org URL, a ref (tm:2810) or an exact place title."
          }
        },
        "nabu_signs" => {
          description:
            "The cuneiform sign desk: ATF transliteration resolved token by token through the local Oracc " \
            "Sign List into sign identities — value → sign name → Unicode codepoint(s). Give `urn` (a " \
            "passage of the ATF corpora) or `text` (raw ATF). Every token carries one status (deterministic, " \
            "qualified, ambiguous with every candidate, no-codepoint, broken, unknown). E.g. {\"text\": " \
            "\"a-na {d}utu\", \"lang\": \"akk\"}. #{HELP_HINT}",
          params: {
            urn: "A passage or document urn of the ATF corpora; not with text.",
            text: "Raw ATF transliteration; not with urn.",
            lang: "Language of the readings (sux, akk…).",
            dialect: "etcsl: the ETCSL romanization (c→š, j→ŋ).",
            max_lines: "Lines resolved at most.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_clarify" => {
          description:
            "The reference normalizer: give a partial, misspelled, or half-remembered work or passage " \
            "reference — a title prefix (\"Ilia\"), a misspelling (\"Illiad\"), a title plus citation " \
            "(\"Iliad 1.1\"), or a full/partial urn — and get an honest reading of it. `resolved_urn` only " \
            "when the reading is unique (open it with nabu_show); otherwise every candidate is listed in " \
            "`completions` with its type, match kind and urn — never a silent guess. `route` says what " \
            "ANY input is (a word, a sign, a place, a language, a source, a citation) and which reader " \
            "answers it, with the other readings. E.g. {\"query\": \"Illiad 1.1\"}. #{HELP_HINT}",
          params: {
            query: "Anything: a title, title plus citation, urn, word, sign, place, language or source.",
            limit: "Candidates returned.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_entity" => {
          description:
            "Every passage that NAMES a person or place, across the name's forms, with an EXACT count — the " \
            "CLI's `nabu entity NAME`. Marked names, lemma layers and listed forms are unioned; the answer " \
            "states what it `covers` and `cannot_cover` — quote them. Each passage carries urn, language, " \
            "license_class and source — PRESERVE them when quoting. E.g. {\"name\": \"Κροῖσος\", \"also\": " \
            "[\"croesus\"]}. #{HELP_HINT}",
          params: {
            name: "The name in one language, three letters or more.",
            also: "Further forms or other-language names of the same person.",
            source: "Only this source's passages.",
            limit: "Passages listed (counts cover all).",
            include_restricted: RESTRICTED
          }
        },
        "nabu_lemma" => {
          description:
            "A lemma's attestation profile over time — the `nabu lemma` card: first and last attested " \
            "century (each with its date basis), a per-century curve with gold (verified annotation) and " \
            "silver (automatic lemmatization) kept apart, the same by language stage, and the top sources, " \
            "each with its rate per million words (compare rates, not counts). Counts only; nabu_search with " \
            "`lemma` reads the passages. E.g. {\"lemma\": \"λόγος\", \"language\": \"grc\"}. #{HELP_HINT}",
          params: {}
        },
        "nabu_collocates" => {
          description:
            "The strongest collocates of a lemma — the `nabu collocates` ranking: the lemmas found together " \
            "with it in the same passage (or within `window` words), ranked by logDice. `words` reads word " \
            "forms in a window, with `measure` logdice, ll or mi. Pass `with` for the passages holding both. " \
            "E.g. {\"lemma\": \"λόγος\", \"lang\": \"grc\"}; {\"lemma\": \"hostis\", \"lang\": \"lat\", " \
            "\"words\": true, \"measure\": \"ll\"}. #{HELP_HINT}",
          params: {
            lang: "The language code (grc, lat…); required.",
            window: "Words either side a collocate is counted within.",
            words: "Read word forms, not lemmas.",
            measure: "logdice, ll or mi (word forms).",
            lemma_tier: LEMMA_TIER
          }
        },
        "nabu_keywords" => {
          description:
            "Keywords of one subcorpus against another — the `nabu keywords` list: the lemmas commoner in " \
            "subcorpus A than in B. A is `lang` with `century`/`source`; B is `against` (a century), " \
            "`against_lang`, `against_source`; or documents against documents with `of` and `against_of`. " \
            "Rows carry counts, G² and log ratio. E.g. {\"lang\": \"lat\", \"century\": 1, \"against\": 4}. " \
            "#{HELP_HINT}",
          params: {
            of: "A's documents (urns).",
            against_of: "B's documents (urns).",
            lemma_tier: LEMMA_TIER
          }
        },
        "nabu_freq" => {
          description:
            "The commonest words or lemmas of a language, a source or one document — the `nabu freq` list, " \
            "each with its count and its rate per million; word forms as search folds them (a seeded sample past " \
            "#{Query::WordFreq::SAMPLE} passages, said so), lemmas from the prepared tables or the document's " \
            "passages. E.g. {\"lang\": \"grc\", \"lemma\": true}; {\"urn\": \"urn:nabu:sblgnt:john\"}. " \
            "#{HELP_HINT}",
          params: {
            urn: "One document's own list.",
            lemma: "Count lemmas instead of word forms.",
            lemma_tier: LEMMA_TIER
          }
        },
        "nabu_list" => {
          description:
            "Browse what the library holds, paged — the `nabu list` enumerations. One source's documents, " \
            "the authors the documents name, or the works held (an author's works with `author`). Every page " \
            "carries the exact `total`; `offset` reads on. E.g. {\"source\": \"sblgnt\"}; " \
            "{\"browse\": \"works\", \"author\": \"Vergil\"}. #{HELP_HINT}",
          params: {
            browse: "documents (needs source), authors, works, sources (the census), card, entries, collections, " \
                    "loans or by_date.",
            source: SOURCE, lang: LANG, license: LICENSE, from: FROM, to: TO, century: CENTURY,
            prefix: "Authors/works: the name's first letters.",
            author: "Works: one author's works (part of the name will do).",
            withdrawn: "Documents: only the withdrawn ones.",
            loans: "Loans: one code's documents.",
            tier: "Sources: core or print only.",
            limit: "Rows per page.", offset: "Rows to skip first.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_language" => {
          description:
            "The language desk — the CLI's `nabu language CODE`: what a language code IS and what the library " \
            "holds in it. The card: name, family, line of descent, curated note, documents, passages, lemma " \
            "rows, dictionaries, and the stage ladder with each stage's dates and documents. `list: true` " \
            "lists every held language. E.g. {\"code\": \"lat\"}; {\"code\": \"zle-ort\"}; " \
            "{\"list\": true}. #{HELP_HINT}",
          params: {
            code: "A language code, a lect id (grc:koi) or an etymology code; not with list.",
            list: "Every held language with its counts instead of one card.",
            curve: "With code: per century.",
            mixing: "Multilingualism census."
          }
        },
        "nabu_vocab" => {
          description:
            "The vocabulary of a text — the CLI's `nabu vocab URN`: the lemma profile of one document, a " \
            "citation range or a passage: its most distinctive vocabulary against the library and its " \
            "hapax; `chars` the character profile of a Han-script text; `by_century` the dated library " \
            "(or a `query`) per century. E.g. " \
            "{\"urn\": \"urn:nabu:proiel:caes-gal\"}; {\"by_century\": true, \"query\": \"στρατηγ*\"}. " \
            "#{HELP_HINT}",
          params: {
            urn: "Document, range or passage urn.",
            limit: "Rows listed.",
            chars: "Han character profile.",
            coverage: "With chars: a character set.",
            by_century: "Dated library per century.",
            query: "With by_century: word or prefix*.",
            lang: LANG, license: LICENSE, from: FROM, to: TO, century: CENTURY,
            place: "With by_century: place pattern.",
            tier: "With by_century: core, print or all.",
            include_restricted: RESTRICTED
          }
        },
        "nabu_person" => {
          description:
            "The person desk — the CLI's `nabu person NAME|REF`: a person looked up in the library's derived " \
            "person index (CBDB, EDH, DPRR, PNA, Syriaca…) by name in any script or authority ref, exact " \
            "under the fold; each card with dates, fields and texts (held ones with urn, license_class, " \
            "source — PRESERVE them), plus " \
            "the catalogue values naming the person. E.g. {\"name\": \"王安石\"}; {\"name\": \"cbdb:1762\"}. " \
            "#{HELP_HINT}",
          params: { name: "A name or an authority ref (cbdb:1762).", limit: "Cards listed.",
                    include_restricted: RESTRICTED }
        },
        "nabu_kind" => {
          description:
            "The kind axis — the CLI's `nabu kind census`: what KINDS of document the library holds. The " \
            "classes (funerary, legal, literary/narrative…) with documents and sources, beside the " \
            "unknown, unmapped, uncovered and unclassified counts. Filter texts by class with nabu_search " \
            "`kind`. E.g. {}; {\"unmapped\": " \
            "true}. #{HELP_HINT}",
          params: { unmapped: "Values awaiting a fold rule.",
                    uncovered: "Values no rule covers.", limit: "Rows listed." }
        },
        "nabu_status" => {
          description:
            "Coverage of the local nabu corpus: per-source document/passage counts and last-sync recency, " \
            "passage counts by language and by license class, index state, and what is excluded by default " \
            "(research_private/restricted). Call this to interpret an empty search — is the language, " \
            "source, or period even ingested here? — before concluding a text is unattested. `source` " \
            "gives one source's row alone; `help` the full guide.",
          params: { source: "One source slug: its row alone, without the census.",
                    tier: "Core or print only." }
        }
      }.freeze

      # The served definition of one tool: the brief description, each
      # parameter's brief line (its own description where none is named
      # here), and the `help` parameter. +definition+ is Tools#definitions'
      # full entry.
      def self.brief(definition)
        brief = BRIEFS.fetch(definition.fetch(:name))
        schema = definition.fetch(:inputSchema)
        properties = schema.fetch(:properties).to_h do |key, property|
          line = brief.fetch(:params)[key.to_sym]
          [key, line ? property.merge(description: line) : property]
        end
        definition.merge(description: brief.fetch(:description),
                         inputSchema: schema.merge(properties: properties.merge(help: HELP_PROPERTY)))
      end

      # The full guide `help: true` answers: the tool's whole description,
      # then each parameter with its type, bounds, choices and full text.
      def self.guide(name, tool)
        schema = tool.fetch(:input_schema)
        required = Array(schema[:required]).map(&:to_s)
        lines = ["#{name} — #{tool.fetch(:title)}", "", tool.fetch(:description)]
        properties = schema.fetch(:properties)
        lines.push("", "Parameters:") unless properties.empty?
        properties.each do |key, property|
          lines << "- #{key} (#{shape(property, required.include?(key.to_s))}): #{property[:description]}"
        end
        lines.join("\n")
      end

      def self.shape(property, required)
        parts = [Array(property[:type]).join("|")]
        parts << "required" if required
        if property.key?(:minimum) || property.key?(:maximum)
          parts << "#{property[:minimum] || '…'}–#{property[:maximum] || '…'}"
        end
        parts << "default #{property[:default]}" if property.key?(:default)
        parts << "one of #{property[:enum].join(', ')}" if property[:enum]
        parts.join(", ")
      end
      private_class_method :shape
    end
  end
end
