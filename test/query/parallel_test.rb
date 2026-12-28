# frozen_string_literal: true

require "test_helper"

module Query
  # Nabu::Query::Parallel (P7-4, span-grouped P8-1b): resolve a document or
  # passage urn to its sibling edition of the same CTS work in a target
  # language and SPAN-GROUP the two passage lists by citation suffix. Catalog is
  # a fresh in-memory SQLite seeded through the real Loader (the house
  # store-test pattern).
  class ParallelTest < Minitest::Test
    include StoreTestDB

    GRC_URN = "urn:cts:greekLit:tg1.w1.perseus-grc2"
    ENG_URN = "urn:cts:greekLit:tg1.w1.perseus-eng2"

    def setup
      @catalog = store_test_db
      @source = Nabu::Store::Source.create(
        slug: "src", name: "Source", adapter_class: "TestAdapter", license_class: "attribution"
      )
      @loader = Nabu::Store::Loader.new(db: @catalog, source: @source)
    end

    # -- helpers -------------------------------------------------------------

    def load_edition(urn, language, passages, title: nil, metadata: nil)
      document = Nabu::Document.new(
        urn: urn, language: language, title: title, metadata: metadata || {},
        canonical_path: "/canonical/src/#{urn.split(':').last}.xml"
      )
      passages.each_with_index do |(suffix, text, annotations), index|
        document << Nabu::Passage.new(
          urn: "#{urn}:#{suffix}", language: language, text: text, sequence: index,
          annotations: annotations || {}
        )
      end
      @loader.load([document], full: false)
    end

    def load_default_pair
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν], %w[2 ἄειδε], %w[3 θεά]], title: "Iliad")
      load_edition(ENG_URN, "eng", [%w[pref Preface], %w[1 Wrath], %w[3 goddess]], title: "Iliad (tr.)")
    end

    # A card-cited translation over a line-cited original: grc lines 1.1..1.8,
    # eng cards anchored at 1.1 (owns 1.1–1.4) and 1.5 (owns 1.5–1.8).
    def load_card_pair
      load_edition(GRC_URN, "grc", (1..8).map { |n| ["1.#{n}", "grc#{n}"] }, title: "Odyssey")
      load_edition(ENG_URN, "eng", [["1.1", "Block one"], ["1.5", "Block two"]], title: "Odyssey (tr.)")
    end

    def run_parallel(urn, lang: "eng")
      Nabu::Query::Parallel.new(catalog: @catalog).run(urn, lang: lang)
    end

    def kinds(result)
      result.groups.map(&:kind)
    end

    # -- verse-for-verse: every anchor is a 1:1 pair --------------------------

    # P30 review: the P25/P29 nabu-urn sibling shapes were never wired into
    # the work-pattern chain — riig's 74 -fr siblings, open-etruscan's 1,798
    # -en and itant's -eng/-ita/-dipl were loaded but invisible to
    # --parallel (found live during the P29 tour).
    def test_riig_fr_sibling_pairs
      load_edition("urn:nabu:riig:all-01-01", "xtg", [%w[1 ieuru]], title: "RIIG ALL-01-01")
      load_edition("urn:nabu:riig:all-01-01-fr", "fra", [%w[1 offrit]], title: "RIIG ALL-01-01 (fr)")

      result = run_parallel("urn:nabu:riig:all-01-01:1", lang: "fra")
      assert_equal "fra", result.right&.language, "the riig -fr sibling must pair"
      pairs = result.groups.count { |g| g.kind == :pair }
      assert_equal 1, pairs
    end

    def test_open_etruscan_en_sibling_pairs
      load_edition("urn:nabu:open-etruscan:cr-2.20", "ett", [%w[1 mi]], title: "Cr 2.20")
      load_edition("urn:nabu:open-etruscan:cr-2.20-en", "eng", [%w[1 I]], title: "Cr 2.20 (en)")

      result = run_parallel("urn:nabu:open-etruscan:cr-2.20:1", lang: "eng")
      assert_equal "eng", result.right&.language, "the open-etruscan -en sibling must pair"
    end

    # P31 rider (owner repro 2026-07-19, first etcsl sync): the -en prose
    # siblings loaded but --parallel couldn't reach them — the etcsl tail
    # shape was the journaled P30-7 chain follow-up.
    def test_etcsl_en_sibling_pairs
      load_edition("urn:nabu:etcsl:1.8.2.1", "sux", [%w[A.1 ud]], title: "Lugalbanda")
      load_edition("urn:nabu:etcsl:1.8.2.1-en", "eng", [%w[1 When]], title: "Lugalbanda (en)")

      result = run_parallel("urn:nabu:etcsl:1.8.2.1:A.1", lang: "eng")
      assert_equal "eng", result.right&.language, "the etcsl -en sibling must pair"
    end

    # The prose translation's passages cite by paragraph ordinal (p1, p2 —
    # never equal to a line id), but each carries upstream's own anchor as
    # the "corresp" annotation. The anchor mechanism must read it: p1
    # anchors at A.1 and owns the lines up to the next anchor's (a :block),
    # instead of every group falling one-sided (the owner's first-sync
    # repro: "0 paired, 509 sux only, 34 eng only").
    def test_corresp_annotation_anchors_a_prose_translation
      load_edition("urn:nabu:etcsl:1.8.2.1", "sux",
                   [%w[A.1 ud], %w[A.2 ul], %w[A.3 an], %w[A.4 ki]], title: "Lugalbanda")
      load_edition("urn:nabu:etcsl:1.8.2.1-en", "eng",
                   [["p1", "When...", { "corresp" => "A.1", "lines" => "1-3" }],
                    ["p2", "Then...", { "corresp" => "A.4", "lines" => "4-6" }]],
                   title: "Lugalbanda (en)")

      result = run_parallel("urn:nabu:etcsl:1.8.2.1", lang: "eng")
      blocks = result.groups.select { |g| g.kind == :block }
      assert_equal 1, blocks.size, "p1 owns A.1..A.3 as a block"
      assert_equal ":A.1", blocks.first.covers_first
      assert_equal ":A.3", blocks.first.covers_last
      pairs = result.groups.select { |g| g.kind == :pair }
      assert_equal 1, pairs.size, "p2 anchors at A.4 alone — a 1:1 pair"
      assert_equal 0, result.groups.count { |g| g.kind == :translation },
                   "no prose paragraph falls one-sided when its anchor resolves"
    end

    def test_itant_translation_and_layer_siblings_pair
      load_edition("urn:nabu:itant:oscan-2", "osc", [%w[1 pakis]], title: "ItAnt Oscan 2")
      load_edition("urn:nabu:itant:oscan-2-eng", "eng", [%w[1 Pakis]], title: "ItAnt Oscan 2 (eng)")
      load_edition("urn:nabu:itant:oscan-2-ita", "ita", [%w[1 Pacio]], title: "ItAnt Oscan 2 (ita)")

      assert_equal "eng", run_parallel("urn:nabu:itant:oscan-2:1", lang: "eng").right&.language
      assert_equal "ita", run_parallel("urn:nabu:itant:oscan-2:1", lang: "ita").right&.language
    end

    # P47-r1 (owner report: "elephantine is perfect for --parallel showcase!
    # but it doesn't work at all here"): the registry's siblings: ["-en"]
    # declaration (damaskini mold) pairs ID6 records with their translation
    # siblings by identical page.line suffixes.
    def test_elephantine_en_siblings_pair
      load_edition("urn:nabu:elephantine:100067", "grc",
                   [["convex.1", "(ἔτους) κε"], ["convex.2", "Παμουνι"]], title: "receipt")
      load_edition("urn:nabu:elephantine:100067-en", "eng",
                   [["convex.1", "25th regnal year"], ["convex.2", "Pamounis"]], title: "receipt")

      result = run_parallel("urn:nabu:elephantine:100067:convex.1", lang: "eng")
      assert_equal "eng", result.right&.language
      assert_equal [:pair], kinds(result)
    end

    # ISO 639-2 B/T equivalence (owner repro 2026-07-18: tla-hf siblings are
    # deu, aes siblings are ger — `--parallel ger` must find a deu edition
    # and vice versa, fold-both-sides style).
    def test_parallel_lang_accepts_the_equivalent_iso_code_spelling
      load_edition(GRC_URN, "grc", [%w[1 original]], title: "Work")
      load_edition(ENG_URN, "deu", [%w[1 übersetzt]], title: "Work (de tr.)")

      assert_equal "deu", run_parallel("#{GRC_URN}:1", lang: "ger").right&.language,
                   "ger must reach the deu sibling"
      assert_equal "deu", run_parallel("#{GRC_URN}:1", lang: "de").right&.language,
                   "the two-letter spelling must reach it too"
    end

    def test_verse_for_verse_translation_is_all_pairs
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν], %w[2 ἄειδε], %w[3 θεά]], title: "Iliad")
      load_edition(ENG_URN, "eng", [%w[1 Wrath], %w[2 sing], %w[3 goddess]], title: "Iliad (tr.)")

      result = run_parallel(GRC_URN)
      assert_equal %i[pair pair pair], kinds(result)
      one, two, three = result.groups
      assert_equal ":1", one.anchor
      assert_equal %w[μῆνιν Wrath], [one.originals.first.text, one.translation.text]
      assert_equal "sing", two.translation.text
      assert_equal "goddess", three.translation.text
      refute one.clipped
    end

    # -- coarse span grouping (the owner feedback) ----------------------------

    def test_card_anchor_owns_the_span_up_to_the_next_anchor
      load_card_pair

      result = run_parallel(GRC_URN)
      assert_equal %i[block block], kinds(result)
      first, second = result.groups
      # Anchor 1.1 owns lines 1.1..1.4, once, as a block — no dashed lines.
      assert_equal ":1.1", first.anchor
      assert_equal ":1.1", first.covers_first
      assert_equal ":1.4", first.covers_last
      assert_equal %w[grc1 grc2 grc3 grc4], first.originals.map(&:text)
      assert_equal "Block one", first.translation.text
      refute first.clipped
      # Anchor 1.5 owns the rest.
      assert_equal ":1.5", second.covers_first
      assert_equal ":1.8", second.covers_last
      assert_equal "Block two", second.translation.text
    end

    def test_translation_only_suffix_stays_one_sided_and_never_owns
      load_default_pair # grc [1,2,3]; eng [pref,1,3]

      result = run_parallel(GRC_URN)
      # :pref is eng-only (one-sided); :1 owns 1..2 as a block; :3 is a 1:1 pair.
      assert_equal %i[translation block pair], kinds(result)
      pref, block, pair = result.groups
      assert_equal :translation, pref.kind
      assert_nil pref.originals.first
      assert_equal "Preface", pref.translation.text
      assert_equal %w[μῆνιν ἄειδε], block.originals.map(&:text)
      assert_equal "Wrath", block.translation.text
      assert_equal %w[θεά goddess], [pair.originals.first.text, pair.translation.text]
    end

    def test_original_before_the_first_anchor_is_one_sided
      load_edition(GRC_URN, "grc", [%w[0 proem], %w[1 μῆνιν], %w[2 ἄειδε]], title: "Iliad")
      load_edition(ENG_URN, "eng", [%w[1 Wrath]], title: "Iliad (tr.)")

      result = run_parallel(GRC_URN)
      # :0 precedes the only anchor (:1) → grc-only; :1 owns 1..2 as a block.
      assert_equal %i[original block], kinds(result)
      assert_equal "proem", result.groups.first.originals.first.text
      assert_nil result.groups.first.translation
    end

    # -- passage scope ---------------------------------------------------------

    def test_passage_urn_scopes_to_the_owning_block_clipped_to_that_line
      load_card_pair

      result = run_parallel("#{GRC_URN}:1.2")
      assert_equal ":1.2", result.scope
      # 1.2 is owned by the card anchored at 1.1 — the block still shows, but
      # clipped to the single queried line, coverage intact.
      assert_equal [:block], kinds(result)
      group = result.groups.first
      assert_equal ":1.1", group.anchor
      assert_equal ":1.1", group.covers_first
      assert_equal ":1.4", group.covers_last
      assert group.clipped
      assert_equal ":1.2", group.shown_first
      assert_equal ":1.2", group.shown_last
      assert_equal %w[grc2], group.originals.map(&:text)
      assert_equal "Block one", group.translation.text
    end

    def test_verse_passage_urn_scopes_to_its_pair
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν], %w[2 ἄειδε]], title: "Iliad")
      load_edition(ENG_URN, "eng", [%w[1 Wrath], %w[2 sing]], title: "Iliad (tr.)")

      result = run_parallel("#{GRC_URN}:1")
      assert_equal [:pair], kinds(result)
      refute result.groups.first.clipped
      assert_equal %w[μῆνιν Wrath],
                   [result.groups.first.originals.first.text, result.groups.first.translation.text]
    end

    # -- range composition + clipping (the key regression) --------------------

    def test_mid_card_range_clips_the_block_and_keeps_the_note
      load_card_pair

      result = run_parallel("#{GRC_URN}:1.2-1.3")
      # Only lines 1.2..1.3 are in the slice; the owning card anchored at 1.1
      # still renders, clipped, coverage intact.
      assert_equal [:block], kinds(result)
      group = result.groups.first
      assert_equal ":1.1", group.covers_first
      assert_equal ":1.4", group.covers_last
      assert group.clipped
      assert_equal ":1.2", group.shown_first
      assert_equal ":1.3", group.shown_last
      assert_equal %w[grc2 grc3], group.originals.map(&:text)
    end

    def test_range_starting_inside_a_card_still_shows_the_outside_anchor
      load_card_pair

      # 1.3..1.6 straddles two cards; BOTH owning anchors (1.1 and 1.5) lie
      # partly/wholly outside the slice — the case that used to render all "—".
      result = run_parallel("#{GRC_URN}:1.3-1.6")
      assert_equal %i[block block], kinds(result)
      first, second = result.groups
      assert_equal ":1.1", first.anchor
      assert first.clipped
      assert_equal ":1.3", first.shown_first
      assert_equal ":1.4", first.shown_last
      assert_equal "Block one", first.translation.text, "the card anchored outside the slice still renders"
      assert_equal ":1.5", second.anchor
      assert second.clipped
      assert_equal ":1.5", second.shown_first
      assert_equal ":1.6", second.shown_last
    end

    def test_range_end_not_found_raises_through_parallel
      load_card_pair
      assert_raises(Nabu::Query::Range::Error) { run_parallel("#{GRC_URN}:1.1-9.9") }
    end

    # -- alignment from the translation side ----------------------------------

    def test_alignment_is_symmetric_from_the_translation_side
      load_default_pair

      result = run_parallel(ENG_URN, lang: "grc")
      assert_equal ENG_URN, result.left.urn
      assert_equal GRC_URN, result.right.urn
      # Left is now the eng edition [pref,1,3]; grc [1,2,3]. Anchor grc:1 owns
      # eng pref? No — pref is not in grc, so pref is one-sided; grc:1 pairs 1,
      # grc:2 is grc-only (translation side), grc:3 pairs 3.
      assert_equal ENG_URN, result.left.urn
    end

    # -- sibling selection -------------------------------------------------------

    def test_multiple_lang_siblings_pick_the_highest_version_numerically
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν]])
      load_edition("urn:cts:greekLit:tg1.w1.perseus-eng2", "eng", [%w[1 old]])
      load_edition("urn:cts:greekLit:tg1.w1.perseus-eng10", "eng", [%w[1 new]])

      result = run_parallel(GRC_URN)
      assert_equal "urn:cts:greekLit:tg1.w1.perseus-eng10", result.right.urn,
                   "eng10 beats eng2 numerically (not lexicographically)"
    end

    # Two English translations by different hands (Butler's and Murray's
    # Iliad): the higher version is shown, both sides name their
    # translator, and the other translation is named beside it.
    def test_another_translators_edition_is_named_beside_the_one_shown
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν]], title: "Iliad")
      butler = { "translator" => "Samuel Butler" }
      murray = { "translator" => "A. T. Murray" }
      load_edition("urn:cts:greekLit:tg1.w1.perseus-eng4", "eng", [%w[1 anger]], title: "Iliad", metadata: butler)
      load_edition("urn:cts:greekLit:tg1.w1.perseus-eng3", "eng", [%w[1 wrath]], title: "Iliad", metadata: murray)

      result = run_parallel("#{GRC_URN}:1")
      assert_equal "Samuel Butler", result.right.translator
      assert_nil result.left.translator
      assert_equal([["urn:cts:greekLit:tg1.w1.perseus-eng3", "eng", "A. T. Murray"]],
                   result.other_editions.map { |c| [c.urn, c.language, c.translator] })

      murray = run_parallel("urn:cts:greekLit:tg1.w1.perseus-eng3:1", lang: "grc")
      assert_equal "A. T. Murray", murray.left.translator
      assert_empty murray.other_editions, "one Greek edition: no other edition of the shown language"
    end

    def test_sibling_lookup_never_crosses_works
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν]])
      load_edition("urn:cts:greekLit:tg1.w2.perseus-eng2", "eng", [%w[1 other]])

      result = run_parallel(GRC_URN)
      assert_nil result.right, "an eng edition of a DIFFERENT work is not a sibling"
      assert_empty result.groups
    end

    def test_no_sibling_in_the_requested_language_returns_result_without_right
      load_default_pair

      result = run_parallel(GRC_URN, lang: "lat")
      assert_equal GRC_URN, result.left.urn
      assert_nil result.right
      assert_empty result.groups
    end

    def test_non_cts_urn_has_no_siblings
      load_edition("urn:nabu:ddbdp:aegyptus:89:240", "grc", [%w[1 κτλ]])

      result = run_parallel("urn:nabu:ddbdp:aegyptus:89:240")
      refute_nil result
      assert_nil result.right
    end

    # -- ORACC tablets (P13-4): <tablet-urn> ↔ <tablet-urn>-en ------------------

    TABLET_URN = "urn:nabu:oracc:saao-saa01:P224395"
    TABLET_EN_URN = "urn:nabu:oracc:saao-saa01:P224395-en"

    def load_tablet_pair
      load_edition(TABLET_URN, "akk",
                   [["o.1", "a-na LUGAL"], ["o.2", "ARAD-ka"], ["o.3", "lu šul-mu"], ["o.4", "ša LUGAL"]],
                   title: "SAA 01 175")
      load_edition(TABLET_EN_URN, "eng",
                   [["o.1", "To the king, my lord: your servant. Good health!"], ["o.4", "As to the king."]],
                   title: "SAA 01 175 (English translation)")
    end

    def test_oracc_tablet_finds_its_en_sibling_and_span_groups_the_units
      load_tablet_pair

      result = run_parallel(TABLET_URN)
      assert_equal TABLET_EN_URN, result.right.urn
      # The paragraph unit anchored at o.1 owns tablet lines o.1..o.3 (up to
      # the next anchor) — the card-cited-Homer block, on a tablet.
      assert_equal %i[block pair], kinds(result)
      block = result.groups.first
      assert_equal ":o.1", block.covers_first
      assert_equal ":o.3", block.covers_last
      assert_equal ["a-na LUGAL", "ARAD-ka", "lu šul-mu"], block.originals.map(&:text)
      assert_equal "To the king, my lord: your servant. Good health!", block.translation.text
    end

    def test_oracc_translation_side_resolves_back_to_the_tablet
      load_tablet_pair

      result = run_parallel(TABLET_EN_URN, lang: "akk")
      assert_equal TABLET_EN_URN, result.left.urn
      assert_equal TABLET_URN, result.right.urn
    end

    def test_oracc_tablet_without_a_translation_has_no_sibling
      load_edition(TABLET_URN, "akk", [["o.1", "a-na LUGAL"]])

      result = run_parallel(TABLET_URN)
      assert_nil result.right
      assert_empty result.groups
    end

    def test_oracc_sibling_lookup_never_crosses_tablets
      load_edition(TABLET_URN, "akk", [["o.1", "a-na LUGAL"]])
      load_edition("urn:nabu:oracc:saao-saa01:P224396-en", "eng", [["o.1", "Other tablet."]])

      result = run_parallel(TABLET_URN)
      assert_nil result.right, "an -en document of a DIFFERENT tablet is not a sibling"
    end

    def test_unknown_urn_returns_nil
      load_default_pair
      assert_nil run_parallel("urn:cts:greekLit:tg1.w1.nope")
    end

    # -- Freising monuments (P13-11): bs<n> ↔ bs<n>-dt/-pt/-tr-* -----------------

    BS_URN = "urn:nabu:freising:bs1"

    def load_monument_layers
      load_edition(BS_URN, "sl",
                   [%w[1 GLAGOLITE], %w[2 Bose]], title: "BS I — critical")
      load_edition("#{BS_URN}-dt", "sl",
                   [%w[1 GLAGOLITE·], %w[2 Boſe]], title: "BS I — diplomatic")
      load_edition("#{BS_URN}-tr-slv", "sl",
                   [%w[1 GOVORITE], %w[2 Bog]], title: "BS I — modern Slovene")
      load_edition("#{BS_URN}-tr-eng", "eng",
                   [%w[1 SAY], %w[2 God]], title: "BS I — English")
    end

    def test_freising_monument_finds_its_translation_sibling_as_verse_pairs
      load_monument_layers

      result = run_parallel(BS_URN)
      assert_equal "#{BS_URN}-tr-eng", result.right.urn
      assert_equal %i[pair pair], kinds(result), "line-for-line layers pair 1:1"
      assert_equal(%w[SAY God], result.groups.map { |g| g.translation.text })
    end

    def test_freising_translation_resolves_back_to_the_critical_primary
      load_monument_layers

      result = run_parallel("#{BS_URN}-tr-eng", lang: "sl")
      assert_equal BS_URN, result.right.urn,
                   "the work's own document outranks its -dt/-tr-slv variants"
    end

    def test_freising_sibling_lookup_never_crosses_monuments
      load_edition(BS_URN, "sl", [%w[1 GLAGOLITE]])
      load_edition("urn:nabu:freising:bs2-tr-eng", "eng", [%w[1 If]])

      result = run_parallel(BS_URN)
      assert_nil result.right, "an English layer of a DIFFERENT monument is not a sibling"
    end

    # -- Damaskini witnesses (P23-1): <doc-id> ↔ <doc-id>-en ---------------------

    DAM_URN = "urn:nabu:damaskini:veles--trojanskata"

    def test_damaskini_witness_finds_its_en_sibling_as_verse_pairs
      load_edition(DAM_URN, "chu",
                   [%w[5601 slovo], ["5602", "kako oubi siona"]], title: "Trojanska")
      load_edition("#{DAM_URN}-en", "eng",
                   [%w[5601 Chapter], ["5602", "How he slew Sion"]], title: "Trojanska — English")

      result = run_parallel(DAM_URN)
      assert_equal "#{DAM_URN}-en", result.right.urn
      assert_equal %i[pair pair], kinds(result), "sentence-for-sentence siblings pair 1:1"

      back = run_parallel("#{DAM_URN}-en", lang: "chu")
      assert_equal DAM_URN, back.right.urn, "the -en resolves back to its witness"
    end

    def test_damaskini_sibling_lookup_never_crosses_witnesses
      load_edition(DAM_URN, "chu", [%w[5601 slovo]])
      load_edition("urn:nabu:damaskini:berlinski--slovo-petki-en", "eng", [%w[1 sun]])

      result = run_parallel(DAM_URN)
      assert_nil result.right, "an -en document of a DIFFERENT witness is not a sibling — " \
                               "hyphen-rich doc ids must not confuse the variant split"
    end

    # -- SuttaCentral texts (P26-1): <stem> ↔ <stem>-en --------------------------

    SC_URN = "urn:nabu:suttacentral:sn35.24"

    def test_suttacentral_root_finds_its_en_sibling_as_verse_pairs
      load_edition(SC_URN, "pli",
                   [["1.1", "“Sabbappahānāya vo, bhikkhave, dhammaṁ desessāmi."],
                    ["1.2", "Taṁ suṇātha."]], title: "Pahānasutta")
      load_edition("#{SC_URN}-en", "eng",
                   [["1.1", "“Mendicants, I will teach you the principle for giving up the all."],
                    ["1.2", "Listen …"]], title: "Giving Up")

      result = run_parallel(SC_URN)
      assert_equal "#{SC_URN}-en", result.right.urn
      assert_equal %i[pair pair], kinds(result), "shared segment ids pair 1:1"

      back = run_parallel("#{SC_URN}-en", lang: "pli")
      assert_equal SC_URN, back.right.urn, "the -en resolves back to its root text"
    end

    def test_suttacentral_sibling_lookup_never_crosses_texts
      load_edition(SC_URN, "pli", [["1.1", "Sabbappahānāya"]])
      load_edition("urn:nabu:suttacentral:dhp21-32-en", "eng", [["dhp21:1", "Heedfulness"]])

      result = run_parallel(SC_URN)
      assert_nil result.right, "an -en document of a DIFFERENT text is not a sibling — " \
                               "hyphen-rich range stems must not confuse the variant split"
    end

    # -- I.Sicily records (P34-0): <record> ↔ -en/-it/-translit ------------------

    ISIC_URN = "urn:nabu:isicily:isic000006"

    def test_isicily_translit_sibling_pairs_line_for_line
      load_edition("urn:nabu:isicily:isic003360", "scx", [%w[1 ΡΑΡΟΤΑ]], title: "Vase of Rarota")
      load_edition("urn:nabu:isicily:isic003360-translit", "scx",
                   [%w[1 RAROTA]], title: "Vase of Rarota — transliteration")

      result = run_parallel("urn:nabu:isicily:isic003360", lang: "scx")
      assert_equal "urn:nabu:isicily:isic003360-translit", result.right&.urn,
                   "the layer sibling is reachable by explicit --parallel scx (the itant -dipl stance)"
      assert_equal [:pair], kinds(result), "identical line suffixes pair 1:1"
    end

    def test_isicily_prose_translation_blocks_via_its_corresp_anchor
      load_edition(ISIC_URN, "lat", [%w[1 C·Iulius], %w[2 Felix], %w[3 vixit], %w[4 annis]],
                   title: "Epitaph")
      load_edition("#{ISIC_URN}-en", "eng",
                   [["p1", "Gaius Iulius Felix lived for [--] years.", { "corresp" => "1" }]],
                   title: "Epitaph — English translation")

      result = run_parallel(ISIC_URN, lang: "eng")
      assert_equal "#{ISIC_URN}-en", result.right&.urn
      assert_equal [:block], kinds(result),
                   "the whole-text prose anchors at the first line and owns the record as ONE block " \
                   "— whole-text grain made explicit, never per-line invention"
      block = result.groups.first
      assert_equal ":1", block.covers_first
      assert_equal ":4", block.covers_last

      back = run_parallel("#{ISIC_URN}-en", lang: "lat")
      assert_equal ISIC_URN, back.right&.urn, "the -en resolves back to its record"
    end

    def test_isicily_it_sibling_resolves_beside_the_en_one
      load_edition(ISIC_URN, "lat", [%w[1 C·Iulius]], title: "Epitaph")
      load_edition("#{ISIC_URN}-en", "eng", [["p1", "Gaius…", { "corresp" => "1" }]])
      load_edition("#{ISIC_URN}-it", "ita", [["p1", "Gaio…", { "corresp" => "1" }]])

      assert_equal "#{ISIC_URN}-en", run_parallel(ISIC_URN, lang: "eng").right&.urn
      assert_equal "#{ISIC_URN}-it", run_parallel(ISIC_URN, lang: "ita").right&.urn
    end

    def test_isicily_sibling_lookup_never_crosses_records
      load_edition(ISIC_URN, "lat", [%w[1 C·Iulius]], title: "Epitaph")
      load_edition("urn:nabu:isicily:isic000001-en", "eng", [["p1", "Other record."]])

      result = run_parallel(ISIC_URN, lang: "eng")
      assert_nil result.right, "an -en document of a DIFFERENT record is not a sibling"
    end

    # -- the citation-prefix form (P48-r2, owner repro) --------------------------

    # `show urn:…:1` (a citation prefix plain show lists via the P44 path)
    # used to be "urn not found" under --parallel — the locate chain lacked
    # the prefix probe. --parallel must resolve exactly where show does.
    def test_citation_prefix_urn_resolves_exactly_like_plain_show
      load_card_pair

      result = run_parallel("#{GRC_URN}:1")
      refute_nil result, "a prefix urn plain `show` lists must not be 'urn not found' under --parallel"
      assert_equal ENG_URN, result.right.urn
      assert_equal %i[block block], kinds(result), "the prefix slice covers both cards, unclipped"
      refute result.groups.first.clipped
    end

    def test_citation_prefix_with_no_children_stays_an_honest_miss
      load_card_pair
      assert_nil run_parallel("#{GRC_URN}:9"), "a prefix opening onto nothing is still urn-not-found"
    end

    # -- cross-source pairing over the translation edge (P48-r2) -----------------
    #
    # The Kangyur↔84000 crosswalk: no sibling edition exists within either
    # source, but the links journal holds a kind=translation edge and the
    # e84000 passages carry the parser's folio annotations — the shared Degé
    # page vocabulary. Pairing is at PAGE grain, rendered through the
    # existing :block shapes.

    DK846A = "urn:nabu:derge-kangyur:toh846a"
    E84846A = "urn:nabu:e84000:toh846a"

    def teardown
      @translation_journal&.disconnect
    end

    def translation_journal
      @translation_journal ||=
        Nabu::Store::LinksJournal.migrate!(Nabu::Store::LinksJournal.connect("sqlite::memory:"))
    end

    def seed_translation_edge(from:, to:)
      run_id = Nabu::Store::LinksJournal.record_run!(
        translation_journal, producer: "e84000", scope: "e84000",
                             params: { kind: "translation" }, code_version: "test"
      )
      Nabu::Store::LinksJournal.write_edge!(
        translation_journal, from_urn: from, to_urn: to, kind: "translation",
                             score: nil, run_id: run_id, detail: "translates"
      )
    end

    def run_cross(urn, lang: "eng")
      Nabu::Query::Parallel.new(catalog: @catalog, journal: translation_journal, names: names).run(urn, lang: lang)
    end

    # The registry mirror's names, for the words of a refusal.
    def names
      @names ||= Nabu::Query::RecordLabels.new(
        catalog: @catalog, lects: Nabu::Lects.load(Nabu::TestSupport.fixtures("nabu-lects"))
      )
    end

    def load_buddhist_pair
      load_edition(DK846A, "xct",
                   [["3b.1", "ཀ"], ["3b.2", "ཁ"], ["3b.3", "ག"],
                    ["3b.4", "ང"], ["3b.5", "ཅ"], ["3b.6", "ཆ"]], title: "Toh 846a")
      load_edition(E84846A, "en",
                   [["s.1", "Summary."],
                    ["1.1", "Brahmā, great king Śakra.", { "folios" => ["3b"] }],
                    ["1.2", "Bali, the leader.", { "folios" => ["3b"] }]],
                   title: "The Threefold Ritual")
      seed_translation_edge(from: E84846A, to: DK846A)
    end

    def test_translation_edge_pairs_kangyur_pages_with_english_folio_blocks
      load_buddhist_pair

      result = run_cross(DK846A)
      assert_equal E84846A, result.right&.urn, "the kind=translation edge IS the sibling"
      assert_equal [:block], kinds(result), "one coarse block per folio page run"
      block = result.groups.first
      assert_equal %w[ཀ ཁ ག ང ཅ ཆ], block.originals.map(&:text), "the page's woodblock lines, in order"
      assert_equal ":3b.1", block.covers_first
      assert_equal ":3b.6", block.covers_last
      assert_equal "Brahmā, great king Śakra. Bali, the leader.", block.translation.text,
                   "the covering chunks render once, joined — folio grain is the honest grain"
      assert_equal 0, result.groups.count { |g| g.kind == :translation },
                   "the folio-less summary chunk translates nothing here and never renders one-sided"
    end

    def test_translation_pairing_composes_with_the_page_prefix_form
      load_buddhist_pair

      result = run_cross("#{DK846A}:3b")
      refute_nil result, "the runbook shape: show urn:…:toh846a:3b --parallel"
      assert_equal [:block], kinds(result)
      refute result.groups.first.clipped, "the 3b prefix covers the whole page"

      scoped = run_cross("#{DK846A}:3b.2")
      assert_equal ":3b.2", scoped.scope
      block = scoped.groups.first
      assert block.clipped
      assert_equal ["ཁ"], block.originals.map(&:text)
      assert_equal ":3b.1", block.covers_first, "coverage stays honest under the clip"
    end

    def test_translation_pairing_works_from_the_english_side
      load_buddhist_pair

      result = run_cross(E84846A, lang: "xct")
      assert_equal DK846A, result.right&.urn
      assert_equal %i[original block], kinds(result),
                   "the folio-less summary stays an honest one-sided left row; the folio chunks block"
      block = result.groups.last
      assert_equal ["Brahmā, great king Śakra.", "Bali, the leader."], block.originals.map(&:text)
      assert_equal "ཀ ཁ ག ང ཅ ཆ", block.translation.text, "page 3b's lines render once, joined"

      bo = run_cross(E84846A, lang: "bo")
      assert_equal DK846A, bo.right&.urn, "bo reaches the xct shelf (the Tibetan stage fold)"
    end

    def test_translation_pairing_refuses_a_lang_the_edge_cannot_serve
      load_buddhist_pair

      error = assert_raises(Nabu::Query::Parallel::TranslationMismatch) { run_cross(DK846A, lang: "lat") }
      assert_match(/\ben\b/, error.message, "the honest error names the counterpart's language")
    end

    def test_no_translation_edge_stays_an_honest_miss
      load_edition(DK846A, "xct", [["3b.1", "ཀ"]], title: "Toh 846a")

      result = run_cross(DK846A)
      assert_nil result.right, "a journal without an edge changes nothing"
      assert_empty result.groups
    end

    def test_multi_volume_pairing_matches_volume_prefixed_page_tokens
      load_edition("urn:nabu:derge-kangyur:toh1", "xct", [], title: "Toh 1 (container)",
                                                             metadata: { "container" => true })
      load_edition("urn:nabu:derge-kangyur:toh1-6", "xct",
                   [["1.277b.6", "ka"], ["1.277b.7", "kha"], ["2.1b.1", "ga"]],
                   title: "Toh 1-6", metadata: { "parent" => "toh1" })
      load_edition("urn:nabu:e84000:toh1-6", "en",
                   [["p.1", "Medicines.", { "folios" => ["1.277b"] }],
                    ["2.1", "The boundary.", { "folios" => ["1.277b", "2.1b"] }]],
                   title: "The Chapter on Medicines",
                   metadata: { "collection" => "kangyur", "toh" => ["toh1-6"], "toh_base" => ["toh1"] })
      seed_translation_edge(from: "urn:nabu:e84000:toh1-6", to: "urn:nabu:derge-kangyur:toh1")

      result = run_cross("urn:nabu:derge-kangyur:toh1-6")
      assert_equal "urn:nabu:e84000:toh1-6", result.right&.urn,
                   "the subtext reaches the edge minted on its toh1 container parent"
      # Page grain: the straddling chunk is shown beside both volumes'
      # pages, each page its own block (a straddle never chains pages into
      # one run — the whole-work chain the reader saw on the Lotus Sūtra).
      assert_equal %i[block block], kinds(result)
      first, second = result.groups
      assert_equal ":1.277b.6", first.covers_first
      assert_equal "Medicines. The boundary.", first.translation.text
      assert_equal ":2.1b.1", second.covers_first, "volume-prefixed tokens pair across the volume break"
      assert_equal "The boundary.", second.translation.text
      assert_equal "paragraph 2.1", second.label

      back = run_cross("urn:nabu:e84000:toh1-6", lang: "xct")
      assert_equal "urn:nabu:derge-kangyur:toh1-6", back.right&.urn,
                   "from the English side the container edge refines to the passage-bearing subtext"
    end

    # The strongest claim: BOTH fixture shelves through their real adapters,
    # edges minted by the real P48-6 producer — the owner's post-sync
    # runbook, end to end.
    def test_fixture_end_to_end_the_runbook_pairs_out_of_the_gate
      %w[e84000 derge-kangyur].each do |slug|
        adapter_class = slug == "e84000" ? Nabu::Adapters::E84000 : Nabu::Adapters::DergeKangyur
        source = Nabu::Store::Source.create(slug: slug, name: slug,
                                            adapter_class: adapter_class.name, license_class: "open")
        Nabu::Store::Loader.new(db: @catalog, source: source)
                           .load_from(adapter_class.new, workdir: Nabu::TestSupport.fixtures(slug), full: true)
      end
      Nabu::E84000Translations.new(catalog: @catalog, journal: translation_journal).run("e84000")

      result = run_cross("#{DK846A}:3b")
      assert_equal E84846A, result.right&.urn
      block = result.groups.find { |g| g.kind == :block }
      refute_nil block, "real folio annotations pair the real woodblock page"
      assert_equal 6, block.originals.size, "Degé 846a fills six lines of folio 3b"
      assert_match(/Brahmā, great king Śakra/, block.translation.text)

      multi = run_cross("urn:nabu:derge-kangyur:toh1-6")
      assert_equal "urn:nabu:e84000:toh1-6", multi.right&.urn,
                   "the part publication pairs through its container edge, volume-prefixed"
      assert(multi.groups.any? { |g| g.kind == :block }, "volume-prefixed folio tokens meet")
    end

    # -- visibility (show-family semantics) --------------------------------------

    def test_withdrawn_passages_are_included_and_flagged
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν], %w[2 ἄειδε]], title: "Iliad")
      load_edition(ENG_URN, "eng", [%w[1 Wrath], %w[2 sing]], title: "Iliad (tr.)")
      Nabu::Store::Passage.first(urn: "#{ENG_URN}:1").update(withdrawn: true)

      result = run_parallel(GRC_URN)
      pair = result.groups.find { |group| group.anchor == ":1" }
      assert pair.translation.withdrawn, "parallel is a show-family inspector: withdrawn shown, flagged"
    end

    # -- aligned multi-version texts (the Bibliotheca Polyglotta shape) ----------
    #
    # One text, many columns: v1175-san1 … -lzh2 … -xct2, sentence numbers
    # shared across the columns but each column holding only the sentences
    # its recension has (the long Sanskrit san4 carries the frame sentences
    # only — real shape of the Heart Sūtra on polyglotta.uio.no).

    PG = "urn:nabu:polyglotta-tlb:v1175"

    def load_heart_sutra
      load_edition("#{PG}-san3", "san-Latn", [["4", "āryāvalokiteśvaro"], ["7", "yaḥ kaścic"],
                                              ["8", "rūpaṃ śūnyatā, śūnyataiva rūpam"]])
      load_edition("#{PG}-san4", "san-Latn", [["3", "Evaṃ mayā śrutaṃ"], ["4", "tena ca samayena"],
                                              ["7", "yaḥ kaścic"], ["22", "Evaṃ Śāriputra"]])
      load_edition("#{PG}-lzh2", "lzh", [%w[4 觀自在菩薩], %w[8 色即是空。空即是色。]])
      load_edition("#{PG}-xct2", "xct-Latn", [["4", "spyan ras gzigs"], ["8", "gzugs stong pa’o"]])
    end

    def test_sibling_choice_prefers_the_edition_that_carries_the_queried_sentence
      load_heart_sutra

      result = run_parallel("#{PG}-lzh2:8", lang: "san-Latn")
      assert_equal "#{PG}-san3", result.right&.urn,
                   "san4 is the higher version but holds no sentence 8; san3 does"
      assert_equal [:pair], kinds(result)
      assert_match(/rūpaṃ śūnyatā/, result.groups.first.translation.text)
    end

    # Three Greek editions of one commentary (the real shape: First1K's
    # edition, the CLLG edition and the CAG-TEI page-and-line edition of
    # the same work). When no edition carries the queried passage, the one
    # whose citation keys the document shares is preferred before the
    # version rule — never the page-and-line edition that shares none.
    def test_sibling_choice_prefers_the_edition_sharing_the_documents_keys
      work = "urn:cts:greekLit:tlg2001.tlg040"
      load_edition("#{work}.1st1K-grc1", "grc", [%w[1 πρῶτον], %w[2 δεύτερον]])
      load_edition("#{work}.cllg-grc1", "grc", [%w[pr προοίμιον], %w[2 δεύτερον]])
      load_edition("#{work}.humanitext-grc1", "grc", [["1.1", "σελὶς α"], ["1.2", "σελὶς β"]])

      result = run_parallel("#{work}.1st1K-grc1:1", lang: "grc")
      assert_equal "#{work}.cllg-grc1", result.right&.urn,
                   "neither carries :1; the CLLG edition shares :2, the page-and-line edition nothing"
    end

    def test_unnamed_language_takes_english_when_held
      load_default_pair

      result = run_parallel("#{GRC_URN}:1", lang: nil)
      assert_equal ENG_URN, result.right&.urn
    end

    def test_unnamed_language_falls_back_to_the_first_language_the_work_is_held_in
      load_heart_sutra

      result = run_parallel("#{PG}-lzh2:8", lang: nil)
      assert_equal "#{PG}-san3", result.right&.urn, "no English: the Sanskrit column, as upstream orders it"
      assert_equal ["xct-Latn"], result.other_languages, "the Tibetan is named as also held"
    end

    def test_a_named_language_not_held_names_the_languages_that_are
      load_heart_sutra

      result = run_parallel("#{PG}-lzh2:8", lang: "eng")
      assert_nil result.right
      assert_equal %w[san-Latn xct-Latn], result.other_languages
    end

    # -- no language named: the other side of the passage's own pairing --------
    #
    # A reader on a translation page asks for "the translation beside it"
    # and names no language: the view takes the OTHER side of the stored
    # translation link, whatever its language — never English beside
    # English (the reader's report from the English Lotus Sūtra page).

    def test_unnamed_language_from_the_english_side_takes_the_linked_original
      load_buddhist_pair

      result = run_cross("#{E84846A}:1.1", lang: nil)
      assert_equal DK846A, result.right&.urn, "the link's other side, in Tibetan, not a refusal"
      assert_equal :folio, result.alignment
      assert_empty result.other_languages, "the link has one counterpart; nothing else to offer"
    end

    def test_unnamed_language_from_the_original_side_takes_the_linked_translation
      load_buddhist_pair

      result = run_cross("#{DK846A}:3b.2", lang: nil)
      assert_equal E84846A, result.right&.urn
      assert_equal :folio, result.alignment
    end

    # A named language the link cannot serve is still refused, in words a
    # reader can act on: no command-line flags, the language by name.
    def test_a_refused_language_is_explained_without_flags
      load_buddhist_pair

      error = assert_raises(Nabu::Query::Parallel::TranslationMismatch) { run_cross(DK846A, lang: "lat") }
      refute_match(/--[a-z]/, error.message)
      refute_match(/urn:/, error.message, "no address handed out as an instruction")
      assert_match(/English/, error.message)
    end

    # Three counterparts of one work (the ItAnt shape: an Oscan original,
    # an English and an Italian translation): a non-English page takes
    # English first; the English page takes the original; the rest are
    # named; the passage's own language is never offered.
    def load_itant_three
      load_edition("urn:nabu:itant:oscan-2", "osc", [%w[1 pakis]], title: "ItAnt Oscan 2")
      load_edition("urn:nabu:itant:oscan-2-ita", "ita", [%w[1 Pacio]], title: "ItAnt Oscan 2 (ita)")
      load_edition("urn:nabu:itant:oscan-2-eng", "eng", [%w[1 Pakis]], title: "ItAnt Oscan 2 (eng)")
    end

    def test_three_counterparts_from_the_original_take_english_first
      load_itant_three

      result = run_parallel("urn:nabu:itant:oscan-2:1", lang: nil)
      assert_equal "eng", result.right&.language
      assert_equal ["ita"], result.other_languages
      assert_equal :translation, result.role, "the work's own document is the original"
    end

    def test_three_counterparts_from_the_english_take_the_original
      load_itant_three

      result = run_parallel("urn:nabu:itant:oscan-2-eng:1", lang: nil)
      assert_equal "osc", result.right&.language, "the original, not the Italian that sorts first"
      assert_equal :original, result.role
      assert_equal ["ita"], result.other_languages
    end

    def test_three_counterparts_from_the_italian_take_english
      load_itant_three

      result = run_parallel("urn:nabu:itant:oscan-2-ita:1", lang: nil)
      assert_equal "eng", result.right&.language
      assert_equal ["osc"], result.other_languages
    end

    def test_unnamed_language_never_pairs_the_passage_with_its_own_language
      load_edition(GRC_URN.sub("grc2", "eng1"), "eng", [%w[1 Wrath]], title: "Iliad (older tr.)")
      load_edition(ENG_URN, "eng", [%w[1 Anger]], title: "Iliad (tr.)")
      load_edition(GRC_URN, "grc", [%w[1 μῆνιν]], title: "Iliad")

      result = run_parallel("#{ENG_URN}:1", lang: nil)
      assert_equal "grc", result.right&.language, "an English page is never shown another English beside it"
    end

    # -- the counterpart is the passage's own: folio grain, never a chain ------
    #
    # 84000's English marks the Degé folios each paragraph runs over. Prose
    # paragraphs straddle page breaks all the time, so a pairing that let
    # one straddle pull in the next page, and that page's paragraphs the
    # one after, chained the whole work into one block — every English
    # paragraph was shown beside the opening of the Tibetan.

    def load_straddling_pair
      load_edition(DK846A, "xct",
                   [["3b.1", "ཀ"], ["3b.2", "ཁ"], ["4a.1", "ག"], ["4a.2", "ང"], ["4b.1", "ཅ"], ["4b.2", "ཆ"]],
                   title: "Toh 846a")
      load_edition(E84846A, "en",
                   [["s.1", "Summary."],
                    ["1.1", "One.", { "folios" => ["3b"] }],
                    ["1.2", "Two.", { "folios" => %w[3b 4a] }],
                    ["1.3", "Three.", { "folios" => ["4a"] }],
                    ["1.4", "Four.", { "folios" => %w[4a 4b] }],
                    ["1.5", "Five.", { "folios" => ["4b"] }]],
                   title: "The Threefold Ritual")
      seed_translation_edge(from: E84846A, to: DK846A)
    end

    def test_an_english_paragraph_is_shown_beside_its_own_folio
      load_straddling_pair

      result = run_cross("#{E84846A}:1.3", lang: nil)
      assert_equal 1, result.groups.size
      block = result.groups.first
      assert_equal "ག ང", block.translation.text, "folio 4a only — not the chain from the first page"
      assert_equal "folio 4a", block.label

      straddle = run_cross("#{E84846A}:1.2", lang: nil).groups.first
      assert_equal "ཀ ཁ ག ང", straddle.translation.text
      assert_equal "folios 3b–4a", straddle.label
    end

    def test_a_whole_english_document_never_chains_into_one_block
      load_straddling_pair

      result = run_cross(E84846A, lang: nil)
      blocks = result.groups.select { |g| g.kind == :block }
      assert_operator blocks.size, :>=, 4, "one block per distinct folio set, not one for the work"
      assert_equal :folio, result.alignment
    end

    def test_a_tibetan_line_is_shown_beside_the_paragraphs_on_its_page
      load_straddling_pair

      result = run_cross("#{DK846A}:4b.1", lang: nil)
      block = result.groups.first
      assert_equal "Four. Five.", block.translation.text, "the paragraphs that run over folio 4b, nothing else"
      assert_equal "paragraphs 1.4–1.5", block.label
    end

    # The Degé text whose shelf runs one stray line into the next volume
    # (toh112: 2,344 lines of volume 50, one of volume 51) cites every page
    # volume-prefixed ("50.129a"); 84000's English, inside one volume,
    # marks the folio bare ("129a"). A bare mark meets the page of that
    # number in the text's first volume that holds it.
    def test_bare_folio_marks_meet_a_volume_prefixed_text
      load_edition("urn:nabu:derge-kangyur:toh112", "xct",
                   [["50.129a.1", "ka"], ["50.129a.2", "kha"], ["50.129b.1", "ga"], ["51.1a.1", "nga"]],
                   title: "Toh 112")
      load_edition("urn:nabu:e84000:toh112", "en",
                   [["1.1", "First.", { "folios" => ["129a"] }], ["1.2", "Second.", { "folios" => ["129b"] }]],
                   title: "The White Lotus of Compassion")
      seed_translation_edge(from: "urn:nabu:e84000:toh112", to: "urn:nabu:derge-kangyur:toh112")

      result = run_cross("urn:nabu:e84000:toh112:1.2", lang: nil)
      assert_equal :folio, result.alignment, "the marks are used, not dropped as unmatched"
      assert_equal "ga", result.groups.first.translation.text
      assert_equal "folio 129b (volume 50)", result.groups.first.label

      back = run_cross("urn:nabu:derge-kangyur:toh112:50.129a.2", lang: nil)
      assert_equal "First.", back.groups.first.translation.text
    end

    # 84000 numbers some texts' folios otherwise than the held Degé block
    # (toh509: the English marks 41b–42b, the held lines run 24b–25b; toh1066
    # one folio apart). When no mark meets a held page and both sides run
    # over as many pages, the marked pages are the held pages in order —
    # paired at folio grain, each label naming the translation's own mark.
    def test_folio_marks_numbered_otherwise_are_mapped_in_order
      load_edition("urn:nabu:derge-kangyur:toh509", "xct",
                   [["24b.6", "ka"], ["24b.7", "kha"], ["25a.1", "ga"], ["25b.1", "nga"]], title: "Toh 509")
      load_edition("urn:nabu:e84000:toh509", "en",
                   [["s.1", "Summary."], ["1.1", "One.", { "folios_by_toh" => { "toh509" => ["41b"] } }],
                    ["1.2", "Two.", { "folios_by_toh" => { "toh509" => %w[41b 42a] } }],
                    ["1.3", "Three.", { "folios_by_toh" => { "toh509" => ["42b"] } }]],
                   title: "A Dhāraṇī")
      seed_translation_edge(from: "urn:nabu:e84000:toh509", to: "urn:nabu:derge-kangyur:toh509")

      result = run_cross("urn:nabu:e84000:toh509:1.3", lang: nil)
      assert_equal :folio, result.alignment, "paired by folio, not as whole works"
      assert_equal "nga", result.groups.first.translation.text
      assert_equal "folio 25b (42b in the translation)", result.groups.first.label

      back = run_cross("urn:nabu:derge-kangyur:toh509:25a.1", lang: nil)
      assert_equal :folio, back.alignment
      assert_equal "Two.", back.groups.first.translation.text
    end

    # -- a pair aligned only as whole works --------------------------------
    #
    # When the translation carries no marks of the original's pages the
    # pair is known only as whole works. The record says so, and the
    # passage is shown beside a proportional window of the other side,
    # labelled approximate — never the first lines of the work presented
    # as its counterpart.

    def load_unmarked_pair
      load_edition(DK846A, "xct", (1..40).map { |n| ["#{(n / 8) + 1}a.#{(n % 8) + 1}", "line#{n}"] },
                   title: "Toh 846a")
      load_edition(E84846A, "en", (1..10).map { |n| ["1.#{n}", "Para #{n}."] }, title: "The Threefold Ritual")
      seed_translation_edge(from: E84846A, to: DK846A)
    end

    def test_a_whole_work_pair_says_so_and_opens_the_other_side_proportionally
      load_unmarked_pair

      result = run_cross("#{E84846A}:1.9", lang: nil)
      assert_equal :whole_work, result.alignment
      refute_nil result.alignment_note
      refute_match(/--[a-z]|urn:/, result.alignment_note)
      block = result.groups.first
      assert block.approximate, "the window is labelled approximate"
      refute_match(/\bline1\b/, block.translation.text, "never the opening lines")
      assert_match(/\bline3[2-9]\b/, block.translation.text, "nine tenths in, roughly nine tenths along")
      assert_match(/approximate/, block.label)
    end
  end
end
