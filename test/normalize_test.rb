# frozen_string_literal: true

require "test_helper"

class NormalizeTest < Minitest::Test
  # 2026-07-20 incident regression: the owner's many-hour kanripo sync died
  # at the FIRST parse-time nfc call with LoadError on the stdlib's lazy
  # `require "unicode_normalize/normalize"` (String#unicode_normalize defers
  # it to first use; under late-run resource exhaustion, require's load-path
  # probe fails and masquerades as "cannot load such file"). The stdlib must
  # therefore be loaded EAGERLY when nabu/normalize loads — long syncs may
  # never depend on a first-use require surviving hours into a run.
  def test_unicode_normalize_stdlib_is_loaded_eagerly_not_on_first_use
    # A fresh interpreter, nabu loaded, NO nfc call made — the stdlib must
    # already be in $LOADED_FEATURES (in-process assertion would be vacuous:
    # this suite has long since triggered the lazy path).
    lib = File.expand_path("../lib", __dir__)
    out = Nabu::Shell.run(
      RbConfig.ruby, "-I", lib, "-r", "nabu",
      "-e", 'puts $LOADED_FEATURES.any? { |f| f.include?("unicode_normalize/normalize") }'
    )
    assert_equal "true", out.strip,
                 "unicode_normalize/normalize must be required at load time by lib/nabu/normalize.rb"
  end

  # NFD-decomposed polytonic Greek "andra" (ἄνδρα), built from explicit
  # codepoints so the fixture stays decomposed regardless of how the editor or
  # filesystem stores the file bytes:
  #   alpha U+03B1 + psili U+0313 + oxia U+0301 + nu + delta + rho + alpha
  NFD_ANDRA = "ἄνδρα"
  # Precomposed NFC form: U+1F04 (alpha with psili and oxia) + nu + delta + rho + alpha
  NFC_ANDRA = "ἄνδρα"

  def test_decomposed_greek_normalizes_to_precomposed
    refute_equal NFC_ANDRA, NFD_ANDRA, "fixture must actually be decomposed"
    assert_equal NFC_ANDRA, Nabu::Normalize.nfc(NFD_ANDRA)
  end

  def test_already_nfc_round_trips_unchanged
    assert_equal NFC_ANDRA, Nabu::Normalize.nfc(NFC_ANDRA)
  end

  def test_result_is_utf8
    assert_equal Encoding::UTF_8, Nabu::Normalize.nfc(NFD_ANDRA).encoding
  end

  def test_invalid_utf8_bytes_raise_nabu_error
    invalid = "\xC3(".b # truncated 2-byte sequence: not valid UTF-8
    assert_raises(Nabu::Error) { Nabu::Normalize.nfc(invalid) }
  end

  def test_bytes_tagged_utf8_but_ill_formed_raise
    invalid = "abc\xFF".dup.force_encoding("UTF-8")
    assert_raises(Nabu::Error) { Nabu::Normalize.nfc(invalid) }
  end

  def test_plain_ascii_round_trips
    assert_equal "hello", Nabu::Normalize.nfc("hello")
  end

  # -- fold_diacritics (P4-1 search form) ----------------------------------

  def test_fold_strips_polytonic_greek_accents_and_breathings
    # μῆνιν (perispomeni), ἄνδρα (breathing+oxia), ᾠδή (iota subscript),
    # ῥαψῳδία (rough breathing + iota subscript) → bare letters.
    assert_equal "μηνιν", Nabu::Normalize.fold_diacritics("μῆνιν")
    assert_equal "ανδρα", Nabu::Normalize.fold_diacritics("ἄνδρα")
    assert_equal "ωδη", Nabu::Normalize.fold_diacritics("ᾠδή")
    assert_equal "ραψωδια", Nabu::Normalize.fold_diacritics("ῥαψῳδία")
  end

  def test_fold_strips_latin_diacritics
    assert_equal "cafe", Nabu::Normalize.fold_diacritics("café")
  end

  def test_fold_leaves_undecorated_text_unchanged
    assert_equal "μηνιν", Nabu::Normalize.fold_diacritics("μηνιν")
    assert_equal "hello", Nabu::Normalize.fold_diacritics("hello")
  end

  def test_fold_result_is_nfc_utf8
    folded = Nabu::Normalize.fold_diacritics("μῆνιν")
    assert_equal Encoding::UTF_8, folded.encoding
    assert_equal folded, folded.unicode_normalize(:nfc)
  end

  # -- search_form: the per-language rule table (P6-4, conventions.md §9) ----

  def form(text, language) = Nabu::Normalize.search_form(text, language: language)

  def test_greek_folds_marks_case_and_final_sigma
    # Real fixture text: Homeric Hymn 13.1 has "Δημήτηρ’", 13.3 ends "ἀοιδῆς."
    assert_equal "δημητηρ", form("Δημήτηρ", "grc")
    assert_equal "αοιδησ", form("ἀοιδῆς", "grc"), "final ς must normalize to σ"
    # Ruby's #downcase maps Σ→σ unconditionally, so all-caps input converges too.
    assert_equal "λογοσ", form("ΛΟΓΟΣ", "grc")
  end

  def test_greek_iota_subscript_is_stripped_as_a_combining_mark
    # ᾳ is NFD alpha + U+0345 ypogegrammeni (category Mn): the generic mark
    # strip removes it. Adscript iota spelled as a full letter (αι) is NOT
    # folded — documented open question in conventions.md §9.
    assert_equal "ωδη", form("ᾠδή", "grc")
    assert_equal "α", form("ᾳ", "grc")
    assert_equal "α", form("ᾼ", "grc")
  end

  def test_greek_script_subtag_uses_the_greek_rule
    assert_equal "αοιδησ", form("ἀοιδῆς", "grc-Grek")
  end

  def test_latin_folds_v_to_u_and_j_to_i
    # PHI/Perseus practice: Latin search does not distinguish u/v or i/j.
    assert_equal "arma uirumque cano", form("Arma Virumque cano", "lat")
    assert_equal "iulius", form("Julius", "lat")
    assert_equal "iuuenemque", form("iuvenemque", "lat") # Perseus Ausonius fixture word
  end

  def test_ocs_titlo_and_palatalization_strip_and_the_skeleton_crosses_scripts
    # Real TOROT zogr fixture forms: дх҃омь (U+0483 titlo), огн҄емь (U+0484
    # palatalization), ст҃ъꙇмь (titlo + the ꙇ letterform). Since P27-2 the chu
    # form is the CROSS-SCRIPT skeleton (Cyrl neutralization → generic fold):
    # marks still strip, and the letters land on the Latin-diplomatic side of
    # the damaskini bridge (ꙇ → i by the censused letterform table — the §9
    # "letterform variants" open question, answered by the cross-script fold).
    assert_equal "dxomь", form("дх҃омь", "chu")
    assert_equal "ognemь", form("огн҄емь", "chu")
    assert_equal "stъimь", form("ст҃ъꙇмь", "chu")
  end

  def test_old_east_slavic_folds_to_the_same_skeleton
    # й maps to j in the Cyrl table (scholarly practice, нашей → našej) —
    # before P27-2 it fell to the generic breve strip (и).
    assert_equal "vsjakij", form("всякий", "orv")
  end

  def test_gothic_and_sanskrit_get_the_generic_fold_only
    # Gothic romanization uses j as a real letter: it must NOT be folded to i.
    assert_equal "jah qiþands", form("jah qiþands", "got")
    # Vedic Sanskrit (UD fixture, IAST): diacritics strip; they are phonemic,
    # which is the documented price of diacritic-insensitive search.
    assert_equal "krsna", form("kṛṣṇa", "san")
    assert_equal "samdihya", form("saṃdihya", "san")
  end

  def test_akkadian_folds_cuneiform_transliteration_to_bare_sign_readings
    # P10-1 (conventions.md §9): sign-join punctuation (./-) and determinative
    # braces open to spaces — each sign reading becomes its own searchable
    # token — and subscript index digits normalize to ASCII. Double/trailing
    # spaces are deliberate (the rule is per-codepoint so fold_with_map stays
    # exact); the FTS tokenizer collapses separator runs anyway.
    assert_equal "du un nu um ki ", form("du-un-nu-um{ki}", "akk")
    assert_equal "zi3", form("ZI₃", "akk")
    assert_equal " d en zu se mi", form("{d}EN.ZU-še-mi", "akk")
    # š/ṣ/ṭ and vowel macrons fall to the generic mark strip, not this rule
    assert_equal "gesbun", form("GEŠBUN", "akk")
    assert_equal "situ", form("ṣītu", "akk")
    assert_equal "qemu", form("qēmu", "akk")
  end

  def test_sumerian_shares_the_cuneiform_rule
    assert_equal " d amar  d suen", form("{d}amar-{d}suen", "sux")
    assert_equal "urim5 ki  ma", form("urim₅{ki}-ma", "sux")
  end

  def test_old_english_folds_ash_thorn_and_eth_to_ascii
    # P12-3 (conventions.md §9): æ→ae, þ→th, ð→th — the transliterations a
    # user types, and B-T's own alphabetization (its <sort> field folds æ to
    # "ae" and buckets ð/þ identically: æðele → "aetþele", þing → "tþing").
    # All words are real Bosworth-Toller fixture headwords.
    assert_equal "aethele", form("æðele", "ang")
    assert_equal "thing", form("þing", "ang")
    assert_equal "th", form("Þ", "ang") # downcase runs before the rule
    assert_equal "aethelbald", form("Æðelbald", "ang")
    assert_equal "theahhwaethere", form("þeáhhwæðere", "ang")
    # vowel length (acute, macron) falls to the generic mark strip, not this rule
    assert_equal "ac", form("ác", "ang")
    assert_equal "ae", form("ǣ", "ang")
  end

  def test_coptic_strips_editorial_marks_but_keeps_letters
    # P17-1 (conventions.md §9): the ⳿ morphological divider (U+2CFF, Po —
    # the one non-Mn editorial mark in the diplomatic layer) deletes; the
    # supralinear strokes and overlines (U+FE24–26 half marks, combining
    # dot/diaeresis) are Mn and fall to the generic strip. All words are
    # real Coptic Scriptorium fixture surface forms (besa.letters).
    assert_equal "ⲙⲏⲣ", form("ⲙⲏⲣ⳿", "cop")
    assert_equal "ⲧⲉⲧⲛ", form("ⲧⲉⲧ︤ⲛ︥", "cop")
    assert_equal "ⲉⲡⲟⲩⲟⲧⲟⲩⲉⲧ", form("ⲉⲡⲟⲩⲟⲧⲟⲩⲉⲧ⳿", "cop")
    assert_equal "ⲁⲩⲱ", form("Ⲁⲩⲱ̇", "cop") # downcase + dot-above strip
  end

  def test_slovene_folds_bohoric_long_s_to_s
    # P13-9 (conventions.md §9): ſ→s. The long s survives the generic fold
    # (plain downcase does not apply Unicode full case folding, which maps
    # U+017F ſ → s), so Bohorič-print words would be unfindable by any
    # modern query. All words are real goo300k fixture surface forms
    # (Dalmatin 1584); haček letters fall to the generic mark strip.
    assert_equal "svoje", form("ſvoje", "sl")
    assert_equal "dvanajst", form("dvanajſt", "sl")
    assert_equal "oblast", form("oblaſt", "sl")
    # generic strip handles the modern diacritics; ſ-free words untouched
    assert_equal "cez", form("čez", "sl")
    assert_equal "studente", form("študente", "sl")
  end

  def test_middle_high_german_folds_long_s_to_s
    # P40-5 (the sl precedent, ReM fixture census): the ReM diplomatic layer
    # writes long ſ throughout, and plain downcase leaves U+017F alone. All
    # words are real M058/M218B surface forms; the combining letters above
    # (uͦ = u + U+0366) fall to the generic Mn strip.
    assert_equal "stet", form("ſtet", "gmh")
    assert_equal "sin", form("ſin", "gmh")
    assert_equal "ersterben", form("erſterben", "gmh")
    assert_equal "muzic", form("muͦzic", "gmh")
    assert_equal "grinme", form("grínme", "gmh")
  end

  def test_middle_low_german_folds_the_ren_lemma_notation
    # P46-5 (the ReN census — all 1,333,166 non-null anno lemmas): homograph
    # superscripts ¹–⁷ with optional variant tails, the Lm superscript
    # vowels ᵉⁱ, the ° name mark, and the ()/[] optional-letter brackets
    # all survive the generic fold; every value below is a real deposit
    # lemma. Long vowels (ē, ê, ȫ) fall to the generic Mn strip.
    assert_equal "wesen", form("wēsen²", "gml")
    assert_equal "de,de,dat", form("dê¹,dê¹,dat²A", "gml"),
                 "the ²A homograph+variant tail drops whole; the comma chain is upstream's own value"
    assert_equal "en", form("êⁱn¹", "gml")
    assert_equal "vorlenen", form("vorlêᵉnen", "gml")
    assert_equal "marcus", form("marcus°", "gml")
    assert_equal "wente", form("went(e)", "gml"), "optional-letter brackets drop, letters stay"
    assert_equal "saterstdach", form("sāter(s[t])dach", "gml")
    assert_equal "achte", form("achte¹ᵃ", "gml")
    # the diplomatic SURFACE has no ſ (censused: zero corpus-wide) and its
    # combining letters fall to the generic strip, the gmh situation
    assert_equal "ghonen", form("ghoͤnen", "gml")
    assert_equal "tu", form("tuͦ", "gml")
  end

  def test_reconstruction_shelves_fold_modifier_letters_to_ascii
    # P14-10 (conventions.md §9): the phonetic superscripts ʰ (U+02B0) → h and
    # ʷ (U+02B7) → w — the ONLY Unicode modifier letters (Lm) in the three
    # reconstruction extracts' 13,053 headwords (census: ʰ ×516, ʷ ×193, no
    # other). They survive the generic fold (Lm, not the stripped Mn), so an
    # ASCII typist's "bhewgh"/"gwhew" could never reach *bʰewgʰ-/*gʷʰew-
    # without this rule. Combining marks over the base letters (the é acute
    # here) still fall to the generic strip.
    assert_equal "bhewgh-", form("bʰewgʰ-", "ine-pro")
    assert_equal "gwhew-", form("gʷʰew-", "ine-pro")
    assert_equal "medhyos", form("médʰyos", "ine-pro")
    assert_equal "bogъ", form("bogъ", "sla-pro"), "no modifier letters — the jer stays"
    assert_equal "þunraz", form("þunraz", "gem-pro"), "þ is a base letter, kept"
    assert_equal "guda", form("gudą", "gem-pro"), "the ogonek is combining — generic strip"
    # Scoped to the reconstruction pseudo-languages: an attested code (no
    # corpus carries a collective code) keeps the superscripts.
    assert_equal "bʰewgʰ", form("bʰewgʰ", "chu")
  end

  def test_p17_3_proto_fold_extensions_for_the_new_shelves
    # P17-3 (conventions.md §9): the four new extracts add ˢ (U+02E2) → s,
    # ᶻ (U+1DBB) → z (Proto-Indo-Iranian sibilant clusters; ˢ×12 ᶻ×9
    # measured) and ˀ (U+02C0) → dropped (Proto-Balto-Slavic laryngeal
    # notation, ×310 in headwords — a 1→0 gsub, fold_with_map-safe). The
    # itc/iir primary subtags join the shared proto lambda; ine-bsl-pro
    # already folds under "ine"; gmw-pro carries NO modifier letters
    # (measured) and deliberately has no key.
    assert_equal "adzdhah", form("adᶻdʰáH", "iir-pro")
    assert_equal "witstas", form("witˢtás", "iir-pro")
    assert_equal "kwis", form("kʷis", "itc-pro")
    assert_equal "warna", form("wárˀnāˀ", "ine-bsl-pro"), "ˀ drops entirely under the ine key"
    assert_equal "hlaib", form("hlaib", "gmw-pro"), "gmw: generic fold only, nothing to do"
    # fold_with_map stays byte-identical to search_form under the 1→0 drop.
    folded, map = Nabu::Normalize.fold_with_map("wárˀnāˀ", language: "ine-bsl-pro")
    assert_equal "warna", folded
    assert_equal folded.length, map.length
  end

  def test_egyptological_transliteration_folds_to_ascii
    # P28-1 (conventions.md §9): the Egyptological alef ꜣ (U+A723) and ain ꜥ
    # (U+A725) are base letters with NO decomposition — the generic fold
    # leaves them — and ʾ (U+02BE MODIFIER LETTER RIGHT HALF RING) is Lm,
    # untouched exactly like the proto superscripts. Census over all 35,052
    # AED headwords: ꜣ ×12,753 (+Ꜣ ×284), ꜥ ×6,451 (+Ꜥ ×357), ʾ ×1,036 are
    # the only letters the generic fold cannot reach; every dotted/lined
    # consonant (ḥ ḫ ẖ š ṯ ḏ ṱ) decomposes and falls to the Mn strip. All
    # words are real AED fixture headwords.
    assert_equal "aj.wj", form("ꜣj.wj", "egy")
    assert_equal "aa", form("ꜥꜣ", "egy")
    assert_equal "hap-r", form("ḥꜣp-rʾ", "egy"), "ʾ drops entirely — no ASCII typist spells it"
    assert_equal "abd", form("Ꜣbḏ", "egy"), "downcase maps Ꜣ→ꜣ (U+A722→U+A723) before the rule"
    assert_equal "hai", form("ḥꜣi̯", "egy"), "the semivowel breve (U+032F) is Mn — generic strip"
    assert_equal "hw.t-ka", form("ḥw.t-kꜣ", "egy"), "compound punctuation is text, kept"
    # fold_with_map stays byte-identical to search_form under the 1→0 ʾ drop.
    folded, map = Nabu::Normalize.fold_with_map("ḥꜣp-rʾ", language: "egy")
    assert_equal "hap-r", folded
    assert_equal folded.length, map.length
  end

  # Old Uyghur: Wilkens (2021) romanizes the back high unrounded vowel with
  # dotless ı (U+0131 — a base letter with NO decomposition, so the generic
  # fold leaves it), the kaikki extract's romanizations with ï (U+00EF,
  # which the generic mark strip already takes to i). One word, two keys:
  # the oui rule folds ı → i. Real headwords from the wilkens-oui fixtures
  # (folio 8; kaikki lines 389–390, README there).
  def test_old_uyghur_folds_dotless_i_to_i
    assert_equal "adig", form("Adıg", "oui")
    assert_equal form("adïġ", "oui"), form("Adıg", "oui")
    assert_equal form("adġïr", "oui"), form("adgır", "oui")
    assert_equal "iduk", form("İduk", "oui"), "capital İ downcases to i + U+0307, a mark the strip takes"
    folded, map = Nabu::Normalize.fold_with_map("Adıg", language: "oui")
    assert_equal ["adig", 4], [folded, map.length], "per-codepoint 1→1 — fold_with_map-safe"
  end

  # Scoped to oui: in Turkish (and every other language) ı and i are
  # distinct letters, and the stored text is never touched — the fold
  # shapes the search column only. Query side, a Latin query gains the oui
  # skeleton beside its generic form (the union is ORed).
  def test_the_dotless_i_fold_is_scoped_to_old_uyghur
    assert_equal "kızıl", form("kızıl", "tur")
    assert_equal "kızıl", form("kızıl", nil)
    assert_equal "kızıl", form("kızıl", "otk"), "Old Turkic is not folded by this rule"
    assert_equal %w[kızıl kizil], Nabu::Normalize.query_forms("kızıl")
    assert_equal ["kizil"], Nabu::Normalize.query_forms("kïzïl"), "ï already folds generically"
  end

  def test_unknown_language_gets_the_generic_fold
    assert_equal "cafe", form("Café", "xx")
  end

  def test_search_form_is_nfc_utf8
    folded = form("ᾠδαῖς", "grc")
    assert_equal Encoding::UTF_8, folded.encoding
    assert folded.unicode_normalized?(:nfc)
  end

  # -- the per-language NFC exemption (P26-3, owner ruling 2026-07-18) -------

  def test_nfc_exempt_names_hebrew_and_biblical_aramaic_only
    assert Nabu::Normalize.nfc_exempt?("hbo")
    assert Nabu::Normalize.nfc_exempt?("arc")
    assert Nabu::Normalize.nfc_exempt?("hbo-Hebr"), "primary-subtag scoping, like LANGUAGE_FOLDS"
    refute Nabu::Normalize.nfc_exempt?("grc")
    refute Nabu::Normalize.nfc_exempt?("he"), "the exemption names the ancient codes the corpus uses"
    refute Nabu::Normalize.nfc_exempt?(nil)
  end

  # -- the per-SOURCE NFC exemption (owner ruling 2026-11-28) ----------------
  #
  # A source whose licence forbids any change to the text is stored
  # byte-verbatim whatever its language — narrower than the language list,
  # so the rest of the language's library (the Arabic prose corpus) keeps
  # normalizing. The source is named by the urn:nabu:<slug>: namespace its
  # passages carry.

  def test_nfc_exempt_sources_names_the_verbatim_only_sources
    assert_equal %w[tanzil madras-lexicon], Nabu::Normalize::NFC_EXEMPT_SOURCES
    assert Nabu::Normalize.nfc_exempt_source?("madras-lexicon")
    refute Nabu::Normalize.nfc_exempt?("ta"), "Tamil is not a language exemption"
    assert Nabu::Normalize.nfc_exempt_source?("tanzil")
    refute Nabu::Normalize.nfc_exempt_source?("openiti"), "the Arabic prose corpus keeps normalizing"
    refute Nabu::Normalize.nfc_exempt_source?("corpus-coranicum")
    refute Nabu::Normalize.nfc_exempt_source?(nil)
  end

  def test_the_source_of_a_passage_urn_is_its_nabu_namespace
    assert_equal "tanzil", Nabu::Normalize.urn_source("urn:nabu:tanzil:112:1")
    assert_equal "corpus-coranicum", Nabu::Normalize.urn_source("urn:nabu:corpus-coranicum:sura-002:2.255")
    assert_nil Nabu::Normalize.urn_source("urn:cts:greekLit:tlg0012.tlg001:1.1"),
               "only the nabu namespace names a source"
    assert_nil Nabu::Normalize.urn_source(nil)
  end

  def test_a_passage_is_exempt_by_its_language_or_by_its_source
    assert Nabu::Normalize.nfc_exempt_passage?(language: "ara", urn: "urn:nabu:tanzil:1:1")
    refute Nabu::Normalize.nfc_exempt_passage?(language: "ara", urn: "urn:nabu:corpus-coranicum:sura-001:1.1"),
           "Arabic is NOT a language exemption"
    refute Nabu::Normalize.nfc_exempt_passage?(language: "ara", urn: "urn:nabu:tanzilx:1:1"),
           "the whole slug, never a prefix"
    assert Nabu::Normalize.nfc_exempt_passage?(language: "hbo", urn: "urn:nabu:oshb:Gen.1.1")
    refute Nabu::Normalize.nfc_exempt?("ara"), "the per-language list is untouched"
  end

  # Findability is unaffected: the search fold runs NFC + mark strip either
  # way, so the stored verbatim Tanzil verse (shadda BEFORE fatha, which NFC
  # reorders) and a bare-letter query fold to the same key.
  def test_a_mark_less_query_meets_a_verbatim_non_nfc_verse
    verbatim = "قُلْ هُوَ ٱللَّهُ " \
               "أَحَدٌ" # Q 112:1 as Tanzil ships it
    refute verbatim.unicode_normalized?(:nfc), "the pin must be genuinely NFC-unstable"
    indexed = Nabu::Normalize.search_form(verbatim, language: "ara")
    assert_equal "قل هو الله احد", indexed
    assert_includes Nabu::Normalize.query_forms("قل هو الله احد"), indexed
  end

  def test_hebrew_search_form_folds_nfc_unstable_wlc_bytes_to_bare_letters
    # Upstream WLC bytes (Ruth 1:1 בִּימֵי֙): dagesh U+05BC precedes hiriq
    # U+05B4 — NOT NFC (canonical order swaps them). The SEARCH side folds
    # through NFC + mark strip regardless, so lookups are unaffected by the
    # byte-verbatim storage exemption.
    wlc = "\u05D1\u05BC\u05B4\u05D9\u05DE\u05B5\u05D9\u0599"
    refute wlc.unicode_normalized?(:nfc)
    assert_equal "בימי", Nabu::Normalize.search_form(wlc, language: "hbo")
    # fold-both-sides: a pointed query reaches the same bare-letter form.
    assert_includes Nabu::Normalize.query_forms(wlc), "בימי"
    assert_equal "בראשית", Nabu::Normalize.search_form("בְּרֵאשִׁ֖ית", language: "hbo"),
                 "an unpointed modern query meets pointed Masoretic text"
  end

  # -- query_forms: the query-side union (P6-4) ------------------------------

  def test_query_forms_returns_the_generic_form_first
    assert_equal ["cafe"], Nabu::Normalize.query_forms("Café")
  end

  def test_query_forms_adds_variants_only_when_they_differ
    assert_equal %w[μηνις μηνισ], Nabu::Normalize.query_forms("μῆνις")
    assert_equal %w[jah iah], Nabu::Normalize.query_forms("jah")
    assert_equal %w[þing thing], Nabu::Normalize.query_forms("þing")
    assert_equal ["aurora"], Nabu::Normalize.query_forms("aurora")
    # the akk/sux rule shares one lambda, so its variant appears once
    assert_equal ["a-na", "a na"], Nabu::Normalize.query_forms("a-na")
    assert_equal ["zi₃", "zi3"], Nabu::Normalize.query_forms("ZI₃")
    # P14-10: the proto rule (gem/ine/sla share one lambda) adds an ASCII
    # variant when a superscript is present; a typed-ASCII form needs none.
    assert_equal %w[bʰewgʰ bhewgh], Nabu::Normalize.query_forms("bʰewgʰ")
    assert_equal ["bhewgh"], Nabu::Normalize.query_forms("bhewgh")
  end

  # THE union invariant that makes every per-language document form findable:
  # for any query and any language rule L whose declared script scopes cover
  # the query's script (P79-1/P81-2 — a query spelled the way L's documents
  # spell it IS written in L's script), search_form(query, L) is among
  # query_forms(query) — so such a query always folds (on some variant) to
  # exactly the indexed form. A pair the scopes EXCLUDE (P81-2 exposed one:
  # می‌دانی×san — the Deva ZWNJ drop is script-neutral, so the unscoped union
  # minted the fused variant the ara fold deliberately refuses) is instead
  # covered by the asserted-language union, the search --lang rescue.
  def test_query_forms_covers_every_language_rule
    samples = ["ἀοιδῆς", "Arma Virumque", "jah", "дх҃омь", "kṛṣṇa", "Café", "du-un-nu-um{ki}", "ZI₃", "æðele",
               "فى", "می‌دانی"]
    languages = %w[grc lat chu orv got san akk sux ang ara fas xx]
    samples.each do |sample|
      variants = Nabu::Normalize.query_forms(sample)
      script = Nabu::Normalize.query_script(sample)
      languages.each do |language|
        if scopes_cover?(language, script)
          assert_includes variants, form(sample, language),
                          "query_forms(#{sample.inspect}) must cover the #{language} document form"
        else
          assert_includes Nabu::Normalize.query_forms(sample, language: language), form(sample, language),
                          "the asserted-language union must cover the #{language} form of #{sample.inspect}"
        end
      end
    end
  end

  # True when +language+'s declared query scopes (fold and neutralization —
  # absent tables read as unrestricted) both cover +script+.
  def scopes_cover?(language, script)
    fold = Nabu::Normalize::QUERY_FOLD_SCRIPTS[language]
    neutralization = Nabu::Normalize::QUERY_NEUTRALIZATION_SCRIPTS[language]
    (fold.nil? || fold.include?(script)) && (neutralization.nil? || neutralization.include?(script))
  end

  # -- query-side script scoping (P79-1) -------------------------------------

  # OWNER REPRO (2026-08-19): `search "ἀγάπη"` top-ranked three fragment
  # hits reading γπη (iip/glaux/ddbdp Greek-numeral passages) above every
  # real match. The gml delete list carries LITERAL α/β — ReN edition
  # markers, correct at INDEX time for gml documents — and the unscoped
  # query union applied it to a GREEK query, folding αγαπη → γπη: a tiny
  # exact form that wins bm25. A rule may now touch a query only when the
  # query's dominant script is in the rule's declared scope.
  def test_query_forms_never_delete_greek_letters_from_a_greek_query
    refute_includes Nabu::Normalize.query_forms("αγαπη"), "γπη"
    refute_includes Nabu::Normalize.query_forms("ἀγάπη"), "γπη"
    assert_equal ["αγαπη"], Nabu::Normalize.query_forms("ἀγάπη"),
                 "a Greek query gets Greek-scoped extras only (grc is a no-op without ς)"
  end

  def test_query_forms_still_apply_the_gml_fold_to_latin_queries
    assert_includes Nabu::Normalize.query_forms("went(e)"), "wente",
                    "optional-letter brackets still drop for a Latin-script query"
    assert_includes Nabu::Normalize.query_forms("achte¹ᵃ"), "achte",
                    "ReN homograph superscript + variant tail still fold for a Latin-script query"
  end

  def test_every_language_fold_declares_a_query_script_scope
    assert_equal (Nabu::Normalize::LANGUAGE_FOLDS.keys | Nabu::Normalize::KEPT_LETTERS.keys).sort,
                 Nabu::Normalize::QUERY_FOLD_SCRIPTS.keys.sort,
                 "every LANGUAGE_FOLDS rule and KEPT_LETTERS entry must declare which query scripts it may touch"
  end

  def test_query_script_detects_the_dominant_script
    { "αγαπη" => :greek, "iustitia" => :latin, "въста" => :cyrillic,
      "בראשית" => :hebrew, "كتاب" => :arabic, "धर्मन्" => :devanagari,
      "བྱང་ཆུབ" => :tibetan, "不亦說乎" => :han, "ⲛⲟⲩⲧⲉ" => :coptic,
      "bʰewgʰ" => :latin, "ꜣwt-ꜥ" => :latin, "ſin" => :latin }.each do |query, script|
      assert_equal script, Nabu::Normalize.query_script(query), query.inspect
    end
    assert_equal :latin, Nabu::Normalize.query_script("sîn²α"),
                 "majority rules a mixed query (three Latin letters vs one Greek edition marker)"
    assert_equal :unknown, Nabu::Normalize.query_script("123 .-"),
                 "no script letters at all: unknown, which no fold scope covers"
    assert_equal :unknown, Nabu::Normalize.query_script("ab αβ"),
                 "a tie is genuinely mixed — conservative, no per-language extras"
  end

  # Per-script probes for the doctrine sweep. Each reads as ONE dominant
  # script; the hyphens make the cuneiform rule's cross-application
  # detectable (non-vacuous) beyond the gml×greek letter deletion.
  SCRIPT_PROBES = {
    latin: "iustitia a-na went(e) bʰewgʰ oubi",
    greek: "ἀγάπη βασιλεία-μῆνις",
    coptic: "ⲛⲟⲩⲧⲉ ⲙⲏⲣ⳿",
    cyrillic: "въста дх҃омь-та",
    hebrew: "בראשית ב-א",
    arabic: "كتاب في",
    han: "不亦說乎",
    tibetan: "བྱང་ཆུབ་སེམས",
    devanagari: "धर्मन् नमस्कृत्य"
  }.freeze

  # The doctrine sweep: NO rule may delete or alter a foreign-script query at
  # query time. For every LANGUAGE_FOLDS rule and every probe script outside
  # its declared scope, the cross-applied form (what the pre-P79-1 union
  # carried) must be absent from the union whenever it differs from the
  # generic fold.
  def test_no_fold_touches_a_query_in_a_script_outside_its_declared_scope
    checked = 0
    SCRIPT_PROBES.each do |script, probe|
      assert_equal script, Nabu::Normalize.query_script(probe),
                   "probe #{probe.inspect} must read as #{script}"
      union = Nabu::Normalize.query_forms(probe)
      generic = Nabu::Normalize.fold_diacritics(Nabu::Normalize.nfc(probe).downcase)
      Nabu::Normalize::LANGUAGE_FOLDS.each do |language, fold|
        next if Nabu::Normalize::QUERY_FOLD_SCRIPTS.fetch(language).include?(script)

        cross = fold.call(generic)
        next if cross == generic

        checked += 1
        refute_includes union, cross,
                        "the #{language} rule must not touch a #{script} query " \
                        "(#{probe.inspect} → #{cross.inspect})"
      end
    end
    assert_operator checked, :>=, 1,
                    "the sweep must exercise at least one real cross-script mutation (gml × greek)"
  end

  # -- query-side neutralization scoping (P81-2) -----------------------

  # OWNER REPRO (2026-08-20): `search houlá` (Gil Vicente's Portuguese hail,
  # bdcamoes) surfaced Romanian "hulă" passages. The chu/orv/bul Slavonic
  # neutralizer's LATIN transliteration arm (оу ≡ ou ≡ u, the damaskini
  # diplomatic digraph) collapsed ou→u on a query that has nothing Slavonic
  # about it — P79-1 left neutralizations unscoped on the assumption they are
  # no-ops outside their home script, and the Slavonic transliteration arm IS
  # Latin script. Neutralizers now declare query-script scopes exactly like
  # the folds: the Cyrl neutralizer touches Cyrillic queries only.
  def test_query_forms_never_mint_the_slavonic_u_collapse_on_a_latin_query
    assert_equal ["houla"], Nabu::Normalize.query_forms("houlá"),
                 "a Latin-script query gets no Slavonic ou→u variant"
    refute_includes Nabu::Normalize.query_forms("oubi"), "ubi",
                    "the diplomatic spelling no longer collapses without the language asserted"
  end

  # The rescue for the genuinely Slavonic case: an ASSERTED language (search
  # --lang) applies that language's full index pipeline — neutralizer and
  # fold — regardless of the query's script, exactly the cannot-miss
  # argument with the language supplied by the caller instead of inferred
  # from script. `search oubi --lang chu` still reaches damaskini's indexed
  # "ubi"; the index side is untouched either way.
  def test_query_forms_apply_the_asserted_languages_neutralizer_regardless_of_script
    assert_includes Nabu::Normalize.query_forms("oubi", language: "chu"), "ubi"
    assert_includes Nabu::Normalize.query_forms("oubi", language: "chu-Cyrs"), "ubi",
                    "the assertion scopes by primary subtag, like every rule table"
    assert_equal "ubi", Nabu::Normalize.search_form("oubi", language: "chu"),
                 "index side unchanged: the diplomatic surface still folds to the skeleton"
  end

  def test_every_script_neutralization_declares_a_query_script_scope
    assert_equal Nabu::Normalize::SCRIPT_NEUTRALIZATIONS.keys.sort,
                 Nabu::Normalize::QUERY_NEUTRALIZATION_SCRIPTS.keys.sort,
                 "every SCRIPT_NEUTRALIZATIONS entry must declare which query scripts it may touch"
  end

  # The doctrine sweep, extended to neutralizations: no neutralizer may alter
  # a query whose dominant script is outside its declared scope. The latin
  # probe carries "oubi" so the Cyrl Latin arm's cross-application is
  # exercised non-vacuously (Deva/Xct are inventory-keyed to their own
  # scripts and cross-apply as identity — the sweep keeps them honest should
  # an arm ever grow).
  def test_no_neutralizer_touches_a_query_in_a_script_outside_its_declared_scope
    checked = 0
    SCRIPT_PROBES.each do |script, probe|
      union = Nabu::Normalize.query_forms(probe)
      src = Nabu::Normalize.nfc(probe).downcase
      generic = Nabu::Normalize.fold_diacritics(src)
      Nabu::Normalize::SCRIPT_NEUTRALIZATIONS.each do |language, neutralizer|
        next if Nabu::Normalize::QUERY_NEUTRALIZATION_SCRIPTS.fetch(language).include?(script)

        cross = Nabu::Normalize.fold_diacritics(neutralizer.call(src).first)
        next if cross == generic

        checked += 1
        refute_includes union, cross,
                        "the #{language} neutralizer must not touch a #{script} query " \
                        "(#{probe.inspect} → #{cross.inspect})"
      end
    end
    assert_operator checked, :>=, 1,
                    "the sweep must exercise at least one real cross-script arm (Cyrl ou→u × latin)"
  end

  # -- fold_with_map: char-aligned fold for KWIC (P8-3) ----------------------

  # THE equality the concordance rests on: the char-by-char fold must produce
  # byte-identically what search_form produces, so a query folded via
  # search_form is found in the fold_with_map output.
  def test_fold_with_map_folded_string_equals_search_form
    ["μῆνιν ἄειδε θεά", "ἄρχε δ’ ἀοιδῆς", "Arma Virumque Iustitiam",
     "дх҃омь ст҃ъꙇмь", "jah qiþands", "þeáh-hwæðere and ǽg-ðer",
     "ⲙ︤ⲛ︥ⲛⲉⲧⲙⲏⲣ⳿ ⲉⲧⲉⲛⲉⲧⲙⲟⲕ︤ϩ︥"].each do |text|
      %w[grc grc lat chu got ang cop].each do |language|
        folded, = Nabu::Normalize.fold_with_map(text, language: language)
        assert_equal Nabu::Normalize.search_form(text, language: language), folded
      end
    end
  end

  # THE mapping-correctness test: locate the folded keyword in a Greek passage
  # carrying combining marks and map back to the PRISTINE accented span. The
  # fold is not length-preserving, so a naive index would slice the wrong span.
  def test_fold_with_map_maps_a_folded_match_back_to_the_pristine_span
    text = "θεὰ μῆνιν ἄειδε"
    folded, map = Nabu::Normalize.fold_with_map(text, language: "grc")
    index = folded.index("μηνιν")
    start = map[index]
    finish = map[index + "μηνιν".length - 1] + 1
    assert_equal "μῆνιν", Nabu::Normalize.nfc(text).chars[start...finish].join
  end

  # A combining mark that folds away entirely contributes nothing to the map,
  # keeping every surviving index exact even when the source is decomposed.
  def test_fold_with_map_handles_a_stripped_combining_mark
    nfd = "άειδε" # alpha + combining acute + ειδε → "αειδε"
    folded, map = Nabu::Normalize.fold_with_map(nfd, language: "grc")
    assert_equal "αειδε", folded
    assert_equal folded.length, map.length
    # nfc collapses α+acute into ά (one char), so every folded char maps in range.
    assert(map.all? { |i| i < Nabu::Normalize.nfc(nfd).chars.length })
  end

  # -- script neutralization (P27-2): cross-script fold, both sides ----------

  # OWNER REPRO (2026-07-18a): `search 'धर्मन्'` was a silent miss while
  # `search dharman` hit — query_forms stripped the virāma (Mn) before any
  # transcode could see it. The neutralization runs Deva→IAST FIRST, on both
  # sides, so the Devanagari spelling and the IAST spelling are ONE form.
  def test_search_form_neutralizes_devanagari_before_the_virama_strip
    assert_equal "dharman", Nabu::Normalize.search_form("धर्मन्", language: "san")
    assert_equal Nabu::Normalize.search_form("dharman", language: "san"),
                 Nabu::Normalize.search_form("धर्मन्", language: "san")
  end

  def test_query_forms_covers_the_devanagari_spelling
    assert_includes Nabu::Normalize.query_forms("धर्मन्"), "dharman",
                    "the reflex-render Devanagari form pasted into search --lemma must fold to the DCS lemma form"
  end

  # OWNER REPRO (2026-07-18b): `search vъsta` (damaskini's Latin-diplomatic
  # surface) and `search въста` (the Cyrillic shelves) returned DISJOINT
  # result sets for the same word. Both spellings now fold to one skeleton,
  # in the index (search_form) and in the query union (query_forms).
  def test_slavic_search_forms_cross_the_script_boundary
    %w[chu orv bul].each do |language|
      assert_equal Nabu::Normalize.search_form("vъsta", language: language),
                   Nabu::Normalize.search_form("въста", language: language),
                   "#{language}: one word, one skeleton"
    end
    %w[vъsta въста].each do |spelling|
      variants = Nabu::Normalize.query_forms(spelling)
      assert_includes variants, Nabu::Normalize.search_form("vъsta", language: "chu"),
                      "query_forms(#{spelling}) must cover the indexed skeleton"
    end
  end

  def test_slavic_neutralization_folds_real_torot_bytes_to_the_skeleton
    assert_equal "tъ vasъ krьstitъ dxomь stъimь i ognemь·",
                 Nabu::Normalize.search_form("тъ васъ крьститъ дх҃омь ст҃ъꙇмь ꙇ огн҄емь·", language: "chu")
  end

  def test_slavic_neutralization_is_symmetric_on_the_u_digraph_widening
    # veles "oubi" (Latin) = оуби (Cyrillic); upstream's own lemma is ubija.
    assert_equal Nabu::Normalize.search_form("oubi", language: "chu"),
                 Nabu::Normalize.search_form("оуби", language: "chu")
    assert_includes Nabu::Normalize.query_forms("оуби"), "ubi"
  end

  # The round-trip property, both neutralized scripts: a query spelled the
  # way the source spells it folds — on some variant — to exactly the
  # indexed form. (The §9 union invariant, extended to neutralization.)
  # P81-2: "oubi" left the bare grid — the Latin diplomatic surface only
  # collapses ou→u under an asserted language now (the houlá→hula noise
  # class); the language-asserted row below carries it instead.
  def test_query_forms_covers_every_neutralized_document_form
    samples = {
      "san" => ["धर्मन्", "नारायणं नमस्कृत्य", "kṛṣṇa"],
      "chu" => %w[крьститъ vъsta щедроты],
      "orv" => %w[Петрушъка нашей],
      "bul" => %w[světъ поучение]
    }
    samples.each do |language, texts|
      texts.each do |text|
        assert_includes Nabu::Normalize.query_forms(text),
                        Nabu::Normalize.search_form(text, language: language),
                        "query_forms(#{text.inspect}) must cover the #{language} document form"
      end
    end
  end

  # The asserted-language union covers the document form for EVERY sample —
  # including the Latin diplomatic spellings whose script no longer infers
  # the neutralizer (P81-2).
  def test_lang_asserted_query_forms_cover_every_neutralized_document_form
    samples = {
      "san" => %w[धर्मन् kṛṣṇa],
      "chu" => %w[крьститъ vъsta oubi],
      "orv" => %w[нашей],
      "bul" => %w[поучение]
    }
    samples.each do |language, texts|
      texts.each do |text|
        assert_includes Nabu::Normalize.query_forms(text, language: language),
                        Nabu::Normalize.search_form(text, language: language),
                        "query_forms(#{text.inspect}, language: #{language}) must cover the document form"
      end
    end
  end

  # Unaffected languages keep their exact pre-P27-2 forms — neutralization is
  # scoped by primary subtag, never a global rewrite.
  def test_neutralization_leaves_other_languages_untouched
    assert_equal "μηνισ", Nabu::Normalize.search_form("μῆνις", language: "grc")
    assert_equal "бимь", Nabu::Normalize.search_form("бимь", language: "sl"),
                 "Cyrillic bytes under a NON-neutralized language stay Cyrillic"
  end

  def test_fold_with_map_equality_extends_to_neutralized_languages
    { "धर्मः पुरुषस्य" => "san", "тъ васъ крьститъ дх҃омь" => "chu",
      "slnce to kolkoto ima světъ" => "bul", "и оуби нашей ѿ" => "orv" }.each do |text, language|
      folded, map = Nabu::Normalize.fold_with_map(text, language: language)
      assert_equal Nabu::Normalize.search_form(text, language: language), folded
      assert_equal folded.length, map.length
    end
  end

  # Mapping correctness across the script boundary: a match located in the
  # Latin skeleton points back at the pristine CYRILLIC span (KWIC honesty).
  def test_fold_with_map_maps_a_skeleton_match_back_to_the_cyrillic_span
    text = "тъ васъ крьститъ"
    folded, map = Nabu::Normalize.fold_with_map(text, language: "chu")
    index = folded.index("krьstitъ")
    refute_nil index
    start = map[index]
    finish = map[index + "krьstitъ".length - 1] + 1
    assert_equal "крьститъ", Nabu::Normalize.nfc(text).chars[start...finish].join
  end

  # -- the Han variant fold (P37-2) ------------------------------------------

  # The §9 contract for lzh: trad/simp/z spellings of one character index as
  # ONE traditional skeleton — 說 (stored by kanripo/cbeta), 説 (z-variant
  # glyph in Japanese-transmitted editions), 说 (what a modern typist types).
  def test_lzh_search_form_folds_variants_to_the_traditional_skeleton
    assert_equal "不亦說乎", Nabu::Normalize.search_form("不亦說乎", language: "lzh")
    assert_equal "不亦說乎", Nabu::Normalize.search_form("不亦説乎", language: "lzh")
    assert_equal "不亦說乎", Nabu::Normalize.search_form("不亦说乎", language: "lzh")
  end

  # och dictionary headwords (Baxter-Sagart, TLS) fold by the same table, so
  # a simplified-typed lookup reaches the traditional headword's entry.
  def test_och_headwords_fold_like_lzh
    assert_equal "說", Nabu::Normalize.search_form("说", language: "och")
    assert_equal "馬", Nabu::Normalize.search_form("马", language: "och")
  end

  # The union invariant extends to the Han fold: a query spelled in ANY of
  # the variant forms covers the indexed lzh/och skeleton.
  def test_query_forms_covers_the_han_variant_spellings
    %w[不亦說乎 不亦説乎 不亦说乎].each do |query|
      variants = Nabu::Normalize.query_forms(query)
      %w[lzh och].each do |language|
        assert_includes variants, form(query, language),
                        "query_forms(#{query.inspect}) must cover the #{language} document form"
      end
    end
  end

  # Refusals hold at the fold boundary: self-listing characters are their own
  # traditional words (时/了/台), and semantic variants never fold (㐀/丘) —
  # the conservative line, censused on Nabu::Ops::HaniFoldBuilder.
  def test_lzh_search_form_leaves_refused_characters_alone
    assert_equal "时了台㐀丘", Nabu::Normalize.search_form("时了台㐀丘", language: "lzh")
  end

  # The Han (lzh/och) fold is keyed lzh/och only; the jpn fold (P38-4) is its
  # own separate table. Other languages stay byte-unchanged: the unihan shelf's
  # zho headwords stay literal on both spellings, and a bare "ja" tag (not the
  # corpus's "jpn") is unkeyed.
  def test_han_fold_leaves_other_languages_untouched
    # (mark-free text: the GENERIC fold already strips kana dakuten as \p{Mn},
    # pre-P37-2 behavior — the pin here is about Han codepoints only)
    assert_equal "値段の学問", Nabu::Normalize.search_form("値段の学問", language: "ja")
    assert_equal "说文解字", Nabu::Normalize.search_form("说文解字", language: "zho")
    assert_equal "μηνισ", Nabu::Normalize.search_form("μῆνις", language: "grc")
  end

  # The §9 contract for jpn (P38-4 / P38-r1): kyūjitai and shinjitai spellings
  # of one reform pair index as ONE skeleton — the same traditional skeleton the
  # lzh/och Han fold assigns (國), so Japanese old/new and Chinese trad/simp meet
  # rather than fight. The fold is TWO lanes: the 173 jinmeiyō pairs plus the
  # KANJIDIC2-jōyō lane (744 fold entries), which lands the reform pairs whose
  # old form is not a name-kanji (學/学) and admits the polygraphic merges.
  def test_jpn_search_form_folds_kyujitai_and_shinjitai_to_one_skeleton
    assert_equal "國語", Nabu::Normalize.search_form("国語", language: "jpn")
    assert_equal "國語", Nabu::Normalize.search_form("國語", language: "jpn")
    # composes with the lzh Han fold: identical skeleton, not a competing one.
    assert_equal Nabu::Normalize.search_form("國", language: "lzh"),
                 Nabu::Normalize.search_form("国", language: "jpn")
    # the flagship non-name pair 學/学 now folds too (lane 2, KANJIDIC2-jōyō).
    assert_equal "學問", Nabu::Normalize.search_form("学問", language: "jpn")
    assert_equal "學問", Nabu::Normalize.search_form("學問", language: "jpn")
    # a z-cluster glyph (呉/吳/吴, one word) unifies onto its skeleton.
    assert_equal "吳音", Nabu::Normalize.search_form("呉音", language: "jpn")
  end

  # The union invariant extends to the jpn fold: a query in EITHER form covers
  # the indexed jpn skeleton (and the shared skeleton reaches lzh/och too).
  def test_query_forms_covers_the_jpn_reform_spellings
    %w[国 國].each do |query|
      variants = Nabu::Normalize.query_forms(query)
      assert_includes variants, form(query, "jpn"),
                      "query_forms(#{query.inspect}) must cover the jpn document form"
      assert_includes variants, "國", "the shared traditional skeleton is in the union"
    end
  end

  # fold_with_map equality extends to the Han fold (per-codepoint 1→1), and
  # a skeleton match points back at the pristine variant-glyph span.
  def test_fold_with_map_equality_extends_to_lzh
    %w[不亦説乎 子曰學而時習之 说文解字注].each do |text|
      folded, map = Nabu::Normalize.fold_with_map(text, language: "lzh")
      assert_equal Nabu::Normalize.search_form(text, language: "lzh"), folded
      assert_equal folded.length, map.length
    end
  end

  def test_fold_with_map_maps_a_han_skeleton_match_back_to_the_pristine_span
    text = "不亦説乎"
    folded, map = Nabu::Normalize.fold_with_map(text, language: "lzh")
    index = folded.index("說")
    refute_nil index
    assert_equal "説", Nabu::Normalize.nfc(text).chars[map[index]]
  end

  # -- Arabic & Persian (P41-3, conventions.md §9): the OpenITI fold ---------

  OPENITI_FIXTURES = File.expand_path("fixtures/openiti", __dir__)

  # The hamza-carrying alefs (أ إ آ ؤ ئ) canonically DECOMPOSE (U+0623 → ا +
  # U+0654 …), so the generic NFD + \p{Mn} strip already folds them to the
  # bare letter — pinned here because the per-language rule deliberately
  # leaves them out. Tashkeel (U+064B–0652) and the superscript alef (U+0670)
  # are Mn and fall to the same strip; the basmala exercises them together
  # with alef wasla ٱ (U+0671, the one alef with NO decomposition — the rule).
  # All bare words are real OpenITI fixture surface forms.
  def test_arabic_hamza_alefs_and_tashkeel_fall_to_the_generic_fold
    assert_equal "اخري", form("أخرى", "ara") # 0001 Diwan (hamza-alef + maqsura)
    assert_equal "ابراهيم", form("إبراهيم", "ara") # 0500 metadata
    assert_equal "اواره", form("آواره", "fas") # Hafiz ghazal 4
    assert_equal "بسم الله الرحمن الرحيم",
                 form("بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ", "ara"),
                 "tashkeel, shadda, superscript alef and wasla all fold away"
    # the Persian ezafe hamza on final he (بقیهٔ, IbnSina line 33) is Mn too
    assert_equal "بقيه", form("بقیهٔ", "fas")
  end

  # THE fixture-measured maqsura ruling (P41-3): the SAME files spell the
  # same word both ways — فى ×69 vs في ×53 across the four Arabic fixtures
  # (Shamela's undotted final yeh), and the 0646 metadata spells the author's
  # own nisba الخونجى ×2 AND الخونجي ×1. Upstream is internally inconsistent,
  # so ى→ي is mandatory, not optional.
  def test_arabic_folds_alef_maqsura_to_yeh
    assert_equal "في", form("فى", "ara")
    assert_equal form("في", "ara"), form("فى", "ara")
    assert_equal form("الخونجي", "ara"), form("الخونجى", "ara")
  end

  # Taa marbuta ة folds to ه (Arabic-search practice, and the cross-language
  # need: the Persian IbnSina fixture itself writes the Arabic loan وولاة
  # with ة inside Persian text, where native Persian orthography writes ه).
  def test_arabic_folds_taa_marbuta_to_ha
    assert_equal "وكعبه", form("وكعبة", "ara") # 0001 Diwan
    assert_equal "وولاه", form("وولاة", "fas") # IbnSina, Arabic loan in Persian
  end

  # Tatweel (U+0640, Lm — untouched by downcase and the Mn strip) is
  # elongation, never phonemic: dropped entirely (1→0, fold_with_map-safe).
  # Fixture bytes: the Hijri-year marker هـ in the 0646/0500 metadata.
  def test_arabic_strips_tatweel
    assert_equal "646ه", form("646هـ", "ara")
    folded, map = Nabu::Normalize.fold_with_map("646هـ", language: "ara")
    assert_equal "646ه", folded
    assert_equal folded.length, map.length
  end

  # THE cross-language pair (P41-g census): Persian text carries ONLY farsi
  # yeh ی (U+06CC) and keheh ک (U+06A9); Arabic text ONLY ي (U+064A) and ك
  # (U+0643). Both fold to the Arabic skeleton (the lower codepoints), so a
  # Persian-keyboard query finds Arabic text and vice versa. The four
  # Persian-only letters پ چ ژ گ have no Arabic counterpart and stay.
  def test_persian_yeh_and_kaf_fold_to_the_arabic_skeleton
    assert_equal "يكي", form("یکی", "fas") # Hafiz
    assert_equal "پايكوب", form("پایکوب", "fas") # Hafiz ghazal 5 — پ stays
    assert_equal form("يكون", "ara"), form("یکون", "fas"),
                 "one word, two keyboards, one skeleton"
  end

  # ZWNJ (U+200C, Cf — untouched by the generic fold) opens to a SPACE, the
  # cuneiform precedent: each member of a Persian compound becomes its own
  # searchable token (می‌دانی → مي داني — the stem داني is findable alone),
  # matching Lucene's PersianCharFilter practice. Trade-off documented in
  # conventions §9: a fused-typed query (میدانم) does not match — accepted,
  # the corpus itself writes ZWNJ consistently. Real Hafiz fixture bytes.
  def test_persian_zwnj_opens_to_a_space
    assert_equal "مي داني", form("می‌دانی", "fas")
    assert_equal "نكته گوي", form("نکته‌گوی", "fas")
  end

  # Arabic-Indic digits (٠١٢٣ U+0660–0669) and extended Arabic-Indic digits
  # (۰۱۲۳ U+06F0–06F9) are deliberately NOT folded to ASCII: censused ×0
  # across all six OpenITI fixtures (the footnote digits fused to words —
  # حديث2 — are already ASCII). Rules are added on evidence, not symmetry.
  def test_arabic_indic_digits_deliberately_not_folded
    assert_equal "٥", form("٥", "ara")
    assert_equal "۵", form("۵", "fas")
  end

  # The union invariant extends to ara/fas: a query typed on EITHER keyboard
  # covers both languages' indexed skeletons.
  def test_query_forms_covers_the_arabic_and_persian_document_forms
    %w[فى علی می‌دانی نكته وكعبة].each do |query|
      variants = Nabu::Normalize.query_forms(query)
      %w[ara fas].each do |language|
        assert_includes variants, form(query, language),
                        "query_forms(#{query.inspect}) must cover the #{language} document form"
      end
    end
    # the flagship cross-keyboard round-trips, both directions
    assert_includes Nabu::Normalize.query_forms("علی"), form("على", "ara"),
                    "a Persian-typed query reaches the Arabic document form"
    assert_includes Nabu::Normalize.query_forms("نكته"), form("نکته", "fas"),
                    "an Arabic-typed query reaches the Persian document form"
  end

  # fold_with_map equality extends to the ara/fas rule (per-codepoint tr +
  # 1→0 delete), and a skeleton match points back at the pristine span —
  # StoredSnippet renders stored bytes under the highlight.
  def test_fold_with_map_equality_extends_to_arabic_and_persian
    ["فلک آواره به هر سو کندم می‌دانی", "أبو القاسم حمزة بن يوسف"].each do |text|
      %w[fas ara].each do |language|
        folded, map = Nabu::Normalize.fold_with_map(text, language: language)
        assert_equal Nabu::Normalize.search_form(text, language: language), folded
        assert_equal folded.length, map.length
      end
    end
  end

  def test_fold_with_map_maps_an_arabic_skeleton_match_back_to_the_pristine_span
    text = "فلک آواره به هر سو کندم می‌دانی" # Hafiz ghazal 4, stored bytes
    folded, map = Nabu::Normalize.fold_with_map(text, language: "fas")
    index = folded.index("كندم")
    refute_nil index
    start = map[index]
    finish = map[index + "كندم".length - 1] + 1
    assert_equal "کندم", Nabu::Normalize.nfc(text).chars[start...finish].join
  end

  # P41-g verified the OpenITI fixtures NFC-stable; pin it, and pin that
  # ara/fas are NOT on the NFC exemption list (that list is hbo/arc only —
  # Masoretic mark order, nothing Arabic-script). Census: the six P41
  # fixtures plus the two sidecar-era trims (2026-10-18).
  def test_openiti_fixture_bytes_are_nfc_stable_and_not_nfc_exempt
    fixtures = Dir[File.join(OPENITI_FIXTURES, "0*")]
    assert_equal 8, fixtures.length, "every held OpenITI fixture text"
    fixtures.each do |path|
      bytes = File.read(path, encoding: "utf-8")
      assert_equal bytes, Nabu::Normalize.nfc(bytes), "#{File.basename(path)} must be NFC-stable"
    end
    refute Nabu::Normalize.nfc_exempt?("ara")
    refute Nabu::Normalize.nfc_exempt?("fas")
  end

  # -- Korean (ko/okm/oko): the side-dot tone marks and the script boundary --

  # The Hunmin chŏngŭm ŏnhae's opening as ko-wikisource-mk stores it (the
  # 1459 print: hanja bare, the particle 이 joined to them, the side dots
  # U+302E/U+302F after their syllables).
  HUNMIN_OPENING = "世宗御製訓民正音\n國之語音이〮\n나랏〮말〯ᄊᆞ미〮\n異乎中國ᄒᆞ〮야〮"

  # The side dots mark pitch as Greek accents do, but they are spacing
  # marks (Mc), so the generic Mn strip kept them and the undotted
  # quotation missed the print.
  def test_korean_search_form_folds_the_side_dot_tone_marks_out
    folded = form(HUNMIN_OPENING, "okm")
    refute_match(/[〮〯]/, folded)
    assert_includes folded.split, "나랏말ᄊᆞ미"
    %w[ko oko kor okm-Hang].each { |code| assert_equal form("말〯ᄊᆞ미〮", "okm"), form("말〯ᄊᆞ미〮", code), code }
    assert_equal "말ᄊᆞ미", form("말〯ᄊᆞ미〮", "okm")
  end

  # A run of hanja and the hangul the print joins to it index as two words,
  # so the Chinese phrase is found by itself; the boundary cuts both ways.
  def test_korean_search_form_puts_a_word_boundary_between_hanja_and_hangul
    words = form(HUNMIN_OPENING, "okm").split
    assert_includes words, "國之語音"
    assert_includes words, "이"
    assert_includes words, "異乎中國"
    assert_equal "信心檀越 이 金銀七寶", form("信心檀越이 金銀七寶", "ko")
    assert_equal "深妙 ᄒᆞᆫ 法 은", form("深妙ᄒᆞᆫ 法은〮", "okm")
    assert_equal "ᄒᆞᆫ 法", form("ᄒᆞᆫ法", "okm")
  end

  # Keyed by language: Literary Chinese (the hanja of the Korean shelves is
  # filed lzh) and every other language keep their joined runs and dots.
  def test_the_korean_folds_leave_other_languages_untouched
    assert_equal "國之語音이〮", form("國之語音이〮", "lzh")
    assert_equal "國之語音이〮", form("國之語音이〮", "und")
  end

  # Both the dotted query (as the print writes it) and the undotted one reach
  # the folded document; the phrase typed as printed crosses the boundary.
  def test_query_forms_reach_the_korean_document_form
    words = form(HUNMIN_OPENING, "okm").split
    %w[나랏〮말〯ᄊᆞ미〮 나랏말ᄊᆞ미].each do |query|
      assert(Nabu::Normalize.query_forms(query).any? { |variant| words.include?(variant) }, query)
    end
    assert_includes Nabu::Normalize.query_forms("國之語音"), "國之語音"
    assert_includes Nabu::Normalize.query_forms("國之語音이"), "國之語音 이"
    assert_includes Nabu::Normalize.query_forms('"國之語音이〮"'), '"國之語音 이"'
    assert_includes form(HUNMIN_OPENING, "okm"), "國之語音 이", "the phrase's two words stand side by side"
  end

  def test_fold_with_map_equality_extends_to_korean
    [HUNMIN_OPENING, "信心檀越이 金銀七寶", "深妙ᄒᆞᆫ 法은〮 權敎"].each do |text|
      folded, map = Nabu::Normalize.fold_with_map(text, language: "okm")
      assert_equal Nabu::Normalize.search_form(text, language: "okm"), folded
      assert_equal folded.length, map.length
    end
    folded, map = Nabu::Normalize.fold_with_map(HUNMIN_OPENING, language: "okm")
    assert_equal "이", Nabu::Normalize.nfc(HUNMIN_OPENING).chars[map[folded.index("이")]]
    assert_equal "異", Nabu::Normalize.nfc(HUNMIN_OPENING).chars[map[folded.index("異")]]
  end

  # -- Brahmic marks are letters (the Madras Tamil Lexicon collision) ---------

  # The offending bytes: நீதி "justice" (U+0BA8 U+0BC0 U+0BA4 U+0BBF) and
  # நதி "river" (U+0BA8 U+0BA4 U+0BBF) folded to one key — the long ī sign
  # U+0BC0 and the virama U+0BCD are nonspacing marks (Mn), which the
  # generic strip took. 691 headword keys of the Lexicon collided so.
  def test_tamil_vowel_signs_and_the_virama_are_letters_not_diacritics
    niti = "நீதி"
    nati = "நதி"
    refute_equal Nabu::Normalize.search_form(nati, language: "ta"), Nabu::Normalize.search_form(niti, language: "ta")
    assert_equal niti, Nabu::Normalize.search_form(niti, language: "ta")
    kon = "கோண்" # கோண், a Lexicon headword: the virama kept
    assert_equal kon, Nabu::Normalize.search_form(kon, language: "ta")
    assert_equal niti, Nabu::Normalize.query_forms(niti).first, "the query folds the same way"
    assert_equal [niti, [0, 1, 2, 3]], Nabu::Normalize.fold_with_map(niti, language: "ta")
  end

  # The class, not two code points: every nonspacing mark of a Brahmic
  # script survives the fold, in every such script.
  def test_every_brahmic_nonspacing_mark_survives_the_generic_fold
    scripts = Nabu::Normalize::LETTER_MARK_SCRIPTS.map { |script| /\p{#{script}}/ }
    marks = (0x0900..0x1CFF).chain(0xA800..0xABFF, 0x11000..0x11DFF)
                            .map { |code| code.chr(Encoding::UTF_8) }
                            .select { |char| char.match?(/\p{Mn}/) && scripts.any? { |script| char.match?(script) } }
    assert_operator marks.size, :>, 400
    stripped = marks.reject { |mark| Nabu::Normalize.fold_diacritics(mark) == mark.unicode_normalize(:nfc) }
    assert_empty(stripped.map { |mark| format("U+%04X", mark.ord) })
  end

  # A word per held script, its marks kept: Devanagari outside Sanskrit
  # (Hindi, Newar), Bengali, Malayalam, Telugu (ై = U+0C46 U+0C56, both
  # Mn), Kannada, Sinhala, Thai (a tone mark), Burmese, Khmer, and Tibetan
  # outside the transcoded languages (a subjoined consonant).
  def test_brahmic_words_keep_their_marks_in_every_script
    { "hi" => "कुल", "new" => "भाषा", "bn" => "কিছু", "ml" => "മനുഷ്യൻ", "te" => "తైలం",
      "kn" => "ಕನ್ನಡ", "si" => "සිංහල", "th" => "ไม่", "my" => "မြန်မာ", "km" => "ខ្មែរ",
      "dz" => "རྫོང་ཁ" }.each do |language, word|
      assert_equal word, Nabu::Normalize.search_form(word, language: language), language
    end
  end

  # What the strip is for stays as it was: Hebrew and Arabic points, Greek
  # accents, Latin accents, and a Vedic accent (Script Inherited) over a
  # Devanagari letter.
  def test_points_and_accents_are_still_stripped
    assert_equal "בראשית", Nabu::Normalize.search_form("בְּרֵאשִׁית", language: "he")
    assert_equal "كتب", Nabu::Normalize.search_form("كَتَبَ", language: "ara")
    assert_equal "μηνισ", Nabu::Normalize.search_form("μῆνις", language: "grc")
    assert_equal "cafe", Nabu::Normalize.search_form("café", language: "fr")
    assert_equal "कुल", Nabu::Normalize.search_form("क॑ुल", language: "hi")
  end

  # The transcoded languages fold as before: Sanskrit and Classical Tibetan
  # reach IAST/EWTS first, and a mark the transcoder leaves (the Tibetan
  # emphasis mark U+0F37, the Devanagari nukta U+093C) still falls away.
  def test_transcoded_languages_keep_their_index_forms
    assert_equal "dharman", Nabu::Normalize.search_form("धर्मन्", language: "san")
    assert_equal "bsgrubs", Nabu::Normalize.search_form("བསྒྲུབས", language: "xct")
    assert_equal Nabu::Normalize.search_form("ཀ", language: "xct"),
                 Nabu::Normalize.search_form("ཀ༷", language: "xct")
    assert_equal Nabu::Normalize.search_form("क", language: "san"),
                 Nabu::Normalize.search_form("क़", language: "san")
    assert_includes Nabu::Normalize.query_forms("धर्मन्"), "dharman"
  end

  # -- the kept letters: LANGAS's ĉ and ŝ -------------------------------------

  # The offending bytes: the transliteration's ĉ (U+0109) and ŝ (U+015D),
  # precomposed or decomposed (c U+0302), folded to c and s — and the
  # index's tokenizer folds the precomposed letters too, so the index form
  # writes them as ƈ and ʂ.
  def test_quechua_keeps_c_and_s_circumflex_apart_as_index_letters
    assert_equal "yaƈanman", Nabu::Normalize.search_form("yaĉanman", language: "qwc")
    assert_equal "yaƈanman", Nabu::Normalize.search_form("yaĉanman", language: "qwc")
    assert_equal "niʂqap", Nabu::Normalize.search_form("ñiŝqap", language: "qwc")
    assert_equal "ƈʂ", Nabu::Normalize.search_form("ĈŜ", language: "que")
    assert_equal "+ paca.", Nabu::Normalize.search_form("+ Paça.", language: "qwc"), "ç is still folded with c"
    assert_equal "cambro", Nabu::Normalize.search_form("ĉambro", language: "eo"), "other languages unchanged"
    assert_equal %w[paca paƈa], Nabu::Normalize.query_forms("paĉa")
    assert_equal %w[ƈ], Nabu::Normalize.kept_index_letters("Paĉa", language: "qwc")
    assert_empty Nabu::Normalize.kept_index_letters("paĉa", language: "eo")
  end

  # The index's tokenizer must leave the index letters whole (it folds ĉ
  # itself to c) — checked on the engine, not assumed.
  def test_the_index_letters_survive_the_index_tokenizer
    tokens = Nabu::Store::Fts5Tokens.new
    assert_equal [%w[yacanman nisqap], %w[yaƈanman niʂqap]], tokens.streams(["yaĉanman ñiŝqap", "yaƈanman ñiʂqap"])
  ensure
    tokens&.close
  end

  def test_the_kept_letters_fold_per_character_as_the_whole_string
    text = "Runa Indio ñiŝqap machunkuna ñawpa pacha qillqakta yaĉanman"
    folded, map = Nabu::Normalize.fold_with_map(text, language: "qwc")
    assert_equal Nabu::Normalize.search_form(text, language: "qwc"), folded
    assert_equal "ĉ", text.chars[map[folded.index("ƈ")]]
    assert_equal [folded, map], Nabu::Query::FoldMap.fold_with_map(text, language: "qwc")
  end
end
