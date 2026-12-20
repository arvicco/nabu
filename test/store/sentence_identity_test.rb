# frozen_string_literal: true

require "test_helper"

module Store
  # Store::SentenceIdentity: the identity tokens behind the same-sentence
  # link — which copies are one text (one work in one witness). The copies
  # below carry real catalogue urns, titles and fields (2026-12-13).
  class SentenceIdentityTest < Minitest::Test
    ID = Nabu::Store::SentenceIdentity

    def table = @table ||= ID.load_table

    def tokens(source:, document:, passage:, **fields)
      ID.tokens(ID::Copy.new(source: source, document: document, passage: passage, **fields), table)
    end

    def test_the_project_config_declares_holders_and_lasla_works
      ids = table.texts.map(&:first)
      assert_includes ids, "tla-corpus"
      assert_includes ids, "st-gall-priscian"
      assert_equal "phi0448.phi001", table.lasla_works.fetch("CaesBG")
      assert_includes tokens(source: "tla-hf", document: "urn:nabu:tla-hf:earlier-egyptian-v18",
                             passage: "urn:nabu:tla-hf:earlier-egyptian-v18:2704"), "text:tla-corpus"
    end

    def test_a_declared_document_holder_matches_the_document_and_nothing_beside_it
      held = tokens(source: "corph", document: "urn:nabu:corph:0007", passage: "urn:nabu:corph:0007:S0007-558")
      assert_includes held, "text:st-gall-priscian"
      assert_empty tokens(source: "corph", document: "urn:nabu:corph:00071", passage: "urn:nabu:corph:00071:1")
      assert_includes tokens(source: "ud", document: "urn:nabu:ud:old-irish-dipsgg:incomplete",
                             passage: "urn:nabu:ud:old-irish-dipsgg:incomplete:1949"), "text:st-gall-priscian"
    end

    def test_proiel_sentences_and_their_ud_conversions_share_the_proiel_id
      proiel = tokens(source: "proiel", document: "urn:nabu:proiel:greek-nt", passage: "urn:nabu:proiel:greek-nt:26064")
      ud = tokens(source: "ud", document: "urn:nabu:ud:greek-proiel:grc_proiel-ud-test",
                  passage: "urn:nabu:ud:greek-proiel:grc_proiel-ud-test:26064")
      assert_equal ["sentence:proiel:26064"], ud
      assert_includes proiel, "sentence:proiel:26064"
      assert_includes proiel, "text:new-testament"
    end

    def test_cts_works_come_from_glaux_urns_and_perseus_sentence_ids
      assert_equal %w[text:tlg0012.tlg001], tokens(source: "glaux", document: "urn:nabu:glaux:0012-001",
                                                   passage: "urn:nabu:glaux:0012-001:2210")
      assert_equal %w[text:tlg0031.tlg002 text:new-testament],
                   tokens(source: "glaux", document: "urn:nabu:glaux:0031-002",
                          passage: "urn:nabu:glaux:0031-002:517311")
      perseus = "urn:nabu:ud:latin-perseus:la_perseus-ud-train"
      assert_equal %w[text:phi0448.phi001],
                   tokens(source: "ud", document: perseus, passage: "#{perseus}:phi0448.phi001.perseus-lat1.tb.xml@32")
    end

    def test_the_perseus_latin_treebank_names_its_work_in_its_urn
      tb = "urn:cts:latinLit:phi1351.phi005.perseus-lat1.tb"
      assert_equal %w[text:phi1351.phi005],
                   tokens(source: "perseus-latin-treebank", document: tb, passage: "#{tb}:2")
      vulgate = "urn:cts:greekLit:tlg0031.tlg027.perseus-lat1.tb"
      assert_equal %w[text:tlg0031.tlg027 text:new-testament],
                   tokens(source: "perseus-latin-treebank", document: vulgate, passage: "#{vulgate}:13")
      suetonius = "urn:nabu:ud:latin-perseus:la_perseus-ud-test"
      assert_equal %w[text:phi1348.abo012],
                   tokens(source: "ud", document: suetonius,
                          passage: "#{suetonius}:phi1348.abo012.perseus-lat1.tb.xml@1")
    end

    def test_lasla_codes_map_to_their_cts_work
      assert_equal %w[text:phi0448.phi001],
                   tokens(source: "lasla", document: "urn:nabu:lasla:CaesBG3", passage: "urn:nabu:lasla:CaesBG3:x",
                          metadata: { "lasla_code" => "CaesBG3" })
      assert_empty tokens(source: "lasla", document: "urn:nabu:lasla:SenEpist", passage: "urn:nabu:lasla:SenEpist:x",
                          metadata: { "lasla_code" => "SenEpist" }), "a work no other source holds names none"
    end

    # UD_Latin-CIRCSE takes its five texts from LASLA (its README); the
    # sent_id names the work — LASLA's own sentence id for the Phoenissae
    # and the Germania, CIRCSE's older ids for the other three tragedies —
    # and both copies reach the same CTS work.
    def test_circse_sentences_meet_their_lasla_work
      circse = "urn:nabu:ud:latin-circse:la_circse-ud-test"
      {
        "Latin_SenecaYounger_HercF_poetry-307" => ["SenHerFu", "phi1017.phi001"],
        "Latin_SenecaYounger_Ag_poetry-224" => ["SenAgamn", "phi1017.phi007"],
        "Latin_SenecaYounger_Oedip_poetry-190" => ["SenOedip", "phi1017.phi006"],
        "SenPhoen-P-17-182" => ["SenPhoen", "phi1017.phi003"],
        "TacGerma-Q-01-178" => ["TacGerma", "phi1351.phi002"],
        "TacGerma-Q-01-21-bis" => ["TacGerma", "phi1351.phi002"]
      }.each do |sent_id, (code, work)|
        assert_equal ["text:#{work}"], tokens(source: "ud", document: circse, passage: "#{circse}:#{sent_id}"), sent_id
        assert_equal ["text:#{work}"], tokens(source: "lasla", document: "urn:nabu:lasla:#{code}",
                                              passage: "urn:nabu:lasla:#{code}:x",
                                              metadata: { "lasla_code" => code }), code
      end
      assert_empty tokens(source: "ud", document: circse, passage: "#{circse}:SenMedea-P-17-1"),
                   "a work the table does not name stays apart"
    end

    def test_ptnk_names_the_masoretic_text_and_leaves_the_alexandrinus_apart
      hebrew = "urn:nabu:ud:hebrew-ptnk:hbo_ptnk-ud-train"
      greek = "urn:nabu:ud:greek-ptnk:grc_ptnk-ud-dev"
      assert_equal %w[text:hebrew-bible], tokens(source: "ud", document: hebrew,
                                                 passage: "#{hebrew}:Masoretic-Exodus-19:9-hbo")
      assert_empty tokens(source: "ud", document: greek, passage: "#{greek}:Septuagint-Genesis-17:8-grc")
      assert_equal %w[text:hebrew-bible], tokens(source: "bhsa", document: "urn:nabu:bhsa:job",
                                                 passage: "urn:nabu:bhsa:job:31.16")
      assert_empty tokens(source: "dss", document: "urn:nabu:dss:4q99", passage: "urn:nabu:dss:4q99:f1.3")
    end

    def test_manuscripts_carry_no_shared_text
      assert_equal %w[sentence:proiel:42400],
                   tokens(source: "proiel", document: "urn:nabu:proiel:marianus",
                          passage: "urn:nabu:proiel:marianus:42400")
      assert_empty tokens(source: "torot", document: "urn:nabu:proiel:zogr", passage: "urn:nabu:proiel:zogr:75311")
      assert_empty tokens(source: "menota", document: "urn:nabu:menota:am-132-fol-egils-saga",
                          passage: "urn:nabu:menota:am-132-fol-egils-saga:87ra.34")
    end

    def test_birchbark_letter_numbers_fold_across_the_two_spellings
      torot = lambda do |letter|
        tokens(source: "torot", document: "urn:nabu:proiel:birchbark", passage: "urn:nabu:proiel:birchbark:1",
               div_title: letter)
      end
      ud = lambda do |newdoc|
        doc = "urn:nabu:ud:old-east-slavic-birchbark:orv_birchbark-ud-train"
        tokens(source: "ud", document: doc, passage: "#{doc}:x-1", newdoc_id: newdoc)
      end
      assert_equal torot.call("St. R. 35"), ud.call("texts/birchbark/St_R_35")
      assert_equal torot.call("49"), ud.call("texts/birchbark/049")
      refute_equal torot.call("765"), ud.call("texts/birchbark/809")
      assert_empty tokens(source: "torot", document: "urn:nabu:proiel:domo", passage: "urn:nabu:proiel:domo:1",
                          div_title: "38"), "only the birch-bark text numbers letters"
    end

    def test_rigveda_hymns_meet_across_dcs_and_vedaweb
      dcs = tokens(source: "dcs", document: "urn:nabu:dcs:450:9983", passage: "urn:nabu:dcs:450:9983:591828_1",
                   metadata: { "chapter" => "ṚV, 1, 3" })
      vedaweb = tokens(source: "vedaweb", document: "urn:nabu:vedaweb:rv.1.3", passage: "urn:nabu:vedaweb:rv.1.3:11")
      assert_equal %w[text:rigveda-1.3], dcs & vedaweb
      assert_includes dcs, "text:dcs-vedic"
    end

    def test_a_pyramid_text_is_one_spell_in_one_pyramid
      aes = lambda do |title, king|
        doc = "urn:nabu:aes:bbawpyramidentexte:X"
        tokens(source: "aes", document: doc, passage: "#{doc}:y", title: title,
               metadata: { "dating" => [{ "label" => king }] })
      end
      ud = lambda do |id|
        doc = "urn:nabu:ud:egyptian-pc:egy_pc-ud-train"
        tokens(source: "ud", document: doc, passage: "#{doc}:#{id}")
      end
      assert_equal %w[text:pyramid-texts-422-pepi-i], ud.call("PT_Sethe_422_764a_Pepi")
      assert_includes aes.call("PT 422", "Pepi I."), "text:pyramid-texts-422-pepi-i"
      assert_includes aes.call("PT 476", "Pepi II."), ud.call("PT_Sethe_476_951a_Neferkare").first
      refute_includes aes.call("PT 310", "Pepi I."), ud.call("PT_Sethe_310_492d_Unas").first
    end

    def test_sumerian_composites_meet_by_folded_title_and_tablets_stay_apart
      gudea = "The building of Ning̃irsu's temple (Gudea, cylinders A and B)"
      etcsl = tokens(source: "etcsl", document: "urn:nabu:etcsl:2.1.7", passage: "urn:nabu:etcsl:2.1.7:697",
                     title: "#{gudea} -- a composite transliteration", metadata: { "kind" => "composite" })
      oracc = tokens(source: "oracc", document: "urn:nabu:oracc:epsd2-royal:Q000377",
                     passage: "urn:nabu:oracc:epsd2-royal:Q000377:A.xxv.23",
                     title: "The building of Ningirsu's temple (Gudea, cylinders A and B)")
      assert_equal etcsl, oracc
      noted = tokens(source: "oracc", document: "urn:nabu:oracc:epsd2-literary:Q000344",
                     passage: "urn:nabu:oracc:epsd2-literary:Q000344:61",
                     title: "Dumuzid and Ĝeštin-ana (etcsl 1.4.1.1)")
      assert_equal tokens(source: "etcsl", document: "urn:nabu:etcsl:1.4.1.1", passage: "urn:nabu:etcsl:1.4.1.1:61",
                          title: "Dumuzid and G̃eštin-ana -- a composite transliteration",
                          metadata: { "kind" => "composite" }), noted
      assert_equal ["tablet:P346203"],
                   tokens(source: "oracc", document: "urn:nabu:oracc:epsd2-literary:P346203",
                          passage: "urn:nabu:oracc:epsd2-literary:P346203:o.ii.14", title: "BM — = UET 6"),
                   "a single exemplar is its own tablet, never the composite"
    end

    # One tablet edited in Oracc and annotated in MTAAC (over CDLI's
    # transliteration) is one witness; another tablet, and CDLI's own
    # (silver, never gold) record, carry nothing in common with it.
    def test_an_oracc_tablet_and_its_mtaac_annotation_are_one_tablet
      oracc = tokens(source: "oracc", document: "urn:nabu:oracc:epsd2-admin-ur3:P100065",
                     passage: "urn:nabu:oracc:epsd2-admin-ur3:P100065:o.2", title: "AAS 078 = CFC 008")
      mtaac = tokens(source: "mtaac", document: "urn:nabu:mtaac:P100065", passage: "urn:nabu:mtaac:P100065:o.2",
                     title: "P100065")
      assert_equal ["tablet:P100065"], oracc
      assert_equal oracc, mtaac
      refute_equal mtaac, tokens(source: "mtaac", document: "urn:nabu:mtaac:P101791",
                                 passage: "urn:nabu:mtaac:P101791:o.4", title: "P101791")
      assert_empty tokens(source: "cdli", document: "urn:nabu:cdli:p100065", passage: "urn:nabu:cdli:p100065:obverse:2",
                          title: "AAS 078")
    end

    def test_only_the_tablet_token_waives_the_length_floor
      assert ID.exemplar?([%w[tablet:P100065], %w[tablet:P100065]])
      refute ID.exemplar?([%w[tablet:P100065], %w[text:composite-x]]), "joined by another token, not one tablet"
      refute ID.exemplar?([%w[text:new-testament], %w[text:new-testament]])
      refute ID.exemplar?([])
    end

    def test_components_join_copies_sharing_a_token_transitively
      lists = [%w[sentence:proiel:1], %w[sentence:proiel:1 text:new-testament], %w[text:new-testament],
               %w[text:tlg0012.tlg002], []]
      roots = ID.components(lists)
      assert_equal 1, roots.first(3).uniq.size, "ud reaches glaux through proiel"
      assert_equal 3, roots.uniq.size, "the Odyssey copy and the copy with no identity stand alone"
    end
  end
end
