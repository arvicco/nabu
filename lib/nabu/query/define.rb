# frozen_string_literal: true

require_relative "../store/fold_version"

require "json"
require_relative "../normalize"
require_relative "../lemma_keys"
require_relative "../taml"
require_relative "../ugaritic_script"
require_relative "../romanization_keys"
require_relative "../lects"
require_relative "lect_filter"
require_relative "dictionary_language"
require_relative "reflex_views"
require_relative "etymon_ascent"
require_relative "scan_anchors"
require_relative "root_link"
require_relative "../facet_map"
require_relative "language_aliases"
require_relative "define_ranking"
require_relative "form_tables"
require_relative "gloss_mend"
require_relative "define_groups"
require_relative "language_kin"
require_relative "define_page"

module Nabu
  module Query
    # Dictionary lookup (P11-4): `nabu define <lemma>` over the catalog's
    # dictionary shelf (architecture §11). Folded-headword equality with the
    # same both-sides contract as lemma search — the query folds through the
    # Normalize.query_forms union, the shelf stores
    # Normalize.search_form(headword, dictionary language) — so μηνις finds
    # μῆνις and λόγος (typed with its final sigma) finds the entry folded
    # λογοσ.
    #
    # == Citation resolution — query time, best effort
    #
    # Entry citations carry a work-level CTS prefix and a dot citation
    # (store shape); here each is resolved against whatever edition of that
    # WORK the catalog currently holds: documents matching
    # <cts_work>.<edition>, preferring the original-language edition over
    # translations (a lexicon cites the Greek, not Butler), then the passage
    # urn <document>:<citation> must actually exist. Resolution is at query
    # time deliberately — works sync after dictionaries and vice versa, and a
    # rebuild re-mints everything; nothing stale is ever stored. Unresolved
    # citations keep their display text and a nil resolved_urn: an honest
    # miss, never an invented link.
    #
    # == The reconstruction shelf (P14-1, architecture §12)
    #
    # A LEADING ASTERISK is the comparativist's convention: `define *bogъ`
    # strips it (upstream stores reconstruction headwords bare) and scopes
    # the lookup to the reconstruction shelves (dictionary language ends
    # "-pro") and to the comparative sets headed by a reconstruction (the
    # ACD's sets, filed under map — RECONSTRUCTION_LINE; a proto --lang
    # such as map-pro reaches its family's sets too), and reconstruction
    # headwords on the "-pro" shelves display WITH the asterisk put
    # back. Reconstruction entries also carry +reflexes+ — their descendant
    # edges as ReflexViews::View values, attestation counts resolved when a
    # +fulltext+ handle was given (nil counts are honest absences).
    #
    # Degradation: a catalog predating migration 006 (or none at all) simply
    # has no shelf — run returns [], the MCP layer words the state.
    class Define
      include LectFilter
      include DefinePage

      # One dictionary entry hit. +citations+ are CitationView values in
      # entry order; +license_class+/+license+ come from the owning source;
      # +reflexes+ (P14-1) are ReflexViews::View values, [] off the
      # reconstruction shelves. +via_lila+ (P44-8) is nil for a direct hit and
      # "<queried form> → <canonical form>" when the entry was reached only by
      # the LiLa variant-form fallback (folded into the displayed headword so
      # the provenance shows in `define` output — "via LiLa: eclypsans →
      # eclipsans"). +etymons+ are EtymonAscent::Step values — the entry's
      # stated etymology and its ascent up the shelf, [] when none.
      # +facets+ are the entry's own FacetView pairs (the entry facet
      # surface, facet then value order); nil — honestly unknown — when the
      # entry carries annotations but the catalog lacks the entry_id index
      # (migration 049) that answers the probe without a scan.
      # +name+ is true when the ranking rule (config/define_ranking.yml)
      # marks the entry a proper name; +supplements+ are the supplement
      # entries the rule joins to this main entry (Toller's additions to
      # a Bosworth entry), Results themselves, [] when none.
      # +matched+ is nil for a headword match and otherwise names the key
      # that reached the entry in another script or spelling (the script
      # keys below): "matched by its romanization matar" — the headword
      # itself stays the dictionary's own.
      # +senses+ are the entry's numbered senses as SenseView values in the
      # dictionary's own order, each carrying the citations that stand in
      # it — [] where the shelf reads no sense structure (or the catalog
      # predates migration 071).
      # +kin+ is nil for an entry of the language asked for (or when none
      # was named) and otherwise the label of the kin shelf it came from
      # (Query::LanguageKin::Kin#note): "from the Gaulish dictionaries —
      # the language Transalpine Gaulish descends from".
      Result = Data.define(:urn, :dictionary_slug, :dictionary_title, :language,
                           :headword, :key_raw, :gloss, :body,
                           :license, :license_class, :source_slug, :citations, :reflexes,
                           :withdrawn, :via_lila, :crossrefs, :etymons, :facets, :name, :supplements,
                           :matched, :senses, :kin) do
        def initialize(withdrawn: false, via_lila: nil, crossrefs: [], etymons: [], facets: [], name: false,
                       supplements: [], matched: nil, senses: [], kin: nil, **)
          super
        end
      end

      # One numbered sense of an entry: the numeral the dictionary prints
      # (+label+, nil when unnumbered), its +path+ down the sense tree
      # ("VI.a"), its depth (+level+), its opening words (+gloss+) and the
      # CitationViews standing in it, in entry order.
      SenseView = Data.define(:label, :path, :level, :gloss, :citations)

      # The senses a reader of held attestations needs, in the dictionary's
      # order — the one selection the command line, the assistant tool and
      # the Dictionary page share: each sense holding a citation resolved to
      # a held passage, and each sense above one (so a numeral's own gloss
      # heads its sub-senses). [[SenseView, its held CitationViews]]; [] for
      # an entry of fewer than two senses (a flat list says it all).
      def self.held_senses(result)
        senses = Array(result.senses)
        return [] if senses.size < 2

        held = senses.map { |sense| sense.citations.select(&:resolved_urn) }
        needed = senses.each_with_index.flat_map do |sense, index|
          next [] if held[index].empty?

          parts = sense.path.split(".")
          (1..parts.size).map { |n| parts.first(n).join(".") }
        end.to_set
        senses.each_with_index.filter_map { |sense, index| [sense, held[index]] if needed.include?(sense.path) }
      end

      # The overview of a lookup: one line per dictionary holding the
      # headword — its headword as that dictionary spells it, the short
      # gloss of its leading main entry, how many main entries (homographs)
      # it holds and how many of those are proper names.
      # A dictionary with no short gloss among its entries gives instead the
      # opening words of its leading entry (DefineGroups.excerpt), and
      # +gloss_from+ says so ("entry"); nil when the gloss is the
      # dictionary's own.
      OverviewLine = Data.define(:dictionary_slug, :dictionary_title, :language, :headword, :gloss,
                                 :entries, :names, :gloss_from) do
        def initialize(gloss_from: nil, **) = super
      end

      # A ranked lookup (#lookup): +entries+ the Results shown, +overview+
      # every dictionary holding the headword in rank order, +total+ the
      # main entries matched, +capped+ {dictionary slug => entries held
      # back by the per-dictionary homograph cap}.
      # +hints+ are honest one-line notes about how the lookup was answered
      # (a precompiled form table absent or stale, so a whole-file fallback
      # ran — Query::FormTables), [] when there is nothing to say.
      # +matches+ are every main entry matched, as rows in rank order
      # before any cap, each carrying +match_rule+ — how the lookup reached
      # its headword (MATCH_RULES) — the grouped overview's input
      # (Query::DefineGroups); +term+ is the word as typed, asterisk
      # stripped.
      # +lemma_bank+ is set on a Greek miss only: the Greek lemma bank's
      # (LiGre) records of the typed word — the honest answer "the word is
      # a known Greek lemma, no dictionary here has it" (Nabu::Ligre::Record).
      Lookup = Data.define(:entries, :overview, :total, :capped, :hints, :matches, :term, :lemma_bank) do
        def initialize(hints: [], matches: [], term: nil, lemma_bank: [], **) = super
      end

      # How a lookup reaches a headword, in the order the expansions run:
      # :exact — the typed word's own fold (Normalize.query_forms: case,
      # marks, final sigma, script folds); :stem — the Sanskrit
      # nominative/stem rule (sanskrit_stem_variants); :form_table — the
      # Sanskrit form→lemma table (the annotated texts' lemma of a form);
      # :verb_table — the Tibetan verb-stem table; :spelling_variant — the
      # LiLa Latin variant fallback. There is no prefix or truncation rule:
      # a shorter headword (arh for arhat) is reached only through a table.
      MATCH_RULES = %i[exact stem form_table verb_table spelling_variant].freeze

      # One facet pair of an entry: the facet name, its value, and the
      # optional authority ref (the TLS concept uuid), nil for plain labels.
      FacetView = Data.define(:facet, :value, :ref)

      # One citation of an entry: display label always; resolved_urn is the
      # in-catalog passage urn or nil. +scan+ is the ScanAnchors::Anchor of
      # an unresolved PRINT citation a configured reference work claims
      # (BDB pages, Wb page.line) — nil when no work claims the label or
      # the scan lane is off.
      # +sense+ is the path of the sense the citation stands in ("VI.a"),
      # nil before the first sense or where the shelf reads none.
      # +miss+ says why an unresolved citation missed (nil when resolved):
      # :unparsed (no work, or a work with no place, was read from the
      # reference), :work_not_held (no held edition of the work), or
      # :passage_not_found (the work is held, the place is not in it).
      CitationView = Data.define(:label, :urn_raw, :resolved_urn, :scan, :sense, :miss) do
        def initialize(scan: nil, sense: nil, miss: nil, **) = super
      end

      # One entry→entry cross-reference (P123-1): the pointer verbatim
      # (label), its kind, and the TO entry's urn + headword when the
      # loader's resolution pass found exactly one live target — else nil,
      # and the pointer renders as text (never a dead link).
      CrossrefView = Data.define(:kind, :label, :target, :resolved_urn, :resolved_headword)

      DEFAULT_LIMIT = 5

      # The body line a comparative set opens its reconstruction with
      # (Adapters::LexibankCldfParser#reconstruction_line): "reconstruction:
      # Proto-Austronesian maCa". The lexibank seam files every set under
      # the family's shelf language (the ACD under map, the Lexicon of
      # Proto Oceanic under poz-oce) and stores the reconstruction bare, so
      # neither the shelf language nor the headword marks it; this line,
      # written only when the set's head IS a reconstruction (a concept-
      # headed set carries none), does.
      RECONSTRUCTION_LINE = "reconstruction: "
      # const: the suffix that names a proto language in a language code (map-pro, poz-oce-pro) — a code convention
      PROTO_SUFFIX = "-pro"

      # LiLa is a Latin-only lemma spine (P44-8): the fallback fires only for a
      # Latin-eligible query, and it folds/looks up in Latin.
      LILA_LANGUAGE = "lat"

      # The LiGre lemma bank is Ancient Greek (Nabu::Ligre::LANGUAGE).
      LIGRE_LANGUAGE = "grc"

      # The nabu-data form→lemma table is Sanskrit-only (P51-W6): expansion
      # fires only for a Sanskrit-eligible query, folded in san.
      FORM_LEMMA_LANGUAGE = "san"

      # The nabu-data verb-lemma table is Tibetan (P54-3): expansion fires
      # only for a Tibetan-eligible query — the primary subtags Normalize
      # treats as Tibetan script/EWTS, folded in xct.
      # const: the Tibetan fold family, mirroring Normalize's
      # SCRIPT_NEUTRALIZATIONS/LANGUAGE_FOLDS registration (xct Classical,
      # bod modern, otb Old Tibetan) — a registry mirror, not a census.
      VERB_LEMMA_LANGUAGES = %w[xct bod otb].freeze
      # A query the Tibetan lane can even be about: Tibetan script, or a
      # Wylie/EWTS-shaped ASCII token (the SANSKRIT_IASTISH posture — a
      # cheap shape gate so Greek/Han/Cyrillic queries never pay the load).
      TIBETAN_SHAPED = /\A(?:\p{Tibetan}+|[a-z'+.~-]+)\z/i

      # P48-r1 (D48-a): the curated Sanskrit stem-class rule — nominative ↔
      # stem candidates for a Latin/IAST-scripted query. Candidates that
      # don't exist as headwords simply match nothing; that existence check
      # IS the disambiguation (tapaḥ → tapa AND tapas; MW's s-stem entry is
      # the one that answers). Non-Latin scripts generate nothing.
      # const: a citation-practice crosswalk, not a morphology engine —
      # the general form→lemma table is nabu-data material.
      SANSKRIT_IASTISH = /\A[a-zāīūṛṝḷḹṃḥśṣṭḍṇñṅ]+\z/i

      # == Script keys — a word typed in one script, a headword in another
      #
      # Three lanes, each naming on the Result the key that matched
      # (Result#matched); the headword shown is always the dictionary's own.
      #
      # - ROMANIZATION: a word in Latin letters reaches a headword in any
      #   other script by the romanization the ENTRY ITSELF carries — the
      #   "romanization" key facets the entry-facet builder mints from the
      #   shelf's annotations (config/facet_map.yml; every Wiktionary shelf
      #   today): matar → ματαρ, qore → 𐦳𐦣𐦫𐦡. One indexed probe of the
      #   (facet, value) index, strict key first, the loose key only when
      #   no strict key answers. Joined to the direct hits, never instead.
      # - QUERY_TRANSLITERATIONS: a word in a script whose romanized
      #   dictionary is filed under "<language>-Latn" reaches it by a
      #   deterministic query-side transliteration (Tamil → ISO 15919,
      #   Nabu::Taml: முறம் → muṟam), scoped to those shelves alone.
      #   Joined to the direct hits.
      # - FINAL_ALTERNATION: Hebrew script — a word ending in he retries
      #   with final aleph and the reverse (אכסדרה ↔ אכסדרא: Rabbinic
      #   Hebrew and Aramaic write the final -a both ways, and the
      #   dictionaries file the word under one). On a miss; and on a hit,
      #   for the dictionaries that hold nothing under the typed spelling
      #   (the Arukh files אכסדרא where Jastrow and Klein file אַכְסַדְרָה),
      #   each such row saying the spelling that reached it. Never inside a
      #   dictionary that answered, because the alternation also joins
      #   different words (מלכה 'queen' ≠ מלכא 'the king').
      ROMANIZATION_FACET = "romanization"
      # The romanization-keyed facets, probed together, each with the words
      # its match note opens with: the dictionary's own romanization, and
      # the letters' Unicode names (Lydian, Lycian — RomanizationKeys).
      ROMANIZATION_LANES = {
        ROMANIZATION_FACET => "matched by its romanization ",
        "letter_names" => "matched by the letters' names: "
      }.freeze
      QUERY_TRANSLITERATIONS = [
        { script: Nabu::Taml::TAMIL, shelf_language: "tam-Latn", scheme: "ISO 15919",
          convert: Nabu::Taml.method(:to_iso15919) },
        # The Ugaritic alphabet → the transliteration the Ugaritic shelves
        # file their headwords in (Nabu::UgariticScript: 𐎁𐎓𐎍 → bʿl).
        { script: Nabu::UgariticScript::BLOCK, shelf_language: Nabu::UgariticScript::LANGUAGE,
          scheme: "Ugaritic alphabet", convert: Nabu::UgariticScript.method(:to_latin) }
      ].freeze
      HEBREW = /\p{Hebrew}/
      FINAL_ALTERNATION = { "ה" => ["א", "final aleph for the final he"],
                            "א" => ["ה", "final he for the final aleph"] }.freeze
      # const: the superscript homograph numerals stored keys carried (the
      # Sefaria shelves, before their re-parse) — a notation, not a census.
      SUPERSCRIPT_HOMOGRAPHS = %w[¹ ² ³ ⁴ ⁵ ⁶ ⁷ ⁸ ⁹].freeze
      # const: the shelf languages whose entries list several spellings
      # (Levy's two dictionaries and Krauss: heb and arc) — the languages
      # #listed_spelling_rows scans, not a census.
      SPELLING_LIST_LANGUAGES = %w[heb arc].freeze
      # A citation's work-name token Lewis & Short writes ahead of the
      # numbers ("Orat..3.36.145", "Rosc.28.77"; #candidate_forms).
      WORK_TOKEN = /\A\p{L}+\.+(?=\d)/
      # A Bekker page and column followed by the line ("1104a.3").
      BEKKER_COLUMN = /\A(\d+[ab])\.\d+\z/
      # Works the dictionaries cite by book, chapter and the section INSIDE
      # the chapter, where the continuous-section fallback (book.section,
      # #citation_forms) names another place. Keyed by CTS work prefix:
      # - :chapter — the held editions number chapters, so the chapter is
      #   the place (Gellius, Noctes Atticae: "Gell. 7, 17, 10"; the Latin
      #   edition numbers book.chapter.section, the English book.chapter);
      # - :none — the held editions number something else, so no fallback
      #   names the place (Josephus: LSJ cites Whiston's chapter and
      #   section, "J. AJ 8.13.2"; the editions number Niese's sections
      #   through the book, so "8.2" is another passage).
      WITHIN_CHAPTER = {
        "urn:cts:latinLit:phi1254.phi001" => :chapter,
        "urn:cts:greekLit:tlg0526." => :none
      }.freeze
      # One lemma-bank record as a reader line: "αὐτοκράτωρ, noun,
      # masculine — <its address>" (the CLI and the assistant's tool).
      def self.lemma_bank_line(record)
        parts = [record.form, record.pos&.tr("_", " "), record.gender].compact
        "#{parts.join(', ')} — #{record.ligre_id}"
      end

      def self.sanskrit_stem_variants(term)
        word = Nabu::Normalize.nfc(term.to_s.strip).downcase
        return [] unless word.match?(SANSKRIT_IASTISH)

        out = []
        # nominative → stem
        out << word.delete_suffix("ḥ") << word.sub(/aḥ\z/, "as") if word.end_with?("aḥ")
        out << word.delete_suffix("ḥ") << word.sub(/iḥ\z/, "is") if word.end_with?("iḥ")
        out << word.delete_suffix("ḥ") << word.sub(/uḥ\z/, "us") if word.end_with?("uḥ")
        out << word.sub(/ā\z/, "an") if word.end_with?("ā")
        out << "#{word}n" if word.end_with?("ma") # karma → karman
        # stem → nominative
        out << "#{word}ḥ" if word.match?(/[aiu]\z/) && !word.end_with?("ā")
        out << word.sub(/as\z/, "aḥ") if word.end_with?("as")
        out << word.sub(/is\z/, "iḥ") if word.end_with?("is")
        out << word.sub(/us\z/, "uḥ") if word.end_with?("us")
        out << word.delete_suffix("n") << word.sub(/an\z/, "ā") if word.end_with?("an")
        (out - [word]).uniq
      end

      # +lila+ is the P44-8 LiLa lemma-spine resolver used for the Latin
      # variant-form fallback (below). It defaults to :auto — feature-detected
      # from canonical/lila at first use, so absent-tree behavior is
      # byte-identical to before — and tests inject a fixture resolver (or nil
      # to force the direct-only path). +form_lemma+ (P51-W6) is the nabu-data
      # Sanskrit form→lemma table used for query expansion (below), same
      # :auto/inject contract (feature-detected from canonical/nabu-data).
      # +verb_lemma+ (P54-3) is the nabu-data Tibetan verb stem→lemma table,
      # the same contract again.
      # +lects+ (P58-6) is the reconstruction-scope seam, the etym/search
      # :auto/loaded/nil contract: with the registry present, the "*" scope
      # is the registry's mode field (per-source resolution included);
      # absent, the "-pro" string test stands byte-identically.
      # +scan_anchors+ is the loaded ScanAnchors table (config/scan_anchors.yml,
      # the callers load it from their config); nil — the default — leaves
      # every citation's scan nil, byte-identical to before.
      # +ranking+ is the Query::DefineRanking rule (the project's
      # config/define_ranking.yml by default).
      # +form_tables+ is the Query::FormTables shelf the :auto +lila+,
      # +form_lemma+ and +verb_lemma+ resolve through: a fresh precompiled lane answers by
      # one indexed read; an absent or stale one falls back to the
      # whole-file resolver and leaves a hint on the Lookup. :auto reads the
      # instance's shelf; nil keeps the whole-file path (no hint).
      # +ligre+ is the Greek lemma bank (Nabu::Ligre), the Greek twin of
      # +lila+: :auto reads the precompiled Greek lane only (its whole
      # dump takes about 8 s, so an unbuilt lane is skipped with a hint,
      # never read whole on a card); nil turns the Greek fallback off.
      def initialize(catalog:, fulltext: nil, lila: :auto, form_lemma: :auto, verb_lemma: :auto,
                     lects: :auto, scan_anchors: nil, ranking: DefineRanking.default, form_tables: :auto,
                     ligre: :auto)
        @catalog = catalog
        @form_tables = form_tables
        @hints = []
        @ranking = ranking
        @scan_resolver = scan_anchors&.resolver(catalog)
        @reflex_views = ReflexViews.new(catalog: catalog, fulltext: fulltext)
        @etymons = EtymonAscent.new(catalog: catalog)
        @lila = lila
        @ligre = ligre
        @form_lemma = form_lemma
        @verb_lemma = verb_lemma
        @lects = lects
      end

      # Look up +lemma+; +lang+ filters by dictionary language (grc/lat/…);
      # a leading "*" scopes to the reconstruction shelves. Returns up to
      # +limit+ Results in the declared rank order (#lookup).
      def run(lemma, lang: nil, limit: DEFAULT_LIMIT, lect: nil, facets: nil, dictionary: nil)
        lookup(lemma, lang: lang, limit: limit, lect: lect, facets: facets, dictionary: dictionary).entries
      end

      # The ranked lookup behind #run, returning a Lookup: the entries in
      # the order config/define_ranking.yml declares (the standard
      # dictionary of a language first, common nouns before names, exact
      # spellings before folded ones, supplements joined to their main
      # entry), the per-dictionary overview, the total and what the caps
      # held back. Every matching row is ranked before any is cut, so the
      # cap never decides which dictionary is seen. +per_dictionary+ caps
      # each dictionary's homographs (nil = no cap); +limit+ (nil = all)
      # caps the entries after that.
      #
      # P44-8: a Latin-eligible MISS (no direct entry) retries through the LiLa
      # Lemma Bank — if the queried form is a known orthographic VARIANT of a
      # LiLa canonical form (eclypsans→eclipsans, praeliaris→proeliaris), the
      # canonical form is looked up instead, and its hits carry a via_lila
      # note. A miss that LiLa cannot map, or a canonical form still absent
      # from the shelf, stays an honest miss.
      #
      # The Greek twin: a Greek-script miss retries through the LiGre lemma
      # bank's written variants the same way ("via LiGre: ἀπεννέπω →
      # ἀπενέπω"); a word the bank knows and no dictionary holds returns no
      # entries and the bank's record on +lemma_bank+.
      #
      # +facets+ ({facet name => pattern}, AND'd) narrows every lookup —
      # direct and fallback alike — to entries the entry facet surface tags
      # (#entry_facet_in): `define 仏 --facet domain=Buddhism`.
      #
      # +dictionary+ (a slug) keeps one shelf: a dictionary slug names that
      # dictionary, a source slug every dictionary of that source (lexica →
      # LSJ and Lewis & Short); a slug neither carries matches nothing.
      #
      # +exclude_license+ (license classes) drops those shelves' entries
      # before ranking, so the overview never names what the caller may not
      # serve (the MCP surface's restricted classes).
      def lookup(lemma, lang: nil, limit: DEFAULT_LIMIT, per_dictionary: nil, lect: nil, facets: nil,
                 dictionary: nil, exclude_license: [])
        found = ranked_lookup(lemma, lang: lang, limit: limit, per_dictionary: per_dictionary, lect: lect,
                                     facets: facets, dictionary: dictionary, exclude_license: exclude_license)
        @hints.empty? ? found : found.with(hints: @hints.uniq)
      end

      def ranked_lookup(lemma, lang:, limit:, per_dictionary:, lect:, facets:, dictionary:, exclude_license:)
        empty = Lookup.new(entries: [], overview: [], total: 0, capped: {})
        return empty unless shelf?

        term = lemma.to_s.strip
        recon_only = term.start_with?("*")
        bare = term.delete_prefix("*")
        # The one lemma fold (LemmaKeys.query_variants): the generic folds
        # of the word as typed, plus — for a Tibetan lemma typed with its
        # closing tsheg — those of the citation form the shelves store.
        variants = Nabu::LemmaKeys.query_variants(bare)
        return empty if variants.first.strip.empty?

        # A Hebrew-script word also reaches the keys a library parsed before
        # the Sefaria shelves dropped the superscript homograph numeral from
        # their fold (BDB's father keyed "אב²"); the same word, its numeral
        # display only.
        variants += variants.product(SUPERSCRIPT_HOMOGRAPHS).map(&:join) if bare.match?(HEBREW)
        rules = {}
        note_rule(rules, variants, :exact)

        # P48-r1 (D48-a, owner-ruled 2026-07-28): Sanskrit citation practice
        # splits the shelves — MW/DCS cite STEMS (bodhisattva, manas), the
        # Mahāvyutpatti cites NOMINATIVES (bodhisattvaḥ, manaḥ). Candidates
        # are generated per stem class and validated BY EXISTENCE (the
        # lookup only returns real entries), so tapaḥ proposes tapa AND
        # tapas without blanket visarga-stripping ever corrupting an
        # s-stem. The general form→lemma table (derived from DCS gold) is
        # nabu-data material, deliberately not built here.
        unless recon_only
          stems = self.class.sanskrit_stem_variants(bare).flat_map { |v| Nabu::Normalize.query_forms(v) }
          note_rule(rules, stems, :stem)
          variants = (variants + stems).uniq
          # P51-W6 (D48-a tier 2): when the nabu-data form→lemma table is
          # live, expansion also reaches the table's lemma candidates
          # (tapasā → tapas — the general table knows what the curated rule
          # cannot). The rule above stays the always-on fallback (the file
          # may be absent on any box); the table only WIDENS which entries
          # are found — hits are ordinary Results, labeled nothing new.
          lemmas = form_lemma_variants(bare, lang: lang)
          note_rule(rules, lemmas, :form_table)
          variants = (variants + lemmas).uniq
          # P54-3: the Tibetan mirror — when the nabu-data verb-lemma table
          # is live and the queried form is a known tense stem, expansion
          # also reaches the paradigm Lemma headwords (ཕྱིན → འགྲོ; only
          # the table knows the suppletive and ablauting stems). Same
          # contract: lookup widening only, hits labeled nothing new.
          verbs = verb_lemma_variants(bare, lang: lang)
          note_rule(rules, verbs, :verb_table)
          variants = (variants + verbs).uniq
        end

        rows = entry_rows(variants, lang: lang, limit: nil, recon_only: recon_only, lect: lect, facets: facets,
                                    dictionary: dictionary)
        rows = rule_language_rows(rows, rules)
        scope = { lang: lang, lect: lect, facets: facets, dictionary: dictionary }
        matched = {}
        spelled = {}
        rows = join_script_keys(rows, bare, matched, spelled, **scope) unless recon_only
        rows += alternation_joins(rows, bare, matched, spelled, **scope) unless recon_only || rows.empty?
        typed = bare
        via = {}
        if rows.empty?
          return empty if recon_only # the reconstruction shelves are not LiLa's domain

          rows = listed_spelling_rows(bare, matched, spelled, **scope)
          rows = final_alternation_rows(bare, matched, spelled, **scope) if rows.empty?
          rows, via, bare = lila_rows(term, **scope) if rows.empty?
          rows, via, bare, known = ligre_rows(term, **scope) if rows.empty?
        end
        rows += kin_rows(variants, rows, rules, **scope) if lang && !recon_only
        return empty.with(lemma_bank: known || []) if rows.empty?

        rows = rows.reject { |row| exclude_license.include?(row.fetch(:license_class)) } unless exclude_license.empty?
        return empty if rows.empty?

        found = ranked(rows, term: bare, via: via, matched: matched, spelled: spelled, limit: limit,
                             per_dictionary: per_dictionary)
        found.with(term: typed, matches: found.matches.map do |row|
          id = row.fetch(:entry_row_id)
          row.merge(match_rule: match_rule(row, rules, via, matched), matched: matched[id])
        end)
      end
      private :ranked_lookup

      # How a row was reached (MATCH_RULES): the LiLa fallback; a row the
      # typed word reached through a romanization, transliteration or
      # final-letter spelling (+matched+ holds its note) is the typed word
      # written otherwise — :exact, its note riding the row; else the rule
      # its folded headword was noted under.
      def match_rule(row, rules, via, matched)
        id = row.fetch(:entry_row_id)
        return :spelling_variant if via.key?(id)
        return :exact if matched.key?(id)

        rules[row[:headword_folded]]
      end
      private :match_rule

      # A table of one language answers for that language only
      # (DefineGroups::RULE_LANGUAGES): a row a language's table reached —
      # the Sanskrit stem rule and form table, the Tibetan verb table — is
      # kept on that language's shelves alone; the same letters on another
      # language's shelf are not a form of the word typed. A row the typed
      # word reached by its own letters (:exact) stays wherever it is.
      def rule_language_rows(rows, rules)
        rows.select do |row|
          read = DefineGroups::RULE_LANGUAGES[rules[row[:headword_folded]]]
          read.nil? || rule_language?(row.fetch(:language), read)
        end
      end
      private :rule_language_rows

      def rule_language?(language, read)
        primary = language.to_s.split(%r{[-:/]}).first
        read.any? { |code| LanguageAliases.variants(code).intersect?([language.to_s, primary]) }
      end
      private :rule_language?

      # The entries a lookup by +lang+ finds on its kin's shelves
      # (Query::LanguageKin: the nearest ancestor, then the descendants),
      # each row carrying its +kin+ label; rows already found directly
      # are not repeated. The same keys and rules as the direct lookup.
      def kin_rows(variants, rows, rules, lang:, lect:, facets:, dictionary:)
        seen = rows.to_h { |row| [row.fetch(:entry_row_id), true] }
        LanguageKin.kin(lang).flat_map do |kin|
          found = entry_rows(variants, lang: nil, limit: nil, lect: lect, facets: facets, dictionary: dictionary,
                                       shelf_language: kin.codes)
          rule_language_rows(found, rules).filter_map do |row|
            next if seen.key?(row.fetch(:entry_row_id))

            seen[row.fetch(:entry_row_id)] = true
            row.merge(kin: kin.note)
          end
        end
      end
      private :kin_rows

      # Record +rule+ for each folded key not reached by an earlier rule.
      def note_rule(rules, keys, rule)
        keys.each { |key| rules[key] ||= rule }
      end
      private :note_rule

      # The held passage (or document) one dictionary_citations row
      # ({cts_work:, citation:}) resolves to — the resolution an entry's
      # own citation list shows — or nil. Query::CitedBy reads a passage's
      # citations backwards through it, so both directions keep one rule.
      def resolve_citation(row)
        @citation_editions ||= {}
        resolve(row, @citation_editions)
      end

      # Batch short-gloss lookup for lemma-search integration (P11-4):
      # +pairs+ is an array of [lemma, language]; returns
      # { [lemma, language] => gloss } for every pair a dictionary of that
      # language glosses. One query per distinct language.
      # Resolve ONE entry by the minted urn `define` prints on every headline
      # (P22-2 — the owner's natural next move was `show <that urn>`, which
      # missed). Withdrawn entries resolve too, flagged: this is show's
      # hides-nothing contract, not define's live-shelf lookup.
      #
      # The AES fold: AES tokens carry the TLA lemmaID bare ("550034", the
      # upstream lemmaID verbatim) while the AED shelf mints the dictionary's
      # @xml:id verbatim ("tla550034"), so the urn an AES token predicts
      # misses on exact equality. A bare-numeric aed urn that misses retries
      # with the "tla" prefix restored — the same fold CclEtymologies applies
      # to the ORAEC crosswalk's bare aed legs. Live census 2026-10-21: all
      # 18,733 distinct AES lemma ids resolve this way, none exactly.
      def by_urn(urn)
        entry_by_urn(urn) || ((m = AED_BARE_URN.match(urn)) && entry_by_urn("#{m[1]}tla#{m[2]}"))
      end

      AED_BARE_URN = /\A(urn:nabu:dict:aed:)(\d+)\z/

      # The root lookup (`define --root rHm`): the entries a consonantal
      # root reaches through Query::RootLink — Buckwalter, DMG or Arabic
      # script, folded by Nabu::ArabicRoots and probed on the derived
      # root-key entry facets. Returns [RootLink::Link, Results] — the
      # Results in the link's order (dictionary, then article order),
      # the first +limit+ (nil = all); an honest miss is [link, []].
      def by_root(root, scheme: nil, limit: nil)
        link = RootLink.new(catalog: @catalog).lookup(root, scheme: scheme)
        ids = limit ? link.entry_ids.first(limit) : link.entry_ids
        return [link, []] if ids.empty?

        rows = @catalog[:dictionary_entries]
               .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
               .join(:sources, id: Sequel[:dictionaries][:source_id])
               .where(Sequel[:dictionary_entries][:id] => ids)
               .select(*entry_columns).all
               .to_h { |row| [row.fetch(:entry_row_id), row] }
        prefetch_parts(rows.keys)
        [link, ids.filter_map { |id| rows[id] && build_result(rows[id]) }]
      end

      def glosses(pairs)
        return {} unless shelf?

        # The gloss is the ranked choice (config/define_ranking.yml): the
        # standard dictionary's main entry, never a supplement's editorial
        # opening (Toller's "Add: , cynig (-eg)" for cyning).
        pairs.uniq.group_by(&:last).each_with_object({}) do |(language, group), out|
          folded = group.to_h { |lemma, _| [Nabu::LemmaKeys.fold(lemma, language: language), lemma] }
          ranked_glosses(gloss_rows(folded.keys, language), folded) { |lemma, gloss| out[[lemma, language]] = gloss }
          kin_glosses(folded.reject { |_, lemma| out.key?([lemma, language]) }, language, out)
        end
      end

      private

      # {folded key => gloss} by the ranked choice, yielded per lemma.
      def ranked_glosses(rows, folded)
        rows.group_by { |row| row.fetch(:headword_folded) }.each do |key, keyed|
          lemma = folded[key]
          best = @ranking.gloss_row(keyed, term: lemma)
          yield lemma, best.fetch(:gloss) if best
        end
      end

      # A lemma no shelf of its own language glosses takes its kin's gloss
      # (Query::LanguageKin, the nearest ancestor first), labelled with the
      # language whose shelf it is.
      def kin_glosses(missing, language, out)
        return if missing.empty?

        LanguageKin.kin(language).each do |kin|
          rows = gloss_rows(missing.keys, language, shelves: kin.codes)
          ranked_glosses(rows, missing) do |lemma, gloss|
            out[[lemma, language]] = "#{gloss} (#{kin.note})"
          end
          missing = missing.reject { |_, lemma| out.key?([lemma, language]) }
          break if missing.empty?
        end
      end

      def entry_by_urn(urn)
        row = @catalog[:dictionary_entries]
              .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
              .join(:sources, id: Sequel[:dictionaries][:source_id])
              .where(Sequel[:dictionary_entries][:urn] => urn)
              .select(*entry_columns, Sequel[:dictionary_entries][:withdrawn])
              .first
        row && build_result(row)
      end

      def shelf?
        @catalog.table_exists?(:dictionary_entries)
      end

      # +variants+ are folded headword keys; +ids+ (instead) entry row
      # ids a key lane found; +shelf_language+ keeps shelves filed under
      # that exact language tag.
      def entry_rows(variants, lang:, limit:, recon_only: false, lect: nil, facets: nil, dictionary: nil, ids: nil,
                     shelf_language: nil)
        key = if ids then { Sequel[:dictionary_entries][:id] => ids }
              else { Sequel[:dictionary_entries][:headword_folded] => variants }
              end
        dataset = @catalog[:dictionary_entries]
                  .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
                  .join(:sources, id: Sequel[:dictionaries][:source_id])
                  .where(key)
                  .where(Sequel[:dictionary_entries][:withdrawn] => false)
        dataset = dataset.where(Sequel[:dictionaries][:language] => shelf_language) if shelf_language
        dataset = dataset.where(recon_shelf_expr | reconstruction_head_expr) if recon_only
        dataset = dataset.where(lect_shelf_expr(lect)) if lect
        dataset = dataset.where(language_expr(lang, recon_only: recon_only)) if lang
        if dictionary
          dataset = dataset.where(Sequel.|({ Sequel[:dictionaries][:slug] => dictionary },
                                           { Sequel[:sources][:slug] => dictionary }))
        end
        (facets || {}).each { |facet, pattern| dataset = dataset.where(entry_facet_in(facet, pattern)) }
        dataset = dataset.order(Sequel[:dictionaries][:slug], Sequel[:dictionary_entries][:entry_id])
        # limit: nil = every matching shelf (P34-r2 — the CLI fetches all and
        # caps at render so truncation can announce itself honestly).
        dataset = dataset.limit(limit) if limit
        dataset.select(*entry_columns).all.map { |row| row.merge(gloss: GlossMend.mend(row[:gloss], row[:body])) }
      end

      # The entry-facet filter: entries carrying a value under +facet+ whose
      # value OR ref matches +pattern+ (case-insensitive, LIKE patterns pass
      # through — search --facet's semantics at entry grain). The pattern
      # scans only the distinct-value dictionary; the pairs answer by their
      # (value_id, entry_id) primary key. A catalog without the surface
      # matches nothing, honestly (an asked-for filter never silently
      # widens to every entry).
      def entry_facet_in(facet, pattern)
        return { Sequel[:dictionary_entries][:id] => nil } unless @catalog.table_exists?(:entry_facet_values)

        value_ids = @catalog[:entry_facet_values]
                    .where(facet: facet.to_s)
                    .where(Sequel.ilike(:value, pattern) | Sequel.ilike(:ref, pattern))
                    .select(:id)
        Sequel.expr(Sequel[:dictionary_entries][:id] => @catalog[:entry_facets].where(value_id: value_ids)
                                                                               .select(:entry_id))
      end

      # The "*" reconstruction scope (P58-6). Seam present: keep exactly the
      # (language, source-slug) shelf pairs whose RESOLUTION carries
      # mode: reconstructed — per-source overrides included, so derom's
      # la-vul (roa:pro) is a reconstruction shelf while another source's
      # la-vul (lat/vul) is not. Seam absent: the "-pro" string test,
      # unchanged (fallback, never removed). An empty pair set matches
      # nothing, honestly (dictionaries.id IS NULL — the lect_pairs_expr
      # precedent).
      def recon_shelf_expr
        seam = lects_seam
        return Sequel.like(Sequel[:dictionaries][:language], "%-pro") unless seam

        pairs = @catalog[:dictionaries]
                .join(:sources, id: Sequel[:dictionaries][:source_id])
                .distinct
                .select_map([Sequel[:dictionaries][:language], Sequel[:sources][:slug]])
                .select { |language, slug| seam.reconstructed?(seam.resolve(language, source: slug)) }
        return { Sequel[:dictionaries][:id] => nil } if pairs.empty?

        Sequel.|(*pairs.map do |language, slug|
          Sequel.&({ Sequel[:dictionaries][:language] => language }, { Sequel[:sources][:slug] => slug })
        end)
      end

      # The entries a comparative dictionary heads with a reconstruction
      # (RECONSTRUCTION_LINE leading the body or one of its lines) — part
      # of the "*" scope whatever their shelf's language.
      def reconstruction_head_expr
        body = Sequel[:dictionary_entries][:body]
        Sequel.like(body, "#{RECONSTRUCTION_LINE}%") | Sequel.like(body, "%\n#{RECONSTRUCTION_LINE}%")
      end

      # The --lang scope. A starred lookup under a proto language
      # (map-pro) also reaches the reconstruction-headed sets of that
      # family's own comparative shelf (map): the ACD files Proto-
      # Austronesian *maCa there. Declared coarse: the set's head may sit
      # at any level of the family (PAn, PMP, …), which its reconstruction
      # line names.
      def language_expr(lang, recon_only:)
        own = DictionaryLanguage.filter(@catalog, lang)
        return own unless recon_only && lang.to_s.end_with?(PROTO_SUFFIX)

        family = lang.to_s.delete_suffix(PROTO_SUFFIX)
        own | (reconstruction_head_expr & DictionaryLanguage.filter(@catalog, family))
      end

      # The dictionary-grain lect scope (P59-3): keep shelves whose
      # (language, source) RESOLUTION is +target+ or more specific under it
      # — the passage filter's prefix semantics at SHELF grain (dictionary
      # entries have no per-document journal rows, so the source override /
      # codemap / identity ladder is the whole resolution; derom's la-vul
      # scopes under roa, never lat). Module absent: loud error — the
      # search stance, never a silent no-filter. An empty pair set matches
      # nothing, honestly (the recon_shelf_expr precedent).
      def lect_shelf_expr(target)
        seam = lects_seam
        raise Nabu::Error, LectFilter::LECT_MODULE_MISSING unless seam

        pairs = @catalog[:dictionaries]
                .join(:sources, id: Sequel[:dictionaries][:source_id])
                .distinct
                .select_map([Sequel[:dictionaries][:language], Sequel[:sources][:slug]])
                .select { |language, slug| lect_matches_target?(seam.resolve(language, source: slug), target) }
        return { Sequel[:dictionaries][:id] => nil } if pairs.empty?

        Sequel.|(*pairs.map do |language, slug|
          Sequel.&({ Sequel[:dictionaries][:language] => language }, { Sequel[:sources][:slug] => slug })
        end)
      end

      def entry_columns
        [
          Sequel[:dictionary_entries][:id].as(:entry_row_id),
          Sequel[:dictionary_entries][:urn], Sequel[:dictionary_entries][:entry_id],
          Sequel[:dictionary_entries][:key_raw], Sequel[:dictionary_entries][:headword],
          Sequel[:dictionary_entries][:headword_folded],
          Sequel[:dictionary_entries][:gloss], Sequel[:dictionary_entries][:body],
          Sequel[:dictionaries][:slug].as(:dictionary_slug),
          Sequel[:dictionaries][:title].as(:dictionary_title),
          Sequel[:dictionaries][:language],
          Sequel[:sources][:license], Sequel[:sources][:license_class],
          Sequel[:sources][:slug].as(:source_slug)
        ]
      end

      # +shelves+ (stored codes) reads those shelves instead of +language+'s.
      def gloss_rows(folded_keys, language, shelves: nil)
        shelf = { Sequel[:dictionaries][:language] => shelves } if shelves
        shelf ||= DictionaryLanguage.filter(@catalog, language)
        dataset = @catalog[:dictionary_entries]
                  .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
                  .where(Sequel[:dictionary_entries][:headword_folded] => folded_keys,
                         Sequel[:dictionary_entries][:withdrawn] => false)
                  .where(shelf)
                  .exclude(Sequel[:dictionary_entries][:gloss] => nil)
        rows = dataset.select(Sequel[:dictionary_entries][:id].as(:entry_row_id),
                              Sequel[:dictionary_entries][:headword_folded],
                              Sequel[:dictionary_entries][:headword], Sequel[:dictionary_entries][:entry_id],
                              Sequel[:dictionary_entries][:key_raw], Sequel[:dictionary_entries][:gloss],
                              Sequel[:dictionaries][:slug].as(:dictionary_slug), Sequel[:dictionaries][:language])
                      .all
        mend_cut_notes(rows)
      end

      # A gloss laid cut inside its entry's leading note (GlossMend) is read
      # again from the entry's body; only those rows' bodies are fetched.
      def mend_cut_notes(rows) = GlossMend.rows(@catalog, rows, id_key: :entry_row_id)

      def build_result(row, via_lila: nil)
        id = row.fetch(:entry_row_id)
        senses = page_part(:senses, id, {}) { senses_of(id) }
        citations = resolve_citations(id, senses)
        recon = row.fetch(:language).end_with?("-pro")
        base_headword = recon ? "*#{row.fetch(:headword)}" : row.fetch(:headword)
        Result.new(
          urn: row.fetch(:urn), dictionary_slug: row.fetch(:dictionary_slug),
          dictionary_title: row.fetch(:dictionary_title), language: row.fetch(:language),
          # The via-LiLa provenance rides the displayed headword (the fenced
          # CLI/MCP renderers print it as-is), so `define eclypsans` reads
          # "via LiLa: eclypsans → eclipsans — A Latin Dictionary …".
          headword: via_lila ? "via #{via_bank(via_lila)}: #{via_lila}" : base_headword,
          key_raw: row.fetch(:key_raw),
          gloss: row.fetch(:gloss), body: row.fetch(:body),
          license: row.fetch(:license), license_class: row.fetch(:license_class),
          source_slug: row.fetch(:source_slug),
          citations: citations.map(&:last),
          senses: sense_views(senses, citations),
          reflexes: recon ? @reflex_views.for_entry(row.fetch(:entry_row_id)) : [],
          withdrawn: row[:withdrawn] ? true : false,
          via_lila: via_lila,
          crossrefs: page_part(:crossrefs, id, []) { crossrefs_for(id) },
          etymons: @etymons.for_entry(id),
          facets: page_part(:facets, id, []) { facets_for(id) }
        )
      end

      # The entry's own facet pairs, read through the entry_id index
      # (migration 049) — the desk-commands rule: precompiled only. A keyed
      # rule's derived comparison keys (FacetMap.key_facet?) are a fold,
      # not an upstream claim, and stay off the card. Without
      # the index the pair table is never scanned: an entry that carries
      # annotations reads nil (unknown — the card says the index is
      # missing), one without them reads [] (nothing to project). A catalog
      # predating the surface (migration 046) reads [] throughout.
      def facets_for(entry_row_id)
        return [] unless @catalog.table_exists?(:entry_facets)
        return annotated?(entry_row_id) ? nil : [] unless entry_facet_index?

        @catalog[:entry_facets]
          .join(:entry_facet_values, id: Sequel[:entry_facets][:value_id])
          .where(Sequel[:entry_facets][:entry_id] => entry_row_id)
          .order(Sequel[:entry_facet_values][:facet], Sequel[:entry_facet_values][:value])
          .select_map([Sequel[:entry_facet_values][:facet], Sequel[:entry_facet_values][:value],
                       Sequel[:entry_facet_values][:ref]])
          .reject { |facet, _value, _ref| FacetMap.key_facet?(facet) }
          .map { |facet, value, ref| FacetView.new(facet: facet, value: value, ref: ref) }
      end

      def entry_facet_index?
        if @entry_facet_index.nil?
          @entry_facet_index = @catalog.indexes(:entry_facets).values.any? { |ix| ix[:columns] == %i[entry_id] }
        end
        @entry_facet_index
      end

      def annotated?(entry_row_id)
        !@catalog[:dictionary_entries].where(id: entry_row_id).exclude(annotations_json: nil).empty?
      end

      # P123-1: the entry's cross-references in entry order. The TO entry
      # was resolved at load (unique folded match); a target withdrawn
      # since reads unresolved. Pre-039 catalogs have no table — [].
      def crossrefs_for(entry_row_id)
        return [] unless crossrefs_table?

        crossref_dataset.where(Sequel[:dictionary_crossrefs][:dictionary_entry_id] => entry_row_id)
                        .order(Sequel[:dictionary_crossrefs][:seq])
                        .all
                        .map { |row| CrossrefView.new(**row) }
      end

      def crossref_dataset
        @catalog[:dictionary_crossrefs]
          .left_join(Sequel[:dictionary_entries].as(:target_entry),
                     id: Sequel[:dictionary_crossrefs][:to_entry_id], withdrawn: false)
          .select(Sequel[:dictionary_crossrefs][:kind], Sequel[:dictionary_crossrefs][:label],
                  Sequel[:dictionary_crossrefs][:target],
                  Sequel[:target_entry][:urn].as(:resolved_urn),
                  Sequel[:target_entry][:headword].as(:resolved_headword))
      end

      def crossrefs_table?
        @crossrefs_table = @catalog.table_exists?(:dictionary_crossrefs) if @crossrefs_table.nil?
        @crossrefs_table
      end

      # -- the LiLa variant-form fallback (P44-8) ----------------------------------

      # A Latin-eligible miss retries through the LiLa Lemma Bank: map the
      # queried form via LiLa's variant→canonical mapping, then look the
      # CANONICAL form up (Latin shelves), annotating each hit "<term> →
      # <canonical>". No LiLa tree, a non-Latin --lang, an unmapped form, or a
      # canonical form still absent from the shelf all yield no rows — an
      # honest miss, byte-identical to before when LiLa is absent. Returns
      # [rows, {entry_row_id => via note}, the first canonical form] — the
      # canonical form is what the ranking grades spellings against.
      def lila_rows(term, lang:, lect: nil, facets: nil, dictionary: nil)
        return [[], {}, term] unless lat_eligible?(lang) && latin_script?(term)

        resolver = lila or return [[], {}, term]
        canonicals = resolver.lookup(term).map(&:form).reject { |f| f.nil? || f.strip.empty? }
        # Dedupe by folded canonical, keeping the display spelling; skip a
        # canonical that folds back onto the term (LiLa knows the word but the
        # shelf simply lacks it — the honest miss).
        term_key = Nabu::Normalize.search_form(term, language: LILA_LANGUAGE)
        seen = {}
        canonicals.each do |canonical|
          key = Nabu::Normalize.search_form(canonical, language: LILA_LANGUAGE)
          next if key == term_key || seen.key?(key)

          seen[key] = canonical
        end

        via = {}
        rows = seen.values.flat_map do |canonical|
          found = entry_rows(Nabu::Normalize.query_forms(canonical),
                             lang: LILA_LANGUAGE, limit: nil, recon_only: false, lect: lect, facets: facets,
                             dictionary: dictionary)
          found.reject { |row| via.key?(row.fetch(:entry_row_id)) }.each do |row|
            via[row.fetch(:entry_row_id)] = "#{term} → #{canonical}"
          end
        end
        [rows.uniq { |row| row.fetch(:entry_row_id) }, via, seen.values.first || term]
      end

      # The Greek twin of #lila_rows (LiGre, the Greek lemma bank): a
      # Greek-script miss whose spelling is a written variant of a bank
      # lemma is looked up under the lemma's citation form. Returns [rows,
      # {entry_row_id => via note}, the first citation form, the bank's
      # records of the typed word (the miss answer when no row is found)].
      def ligre_rows(term, lang:, lect: nil, facets: nil, dictionary: nil)
        return [[], {}, term, []] unless grc_eligible?(lang) && greek_script?(term)

        resolver = ligre or return [[], {}, term, []]
        records = resolver.lookup(term)
        term_key = Nabu::Ligre.fold(term)
        canonicals = records.map(&:form).uniq { |form| Nabu::Ligre.fold(form) }
                                        .reject { |form| Nabu::Ligre.fold(form) == term_key }
        via = {}
        rows = canonicals.flat_map do |canonical|
          found = entry_rows(Nabu::Normalize.query_forms(canonical), lang: LIGRE_LANGUAGE, limit: nil,
                                                                     recon_only: false, lect: lect, facets: facets,
                                                                     dictionary: dictionary)
          found.reject { |row| via.key?(row.fetch(:entry_row_id)) }.each do |row|
            via[row.fetch(:entry_row_id)] = "#{term} → #{canonical}"
          end
        end
        [rows.uniq { |row| row.fetch(:entry_row_id) }, via, canonicals.first || term, records]
      end

      # Which lemma bank a via note came through: the Greek bank's notes
      # are written in Greek letters, LiLa's in Latin ones.
      def via_bank(note) = note.match?(/\p{Greek}/) ? "LiGre" : "LiLa"

      # -- script keys (the class note's three lanes) ------------------------------

      # The direct +rows+ joined by what the romanization keys and the
      # query-side transliterations reach; +matched+ ({entry row id =>
      # note}) gains a note, and +spelled+ the spelling the ranking grades
      # it by, for every entry only a key reached.
      def join_script_keys(rows, term, matched, spelled, **scope)
        seen = rows.to_h { |row| [row.fetch(:entry_row_id), true] }
        lanes = transliteration_rows(term, **scope) + romanization_rows(term, **scope)
        extra = lanes.filter_map do |row, note, spelling|
          id = row.fetch(:entry_row_id)
          next if seen.key?(id)

          seen[id] = true
          matched[id] = note
          spelled[id] = spelling if spelling
          row
        end
        rows + extra
      end

      # [[row, note, spelling]] for each query transliteration whose
      # script the term is written in, on the shelves of its romanized
      # language only.
      def transliteration_rows(term, **scope)
        QUERY_TRANSLITERATIONS.flat_map do |lane|
          next [] unless term.match?(lane.fetch(:script))

          roman = lane.fetch(:convert).call(term)
          note = "matched by the #{lane.fetch(:scheme)} transliteration of #{term}: #{roman}"
          entry_rows(Nabu::Normalize.query_forms(roman), limit: nil, shelf_language: lane.fetch(:shelf_language),
                                                         **scope).map { |row| [row, note, roman] }
        end
      end

      # [[row, note, nil]] for the entries whose romanization keys the term
      # meets — a Latin-letter term only, on a catalog carrying the key
      # facets. Every ROMANIZATION_LANES facet is probed by its strict key,
      # then (none answering) by its loose key; the note says in words
      # which key matched and names the entry's own spelling of it. No
      # spelling, so the ranking grades the headword against the term as
      # typed and a headword spelled as typed ranks before it.
      def romanization_rows(term, **scope)
        return [] unless latin_script?(term) && term.match?(/\p{L}/) && romanization_keys?

        strict, loose = Nabu::RomanizationKeys.keys(term).first
        return [] unless strict

        lanes = lane_ids(strict, 0)
        lanes = lane_ids(loose, 1) if lanes.empty?
        return [] if lanes.empty?

        spellings = romanizations_of(lanes.keys)
        entry_rows(nil, ids: lanes.keys, limit: nil, **scope).map do |row|
          facet = lanes.fetch(row.fetch(:entry_row_id))
          hit = matched_romanization(spellings.fetch([row.fetch(:entry_row_id), facet], []), strict, loose) || term
          [row, "#{ROMANIZATION_LANES.fetch(facet)}#{hit}", nil]
        end
      end

      # {entry row id => the first ROMANIZATION_LANES facet whose key
      # (+tier+ 0 strict, 1 loose) is +key+}.
      def lane_ids(key, tier)
        ROMANIZATION_LANES.keys.each_with_object({}) do |facet, out|
          key_entry_ids(FacetMap.key_facets(facet)[tier], key).each { |id| out[id] ||= facet }
        end
      end

      def matched_romanization(own, strict, loose)
        own.find { |value| Nabu::RomanizationKeys.strict(value) == strict } ||
          own.find { |value| Nabu::RomanizationKeys.loose(value) == loose }
      end

      def key_entry_ids(facet, key)
        values = @catalog[:entry_facet_values].where(facet: facet, value: key).select(:id)
        @catalog[:entry_facets].where(value_id: values).distinct.select_map(:entry_id)
      end

      # {[entry row id, facet] => its verbatim values}, over the
      # ROMANIZATION_LANES facets.
      def romanizations_of(ids)
        @catalog[:entry_facets]
          .join(:entry_facet_values, id: Sequel[:entry_facets][:value_id])
          .where(Sequel[:entry_facets][:entry_id] => ids,
                 Sequel[:entry_facet_values][:facet] => ROMANIZATION_LANES.keys)
          .select_map([Sequel[:entry_facets][:entry_id], Sequel[:entry_facet_values][:facet],
                       Sequel[:entry_facet_values][:value]])
          .group_by { |id, facet, _| [id, facet] }.transform_values { |rows| rows.map(&:last) }
      end

      def romanization_keys?
        if @romanization_keys.nil?
          @romanization_keys = @catalog.table_exists?(:entry_facet_values) && @catalog.table_exists?(:entry_facets)
        end
        @romanization_keys
      end

      # A Hebrew-script miss reaching an entry by another of the spellings
      # it lists (its "heads" annotation: Levy's and Krauss's entries name
      # every spelling, the first alone being the headword key — Krauss's
      # איפטיא, איפטייא, איפטייאה). The typed word is matched unpointed
      # against the listed spellings, whole; the scan reads the Hebrew and
      # Aramaic shelves' annotations on a miss only. [] when nothing lists it.
      def listed_spelling_rows(term, matched, spelled, **scope)
        return [] unless term.match?(HEBREW) && annotations_column?

        bare = Nabu::Normalize.nfc(term.unicode_normalize(:nfd).gsub(/\p{Mn}/, ""))
        quoted = JSON.generate(bare)
        ids = @catalog[:dictionary_entries]
              .join(:dictionaries, id: Sequel[:dictionary_entries][:dictionary_id])
              .where(Sequel[:dictionaries][:language] => SPELLING_LIST_LANGUAGES)
              .where(Sequel.like(Sequel[:dictionary_entries][:annotations_json],
                                 "%#{@catalog[:dictionary_entries].escape_like(quoted)}%"))
              .select_map([Sequel[:dictionary_entries][:id], Sequel[:dictionary_entries][:annotations_json]])
              .select { |_, json| Array(JSON.parse(json)["heads"]).include?(bare) }
              .map(&:first)
        return [] if ids.empty?

        rows = entry_rows(nil, ids: ids, limit: nil, **scope)
        rows.each do |row|
          matched[row.fetch(:entry_row_id)] = "matched by #{bare}, one of the spellings the entry lists"
          spelled[row.fetch(:entry_row_id)] = bare
        end
        rows
      end

      def annotations_column?
        if @annotations_column.nil?
          @annotations_column = @catalog.schema(:dictionary_entries).any? do |name, _|
            name == :annotations_json
          end
        end
        @annotations_column
      end

      # On a hit, the final he/aleph alternation's rows from the
      # dictionaries that hold nothing under the typed spelling (class
      # note, FINAL_ALTERNATION); their notes join +matched+/+spelled+.
      def alternation_joins(rows, term, matched, spelled, **scope)
        return [] unless term.match?(HEBREW)

        answered = rows.to_set { |row| row.fetch(:dictionary_slug) }
        notes = {}
        spellings = {}
        joined = final_alternation_rows(term, notes, spellings, **scope)
                 .reject { |row| answered.include?(row.fetch(:dictionary_slug)) }
        joined.each do |row|
          id = row.fetch(:entry_row_id)
          matched[id] = notes.fetch(id)
          spelled[id] = spellings.fetch(id)
        end
        joined
      end

      # A Hebrew-script miss retried with the final he/aleph alternated
      # (FINAL_ALTERNATION); +matched+ gains the note. [] when the term is
      # not Hebrew script, ends in neither letter, or the other spelling
      # is absent too.
      def final_alternation_rows(term, matched, spelled, **scope)
        return [] unless term.match?(HEBREW)

        other, reason = FINAL_ALTERNATION[term[-1]]
        return [] unless other

        spelling = "#{term[0...-1]}#{other}"
        rows = entry_rows(Nabu::Normalize.query_forms(spelling), limit: nil, **scope)
        note = "matched by the spelling #{spelling} (#{reason} of #{term})"
        rows.each do |row|
          matched[row.fetch(:entry_row_id)] = note
          spelled[row.fetch(:entry_row_id)] = spelling
        end
        rows
      end

      # -- ranking (config/define_ranking.yml) ---------------------------------------

      def ranked(rows, term:, via:, limit:, per_dictionary:, matched: {}, spelled: {})
        groups = @ranking.rank(rows, term: term, descendants: descendant_counts(rows), spelled: spelled)
        # The direct shelves' entries first, the kin shelves' after them.
        groups = groups.each_with_index.sort_by { |group, i| [group.rows.first[:kin] ? 1 : 0, i] }.map(&:first)
        capped = {}
        picked = groups.flat_map do |group|
          keep = per_dictionary ? group.rows.first(per_dictionary) : group.rows
          capped[group.dictionary_slug] = group.rows.size - keep.size if keep.size < group.rows.size
          keep.map { |row| [row, group] }
        end
        picked = picked.first(limit) if limit
        prefetch_parts(picked.flat_map do |row, group|
          [row, *group.supplements.fetch(row.fetch(:entry_row_id), [])].map { |entry| entry.fetch(:entry_row_id) }
        end)
        entries = picked.map do |row, group|
          supplements = group.supplements.fetch(row.fetch(:entry_row_id), []).map { |extra| build_result(extra) }
          build_result(row, via_lila: via[row.fetch(:entry_row_id)])
            .with(name: @ranking.name?(row), supplements: supplements, matched: matched[row.fetch(:entry_row_id)],
                  kin: row[:kin])
        end
        Lookup.new(entries: entries, overview: groups.map { |group| overview_line(group) },
                   total: groups.sum { |group| group.rows.size }, capped: capped,
                   matches: groups.flat_map { |group| group.rows.map { |row| row.merge(name: @ranking.name?(row)) } })
      end

      def overview_line(group)
        lead = group.rows.first
        glossed = group.rows.find { |row| !row[:gloss].to_s.strip.empty? }
        recon = lead.fetch(:language).end_with?("-pro")
        OverviewLine.new(dictionary_slug: group.dictionary_slug, dictionary_title: lead.fetch(:dictionary_title),
                         language: group.language,
                         headword: recon ? "*#{lead.fetch(:headword)}" : lead.fetch(:headword),
                         gloss: glossed ? glossed.fetch(:gloss) : DefineGroups.excerpt(lead),
                         gloss_from: glossed ? nil : "entry", entries: group.rows.size,
                         names: group.rows.count { |row| @ranking.name?(row) })
      end

      # Recorded descendants per matched entry (the most_descendants_first_on_reconstructions
      # key), one grouped read on the indexed entry id; {} off the shelf.
      def descendant_counts(rows)
        return {} if rows.size < 2 || !@catalog.table_exists?(:dictionary_reflexes)

        @catalog[:dictionary_reflexes]
          .where(dictionary_entry_id: rows.map { |row| row.fetch(:entry_row_id) })
          .group_and_count(:dictionary_entry_id)
          .as_hash(:dictionary_entry_id, :count)
      end

      # Every form the LiLa dump holds is Latin script (checked over the
      # whole 2026-10-19 dump), so a word carrying a letter of any other
      # script cannot map: the fallback skips it before the dump loads
      # (a Greek miss paid the 72 MB parse for nothing).
      def latin_script?(term)
        !term.to_s.match?(/[^\p{Latin}\P{L}]/)
      end

      # LiLa is Latin-only: fall back when the query is unconstrained (a bare
      # `define <form>` carries no language) or --lang names Latin.
      def lat_eligible?(lang)
        lang.nil? || Nabu::Query::LanguageAliases.variants(lang.to_s).include?(LILA_LANGUAGE)
      end

      # LiGre is Greek-only: the lat_eligible? shape for grc.
      def grc_eligible?(lang)
        lang.nil? || Nabu::Query::LanguageAliases.variants(lang.to_s).include?(LIGRE_LANGUAGE)
      end

      # Greek letters (with their marks), nothing of another script.
      def greek_script?(term)
        term.to_s.match?(/\p{Greek}/) && !term.to_s.match?(/[^\p{Greek}\P{L}]/)
      end

      # The Greek bank through its precompiled lane only (class note on
      # +ligre+): a lane not fresh is skipped with one honest line.
      def ligre
        return @ligre unless @ligre == :auto

        shelf = form_tables
        @ligre = if shelf.nil?
                   Nabu::Ligre.load_default
                 else
                   shelf.resolver(LIGRE_LANGUAGE).tap do |table|
                     state = table ? :fresh : shelf.status(LIGRE_LANGUAGE)
                     unless %i[fresh no_source].include?(state)
                       @hints << FormTables.unbuilt_skip_hint(LIGRE_LANGUAGE, state,
                                                              moved: shelf.moved(LIGRE_LANGUAGE))
                     end
                   end
                 end
      end

      # Feature-detect + memoize the resolver (class note). :auto loads it from
      # canonical/lila; a genuine parse error surfaces, an absent tree is nil.
      def lila
        return @lila unless @lila == :auto

        @lila = tabled(LILA_LANGUAGE) { Nabu::Lila.load_default }
      end

      # The precompiled lane for +lane+ when the shelf holds it fresh; else
      # the whole-file resolver (the shelf's own fallback, or the block's
      # load_default without a shelf), noting the fallback when it loaded
      # anything — the desk law's honest hint, never a silent slow path.
      def tabled(lane)
        shelf = form_tables
        return yield if shelf.nil?

        table = shelf.resolver(lane)
        return table if table

        loaded = shelf.fallback(lane)
        @hints << FormTables.fallback_hint(lane, shelf.status(lane), moved: shelf.moved(lane)) if loaded
        loaded
      end

      def form_tables
        return @form_tables unless @form_tables == :auto

        @form_tables = FormTables.load_default
      end

      # -- the nabu-data form→lemma expansion (P51-W6) -----------------------------

      # The folded query forms of every lemma the published table maps the
      # queried form to. Scope mirrors the P48-r1 rule (IAST/ASCII-shaped
      # terms only) plus the LiLa-style language gate, so a Greek/Han query
      # or an explicit non-Sanskrit --lang never pays the table load. An
      # absent table (any box before the owner's first `nabu sync
      # nabu-data`) yields [] — byte-identical behavior.
      def form_lemma_variants(term, lang:)
        return [] unless san_eligible?(lang) && term.match?(SANSKRIT_IASTISH)

        resolver = form_lemma or return []
        resolver.lookup(term).flat_map { |candidate| Nabu::Normalize.query_forms(candidate.lemma) }
      end

      # The table is Sanskrit-only: expand when the query is unconstrained
      # or --lang names Sanskrit (the lat_eligible? shape).
      def san_eligible?(lang)
        lang.nil? || Nabu::Query::LanguageAliases.variants(lang.to_s).include?(FORM_LEMMA_LANGUAGE)
      end

      # Feature-detect + memoize the table (:auto → canonical/nabu-data;
      # absent tree is nil, the lila contract).
      def form_lemma
        return @form_lemma unless @form_lemma == :auto

        @form_lemma = tabled(FORM_LEMMA_LANGUAGE) { Nabu::FormLemma.load_default }
      end

      # -- the nabu-data verb-lemma expansion (P54-3) ------------------------------

      # The folded query forms of every paradigm lemma the published table
      # maps the queried tense stem to. The lemma's own ༼…༽ notation is
      # expanded BEFORE folding (84 published Lemma cells are bracketed —
      # the notation must never leak into a shelf key). Scope mirrors the
      # form_lemma lane: a shape gate plus the language gate, so a
      # non-Tibetan query or an explicit non-Tibetan --lang never pays the
      # table load. An absent table yields [] — byte-identical behavior.
      def verb_lemma_variants(term, lang:)
        return [] unless tibetan_eligible?(lang) && term.match?(TIBETAN_SHAPED)

        resolver = verb_lemma or return []
        resolver.lookup(term)
                .flat_map { |candidate| Nabu::VerbLemma.expand(candidate.lemma) }.uniq
                .flat_map { |lemma| Nabu::Normalize.query_forms(lemma) }
      end

      # The table is Tibetan-only: expand when the query is unconstrained
      # or --lang names a Tibetan subtag (the san_eligible? shape, three
      # subtags wide).
      def tibetan_eligible?(lang)
        lang.nil? || Nabu::Query::LanguageAliases.variants(lang.to_s).intersect?(VERB_LEMMA_LANGUAGES)
      end

      # Feature-detect + memoize the table (:auto → canonical/nabu-data;
      # absent tree is nil, the lila/form_lemma contract), through the
      # precompiled lane when it is fresh: the Wylie shape gate admits any
      # word in Latin letters, so the whole-file read cost every such query.
      def verb_lemma
        return @verb_lemma unless @verb_lemma == :auto

        @verb_lemma = tabled(Nabu::VerbLemma::LANGUAGE) { Nabu::VerbLemma.load_default }
      end

      # -- resolution --------------------------------------------------------------

      # [[sense seq or nil, CitationView]] in entry order; +senses+ is the
      # entry's {seq => sense row} (#senses_of).
      def resolve_citations(entry_row_id, senses = {})
        columns = %i[urn_raw cts_work citation label]
        columns << :sense_seq if senses_table?
        rows = page_part(:citations, entry_row_id, []) do
          @catalog[:dictionary_citations]
            .where(dictionary_entry_id: entry_row_id)
            .order(:seq)
            .select(*columns)
            .all
        end
        paged = paged?(entry_row_id)
        editions = paged ? @page[:editions] : {}
        existing = paged ? @page[:existing] : nil
        with_previous(rows).map do |row|
          resolved = resolve(row, editions, existing: existing)
          scan = @scan_resolver.anchor(row.fetch(:label)) if resolved.nil? && @scan_resolver
          seq = row[:sense_seq]
          [seq, CitationView.new(label: row.fetch(:label), urn_raw: row.fetch(:urn_raw),
                                 resolved_urn: resolved, scan: scan, sense: senses[seq]&.fetch(:path),
                                 miss: resolved ? nil : miss_class(row, editions))]
        end
      end

      # Why +row+ did not resolve (CitationView#miss); +editions+ is the
      # cache #resolve has just filled for its work.
      def miss_class(row, editions)
        work = row.fetch(:cts_work)
        return :unparsed if work.nil?
        return :work_not_held if (editions[work] ||= editions_of(work)).empty?
        return :unparsed if row.fetch(:citation).nil?

        :passage_not_found
      end

      # The entry's senses as {seq => row}, in seq order; {} on a catalog
      # predating migration 071 or for a shelf that reads no senses.
      def senses_of(entry_row_id)
        return {} unless senses_table?

        @catalog[:dictionary_senses].where(dictionary_entry_id: entry_row_id).order(:seq)
                                    .select(:seq, :label, :path, :level, :gloss).all
                                    .to_h { |row| [row.fetch(:seq), row] }
      end

      def sense_views(senses, citations)
        grouped = citations.group_by(&:first)
        senses.map do |seq, row|
          SenseView.new(label: row[:label], path: row.fetch(:path), level: row.fetch(:level), gloss: row[:gloss],
                        citations: grouped.fetch(seq, []).map(&:last))
        end
      end

      def senses_table?
        if @senses_table.nil?
          @senses_table = @catalog.table_exists?(:dictionary_senses) &&
                          @catalog.schema(:dictionary_citations).any? { |column, _| column == :sense_seq }
        end
        @senses_table
      end

      # +existing+: the live passage urns among the candidates, when the
      # page read them already (DefinePage); nil reads them here.
      def resolve(row, editions, existing: nil)
        work = row.fetch(:cts_work)
        citation = row.fetch(:citation)
        return nil if work.nil?

        edition_urns = (editions[work] ||= editions_of(work))
        return nil if edition_urns.empty?
        # Document-grain honesty (P17-4): a held work cited WITHOUT a
        # passage citation resolves to the document itself when the work is
        # keyed by its own nabu document urn (MW → GRETIL; Mn./Pāṇ. cite at
        # document grain by design). CTS works keep the old nil — a bare
        # work reference there names an abstract work, not a show-able doc.
        return document_urn?(work) ? edition_urns.first : nil if citation.nil?

        # Every form in the original-language editions before any form in
        # an English translation: a lexicon cites the source text, so a
        # translation answers only when no original edition holds the place.
        forms = candidate_forms(work, citation, previous: row[:previous])
        originals, translations = edition_urns.partition { |urn| !translation?(urn) }
        candidates = [originals, translations].flat_map do |urns|
          forms.flat_map { |form| urns.map { |urn| "#{urn}:#{form}" } }
        end
        existing ||= @catalog[:passages]
                     .where(urn: candidates, withdrawn: false)
                     .select_map(:urn).to_set
        found = candidates.find { |urn| existing.include?(urn) }
        return found if found

        # P34-4: a HELD document-urn work whose page probe missed still
        # resolves — to the document. TLS cites kanripo texts by
        # (juan, page) whose pagination only sometimes matches the held
        # edition's anchors; the text-grain claim stays honest when the
        # page does not. CTS works keep the old nil (an abstract work,
        # not a show-able doc).
        document_urn?(work) ? edition_urns.first : nil
      end

      # A cts_work that IS an in-catalog document urn (urn:nabu:… — the MW
      # → GRETIL shape) versus a CTS work prefix that documents extend with
      # an edition token.
      def document_urn?(work)
        work.start_with?("urn:nabu:")
      end

      # Candidate citation forms: document-urn works probe the exact
      # citation then the pada suffixes (P17-4 — GRETIL verse editions cite
      # quarter/half-verses: RV 5.086.05 lives as 5.086.05a/05c; a bounded
      # variant of the citation_forms fallback, tried in order so an exact
      # verse always wins). CTS works keep the classical chapter/section
      # fallback.
      #
      # A CTS work's candidates, in order (each tried in every edition
      # before the next; the exact form first, so an edition that holds the
      # cited passage always wins), read from a study of the citations
      # that named a held work and still missed:
      # - the citation, then its chapter/section fallback (#citation_forms);
      # - its first section: a chapter cited where the edition numbers
      #   sections (Th. 4.87 → 4.87.1; Livy, Cicero's letters, Plutarch);
      # - a continuation: a citation with fewer parts than the previous one
      #   of the same work in the entry continues it ("Hdt. 7.134, cf. 137"
      #   → 7.137; "Il. 5.34, 402" → 5.402), and its first section;
      # - the reference without a work-name token Lewis & Short writes into
      #   it ("Orat..3.36.145" → 3.36.145);
      # - a Bekker reference's page and column without the line (Arist.
      #   1104a3 → 1104a), for an edition divided by column.
      def candidate_forms(work, citation, previous: nil)
        return [citation, *%w[a b c d].map { |pada| "#{citation}#{pada}" }] if document_urn?(work)

        continued = continuation(citation, previous)
        stripped = citation.sub(WORK_TOKEN, "")
        stripped = nil if stripped == citation || stripped.empty?
        forms = citation_forms(citation, work) + ["#{citation}.1"]
        forms += [continued, "#{continued}.1"] if continued
        forms += citation_forms(stripped, work) + ["#{stripped}.1"] if stripped
        forms += [citation, continued, stripped].compact.filter_map { |form| form[BEKKER_COLUMN, 1] }
        forms.uniq
      end

      # +citation+ continued from +previous+ (the prior citation of the same
      # work in the entry) when it has fewer parts: the previous one's
      # leading parts stand before it. nil otherwise.
      def continuation(citation, previous)
        return nil if previous.nil?

        parts = citation.split(".")
        before = previous.split(".")
        return nil unless parts.length < before.length && citation.match?(/\A[\d.]+[a-z]?\z/)

        (before.first(before.length - parts.length) + parts).join(".")
      end

      # +rows+ (one entry's citations in order) each with :previous, the
      # citation of the last earlier row citing the same work.
      def with_previous(rows)
        last = {}
        rows.map do |row|
          work = row[:cts_work]
          merged = row.merge(previous: work && last[work])
          last[work] = row[:citation] if work && row[:citation]
          merged
        end
      end

      # The citation as cited, then — for 3+-part citations — the classical
      # chapter/section double-citation fallback: "Cic. Off. 1, 2, 4" is
      # book 1, chapter 2, CONTINUOUS section 4, and Perseus editions cite
      # book.section, so 1.2.4 falls back to 1.4 (first, last). Tried only
      # when the full form matches nothing, so a genuinely 3-level edition
      # always wins with the exact citation.
      #
      # Not every three-part citation counts its sections through the book.
      # A section number below its chapter's cannot be continuous (every
      # chapter holds at least one section), so 1.9.2 gets no 1.2. And the
      # works in WITHIN_CHAPTER count the section inside its chapter: their
      # fallback is the chapter itself where the held editions number
      # chapters (Gellius), or none where they number something else
      # (Josephus).
      def citation_forms(citation, work = nil)
        parts = citation.split(".")
        return [citation] if parts.length < 3

        within = WITHIN_CHAPTER.find { |prefix, _| work&.start_with?(prefix) }&.last
        return [citation, parts[0..-2].join(".")] if within == :chapter
        return [citation] if within == :none || continuous_impossible?(parts)

        [citation, "#{parts.first}.#{parts.last}"]
      end

      # A chapter and section the continuous-section reading cannot hold:
      # the section number (last) below the chapter number (second last).
      def continuous_impossible?(parts)
        chapter, section = parts.last(2)
        return false unless chapter.match?(/\A\d+\z/) && section.match?(/\A\d+\z/)

        section.to_i < chapter.to_i
      end

      # Live editions of +work+, original language first (translations are a
      # last resort — a lexicon cites the source text), then urn order for
      # determinism. A document-urn work (P17-4) has exactly itself as its
      # edition when the document is live.
      def editions_of(work)
        return @catalog[:documents].where(urn: work, withdrawn: false).select_map(:urn) if document_urn?(work)

        rows = @catalog[:documents]
               .where(Sequel.like(:urn, "#{work.gsub(/[%_]/) { |ch| "\\#{ch}" }}.%"))
               .where(withdrawn: false)
               .select_map(%i[urn language])
        ordered_editions(rows)
      end

      # Edition urns, original language first then urn order; the English
      # translations among them are remembered (#translation?).
      def ordered_editions(rows)
        @translations ||= Set.new
        rows.each { |urn, language| @translations << urn if language == "eng" }
        rows.sort_by { |urn, language| [language == "eng" ? 1 : 0, urn] }.map(&:first)
      end

      def translation?(urn) = @translations&.include?(urn) || false
    end
  end
end

# Every public reader method folds as the store it reads was built
# (Store::FoldVersion: the old rules on a library the rebuild has not
# rewritten yet). Prepended last, over the finished class.
Nabu::Query::Define.prepend(Nabu::Store::FoldVersion.scope(:@catalog))
