# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# PennPsdParser unit tests against the real HeliPaD fixture (P40-3) — the
# first 2 whole tree blocks of heliand.psd (OSHeliandC.1.1-5, OSHeliandC.2.5-9).
# Covers the balanced-parenthesis tree reader, sentence=passage minting from
# the (ID …) nodes, surface-text reconstruction with punctuation attachment,
# form-lemma splitting (last hyphen), tag^morphology splitting (first caret),
# CODE marker + empty-category retention in the tokens lane, the serialized
# tree annotation, and the malformed-input error paths.
class PennPsdParserTest < Minitest::Test
  FIXTURE = File.join(Nabu::TestSupport.fixtures("helipad"), "heliand-head.psd")
  URN = "urn:nabu:helipad:OSHeliandC"

  # The full reconstructed surface of the two fixture sentences —
  # byte-pinned NFC Old Saxon (Heliand C, lines 1-5 and 5-9).
  TEXT_1 = "Manega uuaron the sia iro mod gespon, that sia uuord godes uuisean " \
           "bigunnun, reckean that giruni, that thie riceo Crist undar mancunnea " \
           "maritha gifrumida mid uuordun endi mid uuercun."
  TEXT_2 = "That uuolda tho uuisara filo liudo barno loƀon, lera Cristes, " \
           "helag uuord godas, endi mid iro handon scriƀan berethlico an buok, " \
           "huo sia is gibodscip scoldin frummian firiho barn."

  def parser
    Nabu::Adapters::PennPsdParser.new
  end

  def parse
    parser.parse(FIXTURE, urn: URN, language: "osx", title: "Heliand", id_prefix: "OSHeliandC")
  end

  # --- document + passage minting -----------------------------------------

  def test_document_fields
    document = parse
    assert_equal URN, document.urn
    assert_equal "osx", document.language
    assert_equal "Heliand", document.title
    assert_equal FIXTURE, document.canonical_path
  end

  def test_two_tree_blocks_become_two_passages
    assert_equal 2, parse.size
  end

  def test_passage_urns_are_the_id_tails_after_the_stripped_prefix
    passages = parse.to_a
    assert_equal ["#{URN}:1.1-5", "#{URN}:2.5-9"], passages.map(&:urn)
    assert_equal [0, 1], passages.map(&:sequence)
  end

  def test_without_an_id_prefix_the_full_upstream_id_is_the_urn_tail
    document = parser.parse(FIXTURE, urn: URN, language: "osx", title: "Heliand")
    assert_equal "#{URN}:OSHeliandC.1.1-5", document.first.urn
  end

  def test_the_verbatim_upstream_id_rides_the_annotations
    assert_equal "OSHeliandC.1.1-5", parse.first.annotations.fetch("id")
  end

  # --- surface text reconstruction ----------------------------------------

  def test_first_sentence_text_is_the_pinned_old_saxon_opening
    assert_equal TEXT_1, parse.first.text
  end

  def test_second_sentence_text_keeps_the_crossed_b_nfc
    text = parse.to_a.last.text
    assert_equal TEXT_2, text
    assert_includes text, "loƀon", "ƀ (U+0180) survives verbatim"
    assert text.unicode_normalized?(:nfc)
  end

  def test_punctuation_attaches_to_the_preceding_token
    text = parse.first.text
    assert_includes text, "gespon, that", "no space before the comma"
    assert text.end_with?("uuercun."), "the final period attaches"
  end

  def test_text_normalized_is_the_minted_search_form
    first = parse.first
    assert_equal Nabu::Normalize.search_form(first.text, language: "osx"), first.text_normalized
  end

  # --- the tokens lane ------------------------------------------------------

  def test_token_counts_census_both_trees
    first_tokens, second_tokens = parse.map { |passage| passage.annotations.fetch("tokens") }
    assert_equal 49, first_tokens.size, "tree 1: 33 surface tokens + 3 empties + 13 CODE markers"
    assert_equal 44, second_tokens.size, "tree 2: 34 surface tokens + 2 empties + 8 CODE markers"
    assert_equal(13, first_tokens.count { |entry| entry.key?("code") })
    assert_equal(3, first_tokens.count { |entry| entry.key?("empty") })
    assert_equal(8, second_tokens.count { |entry| entry.key?("code") })
    assert_equal(2, second_tokens.count { |entry| entry.key?("empty") })
  end

  def test_form_lemma_split_on_the_last_hyphen
    tokens = parse.first.annotations.fetch("tokens")
    manega = tokens.find { |entry| entry["form"] == "Manega" }
    assert_equal "manag", manega["lemma"]
    uuaron = tokens.find { |entry| entry["form"] == "uuaron" }
    assert_equal "wesan", uuaron["lemma"]
  end

  def test_pos_and_morphology_split_on_the_first_caret
    tokens = parse.first.annotations.fetch("tokens")
    manega = tokens.find { |entry| entry["form"] == "Manega" }
    assert_equal "Q", manega["pos"]
    assert_equal "N^PL", manega["morph"]
    gespon = tokens.find { |entry| entry["form"] == "gespon" }
    assert_equal "GE+VBDI", gespon["pos"]
    assert_equal "3^SG", gespon["morph"]
    assert_equal "spanan", gespon["lemma"]
    iro = tokens.find { |entry| entry["form"] == "iro" }
    assert_equal "PRO$", iro["pos"], "the $ of possessive-pronoun tags survives the caret split"
    assert_equal "N^3^SG", iro["morph"]
  end

  def test_a_morphology_less_tag_mints_no_morph_key
    tokens = parse.first.annotations.fetch("tokens")
    uuisean = tokens.find { |entry| entry["form"] == "uuisean" }
    assert_equal "VB", uuisean["pos"]
    refute uuisean.key?("morph")
  end

  def test_punctuation_leaves_are_tokens_too
    comma = parse.first.annotations.fetch("tokens").find { |entry| entry["form"] == "," }
    assert_equal ",", comma["lemma"]
    assert_equal ",", comma["pos"]
  end

  def test_code_markers_ride_in_order_with_angle_brackets_stripped
    codes = parse.first.annotations.fetch("tokens").filter_map { |entry| entry["code"] }
    assert_equal %w[P_7 COM:HELIAND_C MS_5a F_1 R_1 C R_2 C R_3 C R_4 C R_5], codes,
                 "edition page, manuscript, folio, fitt, verse-line refs and caesurae, in document order"
  end

  def test_the_caesura_marker_sits_between_its_half_lines
    tokens = parse.first.annotations.fetch("tokens")
    uuaron = tokens.index { |entry| entry["form"] == "uuaron" }
    assert_equal "C", tokens[uuaron + 1]["code"], "the <C> caesura follows uuaron (line 1's a-verse ends)"
  end

  def test_empty_categories_keep_their_tag_and_contribute_no_text
    tokens = parse.first.annotations.fetch("tokens")
    assert_equal({ "tag" => "NP-SBJ", "empty" => "*exp*" }, tokens.find { |e| e["empty"] == "*exp*" })
    assert_equal({ "tag" => "CP-REL", "empty" => "*ICH*-1" }, tokens.find { |e| e["empty"] == "*ICH*-1" })
    zero = parse.first.annotations.fetch("tokens").find { |e| e["empty"] == "0" }
    assert_equal "WNP-SBJ-2", zero["tag"]
    refute_includes parse.first.text, "*"
    trace = parse.to_a.last.annotations.fetch("tokens").find { |e| e["empty"] == "*T*-1" }
    assert_equal "ADVP", trace["tag"]
  end

  # --- the syntax lane ------------------------------------------------------

  def test_the_serialized_tree_round_trips_the_block
    tree = parse.first.annotations.fetch("tree")
    assert tree.start_with?("((IP-MAT (CODE <P_7>) (CODE <COM:HELIAND_C>)"),
           "unexpected tree head: #{tree[0, 60].inspect}"
    assert tree.end_with?("(ID OSHeliandC.1.1-5))")
    assert_equal tree.count("("), tree.count(")")
    assert_includes tree, "(GE+VBDI^3^SG gespon-spanan)"
  end

  # --- error paths ----------------------------------------------------------

  def test_unbalanced_parentheses_raise_parse_error
    with_psd("( (IP-MAT (Q^N^PL Manega-manag)\n") do |path|
      error = assert_raises(Nabu::ParseError) { parser.parse(path, urn: URN, language: "osx") }
      assert_match(/unbalanced/, error.message)
    end
  end

  def test_a_stray_atom_between_blocks_raises_parse_error
    with_psd("( (IP-MAT (Q^N^PL a-b)) (ID X.1))\n\nstray\n") do |path|
      assert_raises(Nabu::ParseError) { parser.parse(path, urn: URN, language: "osx") }
    end
  end

  def test_a_block_without_an_id_node_raises_parse_error
    with_psd("( (IP-MAT (Q^N^PL Manega-manag)))\n") do |path|
      error = assert_raises(Nabu::ParseError) { parser.parse(path, urn: URN, language: "osx") }
      assert_match(/\(ID/, error.message)
    end
  end

  def test_a_preterminal_with_multiple_atoms_raises_parse_error
    with_psd("( (IP-MAT (Q^N^PL Manega-manag stray-atom)) (ID X.1))\n") do |path|
      assert_raises(Nabu::ParseError) { parser.parse(path, urn: URN, language: "osx") }
    end
  end

  def test_an_empty_file_raises_parse_error
    with_psd("") do |path|
      assert_raises(Nabu::ParseError) { parser.parse(path, urn: URN, language: "osx") }
    end
  end

  def test_duplicate_ids_raise_parse_error
    block = "( (IP-MAT (Q^N^PL a-b)) (ID X.1))\n"
    with_psd("#{block}\n#{block}") do |path|
      assert_raises(Nabu::ParseError) { parser.parse(path, urn: URN, language: "osx") }
    end
  end

  def test_a_form_only_leaf_mints_a_token_without_a_lemma_claim
    # YCOE-shaped .psd carries NO lemmas (its .pos siblings do): an
    # unhyphenated leaf is a form-only token, never an invented lemma.
    with_psd("( (IP-MAT (NP-SBJ (N Sum))) (ID X.1))\n") do |path|
      document = parser.parse(path, urn: URN, language: "osx")
      token = document.first.annotations.fetch("tokens").first
      assert_equal "Sum", token["form"]
      refute token.key?("lemma")
    end
  end

  # --- the PPCHE conventions profile (P152, the PPCHY fixture) ---------------
  #
  # The Penn historical corpora of English/Yiddish (PPCHE, PPCHY) share the
  # bracketing but not HeliPaD's leaf atoms: no fused lemma (hyphens are
  # part of the word — dovid-noyekhn), split words marked with "@",
  # Hebrew-component glosses as word^gloss, "!" encoded %EXCL%, IDs
  # "FILE,PAGE.N", and CODE-only marker blocks with no ID at all.

  PPCHY_DATA = File.join(Nabu::TestSupport.fixtures("ppchy"), "data")
  LETTER = File.join(PPCHY_DATA, "1478w-letter-regensburg.psd")
  GRINE = File.join(PPCHY_DATA, "1910e-grine-felder.psd")
  COURT = File.join(PPCHY_DATA, "1xxxx-court-testimony.psd")

  def ppche(path, **)
    parser.parse(path, urn: "urn:nabu:ppchy:x", language: "yi", conventions: :ppche, **)
  end

  def test_ppche_code_only_marker_blocks_mint_no_passage
    letter = ppche(LETTER)
    assert_equal 10, letter.size, "12 blocks: <BEGIN_…> and <P_156> are ID-less CODE markers"
    assert_equal "urn:nabu:ppchy:x:156.3", letter.first.urn, "the ID tail after the comma"
    assert_equal "1478W-LETTER-REGENSBURG,156.3", letter.first.annotations.fetch("id")
    assert_equal 2, letter.first.sequence, "markers keep their ordinals (the PROIEL convention)"
  end

  def test_ppche_text_and_tokens_keep_hyphenated_words_whole
    first = ppche(LETTER).first
    assert_equal "liebe froyndin, du liebe kron, ikh kasven dir fil,", first.text
    tokens = first.annotations.fetch("tokens")
    assert_equal({ "form" => "froyndin", "pos" => "N" }, tokens[1], "no lemma is invented")
    assert_equal({ "code" => "{TEXT:di}" }, tokens.find { |t| t.key?("code") })
    stage = ppche(GRINE).first
    assert_includes stage.text, "bay dovid-noyekhn, onheyb friling.",
                    "hyphenated names stay one word — the HeliPaD last-hyphen split would invent a lemma"
  end

  def test_ppche_split_words_rejoin_at_the_at_sign
    stage = ppche(GRINE).first
    assert_includes stage.text, "oyfn yishev", "(P oyf@) (D @n) rejoin as the one written word"
    assert_includes stage.text, "baym tsoym"
    forms = stage.annotations.fetch("tokens").filter_map { |t| t["form"] }
    assert_equal %w[oyf@ @n], forms.values_at(3, 4), "tokens keep the split forms verbatim"
  end

  def test_ppche_glosses_ride_the_token_and_never_render
    host = ppche(LETTER).find { |p| p.urn.end_with?(":156.10") }
    assert_equal "host vol h yomem.", host.text, "*2s* never renders; h^the / yomem^UNKNOWN drop the glosses"
    hebrew = host.annotations.fetch("tokens").select { |t| t["pos"] == "H" }
    assert_equal [{ "form" => "h", "pos" => "H", "gloss" => "the" },
                  { "form" => "yomem", "pos" => "H", "gloss" => "UNKNOWN" }], hebrew
    question = ppche(COURT).find { |p| p.urn.end_with?(":2_c1413_w.8") }
    assert_equal "vos shreybstu", question.text, "the *T*-1 trace drops; shreybs@ @tu rejoin"
  end

  def test_ppche_exclamation_points_decode
    with_psd("( (INTJP (INTJ oy) (PUNC %EXCL%))\n  (ID X,1.1))\n") do |path|
      assert_equal "oy!", ppche(path).first.text, "upstream's Unix-safe %EXCL% is a literal !"
    end
  end

  def test_ppche_a_page_less_id_mints_its_bare_ordinal
    with_psd("( (FRAG (N shtub))\n  (ID 1704E-ELLUSH,.2))\n") do |path|
      assert_equal "urn:nabu:ppchy:x:2", ppche(path).first.urn, "\"FILE,.2\" — no page, the ordinal alone"
    end
  end

  def test_ppche_a_content_block_without_an_id_still_raises
    with_psd("( (IP-MAT (NP-SBJ (PRO ikh)) (VBF kum)))\n") do |path|
      assert_raises(Nabu::ParseError) { ppche(path) }
    end
  end

  def test_ppche_document_metadata_license_and_passage_annotations_pass_through
    document = ppche(COURT, metadata: { "genre" => "Vernacular" }, license_override: "nc",
                            annotate: ->(id) { { "item" => id[/,(\d+)_/, 1] } })
    assert_equal({ "genre" => "Vernacular" }, document.metadata)
    assert_equal "nc", document.license_override
    assert_equal "1", document.first.annotations.fetch("item")
    assert_equal 16, document.size
  end

  # --- the IcePaHC conventions profile (the icepahc fixture, release 2024.03) --
  #
  # Every file opens with a /* … */ CorpusSearch header; atoms are fused
  # form-lemma; tags carry the case as a final -N/-A/-D/-G; split words
  # carry "$"; forms carry <dash/>-style entity markup; (LB |-|) breaks
  # quoted verse; a few blocks have no ID at all.

  ICEPAHC_PSD = File.join(Nabu::TestSupport.fixtures("icepahc"), "psd")
  GRAMMAR = File.join(ICEPAHC_PSD, "1150.firstgrammar.sci-lin.psd")
  FINNBOGI = File.join(ICEPAHC_PSD, "1350.finnbogi.nar-sag.psd")
  JARLMANN = File.join(ICEPAHC_PSD, "1480.jarlmann.nar-sag.psd")
  MAMMA = File.join(ICEPAHC_PSD, "2008.mamma.nar-fic.psd")

  def icepahc(path, **)
    parser.parse(path, urn: "urn:nabu:icepahc:x", language: "isl", conventions: :icepahc, **)
  end

  def test_icepahc_the_header_comment_is_skipped_and_every_tree_is_a_passage
    assert_raises(Nabu::ParseError, "the default profile meets the /* header as a stray atom") do
      parser.parse(GRAMMAR, urn: URN, language: "isl")
    end
    grammar = icepahc(GRAMMAR)
    assert_equal 7, grammar.size
    assert_equal "urn:nabu:icepahc:x:1", grammar.first.urn, "\"FILE,.1\" — the page-less ordinal"
    assert_equal "1150.FIRSTGRAMMAR.SCI-LIN,.1", grammar.first.annotations.fetch("id")
    assert_equal "urn:nabu:icepahc:x:625.1", icepahc(FINNBOGI).first.urn, "\"FILE,625.1\" — page.ordinal"
  end

  def test_icepahc_the_surface_is_the_release_txt_line
    text = "Í flestum löndum setja menn á bækur annað tveggja þann fróðleik er þar innan lands hefir " \
           "gjörst – eða þann annan er minnisamlegastur þykir þó að annars staðar hafi heldur gjörst –"
    assert_equal text, icepahc(GRAMMAR).first.text
  end

  def test_icepahc_fused_lemmas_split_and_the_case_rides_morph
    tokens = icepahc(GRAMMAR).first.annotations.fetch("tokens")
    assert_equal({ "form" => "Í", "lemma" => "í", "pos" => "P" }, tokens[0])
    assert_equal({ "form" => "flestum", "lemma" => "margur", "pos" => "QS", "morph" => "D" }, tokens[1])
    assert_equal({ "form" => "setja", "lemma" => "setja", "pos" => "VBPI" }, tokens[3])
    assert_equal({ "form" => "menn", "lemma" => "maður", "pos" => "NS", "morph" => "N" }, tokens[4])
  end

  def test_icepahc_split_words_rejoin_at_the_dollar_sign
    passage = icepahc(MAMMA).find { |p| p.annotations.fetch("id") == "2008.MAMMA.NAR-FIC,.4" }
    assert passage.text.end_with?("í bílinn."), "(N-A bíl$-bíll) (D-A $inn-hinn) → bílinn"
    forms = passage.annotations.fetch("tokens").filter_map { |t| t["form"] }
    assert_includes forms.each_cons(2).to_a, %w[bíl$ $inn], "tokens keep the split forms verbatim"
  end

  def test_icepahc_entity_markup_decodes_in_form_and_surface_never_in_the_lemma
    passage = icepahc(FINNBOGI).find { |p| p.urn.end_with?(":633.460") }
    assert_equal "Þar bjó þá Drauma-Finni son Þorgeirs.", passage.text
    token = passage.annotations.fetch("tokens").find { |t| t["lemma"]&.include?("finni") }
    assert_equal({ "form" => "Drauma-Finni", "lemma" => "drauma<dash/>finni", "pos" => "NPR", "morph" => "N" },
                 token)
    dash = icepahc(JARLMANN).find { |p| p.urn.end_with?(":183") }.annotations.fetch("tokens")
                            .find { |t| t["pos"] == "," && t["form"] == "-" }
    refute_nil dash, "a bare (, <dash/>) is the punctuation dash, no lemma claimed"
    refute dash.key?("lemma")
  end

  def test_icepahc_verse_line_breaks_ride_the_code_lane
    verse = icepahc(GRAMMAR).find { |p| p.urn.end_with?(":90") }
    assert_equal "Höfðu hart of krafðir hildur óx við það skildir gang", verse.text
    codes = verse.annotations.fetch("tokens").filter_map { |t| t["code"] }
    assert_equal %w[LB LB], codes
  end

  def test_icepahc_an_id_less_block_mints_no_passage_and_is_recorded
    mamma = icepahc(MAMMA, metadata: { "genre" => "Fiction" })
    assert_equal 7, mamma.size, "8 blocks, one without an ID"
    assert_equal [{ "sequence" => 6, "after" => "2008.MAMMA.NAR-FIC,.1745", "text" => "sofandi." }],
                 mamma.metadata.fetch("unidentified_trees")
    assert_equal "Fiction", mamma.metadata.fetch("genre"), "caller metadata still passes through"
    assert_equal 7, mamma.passages.last.sequence, "the ID-less block keeps its ordinal"
    refute icepahc(GRAMMAR).metadata.key?("unidentified_trees"), "nothing to record → no key"
  end

  # --- the FarPaHC conventions profile (the farpahc fixture, version 0.1) -----
  #
  # The IcePaHC scheme (header comment, case-suffixed tags, "$" splits,
  # <dash/> markup, the "FILE,.N" tail) with two real differences: word
  # atoms carry no lemma (only punctuation keeps its fused ".-." shape),
  # and LB is a verb tag (blíva, "become"), never a verse-line break.

  FARPAHC_PSD = File.join(Nabu::TestSupport.fixtures("farpahc"), "farpahc-v0.1", "psd")
  MATTHEW = File.join(FARPAHC_PSD, "1823.ntmatt.rel-bib.psd")

  def farpahc(path, **)
    parser.parse(path, urn: "urn:nabu:farpahc:x", language: "fao", conventions: :farpahc, **)
  end

  def test_farpahc_lb_is_the_verb_bliva_and_stays_on_the_surface
    passage = farpahc(MATTHEW).find { |p| p.urn.end_with?(":568") }
    assert_equal "men tann, ið verður trúfastur til endan, hann skal blíva sáligur.", passage.text
    assert_includes passage.annotations.fetch("tokens"), { "form" => "blíva", "pos" => "LB" }
    refute_includes icepahc(MATTHEW).find { |p| p.urn.end_with?(":568") }.text, "blíva",
                    "the :icepahc profile reads (LB …) as a line break and would drop the verb"
  end

  def test_farpahc_words_carry_no_lemma_and_punctuation_keeps_its_fused_shape
    tokens = farpahc(MATTHEW).find { |p| p.urn.end_with?(":4") }.annotations.fetch("tokens")
    assert_equal [{ "code" => "VS:I_2M" }, { "form" => "Abraham", "pos" => "NPR", "morph" => "N" },
                  { "form" => "átti", "pos" => "VBDI" }, { "form" => "Isák", "pos" => "NPR", "morph" => "A" },
                  { "form" => ";", "lemma" => ";", "pos" => "." }], tokens
  end

  def test_farpahc_shares_the_icepahc_header_split_and_entity_rules
    matthew = farpahc(MATTHEW)
    assert_equal "urn:nabu:farpahc:x:1", matthew.first.urn
    assert_equal "Evangelium Sankta Mathæussa.", matthew.first.text
    assert_equal "Men táið Jesus var borin í Heim í Bethlehem í Judea, á Dögum Herodissa Kongar, sí, tá komu " \
                 "vísir Menn úr Eysturlandi til Jerusalem,",
                 matthew.find { |p| p.urn.end_with?(":59") }.text
    assert_includes matthew.find { |p| p.urn.end_with?(":111") }.text, "Kamelu-Hári"
  end

  # --- the IPCHG conventions profile (the ipchg fixture) ----------------------
  #
  # Header blocks of CODE leaves open every file; atoms are "form=lemma"
  # (or form-only in the unlemmatized ENHG texts); "@" joins orthographic
  # words; some files still spell (CODE <,>) as (META <,>); a few trees
  # lost their ID.

  IPCHG = File.join(Nabu::TestSupport.fixtures("ipchg"), "tree")
  MILLSTAETTER = File.join(IPCHG, "texts-MHG", "1249_millstaetter_baden.ver0_8.txt")
  MOSCOVIA = File.join(IPCHG, "texts-ENHG", "1557_moscovia_austria.ver0_8.txt")
  DREI_SOMMER = File.join(IPCHG, "texts-NHG", "1846_DreiSommer.ver0_8.txt")

  def ipchg(path, **)
    parser.parse(path, urn: "urn:nabu:ipchg:x", language: "gmh", conventions: :ipchg, **)
  end

  def test_ipchg_header_blocks_mint_nothing_and_trees_cite_their_ordinal
    doc = ipchg(MILLSTAETTER)
    assert_equal 7, doc.size, "12 blocks: 4 header blocks, 7 identified trees, 1 tree without its ID"
    assert_equal "urn:nabu:ipchg:x:1", doc.first.urn
    assert_equal "1249_Millstaetter_Rel-sermon_Baden.,1", doc.first.annotations.fetch("id")
    assert_equal 4, doc.first.sequence, "the header blocks keep their ordinals"
    assert_equal "urn:nabu:ipchg:x:45a", ipchg(MOSCOVIA).find { |p| p.urn.end_with?("45a") }&.urn
  end

  def test_ipchg_form_lemma_splits_and_the_surface_reads_the_forms
    first = ipchg(MILLSTAETTER).first
    assert_equal "er habt alle ſíne arbeît verlorn.", first.text
    tokens = first.annotations.fetch("tokens")
    assert_equal({ "form" => "er", "lemma" => "ër", "pos" => "PRO", "morph" => "N^SG" }, tokens[0])
    assert_equal({ "form" => "verlorn", "lemma" => "ver-lièsen", "pos" => "VBN" }, tokens[5])
    assert_equal({ "code" => "." }, tokens.last)
  end

  def test_ipchg_the_no_lemma_placeholder_mints_no_lemma
    tree = ipchg(MILLSTAETTER).find { |p| p.urn.end_with?(":11") }
    token = tree.annotations.fetch("tokens").find { |t| t["form"] == "ma" }
    assert_equal({ "form" => "ma", "pos" => "XX" }, token)
  end

  def test_ipchg_the_at_sign_joins_inside_a_form_and_across_tokens
    seven = ipchg(MILLSTAETTER).find { |p| p.urn.end_with?(":7") }
    assert_includes seven.text, " hâbên beſtânten."
    assert(seven.annotations.fetch("tokens").any? { |t| t["form"] == "hâ@bên" }, "the token keeps the form")
    clitic = ipchg(DREI_SOMMER).find { |p| p.urn.end_with?(":322") }
    assert_includes clitic.text, " im Ganzen ein höchst gefälliges Wesen."
    forms = clitic.annotations.fetch("tokens").filter_map { |t| t["form"] }
    assert_includes forms.each_cons(2).to_a, %w[i@ @m], "the dangling = of i@= is dropped"
  end

  def test_ipchg_a_form_carrying_the_separator_keeps_it_and_splits_on_the_last
    tree = ipchg(DREI_SOMMER).find { |p| p.urn.end_with?(":46") }
    token = tree.annotations.fetch("tokens").find { |t| t["form"]&.start_with?("i@") }
    assert_equal({ "form" => "i@=in", "lemma" => "in", "pos" => "P" }, token)
  end

  def test_ipchg_meta_leaves_ride_the_code_lane_and_unlemmatized_atoms_are_forms
    tree = ipchg(MOSCOVIA, language: "de").first
    assert_equal "woheer der Namen khumbt / sein mancherlay mainung /", tree.text
    tokens = tree.annotations.fetch("tokens")
    assert_equal([{ "code" => "," }, { "code" => "." }], tokens.select { |t| t.key?("code") })
    assert_equal({ "form" => "Namen", "pos" => "N", "morph" => "N^SG" }, tokens.find { |t| t["form"] == "Namen" })
  end

  def test_ipchg_an_id_less_content_tree_is_recorded_not_minted
    trees = ipchg(MILLSTAETTER).metadata.fetch("unidentified_trees")
    assert_equal 1, trees.size
    assert_equal 10, trees.first.fetch("sequence")
    assert_equal "1249_Millstaetter_Rel-sermon_Baden.,22", trees.first.fetch("after")
    assert trees.first.fetch("text").start_with?("Ir holden míneſ trehtíneſ.")
  end

  # --- the PCEEC conventions profile (the pceec2 fixture) ---------------------
  #
  # The PPCHE scheme with "form#lemma" atoms and a (METADATA …) letter
  # record on every tree.

  PCEEC = File.join(Nabu::TestSupport.fixtures("pceec2"), "tree", "data", "lemmatized")
  HENSLO = File.join(PCEEC, "henslo.lem")
  SIGNET = File.join(PCEEC, "signet.lem")

  def pceec(path, **)
    parser.parse(path, urn: "urn:nabu:pceec2:x", language: "en", conventions: :pceec, **)
  end

  def test_pceec_metadata_is_never_text_and_lemmas_split_on_the_hash
    first = pceec(HENSLO).first
    assert_equal "urn:nabu:pceec2:x:F83.16", first.urn
    assert first.text.start_with?("Mr. Allin mey Loue remembered I vnderstoode bey a man which came"), first.text
    tokens = first.annotations.fetch("tokens")
    assert_equal({ "form" => "M=r=.", "pos" => "NPR" }, tokens[0], "the NA lemma mints no key")
    assert_equal({ "form" => "Loue", "lemma" => "love_n1", "pos" => "N" }, tokens[3])
    refute(tokens.any? { |t| t["form"].to_s.include?("WILLIAM_FAWNTE") })
    assert_includes first.annotations.fetch("tree"), "(METADATA (AUTHOR WILLIAM_FAWNTE:MALE:_:1575?:_)"
  end

  def test_pceec_helsinki_codes_decode_in_form_and_surface
    tokens = pceec(SIGNET).flat_map { |p| p.annotations.fetch("tokens") }
    thorn = tokens.find { |t| t["form"]&.include?("þ") }
    refute_nil thorn, "+t decodes to þ"
    refute(tokens.any? { |t| t["form"]&.match?(/\+[tTgGL]/) })
    assert(pceec(SIGNET).any? { |p| p.text.include?("þ") })
  end

  # --- the POMIC conventions profile (the pomic fixture, version 0.1) ---------

  POMIC = Nabu::TestSupport.fixtures("pomic")

  def pomic(stem)
    parser.parse(File.join(POMIC, stem, "#{stem}.psd"), urn: "urn:nabu:pomic:#{stem}", language: "sga",
                                                        id_prefix: stem, conventions: :pomic)
  end

  def test_pomic_the_id_nested_in_the_root_mints_the_tail
    cambrai = pomic("cam")
    assert_equal(%w[0 1 2 3 4 25], cambrai.map { |p| p.urn.split(":").last })
    assert_equal "cam.4", cambrai.passages[4].annotations.fetch("id")
    refute(cambrai.flat_map { |p| p.annotations.fetch("tokens") }.any? { |t| t["form"]&.start_with?("cam.") })
  end

  def test_pomic_the_translation_is_an_annotation_never_text
    first = pomic("cam").first
    assert_equal "in nomine dei summi.", first.text
    assert_equal "In the name of the most high God.", first.annotations.fetch("translation")
    refute(first.annotations.fetch("tokens").any? { |t| t["pos"] == "TRANS:" })
    assert_includes first.annotations.fetch("tree"), "(TRANS: \"In_the_name_of_the_most_high_God.\")"
  end

  def test_pomic_mutations_keep_the_corpus_word_division_and_lenition_is_silent
    sentence = pomic("cam").passages[4]
    assert sentence.text.start_with?("insce in sō as-ber ar fēda īsu fri cach n ōen din cenēlu doīne are n " \
                                     "indarbe"), sentence.text
    tokens = sentence.annotations.fetch("tokens")
    assert_includes tokens, { "form" => "n", "pos" => "NAS" }
    assert_includes tokens, { "tag" => "LEN", "empty" => "LEN" }
    assert_includes tokens, { "form" => "fēda", "pos" => "N", "morph" => "N" }
    assert_includes tokens, { "form" => "as-ber", "pos" => "PV+VB" }, "the hyphen is a preverb boundary"
    assert_includes tokens, { "form" => "din", "pos" => "P+D", "morph" => "D" }
    assert_includes tokens, { "form" => "indarbe", "pos" => "VB-SUBJ" }
    refute_includes sentence.text, "LEN"
  end

  def test_pomic_code_leaves_ride_the_code_lane_and_code_only_trees_mint_nothing
    fingal = pomic("fr")
    assert_equal %w[139 141], fingal.map { |p| p.urn.split(":").last }, "fr.140 is an omitted poem, twice"
    codes = fingal.passages.last.annotations.fetch("tokens").filter_map { |t| t["code"] }
    assert_equal %w[[ ]], codes
    assert_equal "Sing that again,\" said she. .", fingal.first.annotations.fetch("translation")
  end

  def test_pomic_a_tree_wholly_inside_latin_constituents_is_a_latin_passage
    cambrai = pomic("cam")
    assert_equal %w[lat lat lat lat sga sga], cambrai.map(&:language)
    assert_equal "sga", cambrai.language, "the document keeps its Irish code"
    assert_equal "sga", cambrai.passages[5].language, "cam.25: Irish words around the editor's <…> brackets"
  end

  def test_pomic_a_repeated_id_takes_a_numbered_tail
    mass = pomic("mass")
    assert_equal(%w[36 37 37~2], mass.map { |p| p.urn.split(":").last })
    assert_equal(%w[mass.37 mass.37], mass.passages.last(2).map { |p| p.annotations.fetch("id") })
  end

  # The French corpora (MCVF 2.0, PPCHF): forms only; "@" split sites
  # (with the added zero), "#" for a missing apostrophe, "=" unification,
  # split hyphens, parenthesis entities, the silent EOS leaf; ID-less
  # content blocks recorded, never raised.

  MCVF = File.join(Nabu::TestSupport.fixtures("mcvf-ppchf"), "data", "MCVF_2.0_2021", "parsed-files")

  def ppchf(path, **)
    parser.parse(path, urn: "urn:nabu:mcvf-ppchf:x", language: "fro", conventions: :ppchf, **)
  end

  def test_ppchf_markers_mint_nothing_and_the_comma_tail_cites
    doc = ppchf(File.join(MCVF, "1194-chievres-mcvf-p.psd"))
    assert_equal "urn:nabu:mcvf-ppchf:x:[1].4", doc.first.urn
    assert_equal({ "form" => "Sacent", "pos" => "VJ" }, doc.first.annotations.fetch("tokens")[1],
                 "a form-only token; the tag is the pos")
  end

  def test_ppchf_splitting_and_unification_marks_render_the_written_words
    psd = "( (IP-MAT (P a@) (D @u) (NCS roi) (CL m#) (VJ a) (P o@) (D @0) (NCS lit) (CONJS puis=que)\n  " \
          "(ADV d'=ore=en=avant) (VJ est) (PON -) (PRO ce) (PON <paren>) (ADV oui) (PON <$$paren>)\n  " \
          "(P d') (NCS ost) (PONFP EOS))\n  (ID X-MCVF-P,1.2))\n"
    with_psd(psd) do |path|
      passage = ppchf(path).first
      assert_equal "au roi ma o lit puis que d'ore en avant est-ce (oui) d'ost", passage.text
      forms = passage.annotations.fetch("tokens").filter_map { |t| t["form"] }
      assert_equal %w[a@ @u roi m# a o@ @0 lit puis=que d'=ore=en=avant est - ce <paren> oui <$$paren> d' ost EOS],
                   forms, "the tokens keep every form verbatim"
      assert_equal "urn:nabu:mcvf-ppchf:x:1.2", passage.urn
    end
  end

  def test_ppchf_a_leading_dash_keeps_its_space
    with_psd("( (IP-MAT-SPE (PON -) (NP-SBJ (PRO J')) (AJ ay)) (ID X,2.1))\n") do |path|
      assert_equal "- J'ay", ppchf(path).first.text
    end
  end

  def test_ppchf_an_id_less_content_block_is_recorded_not_raised
    with_psd("( (CODE <BEGIN_x>))\n\n( (IP-MAT (VJ dist) (PONFP .)))\n\n( (IP-MAT (VJ vint)) (ID X,1.1))\n") do |path|
      doc = ppchf(path)
      assert_equal 1, doc.size
      assert_equal [{ "sequence" => 1, "text" => "dist." }], doc.metadata.fetch("unidentified_trees")
    end
  end

  def test_an_unknown_conventions_profile_is_an_argument_error
    assert_raises(ArgumentError) { parser.parse(FIXTURE, urn: URN, language: "osx", conventions: :ycoe) }
  end

  private

  def with_psd(content)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "sample.psd")
      File.write(path, content)
      yield path
    end
  end
end
