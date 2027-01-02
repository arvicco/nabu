# frozen_string_literal: true

# EAGER, deliberately: String#unicode_normalize defers requiring the stdlib's
# tables to its first call. A many-hour sync's first nfc happens at the
# fetch→load boundary, hours in — where a resource-exhausted process turns
# the deferred require into a bogus `cannot load such file` LoadError
# (2026-07-20 kanripo incident). Load the tables while the process is young.
require "unicode_normalize/normalize"

require_relative "deva"
require_relative "cyrl"
require_relative "hani"
require_relative "jpn"
require_relative "xct"

module Nabu
  # Text normalization at the adapter boundary. Nabu stores text as UTF-8 NFC
  # internally; upstream sources vary (decomposed accents, precomposed, mixed).
  # Normalize once here, never downstream.
  module Normalize
    # Raised when input is not valid UTF-8 and therefore cannot be normalized.
    # The offending byte sequence is included so a regression fixture can be
    # captured from the error.
    class EncodingError < Nabu::Error; end

    # Return the UTF-8 NFC-normalized form of +str+. Raises
    # Nabu::Normalize::EncodingError if the bytes are not valid UTF-8.
    def self.nfc(str)
      utf8 = str.encoding == Encoding::UTF_8 ? str : str.encode(Encoding::UTF_8)
      unless utf8.valid_encoding?
        raise EncodingError,
              "input is not valid UTF-8: #{str.b.inspect}"
      end

      utf8.unicode_normalize(:nfc)
    rescue ::EncodingError => e
      # Re-tag transcoding failures (bytes tagged as another encoding that cannot
      # map cleanly to UTF-8) as our own error type.
      raise EncodingError, "input is not valid UTF-8: #{str.b.inspect} (#{e.message})"
    end

    # == The fold version — the query folds the way its store was built
    #
    # The fold rules changed (version 2: the Brahmic marks kept, the
    # Quechua kept letters, the index tokenizer counting marks as word
    # characters). A library is folded once, when it is built: its index
    # forms, dictionary and lemma keys and full-text tokenizer all carry
    # the rules of the build that wrote them, and until a full rebuild
    # rewrites them the OLD rules must fold every query that reads them —
    # and every row a sync writes into them — or a word found before the
    # change would be missed. So the rules are versioned: each store
    # records the version it was built with (Store::FoldVersion, the
    # database file's user_version; a store without the record is version
    # 1), the library openers adopt it for the process (.fold_version=),
    # and a reader may scope a version to a block (.with_fold_version).
    # Version 1 is kept as a frozen copy (.legacy_fold?): the plain \p{Mn}
    # strip, no kept letters, the old tokenizer. Outside any store (a bare
    # call) the current version folds. Bump FOLD_VERSION with every change
    # to the fold rules that moves an index form, and keep the rules of the
    # version before it behind .legacy_fold? until no store holds it.
    # const: the fold rules' version (a code fact, not a census)
    FOLD_VERSION = 2
    # const: the version a store without a recorded version was built with
    LEGACY_FOLD_VERSION = 1
    @fold_version = FOLD_VERSION

    # The fold version in effect: a block's scope (.with_fold_version),
    # else the process's (.fold_version=), else FOLD_VERSION.
    def self.fold_version = Thread.current[:nabu_fold_version] || @fold_version

    # Set the process's fold version (the library openers, from the store
    # they open: Store::FoldVersion.adopt!).
    def self.fold_version=(version)
      @fold_version = checked_fold_version(version)
    end

    # Run the block under fold +version+ (this thread only), restoring the
    # previous scope after.
    def self.with_fold_version(version)
      previous = Thread.current[:nabu_fold_version]
      Thread.current[:nabu_fold_version] = checked_fold_version(version)
      yield
    ensure
      Thread.current[:nabu_fold_version] = previous
    end

    # True when the legacy (version 1) rules are in effect.
    def self.legacy_fold? = fold_version < FOLD_VERSION

    def self.checked_fold_version(version)
      return version if version.is_a?(Integer) && version.between?(LEGACY_FOLD_VERSION, FOLD_VERSION)

      raise ArgumentError,
            "unknown fold version #{version.inspect} (this code folds #{LEGACY_FOLD_VERSION}..#{FOLD_VERSION})"
    end
    private_class_method :checked_fold_version

    # The Brahmic scripts (the abugidas descended from Brahmi, South and
    # Southeast Asia, Tibet and the Indonesian islands), whose nonspacing
    # marks are letters — see .fold_diacritics. The whole family is listed,
    # held or not, so a script that arrives later folds right at once.
    # census: 2027-01-02 — the Brahmic-derived scripts of Unicode 15.1.
    LETTER_MARK_SCRIPTS = %w[
      Devanagari Bengali Gurmukhi Gujarati Oriya Tamil Telugu Kannada Malayalam Sinhala
      Thai Lao Tibetan Myanmar Khmer Tai_Tham Tai_Viet New_Tai_Lue Tai_Le Ahom
      Balinese Javanese Sundanese Batak Buginese Makasar Rejang Lepcha Limbu Chakma Cham
      Tagalog Hanunoo Buhid Tagbanwa Kawi Brahmi Kharoshthi Grantha Sharada Siddham Tirhuta
      Modi Takri Dogra Kaithi Khojki Khudawadi Mahajani Newa Nandinagari Bhaiksuki Marchen
      Zanabazar_Square Soyombo Masaram_Gondi Gunjala_Gondi Dives_Akuru Syloti_Nagri
      Saurashtra Meetei_Mayek Phags_Pa
    ].freeze
    # A nonspacing mark the generic fold strips: any \p{Mn} but a letter of
    # LETTER_MARK_SCRIPTS.
    STRIPPED_MARK = /[\p{Mn}&&[^#{LETTER_MARK_SCRIPTS.map { |script| "\\p{#{script}}" }.join}]]/

    # Bare mark strip (the generic fold primitive). Decompose to NFD, drop
    # every nonspacing combining mark (\p{Mn} — Greek accents, breathings,
    # iota subscript, dialytika; Latin accents; Cyrillic titlo U+0483 and
    # palatalization U+0484; IAST dots and macrons; Hebrew and Arabic
    # points), recompose to NFC. The result keeps bare letters so a
    # diacritic-insensitive query matches regardless of the marks the
    # source carried.
    #
    # EXCEPT the marks of the Brahmic scripts (LETTER_MARK_SCRIPTS): there a
    # nonspacing mark is a letter, not a diacritic — a dependent vowel sign
    # (Tamil ீ U+0BC0, Devanagari ु U+0941), a virama (Tamil ் U+0BCD), an
    # anusvara, a nukta, a Tibetan subjoined consonant, a Thai tone mark.
    # Stripping them merged distinct words (Tamil நீதி "justice" and நதி
    # "river" were one key; 691 headword keys of the Madras Tamil Lexicon
    # collided so). Only marks whose Script property is one of those scripts
    # are kept; a mark of Script Inherited written over such a letter (the
    # Vedic accents U+0951/U+0952, U+1CD0…) is still stripped — an accent
    # there, as in Greek. Sanskrit and the Tibetan languages are transcoded
    # to IAST/EWTS first (SCRIPT_NEUTRALIZATIONS) and the transcode is then
    # folded by .fold_all_marks, the strip without the exception, so their
    # index forms are unchanged: a mark the transcoder does not map (the
    # Tibetan emphasis marks U+0F35/U+0F37, the Devanagari nukta) still
    # falls away there, as before.
    #
    # Why this lives in application code and not in the FTS5 tokenizer: the
    # index's `unicode61 remove_diacritics 2` provably does NOT fold precomposed
    # polytonic Greek (SQLite 3.53.2 and 3.54.1 leave ά/ῆ/ἀ/ῃ untouched — it only strips a
    # handful of *combining* marks, and only when the text is already NFD;
    # perispomeni/breathings/iota-subscript are never removed). Our corpus is
    # stored NFC, so the tokenizer alone cannot deliver Greek diacritic-insensitive
    # search. Folding application-side is the reliable mechanism.
    #
    # Under the LEGACY fold version (see FOLD_VERSION) the strip takes every
    # \p{Mn}, as it did before the exception.
    def self.fold_diacritics(str)
      mark = legacy_fold? ? /\p{Mn}/ : STRIPPED_MARK
      nfc(str).unicode_normalize(:nfd).gsub(mark, "").unicode_normalize(:nfc)
    end

    # The mark strip without the Brahmic exception: every \p{Mn} dropped.
    # The fold of a transcoded (SCRIPT_NEUTRALIZATIONS) language's
    # transcode, whose own script marks the transcoder already spelled out.
    def self.fold_all_marks(str)
      nfc(str).unicode_normalize(:nfd).gsub(/\p{Mn}/, "").unicode_normalize(:nfc)
    end

    # == The per-language search-form rule table (P6-4; conventions.md §9)
    #
    # Extra folds applied ON TOP of the generic fold (downcase + mark strip),
    # keyed by the primary language subtag ("grc-Grek" → "grc"). Languages not
    # listed — got, san, chu, orv, and anything unknown — get the generic fold
    # only, the conservative baseline (rationale + open questions documented
    # in conventions.md §9):
    #
    #   grc  final-sigma normalization ς→σ, so word-internal vs word-final
    #        sigma never splits a search (TLG Beta Code encodes both as one
    #        letter "S"). Iota subscript already falls to the Mn strip.
    #   lat  v→u and j→i, the classical-orthography merge every major Latin
    #        search tool performs (PHI: "not case-sensitive, nor does it
    #        distinguish i from j or u from v").
    #   akk/sux  the cuneiform-transliteration fold (P10-1): sign-join
    #        punctuation (. and -) and determinative braces ({d}, {ki}) open
    #        to spaces, so every sign reading becomes its own searchable
    #        token; subscript index digits (₂ ₃ … and ₓ) normalize to ASCII
    #        (ZI₃ → zi3). Strictly per-codepoint (tr only — no squeeze/strip)
    #        so fold_with_map's char-by-char equality holds; the resulting
    #        double/leading/trailing spaces are FTS-invisible (unicode61
    #        treats separator runs as one). š/ṣ/ṭ and vowel macrons fall to
    #        the generic mark strip. Trade-off documented in conventions.md
    #        §9: a determinative sits as its own token between the signs it
    #        classifies.
    #   sl   Bohorič long s ſ→s (P13-9): plain downcase leaves U+017F alone
    #        (only Unicode FULL case folding maps it to s), so without this
    #        rule every pre-19th-c. Slovene word containing ſ is unfindable
    #        by a modern query. Exactly the grc ς→σ situation: one letter,
    #        two positional glyphs. Bohorič digraphs (zh=č, ſh=š) are NOT
    #        rewritten — that is orthographic modernization, an enrichment,
    #        not a fold; haček letters fall to the generic mark strip.
    #   ang  æ→"ae", þ→"th", ð→"th" (P12-3): the ASCII transliterations a
    #        user actually types, and Bosworth-Toller's own alphabetization —
    #        B-T interfiles þ/ð as ONE letter and its dump's <sort> field
    #        folds æ to "ae" and buckets ð/þ identically (æðele → "aetþele",
    #        þing → "tþing"). ð→"d" was rejected: it would split the pair
    #        B-T unifies. Vowel length (á, ǣ) falls to the generic mark
    #        strip. gsub, not tr — these are 1→2 expansions (fold_with_map
    #        handles non-length-preserving folds; downcase runs first, so
    #        Æ/Þ/Ð reach the rule lowercased).
    CUNEIFORM_FOLD = ->(str) { str.tr("₀₁₂₃₄₅₆₇₈₉ₓ", "0123456789x").tr("{}.-", "    ") }
    private_constant :CUNEIFORM_FOLD

    OLD_ENGLISH_FOLD = ->(str) { str.gsub(/[æþð]/, "æ" => "ae", "þ" => "th", "ð" => "th") }
    private_constant :OLD_ENGLISH_FOLD

    #   gem/ine/sla/itc/iir  the reconstruction/proto fold (P14-10, extended
    #        P17-3): modifier-letter superscripts ʰ (U+02B0) → h, ʷ (U+02B7)
    #        → w — the phonetic marks of aspirates and labiovelars
    #        (*bʰewgʰ-, *gʷʰew-) — plus, from the P17-3 shelf census, ˢ
    #        (U+02E2) → s and ᶻ (U+1DBB) → z (Proto-Indo-Iranian sibilant
    #        clusters: *adᶻdʰáH, *witˢtás; ˢ ×12, ᶻ ×9 measured) and the
    #        glottal-stop letter ˀ (U+02C0) → "" (Proto-Balto-Slavic
    #        laryngeal notation, *wárˀnāˀ, ×310 in headwords — dropped
    #        entirely: no ASCII typist spells it; gsub 1→0,
    #        fold_with_map-safe because the character contributes nothing).
    #        The original census of all 13,053 sla-pro/ine-pro/gem-pro
    #        headwords found ʰ/ʷ as the ONLY Lm letters there; the four
    #        P17-3 extracts add ˢ/ᶻ/ˀ, and Proto-West Germanic (gmw-pro)
    #        carries none — measured — so "gmw" deliberately has no key
    #        (generic fold suffices; ine-bsl-pro folds under "ine" via
    #        primary subtag). The generic fold does NOT touch Lm, so an
    #        ASCII typist's "bhewgh" could never reach *bʰewgʰ- without
    #        this rule. Scoped to the reconstruction pseudo-languages only —
    #        no attested corpus carries those collective codes.
    PROTO_FOLD = ->(str) { str.tr("ʰʷˢᶻ", "hwsz").gsub("ˀ", "") }
    private_constant :PROTO_FOLD

    #   egy  the Egyptological-transliteration fold (P28-1), argued from a
    #        census of all 35,052 AED headwords: the alef ꜣ (U+A723,
    #        ×12,753; Ꜣ U+A722 ×284 reaches it via downcase) and the ain ꜥ
    #        (U+A725 ×6,451; Ꜥ U+A724 ×357) are base letters with NO
    #        decomposition — the generic fold leaves them, and no ASCII
    #        keyboard carries them — folded to "a", the vocalic reading
    #        Egyptologists type (ꜥꜣ → "aa"). ʾ (U+02BE MODIFIER LETTER
    #        RIGHT HALF RING, ×1,036) is Lm like the proto superscripts:
    #        dropped entirely (gsub 1→0, fold_with_map-safe). Everything
    #        else measured in the headword inventory (ḥ ḫ ẖ š ṯ ḏ ṱ and
    #        the semivowel breve U+032F / macron-below U+0331) decomposes
    #        and falls to the generic Mn strip; the yod is spelled j
    #        upstream, so no rule. The lone editorial 〈 〉 pair (×1) is
    #        punctuation, deliberately unruled. Keyed by primary subtag,
    #        so the papyri egy-Egyd passages refold under it — their
    #        Demotic transliteration carries the same letter inventory.
    EGYPTIAN_FOLD = ->(str) { str.tr("ꜣꜥ", "aa").gsub("ʾ", "") }
    private_constant :EGYPTIAN_FOLD

    #   lzh/och  the Han variant fold (P37-2): trad↔simp↔z-variant codepoints
    #        collapse to ONE traditional skeleton (說/説/说 → 說), per the
    #        GENERATED Nabu::Hani table derived from the held Unihan
    #        Variants data — kTraditionalVariant/kSimplifiedVariant/kZVariant
    #        ONLY (semantic variants are different words; folding them is a
    #        lie). Canonical form = the traditional codepoint (what
    #        kanripo/cbeta store); resolution rule, refusal censuses and
    #        provenance on Nabu::Ops::HaniFoldBuilder + lib/nabu/hani.rb's
    #        header; regenerate with `rake fold:hani`. Keyed lzh (the
    #        kanripo/cbeta/suttacentral corpora) and och (Baxter-Sagart/TLS
    #        dictionary headwords) — deliberately NOT zho/ja: the unihan
    #        shelf's own headwords stay byte-literal (the query union reaches
    #        both spellings), and Japanese text keeps its shinjitai (値段
    #        stays 値段). Per-codepoint 1→1 (String#tr), fold_with_map-safe.
    #   cop  Coptic (P17-1): delete the morphological divider ⳿ (U+2CFF,
    #        category Po — an editorial mark attached to its letter, e.g.
    #        ⲙⲏⲣ⳿, not text). It is the ONLY non-Mn editorial mark the
    #        fixture census found in the diplomatic layer: the supralinear
    #        strokes and overlines (U+0304/0305/0307/0308, U+FE24–FE26
    #        combining half marks) are all Mn and fall to the generic strip
    #        (the improvements §2.2 "supralinear strokes" question,
    #        answered; conventions §9). 1→0 deletion — fold_with_map
    #        handles chars that fold away entirely.
    HAN_FOLD = ->(str) { Hani.fold(str) }
    private_constant :HAN_FOLD

    #   ara/fas  the Arabic-script fold (P41-3), one shared rule censused
    #        against the OpenITI fixtures. What the generic fold ALREADY
    #        does (pinned, not re-ruled): hamza-alefs أ/إ/آ/ؤ/ئ canonically
    #        decompose, so NFD + Mn strip folds them bare (أ→ا …); tashkeel
    #        (U+064B–0652) and the superscript alef (U+0670) are Mn and
    #        strip. The rule adds what it cannot reach:
    #        - alef wasla ٱ (U+0671, no decomposition) → ا (censused ×0 in
    #          the fixtures; carried for the Quranic orthography the corpus
    #          at large holds — packet-directed)
    #        - alef maqsura ى → ي: the fixtures spell the SAME word both
    #          ways (فى ×69 vs في ×53; the 0646 metadata writes the author's
    #          nisba الخونجى AND الخونجي) — upstream is internally
    #          inconsistent, so the fold is mandatory
    #        - farsi yeh ی (U+06CC) → ي, keheh ک (U+06A9) → ك: the P41-g
    #          cross-language pair — Persian files carry ONLY ی/ک, Arabic
    #          files ONLY ي/ك, so both collapse to the Arabic skeleton (the
    #          lower codepoints) and either keyboard finds either language
    #        - taa marbuta ة → ه (Arabic-search practice; the Persian
    #          fixture itself writes the Arabic loan وولاة with ة where
    #          native Persian orthography writes ه)
    #        - ZWNJ (U+200C, Cf) → space, the cuneiform precedent: each
    #          member of a Persian compound (می‌دانی) becomes its own
    #          searchable token; separator runs are FTS-invisible. A
    #          fused-typed query (میدانم) does not match — accepted,
    #          documented in conventions §9
    #        - tatweel ـ (U+0640, Lm) dropped entirely — elongation, never
    #          phonemic (the metadata Hijri marker هـ; 1→0 delete,
    #          fold_with_map-safe)
    #        Arabic-Indic digits (U+0660–0669, U+06F0–06F9) deliberately
    #        have NO rule: censused ×0 across all six fixtures (the fused
    #        footnote digits — حديث2 — are ASCII already). Persian-only
    #        letters پ چ ژ گ stay: no Arabic counterpart to fold to.
    ARABIC_FOLD = ->(str) { str.tr("ٱىیکة‌", "اييكه ").delete("ـ") }
    private_constant :ARABIC_FOLD

    # jpn (P38-4): the Japanese kyūjitai↔shinjitai reform fold. Old and new
    # forms collapse to the shared traditional skeleton hani already assigns
    # (Nabu::Jpn composes through Hani.fold), so 國/国, 廣/広, 圓/円 index and
    # query as one — and land on the SAME skeleton as the lzh/och Han fold
    # rather than fighting it. NOT the whole hani table: only the 173
    # Unicode-declared jinmeiyō reform pairs; Chinese-specific merges stay out.
    JPN_FOLD = ->(str) { Jpn.fold(str) }
    private_constant :JPN_FOLD

    # xct/bod/otb (P50-W3): the EWTS case fold riding the Tibetan script
    # neutralization below. The generated Nabu::Xct transcoder emits
    # spec-EWTS capitals (oM, Ta, hU~M — case-SIGNIFICANT in EWTS), but
    # search_form/query_forms downcase the input BEFORE the neutralizer runs,
    # so a typed Latin query can never carry a capital: without this rule the
    # indexed "M"/"T" skeletons would be unreachable. Folding case here —
    # AFTER the transcode, symmetrically on both sides — merges the retroflex
    # and Sanskrit-vowel distinctions at the query grain exactly as downcase
    # already merges them for Wylie-romanized documents. Per-codepoint 1→1,
    # fold_with_map-safe.
    TIBETAN_CASE_FOLD = :downcase.to_proc
    private_constant :TIBETAN_CASE_FOLD

    # oui: the Old Uyghur transliteration fold. Wilkens's Handwörterbuch
    # (wilkens-oui) romanizes the back high unrounded vowel with Turkish
    # dotless ı (U+0131, in 15,401 of its 49,619 headwords), the kaikki
    # extract's romanizations with ï (U+00EF) — one word, two keys
    # (Adıg / adïġ, yarın / yarïn). ï already falls to the generic mark
    # strip; ı is a base letter with NO decomposition, so the rule folds it
    # to i (measured: 51 more of the extract's 879 romanizations then meet
    # a Wilkens headword, 328 → 379). Keyed oui ONLY: in Turkish and every
    # other language ı/i are distinct letters. Per-codepoint 1→1 (tr),
    # fold_with_map-safe; capital İ needs nothing (downcase gives i +
    # U+0307, a mark the strip takes).
    OLD_UYGHUR_FOLD = ->(str) { str.tr("ı", "i") }
    private_constant :OLD_UYGHUR_FOLD

    # ko/kor/okm/oko: the Korean fold, two rules.
    # - The side-dot tone marks (bangjeom) U+302E and U+302F, which the
    #   Middle Korean prints set after a syllable to mark its pitch
    #   (나랏〮말〯ᄊᆞ미〮), are dropped — the Greek accent's place. They are
    #   SPACING marks (Mc), so the generic Mn strip never reached them and
    #   a quotation typed without them (as running text usually quotes)
    #   missed the print. 1→0 deletion, fold_with_map-safe.
    # - A word boundary stands between a run of Han and a following run of
    #   Hangul, and the reverse: the mixed script writes the particle onto
    #   the hanja (國之語音이, 信心檀越이), and the index's tokenizer read the
    #   whole as one word, so the Chinese phrase alone was never found. Each
    #   run is its own index word; a phrase typed as printed ("國之語音이")
    #   folds the same way and matches as two adjacent words. This rule
    #   reads across characters, so the per-character folds
    #   (.fold_with_map, Query::FoldMap) apply it afterwards through
    #   .word_boundaries_with_map (WORD_BOUNDARIES).
    # Keyed by language: the hanja text the Korean shelves file as
    # Literary Chinese (lzh) keeps its runs and any dot untouched.
    KOREAN_TONE_MARKS = "〮〯"
    KOREAN_SCRIPT_BOUNDARY = /(?<=\p{Han})(?=\p{Hangul})|(?<=\p{Hangul})(?=\p{Han})/
    KOREAN_FOLD = ->(str) { str.delete(KOREAN_TONE_MARKS).gsub(KOREAN_SCRIPT_BOUNDARY, " ") }
    private_constant :KOREAN_FOLD

    LANGUAGE_FOLDS = {
      "grc" => ->(str) { str.tr("ς", "σ") },
      "lzh" => HAN_FOLD,
      "och" => HAN_FOLD,
      "jpn" => JPN_FOLD,
      "cop" => ->(str) { str.delete("⳿") },
      "lat" => ->(str) { str.tr("vj", "ui") },
      "akk" => CUNEIFORM_FOLD,
      "sux" => CUNEIFORM_FOLD,
      "ang" => OLD_ENGLISH_FOLD,
      "sl" => ->(str) { str.tr("ſ", "s") },
      # gmh (P40-5): the ReM diplomatic layer is full of long s (ſtet, ſin,
      # erſterben — fixture census), exactly the sl Bohorič situation: one
      # letter, two positional glyphs, and plain downcase leaves U+017F
      # alone. The combining letters above (uͦ U+0366 etc.) fall to the
      # generic Mn strip; the @norm layer rides annotations, never a fold.
      "gmh" => ->(str) { str.tr("ſ", "s") },
      # gml (P46-5): the ReN lemma notation, argued from a census of ALL
      # 1,333,166 non-null anno-layer lemmas in the 1.1 deposit. Homograph
      # superscripts ¹–⁷ (×1.3M; with an optional variant letter tail —
      # dat²A, achte¹ᵃ) plus the editorial marks the generic fold cannot
      # reach: superscript vowels ᵉⁱ (Lm — êⁱn, vorlêᵉnen; dropped, the
      # PROTO_FOLD ˀ precedent: no ASCII typist spells them), the °
      # proper-name mark (marcus°), the * uncertainty and α/β variant
      # tags, the = name line-break (Bam=berges°), and the ()/[] optional-
      # letter brackets (went(e) → wente — brackets drop, letters stay).
      # ReN's long-vowel diacritics (ê, ō, ĩ, ȫ, ü̂) all fall to the
      # generic Mn strip; the corpus surface carries NO long ſ (censused:
      # zero corpus-wide), so no ſ rule. Comma-chained lemma sets
      # (dê¹,dê¹,dat²A → de,de,dat) stay chains — upstream's own single
      # tag value, a documented search limitation. Runs after downcase,
      # so the variant tail matches lowercased a/b.
      "gml" => ->(str) { str.gsub(/[¹²³⁴⁵⁶⁷][abᵃᵇ]?/, "").delete("ᵉⁱᵃᵇ°*αβ=()[]") },
      "ara" => ARABIC_FOLD,
      "fas" => ARABIC_FOLD,
      "gem" => PROTO_FOLD,
      "ine" => PROTO_FOLD,
      "sla" => PROTO_FOLD,
      "itc" => PROTO_FOLD,
      "iir" => PROTO_FOLD,
      "egy" => EGYPTIAN_FOLD,
      "xct" => TIBETAN_CASE_FOLD,
      "bod" => TIBETAN_CASE_FOLD,
      "otb" => TIBETAN_CASE_FOLD,
      "oui" => OLD_UYGHUR_FOLD,
      "ko" => KOREAN_FOLD,
      "kor" => KOREAN_FOLD,
      "okm" => KOREAN_FOLD,
      "oko" => KOREAN_FOLD
    }.freeze

    # The word boundaries a language's fold inserts between characters —
    # the part of a LANGUAGE_FOLDS rule that reads across characters, which
    # the per-character folds apply after folding (.word_boundaries_with_map).
    WORD_BOUNDARIES = %w[ko kor okm oko].to_h { |code| [code, KOREAN_SCRIPT_BOUNDARY] }.freeze

    # == Letters a language keeps apart from their bare base (the kept letters)
    #
    # The generic mark strip takes a letter's mark off before any language
    # rule runs, so a language in which the marked letter is a letter of
    # its own lists it here and the strip passes it by in .search_form,
    # .query_forms (its variant, in the scripts of QUERY_FOLD_SCRIPTS) and
    # the per-character folds. Kept as the letter itself it would still be
    # lost: the index's tokenizer (unicode61 remove_diacritics 2) folds
    # every precomposed Latin letter to its base (ĉ to c) whatever the
    # index form says. So the index form writes a kept letter as its INDEX
    # LETTER, a letter with no decomposition that the tokenizer leaves
    # alone, one character for one (the KWIC map stays exact), chosen by
    # sound and used for nothing else in these languages' text: ĉ as ƈ
    # (U+0188), ŝ as ʂ (U+0282, the retroflex s the second sibilant is
    # reconstructed as). The reader never sees it: snippets show the
    # stored text, and a query typed with ĉ folds to the same index letter.
    #   qwc/que  ĉ and ŝ: the LANGAS editors' normalised transliteration of
    #            colonial Quechua writes ĉ for the second affricate and ŝ
    #            for the second sibilant (yaĉanman, ñiŝqap — the
    #            Huarochirí manuscript), against c (written only in names
    #            and Spanish loans), ç and s. Folded to c and s, the
    #            transliteration's words met the colonial spellings of other
    #            words: `search pacha --source langas` read pacha as the
    #            transliteration's paĉa, folded paca, and took in the "Paca"
    #            and "paça" entries of the colonial vocabularies. ç is not
    #            kept: it is the colonial spelling of s, folded with c as
    #            everywhere.
    # census: 2026-12-25 — the languages whose held text writes these
    # letters as letters of their own (LANGAS, its Quechua records).
    QUECHUA_INDEX_LETTERS = { "ĉ" => "ƈ", "ŝ" => "ʂ" }.freeze
    KEPT_LETTERS = { "qwc" => QUECHUA_INDEX_LETTERS, "que" => QUECHUA_INDEX_LETTERS }.freeze

    # == Query-side fold scopes (P79-1) — which QUERY scripts a rule may see
    #
    # Index-side folding is language-scoped: search_form applies exactly ONE
    # language's extras, the document's own. The query union has no language,
    # and before P79-1 it applied EVERY rule to every query — but a rule that
    # is correct for its own language's TEXT can be destructive on a foreign
    # SCRIPT: the gml delete list carries literal α/β (ReN edition markers in
    # gml text), so the union folded the Greek query αγαπη → γπη, and Greek-
    # numeral passages containing ΓΠΗ won bm25 as tiny exact hits above every
    # real ἀγάπη match (owner repro 2026-08-19, the P79-1 defect). Each rule
    # therefore declares the query script(s) it is safe to touch, keyed
    # exactly like LANGUAGE_FOLDS, and query_forms applies a rule only when
    # the query's dominant script (query_script below) is in scope. The
    # cannot-miss argument survives: a query spelled the way language L's
    # documents spell it is written in L's script, so the union still carries
    # extra_L(generic(query)) for it. The INDEX side is untouched — no stored
    # text_normalized byte changes, no rebuild.
    #
    # xct/bod/otb declare tibetan AND latin: their case fold rides the script
    # neutralization (a Tibetan-script query transcodes to capital-bearing
    # EWTS that must lower), while a typed Wylie query is downcased before
    # any fold reaches it — declared for the documented symmetry, provably a
    # no-op there.
    QUERY_FOLD_SCRIPTS = {
      "grc" => %i[greek],
      "lzh" => %i[han], "och" => %i[han], "jpn" => %i[han],
      "cop" => %i[coptic],
      "lat" => %i[latin], "akk" => %i[latin], "sux" => %i[latin],
      "ang" => %i[latin], "sl" => %i[latin], "gmh" => %i[latin],
      "gml" => %i[latin],
      "ara" => %i[arabic], "fas" => %i[arabic],
      "gem" => %i[latin], "ine" => %i[latin], "sla" => %i[latin],
      "itc" => %i[latin], "iir" => %i[latin],
      "egy" => %i[latin],
      "xct" => %i[tibetan latin], "bod" => %i[tibetan latin],
      "otb" => %i[tibetan latin],
      "oui" => %i[latin],
      "ko" => %i[han], "kor" => %i[han], "okm" => %i[han], "oko" => %i[han],
      "qwc" => %i[latin], "que" => %i[latin]
    }.freeze

    # The script inventory queries classify against: every script a fold
    # scope names, plus the other scripts the corpus carries so dominance is
    # judged against the full set. Kana/hangul ride the han bucket (they mix
    # freely with Han inside one query). Letters of unlisted scripts
    # (cuneiform, glagolitic, ...) count for no bucket: their queries read
    # :unknown and get no per-language extras.
    QUERY_SCRIPT_PATTERNS = {
      latin: /\p{Latin}/, greek: /\p{Greek}/, coptic: /\p{Coptic}/,
      cyrillic: /\p{Cyrillic}/, hebrew: /\p{Hebrew}/, arabic: /\p{Arabic}/,
      devanagari: /\p{Devanagari}/, tibetan: /\p{Tibetan}/,
      han: /[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}]/
    }.freeze
    private_constant :QUERY_SCRIPT_PATTERNS

    # The query's dominant script: the pattern matching strictly the most
    # characters. No match at all, or a tie (a genuinely mixed query), reads
    # :unknown — conservative: such a query gets NO per-language extras and
    # (P81-2) NO neutralizations, only the generic fold — unless the caller
    # asserts a language (query_forms +language:+), which no script scope
    # gates.
    def self.query_script(str)
      counts = QUERY_SCRIPT_PATTERNS.transform_values { |pattern| str.scan(pattern).length }
      script, best = counts.max_by { |_, count| count }
      return :unknown if best.zero? || counts.count { |_, count| count == best } > 1

      script
    end

    # == Script neutralization (P27-2; conventions §9) — the cross-script fold
    #
    # Some corpora spell ONE language in TWO scripts: SARIT stores Devanagari
    # where DCS/GRETIL/MW store IAST (san); damaskini stores a Latin
    # diplomatic transliteration where TOROT/UD/wiktionary-cu store Cyrillic
    # (chu/orv/bul — bul included because 20 of damaskini's 23 witnesses are
    # bul under the SAME diplomatic conventions). A per-codepoint fold cannot
    # bridge scripts (Devanagari's inherent "a" is context-sensitive; оу is a
    # digraph), so a NEUTRALIZATION step runs BEFORE the generic fold — and,
    # critically, before the \p{Mn} strip eats the virāma that distinguishes
    # क्त (kta) from कत (kata): the 2026-07-18 owner incident (`search
    # 'धर्मन्'` silently missing what `search dharman` found) was exactly
    # query_forms stripping the virāma first.
    #
    # Each entry is a with_map callable: str → [neutralized, char-index map]
    # (fold_with_map composes the maps for KWIC). Applied SYMMETRICALLY:
    # search_form neutralizes documents at the adapter boundary, query_forms
    # adds each neutralized variant to the union (script-scoped query-side
    # since P81-2 — the scope table below). The Cyrl table's widenings
    # and deliberate non-rules are documented (and journaled) on Nabu::Cyrl.
    #
    # Changing (or adding) a neutralization changes text_normalized for its
    # languages: the rebuild-storm caveat at the end of §9 applies — plan one
    # `nabu rebuild`, which refreshes the fulltext index.
    # xct/bod/otb (P50-W3): Tibetan script → EWTS via the GENERATED Nabu::Xct
    # transcoder (`rake fold:xct` compiles it from config/ewts/rules.csv, the
    # same authored table the xct/wylie-fold nabu-data dataset publishes).
    # The Tibetan desk spells one language family in two surfaces: the canon
    # shelves (derge-kangyur/derge-tengyur/soas-tibetan, xct; old-tibetan,
    # otb) store Tibetan script while mvp's bod-Latn lane and scholarly
    # queries are Wylie — and wiktionary-bo/tibetan-verbs (bod) carry script
    # headwords a Wylie typist could never reach. EWTS is positional (the
    # inherent "a" seats on the syllable's root; subjoined stacks and the
    # a-chung particles are contextual), so this is a transcode, not a §9
    # per-codepoint fold — the Deva shape exactly, idempotent on EWTS/Latin
    # text. All three subtags register because the script is one: Classical
    # (xct), Old Tibetan (otb, reversed gi-gu → "-i", da-drag suffixes), and
    # kaikki's modern bod all fold to the same EWTS skeleton.
    SCRIPT_NEUTRALIZATIONS = {
      "san" => Deva.method(:to_iast_with_map),
      "chu" => Cyrl.method(:neutralize_with_map),
      "orv" => Cyrl.method(:neutralize_with_map),
      "bul" => Cyrl.method(:neutralize_with_map),
      "xct" => Xct.method(:to_ewts_with_map),
      "bod" => Xct.method(:to_ewts_with_map),
      "otb" => Xct.method(:to_ewts_with_map)
    }.freeze

    # == Query-side neutralization scopes (P81-2) — the P79-1 discipline
    #    extended to SCRIPT_NEUTRALIZATIONS
    #
    # P79-1 left neutralizations unscoped on the assumption they are
    # their-own-script transcoders, no-ops elsewhere. TRUE for Deva and Xct
    # (inventory-keyed to Devanagari/Tibetan codepoints, everything else
    # passes through) — FALSE for Cyrl: its table bridges TWO surfaces, and
    # the Latin-diplomatic arm collapses the ou digraph on ANY Latin text
    # (оу ≡ ou ≡ u, the damaskini widening). The owner repro (2026-08-20):
    # `search houlá` — Gil Vicente's Portuguese hail — grew a "hula" variant
    # and surfaced Romanian "hulă" passages: recall noise from a neutralizer
    # arm firing outside its home script. Each neutralization therefore
    # declares the query script(s) it may touch, keyed exactly like
    # SCRIPT_NEUTRALIZATIONS, and query_forms applies one only when the
    # query's dominant script is in scope — or when the CALLER asserts the
    # language (search --lang), which applies that language's full index
    # pipeline regardless of script (the cannot-miss argument with the
    # language supplied instead of inferred). A Latin diplomatic query
    # without the assertion types the folded form ("ubi") or adds --lang chu.
    # The INDEX side is untouched: search_form still neutralizes by the
    # document's own language — no text_normalized byte changes, no rebuild.
    QUERY_NEUTRALIZATION_SCRIPTS = {
      "san" => %i[devanagari],
      "chu" => %i[cyrillic], "orv" => %i[cyrillic], "bul" => %i[cyrillic],
      "xct" => %i[tibetan], "bod" => %i[tibetan], "otb" => %i[tibetan]
    }.freeze

    # == The per-language NFC exemption (P26-3, owner ruling 2026-07-18)
    #
    # Nabu stores text NFC — with ONE named exception: Biblical Hebrew and
    # Biblical Aramaic (the OSHB/WLC languages). NFC reorders Hebrew combining
    # marks by canonical combining class (dagesh ccc 21 vs vowel points ccc
    # 10–19, shin/sin dots ccc 24/25), silently rewriting the Masoretic mark
    # order the Westminster Leningrad Codex ships — upstream OSHB itself warns
    # "any uses of the OSHB should avoid NFC normalization", and the warning is
    # measured-true (Ruth 1:1 is not NFC-stable). So hbo/arc passage text is
    # stored BYTE-VERBATIM: Passage construction skips the NFC check for these
    # languages (validating UTF-8 well-formedness only), and the conformance
    # suite asserts byte-honesty instead of NFC form. The SEARCH side is
    # unaffected: search_form/query_forms fold through NFC + mark strip either
    # way, so folded lookup keys are identical whichever byte order the source
    # carried. Scoped by primary subtag, exactly like LANGUAGE_FOLDS; every
    # other language keeps the NFC invariant untouched (architecture §3,
    # conventions §1).
    NFC_EXEMPT_LANGUAGES = %w[hbo arc].freeze

    # True when +language+ (a BCP-47 tag or nil) is exempt from the stored-NFC
    # invariant — the named hbo/arc exception above, nothing else.
    def self.nfc_exempt?(language)
      NFC_EXEMPT_LANGUAGES.include?(primary_subtag(language))
    end

    # == The per-SOURCE NFC exemption (owner ruling 2026-11-28)
    #
    # The Hebrew precedent, narrowed to a source: a text whose licence
    # forbids ANY change is stored byte-verbatim whatever its language, so
    # NFC (which reorders combining marks — the Uthmani Quran writes shadda
    # before its vowel, which NFC swaps, in 5,748 of Tanzil's 6,236 verses)
    # never touches it, while every other source in that language keeps the
    # NFC invariant (the Arabic prose corpus still normalizes — this is NOT
    # a language exemption for Arabic). Keyed on the source slug; a passage
    # names its source by the urn:nabu:<slug>: namespace it carries (see
    # .nfc_exempt_passage?). Consulted where the language list is: Passage
    # construction, SourceRead.nfc at the adapter boundary, the dictionary
    # entry model (DictionaryEntry's +source:+, which its parser names — an
    # entry has no URN), and the conformance suite's NFC check. The search
    # side is unaffected, exactly as for hbo/arc: search_form/query_forms
    # fold through NFC + mark strip.
    #
    #   tanzil         — the Tanzil Quran Text (Uthmani 1.1): "Permission is
    #                    granted to copy and distribute verbatim copies of
    #                    this text, but CHANGING IT IS NOT ALLOWED."
    #   madras-lexicon — the Madras Tamil Lexicon (CC BY-NC-ND 2.0, no
    #                    derivatives), held unaltered (owner ruling
    #                    2026-12-30): its transliteration writes combining
    #                    marks (n + U+0323) that NFC would compose, in
    #                    91,028 of its 107,450 entry files.
    NFC_EXEMPT_SOURCES = %w[tanzil madras-lexicon].freeze

    # The urn:nabu: namespace — urn:nabu:<slug>:… names its source.
    NABU_URN_SOURCE = /\Aurn:nabu:([^:]+):/

    # True when the source +slug+ is on the per-source exemption list.
    def self.nfc_exempt_source?(slug)
      NFC_EXEMPT_SOURCES.include?(slug)
    end

    # The source slug a urn:nabu: URN names, or nil for any other scheme.
    def self.urn_source(urn)
      urn.to_s[NABU_URN_SOURCE, 1]
    end

    # True when a passage's stored text is exempt from the NFC invariant:
    # its language is on NFC_EXEMPT_LANGUAGES or its URN names a source on
    # NFC_EXEMPT_SOURCES.
    def self.nfc_exempt_passage?(language:, urn:)
      nfc_exempt?(language) || nfc_exempt_source?(urn_source(urn))
    end

    # The TRUE search form stored in Passage#text_normalized, minted ONCE at
    # the adapter boundary (Passage.new defaults to this — the single place
    # folding happens). NFC → downcase → script neutralization (P27-2, when
    # the language has one — BEFORE the mark strip, see above) → generic fold
    # (strip \p{Mn} → NFC) → the language's extra rules from LANGUAGE_FOLDS.
    # The pristine text is never touched; this is a derived, per-passage
    # search column.
    # The generic fold (downcase, then the mark strip) is read through the
    # per-character table below (.generic_fold) for every language without a
    # script neutralization; a neutralized language folds the whole string
    # as before (its digraphs and inherent vowels read across characters).
    def self.search_form(text, language:)
      subtag = primary_subtag(language)
      neutralizer = SCRIPT_NEUTRALIZATIONS[subtag]
      folded = if neutralizer
                 fold_all_marks(neutralizer.call(nfc(text).downcase).first)
               elsif kept_letters(subtag).any?
                 kept_fold(nfc(text), subtag)
               else
                 generic_fold(nfc(text))
               end
      extra = LANGUAGE_FOLDS[subtag]
      extra ? extra.call(folded) : folded
    end

    # == The per-character fold table (the generic fold, memoized)
    #
    # fold_diacritics(src.downcase) normalizes the whole text three times
    # (NFC, NFD, NFC again) whatever it holds: an ASCII line pays for
    # Unicode tables it never needs, and a chronicle filed as one passage
    # of a million characters spends most of a second on it. The fold is
    # a function of each character, so it is looked up once per distinct
    # character (.generic_piece, kept for the process) and written over
    # the text — by substitution for a short text, by one delete and one
    # transliteration over the distinct characters for a long one (the
    # query side's Query::FoldMap does the same for its snippets).
    #
    # Byte-identical to the whole-string fold, by construction: downcase
    # is per character; the mark strip commutes with the canonical
    # reordering of the marks it keeps; so the concatenation of the
    # per-character folds is canonically equivalent to the whole-string
    # fold, and equal to it whenever it is already NFC. That is checked: a
    # text whose pieces would compose across a character boundary (a mark
    # stripped from between two letters that then join) takes the
    # whole-string fold. test/normalize_fold_table_test.rb pins the identity.
    #
    # const: the byte size from which the long-text path is taken (a code
    # tuning, not a corpus census)
    TRANSLATE_FROM = 8_192
    # The characters the generic fold may change: ASCII capitals and every
    # non-ASCII character.
    FOLDABLE = /[A-Z]|[^\x00-\x7F]/
    @generic_pieces = Hash.new { |pieces, version| pieces[version] = {} }

    # fold_diacritics(src.downcase) for an NFC string +src+, read through
    # the per-character table.
    def self.generic_fold(src)
      return src.downcase if src.ascii_only?

      folded = src.bytesize < TRANSLATE_FROM ? substituted_fold(src) : translated_fold(src)
      folded.unicode_normalized?(:nfc) ? folded : fold_diacritics(src.downcase)
    end

    # One character's generic fold, computed once per process.
    def self.generic_piece(char)
      @generic_pieces[fold_version][char] ||= fold_diacritics(char.downcase)
    end

    # The kept letters of +subtag+ under the fold version in effect ({}
    # under the legacy rules, which kept none).
    def self.kept_letters(subtag) = legacy_fold? ? {} : KEPT_LETTERS.fetch(subtag, {})

    # The generic fold of the NFC string +src+ with the KEPT_LETTERS of
    # +subtag+ passed by: the text between them folded generically, each
    # kept letter (either case) written as its index letter.
    def self.kept_fold(src, subtag)
      letters = kept_letters(subtag)
      kept = letters.keys.join
      src.split(/([#{kept}#{kept.upcase}])/).map do |part|
        letters.fetch(part.downcase) { generic_fold(part) }
      end.join
    end

    # One character's fold under the language +subtag+ (the per-character
    # folds: .fold_with_map, Query::FoldMap): a kept letter becomes its
    # index letter, a transcoded language's transcode loses every mark,
    # everything else takes the generic mark strip. +char+ is already
    # downcased.
    def self.mark_fold(char, subtag)
      index_letter = kept_letters(subtag)[char]
      return index_letter if index_letter

      SCRIPT_NEUTRALIZATIONS.key?(subtag) ? fold_all_marks(char) : fold_diacritics(char)
    end

    # The index letters of +language+'s kept letters that +query+ (as
    # typed) carries — [] when it carries none or the language keeps none.
    # A search confined to such a language drops the fold variants that
    # lost them (Query::Search).
    def self.kept_index_letters(query, language:)
      letters = kept_letters(primary_subtag(language))
      typed = nfc(query.to_s).downcase
      letters.filter_map { |letter, index_letter| index_letter if typed.include?(letter) }
    end

    def self.substituted_fold(src) = src.gsub(FOLDABLE) { |char| generic_piece(char) }

    # The long text: each distinct character folded once; when every one
    # folds to one character or none, one delete and one tr write the fold.
    def self.translated_fold(src)
      pieces = src.unpack("U*").uniq.to_h do |code|
        char = code.chr(Encoding::UTF_8)
        [char, generic_piece(char)]
      end
      return substituted_fold(src) unless pieces.each_value.all? { |piece| piece.length <= 1 }

      dropped = pieces.select { |_, piece| piece.empty? }.keys
      changed = pieces.reject { |char, piece| piece.empty? || piece == char }
      folded = dropped.empty? ? src.dup : src.delete(tr_set(dropped))
      changed.empty? ? folded : folded.tr(tr_set(changed.keys), tr_set(changed.values))
    end

    # +chars+ as a tr/delete set: each character literal (^ - \ escaped).
    def self.tr_set(chars) = chars.map { |char| "^-\\".include?(char) ? "\\#{char}" : char }.join
    private_class_method :substituted_fold, :translated_fold, :tr_set

    # == Words split by a line stroke or an editor's bracket (the index form)
    #
    # A stored text may write a mark INSIDE a word: an inscription's line
    # division (ὑπογραμ/ματεύς, ἀπόμ|ετρα — Attic Inscriptions Online), an
    # editor's supplement or expansion (βρα/τειϲ δατ[α]ϲ on the Oscan
    # stones of CEIPoM; "[Caesar L]ucius" in a papyrus translation). The
    # index's tokenizer reads letters, marks and digits only, so such a
    # word became two tokens and a plain search for it missed the passage.
    # The passage's index form (Passage#text_normalized) deletes every run
    # of these marks that stands between two letters; a mark with a space
    # or a digit on either side keeps separating ("Dis Manibus / sacrum",
    # "194/5"). The pristine text keeps every mark; the snippet reads the
    # word across them (Query::StoredSnippet::SPLIT_MARK).
    #
    # The stroke is a reading mark in some transcriptions, and there only
    # the brackets join: cuneiform transliteration writes alternative
    # readings with it (ki/di, AL/IL — the achemenet tablets), and the
    # Tibetan and Devanagari transcodes write the shad and the danda as /
    # and |. Elsewhere a stroke between letters is joined, an editor's
    # alternative included (LatinNow's deo/ea indexes as one token).
    #
    # A ROUND group joins only when letters follow its closing parenthesis
    # (pratha(ma)meva, ka(tha)m, (r)c.n): held Sanskrit also glues an
    # alternative reading to a word's end in parentheses (caiva(vyasam),
    # nti(tti)), and joining it would lose both words the index found
    # before. An opening parenthesis whose group closes at a word's end (or
    # never closes) is kept, so the word and its group stay two tokens.
    # Square, angle and curly brackets and the stroke join as above.
    SPLIT_WORD_MARKS = %r{(?<=[\p{L}\p{M}])[/|()\[\]⟨⟩{}]+(?=\p{L})}
    SPLIT_WORD_BRACKETS = /(?<=[\p{L}\p{M}])[()\[\]⟨⟩{}]+(?=\p{L})/
    # census: 2026-12-28 — the languages whose stored or transcoded text
    # writes / or | as a reading mark, not a line division.
    STROKE_READING_LANGUAGES = %w[akk sux san xct bod otb].freeze
    # census: 2026-12-28 — the sources whose stored text is an ASCII
    # transcription that writes LETTERS with these marks, joined nowhere:
    # ccmh (the Corpus Cyrillicum Medii Aevi's txt texts, where "(" "&" "@"
    # stand for Cyrillic letters — my(ix&, (ot&, (jesv@).
    SPLIT_WORD_LETTER_SOURCES = %w[ccmh].freeze

    # +folded+ (a search form) with the split marks inside words deleted;
    # +urn+ names the passage, whose source may write letters with them.
    def self.join_split_words(folded, language:, urn: nil)
      return folded if SPLIT_WORD_LETTER_SOURCES.include?(urn_source(urn))

      marks = STROKE_READING_LANGUAGES.include?(primary_subtag(language)) ? SPLIT_WORD_BRACKETS : SPLIT_WORD_MARKS
      return folded unless folded.match?(marks)

      folded.gsub(marks) do |run|
        start = Regexp.last_match.begin(0)
        run.each_char.with_index.map do |char, offset|
          char == "(" && !round_group_inside_word?(folded, start + offset) ? char : ""
        end.join
      end
    end

    # Letters after the closing parenthesis of the round group opened at
    # +open+ in +folded+ (other split marks between them skipped).
    def self.round_group_inside_word?(folded, open)
      close = folded.index(")", open + 1)
      !close.nil? && folded.match?(%r{\G[/|()\[\]⟨⟩{}]*\p{L}}, close + 1)
    end
    private_class_method :round_group_inside_word?

    # The passage's index form: the search form with split words joined —
    # what Passage.new stores as text_normalized for the passage +urn+.
    def self.passage_form(text, language:, urn: nil)
      join_split_words(search_form(text, language: language), language: language, urn: urn)
    end

    # Query-side folding (P4-2's Search): queries carry NO language, so one
    # per-language fold cannot be picked. Instead return the UNION — the
    # generic form first, then each language rule's variant when it differs.
    # Search ORs the variants in the FTS MATCH. Why this cannot miss: a
    # passage in language L is indexed as search_form(text, L) =
    # extra_L(generic(text)), and this union always contains
    # extra_L(generic(query)) for any query written in L's script — which a
    # query spelled the way the source spells it always is — so it folds, on
    # that variant, exactly the way the document was folded.
    # And why it cannot break other languages: the variants are ORed, so the
    # generic variant still matches languages whose rule table is empty
    # (Gothic "jah" stays findable even though the lat variant folds the
    # query to "iah").
    # P27-2: the union also carries the SCRIPT_NEUTRALIZATIONS variants —
    # extra_L(generic(neutralize_L(query))) — so a query in a neutralized
    # language's HOME script covers that language's indexed skeleton (the
    # same cannot-miss argument, with neutralization folded into "how the
    # document was folded"). A query in the language's OTHER surface (the
    # Latin diplomatic side of chu/orv/bul) covers it only where the
    # transcode is identity, or under an asserted +language:+ — see P81-2
    # below.
    # P79-1: the union is SCRIPT-SCOPED — rule L's extra applies only when
    # the query's dominant script is in QUERY_FOLD_SCRIPTS[L], so no rule
    # can delete or alter foreign-script letters at query time (the γπη
    # regression; rationale on QUERY_FOLD_SCRIPTS above).
    # P81-2: neutralizations carry the same discipline — one applies only
    # when the query's script is in QUERY_NEUTRALIZATION_SCRIPTS[L] (the
    # Cyrl Latin arm's houlá→hula regression; rationale on the table above).
    # An asserted +language:+ (search --lang) overrides both scopes FOR THAT
    # LANGUAGE ONLY: the caller named the language, so its full index
    # pipeline — neutralizer and fold — joins the union regardless of script.
    def self.query_forms(query, language: nil)
      src = nfc(query).downcase
      generic = fold_diacritics(src)
      script = query_script(src)
      asserted = language && primary_subtag(language)
      keys = LANGUAGE_FOLDS.keys | SCRIPT_NEUTRALIZATIONS.keys | KEPT_LETTERS.keys
      variants = keys.map do |key|
        in_lang = key == asserted
        neutralize = in_lang || QUERY_NEUTRALIZATION_SCRIPTS.fetch(key, []).include?(script)
        in_scope = in_lang || QUERY_FOLD_SCRIPTS.fetch(key, []).include?(script)
        folded = if neutralize then neutralized(src, key, generic)
                 elsif in_scope && kept_letters(key).any? then kept_fold(src, key)
                 else generic
                 end
        extra = (LANGUAGE_FOLDS[key] if in_scope)
        extra ? extra.call(folded) : folded
      end
      [generic, *variants].uniq
    end

    # The generically-folded neutralization variant for rule +key+ — the
    # query-side mirror of search_form's neutralize-then-fold order. A
    # fold-only key (no neutralizer) rides the precomputed +generic+ form.
    def self.neutralized(src, key, generic)
      neutralizer = SCRIPT_NEUTRALIZATIONS[key]
      neutralizer ? fold_all_marks(neutralizer.call(src).first) : generic
    end
    private_class_method :neutralized

    # Fold +text+ exactly as search_form does, but return a CHARACTER-INDEX
    # MAP alongside the folded string so a match located in the folded form
    # can be pointed back at the pristine display text (P8-3 KWIC concordance).
    #
    # Returns [folded, map] where folded == search_form(text, language:) and
    # map[i] is the index, into nfc(text).chars, of the source character that
    # produced folded[i]. The fold is NOT length-preserving (NFD + \p{Mn}
    # strip drops combining marks; a decomposed accent vanishes), so a naive
    # "same index" mapping would be wrong — hence the explicit map.
    #
    # It folds one NFC character at a time and concatenates. This is
    # byte-identical to the whole-string fold because, once every nonspacing
    # mark is stripped, no bare letters recombine under NFC across character
    # boundaries and the per-language rules (ς→σ, v→u/j→i) and downcase are
    # per-codepoint for our scripts — an equality the Normalize test pins
    # against Greek with combining marks. A character that folds away entirely
    # (a lone combining mark) contributes nothing to folded/map, keeping the
    # surviving indices exact.
    # P27-2: a neutralized language (san/chu/orv/bul) first runs its
    # neutralizer's with_map over the downcased source — digraph collapses
    # and the inherent-a logic land on the neutralizer's own map — then the
    # per-char fold composes the two maps. Per-char downcasing (identical to
    # the pre-P27-2 path) keeps the source indices aligned.
    def self.fold_with_map(text, language:)
      subtag = primary_subtag(language)
      src = nfc(text)
      extra = LANGUAGE_FOLDS[subtag]
      neutral, source_map = neutral_with_identity_or_map(src, subtag)
      folded = +""
      map = []
      neutral.each_char.with_index do |char, i|
        piece = mark_fold(char, subtag)
        piece = extra.call(piece) if extra
        piece.each_char do |folded_char|
          folded << folded_char
          map << source_map[i]
        end
      end
      word_boundaries_with_map(folded, map, language: language)
    end

    # +folded+ (a per-character fold) and its +map+ with the language's
    # WORD_BOUNDARIES inserted: each inserted space maps to the source
    # character after it. Unchanged when the language has none.
    def self.word_boundaries_with_map(folded, map, language:)
      boundary = WORD_BOUNDARIES[primary_subtag(language)]
      return [folded, map] unless boundary && folded.match?(boundary)

      cuts = folded.enum_for(:scan, boundary).map { Regexp.last_match.begin(0) }
      out = +""
      out_map = []
      folded.each_char.with_index do |char, i|
        if cuts.first == i
          cuts.shift
          out << " "
          out_map << map[i]
        end
        out << char
        out_map << map[i]
      end
      [out, out_map]
    end

    # [neutralized-or-downcased string, output-char → source-char index map].
    # Per-char downcase with each produced char mapped to its source char
    # (faithful to the pre-P27-2 loop even for 1→n downcases); a neutralizer
    # then composes its own map on top.
    def self.neutral_with_identity_or_map(src, subtag)
      down = +""
      down_map = []
      src.each_char.with_index do |char, i|
        char.downcase.each_char do |produced|
          down << produced
          down_map << i
        end
      end
      neutralizer = SCRIPT_NEUTRALIZATIONS[subtag]
      return [down, down_map] unless neutralizer

      neutral, neutral_map = neutralizer.call(down)
      [neutral, neutral_map.map { |j| down_map[j] }]
    end
    private_class_method :neutral_with_identity_or_map

    # "grc-Grek" → "grc": rule-table keys are primary subtags only.
    def self.primary_subtag(language)
      language.to_s.split("-").first
    end
  end
end
