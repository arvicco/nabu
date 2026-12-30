# frozen_string_literal: true

require "json"
require_relative "../normalize"
require_relative "../display"
require_relative "date_basis"
require_relative "line_century"
require_relative "search"
require_relative "lemma_search"
require_relative "license_mix"
require_relative "lect_filter"

module Nabu
  module Query
    # KWIC concordance (P8-3): a FORMATTER over Search and LemmaSearch, not a
    # new query path. One row per hit — left context, the matched keyword, and
    # right context — with the keyword located in the PRISTINE passage text so
    # the concordance reads like the edition, accents and all.
    #
    # == Locating the keyword (the honest hard part)
    #
    # An FTS hit carries the folded snippet (accents stripped); a lemma hit
    # carries surface forms. For KWIC we want the keyword's position in the
    # DISPLAY string. We fold the pristine passage text with the SAME
    # per-language rule the index used (Normalize.fold_with_map), find the
    # folded query/surface term in that folded string, and map the match index
    # back to the pristine text through the char-index map. The P6-4 folds are
    # not length-preserving (mark-stripping changes lengths), so the map — not
    # a naive index — is what makes ῆ line up under η. This is option (a) from
    # the packet: pristine display, a small reusable map helper, over option
    # (b) (show the folded line), because a concordance is for reading real
    # usage. Folding the query with the hit's own language means the term
    # always appears in the folded text exactly where it matched.
    #
    # The mapped fold costs about 5 µs a character, and a passage can be a
    # whole speech or document (measured 2026-12-23: μῆνιν's 1,231 Greek
    # passages hold 10.3M characters, the longest 1.26M; folded whole they
    # averaged 60 ms each, and character indexing into a long UTF-8 string
    # made the old whole-passage locate quadratic — a minute on the
    # longest). So: (1) the fold is memoized per character (#fold_map —
    # Normalize's own per-character fold, asked once per distinct
    # character; a neutralized language keeps the full call); (2) a long
    # passage is read in byte windows of LOCATE_WINDOW cut at whitespace,
    # folded in order until one holds the best match; (3) only a stretch
    # around that window — the context's reach either side — is flattened
    # and folded with the map. The windows overlap by more than any term's
    # length, so a match across a cut is never lost, and the first window
    # that answers holds the earliest occurrence.
    #
    # == What the keyword is
    #
    # Lemma mode: the passage's attested surface form (the inflected word,
    # never the dictionary form), as the line writes it — a token resolved
    # past editorial marks (λέγει on a line reading λέγ(ει)) is found with
    # the marks set aside and shown with them (#locate_through_marks).
    # Text mode: a "quoted phrase" whole; three
    # unquoted words that stand together in the line, all three (the index
    # matched them as an AND, but a reader asking for "in principio erat"
    # wants the phrase where it stands); otherwise the earliest single word.
    # A term counts only as a whole word (a prefix* term need only start
    # one) — the index matches tokens; only when no term occurs as a word
    # (unsegmented Han text) does the earliest bare substring stand in.
    #
    # == Occurrence policy
    #
    # FIRST occurrence per passage — one row per hit. Classic concordances emit
    # one row per occurrence; first-only keeps the row count equal to the
    # matching-passage count, so the total, the limit and the MCP bounded
    # contract stay simple and honest. A passage with the keyword twice shows
    # its earliest hit; documented.
    #
    # == The pool, the total, the order (Page)
    #
    # A page reads the matches in CORPUS order (text: Search#run_scan, the
    # posting walk, no rank and no sample; lemma: LemmaSearch's passage
    # order) up to +pool+ (POOL_CEILING) of them, and works over that pool:
    # the total, the sort, the sample and the export. When the pool holds
    # every match the total is exact. When it does not, the total is still
    # exact where a priced count answers it: a text query under --lang/
    # --source/--axis alone (Search#count's one index count), and under a
    # licence or with classes held out too (#text_total: the licence read
    # per source off the source stats, only the matches in sources of mixed
    # licence judged, TEXT_COUNT_CEILING of them at most); a lemma under
    # any filter it takes (LemmaSearch#bounded_count — with none but
    # --lang, the distinct attesting passages off the postings index;
    # under filters answered at document grain, the attestations in the
    # documents that pass; otherwise the candidates judged through the
    # catalog when they number COUNT_CEILING or fewer; classes held out
    # are counted apart and taken off). Otherwise it is a FLOOR (the
    # matches read) and Page#bounded
    # says so — a reader is never shown a bounded count as a total. A walk
    # the posting ceiling (WALK_CEILING) cut is reported in Page#notes.
    #
    # Order: corpus order by urn (citation order inside a document) unless
    # +sort+ names a position: left1/left2 (the first/second word before
    # the keyword), right1/right2 (after it), date (the document's primary
    # date — the row `nabu show` renders — earliest first, undated last),
    # source (the source slug). Word positions compare in the folded
    # search form of the hit's language (case- and accent-blind, so Ζεύς
    # sorts with ζ), the other position, then the urn breaking ties; a line
    # with no word there sorts first.
    #
    # A sample (+sample+ N, +seed+) draws N of the pool with Ruby's seeded
    # generator over the pool in urn order — the same seed over the same
    # library gives the same lines; without a seed one is drawn and
    # returned in Page#seed so the run can be repeated.
    #
    # == Alignment
    #
    # Left context is rendered to EXACTLY +width+ display CELLS (padded or
    # ellipsis-truncated), so the keyword's left edge sits in the same column
    # on every row. Padding and clipping go through Nabu::Display.width (P35-7),
    # which counts East-Asian wide (Han/kana/hangul/fullwidth) clusters as two
    # cells — a lzh KWIC line aligns exactly where a grc one does. For narrow
    # (grc/lat/chu) text width == String#length, so their output is unchanged.
    #
    # == Filters
    #
    # Text mode honours every document filter Search#run_scan takes
    # (TEXT_FILTERS). Lemma mode takes the ones LemmaSearch#run honours
    # (LEMMA_FILTERS: the date window, date basis, place, kind and facets,
    # lect, script and radius beside source/axis/loans) — passed through,
    # so a filter means on a lemma concordance what it means on a lemma
    # search — and refuses the rest by name (the metre filters, which the
    # lemma search does not take), never dropping one silently.
    #
    # A lemma concordance sorted by date (and not sampled) whose
    # passage-order pool does not hold every match is read again in the
    # lemma's OWN date order (LemmaSearch sort: :date, #read_pool): the
    # pool is then the oldest attestations, not the first ones in passage
    # order sorted after; the rows are ordered by the primary date as on
    # every concordance. The date order is not the cheaper read — measured
    # 2026-12-23 on the live library (grc, warm): μῆνις (396 matches)
    # 0.03 s in passage order against 0.5 s dated; λέγω 0.2 s against
    # 0.5 s; λόγος under −500…−300 0.35 s against 0.23 s — so a pool that
    # holds every match keeps the passage-order read and its sort, and
    # only a cut pool pays for the dated one.
    class Concord
      # The language filter may name a stage (LanguageStage): the page
      # applies it as the lect filter, once, before either lane reads.
      include LectFilter

      # One KWIC row. +left+ and +right+ are already trimmed to the requested
      # width (left right-justified, right left-justified, ellipsis where
      # clipped); +keyword+ is the pristine matched span. license_class and
      # language ride along for the MCP contract and the CLI tag. +tier+
      # (P26-4, the P26-0 journaled decision — concord is a FORMATTER over
      # LemmaSearch, so it inherits the label): the lemma-mode hit's lemma
      # tier ("gold" | "silver"), passed through so renderers tag silver
      # rows exactly as search --lemma does; nil in text mode (an FTS hit
      # makes no annotation claim). +source+ is the source slug;
      # +date_from+/+date_to+ the bounds of the document's primary date
      # (nil when undated) — set on rows a Page returns.
      # +located+ is false when the keyword could not be found in the
      # passage as written (a fold the line cannot be mapped back
      # through): such a row carries no context — left, keyword and right
      # are empty — and is never drawn as a line (the renderers show it
      # apart and count it).
      Row = Data.define(:urn, :language, :license_class, :left, :keyword, :right, :tier, :source,
                        :date_from, :date_to, :located) do
        def initialize(tier: nil, source: nil, date_from: nil, date_to: nil, located: true, **rest) = super
      end

      # One page: the rows, the total (exact, or a floor when +bounded+),
      # how many matches the page works over (+read+, at most the pool),
      # whether they are every match (+complete+), whether the posting
      # walk's ceiling stopped the read before the pool filled (+cut+,
      # noted), the sample seed (nil without a sample), the sort, and notes.
      # +counts+ (only when asked, #tally): the matches read, by language,
      # century and source — {over:, language:, century:, source:}, each a
      # {value => passages} hash; a century is a signed index (nil =
      # undated).
      # +withheld+: the matches the classes held out (+hold_out+) left out
      # of the lines and the total — exact where the total is, else
      # counted among the matches read (0 when nothing is held out).
      # +stage+: the LanguageStage::Resolution when the language filter
      # named a stage (nil otherwise). +uncounted+: the total past the pool
      # was not counted because no index count answers it (#text_total) —
      # a floor that no other command would count quickly either.
      Page = Data.define(:rows, :total, :bounded, :read, :complete, :cut, :seed, :sort, :notes, :counts,
                         :withheld, :stage, :uncounted) do
        def initialize(counts: nil, withheld: 0, stage: nil, uncounted: false, **rest) = super
      end

      DEFAULT_WIDTH = 40
      ELLIPSIS = "…"
      # Keyword-completion stops at whitespace OR punctuation: letters, combining
      # marks (accents stay attached), and digits are word characters.
      WORD_CHAR = /[[:alpha:]\p{M}[:digit:]]/
      WORD_RUN = /[[:alpha:]\p{M}[:digit:]]+/
      # What the index's tokenizer drops around and inside a typed term
      # (#query_tiers): anything but a letter, a mark or a digit.
      TERM_EDGE_LEFT = /\A[^[:alpha:]\p{M}[:digit:]]+/
      TERM_EDGE_RIGHT = /[^[:alpha:]\p{M}[:digit:]]+\z/
      TERM_BREAK = /[^[:alpha:]\p{M}[:digit:]]+/

      # Editorial marks an edition writes INSIDE a word — an abbreviation's
      # expansion in brackets (λέγ(ει)), a supplied or restored stretch, a
      # verse or line divider (ἰσχύ|ος) — that a lemma layer's token does
      # not carry (#locate_through_marks), and the closing marks a keyword
      # takes when it holds the opening one.
      # const: a transcription convention — code, not corpus
      EDITORIAL_MARK = /[()\[\]{}⟨⟩⸢⸣|]/
      CLOSING_MARKS = { ")" => "(", "]" => "[", "}" => "{", "⟩" => "⟨", "⸣" => "⸢" }.freeze

      # The positions a page sorts by (class note, Order).
      # const: the sort vocabulary — code, not corpus
      SORTS = %w[left1 left2 right1 right2 date source].freeze
      SORT_ALIASES = { "left" => "left1", "right" => "right1" }.freeze

      # The matches one concordance reads and works over (sort, sample,
      # total, export). Sized so a full pool sorted by a context word stays
      # inside the reader budget on the live library.
      # const: engine knob — the read grain of a concordance, not a census
      POOL_CEILING = 2_000

      # The postings a text concordance walks before it stops (the default
      # search walk's own ceiling): a common term under a selective filter
      # is not walked through millions of postings for one page.
      # const: engine knob — shared with Search's completion walk
      WALK_CEILING = Search::WALK_CEILING

      # The candidate passages a lemma total past the pool may judge
      # through the catalog (LemmaSearch#bounded_count): past it the total
      # stays a floor. Sized to the three-second reader budget on the live
      # library (measured 2026-12-23: 33,469 judged in 1.46 s, 73,825 in
      # 2.2 s, 174,976 in 3.7 s).
      # const: engine knob — the reader budget's count grain
      COUNT_CEILING = 60_000

      # The matches in sources of mixed licence a text total under a
      # licence may judge through the catalog (#class_total); past it the
      # total stays a floor. Smaller than COUNT_CEILING: a text match is
      # judged by the posting walk, a passage row at a time (measured
      # 2026-12-23 on the live library: deus's 31,830 matches in nine mixed
      # sources judged in 2.3 s, over the budget beside the pool read).
      # const: engine knob — the reader budget's count grain
      TEXT_COUNT_CEILING = 15_000

      # The clause a cut walk's note ends with, and its wording once the
      # total was counted anyway (#counted_notes).
      WALK_FLOOR = ", so the total is a floor (narrow the filters or the term)"
      WALK_COUNTED = "; the lines come from those, the total counts every match"

      # Said when a total past the pool is not counted (#text_total).
      UNCOUNTED_NOTE = "the total is not counted: this term is read through the Han character index, " \
                       "whose exact count checks every passage holding it one by one (millions for a " \
                       "common character); the total shown is the matches read, a floor"

      # Bytes per locate window on a long passage (class note).
      # const: engine knob — the mapped fold's read grain
      LOCATE_WINDOW = 800
      WHITESPACE_BYTE = /[ \t\n\r\f\v]/n

      # Characters read either side of the keyword for the sort words (and
      # bytes a long passage's stretch reaches past its context, below).
      # const: engine knob — two words' reach
      CONTEXT_REACH = 200

      # The characters a context is cut to before its cells are measured
      # (#fits?, #take_last_cells): a cell holds at most this many (a
      # letter with stacked marks).
      # const: a script bound — code, not corpus
      CHARS_PER_CELL = 4

      # The bytes a long passage's stretch reaches per cell of context
      # either side of its window (region_display): a cell is at most a
      # wide character's three bytes or a letter with a mark or two, and a
      # stretch cut short is marked with an ellipsis whatever it holds.
      # const: a UTF-8 bound — code, not corpus
      BYTES_PER_CELL = 8

      # A seed drawn when a sample names none is below this (short enough
      # to retype).
      # const: a seed's range — code, not corpus
      SEED_RANGE = 1_000_000

      # The document filters each mode takes (class note, Filters).
      TEXT_FILTERS = %i[source sources from to place facets lect script date_basis within loans meter
                        meter_pattern].freeze
      LEMMA_FILTERS = %i[source sources loans from to place facets lect script within date_basis].freeze
      # The filters Search#count answers with one index count (the index
      # carries a language and a source column).
      INDEX_FILTERS = %i[source sources].freeze

      # The canonical sort name for +sort+ (nil = corpus order); an unknown
      # one raises naming the choices.
      def self.sort_name(sort)
        return nil if sort.nil? || sort.to_s.strip.empty?

        name = sort.to_s.strip.downcase
        name = SORT_ALIASES.fetch(name, name)
        return name if SORTS.include?(name)

        raise Nabu::Error, "unknown sort #{sort.to_s.inspect} (choose from #{SORTS.join(', ')}; " \
                           "left and right mean left1 and right1)"
      end

      # Refuse the filters the lemma path does not honour, named.
      def self.refuse_lemma_filters!(filters)
        extra = active(filters).keys - LEMMA_FILTERS
        return if extra.empty?

        names = extra.map { |key| filter_name(key) }
        raise Nabu::Error, "a lemma concordance does not yet compose with #{names.join(', ')} — " \
                           "it takes #{LEMMA_FILTERS.map { |key| filter_name(key) }.join(', ')}, " \
                           "lang and license; a text query takes them all"
      end

      # A filter key as the reader types it (sources is --axis; facets
      # carry --kind and --facet).
      def self.filter_name(key)
        { sources: "axis", facets: "kind/facet" }.fetch(key) { key.to_s.tr("_", "-") }
      end

      def self.active(filters)
        (filters || {}).reject { |_key, value| value.nil? || (value.respond_to?(:empty?) && value.empty?) }
      end

      # +lects+/+places+ are Search's --lect and --place resolution seams.
      def initialize(catalog:, fulltext:, lects: :auto, places: nil)
        @catalog = catalog
        @fulltext = fulltext
        @lects = lects
        @search = Search.new(catalog: catalog, fulltext: fulltext, lects: lects, places: places)
        @lemma_search = LemmaSearch.new(catalog: catalog, fulltext: fulltext, lects: lects, places: places)
        @license_mix = LicenseMix.new(catalog: catalog)
      end

      # The index tier the concordance reads (Query::TierScope::Scope,
      # bounded): handed to the text and lemma searches it reads through,
      # so its lines and its exact total are the tier's.
      def tier_scope=(scope)
        @search.tier_scope = scope
        @lemma_search.tier_scope = scope
      end

      def tier_scope = @search.tier_scope

      # nil, or the line the last page leaves when its tier could not be
      # bounded and it read the whole library.
      def tier_note = @search.tier_note || @lemma_search.tier_note

      # Concord +query+ (or +lemma+) and return the first +limit+ Rows in
      # corpus (urn) order — Page#rows of the default page.
      def run(query = nil, lemma: nil, lang: nil, license: nil, limit: 20, width: DEFAULT_WIDTH)
        page(query, lemma: lemma, lang: lang, license: license, limit: limit, width: width).rows
      end

      # The page (class note). +filters+: the document filters (TEXT_FILTERS
      # / LEMMA_FILTERS keys). +sort+: a SORTS name or alias. +sample+: draw
      # that many lines (the limit then does not apply). +all+: every line
      # of the pool (an export). +hold_out+: license classes left out of the
      # lines AND the total (the MCP default). +pool+: the read ceiling;
      # +walk_ceiling+: the posting walk's (WALK_CEILING); +count_ceiling+:
      # the candidates a lemma total may judge (COUNT_CEILING). +counts+:
      # tally the matches read (Page#counts).
      def page(query = nil, lemma: nil, lang: nil, license: nil, limit: 20, width: DEFAULT_WIDTH, filters: {},
               sort: nil, sample: nil, seed: nil, all: false, hold_out: [], pool: POOL_CEILING,
               walk_ceiling: WALK_CEILING, count_ceiling: COUNT_CEILING, counts: false, fold: false)
        sort = self.class.sort_name(sort)
        filters = self.class.active(filters)
        @language_stage = nil
        @uncounted = false
        @fold = fold
        notes = []
        unless lemma
          reading = Search.script_reading(query, lang: lang, source: filters[:source], sources: filters[:sources])
          query = reading.query
          lang = reading.lang
          notes << reading.note if reading.note
        end
        lang, lect = stage_language(lang, filters[:lect])
        filters = filters.merge(lect: lect) if lect
        self.class.refuse_lemma_filters!(filters) if lemma
        read, tiers_for, cut = read_pool(query, lemma, lang: lang, license: license, filters: filters, pool: pool,
                                                       walk_ceiling: walk_ceiling, notes: notes,
                                                       dated: lemma && sort == "date" && sample.nil?)
        kept = read.reject { |hit| hold_out.include?(hit.license_class) }
        complete = read.size <= pool && !cut
        total, bounded = if complete
                           [kept.size, false]
                         else
                           outer_total(query, lemma, lang: lang, license: license, filters: filters,
                                                     hold_out: hold_out, floor: kept.size, ceiling: count_ceiling)
                         end
        hits = kept.first(pool).sort_by(&:urn)
        seed ||= (::Random.new_seed % SEED_RANGE) if sample
        hits = hits.sample(sample, random: ::Random.new(seed)).sort_by(&:urn) if sample
        rows = ordered_rows(hits, tiers_for, sort: sort, width: width, take: all || sample ? nil : limit)
        notes = counted_notes(notes) if cut && !bounded
        notes << UNCOUNTED_NOTE if @uncounted
        withheld = withheld_count(query, lemma, read: read, kept: kept, complete: complete, total: total,
                                                bounded: bounded, hold_out: hold_out, lang: lang, license: license,
                                                filters: filters, ceiling: count_ceiling)
        Page.new(rows: rows, total: total, bounded: bounded, read: kept.first(pool).size, complete: complete,
                 cut: cut, seed: seed, sort: sort, notes: notes, counts: (tally(kept.first(pool)) if counts),
                 withheld: withheld, stage: @language_stage, uncounted: @uncounted)
      end

      # One line cut around the +occurrence+-th written match of +terms+
      # (0 = the first), for a lane that knows WHICH token it shows (the
      # sense lane, Query::SenseConcord: a word written twice in two senses
      # shows the token citing the sense asked for). Whole-word matches are
      # counted first, bare substrings when the whole words run short (a
      # form written inside a compound); when even those run short, the
      # first one found stands in. A form the line does not show as written
      # gives an unlocated row (no context), as on every concordance.
      def token_line(hit, terms, occurrence: 0, width: DEFAULT_WIDTH)
        display = flatten(hit.text)
        needles = needle_tiers([terms], hit.language).first || []
        folded, map = fold_map(display, hit.language)
        index, length = nth_match(folded, needles, occurrence)
        unless index
          return Row.new(urn: hit.urn, language: hit.language, license_class: hit.license_class, left: "",
                         keyword: "", right: "", located: false)
        end

        span = [map[index], extend_to_word_end(display, map[index + length - 1] + 1)]
        left, keyword, right = split_on_span(display, span)
        Row.new(urn: hit.urn, language: hit.language, license_class: hit.license_class,
                left: trim_left(left, width), keyword: keyword, right: trim_right(right, width))
      end

      private

      # [index, length] of the +occurrence+-th match (token_line's order).
      def nth_match(folded, needles, occurrence)
        %i[word bare].each do |mode|
          found = all_matches(folded, needles, mode)
          return found[occurrence] if found.size > occurrence
        end
        all_matches(folded, needles, :bare).first
      end

      # Every [index, length] of +needles+ in +folded+, in order (the
      # longest at one index); :word keeps whole words only.
      def all_matches(folded, needles, mode)
        found = needles.flat_map do |needle, prefix|
          hits = []
          offset = 0
          while (index = folded.index(needle, offset))
            hits << [index, needle.length] if mode == :bare || whole_word?(folded, index, needle.length, prefix)
            offset = index + 1
          end
          hits
        end
        found.sort_by { |index, length| [index, -length] }.uniq(&:first)
      end

      def whole_word?(folded, index, length, prefix)
        after = index + length
        starts = index.zero? || !folded[index - 1].match?(WORD_CHAR)
        starts && (prefix || after >= folded.length || !folded[after].match?(WORD_CHAR))
      end

      # The matches the held-out classes left out (Page#withheld): every
      # one read when the pool held them all; past the pool, the total
      # with nothing held out less the total shown when that is exact,
      # else those among the matches read.
      def withheld_count(query, lemma, read:, kept:, complete:, total:, bounded:, hold_out:, **counting)
        return 0 if hold_out.empty?

        among_read = read.size - kept.size
        return among_read if complete || bounded

        whole, whole_bounded = outer_total(query, lemma, hold_out: [], floor: read.size, **counting)
        whole_bounded ? among_read : whole - total
      end

      # The matches read, counted by language, by the century of the
      # document's primary date (Query::LineCentury.of: the
      # line's own century, or Store::CenturyPlacement::UNPLACED for a
      # document the count by century places in none; nil = undated) and
      # by source — one metadata read for the pool (#metadata).
      def tally(hits)
        meta = metadata(hits.map(&:urn))
        unplaced = Store::CenturyPlacement.unplaced_ids(@catalog)
        language = Hash.new(0)
        century = Hash.new(0)
        source = Hash.new(0)
        hits.each do |hit|
          slug, from, to, document_id = meta[hit.urn]
          language[hit.language] += 1
          century[LineCentury.of(from, to, document_id: document_id, unplaced: unplaced)] += 1
          source[slug] += 1
        end
        { over: hits.size, language: language, century: century, source: source }
      end

      # #pool_hits in corpus order; under +dated+ (a lemma concordance
      # sorted by date, unsampled) a pool that does not hold every match
      # is read again in the lemma's own date order (class note, Filters),
      # so the pool is the oldest attestations.
      def read_pool(query, lemma, pool:, notes:, dated:, **)
        read, tiers_for, cut = pool_hits(query, lemma, pool: pool, notes: notes, **)
        return [read, tiers_for, cut] unless dated && (read.size > pool || cut)

        notes.clear
        pool_hits(query, lemma, pool: pool, notes: notes, dated: true, **)
      end

      # [hits read (up to pool + 1), tiers_for, cut]. cut: a walk ceiling
      # stopped the read (noted). tiers_for.(hit) yields the
      # pristine terms to locate in that hit, in priority tiers: the query's
      # phrases then its words (text mode, shared across hits) or the hit's
      # own matched surface forms (lemma mode). +dated+: a lemma pool is
      # read in the lemma's own date order (class note, Filters).
      def pool_hits(query, lemma, lang:, license:, filters:, pool:, walk_ceiling:, notes:, dated: false)
        if lemma
          hits = @lemma_search.run(lemma, lang: lang, license: license, limit: pool + 1, walk_ceiling: walk_ceiling,
                                          sort: (:date if dated), **filters.slice(*LEMMA_FILTERS))
          hint = @lemma_search.incomplete_hint
          notes << (dated ? hint : walk_note(hint)) if hint
          notes << @lemma_search.place_note if @lemma_search.place_note
          [hits, ->(hit) { [surface_terms(hit.surface_forms)] }, !hint.nil?]
        else
          tiers = query_tiers(query)
          hits = @search.run_scan(query, lang: lang, license: license, limit: pool + 1, scan_ceiling: walk_ceiling,
                                         snippets: false, fold: @fold, **filters.slice(*TEXT_FILTERS))
          hint = @search.incomplete_hint
          notes << walk_note(hint) if hint
          notes << @search.place_note if @search.place_note
          notes << @search.consonant_note if @search.consonant_note
          [hits, ->(_hit) { tiers }, !hint.nil?]
        end
      end

      # A cut walk, in the concordance's own words (the query layer's hint
      # names search's --scan flag); a hint that names no count is kept as
      # the query layer worded it.
      def walk_note(hint)
        read = hint[/\d[\d,]*/]&.delete(",")
        return hint unless read

        read = read.reverse.scan(/\d{1,3}/).join(",").reverse
        "the walk read the term's first #{read} occurrences in corpus order and stopped — " \
          "later ones were not checked#{WALK_FLOOR}"
      end

      # A cut walk's note once the total was counted past it: the lines
      # are still the walk's, the total is not a floor.
      def counted_notes(notes)
        notes.map { |note| note.sub(WALK_FLOOR, WALK_COUNTED) }
      end

      # [total, bounded] past a cut pool: one index count where it answers
      # exactly (a lemma: #lemma_total), else the floor read.
      def outer_total(query, lemma, lang:, license:, filters:, hold_out:, floor:, ceiling:)
        if lemma
          total = lemma_total(lemma, lang: lang, license: license, filters: filters, hold_out: hold_out,
                                     ceiling: ceiling)
          total ? [total, false] : [floor, true]
        elsif (filters.keys - INDEX_FILTERS).empty? && @search.consonant_note.nil?
          # (with consonants set aside the index's count, taken under the
          # fold, is no total of these lines: the floor stands)
          total = text_total(query, lang: lang, license: license, filters: filters, hold_out: hold_out,
                                    ceiling: [ceiling, TEXT_COUNT_CEILING].min)
          total ? [total, false] : [floor, true]
        else
          [floor, true]
        end
      end

      # A text query's exact total past the pool under --lang/--source/
      # --axis and a licence (or the classes held out), or nil where it
      # would judge more than +ceiling+ passages. The full-text index has
      # no licence column, so the licence is read per source (LicenseMix):
      # the sources wholly of the class are one index count, the sources
      # wholly of other classes are none, and only the matches in sources
      # of mixed licence are judged through the catalog. The classes held
      # out are counted so and taken off (a document has one effective
      # licence).
      #
      # A term read through the Han character index (Search#index_countable?
      # false) has no such count: its exact total walks every posting
      # through the catalog (王, three million postings: past a minute on
      # the live library, 2026-12-28), so it is not taken — nil, the floor,
      # and the page says so (UNCOUNTED_NOTE).
      def text_total(query, lang:, license:, filters:, hold_out:, ceiling:)
        return 0 if license && hold_out.include?(license)

        unless @search.index_countable?(query, lang: lang)
          @uncounted = true
          return nil
        end
        return @search.count(query, lang: lang, **filters) if license.nil? && hold_out.empty?
        return nil unless Store::Indexer.fts_source_column?(@fulltext)

        scope = Array(filters[:source]) | Array(filters[:sources])
        scope = nil if scope.empty?
        return class_total(query, license, lang: lang, scope: scope, filters: filters, ceiling: ceiling) if license

        total = @search.count(query, lang: lang, **filters)
        hold_out.uniq.each do |klass|
          held = class_total(query, klass, lang: lang, scope: scope, filters: filters, ceiling: ceiling)
          return nil unless held

          total -= held
        end
        total
      end

      # The matches of effective licence +klass+ (#text_total). The pure
      # sources are counted directly or, when they outnumber the sources
      # of other classes, as the scope's count less the others' (the
      # shorter source list in the MATCH).
      def class_total(query, klass, lang:, scope:, filters:, ceiling:)
        split = @license_mix.split(klass, lang: lang, sources: scope) or return nil
        mixed = split.mixed.empty? ? 0 : @search.count(query, lang: lang, sources: split.mixed, cap: ceiling)
        return nil if mixed > ceiling

        pure = if split.pure.empty? then 0
               elsif split.pure.size <= split.zero.size + split.mixed.size
                 @search.count(query, lang: lang, sources: split.pure)
               else
                 others = split.zero.empty? ? 0 : @search.count(query, lang: lang, sources: split.zero)
                 @search.count(query, lang: lang, **filters) - others - mixed
               end
        pure + (mixed.zero? ? 0 : @search.count(query, lang: lang, license: klass, sources: split.mixed))
      end

      # A lemma's exact total past the pool (class note, The total), or nil
      # where counting would pass COUNT_CEILING candidates. The classes
      # held out are counted apart and taken off (a document has one
      # effective licence, so the classes never overlap).
      def lemma_total(lemma, lang:, license:, filters:, hold_out:, ceiling:)
        return 0 if license && hold_out.include?(license)

        count = lambda do |klass|
          @lemma_search.bounded_count(lemma, ceiling: ceiling, lang: lang, license: klass,
                                             **filters.slice(*LEMMA_FILTERS))
        end
        total = count.call(license) or return nil
        return total if license

        hold_out.uniq.each do |klass|
          held = count.call(klass) or return nil
          total -= held
        end
        total
      end

      # The page's rows in +sort+ order, the first +take+ (nil = all); the
      # rows are built (the keyword located) only for what is shown, except
      # under a word sort, which needs every pooled line's context.
      def ordered_rows(hits, tiers_for, sort:, width:, take:)
        case sort
        when nil
          shown = take ? hits.first(take) : hits
          annotate(shown.map { |hit| build_entry(hit, tiers_for.call(hit), width).first })
        when "date", "source"
          meta = metadata(hits.map(&:urn))
          sorted = hits.sort_by { |hit| meta_key(meta[hit.urn], sort, hit.urn) }
          shown = take ? sorted.first(take) : sorted
          annotate(shown.map { |hit| build_entry(hit, tiers_for.call(hit), width).first }, meta)
        else
          entries = hits.map { |hit| build_entry(hit, tiers_for.call(hit), width) }
          sorted = entries.sort_by { |row, keys| [*keys.fetch(sort), row.urn] }.map(&:first)
          annotate(take ? sorted.first(take) : sorted)
        end
      end

      def meta_key(meta, sort, urn)
        slug, from, to = meta || [nil, nil, nil]
        return [slug.to_s, urn] if sort == "source"

        date = from || to
        [date.nil? ? 1 : 0, date || 0, urn]
      end

      # +rows+ with their source slug and primary date set.
      def annotate(rows, meta = nil)
        meta ||= metadata(rows.map(&:urn))
        rows.map do |row|
          slug, from, to = meta[row.urn]
          row.with(source: slug, date_from: from, date_to: to)
        end
      end

      # {urn => [source slug, date_from, date_to, document_id]} — one catalog read per
      # slice of urns, plus the documents' primary dated rows.
      def metadata(urns)
        return {} if urns.empty?

        rows = urns.each_slice(500).flat_map do |slice|
          @catalog[:passages]
            .join(:documents, id: Sequel[:passages][:document_id])
            .join(:sources, id: Sequel[:documents][:source_id])
            .where(Sequel[:passages][:urn] => slice, Sequel[:passages][:withdrawn] => false)
            .select(Sequel[:passages][:urn], Sequel[:documents][:id].as(:document_id), Sequel[:sources][:slug])
            .all
        end
        dates = primary_dates(rows.map { |row| row[:document_id] }.uniq)
        rows.to_h do |row|
          [row[:urn], [row[:slug], *dates.fetch(row[:document_id], [nil, nil]), row[:document_id]]]
        end
      end

      # {document_id => [not_before, not_after]} of each document's PRIMARY
      # dated row (DateBasis: document grain, a bound, ranked by class, then
      # the earliest, then the row id — the row `nabu show` renders).
      def primary_dates(document_ids)
        return {} if document_ids.empty? || !@catalog.table_exists?(:document_axes)

        axes = document_ids.each_slice(500).flat_map do |slice|
          @catalog[:document_axes]
            .where(document_id: slice, passage_seq_from: nil)
            .where(Sequel.|(Sequel.~(not_before: nil), Sequel.~(not_after: nil)))
            .select(:id, :document_id, :not_before, :not_after, :date_class, :axis_source).all
        end
        axes.group_by { |row| row[:document_id] }.transform_values do |rows|
          primary = rows.min_by do |row|
            [DateBasis.rank(row), row[:not_before] || row[:not_after], row[:id]]
          end
          [primary[:not_before], primary[:not_after]]
        end
      end

      # Query → locatable term tiers: the quoted phrases (and, for several
      # unquoted words, the words as they were typed together), then the
      # single words. A trailing prefix-* stays on the token so the
      # matcher knows the term may end mid-word. These are folded per-hit.
      #
      # The terms are the ones the match used: the index's tokenizer reads
      # only letters, marks and digits, so the quotes of every kind, the
      # brackets and the punctuation a reader wraps a word in ('word',
      # «word», “word”, word.) are dropped before the locate, exactly as
      # the match dropped them. A token with punctuation INSIDE it
      # (l'homme) is looked for as typed — the line may write it so — and
      # then as its pieces, a third tier.
      def query_tiers(query)
        text = query.to_s
        tokens = text.tr('"', " ").split(/\s+/).filter_map { |token| bare_term(token) }
        words = tokens.uniq
        phrases = text.scan(/"([^"]*)"/).flatten.map do |phrase|
          phrase.split(/\s+/).filter_map { |token| bare_term(token) }.join(" ")
        end
        phrases << tokens.join(" ") if phrases.empty? && tokens.size > 1
        phrases = phrases.select { |phrase| phrase.split(/\s+/).size > 1 }
        pieces = words.flat_map { |word| term_pieces(word) } - words
        [phrases, words, pieces].reject(&:empty?)
      end

      # A typed token without the marks around it (a trailing prefix-*
      # kept); nil when nothing the index reads is left.
      def bare_term(token)
        prefix = token.match?(/\*\z/)
        core = token.sub(/\*+\z/, "").sub(TERM_EDGE_LEFT, "").sub(TERM_EDGE_RIGHT, "")
        return nil if core.empty?

        prefix ? "#{core}*" : core
      end

      # The pieces of a term with marks inside it, as the tokenizer splits
      # it (the last piece keeps a prefix-*); [] for a plain word.
      def term_pieces(term)
        prefix = term.end_with?("*")
        pieces = term.delete_suffix("*").split(TERM_BREAK).reject(&:empty?)
        return [] if pieces.size < 2

        pieces[-1] = "#{pieces[-1]}*" if prefix
        pieces
      end

      # LemmaSearch's ", "-joined pristine surface forms → the terms to locate.
      def surface_terms(surface_forms)
        surface_forms.to_s.split(", ").reject(&:empty?)
      end

      # [Row, {sort name => key}] for one hit.
      def build_entry(hit, tiers, width)
        needles = needle_tiers(tiers, hit.language)
        display, cut_left, cut_right = region_display(hit.text, needles, hit.language, width)
        span = locate(display, needles, hit.language)
        span = locate_hyphen_joined(display, needles, hit) if span == [0, 0]
        span = locate_through_marks(display, needles, hit.language) if span == [0, 0]
        if span == [0, 0]
          # Not found in the line as written: no context is drawn, so the
          # passage's opening can never pass for the words after the keyword.
          row = Row.new(urn: hit.urn, language: hit.language, license_class: hit.license_class, left: "",
                        keyword: "", right: "", tier: (hit.tier if hit.respond_to?(:tier)), located: false)
          return [row, context_keys("", span, hit.language)]
        end
        left, keyword, right = split_on_span(display, span)
        row = Row.new(
          urn: hit.urn, language: hit.language, license_class: hit.license_class,
          left: trim_left(left, width, cut: cut_left), keyword: keyword,
          right: trim_right(right, width, cut: cut_right),
          tier: (hit.tier if hit.respond_to?(:tier))
        )
        [row, context_keys(display, span, hit.language)]
      end

      # Newlines and runs of whitespace collapse to one space so a KWIC line is
      # single-line; done BEFORE folding so char indices stay aligned with the
      # string we slice (fold_with_map re-nfc's this, idempotently).
      def flatten(text)
        Nabu::Normalize.nfc(text).gsub(/\s+/, " ").strip
      end

      # [display, cut_left, cut_right] — the stretch of the passage a row
      # is cut from (class note): a short passage whole; a long one, the
      # first window holding the best match, widened at whitespace by the
      # context's reach. cut_left/cut_right say the stretch stops short of
      # the passage's start/end, so the row marks the clipped side with an
      # ellipsis however short the context. A long passage no window
      # answers (a hyphen-joined line, a fold the match cannot see) is taken
      # whole, as before.
      def region_display(text, needle_tiers, language, width)
        return [flatten(text), false, false] if text.bytesize <= LOCATE_WINDOW * 2 || needle_tiers.empty?

        bin = text.b
        start, stop = first_window(text, bin, needle_tiers, language)
        return [flatten(text), false, false] unless start

        margin = (width * BYTES_PER_CELL) + CONTEXT_REACH
        from = start.zero? ? 0 : [after_space(bin, [start - margin, 0].max), start].min
        to = after_space(bin, stop + margin)
        [flatten(text.byteslice(from, to - from)), from.positive?, to < bin.bytesize]
      end

      # [start, stop) byte offsets of the first window holding the best
      # match: whole-word matches before bare substrings, the first tier
      # before the next, windows in order. nil when none does.
      def first_window(text, bin, needle_tiers, language)
        reach = (needle_tiers.flatten(1).map { |needle, _prefix| needle.bytesize }.max * 2) + 64
        windows = locate_windows(bin, reach)
        folds = {}
        %i[word bare].each do |mode|
          needle_tiers.each do |needles|
            windows.each_with_index do |(start, stop), index|
              folded = folds[index] ||= quick_fold(text.byteslice(start, stop - start), language)
              return [start, stop] if earliest_match(folded, needles, mode)
            end
          end
        end
        nil
      end

      # [[start, stop), …] byte windows over +bin+ (the passage's bytes):
      # each starts after whitespace and runs LOCATE_WINDOW bytes to the
      # next whitespace, then +reach+ further to whitespace — so a match
      # starting in one window's own stretch ends inside that window. Cut
      # at ASCII whitespace only, so every window is whole UTF-8.
      def locate_windows(bin, reach)
        windows = []
        start = 0
        while start < bin.bytesize
          next_start = after_space(bin, start + LOCATE_WINDOW)
          stop = next_start >= bin.bytesize ? bin.bytesize : after_space(bin, next_start + reach)
          windows << [start, stop]
          start = next_start
        end
        windows
      end

      def after_space(bin, position)
        return bin.bytesize if position >= bin.bytesize

        space = bin.index(WHITESPACE_BYTE, position)
        space ? space + 1 : bin.bytesize
      end

      # [start, end) character span in +display+ of the term to show, or
      # [0, 0] when none is found (defensive — a real hit always contains
      # at least one folded term; an empty keyword still renders the line,
      # left-anchored).
      def locate(display, needle_tiers, language)
        return [0, 0] if needle_tiers.empty?

        folded, map = fold_map(display, language)
        span = best_span(folded, map, needle_tiers)
        span ? [span[0], extend_to_word_end(display, span[1])] : [0, 0]
      end

      # [[needle, prefix?], …] per tier, folded under +language+.
      def needle_tiers(tiers, language)
        tiers.map do |terms|
          terms.filter_map do |term|
            needle = Nabu::Normalize.search_form(term.delete_suffix("*"), language: language)
            [needle, term.end_with?("*")] unless needle.empty?
          end
        end.reject(&:empty?)
      end

      # The span of the best match over a whole folded string: whole-word
      # matches before bare substrings, the first tier before the next,
      # the earliest (the longest at a tie) within a tier. nil when none.
      def best_span(folded, map, needle_tiers)
        %i[word bare].each do |mode|
          needle_tiers.each do |needles|
            index, length = earliest_match(folded, needles, mode)
            return [map[index], map[index + length - 1] + 1] if index
          end
        end
        nil
      end

      # Normalize.fold_with_map, one character at a time through a memo of
      # each character's fold. For a language with no neutralizer the fold
      # IS per character (Normalize.fold_with_map folds one NFC character
      # at a time and concatenates — its own note), so asking Normalize for
      # each distinct character once gives the same string and map at a
      # fraction of the cost; a neutralized language (its digraph and
      # inherent-vowel rules read context) takes the full call.
      def fold_map(text, language)
        return Nabu::Normalize.fold_with_map(text, language: language) if neutralized?(language)

        memo = fold_memo(language)
        folded = +""
        map = []
        Nabu::Normalize.nfc(text).each_char.with_index do |char, index|
          piece = memo[char] ||= Nabu::Normalize.fold_with_map(char, language: language).first
          folded << piece
          piece.length.times { map << index }
        end
        [folded, map]
      end

      # The folded string alone (fold_map's, or search_form's — the same
      # string — under a neutralizer), whitespace flattened as the display is.
      def quick_fold(piece, language)
        piece = Nabu::Normalize.nfc(piece).gsub(/\s+/, " ")
        return Nabu::Normalize.search_form(piece, language: language) if neutralized?(language)

        memo = fold_memo(language)
        piece.each_char.map { |char| memo[char] ||= Nabu::Normalize.fold_with_map(char, language: language).first }
                       .join
      end

      def neutralized?(language)
        Nabu::Normalize::SCRIPT_NEUTRALIZATIONS.key?(Nabu::Normalize.primary_subtag(language))
      end

      def fold_memo(language)
        (@fold_memos ||= {})[Nabu::Normalize.primary_subtag(language)] ||= {}
      end

      # [index, length] of the earliest match in +folded+ (the longest at a
      # tie), or nil. :word mode keeps whole-word matches only (a prefix*
      # term need only start a word).
      def earliest_match(folded, needles, mode)
        found = needles.filter_map do |needle, prefix|
          index = mode == :word ? word_index(folded, needle, prefix: prefix) : folded.index(needle)
          [index, needle.length] if index
        end
        found.min_by { |index, length| [index, -length] }
      end

      # The diplomatic line-break retry (P14-5, conventions §9): a ccmh-txt
      # hyphen line indexes the COMPLETED split word, so a term matched there
      # is absent from the folded pristine display. Rebuild the haystack the
      # way the index saw it — trailing hyphen dropped, the annotation's tail
      # appended with every tail character mapped to the hyphen/EOL display
      # position — and scan again. The keyword the span yields is exactly the
      # visible fragment + hyphen ("mOdrova-"): honest highlighting, no
      # fabricated display text. Passages without a hyphen_join tail (or a
      # display not ending in "-") keep the [0, 0] fallback.
      def locate_hyphen_joined(display, needle_tiers, hit)
        return [0, 0] unless display.end_with?("-")

        tail = hyphen_tail(hit.urn)
        return [0, 0] unless tail

        folded, map = Nabu::Normalize.fold_with_map(display, language: hit.language)
        return [0, 0] unless folded.end_with?("-")

        folded = folded.delete_suffix("-")
        map = map[0, folded.length]
        eol = display.chars.length - 1
        Nabu::Normalize.search_form(tail, language: hit.language).each_char do |char|
          folded += char
          map << eol
        end
        span = best_span(folded, map, needle_tiers)
        span ? [span[0], extend_to_word_end(display, span[1])] : [0, 0]
      end

      # The editorial-mark retry: a lemma layer's token is the word as
      # resolved (λέγει, ἰσχύος) where the line as written carries marks
      # inside it (λέγ(ει), ἰσχύ|ος), so the token is absent from the folded
      # display. Drop the marks from the folded string — keeping each kept
      # character's map entry, so the span maps back onto the text as
      # written — and match again; the keyword is the written word, its
      # inner marks kept, and a closing mark whose opening one it holds.
      # A display with no such mark keeps the [0, 0] fallback.
      def locate_through_marks(display, needle_tiers, language)
        return [0, 0] unless display.match?(EDITORIAL_MARK)

        folded, map = fold_map(display, language)
        kept = folded.each_char.with_index.reject { |char, _index| char.match?(EDITORIAL_MARK) }
        span = best_span(kept.map(&:first).join, kept.map { |_char, index| map[index] }, needle_tiers)
        return [0, 0] unless span

        [span[0], close_marks(display, span[0], extend_to_word_end(display, span[1]))]
      end

      # +finish+ moved past the closing marks that close an opening mark
      # inside display[start...finish] — λέγ(ει takes its ")", ἡλίου does
      # not take the ")" that only follows it.
      def close_marks(display, start, finish)
        while finish < display.length && (opener = CLOSING_MARKS[display[finish]])
          keyword = display[start...finish]
          break unless keyword.count(opener) > keyword.count(display[finish])

          finish = extend_to_word_end(display, finish + 1)
        end
        finish
      end

      # The hit's "hyphen_join" tail from the catalog row (the annotation the
      # ccmh-txt parser records; nil for everything else). One lookup per
      # retried row only — a formatter-grade cost.
      #
      # H9 adjudication (P35-6): the ParserError rescue stays a silent nil,
      # DELIBERATELY — unlike show/export (which note the unreadable lane),
      # a corrupt row here costs only the keyword-highlight span of one KWIC
      # row, and the [0, 0] no-highlight fallback is itself the documented
      # honest degrade (locate_hyphen_joined's class note). Plumbing a note
      # channel through every KWIC row for a highlight micro-feature fails
      # the small-diffs test; show(urn) on the same row DOES announce the
      # corruption.
      def hyphen_tail(urn)
        json = @catalog[:passages].where(urn: urn).get(:annotations_json)
        return nil unless json

        JSON.parse(json).dig("hyphen_join", "tail")
      rescue JSON::ParserError
        nil
      end

      # The first index where +needle+ starts a word and (unless +prefix+)
      # ends one, or nil. The index matches tokens, so "in" of an unquoted
      # "in principio erat" is the word, never the "in" inside "sint".
      def word_index(folded, needle, prefix:)
        offset = 0
        while (index = folded.index(needle, offset))
          return index if whole_word?(folded, index, needle.length, prefix)

          offset = index + 1
        end
        nil
      end

      # A folded term begins at a word boundary (FTS tokenizes on words) but a
      # prefix* match ends mid-word — extend the keyword rightward over the rest
      # of the word (letters/marks/digits, stopping at space OR punctuation) so
      # the concordance shows μῆνιν, not the μηνι stem, and never a trailing
      # comma or period. Extending only the END keeps the keyword's left edge
      # (the aligned column) fixed.
      def extend_to_word_end(display, finish)
        finish += 1 while finish < display.length && display[finish].match?(WORD_CHAR)
        finish
      end

      def split_on_span(display, (start, finish))
        [display[0...start], display[start...finish], display[finish..]]
      end

      # {sort name => key} for the word sorts: the two words either side of
      # the keyword, folded under the hit's language ("" where there is
      # none, so such a line sorts first).
      def context_keys(display, (start, finish), language)
        before = display[[start - CONTEXT_REACH, 0].max...start].scan(WORD_RUN)
        before.shift if start > CONTEXT_REACH && before.size > 2 # the slice may cut its first word
        after = display[finish, CONTEXT_REACH].to_s.scan(WORD_RUN)
        left1, left2 = before.last(2).reverse.map { |word| sort_form(word, language) }
        right1, right2 = after.first(2).map { |word| sort_form(word, language) }
        left1 = left1.to_s
        left2 = left2.to_s
        right1 = right1.to_s
        right2 = right2.to_s
        { "left1" => [left1, left2], "left2" => [left2, left1], "right1" => [right1, right2],
          "right2" => [right2, right1] }
      end

      def sort_form(word, language)
        Nabu::Normalize.search_form(word, language: language)
      end

      # Left context, right-justified to exactly +width+ display cells: pad
      # short lines on the left; clip long ones to the last (width-1) cells
      # behind a leading ellipsis (the near context is what matters for reading
      # the keyword). Cells, not chars, so wide (Han/kana) context clips and
      # pads to the same column a narrow line does.
      def trim_left(str, width, cut: false)
        return Nabu::Display.rjust(str, width) if !cut && fits?(str, width)

        clipped = ELLIPSIS + take_last_cells(str, width - 1)
        cut ? Nabu::Display.rjust(clipped, width) : clipped
      end

      # Right context, left-justified to exactly +width+ display cells: pad
      # short lines on the right; clip long ones to the first (width-1) cells
      # before a trailing ellipsis. Equal-width left AND right also aligns the
      # urn tag.
      def trim_right(str, width, cut: false)
        return Nabu::Display.ljust(str, width) if !cut && fits?(str, width)

        clipped = take_first_cells(str, width - 1) + ELLIPSIS
        cut ? Nabu::Display.ljust(clipped, width) : clipped
      end

      # Whether +str+ fits +width+ cells. A context of more than four
      # characters a cell cannot (only zero-width marks could make it), so
      # a whole document's context is never measured for forty cells.
      def fits?(str, width)
        str.length <= width * CHARS_PER_CELL && Nabu::Display.width(str) <= width
      end

      # The longest suffix / prefix of whole grapheme clusters whose display
      # width fits within +budget+ cells — never splitting a wide cluster, so
      # the clip lands on a cell boundary (a trailing gap of at most one cell
      # is closed by the caller's re-pad). Long contexts are cut to a
      # generous character reach first, so a whole document is never split
      # into clusters for forty cells.
      def take_last_cells(str, budget)
        kept = []
        used = 0
        reach = budget * CHARS_PER_CELL
        (str.length > reach ? str[-reach..] : str).grapheme_clusters.reverse_each do |cluster|
          cell = Nabu::Display.width(cluster)
          break if used + cell > budget

          kept.unshift(cluster)
          used += cell
        end
        kept.join
      end

      def take_first_cells(str, budget)
        kept = []
        used = 0
        str[0, budget * CHARS_PER_CELL].grapheme_clusters.each do |cluster|
          cell = Nabu::Display.width(cluster)
          break if used + cell > budget

          kept << cluster
          used += cell
        end
        kept.join
      end
    end
  end
end
