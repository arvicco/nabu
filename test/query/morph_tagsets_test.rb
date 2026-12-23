# frozen_string_literal: true

require "test_helper"
require "nabu/query/morph_facets"

module Query
  # The morph façade's later tagsets, END TO END: each source's REAL fixture
  # bytes go through its adapter → Store::Loader → Indexer, under the real
  # source slug (the façade's source-scoped rows key on it), and
  # LemmaSearch#run(lemma, morph:) — the `search --lemma X --morph …` surface
  # — must reach the decoded token, with the decoded evidence on the hit.
  # One test per tagset; the token named in each is the fixture's own.
  class MorphTagsetsTest < Minitest::Test
    include StoreTestDB

    def setup
      @catalog = store_test_db
      @fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    end

    def teardown
      @fulltext.disconnect
    end

    # Load +slug+'s fixture through its adapter and rebuild the index.
    def load_source(slug, adapter_class, tier: nil)
      require "nabu/adapters/#{slug.tr('-', '_')}"
      adapter = Nabu::Adapters.const_get(adapter_class).new
      source = Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "Nabu::Adapters::#{adapter_class}",
                                          license_class: adapter.class.manifest.license_class)
      Nabu::Store::Loader.new(db: @catalog, source: source)
                         .load_from(adapter, workdir: Nabu::TestSupport.fixtures(slug), full: true)
      Nabu::Store::Indexer.rebuild!(catalog: @catalog, fulltext: @fulltext,
                                    lemma_tiers: tier ? { slug => tier } : {})
    end

    def search(lemma, morph:)
      Nabu::Query::LemmaSearch.new(catalog: @catalog, fulltext: @fulltext).run(lemma, morph: morph, limit: 50)
    end

    # Thucydides 1.1 ξυνέγραψε (συγγράφω): "aor ind act 3rd sg".
    def test_diorisis_analyses_reach_the_morph_surface
      load_source("diorisis", "Diorisis", tier: "silver")
      hits = search("συγγράφω", morph: "tense=aor,mood=ind,person=3")
      assert_includes hits.map(&:urn), "urn:nabu:diorisis:0003:001:1"
      hit = hits.find { |result| result.urn == "urn:nabu:diorisis:0003:001:1" }
      assert_equal "person=3|number=sing|tense=aor|mood=ind|voice=act", hit.morph
      assert_empty search("συγγράφω", morph: "tense=pres")
    end

    # Dan 2:4 יְדַבְּרוּ — lex_utf8 דבר, piel wayq 3mp. The bhsa lexeme key
    # (LemmaKeys) must anchor the morph path too, not only the index.
    def test_bhsa_etcbc_features_reach_the_morph_surface
      load_source("bhsa", "Bhsa")
      hits = search("דבר", morph: "stem=piel,conjugation=wayq,number=pl")
      assert_includes hits.map(&:urn), "urn:nabu:bhsa:dan:2.4"
      hit = hits.find { |result| result.urn == "urn:nabu:bhsa:dan:2.4" }
      assert_equal "דבר", hit.lemma
      assert_match "stem=piel", hit.morph
      assert_includes search("מלך", morph: "state=emph").map(&:urn), "urn:nabu:bhsa:dan:2.4",
                      "Aramaic מַלְכָּא is emphatic"
    end

    # 4Q483 f2.1 יהי — Abegg qal wayy + juss → ETCBC wayq, mood jus.
    def test_dss_abegg_features_reach_the_morph_surface
      load_source("dss", "Dss")
      hits = search("היה", morph: "conjugation=wayq,mood=jus")
      assert_includes hits.map(&:urn), "urn:nabu:dss:4q483:f2.1"
      assert_includes search("עלל", morph: "stem=afel").map(&:urn), "urn:nabu:dss:4q156:f1.3",
                      "Abegg aphel answers the ETCBC spelling"
    end

    # Gen 1:1 בָּרָא — HVqp3ms; the augmented-Strong's lemma "1254 a".
    def test_oshb_morph_codes_reach_the_morph_surface
      load_source("oshb", "Oshb")
      hits = search("1254 a", morph: "stem=qal,conjugation=perf,person=3,gender=masc")
      assert_includes hits.map(&:urn), "urn:nabu:oshb:gen:1.1"
      assert_empty search("1254 a", morph: "stem=niphal")
    end

    # ReM m058 100v.5 ſtet (stân): Ind.Pres.Sg.3.
    def test_rem_cora_msd_reaches_the_morph_surface
      load_source("rem", "Rem")
      hits = search("stân", morph: "mood=ind,tense=pres,person=3")
      assert_includes hits.map(&:urn), "urn:nabu:rem:m058:100v.5"
    end

    # ReN Hamburg UK 1.01 se (wēsen²): Irr.3.Sg.Pres.Konj → mood sub.
    def test_ren_cora_msd_reaches_the_morph_surface
      load_source("ren", "Ren")
      hits = search("wēsen²", morph: "mood=sub,number=sg")
      assert_includes hits.map(&:urn), "urn:nabu:ren:hamb-uk-1301-1350:1.01"
    end

    # Dalmatin 1584 ab.2 isganjali (izganjati): Vmp → aspect imp.
    def test_goo300k_imp_msd_reaches_the_morph_surface
      load_source("goo300k", "Goo300k")
      hits = search("izganjati", morph: "aspect=imp")
      assert_includes hits.map(&:urn), "urn:nabu:goo300k:zrc_00001-1584:ab.2"
      assert_empty search("izganjati", morph: "aspect=perf")
    end

    # Besa, On Lack of Food: ⲙⲡⲉ tagged ANEGPST (gold) → polarity neg;
    # ⲁⲛⲟⲛ tagged PPERS → a personal pronoun.
    def test_coptic_scriptorium_tags_reach_the_morph_surface
      load_source("coptic-scriptorium", "CopticScriptorium")
      hits = search("ⲙⲡⲉ", morph: "polarity=neg")
      assert(hits.any? { |hit| hit.urn.start_with?("urn:nabu:coptic-scriptorium:besa.food.monbbb:") },
             "the besa ⲙⲡⲉ is among the gold hits")
      assert_equal ["polarity=neg"], hits.map(&:morph).uniq
      refute_empty search("ⲁⲛⲟⲛ", morph: "prontype=prs")
      assert_empty search("ⲁⲛⲟⲛ", morph: "prontype=dem")
    end

    # The CoNLL-U FEATS join: Besa's ⲧⲉⲧⲛ (lemma ⲛⲧⲱⲧⲛ, tag PPERS) carries
    # its twin's Person=2|Number=Plur — features no TT tag states.
    def test_coptic_scriptorium_joined_ud_feats_reach_the_morph_surface
      load_source("coptic-scriptorium", "CopticScriptorium")
      hits = search("ⲛⲧⲱⲧⲛ", morph: "person=2,number=pl")
      assert_includes hits.map(&:urn), "urn:nabu:coptic-scriptorium:besa.food.monbbb:1.1"
      assert_empty search("ⲛⲧⲱⲧⲛ", morph: "person=3")
    end

    # AM 1056 IX 4to 2vB.7 þarnast (þarfna): xVB fI tPS vR → inf, middle.
    def test_menota_msa_reaches_the_morph_surface
      load_source("menota", "Menota")
      hits = search("þarfna", morph: "mood=inf,voice=mid")
      assert_includes hits.map(&:urn), "urn:nabu:menota:am-1056-ix-4to:2vB.7"
    end

    # CEIPoM is the EQUIVALENCE tier: its lemma rows are Classical-Latin
    # keys (latin_equivalent, folded as Latin), so the token pass must read
    # the same key — Venetic doto (Latin do, "v3sria---") is a perfect;
    # Old Latin mitat (also do, "v3spia---") is a present.
    def test_ceipom_pos_code_reaches_the_morph_surface_through_the_equivalence_key
      load_source("ceipom", "Ceipom", tier: "equivalence")
      hits = search("do", morph: "tense=perf,person=3")
      assert_includes hits.map(&:urn), "urn:nabu:ceipom:2390:3373"
      refute_includes hits.map(&:urn), "urn:nabu:ceipom:5:5"
      hit = hits.find { |result| result.urn == "urn:nabu:ceipom:2390:3373" }
      assert_equal "do", hit.lemma
      assert_equal "equivalence", hit.tier
      assert_equal "doto", hit.surface_forms
      assert_equal "person=3|number=sing|tense=perf|mood=ind|voice=act", hit.morph
      assert_includes search("do", morph: "tense=pres").map(&:urn), "urn:nabu:ceipom:5:5"
    end

    # Heliand 1-5: uuord (word, N A^SG) and uuordun (word, N D^PL);
    # bigunnun (biginnan, VBDI 3^PL).
    def test_helipad_tags_reach_the_morph_surface
      load_source("helipad", "Helipad")
      urn = "urn:nabu:helipad:OSHeliandC:1.1-5"
      hit = search("word", morph: "case=acc,number=sg").find { |result| result.urn == urn }
      refute_nil hit
      assert_equal "uuord", hit.surface_forms
      assert_equal "number=sing|case=acc", hit.morph
      assert_equal "uuordun", search("word", morph: "case=dat").find { |result| result.urn == urn }.surface_forms
      assert_includes search("biginnan", morph: "tense=past,mood=ind,person=3,number=pl").map(&:urn), urn
      assert_empty search("biginnan", morph: "mood=sub")
    end

    # CorPH S0003: bebat (baïd, 3pl.fut.) vs beba (3sg.fut.); maicc (macc,
    # gen.sg.).
    def test_corph_analyses_reach_the_morph_surface
      load_source("corph", "Corph")
      plural = search("baïd", morph: "tense=fut,number=pl")
      assert_includes plural.map(&:urn), "urn:nabu:corph:0003:S0003-3"
      refute_includes plural.map(&:urn), "urn:nabu:corph:0003:S0003-1"
      assert_equal "bebat", plural.find { |hit| hit.urn == "urn:nabu:corph:0003:S0003-3" }.surface_forms
      assert_includes search("baïd", morph: "number=sg").map(&:urn), "urn:nabu:corph:0003:S0003-1"
      assert_includes search("macc", morph: "case=gen").map(&:urn), "urn:nabu:corph:0003:S0003-2"
    end

    # AES: ṯḥn.t (singular feminine, st_absolutus) and rn
    # (st_pronominalis); sḏm as an infinitive.
    def test_aes_explicit_features_reach_the_morph_surface
      load_source("aes", "Aes")
      thnt = search("ṯḥn.t", morph: "number=sg,gender=fem,state=abs").map(&:urn)
      assert_includes thnt, "urn:nabu:aes:bbawarchive:26BP5JT5RZEDHDDU2R5TMUBD24:IBUBd5yQdZzbSE8TsmQVGvI8nKk"
      assert_includes search("rn", morph: "state=pron").map(&:urn),
                      "urn:nabu:aes:sawlit:YSJ3UHIOBJEILCD7KFQIGVOCLY:IBUBdxzCaqjtI0JuqECu8cK9wGw"
      assert_includes search("sḏm", morph: "mood=inf").map(&:urn),
                      "urn:nabu:aes:sawlit:2PD2OKCZCRELBGQD6NCAMOFEWA:IBUBd06ap4DyD0RHjM2U50Hs2Zc"
      assert_empty search("ṯḥn.t", morph: "gender=masc")
    end

    # RIE 232: motat (ሞተ, Perfect 3rd fem sg); the suffix hu (ሁ, 3rd masc
    # sg) on maḫātǝwi.
    def test_traces_explicit_features_reach_the_morph_surface
      load_source("traces", "Traces")
      died = search("ሞተ", morph: "conjugation=perf,person=3,gender=fem")
      assert_includes died.map(&:urn), "urn:nabu:traces:rie232:w1"
      assert_equal "person=3|number=sing|gender=fem|conjugation=perf",
                   died.find { |hit| hit.urn == "urn:nabu:traces:rie232:w1" }.morph
      assert_includes search("ሁ", morph: "person=3,number=sg").map(&:urn), "urn:nabu:traces:rie232:w11"
      assert_empty search("ሞተ", morph: "conjugation=impf")
    end

    # tla-hf's grammatical glossing: the suffix pronoun =f (-3sg.m) and
    # ḥꜣ.tꞽ in the pronominal state (N:sg:stpr).
    def test_tla_glossing_reaches_the_morph_surface
      load_source("tla-hf", "TlaHf")
      suffix = search("=f", morph: "person=3,gender=masc").map(&:urn)
      assert_includes suffix, "urn:nabu:tla-hf:demotic-v18:2"
      assert_includes search("ḥꜣ.tꞽ", morph: "state=pron").map(&:urn), "urn:nabu:tla-hf:late-egyptian-v19:1"
      assert_empty search("=f", morph: "gender=fem")
    end

    # Q 112:3 يَلِدۡ / يُولَدۡ (Talmon base yalid / yūlad): Stem1 Imp Jussive
    # 3P Sg Masc, active and passive.
    def test_corpus_coranicum_talmon_fields_reach_the_morph_surface
      load_source("corpus-coranicum", "CorpusCoranicum")
      urn = "urn:nabu:corpus-coranicum:sura-112:112.3"
      hits = search("yalid", morph: "stem=i,conjugation=impf,mood=jus,person=3")
      assert_includes hits.map(&:urn), urn
      assert_equal "person=3|number=sing|gender=masc|stem=i|conjugation=impf|mood=jus|voice=act",
                   hits.find { |hit| hit.urn == urn }.morph
      assert_includes search("yūlad", morph: "voice=pass").map(&:urn), urn
      assert_empty search("yalid", morph: "mood=sub")
    end

    # Q 112:3 yalido / yuwlado (LEM walada): the segment features string.
    def test_quranic_corpus_features_reach_the_morph_surface
      load_source("quranic-corpus", "QuranicCorpus")
      urn = "urn:nabu:quranic-corpus:112:3"
      hits = search("walada", morph: "mood=jus,voice=pass")
      assert_includes hits.map(&:urn), urn
      assert_match "stem=i", hits.find { |hit| hit.urn == urn }.morph
      assert_includes search("walada", morph: "stem=i,conjugation=impf,person=3").map(&:urn), urn
      assert_empty search("walada", morph: "conjugation=perf")
    end

    # Garin le Loherain (Bertoni): "Cil li respont" — respont (respondre1 →
    # lemma respondre) MODE=ind|TEMPS=pst|PERS.=3|NOMB.=s; li (il) the
    # pronoun's régime indirect.
    def test_geste_cattex_msd_reaches_the_morph_surface
      load_source("geste", "Geste")
      hits = search("respondre", morph: "mood=ind,tense=pres,person=3")
      refute_empty hits
      assert_equal "person=3|number=sing|tense=pres|mood=ind", hits.first.morph
      assert_empty search("respondre", morph: "tense=fut")
      refute_empty search("il", morph: "case=dat,person=3")
    end

    # Apocalypse of Daniel 2.1: κατασφάξουσιν (κατασφάζω) VFAI3P; 2.2 θάλασσαν NASF; the twin's
    # tokens ride the grammateus edition's passage.
    def test_ocp_heiser_penner_tags_reach_the_morph_surface
      load_source("ocp", "Ocp")
      hits = search("κατασφάζω", morph: "tense=fut,voice=act,person=3,number=pl")
      assert_includes hits.map(&:urn), "#{APDAN}:2.1"
      assert_equal "person=3|number=plur|tense=fut|mood=ind|voice=act", hits.first.morph
      assert_empty search("κατασφάζω", morph: "tense=aor")
      assert_includes search("θάλασσα", morph: "case=acc,gender=fem").map(&:urn), "#{APDAN}:2.2"
    end

    APDAN = "urn:nabu:ocp:apdan.greek"
  end
end
