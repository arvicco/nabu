# frozen_string_literal: true

require_relative "../store/fold_version"

require_relative "../lects"
require_relative "../languages"
require_relative "../normalize"
require_relative "../ugaritic_script"
require_relative "../store/indexer"
require_relative "../store/loan_index"
require_relative "../tibetan_words"
require_relative "../adapters/buckwalter"
require_relative "catalog_join"
require_relative "tier_scope"
require_relative "snippet_elsewhere"
require_relative "fold_map"
require_relative "phrase_lead"
require_relative "colonial_spelling"
require_relative "tibetan_romanization"
require_relative "lect_filter"
require_relative "stored_snippet"
require_relative "term_frequency"
require_relative "bm25_replay"
require_relative "language_aliases"
require_relative "consonant_exact"

module Nabu
  # Query surface over the derived store (architecture §2: lib/nabu/query/).
  module Query
    # Full-text search: FTS5 MATCH over the index of boundary-folded search
    # forms (P6-4), then a catalog join (the shared CatalogJoin module) for
    # display text, language, and license filtering.
    #
    # == Why the query matches a UNION of folds
    #
    # The index carries text_normalized exactly as stored: the per-language
    # search form minted at the adapter boundary (Passage.new →
    # Normalize.search_form — generic mark-strip + downcase everywhere, plus
    # grc final-sigma ς→σ and lat v→u/j→i; conventions.md §9). A query
    # carries NO language, so no single per-language fold can be picked.
    # Normalize.query_forms therefore returns every distinct variant (generic
    # + each language rule applied to the generic form) and we OR them in the
    # MATCH. This cannot miss: a passage in language L is indexed as
    # extra_L(generic(text)), and the variant set always contains
    # extra_L(generic(query)) for a query in L's script — the query folds,
    # on that variant, exactly the way the document was folded. And it
    # cannot over-fold: variants are ORed, so the generic variant still
    # matches languages with no extra rule (a Gothic "jah" stays findable
    # even though the lat variant reads "iah") — and, since P79-1, a rule
    # only touches queries whose dominant script it declares
    # (Normalize::QUERY_FOLD_SCRIPTS: the gml α/β delete no longer folds a
    # Greek αγαπη to γπη; conventions.md §9). P81-2 extends the discipline
    # to script neutralizations (Normalize::QUERY_NEUTRALIZATION_SCRIPTS:
    # the Slavonic Latin-diplomatic ou→u arm no longer folds a Portuguese
    # houlá to hula) — and an active --lang is passed through to
    # Normalize.query_forms as the asserted language, so `search oubi
    # --lang chu` still reaches damaskini's indexed "ubi" skeleton: the
    # caller named the language, its full pipeline joins the union.
    #
    # == --lang rides IN the MATCH when the index carries it (P42-3)
    #
    # The P40-r2 starvation genus, measured at P41 scale: a catalog-side
    # --lang WHERE thins the bounded inner window AFTER the MATCH, so a term
    # whose hits concentrate in other languages starves the page (empty at
    # any realistic --limit while matches exist). When the fts table carries
    # the P42-3 language column (feature-detected; the column appears at the
    # owner's next full rebuild), the plain path composes the filter into
    # the MATCH itself — `(<query>) AND language : ("0langgrc" OR …)`, the
    # Indexer's sentinel tokens over the LanguageAliases equivalence set — and
    # drops the catalog-side language WHERE; visibility and license stay
    # catalog-side. In-MATCH, lang can no longer starve the window, so it
    # also stops counting toward the P35-6 incomplete-page hint. Two edges,
    # both deliberate: the token mint is case-insensitive where the catalog
    # WHERE was case-sensitive (a stored "san-Deva" is now reachable as
    # --lang san-deva — a friendlier equality, documented on the Indexer);
    # and --exact/--word keep the catalog-side filter (their paginated
    # verify scan already reads every candidate's catalog row, and their
    # --limit semantics never leaned on the inner window). Against a
    # pre-rebuild index the old catalog-side path runs byte-identically,
    # honesty hint included.
    #
    # == --source/--axis ride the same lane (P81-3)
    #
    # The same genus, found live 2026-08-20: `search 王 --source sillok`
    # returned empty because the global top window filled with cbeta/kanripo
    # rows the catalog-side source filter then rejected. When the fts table
    # carries the P81-3 source column, --source becomes a
    # `source : ("0srcsillok")` MATCH conjunct and --axis an OR of its
    # member slugs' tokens (an axis is a registry tag over sources, expanded
    # CLI-side — it deliberately has no index column of its own), both
    # leaving the catalog-side filter set exactly as --lang did. Same
    # --exact/--word carve-out, same pre-rebuild fallback.
    #
    # Two-step id join (not ATTACH) and the exact-class license semantics are
    # documented on CatalogJoin, which owns that half.
    class Search
      include CatalogJoin
      include LectFilter
      include PhraseLead

      # One search hit. `text` is the pristine passage text (for display);
      # `snippet` (P39-r3) is a window of that STORED text with the match in
      # [brackets], built by StoredSnippet — NOT the folded index form, which
      # renders glyphs the passage never held (学 as 學, だ as た). It marks
      # WHERE the match is AND how the source spelled it. `license_class` is the
      # effective class after override.
      # +credit+ (P43-2): the source's optional attribution line (nil on every
      # ordinary source), for the credit duty a hit's text render carries.
      # +elsewhere+: the query's words (or quoted phrases) the snippet's
      # window does not show — every one of them stands in the passage
      # (Query::SnippetElsewhere); [] when the window shows them all.
      Result = Data.define(:urn, :language, :text, :snippet, :document_title, :license_class, :credit,
                           :elsewhere) do
        def initialize(credit: nil, elsewhere: [], **) = super
      end

      # The hit's document title as a reader's title, or nil: empty, the
      # passage's own address, or an address the passage's sits under (a
      # document titled by its urn) is no title.
      def self.held_title(title, passage_urn)
        title = title.to_s.strip
        return nil if title.empty?
        return nil if title == passage_urn.to_s || passage_urn.to_s.start_with?("#{title}:")

        title
      end

      # FTS5 default relevance rank; lower (more negative) is a better match.
      # (The old SNIPPET_SQL fragment is gone: neither plain search nor proximity
      # draws its highlight from the folded index column any more — both rebuild
      # the snippet from the pristine stored text via StoredSnippet, P40-w.)
      RANK_SQL = "bm25(passages_fts)"

      # The ubiquitous-term guard (P42-2). MEASURED (P41 scale review): FTS5
      # `ORDER BY rank` computes bm25 for EVERY matching row before LIMIT, so
      # a term present in a large fraction of the corpus (الله across the
      # Arabic shelves) cost ~10s a page while rare terms cost 0.27s — the
      # curve is per-term document frequency. When the estimated candidate
      # set (TermFrequency#candidate_ceiling — sum over ORed fold variants of
      # the min df across each variant's ANDed tokens) exceeds this many
      # postings, the ranked ORDER BY is skipped and the page is served in
      # corpus (rowid) order, announced via #rank_note. CALIBRATED (P42-5,
      # post-rebuild live curve): ranked cost is NOT a pure function of df —
      # posting/docsize locality dominates. Terms whose matches cluster in
      # the early, well-cached rowid range (Greek/Latin: γαρ 220K→0.11s,
      # εν 254K→0.48s, δε 457K→0.68s, και 739K→0.88s) ranked ~1.5µs/doc,
      # while terms scattered across the 33M-row openiti tail measured
      # 8–14µs/doc (اربع 154K→1.19s, اخذ 271K→2.28s, الملك 414K→5.53s,
      # يوم 835K→7.24s, الله 6.8M→11.4s). The worst class crosses ~0.5s
      # near df ≈ 100K, so the ceiling sits there: worst unguarded rank
      # ≈ 1.4s, and everything newly guarded is function-word-frequency
      # territory where bm25 ordering is noise. The old 1M ceiling was set
      # from the well-clustered ratio and let the Arabic 0.4–1M band stall
      # at 5–7s.
      # P96 recalibration: the EEBO wave (24.3M English passages appended
      # AFTER the fts rows above them) minted a new worst-scatter class at
      # 26–35µs/doc — measured live 2026-09-04: baptism df 54K → 1.4s,
      # heretofore df 40K → 2.0s — so the 0.5s crossing moved to ~df 50K
      # and the ceiling follows it down.
      # census: 106877441, 2026-09-04, live passages (timing-curve claim —
      # re-measure after the next growth wave)
      UBIQUITY_THRESHOLD = 50_000

      # The honest footer clause for a guard-skipped rank (the P35 rule:
      # a degraded page must say what it did). Shared verbatim by the CLI
      # footer and the MCP note field. P42-r3: the skipped-rank page is a
      # corpus-wide SAMPLE, not the head of the posting list — the owner's
      # gate review showed the corpus-order page collapsing onto the first
      # matching document in id space (twenty الله hits, all Abu Talib's
      # dīwān), the same degenerate page for every guarded term.
      RANK_SKIP_NOTE = "term too common to rank — corpus-wide sample"

      # How many probe draws a sampled page may spend per needed hit before
      # settling for what it has (anchors that collide on the same posting
      # dedupe away — common when a term's postings cluster in one shelf's
      # rowid range and every anchor before the cluster resolves to its first
      # posting). The same bounded-retry idea as Random::PROBE_ATTEMPTS; a
      # miss just means a shorter sample pool, never an error.
      # const: bounded-retry budget per sampled hit (engine knob, not a corpus census)
      SAMPLE_ATTEMPTS = 4

      # The --scan mode's page label (P75 C-10) — rides the rank_note slot:
      # the page IS unranked, and the label must say which order replaced it.
      SCAN_MODE_NOTE = "corpus-order scan of the filtered set (--scan)"

      # const: postings pulled per keyset seek in --scan (engine knob)
      SCAN_MODE_PAGE = 10_000
      # const: postings the DEFAULT mode's filtered walk reads before it
      # stops and says so (engine knob — each page is one cheap rowid-seek
      # MATCH plus one bounded catalog probe, so the worst case stays
      # interactive). --scan passes no ceiling: the reader asked for the
      # whole walk.
      SCAN_MODE_CEILING = 200_000

      # The filtered walk (search must never answer a false "no matches"):
      # a ranked window or a guard sample that the catalog-side filters
      # thinned below the page is COMPLETED by walking the term's matches in
      # corpus order through the same filters — the --scan machinery, bounded
      # by +walk_ceiling+ postings. A walk that reaches the end of the match
      # list makes a short (or empty) page the truth; a walk the ceiling cut
      # says so and names --scan, which walks every match.
      WALK_CEILING = SCAN_MODE_CEILING
      WALK_NOTE = "filters thinned the ranked window — completed by a corpus-order walk of the " \
                  "term's matches under the filters"
      WHOLE_WINDOW_NOTE = "filters thinned the ranked window — it held every match of the term, each read " \
                          "under the filters"
      SAMPLED_WALK_NOTE = "#{RANK_SKIP_NOTE} — filters thinned the sample; completed by a " \
                          "corpus-order walk of the term's matches under the filters".freeze

      # The guard threshold, as a stubbable seam for surface-level tests
      # (crossing 1M postings in a fixture corpus is not reasonable).
      def self.ubiquity_threshold
        UBIQUITY_THRESHOLD
      end

      # Pull more FTS hits than the caller's limit so that catalog-side filtering
      # (license, timeline, facets — and language/source/axis only against a
      # pre-P42-3/P81-3 index; on the current shape those ride in the MATCH,
      # class note) can drop non-matching rows and still fill the page.
      # Exhaustion is ANNOUNCED (P35-6): a full window + active filters + a
      # short page sets incomplete_hint (CatalogJoin::INCOMPLETE_PAGE_HINT).
      # P96 audit re-stamp (mechanisms verified scale-safe at 106.9M).
      # census: 106877441, 2026-09-04, live passages (P57 full rebuild; 3.76M at tuning,
      # re-affirmed at 24.4M and 68.4M — exhaustion stays ANNOUNCED, class note)
      INNER_LIMIT_FACTOR = 10

      # Document first (#document_first): a page smaller than this is probed
      # directly (two extra reads buy nothing on a handful of ids).
      # const: engine knob, not a corpus claim.
      DOCUMENT_FIRST_MIN = 200
      # const: engine knob — documents tested per visible_documents read
      # (under SQLite's bound-variable ceiling).
      DOCUMENT_FIRST_SLICE = 5_000
      DOCUMENT_GRAIN_FILTERS = %i[from to place date_basis script within lect_target facets].freeze
      PASSAGE_DOCUMENT_INDEX = :passages_id_document_index

      # --exact honesty ceiling (P39-r3): the glyph-literal post-filter can
      # reject an unbounded run of fold candidates (a fold-heavy term with
      # millions of candidates and zero literal hits), so the paginated exact
      # scan stops after this many candidates. If the ceiling truncates the scan
      # before the stream is exhausted and the page is still short, the surface
      # ANNOUNCES it (the P35 truncation-honesty rule) — it never serves a
      # clean-looking short page over an abandoned scan. A generous default
      # (25 pages at the default limit); overridable per call as a test/tuning
      # seam. Non-exact search never paginates, so this does not touch it.
      # const: a bounded-work safety valve, not a corpus census — the honesty
      # hint fires whenever it truncates a real scan, so the value only trades
      # worst-case latency against how deep a zero-literal query is chased.
      SCAN_CEILING = 5000

      # const: ids per catalog probe in #phrase_match_ids (an IN-list bound)
      ID_SLICE = 500

      # const: the candidate bound up to which a ranked window holds every
      # match (#whole_window) — a read bound: bm25 scores them all anyway,
      # and the page reads their catalog rows ID_SLICE at a time
      WHOLE_WINDOW = 5_000

      # --word (P40-w) has no honest meaning over the corpus's SPACELESS scripts:
      # Han ideographs and Japanese kana run without word delimiters, so there is
      # no boundary to bound a match on. A query carrying any such glyph is
      # REFUSED loudly rather than silently degraded — the user is pointed at
      # --exact, the glyph-literal escape hatch that IS defined there. (Hangul is
      # space-delimited in modern usage, so it is NOT spaceless — --word treats
      # it as any alphabetic script.)
      SPACELESS_WORD_SCRIPTS = /[\p{Han}\p{Hiragana}\p{Katakana}]/
      WORD_REFUSAL = "word boundaries are not defined for spaceless CJK text — " \
                     "use --exact for glyph-literal matching"

      # The refusal message for a --word +query+ that carries a spaceless-script
      # glyph, or nil when --word is honest for it. Shared by the CLI (a clean
      # Thor::Error before any DB work) and Search#run (the library guard).
      def self.word_refusal_for(query)
        query.to_s.match?(SPACELESS_WORD_SCRIPTS) ? WORD_REFUSAL : nil
      end

      # --words (P54-4): the Tibetan word-grain post-filter. Tibetan sits in
      # the --word gap deliberately left at P40-w: the script IS delimited —
      # but at SYLLABLE grain (tsheg), one level below the word, so a
      # multi-syllable query also matches an ACCIDENTAL syllable run crossing
      # a word boundary. words: true keeps only hits where some occurrence of
      # the query in the stored text aligns with word boundaries per the
      # nabu-data xct/segmentation vocabulary (Nabu::TibetanWords). Only
      # meaningful for Tibetan-script queries; anything else DEGRADES to
      # plain search plus one honest note — never an error (the seam may
      # simply not be synced on this box).
      TIBETAN_SCRIPT = /\p{Tibetan}/
      WORDS_MODULE_NOTE = "word-grain: nabu-data module not synced — run: nabu sync nabu-data"
      WORDS_SCRIPT_NOTE = "word-grain: only for Tibetan-script queries"

      # --lect (P57-4): a resolution-level filter over Nabu::Lects — every
      # (language, source) pair the catalog carries is resolved through
      # #resolve and kept when the result IS the given lect id, or a more
      # specific lect UNDER it (prefix semantics over the ":"/"/"/"@" axis
      # grammar — LectFilter#lect_matches_target?). Absent the module, the
      # flag is refused loudly (never a silent no-filter or a stored-code
      # guess). The machinery lives in Query::LectFilter since P59-3
      # (parallels shares it); the constant stays addressable here.
      LECT_MODULE_MISSING = LectFilter::LECT_MODULE_MISSING

      # +term_frequency+ is the df probe seam (defaults to the real fts5vocab
      # reader over +fulltext+); tests inject a stub to pin the fail-open path.
      # +rng+ (P42-r3) drives the sampled guarded page — injectable for
      # deterministic tests, exactly the Random sampler's seam.
      # +tibetan_words+ (P54-4) is the word-grain segmentation seam: :auto
      # feature-detects the nabu-data dataset LAZILY on the first words: true
      # run (the define.rb form_lemma/verb_lemma contract — absent tree,
      # byte-identical behavior); tests inject a fixture seam or nil.
      # +lects+ (P57-4) is the `--lect` resolution seam, same :auto/loaded/nil
      # contract as +tibetan_words+ — feature-detected lazily on the first
      # lect: filter, never touched otherwise.
      # +places+ (P75 C-1) is the nabu-places registry read seam
      # (Nabu::Places or nil) feeding --place name resolution; the place
      # index and crosswalk lanes read the catalog and need no seam.
      # The index tier this searcher reads (Query::TierScope::Scope, or nil
      # = both tiers, the behaviour before tiers): its catalog-side filter
      # joins every search's filter set.
      attr_accessor :tier_scope

      # The whole-window bound (WHOLE_WINDOW), settable: a fixture corpus
      # is far under it, so the filtered walk's own tests lower it.
      attr_writer :whole_window_cap

      # A Query::Bm25Replay of the caller's (the tests' seam: a floor of 0
      # scores every plain query here).
      attr_writer :bm25_replay

      def whole_window_cap = @whole_window_cap || WHOLE_WINDOW

      # The one bounded probe a short page makes into the OTHER tier
      # (Query::TierScope): postings read in corpus order, at most this many.
      # const: a bounded honesty probe, not a census — 2,000 postings keyed against the catalog stay sub-second
      TIER_PROBE_CEILING = 2_000

      # Does +other+ (a TierScope::Scope) hold a match for the last plain
      # #run's query under the same filters? One corpus-order walk, limit 1,
      # bounded by TIER_PROBE_CEILING; false when no plain run preceded it.
      def other_tier_match?(other)
        run = @folded_run or return false
        filters = run.fetch(:filters).except(:exclude_sources, :only_sources).merge(other.filters)
        rows, = lanes_walk(walk_lanes(run.fetch(:variants), nil), catalog_side_filters(filters),
                           limit: 1, page_size: SCAN_MODE_PAGE, ceiling: TIER_PROBE_CEILING,
                           index_match: index_match_filter(filters))
        rows.any?
      end

      def initialize(catalog:, fulltext:, term_frequency: nil, rng: ::Random.new, tibetan_words: :auto,
                     lects: :auto, places: nil)
        @catalog = catalog
        @fulltext = fulltext
        @term_frequency = term_frequency || TermFrequency.new(fulltext: fulltext)
        @rng = rng
        @tibetan_words = tibetan_words
        @lects = lects
        @places = places
      end

      # nil, or RANK_SKIP_NOTE when the last #run served its page in corpus
      # order because the term was too common to rank (the P42-2 guard).
      # Reset on every run, like incomplete_hint.
      attr_reader :rank_note

      # nil, or the meter facet's honesty line after a #run/#browse with an
      # active --meter/--meter-pattern (P45-5): the filter NAMES ITS SOURCE
      # when it worked ("meter: pedecerto/hypotactic enrichments"), explains
      # an EMPTY LAYER (no meter rows in this catalog) rather than serving a
      # silent zero, and on a code that matches nothing corpus-wide lists the
      # meters that ARE scannable. Reset on every run, like incomplete_hint.
      attr_reader :meter_note

      # How many distinct meter values the unknown-code miss note lists
      # before eliding (the live layer holds ~5 distinct values).
      # const: a render cap on the miss note's value list (elision is marked
      # with … whenever it truncates), not a corpus census
      METER_NOTE_VALUES = 12

      # nil, or the word-grain degrade note (P54-4) after a words: true #run
      # that could not filter — WORDS_SCRIPT_NOTE for a non-Tibetan query,
      # WORDS_MODULE_NOTE when the nabu-data seam is absent. The page served
      # alongside is plain search, honestly labelled. Reset on every run.
      attr_reader :words_note

      # nil, or the --place lane note (P75 C-1) after a run/browse with an
      # active place filter: the identity refs a mint or resolved name
      # matched on (crosswalk-expanded), or the honest name-LIKE fallback
      # for a name with no registered identity. A LIKE pattern (%/_) is the
      # user asking for the historical lane by name — silent. Reset every
      # run, like meter_note.
      attr_reader :place_note

      # const: a render cap on the place note's identity list (truncation
      # announced, never silent); a cap on the LABEL only, the filter
      # itself always matches every identity — not a corpus census
      PLACE_NOTE_IDS = 6

      # true when the last #run actually APPLIED the word-grain post-filter
      # (words: true, Tibetan query, seam present) — the surfaces' present-only
      # marker (MCP word_grain key). nil otherwise; reset on every run.
      attr_reader :word_grain

      # Search +query+ and return up to +limit+ Result values in bm25 rank order.
      # +lang+ filters on passage language — inside the MATCH when the index
      # carries the P42-3 language column, catalog-side against an older index
      # (class note); +license+ on effective license class.
      # +from+/+to+/+place+ (P15-2) filter on the document's timeline
      # (signed historical years, place LIKE pattern); +facets+ (P17-2) on the
      # document's facet rows ({facet name => pattern} — search --type/
      # --province/--material); +source+ (P22-1) scopes to one source slug.
      # +urn+ restricts the match to one passage — a ranking-independent
      # "is this passage findable by this query" probe (the health golden
      # replay), not a pagination knob. +loans+ (P34-2) keeps only passages
      # whose stored annotations carry ≥1 loan token of that origin code
      # (passage-grain, read straight off annotations_json — no reparse).
      # +ubiquity_threshold+ (P42-2) is the guard's candidate-postings ceiling
      # (see UBIQUITY_THRESHOLD) — a seam for tests and for P42-5 tuning runs.
      # +meter+/+meter_pattern+ (P45-5) keep only passages carrying a meter
      # enrichment whose code / foot pattern matches (case-insensitive; the
      # CatalogJoin note argues the read-time cost). #meter_note carries the
      # facet's honesty line afterwards.
      # +words+ (P54-4) post-filters the assembled page to Tibetan word-grain
      # matches (class note at WORDS_MODULE_NOTE); filtered-out hits are simply
      # absent, degrade cases serve the plain page plus #words_note.
      # +lect+ (P57-4) keeps only passages whose (language, source) resolves
      # to this lect id or a more specific one under it (class note at
      # LECT_MODULE_MISSING); raises Nabu::Error when Lects is unavailable.
      # +script+ (P75 C-2) keeps only documents whose resolved lect id
      # claims the held-surface script (~code) or whose artifact-script
      # axis claims the artifact's system (CatalogJoin#script_exists).
      # +within+ (P75 C-9): [lat, lon, km] — only documents whose
      # coordinates-lane find-location falls in the radius
      # (CatalogJoin#within_exists; coordinate-less documents fall out,
      # like undated ones under a date filter).
      # +date_basis+ (P122-1): a Nabu::Query::DateBasis class list (Array or comma
      # String) — only documents whose PRIMARY dated row carries one of the
      # classes (CatalogJoin#primary_date_exists); an unknown class raises
      # Nabu::Error naming the known set.
      # +reach+: a ranked page reads +limit+ × +reach+ hits (the precedence
      # rule's look past the page); a page too common to rank is a
      # corpus-wide sample the rule never reorders and is drawn for +limit+
      # alone. +snippets: false+ leaves the snippets to #with_snippets.
      def run(query, lang: nil, license: nil, limit: 20, urn: nil, from: nil, to: nil, place: nil,
              facets: nil, source: nil, sources: nil, loans: nil, meter: nil, meter_pattern: nil,
              exact: false, word: false, words: false, lect: nil, script: nil, within: nil,
              date_basis: nil, scan_ceiling: SCAN_CEILING, walk_ceiling: WALK_CEILING,
              ubiquity_threshold: self.class.ubiquity_threshold, snippets: true, reach: 1, fold: false)
        args = { query: query, lang: lang, license: license, limit: limit, urn: urn, from: from, to: to,
                 place: place, facets: facets, source: source, sources: sources, loans: loans, meter: meter,
                 meter_pattern: meter_pattern, exact: exact, word: word, words: words, lect: lect,
                 script: script, within: within, date_basis: date_basis, scan_ceiling: scan_ceiling,
                 walk_ceiling: walk_ceiling, ubiquity_threshold: ubiquity_threshold, snippets: snippets,
                 reach: reach }
        reading = self.class.script_reading(query, lang: lang, source: source, sources: sources)
        args = args.merge(query: reading.query, lang: reading.lang)
        page = with_consonant_fallback(reading.query, fold: fold || urn) { |judge| run_page(**args, judge: judge) }
        @script_note = reading.note
        page
      end

      # A query typed in a script the library holds only in
      # transliteration, read as it (Nabu::UgariticScript: 𐎁𐎓𐎍 → bʿl).
      # +lang+ becomes the script's language when no language or source
      # was named. +note+: the line saying so (nil when nothing was read).
      ScriptReading = Data.define(:query, :lang, :note)

      def self.script_reading(query, lang:, source: nil, sources: nil)
        latin = Nabu::UgariticScript.reading(query)
        return ScriptReading.new(query: query, lang: lang, note: nil) unless latin

        scoped = lang || source || !Array(sources).empty?
        ScriptReading.new(query: latin, lang: scoped ? lang : Nabu::UgariticScript::LANGUAGE,
                          note: Nabu::UgariticScript.note(query.to_s.strip, latin))
      end

      # nil, or the line saying the query was read from the script it was
      # typed in (#script_reading).
      attr_reader :script_note

      # nil, or the line saying what the consonant judge set aside (or that
      # nothing held the consonants as typed and the fold was served).
      attr_reader :consonant_note

      # The page under the consonant judge (Query::ConsonantExact) unless
      # +fold+; nothing standing while the judge set some aside, the
      # page under the fold — the fold is the fallback, never a word lost.
      def with_consonant_fallback(query, fold:)
        judge = fold ? nil : ConsonantExact.for(query)
        page = yield judge
        return page unless judge&.any_set_aside?

        fallback = page.empty?
        page = yield nil if fallback
        @consonant_note = judge.note(fallback: fallback)
        page
      end

      # #run under the consonant judge (Query::ConsonantExact, nil = the
      # fold alone): a scope that is all such text reads its candidates
      # through the judge (the verified page, so the page fills); any other
      # page drops what the judge sets aside.
      def run_page(query:, lang:, license:, limit:, urn:, from:, to:, place:, facets:, source:, sources:, loans:,
                   meter:, meter_pattern:, exact:, word:, words:, lect:, script:, within:, date_basis:,
                   scan_ceiling:, walk_ceiling:, ubiquity_threshold:, snippets:, reach:, judge:)
        reset_notes
        @consonant = judge
        @snippet_run = { query: query, exact: exact, word: word, deferred: !snippets }
        raise Nabu::Error, WORD_REFUSAL if word && self.class.word_refusal_for(query)

        refuse_pattern!(query)
        lang, lect = stage_language(lang, lect)

        variants = query_variants(query, lang: lang, source: source, sources: sources)
        return [] if variants.first.strip.empty? # generic form first; extras never add characters

        filters = search_filters(lang: lang, license: license, from: from, to: to, place: place, facets: facets,
                                 source: source, sources: sources, loans: loans, meter: meter,
                                 meter_pattern: meter_pattern, lect: lect, script: script, within: within,
                                 date_basis: date_basis)
        judged_scope = judge && ConsonantExact.scope?(lang: lang, source: source, sources: sources)
        page = if exact || word || judged_scope
                 verified_page(variants, query, filters, limit: limit, urn: urn,
                                                         scan_ceiling: scan_ceiling, exact: exact, word: word)
               else
                 # A window the catalog-side filters thinned is completed by
                 # the filtered walk (WALK_CEILING note) — a short page is
                 # the truth, or says it was bounded. A page too common to
                 # rank is led by the query's phrase holders (PhraseLead).
                 sample = lambda do |size = limit, skip = {}|
                   folded_page(variants, filters, limit: size, urn: urn, ubiquity_threshold: ubiquity_threshold,
                                                  walk_ceiling: walk_ceiling, reach: reach, skip: skip)
                 end
                 if urn.nil? && !rank?(variants, ubiquity_threshold)
                   lead = phrase_lead_rows(variants, filters, limit: limit, reach: reach, walk_ceiling: walk_ceiling)
                   @phrase_clause ? phrase_led_page(lead, limit: limit, &sample) : sample.call
                 else
                   sample.call
                 end
               end
        variants = phrase_variants(variants) if @phrase_lead&.positive? # the rule's holders: the phrase's
        page = page.select { |row| consonant_keep?(row) }
        if judge&.any_set_aside? && !judged_scope && page.size < limit
          # the judge thinned a folded page: read the candidates through it
          # instead, so the page holds what stands
          page = verified_page(variants, query, filters, limit: limit, urn: urn, scan_ceiling: scan_ceiling,
                                                         exact: exact, word: word)
        end
        page = word_grain_page(page, query) if words
        note_meter(meter, meter_pattern, empty: page.empty?)
        @folded_run = { query: query, variants: variants, filters: filters } unless exact || word || words
        page.map { |row| build_result(row, query, exact: exact, word: word, snippet: snippets) }
      end

      # +results+ of the last #run with their snippets (and the words the
      # snippet leaves out) built — for a run made with +snippets: false+.
      # A caller that reads more hits than it shows (the precedence rule's
      # fetch of five hits per hit shown) builds the snippets of the hits it
      # shows only: a snippet locates every query word in the passage's
      # whole stored text, and a hit may be a book filed as one passage (a
      # million characters). Results that carry a snippet are returned as
      # they are.
      def with_snippets(results)
        run = @snippet_run or return results
        results.map do |result|
          next result unless result.snippet.nil?

          row = { text: result.text, language: result.language }
          shown = stored_snippet(row, run.fetch(:query), exact: run.fetch(:exact), word: run.fetch(:word))
          result.with(snippet: shown, elsewhere: SnippetElsewhere.words(snippet: shown, query: run.fetch(:query),
                                                                        language: result.language))
        end
      end

      # The precedence rule's reach past the ranked page
      # (Precedence.search_order): the ids of every passage the last
      # #run's folded MATCH selects under the same filters — an index read
      # of ids, no rank and no snippet. nil when more than +cap+ match,
      # or when the last call was not a plain folded #run.
      def phrase_match_ids(cap:)
        run = @folded_run or return nil
        known = phrase_ids_read(run.fetch(:variants), cap)
        return known unless known == :unread

        ids = match_ids(run.fetch(:variants), index_match_filter(run.fetch(:filters)), limit: cap + 1)
        return nil if ids.size > cap

        filters = catalog_side_filters(run.fetch(:filters))
        return ids unless filters_active?(filters)

        ids.each_slice(ID_SLICE).flat_map { |slice| id_probe(slice, **filters).select_map(Sequel[:passages][:id]) }
      end

      # +passage_ids+ as Results of the last folded #run (its query's
      # snippet, its filters), in the given order; [] when none ran. A run
      # made with +snippets: false+ defers these snippets too (#with_snippets).
      def results_for(passage_ids)
        run = @folded_run or return []
        rows = catalog_rows(passage_ids, **catalog_side_filters(run.fetch(:filters)))
               .to_h { |row| [row.fetch(:passage_id), row] }
        snippet = !@snippet_run&.fetch(:deferred)
        passage_ids.filter_map { |id| rows[id] }
                   .map { |row| build_result(row, run.fetch(:query), exact: false, word: false, snippet: snippet) }
      end

      # The total of +query+'s matches under the filters (`search --count`):
      # exact, never sampled. With no catalog-side filter it is one FTS
      # count over the MATCH (index-side lang/source included); otherwise
      # the term's matches are walked in corpus order, +scan_page+ postings
      # at a time, each page counted through the catalog filters. Unbounded
      # by design — the reader asked for the total — and cost-linear in the
      # term's posting count. Same MATCH and filter semantics as #run.
      # +cap+ (the one FTS count only): stop counting past +cap+ — a count
      # over it reads cap + 1 (a caller pricing a walk needs no more).
      # +consonants+ (`search --count` without --fold): count as #run
      # pages, under the consonant judge (Query::ConsonantExact) — the
      # matches it sets aside are taken off the folded count, and when
      # none stand the folded count is the answer; #consonant_note says
      # which. Other callers count the fold (a concordance judges its own
      # lines).
      def count(query, lang: nil, license: nil, from: nil, to: nil, place: nil, facets: nil, source: nil,
                sources: nil, loans: nil, meter: nil, meter_pattern: nil, lect: nil, script: nil, within: nil,
                date_basis: nil, scan_page: SCAN_MODE_PAGE, cap: nil, consonants: false)
        reset_notes
        refuse_pattern!(query)
        lang, lect = stage_language(lang, lect)
        variants = query_variants(query, lang: lang, source: source, sources: sources)
        return 0 if variants.first.strip.empty?

        filters = search_filters(lang: lang, license: license, from: from, to: to, place: place, facets: facets,
                                 source: source, sources: sources, loans: loans, meter: meter,
                                 meter_pattern: meter_pattern, lect: lect, script: script, within: within,
                                 date_basis: date_basis)
        judge = consonants && cap.nil? ? ConsonantExact.for(query) : nil
        judged_scope = judge && ConsonantExact.scope?(lang: lang, source: source, sources: sources)
        # Under a stage the count is a catalog walk already: the tier
        # rides it as a catalog filter, inside the walk's own ceiling.
        parts = @language_stage ? [[nil, filters]] : tier_parts(filters)
        folded = 0
        set_aside = 0
        parts.each do |segments, part|
          within_rowids(segments) do
            folded += count_part(variants, part, cap: cap, scan_page: scan_page)
            set_aside += set_aside_count(variants, part, judge, judged_scope: judged_scope) if judge
          end
        end
        @consonant_tally = ConsonantTally.new(folded: folded, set_aside: set_aside, judge: judge)
        return folded unless judge&.any_set_aside?

        @consonant_note = @consonant_tally.note
        @consonant_tally.total
      end

      # A count's two numbers under the consonant judge (#count with
      # +consonants+): every folded match and the matches set aside. A
      # caller summing counts (the assistant's count, which subtracts the
      # restricted classes one count at a time) sums the tallies (#+) and
      # takes the total and the note of the sum, so the fold is the
      # fallback only when nothing stands in the whole.
      ConsonantTally = Data.define(:folded, :set_aside, :judge) do
        def stood = folded - set_aside

        # The fold when the judge set some aside and none stood.
        def total = set_aside.positive? && stood.zero? ? folded : stood

        def -(other) = with(folded: folded - other.folded, set_aside: set_aside - other.set_aside)

        # The judge's line, when something is set aside; its passages and
        # forms are those the judge read (the whole count's).
        def note = (judge.note(fallback: stood.zero?) if set_aside.positive? && judge)
      end

      # The tally of the last #count (nil before one).
      attr_reader :consonant_tally

      # How many of the matches under +filters+ the consonant judge sets
      # aside: the matches in its languages and sources walked with their
      # text (a scope of such text walks its own matches; elsewhere the
      # walk is kept to them by the index's language and source columns —
      # an index without them is not judged).
      def set_aside_count(variants, filters, judge, judged_scope:)
        index_match = index_match_filter(filters)
        unless judged_scope
          return 0 unless index_language_column? && index_source_column?

          index_match = [index_match, judged_match].compact.join(" AND ")
        end
        filters = catalog_side_filters(filters)
        seen = {}
        walk_lanes(variants, nil).sum do |lane|
          aside = 0
          after = 0
          loop do
            hits = lane_posting_page(lane, after_rowid: after, page_size: SCAN_MODE_PAGE, index_match: index_match)
            break if hits.empty?

            ids = hits.map { |hit| hit.fetch(:passage_id) }.reject { |id| seen[id] }
            ids.each { |id| seen[id] = true }
            ids.each_slice(ID_SLICE) do |slice|
              aside += catalog_rows(slice, **filters).count { |row| !judge.keep?(row) }
            end
            after = hits.last.fetch(:scan_rowid)
            break if hits.size < SCAN_MODE_PAGE
          end
          aside
        end
      end
      private :set_aside_count

      # The MATCH conjunct naming the consonant judge's languages and
      # sources (Query::ConsonantExact::LANGUAGES / SOURCES).
      def judged_match
        tokens = ConsonantExact::LANGUAGES.flat_map { |code| Nabu::Query::LanguageAliases.variants(code) }.uniq
                                          .map { |code| %("#{Store::Indexer.language_token(code)}") }
        "(language : (#{tokens.join(' OR ')}) OR #{source_column_filter(ConsonantExact::SOURCES)})"
      end
      private :judged_match

      # #count over one tier part (#tier_parts): the one FTS count, the
      # staged count or the counted walk, as the filters ask.
      def count_part(variants, filters, cap:, scan_page:)
        index_match = index_match_filter(filters)
        filters = catalog_side_filters(filters)
        cjk = cjk_lane_expression(variants)
        unless cjk || filters_active?(filters)
          return copies_checked_count(variants, index_match, cap: cap, scan_page: scan_page)
        end

        if @language_stage && !cjk
          return staged_count(variants, filters, scan_page: scan_page, index_match: index_match)
        end

        counted_walk(walk_lanes(variants, cjk), filters, scan_page: scan_page, index_match: index_match)
      end
      private :count_part

      # == The tier on the counting and walking lanes
      #
      # #count, #run_scan (and Concord, which reads through them) read one
      # index tier by rowid ranges (TierScope::Scope#segments, from
      # Store::TierRuns): each stretch of the tier is counted or walked
      # with the index read bounded to it — the other tier's postings are
      # never read — and the passages filed since the tier table was built
      # are read through the catalogue's tier filter. Without a usable
      # table (or on an index whose rowid is not the passage id) these
      # lanes read the whole library, as before tiers, and #tier_note says
      # so; plain #run keeps its catalog-side over-fetch either way.

      # const: below this many matches a tier count is one read with the
      # stretches as an OR of rowid ranges, above it one bounded read per
      # stretch (measured 2026-12-28 on the live index: 18 bounded reads of
      # a rare phrase cost about 10 ms, one filtered read of its few
      # hundred matches under 1 ms; "love", 1 M matches, 9 ms bounded
      # against 190 ms filtered; the test whether a term is rare reads at
      # most this many postings, so it stays small)
      FEW_MATCHES = 2_000

      # The keys a tier adds to a filter set (TierScope.build).
      TIER_FILTER_KEYS = %i[exclude_sources only_sources].freeze

      # nil, or the line the last #count / #run_scan leaves when its tier
      # could not be bounded and it read the whole library. Reset every run.
      attr_reader :tier_note

      # [[segments, filters]] — the parts a counting or walking lane reads
      # for +filters+ (which carry the tier's catalog filter), in corpus
      # order: one unbounded part (segments nil) with the filters as they
      # are when the scope narrows nothing or was never bounded; when
      # bounded, the tier's stretches together without the tier filter
      # (every id in them is the tier's) and then the live tail with it;
      # when the tier table cannot be used, one unbounded part without the
      # tier filter, #tier_note set.
      def tier_parts(filters)
        scope = @tier_scope
        return [[nil, filters]] unless scope&.narrowing?

        bare = filters.except(*TIER_FILTER_KEYS)
        segments = scope.segments
        # A scope never bounded (no tier table asked for) keeps its
        # catalogue filter whole: exact, if not quick.
        return [[nil, filters]] if segments.nil? && scope.unbounded.nil?

        unless segments && rowid_is_passage_id?
          @tier_note = scope.unbounded_note ||
                       scope.with(unbounded: "the search index does not key its rows by passage").unbounded_note
          return [[nil, bare]]
        end

        stretches, tail = segments.partition { |_lo, _hi, live| !live }
        [[stretches.map { |lo, hi, _| [lo, hi] }, bare], [tail.map { |lo, hi, _| [lo, hi] }, filters]]
      end

      # Run +block+ with every index read bounded to +segments+ ([[lo, hi]]
      # ascending, hi nil = open; nil = the whole index).
      def within_rowids(segments)
        saved = @rowid_segments
        @rowid_segments = segments
        yield
      ensure
        @rowid_segments = saved
      end

      # The rows +read+ (called with a rowid floor, a ceiling or nil, and a
      # row budget) gives across the current segments in rowid order, from
      # past +after+, at most +limit+ — one bounded read per segment
      # reached, so the index seeks each stretch and never reads between;
      # or, when +matching+ (the read's MATCH dataset) has FEW_MATCHES or
      # fewer rows, one read kept to the segments by an OR of rowid ranges
      # (the block's fourth argument).
      def segment_rows(matching, after:, limit:, &read)
        segments = @rowid_segments or return read.call(after, nil, limit, nil)
        return read.call(after, nil, limit, rowid_ranges(segments)) if few_matches?(matching)

        rows = []
        segments.each do |low, high|
          next if after && high && high <= after

          floor = [after, low - 1].compact.max
          rows.concat(read.call(floor, high, limit - rows.size, nil))
          break if rows.size >= limit
        end
        rows
      end

      # Does +matching+ hold FEW_MATCHES rows or fewer? Kept per statement
      # for the searcher's life (a walk asks once per page).
      def few_matches?(matching)
        (@few_matches ||= {}).fetch(matching.sql) do |key|
          @few_matches[key] = matching.limit(self.class::FEW_MATCHES + 1).count <= self.class::FEW_MATCHES
        end
      end

      # +dataset+ (an fts table) bounded to rowids (floor, high].
      def rowid_window(dataset, floor, high)
        dataset = dataset.where(Sequel.lit("rowid > ?", floor)) if floor
        dataset = dataset.where(Sequel.lit("rowid <= ?", high)) if high
        dataset
      end

      # Is the main table's rowid the catalog passage id (the contentless
      # shape)? Memoized.
      def rowid_is_passage_id?
        return @rowid_is_passage_id unless @rowid_is_passage_id.nil?

        @rowid_is_passage_id = Store::Indexer.fts_contentless?(@fulltext)
      rescue Sequel::DatabaseError
        @rowid_is_passage_id = false
      end

      # nil, or the line a #count leaves when its total holds copies the
      # hit list shows once (COPY_CHECK_CEILING note). Reset every run.
      attr_reader :copies_note

      # true when the last #count is a floor: a stage count past
      # STAGE_COUNT_CEILING (#count_note says what was checked). Reset
      # every run.
      attr_reader :count_bounded, :count_note

      # The matches a count under a stage in the language filter checks
      # through the catalog, in corpus order, before it stops and reports
      # a floor (the stage is a document-grain filter the index cannot
      # answer; the language's sources mostly hold several stages, so a
      # split by source does not spare the walk). Measured 2026-12-26 on
      # the live library: deus under lat:med walked its 590,142 Latin
      # matches in 29 s, about 50 µs a match; 60,000 keep the count near
      # 3 s.
      # const: engine knob — the reader budget of a staged count
      STAGE_COUNT_CEILING = 60_000

      # #count under a stage: every match counted when the language's
      # matches number STAGE_COUNT_CEILING or fewer, else the first
      # STAGE_COUNT_CEILING in corpus order checked and the count marked
      # a floor, with a plain note.
      def staged_count(variants, filters, scan_page:, index_match:)
        matches = fts_count(variants, index_match)
        lanes = walk_lanes(variants, nil)
        return counted_walk(lanes, filters, scan_page: scan_page, index_match: index_match) if
          matches <= STAGE_COUNT_CEILING

        floor = counted_walk(lanes, filters, scan_page: scan_page, index_match: index_match,
                                             ceiling: STAGE_COUNT_CEILING)
        @count_bounded = true
        @count_note = "the count is a floor: the stage is checked passage by passage, and the first " \
                      "#{STAGE_COUNT_CEILING} of the language's #{matches} matches were checked — narrow " \
                      "by date or source for an exact count"
        floor
      end

      # The matches in sources holding several editions of one work
      # (CatalogJoin#edition_copy_sources) a #count checks one by one
      # through the catalog, so a retired or lower edition's copy of a
      # citation is not counted beside the edition the hit list shows.
      # Past it the index count stands and #copies_note says how many of
      # its matches lie in such sources.
      # const: engine knob — the catalog check of one match is a primary-key
      # probe with the two copy rules (measured 2026-12-26 on the live
      # catalog: arma's matches in those sources checked in about 1.1 s,
      # the count 105,953 → 105,240; et and καί, past the ceiling, keep
      # the index count with the note at no extra cost)
      COPY_CHECK_CEILING = 20_000

      # Whether #count of +query+ under index-side filters only (--lang,
      # --source, --axis) is the one FTS count — false when the query takes
      # the CJK bigram lane, whose count walks every posting through the
      # catalog (a caller pricing a count reads that as "not cheap").
      def index_countable?(query, lang: nil, sources: nil)
        variants = query_variants(query, lang: lang, source: nil, sources: sources)
        !variants.first.strip.empty? && cjk_lane_expression(variants).nil?
      end

      # One attic hit (P93-2): the withdrawn passage, its
      # stored-text snippet, and WHY it left — the loader-stamped reason
      # for a swept document, "revision-pruned" definitionally for a
      # passage-grain withdrawal, nil (rendered "unrecorded") for rows
      # withdrawn before the reason column existed.
      WithdrawnResult = Data.define(:urn, :language, :snippet, :document_title, :reason,
                                    :withdrawn_at)

      # The attic search (P93-2): `search --withdrawn` scans the WITHDRAWN
      # set — passages themselves withdrawn OR under a withdrawn document —
      # matching every whitespace token of any fold variant as a SUBSTRING
      # of the folded text (the fragment idiom: an attic inspection wants
      # ]μηνιν too). Deliberately NOT an FTS lane: the set is tiny
      # (measured 2026-09-02: 9,085 passages / 22 documents live) and
      # indexing withdrawn rows would complicate the two-level visibility
      # rule for an on-request question; the stream is bounded by the set,
      # cut at +limit+, corpus (passage-id) order.
      def run_withdrawn(query, limit: 20)
        token_sets = Nabu::Normalize.query_forms(query.to_s)
                                    .map(&:split).reject(&:empty?).uniq
        return [] if token_sets.empty?

        results = []
        withdrawn_rows.each do |row|
          text = row[:text_normalized].to_s
          next unless token_sets.any? { |tokens| tokens.all? { |token| text.include?(token) } }

          results << withdrawn_result(row, token_sets.first)
          break if results.size >= limit
        end
        results
      end

      # Term-less filtered browse (P42-6): a direct filtered page of the
      # catalog in CORPUS ORDER — passages.id ascending, the catalog's
      # insertion order. (A rank-skipped SEARCH page is, since P42-r3, a
      # corpus-wide sample presented in this same order — browse stays a
      # deterministic walk because its filters, not a term, bound the page.) There is NO FTS MATCH and NO
      # ranking here: the page is drawn straight from the catalog under the
      # active filters. Two consequences, both deliberate: the page has no inner
      # window (it is not a bounded FTS window the catalog join then thins), so
      # the P35-6 incomplete-page hint CANNOT arm — page-fill is exact against
      # +limit+ — and there is no rank to skip, so #rank_note stays nil. The
      # snippet has no term to bracket: build_result with an empty query renders
      # a leading window of the stored text (StoredSnippet's no-term path).
      #
      # The LEGALITY of a term-less browse — that at least one content-narrowing
      # filter (date window, place, genre facet, or loans) must be present, and
      # that --lang/--license/--source/--axis do not qualify alone — is enforced
      # at the CLI seam, not here: this method lists whatever the filters select,
      # exactly as visible_passages composes them for ranked search.
      def browse(lang: nil, license: nil, limit: 20, from: nil, to: nil, place: nil,
                 facets: nil, source: nil, sources: nil, loans: nil, meter: nil, meter_pattern: nil,
                 lect: nil, script: nil, within: nil, date_basis: nil)
        @incomplete_hint = nil
        @rank_note = nil
        @meter_note = nil
        @place_note = nil
        @language_stage = nil
        lang, lect = stage_language(lang, lect)
        posted = loans && loans_posted?(source)
        place = place_resolution(place)
        dataset = visible_passages(lang: lang, license: license, from: from, to: to,
                                   place: place,
                                   facets: facets, source: source, sources: sources, loans: (loans unless posted),
                                   meter: meter, meter_pattern: meter_pattern,
                                   script: script_code(script), within: within_spec(within),
                                   date_basis: Nabu::Query::DateBasis.parse(date_basis),
                                   **lect_filter(lect), **scope_filters)
                  .order(Sequel[:passages][:id])
                  .select(*catalog_columns)
        dataset = dataset.where(Sequel[:documents][:id] => place_document_set(place)) if place
        rows = if posted
                 loan_posting_page(dataset, loans, limit)
               else
                 browse_page(dataset, limit)
               end
        note_meter(meter, meter_pattern, empty: rows.empty?)
        rows.map { |row| build_result(row, "", exact: false, word: false) }
      end

      # const: a place's documents up to this many are read once and listed
      # in the browse's statement (one read for every stretch of the tier);
      # a commoner place keeps the subquery — a statement-size bound, not
      # a corpus census.
      PLACE_DOCUMENTS_LISTED = 20_000

      # CatalogJoin#place_documents for the browse: the ids themselves when
      # few, else the subquery.
      def place_document_set(place)
        documents = place_documents(place)
        ids = documents.limit(PLACE_DOCUMENTS_LISTED + 1).select_map(Sequel[:document_axes][:document_id]).uniq.sort
        ids.size > PLACE_DOCUMENTS_LISTED ? documents : ids
      end

      # The browse page in corpus order: under a bounded tier, read stretch
      # by stretch (each a passage-id range of the tier, the live tail
      # last), so the walk never steps through the other tier's passages;
      # the tier's catalogue filter rides every read (a no-op inside the
      # stretches).
      def browse_page(dataset, limit)
        segments = @tier_scope&.narrowing? ? @tier_scope.segments : nil
        return dataset.limit(limit).all unless segments

        id = Sequel[:passages][:id]
        segments.each_with_object([]) do |(low, high, _live), rows|
          break rows if rows.size >= limit

          part = dataset.where(id >= low)
          part = part.where(id <= high) if high
          rows.concat(part.limit(limit - rows.size).all)
        end
      end

      # The loans posting's read grain: passage ids per catalog probe.
      # const: engine knob — one primary-key range slice of the posting;
      # 56,581 grc passages (2026-12-21) walk in at most a dozen probes
      LOAN_POSTING_SLICE = 5_000

      # Whether the precompiled loans posting (Store::LoanIndex) serves
      # this browse: built and non-empty, and — on one shelf — holding
      # that shelf's rows (a shelf outside its roster keeps the in-place
      # read, bounded to the shelf).
      def loans_posted?(source)
        return Store::LoanIndex.populated?(@catalog) if source.nil?

        source_id = @catalog[:sources].where(slug: source).get(:id)
        !source_id.nil? && Store::LoanIndex.covers_source?(@catalog, source_id)
      end

      # The term-less loans browse off the posting: the code's passage ids
      # in passage order, a slice at a time, each slice intersected with
      # the browse's other filters (+dataset+, already corpus-ordered)
      # until the page fills or the posting ends. Same page as the
      # in-place read: corpus order, the same filters. +slice+ overrides
      # LOAN_POSTING_SLICE (tests pin the multi-slice walk).
      def loan_posting_page(dataset, code, limit, slice: LOAN_POSTING_SLICE)
        rows = []
        after = 0
        while rows.size < limit
          ids = Store::LoanIndex.passage_ids(@catalog, code: code, after: after, limit: slice)
          break if ids.empty?

          rows.concat(dataset.where(Sequel[:passages][:id] => ids).limit(limit - rows.size).all)
          break if ids.size < slice

          after = ids.last
        end
        rows
      end

      # The filter-first mode (P75 C-10, owner-ruled: guard-sampled search
      # and filter-first search are TWO DIFFERENT MODES). #run answers
      # "where does this term rank corpus-wide?" — and under the ubiquity
      # guard its page is a corpus-wide SAMPLE that selective filters can
      # thin to nothing. #run_scan answers "which of THESE documents carry
      # the term?": it streams the term's postings in CORPUS ORDER (keyset
      # rowid seeks — the sampled_hits lesson: FTS5 honors rowid range
      # constraints without materializing the posting list) and intersects
      # each posting page with the catalog filters until the page fills.
      # Deterministic by contract — no rank, no sample, same MATCH
      # semantics as #run. The reader asked for the whole walk, so no
      # ceiling applies unless +scan_ceiling+ names one (a test/tuning
      # seam); a ceiling that cuts the walk is announced via
      # #incomplete_hint, never silent. A pure-CJK query walks the bigram
      # lane too, so the scan sees what the ranked page sees.
      # +snippets: false+ leaves every Result's snippet nil: a caller that
      # never renders one (the concordance locates its own keyword) skips
      # the per-hit snippet build, which dominates the walk on long
      # passages.
      def run_scan(query, lang: nil, license: nil, limit: 20, from: nil, to: nil, place: nil,
                   facets: nil, source: nil, sources: nil, loans: nil, meter: nil, meter_pattern: nil,
                   lect: nil, script: nil, within: nil, date_basis: nil,
                   scan_page: SCAN_MODE_PAGE, scan_ceiling: nil, snippets: true, fold: false)
        args = { lang: lang, license: license, limit: limit, from: from, to: to, place: place, facets: facets,
                 source: source, sources: sources, loans: loans, meter: meter, meter_pattern: meter_pattern,
                 lect: lect, script: script, within: within, date_basis: date_basis, scan_page: scan_page,
                 scan_ceiling: scan_ceiling, snippets: snippets }
        reading = self.class.script_reading(query, lang: lang, source: source, sources: sources)
        args = args.merge(lang: reading.lang)
        page = with_consonant_fallback(reading.query, fold: fold) do |judge|
          run_scan_page(reading.query, judge: judge, **args)
        end
        @script_note = reading.note
        page
      end

      # #run_scan under the consonant judge (nil = the fold alone): the walk
      # keeps only the rows the judge lets stand, so the page still fills.
      def run_scan_page(query, judge:, lang:, license:, limit:, from:, to:, place:, facets:, source:, sources:,
                        loans:, meter:, meter_pattern:, lect:, script:, within:, date_basis:, scan_page:,
                        scan_ceiling:, snippets:)
        reset_notes
        @consonant = judge
        refuse_pattern!(query)
        lang, lect = stage_language(lang, lect)
        @rank_note = SCAN_MODE_NOTE
        variants = query_variants(query, lang: lang, source: source, sources: sources)
        return [] if variants.first.strip.empty?

        filters = search_filters(lang: lang, license: license, from: from, to: to, place: place, facets: facets,
                                 source: source, sources: sources, loans: loans, meter: meter,
                                 meter_pattern: meter_pattern, lect: lect, script: script, within: within,
                                 date_basis: date_basis)
        page, walked = tiered_walk(variants, filters, limit: limit, page_size: scan_page, ceiling: scan_ceiling)
        @folded_run = { query: query, variants: variants, filters: filters }
        if walked
          @incomplete_hint = "--scan walked the first #{walked} matches in corpus order — " \
                             "deeper matches were not checked (narrow the filters or the term)"
        end
        page = page.sort_by { |row| row.fetch(:passage_id) }
        note_meter(meter, meter_pattern, empty: page.empty?)
        page.map { |row| build_result(row, query, exact: false, word: false, snippet: snippets) }
      end

      # Search-by-sign (P75 C-4, the inverse of `nabu signs`): the page
      # matches ANY of +values+ — a sign's OSL reading values, each folded
      # through the standard query variants and ORed in the MATCH (exactly
      # the fold-union machinery multi-variant queries already ride).
      # Document-grain filters compose as in #run; the exact/word/words
      # modifiers and the meter facet do not (value-token grain — the CLI
      # refuses the composition). The snippet brackets the value that
      # actually matched each hit. The ubiquity guard applies unchanged: a
      # sign with a function-word-frequency value (𒀀's "a") serves the
      # honest corpus-order sample, rank_note armed.
      def run_sign(values, lang: nil, license: nil, limit: 20, from: nil, to: nil, place: nil,
                   facets: nil, source: nil, sources: nil, loans: nil, lect: nil, script: nil,
                   date_basis: nil, ubiquity_threshold: self.class.ubiquity_threshold)
        reset_notes
        lang, lect = stage_language(lang, lect)
        variants = values.flat_map { |value| Nabu::Normalize.query_forms(value.to_s) }
                         .reject { |form| form.strip.empty? }.uniq
        return [] if variants.empty?

        filters = { lang: lang, license: license, from: from, to: to, place: place_resolution(place),
                    facets: facets, source: source, sources: sources, loans: loans,
                    script: script_code(script),
                    date_basis: Nabu::Query::DateBasis.parse(date_basis) }.merge(lect_filter(lect))
        page = folded_page(variants, filters, limit: limit, urn: nil, ubiquity_threshold: ubiquity_threshold,
                                              walk_ceiling: WALK_CEILING)
        page.map { |row| build_result(row, matched_value(row, values), exact: false, word: false) }
      end

      # --exact verification: every whitespace token of the NFC-normalized
      # query must appear as a glyph-literal substring in the NFC-normalized
      # stored text. Glyph-exact, NOT display-exact — the query is NFC-folded
      # (so a decomposed input still matches composed storage) but nothing
      # else: no diacritic strip, no case fold, no reform fold. This is what
      # tells 弁 (the folded default, which also finds 辨/瓣/辯) apart from a
      # literal 弁.
      #
      # Both sides are NFC-normalized AT MATCH TIME (P40-w item 3): hbo/arc are
      # stored byte-verbatim in Masoretic mark order, which can diverge from NFC,
      # so a query typed in canonical order would miss the raw stored bytes if
      # only the query were folded. Normalizing the haystack too reconciles the
      # order without touching storage (or the snippet's stored-byte display).
      def exact_glyph_match?(text, query)
        haystack = Nabu::Normalize.nfc(text.to_s)
        Nabu::Normalize.nfc(query.to_s).split.all? { |token| haystack.include?(token) }
      end

      # Resolve a raw --place term once per run (P75 C-1) — identity claims
      # + name pattern per the PlaceFilter lanes; nil passes through. Every
      # surface over this class (CLI, MCP) inherits identity-awareness here.
      def place_resolution(place)
        return place unless place.is_a?(String)

        resolution = PlaceFilter.resolve(place, catalog: @catalog, places: @places)
        @place_note = place_note_for(resolution)
        resolution
      end

      # Validate a --within spec (P75 C-9): [lat, lon, km], WGS84 ranges,
      # positive radius — one enforcement point for every surface.
      def within_spec(within)
        return nil if within.nil?

        lat, lon, km = within
        unless within.size == 3 && [lat, lon, km].all?(Numeric) &&
               lat.abs <= 90 && lon.abs <= 180 && km.positive?
          raise Nabu::Error,
                "within: give LAT,LON,KM — latitude −90..90, longitude −180..180, a positive " \
                "radius in km (got #{within.inspect})"
        end
        [lat.to_f, lon.to_f, km.to_f]
      end

      # Fold and validate a --script tag (P75 C-2): the registry spelling
      # is a lowercase 4-letter ISO 15924-style tag (latn, xsux, egyd) —
      # anything else is refused with the expected shape, one enforcement
      # point for every surface (CLI and MCP both arrive here).
      def script_code(script)
        return nil if script.nil?

        code = script.to_s.strip.downcase
        unless code.match?(/\A[a-z]{4}\z/)
          raise Nabu::Error,
                "script: give a 4-letter ISO 15924-style tag as the registry spells it " \
                "(latn, xsux, egyd) — got #{script.inspect}"
        end
        code
      end

      # The lane note for +resolution+ (attr note above): nil for an
      # explicit LIKE pattern, the identity list (capped, truncation
      # announced) when identities matched, the honest fallback line
      # otherwise.
      def place_note_for(resolution)
        return nil if resolution.pattern&.match?(/[%_]/)

        return "place: \"#{resolution.term}\" has no registered identity — name-LIKE lane" unless resolution.identity?

        shown = resolution.identities.first(PLACE_NOTE_IDS).map { |ns, id| "#{ns}:#{id}" }
        extra = resolution.identities.size - shown.size
        ids = shown.join(" = ")
        ids += " … and #{extra} more" if extra.positive?
        if resolution.pattern
          "place: \"#{resolution.term}\" → #{ids} (identity refs + name match)"
        else
          "place: #{ids} (identity refs)"
        end
      end

      private

      # Every per-run note starts nil (each attr's reset-every-run contract).
      def reset_notes
        @consonant = nil
        @consonant_note = nil
        @consonant_tally = nil
        @script_note = nil
        @incomplete_hint = nil
        @rank_note = nil
        @meter_note = nil
        @words_note = nil
        @word_grain = nil
        @place_note = nil
        @folded_run = nil
        @language_stage = nil
        @copies_note = nil
        @count_bounded = nil
        @count_note = nil
        @tier_note = nil
        @phrase_lead = nil
        @phrase_clause = nil
        @phrase_held = nil
        @phrase_ids = nil
        @match_ids_read = nil
      end

      # A suffix/infix/single-character pattern the word index cannot answer
      # (Query::Pattern): refused in plain words, before any MATCH — the
      # literal-quoting retry would otherwise rewrite it into a different
      # query (*λογια → the whole word λογια) without a word.
      def refuse_pattern!(query)
        message = Pattern.word_refusal(query)
        raise Pattern::Unsupported, message if message
      end

      # The one filter hash #run, #run_scan and #count share — the raw
      # surface args resolved once (place identities, script tag, radius,
      # date basis, lect).
      def search_filters(lang:, license:, from:, to:, place:, facets:, source:, sources:, loans:, meter:,
                         meter_pattern:, lect:, script:, within:, date_basis:)
        { lang: lang, license: license, from: from, to: to, place: place_resolution(place),
          facets: facets, source: source, sources: sources, loans: loans,
          meter: meter, meter_pattern: meter_pattern,
          script: script_code(script), within: within_spec(within),
          date_basis: Nabu::Query::DateBasis.parse(date_basis) }.merge(lect_filter(lect), scope_filters)
      end

      # The tier's catalogue filter and the reader's text-quality
      # restriction riding with it (TierScope::Scope#quality).
      def scope_filters
        return {} unless @tier_scope

        @tier_scope.filters.merge(@tier_scope.quality_filters)
      end

      # The Buckwalter shelves: their search form is the Arabic the stored
      # Buckwalter encodes (QuranicCorpus.search_source), so a Buckwalter-
      # TYPED query only meets them through the same rendering.
      # const: the sources whose adapter declares the Buckwalter search form (code fact, not a census)
      BUCKWALTER_SOURCES = %w[quranic-corpus].freeze
      BUCKWALTER_LANGUAGE = "ara-Latn"
      private_constant :BUCKWALTER_SOURCES, :BUCKWALTER_LANGUAGE

      # The fold union (Normalize.query_forms) plus — ONLY when the search
      # is scoped to the Buckwalter shelves (--source naming one, a source
      # list holding nothing else, or --lang ara-Latn; an axis that merely
      # INCLUDES one, like arabic, does not qualify — its Arabic-script
      # shelves would take the noise) — the query read as Buckwalter: rendered to Arabic
      # on its RAW case (S ص ≠ s س) and folded the way the shelf was
      # indexed. Never unscoped: read as Buckwalter, any Latin query would
      # grow an Arabic variant (English "man" → من) matching the Arabic
      # shelves library-wide — the P79-1 noise genus. An Arabic-script
      # query needs no variant: the shelf's form is already Arabic.
      def query_variants(query, lang:, source:, sources:)
        variants = Nabu::Normalize.query_forms(query.to_s, language: lang)
        variants = joined_variants(variants, lang: lang)
        variants = colonial_variants(variants, query, lang: lang, source: source, sources: sources)
        variants = wylie_variants(variants, query, lang: lang, source: source, sources: sources)
        return variants unless buckwalter_scope?(lang, source, sources)

        reading = Nabu::Normalize.search_form(Nabu::Adapters::Buckwalter.to_arabic(query.to_s),
                                              language: BUCKWALTER_LANGUAGE)
        reading.strip.empty? ? variants : (variants | [reading])
      end

      # A query typed with a word's line stroke or bracket (ὑπογραμ/ματεύς,
      # as the stone writes it) is also read with the word joined — the
      # passage index form (Normalize.join_split_words), which the index
      # holds for every passage loaded since the join: the stroke reading
      # finds the passages indexed before it, the joined one those after.
      def joined_variants(variants, lang:)
        variants | variants.map { |variant| Nabu::Normalize.join_split_words(variant, language: lang) }
      end

      # The colonial-spelling readings (Query::ColonialSpelling), appended
      # after the fold union and ONLY in their scopes: a search confined
      # to the Parra-letter shelves (popolwuj, brinton; --lang quc/cak)
      # also reads the standard letters as Ꜩ ꜯ ꜫ ꜭ; one confined to LANGAS
      # (--lang qwc) also reads colonial Quechua spelling as the editors'
      # transliteration, keeping only spellings the index holds. A search
      # with no scope named tries only the held Parra forms that carry a
      # Parra letter (ColonialSpelling.parra_held_forms).
      def colonial_variants(variants, query, lang:, source:, sources:)
        scope = { lang: lang, source: source, sources: sources }
        frequencies = lambda { |terms|
          # counted up to the rank guard's threshold: only whether a spelling
          # is held matters, and which of two held is commoner
          if @term_frequency.respond_to?(:document_frequencies)
            @term_frequency.document_frequencies(terms, cap: UBIQUITY_THRESHOLD)
          end
        }
        if ColonialSpelling.parra_scope?(**scope)
          variants |= ColonialSpelling.parra_forms(query).flat_map do |form|
            Nabu::Normalize.query_forms(form, language: lang)
          end
        elsif lang.nil? && source.nil? && Array(sources).empty?
          variants |= ColonialSpelling.parra_held_forms(query, frequencies: frequencies)
        end
        return variants unless ColonialSpelling.quechua_scope?(**scope)

        quechua_kept(variants, query) | ColonialSpelling.quechua_forms(query, frequencies: frequencies)
      end

      # A query typed with the transliteration's ĉ or ŝ, confined to the
      # Quechua shelves, keeps only the fold variants that still write them
      # (as their index letters, Normalize::KEPT_LETTERS): the generic
      # variant, which folds ĉ to c, would take in every c and ç word.
      def quechua_kept(variants, query)
        letters = Nabu::Normalize.kept_index_letters(query, language: ColonialSpelling::QUECHUA_LANGUAGE)
        return variants if letters.empty?

        variants.select { |variant| letters.all? { |letter| variant.include?(letter) } }
      end

      # A Wylie query read as the Polyglotta's older Tibetan romanization
      # (Query::TibetanRomanization), appended ONLY in its scope.
      def wylie_variants(variants, query, lang:, source:, sources:)
        return variants unless TibetanRomanization.scope?(lang: lang, source: source, sources: sources)

        reading = TibetanRomanization.reading(query)
        reading ? variants | Nabu::Normalize.query_forms(reading, language: lang) : variants
      end

      def buckwalter_scope?(lang, source, sources)
        listed = Array(sources)
        BUCKWALTER_SOURCES.include?(source) || (listed.any? && (listed - BUCKWALTER_SOURCES).empty?) ||
          lang.to_s.casecmp?(BUCKWALTER_LANGUAGE)
      end

      # Non-exact page (the folded FTS path, unchanged semantics): one bounded
      # inner window, reassembled in FTS rank order after the catalog join drops
      # filtered rows, trimmed to the page. --limit already means "displayed
      # hits" here — only catalog-side filters thin the window, and that
      # thinning is announced by the P35-6 exhausted-window hint.
      # The P42-3 lang seam rides FIRST: when the index carries the language
      # column, --lang becomes a MATCH conjunct and leaves the catalog-side
      # filter set entirely — the window cannot starve on it, and
      # filters_active? honestly stops counting it toward the hint. On a
      # pre-rebuild index index_language_match is nil and the filters hash
      # passes through untouched: byte-identical to the old path.
      # The P42-2 guard rides here too: before ranking, the fts5vocab df probe
      # bounds the candidate set the bm25 ORDER BY would have to score. Above
      # +ubiquity_threshold+ postings the rank is skipped — same MATCH, same
      # filters, same snippets — and #rank_note arms the honest footer clause.
      # Below (or when the probe is unavailable — nil — or under the
      # ranking-independent urn probe), byte-identical to before.
      # (The probe reads the TEXT variants only; the sentinel language and
      # source tokens are invisible to it, so the ceiling stays a valid
      # upper bound — a lang/source-narrowed candidate set is only ever
      # smaller.)
      # P42-r3: the skipped-rank window is a corpus-wide SAMPLE (rowid-anchor
      # probes over the posting list), not the head of the list — the head
      # window collapsed onto the first matching document in id space and
      # served the identical degenerate page for every guarded term. The
      # sampled hits present in passage-id order, so the page still reads as
      # corpus order; it is just drawn from the whole corpus, announced by
      # the note. A fixture-scale corpus samples exhaustively (the attempt
      # budget dwarfs the posting list), where sample == the full match set.
      def folded_page(variants, filters, limit:, urn:, ubiquity_threshold:, walk_ceiling:, reach: 1, skip: {})
        index_match = index_match_filter(filters)
        filters = catalog_side_filters(filters)
        ranked = urn ? true : rank?(variants, ubiquity_threshold)
        @rank_note = ranked ? nil : RANK_SKIP_NOTE
        limit *= reach if ranked
        inner_limit = limit * INNER_LIMIT_FACTOR
        cjk = ranked ? cjk_lane_expression(variants) : nil
        window = inner_limit
        inner_limit = whole_window(inner_limit) if ranked && urn.nil? && cjk.nil?
        hits = if cjk
                 cjk_merged_hits(cjk, variants, inner_limit: inner_limit, urn: urn,
                                                index_match: index_match)
               elsif ranked
                 (unseen_matches(variants, filters, index_match: index_match, limit: inner_limit) unless urn) ||
                   (words_ranked_hits(variants, inner_limit: inner_limit, index_match: index_match) unless urn) ||
                   fts_hits_with_literal_fallback(variants, inner_limit: inner_limit, urn: urn,
                                                            ranked: true, index_match: index_match)
               else
                 sampled_hits_with_literal_fallback(variants, inner_limit: inner_limit,
                                                              index_match: index_match)
               end
        # An empty RANKED window is the whole match set (nothing matched);
        # an empty sample only means the draws missed.
        return [] if hits.empty? && (ranked || !filters_active?(filters))

        ordered_ids = hits.map { |row| row.fetch(:passage_id) }.reject { |id| skip[id] }
        page = visible_head(ordered_ids, filters, limit)
        # A sampled page (guard fired) is cut in DRAW order for unbiasedness,
        # then sorted for presentation — id order reads as corpus order.
        page = page.sort_by { |row| row.fetch(:passage_id) } unless ranked
        window_exhausted = hits.size >= inner_limit
        # A window that held every match, thinned by the filters: the short
        # page is the truth, and says how it was read.
        @rank_note = WHOLE_WINDOW_NOTE if inner_limit > window && page.size < limit && ordered_ids.size > page.size
        # An index-side filter (+index_match+) thins a sample as much as a
        # catalog-side one: a short sampled page under it is completed too.
        if urn.nil? && page.size < limit && (filters_active?(filters) || (index_match && !ranked)) &&
           (window_exhausted || !ranked)
          return completed_page(page, walk_lanes(variants, cjk), filters, limit: limit, ranked: ranked,
                                                                          walk_ceiling: walk_ceiling,
                                                                          index_match: index_match, skip: skip)
        end

        note_page_completeness(window_exhausted: window_exhausted, filters_active: filters_active?(filters),
                               page_size: page.size, limit: limit)
        page
      end

      # The filtered walk (WALK_CEILING note): +page+ (the thinned window's
      # survivors) topped up from the term's matches in corpus order under
      # the same catalog filters. Ranked survivors keep their rank order and
      # lead; a sampled page re-sorts into corpus order. The walk reaching
      # the end of the match list leaves no hint — the page is the truth;
      # a ceiling cut says so and names --scan.
      def completed_page(page, lanes, filters, limit:, ranked:, walk_ceiling:, index_match:, skip: {})
        seen = skip.merge(page.to_h { |row| [row.fetch(:passage_id), true] })
        extra, walked = lanes_walk(lanes, filters, limit: limit - page.size, page_size: SCAN_MODE_PAGE,
                                                   ceiling: walk_ceiling, index_match: index_match, seen: seen)
        page += extra
        page = page.sort_by { |row| row.fetch(:passage_id) } unless ranked
        # Under in-MATCH filters only, a walk that found nothing the sample
        # lacked leaves the page as drawn, and the note stays the sample's.
        @rank_note = ranked ? WALK_NOTE : SAMPLED_WALK_NOTE unless extra.empty? && !filters_active?(filters)
        @incomplete_hint = walk_truncated_hint(walked) if walked
        page
      end

      def walk_truncated_hint(walked)
        "the filtered walk read the first #{walked} matches in corpus order and stopped — deeper " \
          "matches were not checked; --scan walks every match"
      end

      # The ranked window for a page: +inner_limit+, or — when the guard
      # bounded the candidate set at WHOLE_WINDOW or fewer — one past that
      # bound, so the window holds every match and a page the catalog-side
      # filters thin is the truth without a walk. bm25 scores every match
      # before its LIMIT, so the wider window costs the rank nothing; the
      # walk read the phrase a second time ("in the beginning was the
      # word": 825 holders, 816 of them in the printed books the core
      # leaves out — 0.6 s of a 3 s search).
      def whole_window(inner_limit)
        bound = @rank_ceiling
        return inner_limit unless bound && bound <= whole_window_cap

        [inner_limit, bound + 1].max
      end

      # A ranked window read in two steps when the index-side filter
      # (language, source) narrows a match set the guard bounded at the
      # whole-window cap or fewer: the ids the filtered MATCH selects, then
      # those ids ranked by the query's own words. bm25 reads the document
      # count of every phrase of its MATCH, the filter's tokens among them —
      # the Latin language token's millions of rows were 0.7 s of a 0.8 s
      # rank of the 669 holders of "et in terra pax hominibus" under --lang
      # lat. nil when the window is read in one step.
      def words_ranked_hits(variants, inner_limit:, index_match:)
        bound = @rank_ceiling
        return nil unless index_match && bound && bound <= whole_window_cap && rowid_is_passage_id?

        ids = match_ids(variants, index_match, limit: whole_window_cap + 1)
        return [] if ids.empty?

        ranked_over(variants, ids, inner_limit).map { |id| { passage_id: id } }
      end

      # The ranked window when no match is seen: the query's matches, at
      # most WHOLE_WINDOW of them, read in corpus order and every one left
      # out by the catalog-side +filters+ — the window's first +limit+
      # (as many as the ranked window would hold; none of them is shown,
      # so their order is nobody's). nil when a match is seen, when there
      # are more, or with no catalog-side filter: the window is ranked.
      # bm25 counts the holders of every word of its MATCH: "of" (16
      # million holders on the live index, 2026-12-30) was 2.1 s of the
      # 2.9 s answer to "Of Mans First Disobedience" in the core library,
      # whose 1,281 matches are all in the printed books.
      def unseen_matches(variants, filters, index_match:, limit:)
        return nil unless filters_active?(filters)

        ids = match_ids(variants, index_match, limit: WHOLE_WINDOW + 1)
        return nil if ids.size > WHOLE_WINDOW || seen_any?(ids, filters)

        ids.first(limit).map { |id| { passage_id: id } }
      end

      # Does the catalog keep any of +ids+ under +filters+ (#visible_head's
      # reading, ID_SLICE at a time)?
      def seen_any?(ids, filters)
        ids.each_slice(ID_SLICE).any? do |slice|
          !id_probe(slice, **filters).get(Sequel[:passages][:id]).nil?
        end
      end

      # +ids+ in the index's bm25 order for +variants+ alone, at most
      # +limit+ (+rowid: SQLite must not seek the full-text index by rowid,
      # which reads it id by id), with the literal-fallback symmetry.
      def ranked_over(variants, ids, limit)
        read = lambda do |match|
          @fulltext[Store::Indexer::TABLE].where(Sequel.lit("passages_fts MATCH ?", match))
                                          .where(Sequel.lit("+rowid IN ?", ids))
                                          .order(Sequel.lit(RANK_SQL)).limit(limit)
                                          .select_map(Sequel.lit("rowid"))
        end
        read.call(match_expression(variants))
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        read.call(match_expression(variants.map { |variant| literal_expression(variant) }))
      end

      # The first +limit+ of +ids+ the catalog-side +filters+ keep, in the
      # ids' order, as catalog rows — read ID_SLICE at a time until the
      # page is full, so a whole window is not read text and all.
      def visible_head(ids, filters, limit)
        page = []
        ids.each_slice(ID_SLICE) do |slice|
          rows = catalog_rows(slice, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          page.concat(slice.filter_map { |id| rows[id] })
          break if page.size >= limit
        end
        page.first(limit)
      end

      # The guard verdict: rank when the estimated candidate set is bounded
      # (≤ threshold) or unknowable (nil — no vocabulary, fail open). The
      # probe is asked only whether the set passes the threshold (its cap:
      # each word's matches counted up to threshold + 1, where the
      # vocabulary's whole count of "the" took 2.1 s on the live index). A
      # quoted phrase is counted as the phrase ("of the": millions of
      # holders, 26 s to rank, now a sample); a prefix star still misses
      # and ranks, exactly as before the guard.
      def rank?(variants, threshold)
        @rank_ceiling = nil
        return true if threshold.infinite?

        ceiling = @term_frequency.candidate_ceiling(variants, cap: threshold)
        @rank_ceiling = ceiling
        ceiling.nil? || ceiling <= threshold
      end

      # The composed `language :` MATCH conjunct for +lang+ — nil when no
      # --lang is active or the index predates the P42-3 column (the caller
      # then leaves the filter catalog-side, exactly the old path). Tokens
      # are the Indexer's sentinel mint over the LanguageAliases equivalence
      # set (P40-r2: the typed code always a member), ORed inside one column
      # filter so any stored spelling of the language matches.
      def index_language_match(lang)
        return nil unless lang && index_language_column?

        tokens = Nabu::Query::LanguageAliases.variants(lang).map { |code| Store::Indexer.language_token(code) }
        "language : (#{tokens.map { |token| %("#{token}") }.join(' OR ')})"
      end

      # The composed `source :` MATCH conjunct(s) for --source/--axis
      # (P81-3) — nil when neither is active or the index predates the
      # source column (catalog-side path, exactly the old behavior).
      # +source+ (one slug) and +sources+ (an axis's member slugs, expanded
      # CLI-side — the axis itself is deliberately NOT in the index: an axis
      # is a registry tag over sources, so it compiles to an OR of source
      # tokens) AND-compose when both are given, exactly as the catalog
      # WHEREs did. An empty +sources+ stays "no filter", never a silent
      # match-nothing (the CatalogJoin contract).
      def index_source_match(source, sources)
        clauses = []
        clauses << source_column_filter([source]) if source
        slugs = Array(sources)
        clauses << source_column_filter(slugs) unless slugs.empty?
        return nil if clauses.empty? || !index_source_column?

        clauses.join(" AND ")
      end

      # One `source :` column filter over +slugs+ — the Indexer's sentinel
      # mint, ORed inside the column so any member slug matches.
      def source_column_filter(slugs)
        tokens = slugs.map { |slug| Store::Indexer.source_token(slug) }
        "source : (#{tokens.map { |token| %("#{token}") }.join(' OR ')})"
      end

      # The AND-composition of every index-side filter conjunct for
      # +filters+ (language + source today), or nil when none is active —
      # what the MATCH composers downstream take alongside the query.
      def index_match_filter(filters)
        conjuncts = [index_language_match(filters[:lang]),
                     index_source_match(filters[:source], filters[:sources])].compact
        conjuncts.empty? ? nil : conjuncts.join(" AND ")
      end

      # +filters+ with every conjunct that rides in the MATCH removed — the
      # catalog-side remainder (what thins windows and arms honesty hints).
      def catalog_side_filters(filters)
        filters = filters.merge(lang: nil) if index_language_match(filters[:lang])
        filters = filters.merge(source: nil, sources: nil) if index_source_match(filters[:source], filters[:sources])
        filters
      end

      # Feature-detect, memoized per instance: does the live fts table carry
      # the P42-3 language column? A missing fts table reads as false — the
      # MATCH itself then raises exactly as it always has.
      def index_language_column?
        return @index_language_column if defined?(@index_language_column)

        @index_language_column = begin
          Store::Indexer.fts_language_column?(@fulltext)
        rescue Sequel::DatabaseError
          false
        end
      end

      # Same memoized feature detect for the P81-3 source column.
      def index_source_column?
        return @index_source_column if defined?(@index_source_column)

        @index_source_column = begin
          Store::Indexer.fts_source_column?(@fulltext)
        rescue Sequel::DatabaseError
          false
        end
      end

      # --exact / --word paginated page (P39-r3 Defect 1, extended P40-w). A
      # glyph-literal OR whole-word post-filter can reject an unbounded run of
      # fold candidates, so --limit CANNOT mean an internal candidate-pool size
      # (owner ruling 2026-07-22: "he will understand --limit as the number of
      # ultimate hits to display"). Instead the candidates are read in bm25
      # order and verified slice by slice until +limit+ VERIFIED hits
      # accumulate or the candidates run out. A pathological fold-heavy
      # zero-match query is bounded by +scan_ceiling+ candidates; a ceiling
      # that truncates the scan before exhaustion arms the honesty hint (the
      # page never poses as complete over an abandoned scan).
      #
      # The candidates are ranked in ONE read (#verified_candidates): each
      # OFFSET page ranked every match again, so a scan to its ceiling read
      # 25 ranks (6–10 s for λόγος under --lang lat on the live index). The
      # index-side filters (language, source) ride in the MATCH as on a
      # plain page: kept catalog-side, they filled the ceiling with another
      # language's candidates (λόγος under --lang lat answered 0 of 3).
      def verified_page(variants, query, filters, limit:, urn:, scan_ceiling:, exact:, word:)
        index_match = index_match_filter(filters)
        filters = catalog_side_filters(filters)
        candidates = verified_candidates(variants, urn: urn, index_match: index_match, count: scan_ceiling + 1)
        truncated = candidates.size > scan_ceiling
        verified = []
        candidates.first(scan_ceiling).each_slice(limit * INNER_LIMIT_FACTOR) do |slice|
          collect_verified(slice, query, filters, into: verified, limit: limit, exact: exact, word: word)
          break if verified.size >= limit
        end
        # the completed-walk rule (CatalogJoin#walked_page): a short page
        # says where the scan stopped, or that every candidate was read
        if verified.size < limit
          @incomplete_hint = WALK_COMPLETE_NOTE
          @incomplete_hint = scan_truncated_hint(scan_ceiling, exact: exact, word: word) if truncated
        end
        verified.first(limit)
      end

      # +count+ fold candidates of +variants+ in bm25 order, as passage ids,
      # ranked once. Under an index-side filter, the first +count+ the
      # filtered MATCH selects in corpus order, ranked by the query's words
      # alone (#ranked_over): bm25 over the filter's own tokens read the
      # Latin language's millions of rows ("christus" under --lang lat: 3 s
      # against 0.2 s on the live index). When more match than +count+, the
      # scan's ceiling note says the first were read.
      def verified_candidates(variants, urn:, index_match:, count:)
        if index_match && urn.nil? && rowid_is_passage_id?
          return ranked_over(variants, match_ids(variants, index_match, limit: count), count)
        end

        fts_hits_with_literal_fallback(variants, inner_limit: count, urn: urn, index_match: index_match)
          .map { |row| row.fetch(:passage_id) }
      end

      # Verify one slice of candidate ids in bm25 order, appending the catalog-visible
      # rows whose PRISTINE stored text passes the active post-filter (the
      # candidates-then-verify pattern, the fuzzy/define precedent) until the
      # page limit is reached.
      def collect_verified(ordered_ids, query, filters, into:, limit:, exact:, word:)
        return if ordered_ids.empty?

        rows = catalog_rows(ordered_ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
        ordered_ids.each do |id|
          row = rows[id]
          next unless row && verified_hit?(row, query, exact: exact, word: word)

          into << row
          break if into.size >= limit
        end
      end

      # A candidate passes when it carries the query glyph-literally (--exact),
      # as a whole word (--word), or both (the word filter enforces the glyph
      # literality on the exact path via StoredSnippet.word_match?(exact: true)).
      def verified_hit?(row, query, exact:, word:)
        literal = if word
                    Nabu::Query::StoredSnippet.word_match?(
                      text: row.fetch(:text), language: row.fetch(:language),
                      terms: word_terms(query, exact: exact), exact: exact
                    )
                  else
                    !exact || exact_glyph_match?(row.fetch(:text), query)
                  end
        literal && consonant_keep?(row)
      end

      # Whether the consonant judge of the run (Query::ConsonantExact; none
      # = the fold alone) lets +row+ stand.
      def consonant_keep?(row)
        @consonant.nil? || @consonant.keep?(row)
      end

      # The query's locator tokens for the word filter / snippet: the raw
      # whitespace tokens for --exact (glyph-literal, matching exact_glyph_match?),
      # else the folded snippet terms (phrase quotes dropped, trailing prefix-*
      # stripped).
      def word_terms(query, exact:)
        exact ? query.to_s.split : snippet_terms(query)
      end

      def filters_active?(filters)
        %i[lang license from to place source loans meter meter_pattern lect_pairs lect_target
           script within date_basis exclude_sources only_sources exclude_quality
           exclude_licenses].any? { |key| filters[key] } ||
          (filters[:facets] || {}).any? || Array(filters[:sources]).any?
      end

      # The meter facet's honesty line (the attr_reader note): set only when
      # the filter is active. Probes are bounded by the meter LAYER (10⁵
      # rows, ~40ms live — the CatalogJoin cost note), and the two miss
      # probes run only on an empty page.
      def note_meter(meter, pattern, empty:)
        return unless meter || pattern

        models = @catalog[:enrichments].where(kind: "meter").distinct.select_map(:model).compact.sort
        @meter_note =
          if models.empty?
            "meter filter active, but this catalog holds no meter enrichments — " \
              "the pedecerto/hypotactic syncs produce them"
          elsif empty && meter_enrichments(meter, pattern).empty?
            "#{meter ? "meter '#{meter}'" : "meter pattern '#{pattern}'"} matches no meter " \
              "enrichment — known meters: #{known_meters.join(', ')}"
          else
            # P152: the scansion lane's rows are machine (silver) — named so
            "meter: #{models.map { |m| Store::SilverMeter.silver?(m) ? "#{m} (silver)" : m }.join('/')} enrichments"
          end
      end

      # The distinct meter values actually held, for the miss note — capped
      # for render honesty, elision marked.
      def known_meters
        values = @catalog[:enrichments].where(kind: "meter")
                                       .distinct.select_map(Sequel.function(:json_extract, :payload_json, "$.meter"))
                                       .compact.reject(&:empty?).sort
        values.size > METER_NOTE_VALUES ? values.first(METER_NOTE_VALUES) + ["…"] : values
      end

      # The --exact/--word scan-ceiling truncation hint (P35 truncation honesty):
      # say what was hidden, naming the active filter. The old INCOMPLETE_PAGE_HINT
      # ("raise --limit to search deeper") is WRONG under the new --limit semantics
      # and is never emitted on this path — raising --limit widens the page, it
      # does not deepen the scan.
      def scan_truncated_hint(scan_ceiling, exact:, word:)
        kind = if exact && word then "whole-word glyph-literal"
               elsif exact then "glyph-literal"
               elsif word then "whole-word"
               else "exact-consonant"
               end
        "scanned the first #{scan_ceiling} fold candidates for #{kind} matches — " \
          "later candidates were not checked, so more may exist"
      end

      # The user's text passes through as FTS5 syntax first (power queries —
      # AND/OR/NEAR/"phrases" — keep working verbatim). When FTS5 rejects it
      # (owner report 2026-07-18: `search --help` crashed with a raw fts5
      # backtrace; so does any hyphen-leading or unbalanced-quote query),
      # retry ONCE with every token literal-quoted (internal quotes doubled
      # — the escaped form cannot syntax-error), so hyphenated words and
      # option-looking strings just search. Non-fts errors re-raise.
      def fts_hits_with_literal_fallback(variants, inner_limit:, offset: 0, urn: nil, ranked: true,
                                         index_match: nil)
        fts_hits(match_expression(variants), inner_limit: inner_limit, offset: offset, urn: urn,
                                             ranked: ranked, index_match: index_match)
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        literal = variants.map { |variant| literal_expression(variant) }
        fts_hits(match_expression(literal), inner_limit: inner_limit, offset: offset, urn: urn,
                                            ranked: ranked, index_match: index_match)
      end

      # #run_scan's walk over the tier parts (#tier_parts) in corpus
      # order: each part walked bounded to its rowids, one +seen+ across
      # them, the ceiling shared. Returns [rows, walked] as #lanes_walk.
      def tiered_walk(variants, filters, limit:, page_size:, ceiling:)
        lanes = walk_lanes(variants, cjk_lane_expression(variants))
        rows = []
        seen = {}
        read = 0
        @walk_read = 0
        tier_parts(filters).each do |segments, part|
          break if rows.size >= limit

          left = ceiling && (ceiling - read)
          break if left && left <= 0

          found, walked = within_rowids(segments) do
            lanes_walk(lanes, catalog_side_filters(part), limit: limit - rows.size, page_size: page_size,
                                                          ceiling: left, index_match: index_match_filter(part),
                                                          seen: seen)
          end
          rows.concat(found)
          return [rows, read + walked] if walked

          read = @walk_read
        end
        [rows, nil]
      end

      # The posting lanes a walk reads, each in rowid (= corpus) order: the
      # main fts table, plus the CJK bigram lane when the query rides it
      # (its substring matches are invisible to the main table).
      def walk_lanes(variants, cjk)
        lanes = [[:main, variants]]
        lanes << [:cjk, cjk] if cjk
        lanes
      end

      # The posting walk (P75 C-10, and the default mode's completion):
      # each lane's postings in corpus order, page by page, intersected with
      # the catalog filters until +limit+ rows survive or every lane is
      # exhausted. +seen+ ({passage_id => true}) skips rows already on the
      # page and dedupes across lanes. +ceiling+ (nil = none) bounds the
      # postings read per lane. Returns [rows, walked] — walked is the
      # posting count when a ceiling cut the walk, nil when it was whole.
      def lanes_walk(lanes, filters, limit:, page_size:, ceiling:, index_match:, seen: {})
        rows = []
        cut = nil
        lanes.each do |lane|
          break if rows.size >= limit

          lane_rows, walked = lane_walk(lane, filters, limit: limit - rows.size, page_size: page_size,
                                                       ceiling: ceiling, index_match: index_match, seen: seen)
          rows.concat(lane_rows)
          cut = [cut, walked].compact.max
        end
        [rows, cut]
      end

      # One lane's walk (#lanes_walk), keyset-paged on the last rowid so no
      # posting is ever re-read.
      def lane_walk(lane, filters, limit:, page_size:, ceiling:, index_match:, seen:)
        rows = []
        after = 0
        walked = 0
        loop do
          size = ceiling ? [page_size, ceiling - walked].min : page_size
          hits = lane_posting_page(lane, after_rowid: after, page_size: size, index_match: index_match)
          break if hits.empty?

          collect_scan_survivors(hits.reject { |hit| seen[hit.fetch(:passage_id)] }, filters,
                                 into: rows, limit: limit, seen: seen)
          walked += hits.size
          @walk_read = @walk_read.to_i + hits.size
          after = hits.last.fetch(:scan_rowid)
          break if rows.size >= limit || hits.size < size
          return [rows, walked] if ceiling && walked >= ceiling
        end
        [rows, nil]
      end

      # Which of one posting page's passages survive the catalog filters,
      # appended in corpus order (the collect_verified shape, with the
      # filters themselves as the verification), each marked seen.
      def collect_scan_survivors(hits, filters, into:, limit:, seen:)
        return if hits.empty?

        ordered_ids = document_first(hits.map { |row| row.fetch(:passage_id) }, filters)
        return if ordered_ids.empty?

        # The page's head first (INNER_LIMIT_FACTOR rows a row wanted), the
        # rest only when the head leaves the page short: a walk page holds
        # SCAN_MODE_PAGE postings, and reading every one's catalogue row
        # (text included) for a page of twenty cost 0.19 s on the live
        # library where the head cost a few ms.
        head = [(limit - into.size) * INNER_LIMIT_FACTOR, 1].max
        [ordered_ids.first(head), ordered_ids.drop(head)].each do |ids|
          break if into.size >= limit || ids.empty?

          rows = catalog_rows(ids, **filters).to_h { |row| [row.fetch(:passage_id), row] }
          ids.each do |id|
            row = rows[id] or next
            seen[id] = true
            next unless consonant_keep?(row)

            into << row
            break if into.size >= limit
          end
        end
      end

      # The --count walk: every posting of every lane, each page counted
      # through the catalog filters (ids deduped across lanes).
      # +ceiling+: stop after that many postings read (nil = every one).
      def counted_walk(lanes, filters, scan_page:, index_match:, ceiling: nil)
        seen = {}
        read = 0
        lanes.sum do |lane|
          total = 0
          after = 0
          loop do
            break if ceiling && read >= ceiling

            page = ceiling ? [scan_page, ceiling - read].min : scan_page
            hits = lane_posting_page(lane, after_rowid: after, page_size: page, index_match: index_match)
            break if hits.empty?

            read += hits.size
            ids = hits.map { |hit| hit.fetch(:passage_id) }.reject { |id| seen[id] }
            ids.each { |id| seen[id] = true } if lanes.size > 1
            total += catalog_count(ids, filters) unless ids.empty?
            after = hits.last.fetch(:scan_rowid)
            break if hits.size < page
          end
          total
        end
      end

      def catalog_count(passage_ids, filters)
        passage_ids = document_first(passage_ids, filters)
        return 0 if passage_ids.empty?

        id_probe(passage_ids, **filters).count
      end

      # == Document first (the walk and the count)
      #
      # The full probe (#id_probe) evaluates the document-grain filters —
      # the date window, place, script, radius, kind and document facets,
      # the lect target — once per PASSAGE, as correlated subqueries, and
      # reads every candidate's wide row: measured live, 10,000 papyrus
      # postings under a place and a century cost about 1 s warm, of which
      # reading their (id, document) pairs is 0.05 s. So under such a
      # filter a page of +passage_ids+ is first narrowed to the passages
      # whose DOCUMENT passes: each candidate's document read from the
      # passage-id index (migration 070; the table where an older catalog
      # lacks it), each distinct document tested once through
      # CatalogJoin#visible_documents — which only ever drops documents the
      # full filter drops too — and the survivors keep their order. The
      # full probe then runs over the survivors alone, so every answer is
      # the one it was. Pages below DOCUMENT_FIRST_MIN ids, and filters
      # with no document-grain part, go straight to the probe.
      def document_first(passage_ids, filters)
        return passage_ids if passage_ids.size < DOCUMENT_FIRST_MIN
        return passage_ids if DOCUMENT_GRAIN_FILTERS.none? { |key| present_filter?(filters[key]) }

        documents = passage_documents(passage_ids)
        passing = Set.new
        documents.values.uniq.each_slice(DOCUMENT_FIRST_SLICE) do |slice|
          passing.merge(visible_documents(**filters).where(Sequel[:documents][:id] => slice)
                                                   .select_map(Sequel[:documents][:id]))
        end
        passage_ids.select { |id| (document = documents[id]) && passing.include?(document) }
      end

      def present_filter?(value)
        value.respond_to?(:empty?) ? !value.empty? : !value.nil?
      end

      # { passage id => document id } — from the passage-id index when the
      # catalog carries it, so no wide row is read.
      def passage_documents(passage_ids)
        source = if passage_document_index?
                   @catalog.from(Sequel.lit("passages INDEXED BY #{PASSAGE_DOCUMENT_INDEX}"))
                 else
                   @catalog[:passages]
                 end
        source.where(id: passage_ids).select_hash(:id, :document_id)
      end

      def passage_document_index?
        return @passage_document_index unless @passage_document_index.nil?

        @passage_document_index = @catalog.indexes(:passages).key?(PASSAGE_DOCUMENT_INDEX)
      end

      # Every catalog read of text search (the window, the filtered walk,
      # the count, --scan, --exact/--word) probes ids the full-text match
      # already chose. A catalog-side --lang (an index without the
      # language column) must not choose that probe's plan: under the live
      # language-index statistics `language IN (…)` looked cheaper than
      # the primary key. The conjunct stays, unindexable
      # (CatalogJoin#probed_language); #browse, which has no ids, keeps
      # the plain one.
      def id_probe(passage_ids, lang: nil, **filters)
        dataset = visible_passages(lang: nil, **filters).where(Sequel[:passages][:id] => passage_ids)
        lang ? dataset.where(probed_language(lang)) : dataset
      end

      def catalog_rows(passage_ids, **filters)
        id_probe(passage_ids, **filters).select(*catalog_columns).all
      end

      # One FTS count over the MATCH (+index_match+ composed) — the
      # filter-free --count, with the literal-fallback symmetry.
      def fts_count(variants, index_match, cap: nil)
        count_match(match_expression(variants), index_match, cap: cap)
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        count_match(match_expression(variants.map { |variant| literal_expression(variant) }), index_match, cap: cap)
      end

      # The filter-free count (#count): the one FTS count, less the copies
      # the visible set leaves out (COPY_CHECK_CEILING). A priced count
      # (+cap+) and an index without the source column keep the plain
      # count.
      def copies_checked_count(variants, index_match, cap:, scan_page:)
        total = fts_count(variants, index_match, cap: cap)
        return total if cap || total.zero? || !index_source_column?

        slugs = edition_copy_sources
        return total if slugs.empty?

        scoped = [index_match, source_column_filter(slugs)].compact.join(" AND ")
        held = fts_count(variants, scoped)
        return total if held.zero?

        if held > COPY_CHECK_CEILING
          @copies_note = "#{held} of these matches lie in sources that hold more than one edition of a " \
                         "work; the list shows each citation once, so it may show fewer"
          return total
        end
        visible = counted_walk(walk_lanes(variants, nil), { license: nil }, scan_page: scan_page, index_match: scoped)
        total - held + visible
      end

      def count_match(match, index_match, cap: nil)
        match = "(#{match}) AND #{index_match}" if index_match
        dataset = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("passages_fts MATCH ?", match))
        return (cap ? dataset.limit(cap + 1) : dataset).count unless @rowid_segments

        # A rare term: its whole match list is shorter than a stretch read
        # costs, so one read kept to the stretches by an OR of rowid ranges
        # counts it (each bounded read re-parses the MATCH and seeks again).
        rare = rare_count(dataset)
        return rare if rare

        @rowid_segments.sum do |low, high|
          part = rowid_window(dataset, low - 1, high)
          (cap ? part.limit(cap + 1) : part).count
        end
      end

      # rowid (or +column+) inside one of +segments+ ([[low, high]], high
      # nil = open).
      def rowid_ranges(segments, column = "rowid")
        Sequel.|(*segments.map do |low, high|
          high ? Sequel.lit("#{column} BETWEEN ? AND ?", low, high) : Sequel.lit("#{column} >= ?", low)
        end)
      end

      # The tier count of a rare match in ONE statement: the first
      # FEW_MATCHES + 1 matches read, counted whole and inside the
      # segments; the inside count when the whole was read, else nil (a
      # common term, counted stretch by stretch).
      def rare_count(dataset)
        few = self.class::FEW_MATCHES
        head = dataset.select(Sequel.lit("rowid").as(:hit)).limit(few + 1)
        inside = Sequel.case([[rowid_ranges(@rowid_segments, "hit"), 1]], 0)
        row = @fulltext.from(Sequel.as(head, :head))
                       .select(Sequel.function(:count).*.as(:read), Sequel.function(:sum, inside).as(:inside)).first
        row[:read] <= few ? row[:inside].to_i : nil
      end

      def lane_posting_page(lane, after_rowid:, page_size:, index_match:)
        kind, payload = lane
        if kind == :cjk
          cjk_scan_hits(payload, after_rowid: after_rowid, page_size: page_size, index_match: index_match)
        else
          scan_posting_page(payload, after_rowid: after_rowid, page_size: page_size, index_match: index_match)
        end
      end

      # The CJK lane's corpus-order posting page (rowid = passages.id).
      def cjk_scan_hits(expression, after_rowid:, page_size:, index_match:)
        expression = "(#{expression}) AND #{index_match}" if index_match
        matching = @fulltext[Store::Indexer::CJK_TABLE].where(Sequel.lit("passages_cjk MATCH ?", expression))
        segment_rows(matching, after: after_rowid, limit: page_size) do |floor, high, size, ranges|
          rowid_window(ranges ? matching.where(ranges) : matching, floor, high)
            .select(Sequel.lit("rowid").as(:passage_id), Sequel.lit("rowid").as(:scan_rowid))
            .order(Sequel.lit("rowid"))
            .limit(size)
            .all
        end
      end

      def scan_posting_page(variants, after_rowid:, page_size:, index_match:)
        scan_hits(match_expression(variants), after_rowid: after_rowid, page_size: page_size,
                                              index_match: index_match)
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        literal = variants.map { |variant| literal_expression(variant) }
        scan_hits(match_expression(literal), after_rowid: after_rowid, page_size: page_size,
                                             index_match: index_match)
      end

      def scan_hits(match, after_rowid:, page_size:, index_match:)
        match = "(#{match}) AND #{index_match}" if index_match
        matching = @fulltext[Store::Indexer::TABLE].where(Sequel.lit("passages_fts MATCH ?", match))
        segment_rows(matching, after: after_rowid, limit: page_size) do |floor, high, size, ranges|
          rowid_window(ranges ? matching.where(ranges) : matching, floor, high)
            .select(Store::Indexer.fts_passage_id_expression(@fulltext),
                    Sequel.lit("rowid").as(:scan_rowid))
            .order(Sequel.lit("rowid"))
            .limit(size)
            .all
        end
      end

      # The sampled guarded window (P42-r3), with the same literal-fallback
      # symmetry as the ranked path.
      def sampled_hits_with_literal_fallback(variants, inner_limit:, index_match:)
        sampled_hits(match_expression(variants), inner_limit: inner_limit, index_match: index_match)
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        literal = variants.map { |variant| literal_expression(variant) }
        sampled_hits(match_expression(literal), inner_limit: inner_limit, index_match: index_match)
      end

      # Corpus-spread sample of a guarded term's postings — the P41-r2
      # id-probe pattern applied to the FTS posting walk. FTS5 honors rowid
      # range constraints on a MATCH without materializing the posting list,
      # so `MATCH term AND rowid >= anchor LIMIT 1` is one posting seek
      # (measured 2026-07-23: 20 draws in 7ms against the الله list, vs 11.4s
      # to bm25-rank it). Anchors are uniform over the index's rowid space,
      # so a posting is drawn with probability proportional to the gap
      # BEFORE it — the same near-uniform honesty as Random over bulk-loaded
      # shelves — and anchors past the last posting simply miss (bounded by
      # SAMPLE_ATTEMPTS). The final page presents in passage-id order: a stable
      # corpus-order READING of an unbiased corpus-wide draw.
      def sampled_hits(match, inner_limit:, index_match:)
        match = "(#{match}) AND #{index_match}" if index_match
        draws = inner_limit * SAMPLE_ATTEMPTS
        # Under an index-side filter the matches may be few: when no more
        # than the draws would cost, they are read in one pass and the
        # sample is drawn from them whole — each draw is a seek through the
        # filter's long posting lists (1,200 seeks were 8.5 s for "wrath"
        # in perseus-greek's English, 809 matches, 2026-12-27).
        if index_match
          pool = filtered_pool(match, draws)
          return pool.sample(inner_limit, random: @rng) if pool.size <= draws
        end
        low, high = sample_bounds(match, index_match)
        return [] unless high

        seen = {}
        draws.times do
          break if seen.size >= inner_limit

          row = @fulltext[Store::Indexer::TABLE]
                .where(Sequel.lit("passages_fts MATCH ?", match))
                .where(Sequel.lit("rowid >= ?", @rng.rand(low..high)))
                .select(Store::Indexer.fts_passage_id_expression(@fulltext))
                .order(Sequel.lit("rowid")).limit(1).first
          seen[row[:passage_id]] ||= row if row
        end
        # DRAW order, not id order: the page assembly takes the first +limit+
        # survivors of the catalog filters, and only an order-free draw keeps
        # that cut unbiased — sorting here would hand the page the lowest-id
        # fraction of the sample, the head-bias this sampler exists to kill.
        # The caller sorts the FINAL page for presentation.
        seen.values
      end

      # Up to +cap+ + 1 of the filtered match's postings in rowid order (one
      # read): the whole match set when it holds no more than +cap+.
      def filtered_pool(match, cap)
        @fulltext[Store::Indexer::TABLE]
          .where(Sequel.lit("passages_fts MATCH ?", match))
          .select(Store::Indexer.fts_passage_id_expression(@fulltext))
          .order(Sequel.lit("rowid")).limit(cap + 1).all
      end

      # The rowid range the sample's anchors are drawn over. Unfiltered,
      # the whole index. Under an index-side filter (--source, --lang) the
      # matching postings can sit in one narrow stretch of the index —
      # one shelf's rows — and anchors spread over the whole of it nearly
      # all missed, leaving a page of a handful of hits; so the anchors
      # are drawn between the filtered match's first and last postings
      # (two posting seeks). [nil, nil] when nothing matches.
      def sample_bounds(match, index_match)
        table = @fulltext[Store::Indexer::TABLE]
        return [1, table.max(Sequel.lit("rowid"))] unless index_match

        matching = table.where(Sequel.lit("passages_fts MATCH ?", match))
        ["rowid", "rowid DESC"].map do |order|
          matching.order(Sequel.lit(order)).limit(1).select_map(Sequel.lit("rowid")).first
        end
      end

      # The passage ids +variants+' MATCH selects (+index_match+ composed),
      # at most +limit+, with the literal-fallback symmetry. Kept for the
      # run: the ranked window, the phrase lead and the precedence rule's
      # reach ask for the same ids, and a read that held fewer than its
      # limit (or at least the limit asked) answers again without a read.
      def match_ids(variants, index_match, limit:)
        key = [variants, index_match]
        ids, read_limit = (@match_ids_read ||= {})[key]
        return ids.first(limit) if ids && (ids.size < read_limit || limit <= read_limit)

        ids = read_match_ids(variants, index_match, limit)
        @match_ids_read[key] = [ids, limit]
        ids
      end

      def read_match_ids(variants, index_match, limit)
        fts_ids(match_expression(variants), index_match, limit)
      rescue Sequel::DatabaseError => e
        raise unless e.message.match?(/fts5|unterminated string|no such column/)

        fts_ids(match_expression(variants.map { |variant| literal_expression(variant) }), index_match, limit)
      end

      def fts_ids(match, index_match, limit)
        match = "(#{match}) AND #{index_match}" if index_match
        @fulltext[Store::Indexer::TABLE]
          .where(Sequel.lit("passages_fts MATCH ?", match))
          .select(Store::Indexer.fts_passage_id_expression(@fulltext))
          .limit(limit)
          .map { |row| row.fetch(:passage_id) }
      end

      # Every whitespace token as a quoted FTS5 phrase (implicit AND), internal
      # double quotes doubled per the FTS5 string rules.
      def literal_expression(text)
        text.split.map { |token| %("#{token.gsub('"', '""')}") }.join(" ")
      end

      # One variant passes through untouched (preserving the user's own FTS
      # syntax exactly as before); multiple variants are each parenthesized
      # and ORed, so whatever expression the user typed stays intact inside
      # each variant.
      def match_expression(variants)
        return variants.first if variants.one?

        variants.map { |variant| "(#{variant})" }.join(" OR ")
      end

      # FTS5 MATCH. The user's text reaches SQL only as a bound parameter in the
      # MATCH fragment (the one raw-SQL exception, per the Indexer class note);
      # bm25() is an FTS auxiliary function with no Sequel dataset API, so it
      # rides along as a literal fragment with no user input. Only passage_ids
      # are pulled — the snippet is rebuilt from stored text (StoredSnippet),
      # never from the folded index column. +offset+ pages the candidate scan
      # for --exact (bm25 order is stable, so OFFSET paging is deterministic).
      # +ranked: false+ (the P42-2 guard) keeps the identical MATCH but orders
      # by rowid — the index's insertion order, which the Indexer streams in
      # catalog (document/sequence) order — so no bm25 is computed at all.
      # +index_match+ (P42-3 `language :`, P81-3 `source :`) is the pre-built
      # index-side filter conjunct (or nil); AND-composed around the whole
      # user expression — the user's own syntax stays intact inside its
      # parentheses, on the literal-fallback retry too.
      def fts_hits(match, inner_limit:, offset: 0, urn: nil, ranked: true, index_match: nil)
        if ranked && urn.nil? && index_match.nil? && rowid_is_passage_id? &&
           (ids = bm25_replay.ranked_ids(match, limit: inner_limit, offset: offset))
          return ids.map { |id| { passage_id: id } }
        end

        match = "(#{match}) AND #{index_match}" if index_match
        dataset = @fulltext[Store::Indexer::TABLE]
                  .where(Sequel.lit("passages_fts MATCH ?", match))
        dataset = fts_urn_scope(dataset, urn) if urn
        dataset
          .select(Store::Indexer.fts_passage_id_expression(@fulltext))
          .order(ranked ? Sequel.lit(RANK_SQL) : :rowid)
          .limit(inner_limit)
          .offset(offset)
          .all
      end

      # The index's bm25 order computed here for a query of common words
      # and few matches (Query::Bm25Replay — the same order; nil leaves the
      # rank to the index). One per searcher, sharing its word counts.
      def bm25_replay
        @bm25_replay ||= Bm25Replay.new(catalog: @catalog, fulltext: @fulltext, term_frequency: @term_frequency)
      end

      # -- the CJK bigram lane (P93-3) ------------------------------
      # A ranked pure-CJK query consults the bigram lane FIRST: its hits
      # are true substring matches over the cjk-flagged sources — the
      # thing unicode61's one-token-per-run treatment can never answer.
      # The main lane then contributes what it alone can see (whole-run
      # matches in out-of-scope sources; within scope its matches are a
      # subset of the lane's). The guard-sampled path stays main-lane: a
      # term common enough to trip the guard serves in corpus order as
      # before, and character-frequency questions belong to `nabu char`.
      # --exact/--word keep their glyph-literal main-lane semantics.

      # The lane's MATCH expression for +variants+, or nil when the query
      # leaves the lane (mixed/Latin — CjkBigrams declines) or the
      # fulltext file predates it (degrade, never error).
      def cjk_lane_expression(variants)
        expression = Store::CjkBigrams.search_expression(variants)
        return nil unless expression
        return nil unless @fulltext.table_exists?(Store::Indexer::CJK_TABLE)

        expression
      rescue Sequel::DatabaseError
        nil
      end

      # Lane hits first (bm25 within the lane), then the main lane's
      # remainder, deduped by passage id, capped at the inner window.
      def cjk_merged_hits(expression, variants, inner_limit:, urn:, index_match:)
        lane = cjk_hits(expression, inner_limit: inner_limit, urn: urn, index_match: index_match)
        seen = lane.to_h { |row| [row.fetch(:passage_id), true] }
        main = fts_hits_with_literal_fallback(variants, inner_limit: inner_limit, urn: urn,
                                                        ranked: true, index_match: index_match)
        (lane + main.reject { |row| seen[row.fetch(:passage_id)] }).first(inner_limit)
      end

      # The lane query: contentless, so rowid (= passages.id) is the hit,
      # aliased so the page assembly downstream stays lane-agnostic. The
      # language/source sentinel conjuncts compose exactly as on the main
      # table (the lane carries the same columns).
      def cjk_hits(expression, inner_limit:, urn:, index_match:)
        expression = "(#{expression}) AND #{index_match}" if index_match
        dataset = @fulltext[Store::Indexer::CJK_TABLE]
                  .where(Sequel.lit("passages_cjk MATCH ?", expression))
        if urn
          dataset = dataset.where(Sequel.lit("rowid") => @catalog[:passages].where(urn: urn)
                                                                            .select_map(:id))
        end
        dataset.select(Sequel.lit("rowid").as(:passage_id))
               .order(Sequel.lit("bm25(passages_cjk)"))
               .limit(inner_limit)
               .all
      end

      # The withdrawn set's row stream (run_withdrawn): the OR of the two
      # withdrawal grains, with the document's reason columns riding along.
      def withdrawn_rows
        @catalog[:passages]
          .join(:documents, id: Sequel[:passages][:document_id])
          .where(Sequel.|({ Sequel[:passages][:withdrawn] => true },
                          { Sequel[:documents][:withdrawn] => true }))
          .select(
            Sequel[:passages][:urn], Sequel[:passages][:language],
            Sequel[:passages][:text], Sequel[:passages][:text_search].as(:text_normalized),
            Sequel[:passages][:withdrawn].as(:passage_withdrawn),
            Sequel[:documents][:title], Sequel[:documents][:withdrawn_reason],
            Sequel[:documents][:withdrawn_at]
          )
          .order(Sequel[:passages][:id])
      end

      def withdrawn_result(row, terms)
        reason = row[:passage_withdrawn] ? Store::Loader::REVISION_PRUNED : row[:withdrawn_reason]
        WithdrawnResult.new(
          urn: row[:urn], language: row[:language],
          snippet: StoredSnippet.build(text: row[:text], language: row[:language], terms: terms),
          document_title: row[:title], reason: reason, withdrawn_at: row[:withdrawn_at]
        )
      end

      # The --urn scope against the index (P93-1): the contentless shape
      # stores no urn column, so the urn(s) resolve to catalog passage ids
      # and scope by rowid; a legacy contentful file keeps its stored-column
      # equality. Either way the semantics stay exact-urn.
      def fts_urn_scope(dataset, urn)
        if Store::Indexer.fts_contentless?(@fulltext)
          dataset.where(Sequel.lit("rowid") => @catalog[:passages].where(urn: urn).select_map(:id))
        else
          dataset.where(urn: urn)
        end
      end

      # A hit's snippet is a window of its STORED text (StoredSnippet), never the
      # folded index form. The query's tokens locate the match — its whitespace
      # tokens for --exact (matching exact_glyph_match?), else the FTS terms with
      # phrase quotes dropped and a trailing prefix-* stripped.
      # The value whose folded form the row's text actually carries (first
      # in OSL order) — the honest snippet bracket for #run_sign; falls
      # back to the first value when the match crossed a fold variant no
      # substring probe reproduces.
      def matched_value(row, values)
        language = row.fetch(:language)
        text = Nabu::Normalize.search_form(row.fetch(:text), language: language)
        values.find do |value|
          text.include?(Nabu::Normalize.search_form(value.to_s, language: language))
        end || values.first
      end

      def build_result(row, query, exact:, word:, snippet: true)
        shown = (stored_snippet(row, query, exact: exact, word: word) if snippet)
        Result.new(
          urn: row.fetch(:urn),
          language: row.fetch(:language),
          text: row.fetch(:text),
          snippet: shown,
          document_title: row.fetch(:document_title),
          license_class: row.fetch(:license_class),
          credit: row.fetch(:credit),
          elsewhere: SnippetElsewhere.words(snippet: shown, query: query, language: row.fetch(:language))
        )
      end

      def stored_snippet(row, query, exact:, word:)
        terms, ranked = snippet_locators(query, exact: exact)
        Nabu::Query::StoredSnippet.build(text: row.fetch(:text), language: row.fetch(:language),
                                         terms: terms, exact: exact, word: word,
                                         preferred: exact ? [] : phrase_terms(query), rarest_first: ranked)
      end

      # The snippet's locators for +query+ — [terms, ranked]: its words (a
      # trailing prefix-* kept, so the mark runs to the word's end), rarest
      # first by the index's own document frequencies when it has two or
      # more, so the window opens at the rarest word and not at the
      # earliest ("of" before "wrath"). Once per query: a handful of
      # bounded reads — counted up to the rank guard's threshold, past
      # which words are equally common and keep the query's order (the
      # vocabulary's whole counts of "in" and "the" took 4.2 s of a 5 s
      # search on the live index). Unranked (query order) when the
      # vocabulary cannot be read.
      def snippet_locators(query, exact:)
        (@snippet_locators ||= {})[[query, exact]] ||= begin
          terms = exact ? query.to_s.split : query.to_s.tr('"', " ").split.reject { |token| token.delete("*").empty? }
          frequencies = terms.size > 1 && @term_frequency.respond_to?(:document_frequencies) &&
                        @term_frequency.document_frequencies(terms.map { |term| locator_form(term) }.uniq,
                                                             cap: UBIQUITY_THRESHOLD)
          if frequencies
            [terms.each_with_index.sort_by { |term, i| [frequencies.fetch(locator_form(term), 0), i] }.map(&:first),
             true]
          else
            [terms, false]
          end
        end
      end

      def locator_form(term) = Nabu::Normalize.search_form(term.sub(/\*+\z/, ""), language: nil)

      # -- the Tibetan word-grain post-filter (P54-4) -------------------------
      # WHERE it hooks: the assembled page, after the folded/verified paths
      # and the catalog join, right before Results are built — one seam for
      # both paths, and the ONLY rows ever segmented are the page's own
      # (≤ limit, strictly inside the packet's window bound; the corpus is
      # never touched). A filtered page may therefore come back short of
      # +limit+ — the contract: filtered-out hits are simply absent.
      #
      # HOW a span is located: the same mechanism StoredSnippet uses to
      # bracket a match — fold the stored text with a char-index map
      # (Normalize.fold_with_map; for xct/bod/otb that is the EWTS transcode
      # the index itself was built from), find every occurrence of the
      # query's own search form (search_form under the hit's language — the
      # exact fold the FTS MATCH matched on), and map each span back onto
      # stored glyphs. NOT a raw-substring hunt: the fold is what actually
      # matched, and the map is exact. A hit survives when ANY occurrence
      # aligns; a hit whose tokens only matched scattered (non-adjacent AND
      # terms) has no contiguous span at all and is dropped — word-grain
      # implies the query stands somewhere as a contiguous, word-aligned run.
      def word_grain_page(page, query)
        return degrade_words(WORDS_SCRIPT_NOTE, page) unless query.to_s.match?(TIBETAN_SCRIPT)

        seam = tibetan_words
        return degrade_words(WORDS_MODULE_NOTE, page) unless seam

        @word_grain = true
        page.select { |row| word_grain_hit?(row, query, seam) }
      end

      def degrade_words(note, page)
        @words_note = note
        page
      end

      # Feature-detect + memoize the seam (the define.rb :auto contract):
      # loaded from canonical/nabu-data on first use, nil when not synced.
      def tibetan_words
        return @tibetan_words unless @tibetan_words == :auto

        @tibetan_words = Nabu::TibetanWords.load_default
      end

      # -- P57-4: --lect, the resolution-level filter --------------------------

      # Does the query stand word-aligned somewhere in this hit's stored
      # text? Boundaries are segmented lazily (only when a contiguous folded
      # occurrence exists — for a real hit it almost always does) and once
      # per row.
      def word_grain_hit?(row, query, seam)
        language = row.fetch(:language)
        display = StoredSnippet.normalized_display(row.fetch(:text),
                                                   exempt: Nabu::Normalize.nfc_exempt?(language))
        needle = Nabu::Normalize.search_form(query.to_s, language: language)
        return false if needle.empty?

        folded, map = FoldMap.fold_with_map(display, language: language)
        chars = display.chars
        boundaries = nil
        StoredSnippet.occurrences(folded, needle).each do |index|
          boundaries ||= word_boundaries(seam, display)
          start = map[index]
          finish = StoredSnippet.extend_over_marks(chars, map[index + needle.length - 1] + 1)
          return true if word_grain_aligned?(chars, boundaries, start, finish)
        end
        false
      end

      # The boundary set of a text: every token start and every token end
      # (tokens are exact substrings at their offsets, trailing tsheg kept —
      # the TibetanWords contract).
      def word_boundaries(seam, display)
        seam.segment(display).each_with_object({}) do |token, set|
          set[token.offset] = true
          set[token.offset + token.form.length] = true
        end
      end

      # A span aligns when its start IS a boundary and its end is a boundary
      # — directly, or after skipping a tsheg run: tokens keep their trailing
      # tsheg, so a query that (normally) omits the word's final tsheg ends
      # one tsheg short of the boundary and must still count as the word.
      def word_grain_aligned?(chars, boundaries, start, finish)
        return false unless boundaries[start]

        finish += 1 while !boundaries[finish] && chars[finish]&.match?(Nabu::TibetanSegmenter::TSHEG)
        boundaries[finish] || false
      end

      # The query's locatable terms for a folded snippet: drop FTS phrase quotes,
      # split on whitespace, strip a trailing prefix-* from each token (the KWIC
      # precedent — the terms are folded per-hit inside StoredSnippet).
      def snippet_terms(query)
        query.to_s.tr('"', " ").split(/\s+/).filter_map do |token|
          stem = token.sub(/\*\z/, "")
          stem.empty? ? nil : stem
        end
      end

      # The query's quoted phrases, each whole — located before the loose
      # words in a snippet. Split into its words, the earliest word won, and
      # a one-letter word was found inside another word ("T[a]thāgata" for
      # "conjured up a miraculous city").
      def phrase_terms(query)
        query.to_s.scan(/"([^"]+)"/).flatten.map { |phrase| phrase.strip.sub(/\*\z/, "") }.reject(&:empty?)
      end
    end
  end
end

# Every public reader method folds as the store it reads was built
# (Store::FoldVersion: the old rules on a library the rebuild has not
# rewritten yet). Prepended last, over the finished class.
Nabu::Query::Search.prepend(Nabu::Store::FoldVersion.scope(:@fulltext))
