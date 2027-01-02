# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Store::SameSentenceLinks: the derived "same sentence" link between
  # sources. A collector corpus (glaux) holds hand-annotated sentences it
  # took over from treebanks the library also holds (proiel, and ud's
  # conversion of proiel); every source keeps its own copy, and the link
  # lets library-wide gold totals count each such sentence once — but only
  # when the copies are one text (Store::SentenceIdentity): two
  # manuscripts' identical verse and a formula shared by two works stay
  # two sentences. The rig is the lemma-rollup one: real catalog rows and
  # the real Indexer building passage_lemmas (the gold marking) into an
  # on-disk fulltext file the builder ATTACHes. The sentences, urns and
  # identity fields are real catalogue rows (2026-12-13).
  class SameSentenceLinksTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    LINKS = Nabu::Store::SameSentenceLinks
    PRECEDENCE = %w[proiel torot ud glaux].freeze
    # John 1.1 — PROIEL sentence 18375 (proiel greek-nt; ud's PROIEL conversion keeps the id).
    VERSE = "Ἐν ἀρχῇ ἦν ὁ λόγος, καὶ ὁ λόγος ἦν πρὸς τὸν θεόν."
    VERSE_BARE = "εν αρχη ην ο λογοσ και ο λογοσ ην προσ τον θεον" # the grc fold: accents, breathings, ς→σ
    GREEK_NT = "urn:nabu:proiel:greek-nt"
    UD_PROIEL = "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"
    GLAUX_JOHN = "urn:nabu:glaux:0031-004"

    def setup
      @dir = Dir.mktmpdir("nabu-same-sentence")
      @fulltext_path = File.join(@dir, "fulltext.sqlite3")
      @catalog = store_test_db
      @proiel = source("proiel")
      @ud = source("ud")
      @glaux = source("glaux")
    end

    def teardown
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    # -- rig -----------------------------------------------------------------

    def source(slug)
      Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter", license_class: "open")
    end

    def document(source, urn, language: "grc", withdrawn: false, title: urn, metadata: {})
      Nabu::Store::Document.create(source_id: source.id, urn: urn, title: title, language: language,
                                   content_sha256: "x", revision: 1, withdrawn: withdrawn,
                                   metadata_json: JSON.generate(metadata))
    end

    # One passage whose text is +text+ and whose tokens each carry a lemma
    # (the word itself); +tier+ declares the per-passage lemma tier the way
    # GLAUx marks its hand-annotated sentences; +id+ is the urn tail (the
    # upstream sentence id), +fields+ further annotation fields, +lemma_key+
    # the token key the source's lemmas ride (LemmaKeys: bhsa, dss).
    def passage(doc, sequence, text, language: "grc", tier: nil, withdrawn: false, id: sequence, fields: {},
                lemma_key: "lemma")
      words = text.split.map { |word| word.gsub(/\p{P}/, "") }
      annotations = { "tokens" => words.map { |word| { lemma_key => word, "form" => word } } }.merge(fields)
      annotations["lemma_tier"] = tier if tier
      Nabu::Store::Passage.create(
        document_id: doc.id, urn: "#{doc.urn}:#{id}", sequence: sequence, language: language,
        text: text, text_normalized: Nabu::Normalize.search_form(text, language: language),
        annotations_json: JSON.generate(annotations),
        content_sha_raw: "x", revision: 1, withdrawn: withdrawn
      )
    end

    def index!
      fulltext = Nabu::Store.connect_fulltext(@fulltext_path)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: fulltext, lemma_tiers: { "glaux" => "silver" })
    ensure
      fulltext&.disconnect
    end

    def build!(precedence: PRECEDENCE, identity: nil, editions: nil)
      LINKS.rebuild!(catalog: @catalog, fulltext_path: @fulltext_path, precedence: precedence, identity: identity,
                     editions: editions)
    end

    def links
      @catalog[LINKS::TABLE].order(:passage_id).all
    end

    def link(passage)
      @catalog[LINKS::TABLE].where(passage_id: passage.id).first
    end

    # John 1.1 in proiel, ud's PROIEL conversion and GLAUx.
    def john(glaux_tier: "gold")
      [passage(document(@proiel, GREEK_NT), 1, VERSE, id: 18_375),
       passage(document(@ud, UD_PROIEL), 1, "ἐν ἀρχῇ ἦν ὁ λόγος καὶ ὁ λόγος ἦν πρὸς τὸν θεόν", id: 18_375),
       passage(document(@glaux, GLAUX_JOHN), 1, VERSE.delete(","), tier: glaux_tier, id: 520_400)]
    end

    # -- the normalized key ----------------------------------------------------

    def test_the_key_text_drops_punctuation_and_collapses_whitespace_over_the_stored_fold
      folded = Nabu::Normalize.search_form(VERSE, language: "grc")
      assert_equal VERSE_BARE, LINKS.key_text(folded)
      elided = Nabu::Normalize.search_form("δ' ἀπ’  αὐτοῦ·", language: "grc")
      assert_equal "δ απ αυτου", LINKS.key_text(elided)
      assert_equal "", LINKS.key_text(" ,;. ")
    end

    # -- linking -----------------------------------------------------------------

    def test_identical_gold_sentences_in_three_sources_form_one_group_with_the_precedence_primary
      p, u, g = john
      index!
      summary = build!

      ids = links.map { _1[:passage_id] }
      assert_equal [p.id, u.id, g.id].sort, ids
      assert_equal 1, links.map { _1[:group_key] }.uniq.size, "one group across the three copies"
      assert(links.all? { _1[:linked] })
      assert link(p)[:counted], "proiel is the origin treebank: its copy is the primary"
      refute link(u)[:counted], "ud's copy (the same PROIEL sentence id) is discounted"
      refute link(g)[:counted], "glaux's copy (the New Testament, tlg0031) is discounted"
      assert_equal 12, link(g)[:words]
      assert_equal 9, link(g)[:gold_lemmas], "passage_lemmas grain: one row per distinct lemma"
      assert_equal 1, summary.groups
      assert_equal 3, summary.linked_sentences
      assert_equal 2, summary.discounted_sentences
    end

    def test_precedence_is_the_declared_list_not_the_slug_order
      p = passage(document(@proiel, GREEK_NT), 1, VERSE, id: 18_375)
      g = passage(document(@glaux, GLAUX_JOHN), 1, VERSE, tier: "gold")
      index!
      build!(precedence: %w[glaux proiel])
      assert link(g)[:counted]
      refute link(p)[:counted]
    end

    def test_unlisted_sources_rank_below_the_listed_ones_in_slug_order
      zeta = source("zeta")
      alpha = source("alpha")
      z = passage(document(zeta, "urn:z:jn"), 1, VERSE)
      a = passage(document(alpha, "urn:a:jn"), 1, VERSE)
      g = passage(document(@glaux, GLAUX_JOHN), 1, VERSE, tier: "gold")
      # A declared text the three hold (the config's identity: texts: shape).
      identity = Nabu::Store::SentenceIdentity::Table.new(
        texts: [["new-testament", [["zeta", nil], ["alpha", "urn:a:jn"]]]], lasla_works: {}
      )
      index!
      build!(identity: identity)
      assert link(g)[:counted], "a listed source outranks every unlisted one"
      refute link(a)[:counted]
      refute link(z)[:counted]

      @catalog[LINKS::TABLE].delete
      build!(precedence: [], identity: identity)
      assert link(a)[:counted], "with nothing listed, slug order decides"
      refute link(z)[:counted]
    end

    def test_one_source_holding_a_sentence_twice_is_not_a_link
      doc = document(@proiel, GREEK_NT)
      passage(doc, 1, VERSE)
      passage(doc, 2, VERSE)
      index!
      summary = build!
      assert_empty links, "two copies inside one source are two sentences of that source"
      assert_equal 0, summary.groups
    end

    def test_copies_beyond_the_primary_count_stay_counted
      # proiel holds the sentence once, glaux twice: one glaux copy is the
      # proiel sentence, the other has no counterpart and stays counted —
      # the component counts max(copies per source) = 2 sentences.
      p = passage(document(@proiel, GREEK_NT), 1, VERSE)
      gdoc = document(@glaux, GLAUX_JOHN)
      g1 = passage(gdoc, 1, VERSE, tier: "gold")
      g2 = passage(gdoc, 2, VERSE, tier: "gold")
      index!
      build!
      assert link(p)[:counted]
      refute link(g1)[:counted], "the lower passage id is the one matched to the primary"
      assert link(g2)[:counted]
    end

    # Herodotus 1.170 is in PROIEL, in both of ud's Greek treebanks
    # (UD_Ancient_Greek-Perseus and UD_Ancient_Greek-PROIEL) and in GLAUx:
    # ud holds one text twice, in two of its own treebanks, so its two
    # copies are one sentence, not two. Real catalogue rows (2027-01-01).
    def test_one_text_in_two_treebanks_of_one_source_counts_once
      text = "Ἴωνες μέν νυν οὐκ ἐπείθοντο."
      p = passage(document(@proiel, "urn:nabu:proiel:hdt"), 1, text, id: 64_893)
      perseus = passage(document(@ud, "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-train"), 1, text,
                        id: "tlg0016.tlg001.perseus-grc1.1.tb.xml@525")
      ud_proiel = passage(document(@ud, "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"), 1, text.delete("."),
                          id: 64_893)
      g = passage(document(@glaux, "urn:nabu:glaux:0016-001"), 1, text, tier: "gold", id: 55_822)
      index!
      summary = build!

      assert link(p)[:counted]
      refute link(perseus)[:counted], "ud's Perseus treebank copy is the PROIEL sentence"
      refute link(ud_proiel)[:counted], "so is ud's PROIEL treebank copy: one text held twice inside ud"
      refute link(g)[:counted]
      assert_equal 3, summary.discounted_sentences

      @catalog[LINKS::TABLE].delete
      build!(editions: [])
      assert_equal 1, [perseus, ud_proiel].count { link(_1)[:counted] },
                   "undeclared, a source's copies count per row (max copies per source)"
    end

    # Within one treebank a sentence repeated is two sentences: the
    # declaration keys the treebank, never the split file.
    def test_a_repeat_inside_one_treebank_stays_counted
      text = "Ἴωνες μέν νυν οὐκ ἐπείθοντο."
      passage(document(@proiel, "urn:nabu:proiel:hdt"), 1, text, id: 64_893)
      train = passage(document(@ud, "urn:nabu:ud:greek-proiel:grc_proiel-ud-train"), 1, text, id: 64_893)
      dev = passage(document(@ud, "urn:nabu:ud:greek-proiel:grc_proiel-ud-dev"), 1, text, id: 64_893)
      index!
      build!
      assert_equal 1, [train, dev].count { link(_1)[:counted] }, "two splits of one treebank: max copies per source"
    end

    def test_only_gold_sentences_link
      passage(document(@proiel, GREEK_NT), 1, VERSE)
      passage(document(@glaux, GLAUX_JOHN), 1, VERSE) # an automatic (silver) GLAUx sentence
      index!
      build!
      assert_empty links
    end

    def test_languages_never_link_across_each_other
      passage(document(@proiel, "urn:nabu:proiel:latin-nt", language: "lat"), 1,
              "et dixit eis hoc est corpus meum", language: "lat")
      passage(document(@ud, "urn:nabu:ud:latin-perseus:la_perseus-ud-train", language: "la"), 1,
              "et dixit eis hoc est corpus meum", language: "la", id: "tlg0031.tlg027.perseus-lat1.tb.xml@5")
      index!
      build!
      assert_empty links, "the language code is part of the group: lat and la stay apart"
    end

    def test_the_mechanism_is_language_general
      # Revelation 1.8 in the Vulgate: proiel's latin-nt and ud's Perseus
      # Latin treebank (CTS tlg0031.tlg027 — the New Testament).
      p = passage(document(@proiel, "urn:nabu:proiel:latin-nt", language: "lat"), 1,
                  "Ego sum alpha et omega, principium et finis, dicit Dominus Deus", language: "lat")
      u = passage(document(@ud, "urn:nabu:ud:latin-perseus:la_perseus-ud-train", language: "lat"), 1,
                  "ego sum alpha et omega principium et finis dicit Dominus Deus",
                  language: "lat", id: "tlg0031.tlg027.perseus-lat1.tb.xml@5")
      index!
      build!
      assert link(p)[:counted]
      refute link(u)[:counted]
      assert_equal "lat", link(u)[:language]
    end

    def test_withdrawn_passages_and_documents_never_link
      passage(document(@proiel, GREEK_NT), 1, VERSE, id: 18_375)
      passage(document(@ud, UD_PROIEL), 1, VERSE, withdrawn: true, id: 18_375)
      passage(document(@glaux, GLAUX_JOHN, withdrawn: true), 1, VERSE, tier: "gold")
      index!
      build!
      assert_empty links
    end

    # -- the identity: one text, not the string ---------------------------------

    # Codex Marianus (proiel) gives John 11.11; the Suprasliensis homily on
    # Lazarus (torot) quotes it in the same words. Two manuscripts, two
    # attestations: recorded, never linked.
    def test_two_manuscripts_identical_verse_is_not_linked
      torot = source("torot")
      m = passage(document(@proiel, "urn:nabu:proiel:marianus", language: "chu"), 1, "нъ идѫ да възбоуждѫ и҅.",
                  language: "chu", id: 42_400, fields: { "citation" => "JOHN 11.11" })
      s = passage(document(torot, "urn:nabu:proiel:supr", language: "chu"), 1, "нъ и҅дѫ да въꙁбоуждѫ и҆·",
                  language: "chu", id: 153_141, fields: { "citation" => "27" })
      index!
      summary = build!
      assert_equal 1, links.map { _1[:group_key] }.uniq.size, "the key text is identical"
      refute link(m)[:linked]
      refute link(s)[:linked], "Marianus and Suprasliensis are two witnesses"
      assert(links.all? { _1[:counted] }, "both copies count")
      assert_equal 0, summary.groups
      assert_equal 1, summary.distinct_groups
    end

    # Job 31.16: the Leningrad codex as bhsa and oshb edit it is one text;
    # the Qumran scroll 4Q99 is another witness of the same verse.
    def test_a_scroll_and_the_leningrad_codex_are_two_witnesses
      bhsa = source("bhsa")
      oshb = source("oshb")
      dss = source("dss")
      leningrad = "אִם־אֶ֭מְנַע מֵחֵ֣פֶץ דַּלִּ֑ים וְעֵינֵ֖י אַלְמָנָ֣ה אֲכַלֶּֽה׃"
      b = passage(document(bhsa, "urn:nabu:bhsa:job", language: "hbo"), 1, leningrad,
                  language: "hbo", id: "31.16", lemma_key: "lex_utf8")
      o = passage(document(oshb, "urn:nabu:oshb:job", language: "hbo"), 1, leningrad, language: "hbo", id: "31.16")
      d = passage(document(dss, "urn:nabu:dss:4q99", language: "hbo"), 1, "אם אמנע מחפץ דלים ועיני אלמנה אכלה ׃ ╱",
                  language: "hbo", id: "f1.3", lemma_key: "lex")
      index!
      build!(precedence: %w[bhsa oshb dss])
      assert_equal 1, links.map { _1[:group_key] }.uniq.size, "one key text across the three"
      assert link(b)[:linked]
      refute link(o)[:counted], "oshb's copy of the Leningrad verse counts once, under bhsa's"
      refute link(d)[:linked], "the scroll is its own attestation"
      assert link(d)[:counted]
    end

    # Birch-bark letter 724, sentence 7: TOROT's tree and UD_Old_East_Slavic-
    # Birchbark's are the same letter (div_title "724" / newdoc
    # "texts/birchbark/724").
    def test_the_same_treebank_sentence_in_two_sources_is_linked
      torot = source("torot")
      t = passage(document(torot, "urn:nabu:proiel:birchbark", language: "orv"), 1, "и осьмь вꙑсѧгла что о тꙋдоре",
                  language: "orv", id: 212_211, fields: { "div_title" => "724" })
      u = passage(document(@ud, "urn:nabu:ud:old-east-slavic-birchbark:orv_birchbark-ud-dev", language: "orv"), 1,
                  "и осьмь вꙑсѧгла что о тꙋдоре",
                  language: "orv", id: "724-7", fields: { "newdoc_id" => "texts/birchbark/724" })
      index!
      build!
      assert link(t)[:linked]
      assert link(t)[:counted]
      refute link(u)[:counted], "ud's copy of the letter counts once, under torot's"
    end

    # A Homeric formula: Odyssey (glaux, tlg0012.tlg002) and Iliad (ud's
    # Perseus treebank, tlg0012.tlg001) — two works, two sentences. The
    # Iliad copy GLAUx also holds is the same sentence as ud's.
    def test_a_shared_formula_in_two_different_works_is_not_linked
      formula = "τὸν δ’ ἠμείβετ’ ἔπειτα θεά, γλαυκῶπις Ἀθήνη·"
      odyssey = passage(document(@glaux, "urn:nabu:glaux:0012-002"), 1, formula, tier: "gold", id: 8848)
      iliad = passage(document(@glaux, "urn:nabu:glaux:0012-001"), 1, formula, tier: "gold", id: 2210)
      ud_iliad = passage(document(@ud, "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-train"), 1,
                         "τὸν δ̓ ἠμείβετ̓ ἔπειτα θεὰ γλαυκῶπις Ἀθήνη·",
                         id: "tlg0012.tlg001.perseus-grc1.tb.xml@2275870")
      index!
      summary = build!
      assert_equal 1, links.map { _1[:group_key] }.uniq.size, "one key text, split by work"
      refute link(odyssey)[:linked], "the Odyssey line is not the Iliad line"
      assert link(odyssey)[:counted]
      assert link(iliad)[:linked]
      assert link(ud_iliad)[:counted], "ud outranks glaux: its Iliad copy is the primary"
      refute link(iliad)[:counted]
      assert_equal 1, summary.groups
    end

    # A notary's subscription in two charters: llct1 holds LLCT1 (MED 795),
    # UD_Latin-LLCT converts LLCT2 — other charters. No identity joins them.
    def test_a_formula_in_two_charters_is_not_linked
      llct1 = source("llct1")
      l = passage(document(llct1, "urn:nabu:llct1:MED-795", language: "lat"), 1,
                  "Ego Ghiselfridi notarius et schabinus subscripsi.", language: "lat", id: 2_943_529)
      u = passage(document(@ud, "urn:nabu:ud:latin-llct:la_llct-ud-dev", language: "lat"), 1,
                  "ego Ghiselfridi notarius et schabinus subscripsi.", language: "lat", id: "dev-s237")
      index!
      build!
      refute link(l)[:linked]
      assert(link(u).values_at(:linked, :counted) == [false, true])
    end

    # GLAUx's PROIEL-derived trees: Herodotus 1.2 (glaux 0016-001 =
    # tlg0016.tlg001, proiel hdt) and Luke 2.15 (glaux 0031-003, proiel
    # greek-nt) are proiel's sentences.
    def test_glaux_copies_of_proiel_sentences_are_linked
      hdt = "καὶ τοὺς Φοίνικας διακελευσαμένους ὁρμῆσαι ἐπ’ αὐτάς."
      luke = "καὶ ἐγένετο ὡς ἀπῆλθον ἀπ’ αὐτῶν εἰς τὸν οὐρανὸν οἱ ἄγγελοι, οἱ ποιμένες ἐλάλουν πρὸς ἀλλήλους·"
      p_hdt = passage(document(@proiel, "urn:nabu:proiel:hdt"), 1, hdt, id: 64_370)
      g_hdt = passage(document(@glaux, "urn:nabu:glaux:0016-001"), 1, hdt, tier: "gold", id: 55_302)
      p_luke = passage(document(@proiel, GREEK_NT), 1, "Καὶ#{luke[3..]}", id: 20_242)
      g_luke = passage(document(@glaux, "urn:nabu:glaux:0031-003"), 1, luke, tier: "gold", id: 518_385)
      index!
      build!
      assert(link(p_hdt).values_at(:linked, :counted) == [true, true])
      refute link(g_hdt)[:counted]
      assert link(p_luke)[:counted]
      refute link(g_luke)[:counted]
    end

    # The Latin Dependency Treebank's own copy of Tac. Hist. 1.2 against
    # UD_Latin-Perseus (its automatic conversion, sent_id
    # phi1351.phi005.perseus-lat1.tb.xml@2) and LASLA's independent tree of
    # the same work (TacHist): one sentence, counted once — under the
    # original treebank, with the shipped precedence.
    def test_the_perseus_latin_treebank_outranks_its_ud_conversion
      ldt = source("perseus-latin-treebank")
      lasla = source("lasla")
      text = "nam post conditam urbem octingentos et viginti prioris aevi annos multi auctores rettulerunt"
      tb = "urn:cts:latinLit:phi1351.phi005.perseus-lat1.tb"
      original = passage(document(ldt, tb, language: "lat"), 1, text, language: "lat", id: 2)
      ud = passage(document(@ud, "urn:nabu:ud:latin-perseus:la_perseus-ud-train", language: "lat"), 1, "#{text},",
                   language: "lat", id: "phi1351.phi005.perseus-lat1.tb.xml@2")
      l = passage(document(lasla, "urn:nabu:lasla:TacHist1", language: "lat", metadata: { "lasla_code" => "TacHist1" }),
                  1, text, language: "lat", id: 77)
      index!
      build!(precedence: LINKS.load_precedence)
      assert(link(original).values_at(:linked, :counted) == [true, true], "the original treebank is the primary")
      refute link(ud)[:counted], "the UD conversion counts once, under the original"
      refute link(l)[:counted], "LASLA's tree of the same text is listed below the treebank"
    end

    # UD_Latin-CIRCSE is LASLA's text, lemmas and morphology with trees
    # added at CIRCSE (its README): the origin, LASLA, is the counted copy
    # with the shipped precedence — while a sentence the Perseus Latin
    # treebank also holds stays counted under the treebank.
    def test_lasla_outranks_its_circse_republication_in_ud
      lasla = source("lasla")
      text = "Thebana quid te verba vel facta hic iuvant"
      circse = "urn:nabu:ud:latin-circse:la_circse-ud-test"
      origin = passage(document(lasla, "urn:nabu:lasla:SenPhoen1", language: "lat",
                                                                   metadata: { "lasla_code" => "SenPhoen1" }),
                       1, text, language: "lat", id: 17)
      republished = passage(document(@ud, circse, language: "lat"), 1, "#{text}.", language: "lat",
                                                                                   id: "SenPhoen-P-17-182")
      index!
      build!(precedence: LINKS.load_precedence)
      assert_equal [true, true], link(origin).values_at(:linked, :counted), "LASLA's own copy is the primary"
      refute link(republished)[:counted], "the CIRCSE republication counts once, under LASLA"
    end

    # The Suetonius file sits under Perseus' own "abo" work number, which
    # both the treebank's urn and UD's sent_id carry.
    def test_an_abo_work_links_the_treebank_and_its_conversion
      ldt = source("perseus-latin-treebank")
      text = "Gentem Octauiam Velitris praecipuam olim fuisse multa declarant"
      original = passage(document(ldt, "urn:cts:latinLit:phi1348.abo012.perseus-lat1.tb", language: "lat"), 1, text,
                         language: "lat", id: 1)
      ud = passage(document(@ud, "urn:nabu:ud:latin-perseus:la_perseus-ud-test", language: "lat"), 1, text,
                   language: "lat", id: "phi1348.abo012.perseus-lat1.tb.xml@1")
      index!
      build!(precedence: LINKS.load_precedence)
      assert link(original)[:counted]
      refute link(ud)[:counted]
    end

    # An ETCSL composite and ePSD2's composite of the same composition
    # (The exaltation of Inana, line 95) are one text; a single tablet is
    # its own witness.
    def test_one_composition_in_etcsl_and_oracc_is_linked
      etcsl = source("etcsl")
      oracc = source("oracc")
      title = "The exaltation of Inana (Inana B)"
      composite = document(etcsl, "urn:nabu:etcsl:4.07.2", language: "sux", metadata: { "kind" => "composite" },
                                                           title: "#{title} -- a composite transliteration")
      e = passage(composite, 1, "{d}en-lil2-le nam ha-ba-da-an-kud-de3 u4 dalla e3-a", language: "sux", id: 95)
      q = document(oracc, "urn:nabu:oracc:epsd2-literary:Q000623", language: "sux", title: title)
      o = passage(q, 1, "{d}en-lil₂-le nam ha-ba-da-an-kud-de₃ u₄ dalla e₃-a", language: "sux", id: 95)
      p = document(oracc, "urn:nabu:oracc:epsd2-literary:P346203", language: "sux", title: "BM — = UET 6")
      tablet = passage(p, 1, "{d}en-lil₂-le nam ha-ba-da-an-kud-de₃ u₄ dalla e₃-a", language: "sux", id: "o.ii.14")
      index!
      build!(precedence: %w[etcsl oracc])
      assert link(e)[:linked]
      refute link(o)[:counted]
      refute link(tablet)[:linked], "a single exemplar is not the composite"
      assert link(tablet)[:counted]
    end

    # -- the length floor ----------------------------------------------------------

    def test_short_sentences_are_recorded_but_never_linked
      p = passage(document(@proiel, GREEK_NT), 1, "λέγει αὐτῷ ὁ Ἰησοῦς·")
      g = passage(document(@glaux, GLAUX_JOHN), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      index!
      summary = build!
      assert_equal 4, link(g)[:words]
      refute link(g)[:linked], "below the #{LINKS::MIN_WORDS}-word floor: recorded, not linked"
      assert link(g)[:counted], "an unlinked copy always counts"
      assert link(p)[:counted]
      assert_equal 0, summary.groups
      assert_equal 1, summary.short_groups
      assert_equal 0, summary.distinct_groups
    end

    # A transliteration joins a word's signs with hyphens (and brackets its
    # determinatives): the floor counts the WORDS of the text as written,
    # never the sign parts the search fold splits apart.
    def test_the_floor_counts_a_transliterations_words_not_its_hyphen_joined_signs
      etcsl = source("etcsl")
      oracc = source("oracc")
      title = "The exaltation of Inana (Inana B)"
      composite = document(etcsl, "urn:nabu:etcsl:4.07.2", language: "sux", metadata: { "kind" => "composite" },
                                                           title: "#{title} -- a composite transliteration")
      e = passage(composite, 1, "{d}en-lil2-le nam ha-ba-da-an-kud-de3", language: "sux", id: 95)
      q = document(oracc, "urn:nabu:oracc:epsd2-literary:Q000623", language: "sux", title: title)
      o = passage(q, 1, "{d}en-lil₂-le nam ha-ba-da-an-kud-de₃", language: "sux", id: 95)
      index!
      build!(precedence: %w[etcsl oracc])
      assert_equal 3, link(e)[:words], "three words, eleven sign parts"
      refute link(e)[:linked], "below the #{LINKS::MIN_WORDS}-word floor"
      assert link(o)[:counted]
    end

    # One Ur III tablet edited in Oracc and annotated in MTAAC: an identical
    # line is the same line of the one witness, however short — the floor
    # guards against formulas recurring across a work, not within a tablet
    # matched to itself. The Oracc copy is primary (oracc above mtaac).
    def test_a_short_line_of_one_tablet_in_oracc_and_mtaac_is_linked
      oracc = source("oracc")
      mtaac = source("mtaac")
      edition = document(oracc, "urn:nabu:oracc:epsd2-admin-ur3:P100065", language: "sux", title: "AAS 078 = CFC 008")
      o = passage(edition, 2, "iti min-eš₃-ta", language: "sux", id: "o.2")
      annotated = document(mtaac, "urn:nabu:mtaac:P100065", language: "sux", title: "P100065")
      m = passage(annotated, 2, "iti min-eš₃-ta", language: "sux", id: "o.2")
      other = document(mtaac, "urn:nabu:mtaac:P101791", language: "sux", title: "P101791")
      elsewhere = passage(other, 4, "iti min-eš₃-ta", language: "sux", id: "o.4")
      index!
      summary = build!(precedence: %w[oracc mtaac])
      assert_equal 2, link(m)[:words]
      assert link(m)[:linked], "one tablet: linked below the #{LINKS::MIN_WORDS}-word floor"
      refute link(m)[:counted], "the Oracc copy counts"
      assert link(o)[:counted]
      refute link(elsewhere)[:linked], "the same words on another tablet are another line"
      assert link(elsewhere)[:counted]
      assert_equal 1, summary.groups
      assert_equal 1, summary.discounted_sentences
    end

    def test_the_project_precedence_keeps_etcsl_over_oracc_over_mtaac
      precedence = LINKS.load_precedence
      assert_operator precedence.index("etcsl"), :<, precedence.index("oracc"),
                      "the ETCSL composite stays primary over Oracc's, as before"
      assert_operator precedence.index("oracc"), :<, precedence.index("mtaac"),
                      "an Oracc tablet line stays the counted copy over its MTAAC annotation"
    end

    def test_a_punctuation_token_is_no_word
      p = passage(document(@proiel, GREEK_NT), 1, "λέγει αὐτῷ ὁ Ἰησοῦς ·")
      g = passage(document(@glaux, GLAUX_JOHN), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      index!
      build!
      assert_equal 4, link(p)[:words]
      assert_equal 4, link(g)[:words]
    end

    # -- lifecycle -------------------------------------------------------------------

    def test_rebuild_is_idempotent
      john
      passage(document(@glaux, "urn:nabu:glaux:0031-001"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      passage(document(@proiel, "urn:nabu:proiel:hdt"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς")
      index!
      build!
      first = links
      build!
      assert_equal first, links
    end

    # No index file: nothing is built on a fresh catalogue; built links
    # are kept and the build fails (the builder law below).
    def test_no_fulltext_file_builds_nothing_and_keeps_built_links
      passage(document(@proiel, GREEK_NT), 1, VERSE)
      absent = File.join(@dir, "absent.sqlite3")
      summary = LINKS.rebuild!(catalog: @catalog, fulltext_path: absent, precedence: PRECEDENCE)
      assert_empty links
      assert_equal 0, summary.linked_sentences
      @catalog[LINKS::TABLE].insert(passage_id: 999, source_id: @proiel.id, language: "grc", group_key: "k",
                                    words: 9, gold_lemmas: 9, linked: true, counted: false)
      assert_raises(Nabu::Store::BuilderWrite::EmptyBuild) do
        LINKS.rebuild!(catalog: @catalog, fulltext_path: absent, precedence: PRECEDENCE)
      end
      assert_equal 1, links.size
    end

    # An index read that finds no cross-source copy is an honest empty
    # table, even where links were built before.
    def test_an_index_with_no_copy_left_empties_the_links
      john
      index!
      build!
      refute_empty links
      @catalog[:passages].exclude(id: links.first[:passage_id]).update(withdrawn: true)
      index!
      build!
      assert_empty links
    end

    def test_the_default_precedence_reads_the_project_config
      precedence = LINKS.load_precedence
      assert_equal "proiel", precedence.first
      assert_operator precedence.index("ud"), :<, precedence.index("glaux"),
                      "ud's copy of PROIEL ranks above the glaux collector"
      assert_operator precedence.index("proiel"), :<, precedence.index("glaux"),
                      "GLAUx's PROIEL trees count under PROIEL"
      assert_operator precedence.index("perseus-latin-treebank"), :<, precedence.index("ud"),
                      "the Latin Dependency Treebank ranks above its UD conversion"
    end

    def test_the_default_editions_read_the_project_config
      editions = LINKS.load_editions
      assert_includes editions, "ud", "ud's treebanks are its editions"
      refute_includes editions, "bhsa", "a Bible's books are one text whose parallels are real repeats"
      assert_equal "urn:nabu:ud:greek-proiel",
                   LINKS.edition("ud", "urn:nabu:ud:greek-proiel:grc_proiel-ud-dev", editions)
      assert_nil LINKS.edition("bhsa", "urn:nabu:bhsa:1chr", editions)
    end

    # -- the measure -------------------------------------------------------------------

    def test_report_gives_groups_linked_sentences_and_discounted_gold_per_language
      john
      passage(document(@proiel, "urn:nabu:proiel:latin-nt", language: "lat"), 1, "et dixit eis hoc est corpus meum",
              language: "lat")
      passage(document(@ud, "urn:nabu:ud:latin-perseus:la_perseus-ud-train", language: "lat"), 1,
              "et dixit eis hoc est corpus meum", language: "lat", id: "tlg0031.tlg027.perseus-lat1.tb.xml@9")
      passage(document(@proiel, "urn:nabu:proiel:hdt"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς")
      passage(document(@glaux, "urn:nabu:glaux:0031-001"), 1, "λέγει αὐτῷ ὁ Ἰησοῦς", tier: "gold")
      passage(document(@glaux, "urn:nabu:glaux:0012-002"), 1, "τὸν δ’ ἠμείβετ’ ἔπειτα θεά, γλαυκῶπις Ἀθήνη·",
              tier: "gold")
      passage(document(@ud, "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-train"), 1,
              "τὸν δ̓ ἠμείβετ̓ ἔπειτα θεὰ γλαυκῶπις Ἀθήνη·", id: "tlg0012.tlg001.perseus-grc1.tb.xml@2275870")
      index!
      build!
      rows = LINKS.report(@catalog).to_h { [_1.language, _1] }
      grc = rows.fetch("grc")
      assert_equal 1, grc.groups
      assert_equal 3, grc.linked_sentences
      assert_equal 2, grc.discounted_sentences
      assert_equal 24, grc.discounted_words
      assert_equal 18, grc.discounted_gold_lemmas
      assert_equal 1, grc.short_groups
      assert_equal 2, grc.short_sentences
      assert_equal [1, 2], [grc.distinct_groups, grc.distinct_sentences], "the Homeric formula: two works"
      lat = rows.fetch("lat")
      assert_equal [1, 2, 1, 7, 7], [lat.groups, lat.linked_sentences, lat.discounted_sentences,
                                     lat.discounted_words, lat.discounted_gold_lemmas]
      lines = LINKS.report_lines(@catalog)
      assert_match(/grc: 1 group.*3 linked.*2 .*24 words.*18 gold lemma rows.*1 short group.*2 sentences.*not one text.*1 group.*2 sentences/, # rubocop:disable Layout/LineLength
                   lines.join("\n"))
      assert_equal 18 + 7, LINKS.discounted_gold_lemmas(@catalog)
    end

    def test_report_on_an_unbuilt_table_is_empty
      assert_empty LINKS.report(@catalog)
      assert_equal 0, LINKS.discounted_gold_lemmas(@catalog)
    end

    def builder_law_catalog
      john
      index!
      @catalog
    end

    def builder_law_build!(db)
      LINKS.rebuild!(catalog: db, fulltext_path: @fulltext_path, precedence: PRECEDENCE)
    end

    def builder_law_starve!(_db) = FileUtils.rm_f(@fulltext_path)

    def builder_law_rows(db) = db[LINKS::TABLE]
  end
end
