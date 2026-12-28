# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Store::WorkRegistry: the derived work registry — one work across the
  # documents that hold it, keyed on identifiers the held data already
  # carries. The urns, titles and metadata fields are real catalogue rows
  # (2026-12-13): the Iliad held four times in Greek plus Perseus' English,
  # the Kangyur/84000 pair, an EDH/EDR inscription sharing its
  # Trismegistos number, CDLI exemplars of one lexical composite.
  class WorkRegistryTest < Minitest::Test
    include StoreTestDB
    include BuilderWriteLaw

    REGISTRY = Nabu::Store::WorkRegistry
    ILIAD = "cts:tlg0012.tlg001"

    def setup
      @catalog = store_test_db
      @sources = {}
      @dir = Dir.mktmpdir("nabu-works")
    end

    def teardown
      @catalog.disconnect
      FileUtils.rm_rf(@dir)
    end

    # -- rig -----------------------------------------------------------------

    def source(slug)
      @sources[slug] ||= Nabu::Store::Source.create(slug: slug, name: slug, adapter_class: "TestAdapter",
                                                    license_class: "open")
    end

    def document(slug, urn, language:, title: nil, metadata: {}, withdrawn: false)
      Nabu::Store::Document.create(source_id: source(slug).id, urn: urn, title: title, language: language,
                                   content_sha256: "x", revision: 1, withdrawn: withdrawn,
                                   metadata_json: JSON.generate(metadata))
    end

    def declared(yaml)
      path = File.join(@dir, "works.yml")
      File.write(path, yaml)
      REGISTRY.load_declared(path)
    end

    def build(declared: REGISTRY::Declared.new(holders: []))
      REGISTRY.rebuild!(catalog: @catalog, declared: declared)
    end

    def work(key)
      @catalog[:works].where(key: key).first
    end

    # urn => role for the work filed under +key+.
    def holdings(key)
      @catalog[:work_documents]
        .join(:documents, id: :document_id)
        .where(work_id: work(key).fetch(:id))
        .to_h { |row| [row.fetch(:urn), row.fetch(:role)] }
    end

    def seed_iliad
      document("perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2",
               language: "grc", title: "Iliad", metadata: { "cts_work" => "tlg0012.tlg001" })
      document("perseus-greek", "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4", language: "eng", title: "Iliad")
      document("cllg-freed", "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1", language: "grc", title: "Ilias",
                                                                          metadata: { "tlg" => "tlg0012.tlg001" })
      document("glaux", "urn:nabu:glaux:0012-001", language: "grc", title: "Homerus — Ilias",
                                                   metadata: { "tm_text" => "1218", "work" => "Ilias" })
      document("diorisis", "urn:nabu:diorisis:0012:001", language: "grc", title: "Homer — Iliad",
                                                         metadata: { "tlg_author" => "0012", "tlg_id" => "001" })
    end

    # -- the literary canon --------------------------------------------------

    def test_the_iliad_is_one_work_across_four_greek_holdings_and_a_translation
      seed_iliad
      summary = build

      iliad = work(ILIAD)
      assert_equal "Iliad", iliad.fetch(:title)
      assert_equal "grc", iliad.fetch(:language)
      assert_equal 5, iliad.fetch(:documents)
      assert_equal({ "urn:cts:greekLit:tlg0012.tlg001.perseus-grc2" => "edition",
                     "urn:cts:greekLit:tlg0012.tlg001.perseus-eng4" => "translation",
                     "urn:cts:greekLit:tlg0012.tlg001.cllg-grc1" => "edition",
                     "urn:nabu:glaux:0012-001" => "edition",
                     "urn:nabu:diorisis:0012:001" => "edition" }, holdings(ILIAD))
      assert_equal 1, summary.works
      assert_equal 5, summary.documents
    end

    def test_a_work_is_found_by_every_title_and_identifier_its_holdings_carry
      seed_iliad
      build

      names = work(ILIAD).fetch(:names).split("\n").reject(&:empty?)
      %w[iliad ilias homer-iliad homerus-ilias tlg0012-tlg001].each do |name|
        assert_includes names, name
      end
      assert_equal [ILIAD], JSON.parse(work(ILIAD).fetch(:identifiers))
    end

    def test_a_work_held_once_is_not_registered
      document("perseus-greek", "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", language: "grc", title: "Odyssey")
      build

      assert_equal 0, @catalog[:works].count
    end

    def test_withdrawn_documents_hold_nothing
      document("perseus-greek", "urn:cts:greekLit:tlg0012.tlg002.perseus-grc2", language: "grc", title: "Odyssey")
      document("cllg-freed", "urn:cts:greekLit:tlg0012.tlg002.cllg-grc1", language: "grc", title: "Odyssea",
                                                                          withdrawn: true)
      build

      assert_equal 0, @catalog[:works].count
    end

    def test_glaux_split_documents_are_excerpts_of_their_tlg_work
      document("perseus-greek", "urn:cts:greekLit:tlg0007.tlg051.perseus-grc1", language: "grc",
                                                                                title: "Agis and Cleomenes")
      document("glaux", "urn:nabu:glaux:0007-051a", language: "grc", title: "Plutarchus — Agis et Cleomenes")
      document("glaux", "urn:nabu:glaux:0007-051b", language: "grc", title: "Plutarchus — Agis et Cleomenes")
      build

      assert_equal({ "urn:cts:greekLit:tlg0007.tlg051.perseus-grc1" => "edition",
                     "urn:nabu:glaux:0007-051a" => "excerpt",
                     "urn:nabu:glaux:0007-051b" => "excerpt" }, holdings("cts:tlg0007.tlg051"))
    end

    def test_pta_joins_the_tlg_editions_and_sources_chretiennes_by_tlg_and_cpg
      # Sozomen, Historia ecclesiastica: PTA files it under its own pta urn
      # and states the TLG number and CPG beside it.
      identifiers = { "CPG" => "6030", "Pinakes-Oeuvre" => "6836", "PTA" => "pta0012.pta001",
                      "TLG" => "tlg2048.tlg001" }
      document("pta", "urn:cts:pta:pta0012.pta001.pta-grc1",
               language: "grc", title: "Historia ecclesiastica",
               metadata: { "cpg" => "6030", "tlg" => "tlg2048.tlg001", "identifiers" => identifiers })
      document("first1k-greek", "urn:cts:greekLit:tlg2048.tlg001.1st1K-grc1", language: "grc",
                                                                              title: "Historia Ecclesiastica")
      document("cllg-sc", "urn:cts:greekLit:tlg2048.tlg001.sc-cllg-grc1",
               language: "grc", title: "Histoire ecclésiastique, Livres I-IX (SC 306, 418, 495, 516)",
               metadata: { "identifiers" => { "CPG" => "6030", "ISBN" => "978-2-204-02135-7" } })
      build

      assert_equal 1, @catalog[:works].count
      assert_equal "cts:tlg2048.tlg001", @catalog[:works].get(:key)
      assert_equal %w[cpg:6030 cts:pta0012.pta001 cts:tlg2048.tlg001 pinakes:6836],
                   JSON.parse(@catalog[:works].get(:identifiers))
    end

    def test_lasla_files_its_book_documents_as_excerpts_of_the_declared_cts_work
      document("perseus-latin", "urn:cts:latinLit:phi0448.phi001.perseus-lat2", language: "lat",
                                                                                title: "Gallic War")
      document("lasla", "urn:nabu:lasla:CaesBG1", language: "lat", title: "Caesar — Bellum Gallicum (CaesBG1)",
                                                  metadata: { "lasla_code" => "CaesBG1" })
      document("lasla", "urn:nabu:lasla:CaesBG2", language: "lat", title: "Caesar — Bellum Gallicum (CaesBG2)",
                                                  metadata: { "lasla_code" => "CaesBG2" })
      build

      assert_equal({ "urn:cts:latinLit:phi0448.phi001.perseus-lat2" => "edition",
                     "urn:nabu:lasla:CaesBG1" => "excerpt", "urn:nabu:lasla:CaesBG2" => "excerpt" },
                   holdings("cts:phi0448.phi001"))
    end

    # -- the pseudepigrapha ---------------------------------------------------

    def test_ocp_files_a_works_versions_together_and_a_greek_version_joins_its_tlg_work
      document("ocp", "urn:nabu:ocp:1en.ethiopic", language: "gez", title: "1 Enoch — Ethiopic",
                                                   metadata: { "work" => "1En" })
      document("ocp", "urn:nabu:ocp:1en.greek", language: "grc", title: "1 Enoch — Greek",
                                                metadata: { "work" => "1En", "tlg" => "tlg1463.tlg001" })
      document("cllg-freed", "urn:cts:greekLit:tlg1463.tlg001.cllg-grc1", language: "grc", title: "Enoch",
                                                                          metadata: { "tlg" => "tlg1463.tlg001" })
      document("ocp", "urn:nabu:ocp:jub.greek", language: "grc", metadata: { "work" => "Jub" })
      document("ocp", "urn:nabu:ocp:jub.latin", language: "lat", metadata: { "work" => "Jub" })
      document("ocp", "urn:nabu:ocp:jub.qumran-hebrew", language: "hbo", metadata: { "work" => "Jub" })
      build

      assert_equal({ "urn:nabu:ocp:1en.ethiopic" => "translation", "urn:nabu:ocp:1en.greek" => "edition",
                     "urn:cts:greekLit:tlg1463.tlg001.cllg-grc1" => "edition" }, holdings("cts:tlg1463.tlg001"))
      assert_equal %w[cts:tlg1463.tlg001 ocp:1En], JSON.parse(work("cts:tlg1463.tlg001").fetch(:identifiers))
      assert_equal 3, holdings("ocp:Jub").size, "the three versions of Jubilees are one work"
    end

    # The Pseudepigrapha's titles are "<work> — <version or excerpting
    # work>" (catalogue 2026-12-23): the work is named by the part before
    # the dash, never "Greek" or "Praep. Evang. (Frag. 1)".
    def test_an_ocp_work_is_titled_by_the_work_not_one_versions_subtitle
      document("ocp", "urn:nabu:ocp:jub.greek", language: "grc", title: "Jubilees — Greek",
                                                metadata: { "work" => "Jub" })
      document("ocp", "urn:nabu:ocp:jub.latin", language: "lat", title: "Jubilees — Latin",
                                                metadata: { "work" => "Jub" })
      document("ocp", "urn:nabu:ocp:theod.1", language: "grc", title: "Theodotus — Praep. Evang. (Frag. 1)",
                                              metadata: { "work" => "Theod" })
      document("ocp", "urn:nabu:ocp:theod.2", language: "grc", title: "Theodotus — Praep. Evang. (Frag. 2)",
                                              metadata: { "work" => "Theod" })
      build

      assert_equal "Jubilees", work("ocp:Jub").fetch(:title)
      assert_equal "Theodotus", work("ocp:Theod").fetch(:title)
    end

    # -- the Kangyur and its translations ------------------------------------

    # SBLGNT, Nestle 1904 (macula-greek), OpenGNT and the TAGNT mint one
    # document per New Testament book under one shared book code
    # (catalogue 2026-12-20); the TLG numbers the 27 books in that order
    # (tlg0031.tlg001 Matthew … tlg027 Revelation, the CLLG titles).
    def test_a_new_testament_book_code_joins_the_tlg_editions_of_the_book
      document("cllg-freed", "urn:cts:greekLit:tlg0031.tlg001.cllg-grc1", language: "grc",
                                                                          title: "Evangelium secundum Matthaeum")
      document("sblgnt", "urn:nabu:sblgnt:matt", language: "grc", title: "ΚΑΤΑ ΜΑΘΘΑΙΟΝ")
      document("macula-greek", "urn:nabu:macula-greek:matt", language: "grc")
      document("opengnt", "urn:nabu:opengnt:matt", language: "grc")
      document("stepbible-tagnt", "urn:nabu:stepbible-tagnt:matt", language: "grc")
      document("sblgnt", "urn:nabu:sblgnt:rev", language: "grc")
      document("cllg-freed", "urn:cts:greekLit:tlg0031.tlg027.cllg-grc1", language: "grc",
                                                                          title: "Apocalypsis Joannis")
      document("sblgnt", "urn:nabu:sblgnt:intro", language: "grc")
      build

      assert_equal(%w[urn:cts:greekLit:tlg0031.tlg001.cllg-grc1 urn:nabu:macula-greek:matt urn:nabu:opengnt:matt
                      urn:nabu:sblgnt:matt urn:nabu:stepbible-tagnt:matt],
                   holdings("cts:tlg0031.tlg001").keys.sort)
      assert_equal(%w[urn:cts:greekLit:tlg0031.tlg027.cllg-grc1 urn:nabu:sblgnt:rev],
                   holdings("cts:tlg0031.tlg027").keys.sort)
      assert_equal(["edition"], holdings("cts:tlg0031.tlg001").values.uniq)
    end

    # The Robinson–Pierpont Byzantine text and Tischendorf's eighth edition
    # mint on the same book codes; their parts that are not a book (the
    # Byzantine appendices, Tischendorf's first form of the pericope) join
    # no work.
    def test_the_byzantine_and_tischendorf_books_join_the_tlg_works
      document("sblgnt", "urn:nabu:sblgnt:john", language: "grc")
      document("rp-byzantine", "urn:nabu:rp-byzantine:john", language: "grc")
      document("rp-byzantine", "urn:nabu:rp-byzantine:pa", language: "grc")
      document("tischendorf", "urn:nabu:tischendorf:john", language: "grc")
      document("tischendorf", "urn:nabu:tischendorf:john-first-form", language: "grc")
      build

      assert_equal(%w[urn:nabu:rp-byzantine:john urn:nabu:sblgnt:john urn:nabu:tischendorf:john],
                   holdings("cts:tlg0031.tlg004").keys.sort)
    end

    def test_a_tohoku_number_joins_the_derge_text_and_its_84000_translation
      document("derge-kangyur", "urn:nabu:derge-kangyur:toh1-1", language: "xct")
      document("e84000", "urn:nabu:e84000:toh1-1", language: "en", title: "The Chapter on Going Forth")
      build

      toh = work("toh:1-1")
      assert_equal "xct", toh.fetch(:language)
      assert_equal "The Chapter on Going Forth", toh.fetch(:title)
      assert_equal({ "urn:nabu:derge-kangyur:toh1-1" => "edition", "urn:nabu:e84000:toh1-1" => "translation" },
                   holdings("toh:1-1"))
    end

    # -- the Mishnah and its witnesses -----------------------------------------

    SEFARIA_BERAKHOT = "urn:nabu:sefaria:mishnah-berakhot"

    def seed_mishnah_berakhot
      %w[he:mishnah-ed-romm-vilna-1913 he:torat-emet-357].each do |version|
        document("sefaria", "#{SEFARIA_BERAKHOT}:#{version}", language: "hbo", title: "Mishnah Berakhot")
      end
      %w[mishnah-yomit-by-dr-joshua-kulp open-mishnah sefaria-community-translation].each do |version|
        document("sefaria", "#{SEFARIA_BERAKHOT}:en:#{version}", language: "eng", title: "Mishnah Berakhot")
      end
    end

    def witness(urn, title, work)
      document("digital-mishnah", urn, language: "hbo", title: title, metadata: { "mishnah_work" => work })
    end

    def test_the_sefaria_mishnah_versions_of_a_tractate_are_one_hebrew_work
      seed_mishnah_berakhot
      document("sefaria", "urn:nabu:sefaria:bartenura-on-mishnah-berakhot:he:vilna",
               language: "hbo", title: "Bartenura on Mishnah")
      build

      berakhot = work("mishnah:mishnah-berakhot")
      assert_equal "hbo", berakhot.fetch(:language), "three English versions never outvote the Hebrew work"
      assert_equal "Mishnah Berakhot", berakhot.fetch(:title)
      roles = holdings("mishnah:mishnah-berakhot")
      assert_equal 5, roles.size, "a commentary on the tractate is not the tractate"
      assert_equal "edition", roles.fetch("urn:nabu:sefaria:mishnah-berakhot:he:torat-emet-357")
      assert_equal "translation", roles.fetch("urn:nabu:sefaria:mishnah-berakhot:en:open-mishnah")
    end

    def test_a_digital_mishnah_witness_joins_its_tractate_by_the_sefaria_work
      seed_mishnah_berakhot
      witness("urn:nabu:digital-mishnah:S07326:berakhot",
              "Mishnah Berakhot — An electronic transcription of Kaufmann MS A50 of the Mishnah", "mishnah-berakhot")
      witness("urn:nabu:digital-mishnah:S00483:berakhot",
              "Mishnah Berakhot — An Electronic Edition of Mishnah MS. Biblioteca Palatina 3173", "mishnah-berakhot")
      document("sefaria", "urn:nabu:sefaria:pirkei-avot:he:torat-emet-357", language: "hbo", title: "Pirkei Avot")
      witness("urn:nabu:digital-mishnah:S07326:avot", "Mishnah Avot — Kaufmann", "pirkei-avot")
      build

      berakhot = holdings("mishnah:mishnah-berakhot")
      assert_equal 7, berakhot.size
      assert_equal "edition", berakhot.fetch("urn:nabu:digital-mishnah:S07326:berakhot")
      assert_equal "edition", berakhot.fetch("urn:nabu:digital-mishnah:S00483:berakhot")
      assert_equal({ "urn:nabu:sefaria:pirkei-avot:he:torat-emet-357" => "edition",
                     "urn:nabu:digital-mishnah:S07326:avot" => "edition" }, holdings("mishnah:pirkei-avot"))
    end

    # The live titles of the Mishnah family are "<tractate> — <version>"
    # (catalogue 2026-12-23): the work is the tractate, never the shortest
    # version's subtitle ("Torat Emet 357").
    def test_a_mishnah_tractate_is_titled_by_the_tractate_not_one_versions_subtitle
      { "he:torat-emet-357" => "Torat Emet 357",
        "he:mishnah-ed-romm-vilna-1913" => "Mishnah, ed. Romm, Vilna 1913" }.each do |version, subtitle|
        document("sefaria", "#{SEFARIA_BERAKHOT}:#{version}", language: "hbo",
                                                              title: "Mishnah Berakhot — #{subtitle}")
      end
      document("sefaria", "#{SEFARIA_BERAKHOT}:en:open-mishnah", language: "eng",
                                                                 title: "Mishnah Berakhot — Open Mishnah")
      witness("urn:nabu:digital-mishnah:S07326:berakhot",
              "Mishnah Berakhot — An electronic transcription of Kaufmann MS A50 of the Mishnah", "mishnah-berakhot")
      build

      assert_equal "Mishnah Berakhot", work("mishnah:mishnah-berakhot").fetch(:title)
    end

    # -- the Tosefta and its witness -------------------------------------------

    LIEBERMAN_BERAKHOT = "urn:nabu:sefaria:tosefta-berakhot-lieberman"

    def test_the_vienna_witness_joins_the_lieberman_edition_and_never_the_vilna_one
      lieberman = "Tosefta Berakhot (Lieberman)"
      vienna = "urn:nabu:digital-mishnah-tosefta:S00040"
      document("sefaria", "#{LIEBERMAN_BERAKHOT}:he:the-tosefta-according-to-to-codex-vienna-third-augmented-" \
                          "edition-jts-2001", language: "hbo", title: lieberman)
      document("sefaria", "#{LIEBERMAN_BERAKHOT}:en:sefaria-community-translation", language: "eng", title: lieberman)
      document("sefaria", "urn:nabu:sefaria:tosefta-berakhot:en:sefaria-community-translation",
               language: "eng", title: "Tosefta Berakhot")
      document("digital-mishnah-tosefta", "#{vienna}:berakhot",
               language: "hbo", title: "Tosefta Berakhot — Vienna",
               metadata: { "tosefta_work" => "tosefta-berakhot-lieberman" })
      document("digital-mishnah-tosefta", "#{vienna}:sanhedrin", language: "hbo", title: "Tosefta Sanhedrin — Vienna")
      build

      berakhot = holdings("tosefta:tosefta-berakhot-lieberman")
      assert_equal 3, berakhot.size, "the Vilna edition is another numbering, another segment"
      assert_equal "edition", berakhot.fetch("urn:nabu:digital-mishnah-tosefta:S00040:berakhot")
      assert_equal "translation", berakhot.fetch("#{LIEBERMAN_BERAKHOT}:en:sefaria-community-translation")
      assert_equal "hbo", work("tosefta:tosefta-berakhot-lieberman").fetch(:language)
      assert_nil work("tosefta:tosefta-berakhot"), "one holder registers nothing"
    end

    # Past Bava Batra the Vienna witness and Sefaria's Tosefta share no
    # confirmed numbering: the witness joins the tractate as its WITNESS,
    # never as the same edition.
    def test_a_vienna_tractate_past_lieberman_joins_sefarias_tractate_as_its_witness
      document("sefaria", "urn:nabu:sefaria:tosefta-sanhedrin:en:sefaria-community-translation",
               language: "eng", title: "Tosefta Sanhedrin")
      document("digital-mishnah-tosefta", "urn:nabu:digital-mishnah-tosefta:S00040:sanhedrin",
               language: "hbo", title: "Tosefta Sanhedrin — Vienna",
               metadata: { "tosefta_witness_of" => "tosefta-sanhedrin" })
      build

      sanhedrin = holdings("tosefta:tosefta-sanhedrin")
      assert_equal 2, sanhedrin.size
      assert_equal "witness", sanhedrin.fetch("urn:nabu:digital-mishnah-tosefta:S00040:sanhedrin")
      assert_equal "Tosefta Sanhedrin", work("tosefta:tosefta-sanhedrin").fetch(:title)
    end

    # Live titles (catalogue 2026-12-23): the work takes the tractate's name
    # from its Hebrew editions, never the Vienna witness's subtitle.
    def test_a_tosefta_tractate_is_titled_by_the_tractate_not_one_witness_subtitle
      lieberman = "Tosefta Berakhot (Lieberman)"
      jts = "The Tosefta according to to codex Vienna. Third Augmented Edition, JTS 2001"
      document("sefaria", "#{LIEBERMAN_BERAKHOT}:he:the-tosefta-according-to-to-codex-vienna-third-augmented-" \
                          "edition-jts-2001", language: "hbo", title: "#{lieberman} — #{jts}")
      document("sefaria", "#{LIEBERMAN_BERAKHOT}:en:sefaria-community-translation",
               language: "eng", title: "#{lieberman} — Sefaria Community Translation")
      document("digital-mishnah-tosefta", "urn:nabu:digital-mishnah-tosefta:S00040:berakhot",
               language: "hbo", title: "Tosefta Berakhot — Text of Tosefta from the Vienna MS (S00040)",
               metadata: { "tosefta_work" => "tosefta-berakhot-lieberman" })
      build

      assert_equal "Tosefta Berakhot", work("tosefta:tosefta-berakhot-lieberman").fetch(:title)
    end

    # -- inscriptions and papyri ---------------------------------------------

    def test_edh_and_edr_editions_of_one_inscription_share_its_trismegistos_number
      document("edh", "urn:nabu:edh:hd000001", language: "lat", metadata: { "tm_nr" => "251193" })
      document("edr", "urn:nabu:edr:edr078902", language: "lat", metadata: { "tm_nr" => "251193" })
      build

      assert_equal({ "urn:nabu:edh:hd000001" => "edition", "urn:nabu:edr:edr078902" => "edition" },
                   holdings("tm:251193"))
    end

    def test_a_cross_reference_to_another_database_record_joins_that_record
      document("irt", "urn:nabu:irt:irt0001", language: "lat", metadata: { "edh" => "059004" })
      document("edh", "urn:nabu:edh:hd059004", language: "lat")
      document("isicily", "urn:nabu:isicily:isic000001",
               language: "lat", metadata: { "edcs" => "21900531", "related" => ["edcs:21900531"] })
      document("edcs", "urn:nabu:edcs:21900531", language: "lat", title: "CIL 10, 07190",
                                                 metadata: { "edcs_id" => "EDCS-21900531" })
      build

      assert_equal %w[urn:nabu:edh:hd059004 urn:nabu:irt:irt0001], holdings("urn:nabu:edh:hd059004").keys.sort
      assert_equal %w[urn:nabu:edcs:21900531 urn:nabu:isicily:isic000001],
                   holdings("urn:nabu:edcs:21900531").keys.sort
    end

    def test_cross_references_from_an_undeclared_source_link_nothing
      # ETCSL's related urns point at OTHER compositions: a reference, not
      # the same text.
      document("etcsl", "urn:nabu:etcsl:0.1.2", language: "sux",
                                                title: "Ur III catalogue at Yale (Y1) -- a composite transliteration",
                                                metadata: { "related" => ["urn:nabu:etcsl:2.4.1.5"] })
      document("etcsl", "urn:nabu:etcsl:2.4.1.5",
               language: "sux",
               title: "A šir-namšub (?) to Nanna for Ur-Namma (Ur-Namma E) -- a composite transliteration")
      build

      assert_equal 0, @catalog[:works].count
    end

    def test_tablet_exemplars_are_witnesses_of_their_composite
      document("cdli", "urn:nabu:cdli:p000001", language: "qpc", title: "CDLI Lexical 000002, ex. 065",
                                                metadata: { "related" => ["urn:nabu:cdli:q000002"] })
      document("cdli", "urn:nabu:cdli:p000002", language: "qpc", title: "CDLI Lexical 000002, ex. 066",
                                                metadata: { "related" => ["urn:nabu:cdli:q000002"] })
      build

      composite = work("urn:nabu:cdli:q000002")
      assert_equal "CDLI Lexical 000002", composite.fetch(:title)
      assert_equal({ "urn:nabu:cdli:p000001" => "witness", "urn:nabu:cdli:p000002" => "witness" },
                   holdings("urn:nabu:cdli:q000002"))
    end

    def test_an_oracc_edition_of_a_tablet_joins_cdlis_record_by_its_p_number
      document("cdli", "urn:nabu:cdli:p500443", language: "akk", title: "UF 13, 201-268")
      document("oracc", "urn:nabu:oracc:aemw-alalakh-idrimi:P500443", language: "akk",
                                                                      title: "Statue of Idrimi Body Inscription")
      document("oracc", "urn:nabu:oracc:aemw-alalakh-idrimi:P500443-en",
               language: "eng", title: "Statue of Idrimi Body Inscription (English translation)")
      build

      assert_equal %w[urn:nabu:cdli:p500443 urn:nabu:oracc:aemw-alalakh-idrimi:P500443],
                   holdings("urn:nabu:cdli:p500443").keys.sort
    end

    # -- Old English: the Cameron number -------------------------------------

    def test_a_cameron_number_joins_the_doe_corpus_aspr_and_a_single_text_ycoe_file
      document("doec", "urn:nabu:doec:A3.6", language: "ang", title: "The Wanderer",
                                             metadata: { "cameron_number" => "A3.6" })
      document("aspr", "urn:nabu:aspr:A3.6", language: "ang", title: "The Wanderer")
      document("doec", "urn:nabu:doec:B14.32", language: "ang", title: "Norðhymbra preosta lagu",
                                               metadata: { "cameron_number" => "B14.32" })
      document("ycoe", "urn:nabu:ycoe:conorthu.o3", language: "ang", title: "Northumbra Preosta Lagu",
                                                    metadata: { "cameron_number" => "B14.32" })
      build

      assert_equal({ "urn:nabu:aspr:A3.6" => "edition", "urn:nabu:doec:A3.6" => "edition" },
                   holdings("cameron:A3.6"))
      assert_equal %w[urn:nabu:doec:B14.32 urn:nabu:ycoe:conorthu.o3], holdings("cameron:B14.32").keys.sort
    end

    def test_a_ycoe_file_bundling_several_texts_joins_nothing
      document("doec", "urn:nabu:doec:B1.1.2", language: "ang", metadata: { "cameron_number" => "B1.1.2" })
      document("ycoe", "urn:nabu:ycoe:cocathom1.o3", language: "ang",
                                                     metadata: { "cameron_number" => "B1.1.2 - B1.1.42" })
      build

      assert_nil work("cameron:B1.1.2")
    end

    def test_asprs_waldere_numbers_map_onto_the_doe_numbering
      document("doec", "urn:nabu:doec:A8", language: "ang", title: "Waldere", metadata: { "cameron_number" => "A8" })
      document("doec", "urn:nabu:doec:A8.1", language: "ang", title: "Waldere",
                                             metadata: { "cameron_number" => "A8.1" })
      document("aspr", "urn:nabu:aspr:A8.1", language: "ang", title: "Waldere, Fragment II")
      document("aspr", "urn:nabu:aspr:A8.2", language: "ang", title: "Waldere B")
      build

      assert_equal %w[urn:nabu:aspr:A8.1 urn:nabu:doec:A8], holdings("cameron:A8").keys.sort
      assert_equal %w[urn:nabu:aspr:A8.2 urn:nabu:doec:A8.1], holdings("cameron:A8.1").keys.sort
    end

    def test_an_mtaac_annotation_of_a_tablet_joins_cdlis_record_and_the_oracc_edition
      document("cdli", "urn:nabu:cdli:p100065", language: "sux", title: "AAS 078")
      document("oracc", "urn:nabu:oracc:epsd2-admin-ur3:P100065", language: "sux", title: "AAS 078 = CFC 008")
      document("mtaac", "urn:nabu:mtaac:P100065", language: "sux", title: "P100065",
                                                  metadata: { "related" => ["urn:nabu:cdli:p100065"] })
      build

      assert_equal %w[urn:nabu:cdli:p100065 urn:nabu:mtaac:P100065 urn:nabu:oracc:epsd2-admin-ur3:P100065],
                   holdings("urn:nabu:cdli:p100065").keys.sort
    end

    # -- Old French: the Jonas number -----------------------------------------

    def test_a_jonas_number_joins_the_editions_and_transcriptions_of_one_chanson_de_geste
      berne = "Garin le Lorrain — Extraits du ms. de Berne 113: numérisation de l'édition Bertoni"
      vatican = "Garin le Lorrain — Transcription allographétique du fragment de la bibliothèque vaticane " \
                "(Vat. lat. 273)"
      floovant = "Floovant — Numérisation de l'édition de Guessard de 1858"
      document("geste", "urn:nabu:geste:ed_GarLorrBe2", language: "fro", title: berne,
                                                        metadata: { "jonas" => "5643" })
      document("geste", "urn:nabu:geste:transcr_GarLorr_X", language: "fro", title: vatican,
                                                            metadata: { "jonas" => "5643" })
      document("geste", "urn:nabu:geste:ed_FloovG", language: "fro", title: floovant,
                                                    metadata: { "jonas" => "8361" })
      build

      garin = work("jonas:5643")
      assert_equal "Garin le Lorrain", garin.fetch(:title), "the poem, never one witness's subtitle"
      assert_equal "fro", garin.fetch(:language)
      assert_equal({ "urn:nabu:geste:ed_GarLorrBe2" => "edition", "urn:nabu:geste:transcr_GarLorr_X" => "edition" },
                   holdings("jonas:5643"))
      assert_nil work("jonas:8361"), "a poem held once is not registered"
    end

    def test_a_jonas_number_names_only_digits
      document("geste", "urn:nabu:geste:a", language: "fro", metadata: { "jonas" => "5643a" })
      document("geste", "urn:nabu:geste:b", language: "fro", metadata: { "jonas" => "5643a" })
      build

      assert_nil work("jonas:5643a")
    end

    # -- the declared exceptions ---------------------------------------------

    def test_a_declared_holder_joins_the_work_with_its_declared_role
      seed_iliad
      document("papyri-ddbdp", "urn:nabu:dclp:60896", language: "grc", title: "Iliad I 152-181",
                                                      metadata: { "tm_nr" => "60896" })
      summary = build(declared: declared(<<~YAML))
        works:
          cts:tlg0012.tlg001:
            - urn: urn:nabu:dclp:60896
              role: witness
              evidence: DCLP keyword "Homerus; Ilias 01.152-181"
      YAML

      assert_equal "witness", holdings(ILIAD).fetch("urn:nabu:dclp:60896")
      assert_equal "declared", @catalog[:work_documents]
        .join(:documents, id: :document_id).where(urn: "urn:nabu:dclp:60896").get(:basis)
      assert_equal 1, summary.declared
    end

    # A commentary is a work of its own that comments on another: declared
    # with role commentary, it joins the commented work as its commentary
    # while staying the edition of its own work (never merging the two).
    def test_a_declared_commentary_joins_the_commented_work_and_keeps_its_own
      seed_iliad
      document("first1k-greek", "urn:cts:greekLit:tlg5026.tlg001.1st1K-grc1", language: "grc",
                                                                              title: "Scholia in Iliadem")
      document("cllg-freed", "urn:cts:greekLit:tlg5026.tlg001.cllg-grc1", language: "grc",
                                                                          title: "Scholia in Iliadem")
      build(declared: declared(<<~YAML))
        works:
          cts:tlg0012.tlg001:
            - urn: urn:cts:greekLit:tlg5026.tlg001.1st1K-grc1
              role: commentary
              evidence: the scholia's own title
      YAML

      assert_equal "commentary", holdings(ILIAD).fetch("urn:cts:greekLit:tlg5026.tlg001.1st1K-grc1")
      own = holdings("cts:tlg5026.tlg001")
      assert_equal "edition", own.fetch("urn:cts:greekLit:tlg5026.tlg001.1st1K-grc1")
      refute own.key?("urn:cts:greekLit:tlg0012.tlg001.perseus-grc2"), "the two works stay apart"
      refute holdings(ILIAD).key?("urn:cts:greekLit:tlg5026.tlg001.cllg-grc1"),
             "only the declared copy comments on the Iliad"
    end

    def test_a_declared_holder_the_catalog_lacks_is_counted_missing
      seed_iliad
      summary = build(declared: declared(<<~YAML))
        works:
          cts:tlg0012.tlg001:
            - urn: urn:nabu:dclp:99999999
              role: witness
              evidence: none held
      YAML

      assert_equal 0, summary.declared
      assert_equal ["urn:nabu:dclp:99999999"], summary.declared_missing
    end

    def test_a_declared_role_outside_the_four_is_refused
      assert_raises(Nabu::ValidationError) { declared(<<~YAML) }
        works:
          cts:tlg0012.tlg001:
            - urn: urn:nabu:dclp:60896
              role: copy
              evidence: x
      YAML
    end

    def test_the_shipped_exceptions_file_loads_and_every_holder_states_its_evidence
      table = REGISTRY.load_declared
      refute_empty table.holders
      table.holders.each { |holder| refute_empty holder.evidence.to_s.strip, holder.urn }
    end

    # -- derivation ----------------------------------------------------------

    # -- Syriaca.org works (the Digital Syriac Corpus's own refs) -------------

    def syriac(number, work:, parents: [], parent_titles: [], title: "Demonstration #{number}")
      metadata = { "work" => "http://syriaca.org/work/#{work}" }
      metadata["parent_work_refs"] = parents.map { |p| "http://syriaca.org/work/#{p}" } unless parents.empty?
      metadata["parent_works"] = parent_titles unless parent_titles.empty?
      document("syriac-corpus", "urn:nabu:syriac-corpus:#{number}", language: "syc", title: title,
                                                                    metadata: metadata)
    end

    def test_syriac_corpus_parts_line_up_as_excerpts_of_their_parent_work
      syriac(1, work: 8503, parents: %w[8501], parent_titles: ["The Demonstrations"])
      syriac(2, work: 8504, parents: %w[8501], parent_titles: ["The Demonstrations"])
      build

      demonstrations = work("syriaca:8501")
      assert_equal "The Demonstrations", demonstrations.fetch(:title), "the parent title the documents carry"
      assert_equal "syc", demonstrations.fetch(:language)
      assert_equal({ "urn:nabu:syriac-corpus:1" => "excerpt", "urn:nabu:syriac-corpus:2" => "excerpt" },
                   holdings("syriaca:8501"))
      assert_nil work("syriaca:8503"), "a work one document holds is not registered"
      assert_equal ["syriaca:8501"],
                   Nabu::Query::Works.new(catalog: @catalog).find("The Demonstrations").map(&:key)
    end

    def test_the_nearest_parent_is_the_work_never_the_whole_ladder
      syriac(30, work: 72, parents: %w[71 70], parent_titles: ["The Four Gospels", "The Peshitta New Testament"])
      syriac(31, work: 73, parents: %w[71 70], parent_titles: ["The Four Gospels", "The Peshitta New Testament"])
      build

      assert_equal "The Four Gospels", work("syriaca:71").fetch(:title)
      assert_nil work("syriaca:70"), "the outer ladder rung files nothing"
    end

    def test_two_documents_of_one_syriaca_work_are_its_editions
      syriac(40, work: 8612, title: "A")
      syriac(41, work: 8612, title: "A")
      # upstream's empty ref (nine held documents carry ".../work/") never keys
      %w[42 43].each do |number|
        empty = { "work" => "http://syriaca.org/work/" }
        document("syriac-corpus", "urn:nabu:syriac-corpus:#{number}", language: "syc", title: "B", metadata: empty)
      end
      build

      assert_equal({ "urn:nabu:syriac-corpus:40" => "edition", "urn:nabu:syriac-corpus:41" => "edition" },
                   holdings("syriaca:8612"))
      assert_equal 1, @catalog[:works].count
    end

    def test_a_rebuild_is_idempotent
      seed_iliad
      build
      first = [@catalog[:works].order(:key).all, @catalog[:work_documents].order(:work_id, :document_id).all]
      build
      second = [@catalog[:works].order(:key).all, @catalog[:work_documents].order(:work_id, :document_id).all]

      assert_equal first, second
    end

    def test_the_summary_counts_works_by_identifier_family_and_times_the_build
      seed_iliad
      document("edh", "urn:nabu:edh:hd000001", language: "lat", metadata: { "tm_nr" => "251193" })
      document("edr", "urn:nabu:edr:edr078902", language: "lat", metadata: { "tm_nr" => "251193" })
      summary = build

      assert_equal({ "cts" => 1, "tm" => 1 }, summary.by_family)
      assert_operator summary.seconds, :>=, 0
      line = REGISTRY.report_line(summary)
      assert_match(/2 works · 7 documents/, line)
      assert_match(/cts 1/, line)
    end

    def builder_law_catalog
      seed_iliad
      @catalog
    end

    def builder_law_build!(db) = REGISTRY.rebuild!(catalog: db, declared: REGISTRY::Declared.new(holders: []))

    def builder_law_starve!(db) = db[:documents].update(withdrawn: true)

    def builder_law_rows(db) = db[:works]
  end
end
