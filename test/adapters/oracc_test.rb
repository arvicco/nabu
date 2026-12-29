# frozen_string_literal: true

require "test_helper"

module Adapters
  # Nabu::Adapters::Oracc (P10-1): discover walks <workdir>/<project>/
  # corpusjson/*.json (skipping the catalog-only EMPTY files — an upstream
  # norm, not damage), parse delegates to OraccJsonParser, fetch downloads and
  # unpacks the per-project HTTP zips via Nabu::ZipFetch. No network: fetch is
  # exercised against WebMock-stubbed zip responses ASSEMBLED IN THE TEST from
  # the real checked-in fixture files (the corpusjson/metadata/catalogue
  # payloads are genuine upstream data; only the zip envelope is built here —
  # ORACC serves `application/zip` with a `Last-Modified` header, the shape
  # recorded by the P9-5a scout and honestly reproduced below).
  class OraccTest < Minitest::Test
    include AdapterConformance
    include StoreTestDB
    include RecordCrawlWireLaw

    def wire_law_url = "https://oracc.museum.upenn.edu/rimanum/P405134/html"
    def wire_law_body = File.binread(File.join(FIXTURES, "html-en", "rimanum", "P405134.html"))
    def wire_law_get = Nabu::Adapters::Oracc.new(crawl_delay: 0).send(:fragment_body, wire_law_url)

    FIXTURES = Nabu::TestSupport.fixtures("oracc")

    # The conformance instance is translations-enabled (the registry shape
    # once sources.yml carries `translations: true`), so the -en sibling
    # documents run the whole conformance gauntlet too. crawl_delay 0 keeps
    # the WebMock'd fetch tests instant.
    def conformance_adapter
      Nabu::Adapters::Oracc.new(translations: true, crawl_delay: 0)
    end

    def conformance_workdir
      FIXTURES
    end

    def conformance_expected_source_id
      "oracc"
    end

    # -- discover -------------------------------------------------------------

    def test_discover_yields_tablets_and_their_translations_sorted_by_urn
      refs = conformance_adapter.discover(FIXTURES).to_a
      assert_equal %w[
        urn:nabu:oracc:etcsri:Q001299
        urn:nabu:oracc:etcsri:Q004151
        urn:nabu:oracc:rimanum:P405134
        urn:nabu:oracc:rimanum:P405134-en
        urn:nabu:oracc:rimanum:P405432
        urn:nabu:oracc:rimanum:P405432-en
        urn:nabu:oracc:saao-saa01:P224395
        urn:nabu:oracc:saao-saa01:P224395-en
      ], refs.map(&:id)
    end

    def test_discover_without_the_translations_flag_is_inert
      # The registry default (no `translations: true`) must behave exactly as
      # before P13-4: tablets only, even with html-en fixtures on disk.
      ids = Nabu::Adapters::Oracc.new.discover(FIXTURES).map(&:id)
      assert_equal %w[
        urn:nabu:oracc:etcsri:Q001299
        urn:nabu:oracc:etcsri:Q004151
        urn:nabu:oracc:rimanum:P405134
        urn:nabu:oracc:rimanum:P405432
        urn:nabu:oracc:saao-saa01:P224395
      ], ids
    end

    def test_discover_translation_refs_carry_kind_corpusjson_and_title
      ref = conformance_adapter.discover(FIXTURES)
                               .find { |r| r.id == "urn:nabu:oracc:saao-saa01:P224395-en" }
      assert_equal "translation", ref.metadata["kind"]
      assert_equal "saao-saa01", ref.metadata["project"]
      assert ref.metadata["corpusjson"].end_with?("saao-saa01/saa01/corpusjson/P224395.json"),
             "the ref must carry the sibling corpusjson path for ref→label alignment"
      assert_equal "SAA 01 175 (English translation)", ref.metadata["title"]
    end

    def test_discover_skips_orphan_html_without_a_live_corpusjson
      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(FIXTURES, "rimanum"), File.join(root, "rimanum"))
        orphans = File.join(root, "html-en", "rimanum")
        FileUtils.mkdir_p(orphans)
        FileUtils.cp(File.join(FIXTURES, "html-en", "rimanum", "P405432.html"),
                     File.join(orphans, "P999999.html"))
        adapter = conformance_adapter
        ids = adapter.discover(root).map(&:id)
        refute_includes ids, "urn:nabu:oracc:rimanum:P999999-en",
                        "a translation without its tablet is unrenderable — skipped by rule"
        assert_operator adapter.discovery_skips(root).skipped_by_rule, :>, 0,
                        "the orphan must be counted, never silent"
      end
    end

    def test_discover_skips_catalog_only_empty_corpusjson_files
      ids = conformance_adapter.discover(FIXTURES).map(&:id)
      refute_includes ids, "urn:nabu:oracc:rimanum:P405254",
                      "the 0-byte catalog-only file must be skipped, not yielded"
    end

    def test_discover_resolves_titles_from_the_catalogue_designation
      refs = conformance_adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
      assert_equal "UF 10, 152 26", refs["urn:nabu:oracc:rimanum:P405432"].metadata["title"]
      assert_equal "Amar-Suena 2049add / CDLI Seals 000423",
                   refs["urn:nabu:oracc:etcsri:Q004151"].metadata["title"]
      assert_equal "rimanum", refs["urn:nabu:oracc:rimanum:P405432"].metadata["project"]
    end

    # P62-2: the catalogue period rides discovery as an adapter-emitted
    # facet ({"facets" => {"period" => {"value" => …}}} — the ebl shape
    # FacetBuilder already reads), and parse threads it into the document's
    # metadata — so the akk/sux period rules can finally reach oracc's own
    # period labels (the 123k-entry census). A member without a period
    # emits no facet key; the -en sibling carries its tablet's (the same
    # artifact).
    def test_discover_and_parse_thread_the_catalogue_period_as_a_facet
      refs = conformance_adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
      ref = refs["urn:nabu:oracc:rimanum:P405134"]
      assert_equal({ "period" => { "value" => "Old Babylonian" } }, ref.metadata["facets"],
                   "a genre-less member emits the period facet alone")

      document = conformance_adapter.parse(ref)
      assert_equal({ "period" => { "value" => "Old Babylonian" } }, document.metadata["facets"],
                   "the parser passes the facet through to the persisted document metadata")
    end

    # P100-2: the catalogue GENRE rides the same seam (the kind axis'
    # oracc emission — 115,263 genre-bearing catalogue entries censused
    # 2026-09-14): {"genre" => {"value" => …}} beside the period,
    # absent when the member carries none.
    def test_discover_threads_the_catalogue_genre_as_a_facet
      refs = conformance_adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
      etcsri = refs["urn:nabu:oracc:etcsri:Q001299"]
      assert_equal "Royal Inscription", etcsri.metadata.dig("facets", "genre", "value")
      assert_equal "Early Dynastic", etcsri.metadata.dig("facets", "period", "value"),
                   "genre joins the period facet, never replaces it"

      document = conformance_adapter.parse(etcsri)
      assert_equal "Royal Inscription", document.metadata.dig("facets", "genre", "value")
    end

    # -- the catalogue extras (Nabu::Adapters::OraccCatalogue) ----------------

    # The member's persons, works identity, archive and sender place ride
    # the parsed document's metadata beside the facets.
    def test_parse_threads_the_catalogue_persons_works_and_sender_place
      refs = conformance_adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
      document = conformance_adapter.parse(refs["urn:nabu:oracc:saao-saa01:P224395"])
      metadata = document.metadata
      assert_equal "Sargon II", metadata["ruler"]
      assert_equal "Adda-hati", metadata["ancient_author"]
      assert_equal "the king", metadata["ancient_recipient"]
      assert_equal "adda-hati", metadata["dossier_list"]
      assert_equal "Arabs Attack a Column of Booty", metadata["work_title"]
      assert_equal "006 - Northwest Palace, Room ZT 4", metadata["archive"]
      assert_equal "ND 02381", metadata["excavation_no"]
      assert_equal "721–705 BC", metadata["regnal_dates"]
      assert_equal "Hamath", metadata["sender_loc"]
      assert_equal "Administrative Letter", metadata.dig("facets", "genre", "value"), "facets unchanged"
      assert_equal "SAA 01 175", document.title, "the designation stays the document title"
    end

    def test_parse_threads_royal_works_identity_and_the_composite_edge
      refs = conformance_adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
      metadata = conformance_adapter.parse(refs["urn:nabu:oracc:etcsri:Q004151"]).metadata
      assert_equal "RIME 3-2.01.03.2049add", metadata["rime_no"]
      assert_equal "Ur", metadata["dynastic_seat"]
      assert_equal "Amar-Suena", metadata["ruler"]
      assert_equal "LIT", metadata["supergenre"]
      assert_equal ["urn:nabu:cdli:q004151"], metadata["related"],
                   "the composite Q mints the CDLI hub target CDLI's composite_id mints"
    end

    # The -en sibling is the same artifact: it carries the catalogue
    # metadata (persons, sender place) but asserts no edges — the tablet
    # document does, once.
    def test_translation_siblings_carry_the_catalogue_metadata_but_no_edges
      refs = conformance_adapter.discover(FIXTURES).to_h { |ref| [ref.id, ref] }
      metadata = conformance_adapter.parse(refs["urn:nabu:oracc:saao-saa01:P224395-en"]).metadata
      assert_equal "Adda-hati", metadata["ancient_author"]
      assert_equal "Hamath", metadata["sender_loc"]
      assert_nil metadata["related"]
    end

    def test_reference_edges_run_under_the_oracc_producer
      assert Nabu::Adapters::Oracc.reference_edges?
      producer = Nabu::Adapters::Oracc.reference_producer(catalog: nil, journal: nil)
      assert_equal "oracc", producer.producer
    end

    # -- P11-7 fix 1: subproject NESTED-ROOT discovery ------------------------

    # The saao/saa01 (and rinap/rinap1) zips unpack with a nested root —
    # <slug>/saa01/corpusjson, not <slug>/corpusjson — so discover found zero of
    # their texts and the sync reported success. discover must now find
    # corpusjson at either depth.
    DEFECTS = Nabu::TestSupport.fixtures("oracc_p11_7")

    def test_discover_finds_subproject_texts_under_a_nested_root
      ids = Nabu::Adapters::Oracc.new.discover(DEFECTS).map(&:id)
      assert_includes ids, "urn:nabu:oracc:saao-saa01:P334176",
                      "the nested saao-saa01/saa01/corpusjson text must be discovered"
    end

    # -- P11-7 fix 7: discovery accounting (the systemic skip-visibility fix) --

    def test_discovery_skips_counts_zero_byte_skeletons_by_rule
      skips = Nabu::Adapters::Oracc.new.discovery_skips(DEFECTS)
      assert_equal 1, skips.skipped_by_rule, "the 0-byte dcclt file is a by-rule skip"
      assert_equal 0, skips.unrecognized
      assert_predicate skips, :clean?
    end

    def test_discovery_flags_a_project_tree_with_no_corpusjson_loudly
      Dir.mktmpdir do |root|
        # rimanum is a registered project: give it a tree but NO corpusjson
        # (the nested-root/unpack signature) — that must be loud, never silent.
        FileUtils.mkdir_p(File.join(root, "rimanum"))
        skips = Nabu::Adapters::Oracc.new.discovery_skips(root)
        assert_equal 1, skips.unrecognized
        refute_predicate skips, :clean?
        assert_match(/rimanum.*no corpusjson/, skips.notes.first)
      end
    end

    # -- P14-9 fix 3: a proxy/portal corpus is a benign skip, not a loud zero --

    def test_discovery_recognizes_a_proxy_corpus_as_a_benign_skip
      # riao/ribo/dcclt-jena are PROXY corpora: corpus.json is `type:corpus`
      # with a `proxies` map, their texts hosted in out-of-scope sibling
      # subprojects (PROJECTS note). Owning no corpusjson is BY DESIGN, so the
      # discovery accounting must NOT flag them as an unpack/layout error.
      skips = Nabu::Adapters::Oracc.new.discovery_skips(Nabu::TestSupport.fixtures("oracc_p14_9"))
      assert_equal 0, skips.unrecognized, "a proxy corpus is not an unpack error"
      assert_predicate skips, :clean?
    end

    # -- P31-0: ario + the four epsd2 corpora (config expansion) ---------------
    #
    # Five new PROJECTS rows ride the existing machinery against their own
    # fixture tree (the oracc_p14_9 own-tree precedent — the main discover-
    # walked corpus stays byte-stable). What the tree pins:
    #   * ario (Achaemenid royal trilinguals): peo/elx/akk tagged per l-node
    #     UPSTREAM — Old Persian and Elamite enter as data, not config. ario
    #     labels lines by VERSION ("Persian 1" → Persian.1).
    #   * epsd2 subprojects unpack NESTED (epsd2/literary/…), and admin/ur3
    #     is DOUBLY nested (epsd2/admin/ur3/… — the real zip root, verified
    #     by ranged read 2026-07-19), which project_dir must resolve.
    #   * the license gate reads CC0 from every one of the five trees.
    EXPANSION = Nabu::TestSupport.fixtures("oracc_p31_0")

    EXPANSION_URNS = %w[
      urn:nabu:oracc:ario:Q007149
      urn:nabu:oracc:ario:Q007203
      urn:nabu:oracc:ario:Q007267
      urn:nabu:oracc:epsd2-admin-ur3:P119709
      urn:nabu:oracc:epsd2-admin-ur3:P133815
      urn:nabu:oracc:epsd2-earlylit:P010246
      urn:nabu:oracc:epsd2-earlylit:P323472
      urn:nabu:oracc:epsd2-literary:P411270
      urn:nabu:oracc:epsd2-literary:Q000553
      urn:nabu:oracc:epsd2-royal:Q001016
    ].freeze

    def test_projects_includes_the_p31_expansion_rows
      %w[ario epsd2/literary epsd2/royal epsd2/earlylit epsd2/admin/ur3].each do |project|
        assert_includes Nabu::Adapters::Oracc::PROJECTS, project
      end
    end

    def test_discover_finds_the_expansion_projects_including_the_doubly_nested_root
      ids = Nabu::Adapters::Oracc.new.discover(EXPANSION).map(&:id)
      assert_equal EXPANSION_URNS, ids
    end

    def test_discover_resolves_expansion_titles_from_the_catalogue
      refs = Nabu::Adapters::Oracc.new.discover(EXPANSION).to_h { |ref| [ref.id, ref] }
      assert_equal "Darius I  16", refs["urn:nabu:oracc:ario:Q007149"].metadata["title"]
      assert_equal "Ur-Nanše 01", refs["urn:nabu:oracc:epsd2-royal:Q001016"].metadata["title"]
      assert_equal "TÉL 297 = L ---", refs["urn:nabu:oracc:epsd2-admin-ur3:P133815"].metadata["title"]
    end

    def test_parse_derives_peo_and_elx_from_the_ario_data
      adapter = Nabu::Adapters::Oracc.new
      refs = adapter.discover(EXPANSION).to_h { |ref| [ref.id, ref] }

      # DPd (Darius I 16): pure Old Persian, version-named line labels.
      peo = adapter.parse(refs["urn:nabu:oracc:ario:Q007149"])
      assert_equal "peo", peo.language
      assert_equal "urn:nabu:oracc:ario:Q007149:Persian.1", peo.first.urn
      assert_equal "d-a-r-y-v-u-š", peo.first.text

      # A2Sa (Artaxerxes II 02): pure Elamite — elx tagged upstream, and
      # honestly UNLEMMATIZED (ario ships no gloss-elx; tokens carry lang
      # but no cf), so elx enters the library without lemma rows.
      elx = adapter.parse(refs["urn:nabu:oracc:ario:Q007267"])
      assert_equal "elx", elx.language
      assert_equal "{DIŠ}da-ri-ia-ma-u-iš x", elx.first.text
      assert_empty(elx.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lemma"] } })

      # DPa (Darius I 69): the royal trilingual — one text, three versions;
      # every token keeps its honest per-word tag, the majority base subtag
      # (akk, 4 tokens vs 3 peo / 3 elx) is the per-text primary.
      tri = adapter.parse(refs["urn:nabu:oracc:ario:Q007203"])
      assert_equal "akk", tri.language
      token_langs = tri.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lang"] } }.uniq.sort
      assert_equal %w[akk elx peo], token_langs
    end

    def test_parse_reads_the_epsd2_corpora_as_sumerian
      adapter = Nabu::Adapters::Oracc.new
      refs = adapter.discover(EXPANSION).to_h { |ref| [ref.id, ref] }

      royal = adapter.parse(refs["urn:nabu:oracc:epsd2-royal:Q001016"])
      assert_equal "sux", royal.language
      assert_equal "ur-{d}nanše", royal.first.text

      literary = adapter.parse(refs["urn:nabu:oracc:epsd2-literary:Q000553"])
      assert_equal "sux", literary.language
      assert_equal 8, literary.size

      admin = adapter.parse(refs["urn:nabu:oracc:epsd2-admin-ur3:P133815"])
      assert_equal "sux", admin.language
      assert_equal "urn:nabu:oracc:epsd2-admin-ur3:P133815:o.1", admin.first.urn
      assert_equal "4(u) gur ša₃-gal uz", admin.first.text
    end

    def test_parse_skips_the_expansion_catalog_only_skeletons_by_rule
      adapter = Nabu::Adapters::Oracc.new
      refs = adapter.discover(EXPANSION).to_h { |ref| [ref.id, ref] }
      # P119709 (admin/ur3) is an EMPTY-cdl skeleton, P010246 (earlylit) an
      # object/surface skeleton with no transcribed lines — both upstream
      # catalog-only norms, skipped by rule, never quarantined.
      %w[urn:nabu:oracc:epsd2-admin-ur3:P119709 urn:nabu:oracc:epsd2-earlylit:P010246].each do |urn|
        error = assert_raises(Nabu::DocumentSkipped) { adapter.parse(refs[urn]) }
        assert_equal "catalog-only (no content)", error.reason
      end
    end

    def test_expansion_fixture_load_produces_peo_lemma_rows
      catalog = store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(
        slug: "oracc", name: "ORACC", adapter_class: "Nabu::Adapters::Oracc", license_class: "open"
      )
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(Nabu::Adapters::Oracc.new, workdir: EXPANSION, full: true)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)

      lemmas = LemmaUrnView.of(fulltext, catalog)
      # Old Persian citation forms flow through the unchanged cf plumbing:
      # xšāyaθiya- "king" (DPd Persian 2, surface XŠ — the logogram).
      assert_operator lemmas.where(language: "peo").count, :>, 0
      row = lemmas.where(language: "peo", lemma_raw: "xšāyaθiya-").first
      refute_nil row, "expected a passage_lemmas row for the peo lemma xšāyaθiya-"
      assert_equal "urn:nabu:oracc:ario:Q007149:Persian.2", row[:urn]
      assert_includes row[:surface_forms], "XŠ"
      # The trilingual indexes under its PRIMARY language (the standing
      # per-passage rule — Sumerian year-names inside Akkadian rimanum
      # texts ride under akk the same way): adam "I" (DPa Persian 1) lands
      # as an akk row, its per-word peo tag intact in the annotations.
      adam = lemmas.where(lemma_raw: "adam").first
      refute_nil adam, "expected a passage_lemmas row for the lemma adam"
      assert_equal %w[akk urn:nabu:oracc:ario:Q007203:Persian.1], [adam[:language], adam[:urn]]
      # Elamite is honestly lemma-less (no gloss-elx upstream)…
      assert_equal 0, lemmas.where(language: "elx").count
      # …while the epsd2 corpora contribute Sumerian rows (šaggal "fodder",
      # P133815 o 1 — the Ur III administrative mass is gold-lemmatized).
      assert_operator lemmas.where(language: "sux").count, :>, 0
      sux_row = lemmas.where(language: "sux", lemma_raw: "šaggal").first
      refute_nil sux_row, "expected a passage_lemmas row for the sux lemma šaggal"
      assert_equal "urn:nabu:oracc:epsd2-admin-ur3:P133815:o.1", sux_row[:urn]
    ensure
      fulltext&.disconnect
    end

    # -- P46-3: the CC0 extension pack (ecut, amarna, ATAE, TCMA, …) -----------
    #
    # 64 new PROJECTS rows ride the existing machinery against their own
    # fixture tree (the oracc_p14_9/p31_0 own-tree precedent). What the tree
    # pins:
    #   * ecut (electronic Corpus of Urartian Texts): URARTIAN (`xur`) enters
    #     the library as data — l-nodes tagged xur upstream (with the script
    #     variants xur-946/xur-944 whose BASE subtag folds to xur under the
    #     standing primary-language rule), gold-lemmatized (gloss-xur).
    #   * aemw/amarna (the Amarna letters): peripheral Middle Babylonian
    #     tagged `akk-x-mbperi` upstream → base akk, the standing fold.
    #   * both trees use the REAL zip roots: ecut top-level, aemw/amarna
    #     nested one deep (aemw-amarna/amarna/…, the saao-saa01 shape).
    EXTENSION46 = Nabu::TestSupport.fixtures("oracc_p46_3")

    def test_projects_includes_the_p46_extension_rows
      %w[
        ecut aemw/amarna aemw/alalakh/idrimi atae/assurmisc atae/durkatlimmu
        atae/wvdog152 tcma/assur tcma/tsh1 tcma/ugarit hbtin cams/gkab dccmt
        cmawro/cmawr1 cmawro/maqlu ccpo obmc obta akklove suhu
      ].each do |project|
        assert_includes Nabu::Adapters::Oracc::PROJECTS, project
      end
      assert_equal 102, (Nabu::Adapters::Oracc::PROJECTS - WAVE_2026_12_PROJECTS - ASSYRIA_2026_12_PROJECTS -
                         BABYLONIA_2026_12_PROJECTS - EPSD2_2026_12_PROJECTS - RESIDUE_2026_12_PROJECTS).size,
                   "P46-3 extends the 38 P31-0 projects by the 64-row CC0 pack"
      # Pinned EXCLUSIONS (evidence 2026-07-26, LMU mirror): tcma/bderi is a
      # broken upstream build (HTTP 500, its 1 text unfetchable — the ctij
      # shape); the atae/tcma/cmawro PARENTS are proxy portals owning no
      # corpusjson (riao precedent) and are not registered.
      %w[tcma/bderi atae tcma cmawro ctij oimea].each do |excluded|
        refute_includes Nabu::Adapters::Oracc::PROJECTS, excluded
      end
    end

    def test_discover_finds_ecut_and_amarna_under_their_real_roots
      ids = Nabu::Adapters::Oracc.new.discover(EXTENSION46).map(&:id)
      assert_equal %w[
        urn:nabu:oracc:aemw-amarna:P271176
        urn:nabu:oracc:ecut:Q006944
        urn:nabu:oracc:ecut:Q007897
      ], ids
    end

    def test_discover_resolves_extension_titles_from_the_catalogue
      refs = Nabu::Adapters::Oracc.new.discover(EXTENSION46).to_h { |ref| [ref.id, ref] }
      assert_equal "eCUT A 05-046", refs["urn:nabu:oracc:ecut:Q006944"].metadata["title"]
      assert_equal "EA 172", refs["urn:nabu:oracc:aemw-amarna:P271176"].metadata["title"]
    end

    def test_parse_derives_urartian_from_the_ecut_data
      adapter = Nabu::Adapters::Oracc.new
      refs = adapter.discover(EXTENSION46).to_h { |ref| [ref.id, ref] }

      # eCUT A 05-046 (Minua gate inscription): pure Urartian, lemmatized.
      rich = adapter.parse(refs["urn:nabu:oracc:ecut:Q006944"])
      assert_equal "xur", rich.language
      assert_equal "urn:nabu:oracc:ecut:Q006944:1", rich.first.urn
      assert_equal "{d}hal-di-ni-ni uš-ma-a-ši-ni", rich.first.text
      token_langs = rich.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lang"] } }.uniq.sort
      assert_equal %w[xur xur-946], token_langs,
                   "the xur-946 script variant stays on the token; the base subtag decides the primary"
      lemmas = rich.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lemma"] } }
      assert_includes lemmas, "Haldi", "ecut is gold-lemmatized (gloss-xur)"

      # eCUT B 18-02: the minimal single-line case.
      minimal = adapter.parse(refs["urn:nabu:oracc:ecut:Q007897"])
      assert_equal "xur", minimal.language
      assert_equal 1, minimal.size

      # URN stability across two parses (the conformance identity, pinned
      # here for the new language too).
      assert_equal rich.map(&:urn), adapter.parse(refs["urn:nabu:oracc:ecut:Q006944"]).map(&:urn)
    end

    def test_parse_reads_the_amarna_letters_as_peripheral_akkadian
      adapter = Nabu::Adapters::Oracc.new
      ref = adapter.discover(EXTENSION46).find { |r| r.id == "urn:nabu:oracc:aemw-amarna:P271176" }
      document = adapter.parse(ref)
      assert_equal "akk", document.language, "akk-x-mbperi folds to its base subtag"
      assert_equal 5, document.size
      assert_equal "urn:nabu:oracc:aemw-amarna:P271176:o.001'", document.first.urn
      token_langs = document.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lang"] } }.uniq
      assert_equal %w[akk-x-mbperi], token_langs
    end

    def test_extension_fixture_load_produces_xur_lemma_rows
      catalog = store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(
        slug: "oracc", name: "ORACC", adapter_class: "Nabu::Adapters::Oracc", license_class: "open"
      )
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(Nabu::Adapters::Oracc.new, workdir: EXTENSION46, full: true)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)

      lemmas = LemmaUrnView.of(fulltext, catalog)
      assert_operator lemmas.where(language: "xur").count, :>, 0,
                      "Urartian citation forms flow through the unchanged cf plumbing"
      row = lemmas.where(language: "xur", lemma_raw: "Haldi").first
      refute_nil row, "expected a passage_lemmas row for the xur lemma Haldi"
      assert_equal "urn:nabu:oracc:ecut:Q006944:1", row[:urn]
    ensure
      fulltext&.disconnect
    end

    # -- P46-3: the LMU-mirror failover through a real fetch -------------------

    def test_fetch_fails_over_to_the_lmu_mirror_when_the_primary_is_down
      Dir.mktmpdir do |root|
        # Everything served by the MIRROR; the primary answers 500 for the
        # FIRST project only — every other primary URL is deliberately
        # unstubbed, so WebMock fails the test unless the shared failover
        # memo routes the rest of the run (zips AND the translation crawl)
        # straight to the mirror.
        stub_project_zips(root, zip_base: Nabu::Adapters::Oracc::MIRROR_ZIP_BASE_URL,
                                fragment_base: Nabu::Adapters::Oracc::MIRROR_BASE_URL)
        stub_request(:get, RIMANUM_URL).to_return(status: 500)
        workdir = File.join(root, "work")

        report = conformance_adapter.fetch(workdir)

        assert File.file?(File.join(workdir, "rimanum", "corpusjson", "P405432.json"))
        assert File.file?(File.join(workdir, "html-en", "saao-saa01", "P224395.html")),
               "the translation crawl rides the same failover"
        assert_equal Nabu::Adapters::Oracc::PROJECTS.map { |project|
          "#{Nabu::Adapters::Oracc::ZIP_BASE_URL}/#{project.tr('/', '-')}.zip"
        }, report.repos.keys, "pins stay keyed to the PRIMARY urls — the mirror is a stand-in"
      end
    end

    # -- the 2026-12 CC0 wave (diaries, medicine, the ED lexical texts, …) ----
    #
    # Ten text-owning projects ride the existing machinery against their own
    # fixture tree (the own-tree precedent). What the tree pins:
    #   * adsd/adart1 — the Astronomical Diaries: X-numbered texts, Late
    #     Babylonian Akkadian, catalogue genre "Astronomical Diary".
    #   * asbp/ninmed — the Nineveh Medical Encyclopaedia: its catalogue
    #     carries NO genre field, so the project's declared genre stands in;
    #     a 0-byte catalog-only skeleton skips by rule.
    #   * edlex + dcclt — the Early Dynastic lexical texts: edlex repeats
    #     846 texts dcclt already carries (838 with the identical
    #     transliteration), so edlex DEFERS to dcclt for a text dcclt holds;
    #     a text dcclt only catalogues (0 bytes there) stays edlex's.
    WAVE_2026_12 = Nabu::TestSupport.fixtures("oracc_cc0_2026_12")
    WAVE_2026_12_PROJECTS = %w[
      rinap/rinap2 rinap/rinap5 adsd/adart1 adsd/adart3 asbp/ninmed
      obel edlex btto urap cams/ludlul
    ].freeze

    def test_projects_includes_the_2026_12_cc0_wave_rows
      WAVE_2026_12_PROJECTS.each { |project| assert_includes Nabu::Adapters::Oracc::PROJECTS, project }
      assert_equal 112, (Nabu::Adapters::Oracc::PROJECTS - ASSYRIA_2026_12_PROJECTS - BABYLONIA_2026_12_PROJECTS -
                          EPSD2_2026_12_PROJECTS - RESIDUE_2026_12_PROJECTS).size,
                   "the 102 projects grow by the ten text-owning projects of the wave"
      # Pinned EXCLUSIONS (evidence 2026-12-20, each zip read): five proxy
      # portals owning no corpusjson — their texts are held saao/atae/rinap
      # texts or live in subprojects registered on their own — and amgg, a
      # portal of modern articles with no texts at all.
      %w[saao/knpp saao/aebp atae/nineveh atae/kalhu tsae amgg oimea].each do |excluded|
        refute_includes Nabu::Adapters::Oracc::PROJECTS, excluded
      end
    end

    def test_deferrals_and_declared_genres_name_registered_projects
      oracc = Nabu::Adapters::Oracc
      (oracc::DEFERS_TO.keys + oracc::DEFERS_TO.values.flatten + oracc::PROJECT_GENRES.keys).each do |project|
        assert_includes oracc::PROJECTS, project, "an unregistered project would defer or declare silently"
      end
    end

    def test_discover_finds_the_wave_texts_under_their_real_roots
      ids = Nabu::Adapters::Oracc.new.discover(WAVE_2026_12).map(&:id)
      assert_equal %w[
        urn:nabu:oracc:adsd-adart1:X102862
        urn:nabu:oracc:asbp-ninmed:P403381
        urn:nabu:oracc:dcclt:P003756
        urn:nabu:oracc:edlex:P225908
      ], ids
    end

    def test_edlex_defers_a_text_dcclt_already_carries
      adapter = Nabu::Adapters::Oracc.new
      ids = adapter.discover(WAVE_2026_12).map(&:id)
      refute_includes ids, "urn:nabu:oracc:edlex:P003756",
                      "the same transliteration dcclt carries is not a second document"
      assert_includes ids, "urn:nabu:oracc:dcclt:P003756", "the incumbent keeps its frozen urn"
      assert_includes ids, "urn:nabu:oracc:edlex:P225908",
                      "a text dcclt only catalogues (0 bytes there) is edlex's to give"
      # 2 catalog-only skeletons (ninmed P395407, dcclt P225908) + 1 deferral.
      assert_equal 3, adapter.discovery_skips(WAVE_2026_12).skipped_by_rule,
                   "a deferred text is counted by rule, never dropped silently"
    end

    def test_edlex_keeps_its_text_when_the_incumbent_tree_is_absent
      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(WAVE_2026_12, "edlex"), File.join(root, "edlex"))
        ids = Nabu::Adapters::Oracc.new.discover(root).map(&:id)
        assert_includes ids, "urn:nabu:oracc:edlex:P003756",
                        "deferral needs an incumbent that actually carries the text"
      end
    end

    def test_a_deferred_texts_translation_is_skipped_by_rule
      Dir.mktmpdir do |root|
        %w[edlex dcclt].each { |slug| FileUtils.cp_r(File.join(WAVE_2026_12, slug), File.join(root, slug)) }
        fragments = File.join(root, "html-en", "edlex")
        FileUtils.mkdir_p(fragments)
        FileUtils.cp(File.join(FIXTURES, "html-en", "rimanum", "P405432.html"),
                     File.join(fragments, "P003756.html"))
        adapter = conformance_adapter
        refute_includes adapter.discover(root).map(&:id), "urn:nabu:oracc:edlex:P003756-en"
        # dcclt P225908 skeleton + the deferred tablet + its deferred fragment.
        assert_equal 3, adapter.discovery_skips(root).skipped_by_rule
      end
    end

    def test_parse_reads_an_astronomical_diary
      adapter = Nabu::Adapters::Oracc.new
      ref = adapter.discover(WAVE_2026_12).find { |r| r.id == "urn:nabu:oracc:adsd-adart1:X102862" }
      assert_equal "AD -286B", ref.metadata["title"]
      assert_equal({ "period" => { "value" => "Hellenistic" }, "genre" => { "value" => "Astronomical Diary" } },
                   ref.metadata["facets"])
      document = adapter.parse(ref)
      assert_equal "akk", document.language
      assert_equal 8, document.size
      assert_equal "ina a-mat {d}EN u {d}GAŠAN-ia₂ liš-lim", document.to_a[1].text
      lemmas = document.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lemma"] } }
      assert_includes lemmas, "Bēl"
    end

    def test_ninmed_takes_the_projects_declared_genre
      adapter = Nabu::Adapters::Oracc.new
      ref = adapter.discover(WAVE_2026_12).find { |r| r.id == "urn:nabu:oracc:asbp-ninmed:P403381" }
      assert_equal "Medical", ref.metadata.dig("facets", "genre", "value"),
                   "the catalogue carries no genre; the encyclopaedia's own subject stands in"
      assert_equal "Neo-Assyrian", ref.metadata.dig("facets", "period", "value")
      document = adapter.parse(ref)
      assert_equal "akk", document.language, "akk-x-stdbab folds to its base subtag"
      assert_equal "x te-ṭer₅-ri LAL", document.first.text
    end

    def test_a_catalogue_genre_wins_over_the_declared_project_genre
      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(WAVE_2026_12, "asbp-ninmed"), File.join(root, "asbp-ninmed"))
        path = File.join(root, "asbp-ninmed", "ninmed", "catalogue.json")
        catalogue = JSON.parse(File.read(path))
        catalogue["members"]["P403381"]["genre"] = "Prayer/Incantation"
        File.write(path, JSON.generate(catalogue))
        ref = Nabu::Adapters::Oracc.new.discover(root).first
        assert_equal "Prayer/Incantation", ref.metadata.dig("facets", "genre", "value")
      end
    end

    # -- the Assyrian royal inscriptions and a Kalhu archive ------------------
    #
    # The text owners behind the tsae and atae/kalhu portals: the Royal
    # Inscriptions of Assyria online (riao/ria1–ria5), Sennacherib and
    # Esarhaddon (rinap/rinap3, rinap/rinap4) and Edubba 10, the archives
    # of the North-West Palace's domestic wing at Kalhu (atae/edubba10).
    # Every layout is one the held projects already have (a nested
    # subproject root); the tree pins the one new case: a subproject
    # deferring to another subproject. ND 487 is published twice, as
    # CTN 2 248 (atae/ctn2, held) and as Edubba 10 15, and the two
    # editions are the same transliteration word for word.
    ASSYRIA_2026_12 = Nabu::TestSupport.fixtures("oracc_assyria_2026_12")
    ASSYRIA_2026_12_PROJECTS = %w[
      riao/ria1 riao/ria2 riao/ria3 riao/ria4 riao/ria5
      rinap/rinap3 rinap/rinap4 atae/edubba10
    ].freeze

    def test_projects_includes_the_assyrian_royal_inscriptions_and_edubba10
      ASSYRIA_2026_12_PROJECTS.each { |project| assert_includes Nabu::Adapters::Oracc::PROJECTS, project }
      assert_equal 120, (Nabu::Adapters::Oracc::PROJECTS - BABYLONIA_2026_12_PROJECTS - EPSD2_2026_12_PROJECTS -
                         RESIDUE_2026_12_PROJECTS).size,
                   "the 112 projects grow by the eight text owners behind the tsae and atae/kalhu portals"
      assert_includes Nabu::Adapters::Oracc::PROJECTS, "riao", "the held riao portal stays registered"
    end

    def test_edubba10_defers_the_tablet_ctn2_already_carries
      adapter = Nabu::Adapters::Oracc.new
      assert_equal %w[urn:nabu:oracc:atae-ctn2:P471642], adapter.discover(ASSYRIA_2026_12).map(&:id),
                   "the same transliteration under a second publication is not a second document"
      assert_equal 1, adapter.discovery_skips(ASSYRIA_2026_12).skipped_by_rule,
                   "the deferred tablet is counted by rule"
    end

    def test_edubba10_keeps_its_tablet_when_ctn2_is_absent
      Dir.mktmpdir do |root|
        FileUtils.cp_r(File.join(ASSYRIA_2026_12, "atae-edubba10"), File.join(root, "atae-edubba10"))
        adapter = Nabu::Adapters::Oracc.new
        ref = adapter.discover(root).first
        assert_equal "urn:nabu:oracc:atae-edubba10:P471642", ref.id
        assert_equal "Edubba 10 15", ref.metadata["title"]
        assert_equal({ "period" => { "value" => "Neo-Assyrian" }, "genre" => { "value" => "Legal Transaction" } },
                     ref.metadata["facets"])
        document = adapter.parse(ref)
        assert_equal "akk", document.language
        assert_includes document.map(&:text).join(" "), "{1}DINGIR-mu-šab-ši"
      end
    end

    # -- the Babylonian archives, the astronomical diaries and Emesal liturgy ---
    #
    # Eight more text-owning projects: BALT, the rest of the Astronomical
    # Diaries (adart2, adart5, adart6), the Sumerian disputations (dsst),
    # the first-millennium Emesal liturgies (eisl), and the Babylon-city and
    # Borsippa archives. Every layout is one the held projects already have
    # (a top-level project, a subproject nested one deep, no-content
    # skeletons, distinct editions of shared text ids), so no new tree is
    # pinned; none defers.
    BABYLONIA_2026_12_PROJECTS = %w[
      balt adsd/adart2 adsd/adart5 adsd/adart6 dsst eisl babcity borsippa
    ].freeze

    def test_projects_includes_the_babylonian_archives_diaries_and_liturgies
      BABYLONIA_2026_12_PROJECTS.each { |project| assert_includes Nabu::Adapters::Oracc::PROJECTS, project }
      assert_equal 128, (Nabu::Adapters::Oracc::PROJECTS - EPSD2_2026_12_PROJECTS - RESIDUE_2026_12_PROJECTS).size,
                   "the 120 projects grow by eight text owners of Babylonian archives, astronomy and liturgy"
      assert_equal Nabu::Adapters::Oracc::PROJECTS.uniq, Nabu::Adapters::Oracc::PROJECTS
      BABYLONIA_2026_12_PROJECTS.each { |project| refute Nabu::Adapters::Oracc::DEFERS_TO.key?(project) }
      # Pinned EXCLUSIONS (evidence 2026-12-23, each zip read): contrib/amarna
      # repeats the held amarna letters; armep, btmao, atmbp, atae/assur and
      # cams/tlab are catalogues owning few or no text files.
      %w[contrib/amarna armep btmao atmbp atae/assur cams/tlab].each do |excluded|
        refute_includes Nabu::Adapters::Oracc::PROJECTS, excluded
      end
    end

    # -- the third-millennium ePSD2 corpora and the Emesal glossary ---------
    #
    # Six administrative and practical corpora of the electronic
    # Pennsylvania Sumerian Dictionary (Early Dynastic I-II, IIIa, IIIb,
    # Old Akkadian, Lagash II, praxis) and its Emesal glossary project.
    # The tree pins the two new cases: an ePSD2 corpus deferring to a held
    # ePSD2 corpus for the one tablet both carry word for word, and a
    # glossary-carrying proxy portal that owns no text.
    EPSD2_2026_12 = Nabu::TestSupport.fixtures("oracc_epsd2_2026_12")
    EPSD2_2026_12_PROJECTS = %w[
      epsd2/admin/ed12 epsd2/admin/ed3a epsd2/admin/ed3b epsd2/admin/oakk
      epsd2/admin/lagash2 epsd2/praxis epsd2/emesal
    ].freeze

    def test_projects_includes_the_third_millennium_epsd2_corpora_and_emesal
      EPSD2_2026_12_PROJECTS.each { |project| assert_includes Nabu::Adapters::Oracc::PROJECTS, project }
      assert_equal 135, (Nabu::Adapters::Oracc::PROJECTS - RESIDUE_2026_12_PROJECTS).size,
                   "the 128 projects grow by six ePSD2 corpora and the Emesal glossary"
      assert_equal Nabu::Adapters::Oracc::PROJECTS.uniq, Nabu::Adapters::Oracc::PROJECTS
      assert_equal %w[epsd2/admin/ur3], Nabu::Adapters::Oracc::DEFERS_TO["epsd2/admin/lagash2"]
      assert_equal %w[epsd2/earlylit], Nabu::Adapters::Oracc::DEFERS_TO["epsd2/admin/oakk"]
      # Pinned EXCLUSIONS (2026-12-24): the ePSD2 Ebla and Ur III umbrella
      # zips answer a server error; epsd2/admin is the 300 MB umbrella over
      # the held admin/ur3 and the corpora registered here.
      %w[epsd2/admin/ebla epsd2/admin].each { |excluded| refute_includes Nabu::Adapters::Oracc::PROJECTS, excluded }
    end

    def test_epsd2_corpora_defer_the_tablets_the_held_epsd2_corpora_carry
      adapter = Nabu::Adapters::Oracc.new
      assert_equal %w[
        urn:nabu:oracc:epsd2-admin-oakk:P214726
        urn:nabu:oracc:epsd2-admin-ur3:P379646
        urn:nabu:oracc:epsd2-earlylit:P342652
      ], adapter.discover(EPSD2_2026_12).map(&:id),
                   "the same transliteration in a second ePSD2 corpus is not a second document"
      skips = adapter.discovery_skips(EPSD2_2026_12)
      assert_equal 3, skips.skipped_by_rule, "two deferred tablets and the text-less Emesal portal"
      assert_equal 0, skips.unrecognized, "a proxy portal owning no corpusjson is no layout error"
    end

    def test_parse_reads_an_old_akkadian_administrative_tablet_as_lemmatized_sumerian
      adapter = Nabu::Adapters::Oracc.new
      ref = adapter.discover(EPSD2_2026_12).find { |r| r.id.end_with?("oakk:P214726") }
      assert_equal "L. 07454", ref.metadata["title"]
      assert_equal({ "period" => { "value" => "Old Akkadian" }, "genre" => { "value" => "Administrative" } },
                   ref.metadata["facets"])
      document = adapter.parse(ref)
      assert_equal "sux", document.language
      lemmas = document.flat_map { |p| p.annotations["tokens"].filter_map { |t| t["lemma"] } }
      assert_includes lemmas, "niŋkas"
    end

    def test_the_emesal_portal_carries_the_epsd2_emesal_glossary
      refs = Nabu::Adapters::OraccGlossaryLane.new.discover(EPSD2_2026_12).map(&:id)
      assert_includes refs, "oracc-gloss:epsd2-emesal:sux-x-emesal"
      lane = Nabu::Adapters::OraccGlossaryLane.new
      ref = lane.discover(EPSD2_2026_12).find { |r| r.id == "oracc-gloss:epsd2-emesal:sux-x-emesal" }
      dictionary = lane.parse(ref)
      assert_equal "sux-x-emesal", dictionary.language
      assert_equal 5, dictionary.entries.size
    end

    # -- the small text residue ---------------------------------------------
    #
    # Nine small CC0 projects owning texts the library does not hold: the
    # Kassite Sumerian texts (ckst), the Ashurbanipal library colophons
    # (asbp/rlasb), the glass technological texts (glass), the Standard
    # Babylonian Etana (cams/etana), the Akkadian Prayer Miscellany
    # (caspo/akkpm), the Old Babylonian Sumerian literary texts of Iraq 85
    # (iraq/iraq85), the extispicy texts of cams/barutu, the Seleucid
    # building inscriptions (cams/selbi) and one royal epic (nere). Every
    # layout is one the held projects already have (top-level, nested one
    # deep under a portal), so no new tree is pinned. ckst repeats one obel
    # tablet word for word and defers it, the edubba10 case.
    RESIDUE_2026_12_PROJECTS = %w[
      ckst asbp/rlasb glass cams/etana caspo/akkpm iraq/iraq85 cams/barutu cams/selbi nere
    ].freeze

    def test_projects_includes_the_small_text_residue
      oracc = Nabu::Adapters::Oracc
      RESIDUE_2026_12_PROJECTS.each { |project| assert_includes oracc::PROJECTS, project }
      assert_equal 144, oracc::PROJECTS.size, "the 135 projects grow by nine small text owners"
      assert_equal oracc::PROJECTS.uniq, oracc::PROJECTS
      assert_equal %w[obel], oracc::DEFERS_TO["ckst"], "ckst's P274257 is obel's transliteration word for word"
      (RESIDUE_2026_12_PROJECTS - %w[ckst]).each { |project| refute oracc::DEFERS_TO.key?(project) }
      # Pinned EXCLUSIONS (2026-12-26): these still answer a server error.
      %w[cams/anzu cams/ntlab ctij issl lacost neo nimrud/texts].each do |excluded|
        refute_includes oracc::PROJECTS, excluded
      end
    end

    # An X-number is project-local: ckst's X000108 and X000109 are Kassite
    # royal inscriptions, obel's are Emesal laments. Only a P- or Q-number
    # names the same text across projects, so only those defer.
    def test_a_project_local_x_number_never_defers
      Dir.mktmpdir do |root|
        %w[atae-edubba10/edubba10 atae-ctn2/ctn2].each do |tree|
          FileUtils.mkdir_p(File.join(root, File.dirname(tree)))
          FileUtils.cp_r(File.join(ASSYRIA_2026_12, tree), File.join(root, tree))
          corpus = File.join(root, tree, "corpusjson")
          FileUtils.mv(File.join(corpus, "P471642.json"), File.join(corpus, "X471642.json"))
        end
        adapter = Nabu::Adapters::Oracc.new
        ids = adapter.discover(root).map(&:id)
        assert_includes ids, "urn:nabu:oracc:atae-edubba10:X471642",
                        "the same X-number in the incumbent names another text"
        assert_equal 0, adapter.discovery_skips(root).skipped_by_rule
      end
    end

    def test_the_genre_less_residue_projects_declare_their_genre
      genres = Nabu::Adapters::Oracc::PROJECT_GENRES
      assert_equal "Colophon", genres["asbp/rlasb"]
      assert_equal "Prayer", genres["caspo/akkpm"]
      assert_equal "Extispicy Omen", genres["cams/barutu"]
    end

    # -- license (read per project, never hardcoded) --------------------------

    def test_discover_accepts_the_machine_read_cc0_license
      refute_empty conformance_adapter.discover(FIXTURES).to_a
    end

    def test_discover_stops_on_a_license_that_does_not_map_to_the_declared_class
      with_doctored_license("released under the CC BY-SA 3.0 license") do |workdir|
        error = assert_raises(Nabu::FetchError) { conformance_adapter.discover(workdir).to_a }
        assert_match(/license/i, error.message)
        assert_match(/attribution/, error.message,
                     "the mapped class must be named so the mismatch is actionable")
      end
    end

    def test_discover_stops_on_an_unknown_license
      with_doctored_license("some novel license nobody vetted") do |workdir|
        error = assert_raises(Nabu::FetchError) { conformance_adapter.discover(workdir).to_a }
        assert_match(/unrecognized license/i, error.message)
      end
    end

    # -- parse ----------------------------------------------------------------

    def test_parse_delegates_to_the_oracc_json_parser_with_title
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id.end_with?("P405432") }
      document = adapter.parse(ref)
      assert_equal "UF 10, 152 26", document.title
      assert_equal "akk", document.language
      assert_equal "2(BARIG) ZI₃ US₂ a-na GEŠBUN", document.first.text
    end

    def test_parse_routes_translation_refs_to_the_translation_parser
      adapter = conformance_adapter
      ref = adapter.discover(FIXTURES).find { |r| r.id.end_with?("P224395-en") }
      document = adapter.parse(ref)
      assert_equal "eng", document.language
      assert_equal "attribution", document.license_override,
                   "the prose is CC BY-SA project content, not the JSON build's CC0"
      assert_equal "SAA 01 175 (English translation)", document.title
      assert_equal "urn:nabu:oracc:saao-saa01:P224395-en:o.1", document.first.urn
      assert_includes document.first.text, "To the king, my lord"
    end

    def test_loaded_translation_documents_carry_the_attribution_override
      catalog = store_test_db
      source = Nabu::Store::Source.create(
        slug: "oracc", name: "ORACC", adapter_class: "Nabu::Adapters::Oracc", license_class: "open"
      )
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      translation = catalog[:documents].where(urn: "urn:nabu:oracc:saao-saa01:P224395-en").first
      assert_equal "attribution", translation.fetch(:license_override)
      tablet = catalog[:documents].where(urn: "urn:nabu:oracc:saao-saa01:P224395").first
      assert_nil tablet.fetch(:license_override), "tablets inherit the source's open class"
    end

    # -- lemma plumbing (cf → passage_lemmas via the shared Indexer) ----------

    def test_fixture_load_produces_lemma_rows_for_citation_forms
      catalog = store_test_db
      fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
      source = Nabu::Store::Source.create(
        slug: "oracc", name: "ORACC", adapter_class: "Nabu::Adapters::Oracc", license_class: "open"
      )
      Nabu::Store::Loader.new(db: catalog, source: source)
                         .load_from(conformance_adapter, workdir: FIXTURES, full: true)
      Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)

      lemmas = LemmaUrnView.of(fulltext, catalog)
      assert_operator lemmas.where(language: "akk").count, :>, 0
      assert_operator lemmas.where(language: "sux").count, :>, 0

      # qēmu "flour" (P405432 o 1) folds diacritic-insensitively; the pristine
      # surface form rides along for readable hits.
      row = lemmas.where(lemma_folded: Nabu::Normalize.search_form("qēmu", language: "akk")).first
      refute_nil row, "expected a passage_lemmas row for cf qēmu"
      assert_equal "qēmu", row[:lemma_raw]
      assert_equal "urn:nabu:oracc:rimanum:P405432:o.1", row[:urn]
      assert_includes row[:surface_forms], "ZI₃"

      # end to end: lemma search finds the Akkadian citation form
      hits = Nabu::Query::LemmaSearch.new(catalog: catalog, fulltext: fulltext).run("qemu")
      assert_equal ["urn:nabu:oracc:rimanum:P405432:o.1"], hits.map(&:urn)
    ensure
      fulltext&.disconnect
    end

    # -- translation-crawl scope (stage 2) -------------------------------------

    def test_translation_crawl_scope_is_the_full_project_list
      # P14-4 stage 2 (owner-approved 2026-07-12, "Full crawl"): the crawl
      # serves EVERY in-scope project — the metadata tr-en gate keeps the
      # zero-English catalog hubs (riao, ribo, dcclt/jena) provably inert,
      # so the full list is exact, and new upstream tr-en is picked up free.
      assert_equal Nabu::Adapters::Oracc::PROJECTS,
                   Nabu::Adapters::Oracc::TRANSLATION_PROJECTS
    end

    # -- fetch (HTTP zip, no network: WebMock-stubbed) ------------------------

    RIMANUM_URL = "https://oracc.museum.upenn.edu/json/rimanum.zip"
    ETCSRI_URL = "https://oracc.museum.upenn.edu/json/etcsri.zip"

    # The three projects with checked-in corpus fixtures (saao/saa01 with its
    # REAL nested zip root — saao-saa01/saa01/corpusjson, the P11-7 shape);
    # the remaining in-scope projects are stubbed with a metadata-only
    # envelope (no cdl fixtures invented, 0 ingestible texts, formats REMOVED
    # so the translation crawl has nothing to request there) so fetch's
    # per-project plumbing is exercised across the full list.
    FIXTURED_PROJECTS = %w[rimanum etcsri saao/saa01].freeze

    # The crawl endpoints for the saao/saa01 fixture (its trimmed metadata
    # formats.tr-en lists exactly these two): P224395 serves the real
    # fragment, P224485 the recorded soft-404 shape (a 200 whose body is a
    # literal "404\n" — how ORACC answers for a missing per-text page).
    SAA_HTML_URL = "https://oracc.museum.upenn.edu/saao/saa01/P224395/html"
    SAA_MISSING_URL = "https://oracc.museum.upenn.edu/saao/saa01/P224485/html"

    # The stage-2 crawl endpoints (P14-4): the two rimanum texts with real
    # checked-in fragments. The staged rimanum metadata is trimmed to exactly
    # these (see stub_project_zips), so the non-saao crawl path is exercised
    # against real fragment payloads.
    RIM_HTML_URLS = %w[
      https://oracc.museum.upenn.edu/rimanum/P405134/html
      https://oracc.museum.upenn.edu/rimanum/P405432/html
    ].freeze

    def test_fetch_downloads_and_unpacks_both_project_zips
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        workdir = File.join(root, "work")

        report = conformance_adapter.fetch(workdir)

        assert File.file?(File.join(workdir, "rimanum", "metadata.json"))
        assert File.file?(File.join(workdir, "rimanum", "corpusjson", "P405432.json"))
        assert File.file?(File.join(workdir, "etcsri", "corpusjson", "Q004151.json"))
        assert File.file?(File.join(workdir, "saao-saa01", "saa01", "corpusjson", "P224395.json")),
               "the subproject zip unpacks with its real nested root"
        assert_match(/\A\h{64}\z/, report.sha, "sha pins the (last) zip's sha256")
        assert_match(/rimanum=\h{12}/, report.notes)
        assert_match(/etcsri=\h{12}/, report.notes)
        assert_match(/1 catalog-only \(empty\)/, report.notes,
                     "the empty-corpusjson count is the honest sync note")
        # Translation crawl (stage 2: full project list): the translated
        # fragments land OUTSIDE the zip-managed trees; the soft-404 text is
        # counted missing, its non-page never written. rimanum (non-saao)
        # proves the stage-2 scope; the formats-less envelope projects and
        # the tr-en-emptied etcsri stay silent (nothing to crawl).
        assert File.file?(File.join(workdir, "html-en", "saao-saa01", "P224395.html"))
        refute File.exist?(File.join(workdir, "html-en", "saao-saa01", "P224485.html"))
        assert_match(/saao-saa01 html-en: 1 fetched, 0 cached, 1 missing/, report.notes)
        assert File.file?(File.join(workdir, "html-en", "rimanum", "P405432.html"))
        assert_match(/rimanum html-en: 2 fetched, 0 cached, 0 missing/, report.notes)
        refute_match(/etcsri html-en/, report.notes, "an empty tr-en list crawls nothing")
        # repos pins every in-scope project by its zip URL, subproject
        # slash-paths hyphen-flattened (saao/saa01 → saao-saa01.zip).
        assert_equal Nabu::Adapters::Oracc::PROJECTS.map { |project|
          "https://oracc.museum.upenn.edu/json/#{project.tr('/', '-')}.zip"
        }, report.repos.keys
      end
    end

    # The English-page crawl ran 71 minutes (5,600 pages) with one line per
    # project at its start and nothing after, so the run's watcher read
    # "no progress" through it. Every text visited now feeds the progress
    # sink (a \r tick — the watcher's heartbeat rides each call), and each
    # project closes with one line: its counts and the pages left in the
    # whole crawl.
    def test_the_crawl_ticks_per_page_and_closes_each_project_with_the_pages_left
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        lines = []
        conformance_adapter.fetch(File.join(root, "work"), progress: ->(line) { lines << line })

        ticks = lines.select { |line| line.start_with?("\r") && !line.end_with?("\n") }
        assert_equal 4, ticks.size, "one tick per text visited (two saa01, two rimanum): #{lines.inspect}"
        assert(ticks.all? { |tick| tick.match?(%r{\A\r\e\[K  \S+ html-en: \d+/\d+ texts \(\d+ left in the crawl\)\z}) },
               ticks.inspect)
        closes = lines.grep(/html-en: \d+ fetched/)
        assert_equal 2, closes.size, closes.inspect
        # PROJECTS order: rimanum is crawled before saao/saa01.
        assert_match(/\A\r\e\[K  rimanum html-en: 2 fetched, 0 cached, 0 missing — 2 texts left in the crawl\n\z/,
                     closes.find { |line| line.include?("rimanum") })
        assert_match(/saao-saa01 html-en: 1 fetched, 0 cached, 1 missing — 0 texts left in the crawl\n\z/,
                     closes.find { |line| line.include?("saao-saa01") })
      end
    end

    def test_fetch_is_a_no_op_on_304_not_modified
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        workdir = File.join(root, "work")
        first = conformance_adapter.fetch(workdir)

        stub_request(:get, RIMANUM_URL)
          .with(headers: { "If-Modified-Since" => LAST_MODIFIED })
          .to_return(status: 304)
        stub_request(:get, ETCSRI_URL)
          .with(headers: { "If-Modified-Since" => LAST_MODIFIED })
          .to_return(status: 304)
        stub_request(:get, "#{Nabu::Adapters::Oracc::ZIP_BASE_URL}/saao-saa01.zip")
          .with(headers: { "If-Modified-Since" => LAST_MODIFIED })
          .to_return(status: 304)

        second = conformance_adapter.fetch(workdir)
        assert_equal first.sha, second.sha, "an unchanged upstream keeps the pinned sha"
        assert File.file?(File.join(workdir, "rimanum", "corpusjson", "P405432.json"))
        # Crawl resumability: an unchanged build re-fetches only what is
        # MISSING locally — the already-crawled fragment is cached (one GET
        # across both fetches), the soft-404 text is honestly retried.
        assert_requested :get, SAA_HTML_URL, times: 1
        assert_requested :get, SAA_MISSING_URL, times: 2
        assert_match(/saao-saa01 html-en: 0 fetched, 1 cached, 1 missing/, second.notes)
        RIM_HTML_URLS.each { |url| assert_requested :get, url, times: 1 }
        assert_match(/rimanum html-en: 0 fetched, 2 cached, 0 missing/, second.notes)
      end
    end

    def test_fetch_recrawls_translations_when_the_project_zip_changed
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        workdir = File.join(root, "work")
        conformance_adapter.fetch(workdir)
        # Same stubs (200 + same Last-Modified replayed): ZipFetch re-downloads
        # (no 304), so the build counts as changed and the crawl refreshes the
        # fragment even though it exists locally.
        conformance_adapter.fetch(workdir)
        assert_requested :get, SAA_HTML_URL, times: 2
      end
    end

    def test_fetch_wraps_a_crawl_http_failure_in_fetch_error
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        # P46-3: a primary fragment failure first fails over to the mirror;
        # only BOTH hosts failing is the honest crawl abort.
        stub_request(:get, SAA_HTML_URL).to_return(status: 500)
        stub_request(:get, "#{Nabu::Adapters::Oracc::MIRROR_BASE_URL}/saao/saa01/P224395/html")
          .to_return(status: 500)
        assert_raises(Nabu::FetchError) { conformance_adapter.fetch(File.join(root, "work")) }
      end
    end

    def test_fetch_attics_files_dropped_from_a_fresh_zip
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        workdir = File.join(root, "work")
        adapter = conformance_adapter
        adapter.fetch(workdir)

        # Upstream drops a NON-ingestible file (metadata stays, catalogue
        # vanishes): no breaker (discover does not ingest catalogues), but the
        # retention contract still attics it.
        stub_project_zips(root, drop: "rimanum/catalogue.json")
        adapter.fetch(workdir)

        attic = File.join(workdir, ".attic", "rimanum", "catalogue.json")
        assert File.file?(attic), "the dropped file must be preserved in the attic"
        refute File.file?(File.join(workdir, "rimanum", "catalogue.json"))
        manifest = JSON.parse(File.read(File.join(workdir, ".attic", "rimanum", ".attic.json")))
        assert_match(/\A\h{64}\z/, manifest.fetch("catalogue.json"))
      end
    end

    # The 2026-10-28 dcclt build shipped held tablets as 0-byte files: the
    # fetch keeps each last good copy in the attic, the notes name the count
    # per project, and discovery reads the kept copy as a retained document
    # — its English sibling with it (the crawled page is still live).
    def test_fetch_keeps_the_last_good_copy_of_a_tablet_emptied_upstream
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        workdir = File.join(root, "work")
        adapter = conformance_adapter
        adapter.fetch(workdir)

        stub_project_zips(root, empty: "rimanum/corpusjson/P405432.json")
        report = adapter.fetch(workdir)

        assert_match(/emptied upstream, last good copy kept: rimanum 1\b/, report.notes)
        assert File.empty?(File.join(workdir, "rimanum", "corpusjson", "P405432.json"))
        kept = File.join(workdir, ".attic", "rimanum", "corpusjson", "P405432.json")
        assert_equal File.binread(File.join(FIXTURES, "rimanum", "corpusjson", "P405432.json")), File.binread(kept)
        refs = adapter.discover_with_attic(workdir).to_h { |ref| [ref.id, ref] }
        tablet = refs.fetch("urn:nabu:oracc:rimanum:P405432")
        assert tablet.metadata["retained"], "the kept copy is rediscovered as a retained document"
        assert_equal File.expand_path(kept), tablet.path
        english = refs.fetch("urn:nabu:oracc:rimanum:P405432-en")
        assert_equal File.expand_path(kept), english.metadata["corpusjson"],
                     "the live English page aligns against the kept tablet"
        assert english.metadata["retained"], "…and is labelled retired with it"
        refute refs.fetch("urn:nabu:oracc:rimanum:P405134-en").metadata["retained"]
        refute_empty adapter.parse(english).passages
      end
    end

    # -- kept copies in the catalogue's terms (the attic's second form) -------
    #
    # A tablet the 2026-10-28 dcclt build emptied BEFORE the fetch kept
    # emptied files has no byte copy anywhere; what survives is the
    # catalogue's own rows, kept as <attic>/<slug>/kept/<id>.json. Discovery
    # reads it as a retained document at its unchanged address.

    KEPT_RIG = File.join(FIXTURES, "kept-copy")
    KEPT_URN = "urn:nabu:oracc:dcclt:P346017"

    def test_a_tablet_emptied_upstream_is_discovered_from_its_kept_copy
      with_kept_rig do |workdir|
        adapter = conformance_adapter
        refute_includes adapter.discover(workdir).map(&:id), KEPT_URN, "the live file is empty — skipped by rule"

        ref = adapter.discover_with_attic(workdir).find { |r| r.id == KEPT_URN }
        refute_nil ref, "the kept copy must be rediscovered"
        assert ref.metadata["retained"], "a kept copy is a retained document"
        assert_equal "kept", ref.metadata["kind"]
        assert_equal File.expand_path(File.join(workdir, ".attic", "dcclt", "kept", "P346017.json")), ref.path
      end
    end

    def test_a_kept_copy_parses_back_into_the_held_document
      with_kept_rig do |workdir|
        adapter = conformance_adapter
        document = adapter.parse(adapter.discover_with_attic(workdir).find { |r| r.id == KEPT_URN })
        assert_equal "CT 18, pl. 20, K 08312 + CT 19, pl. 38, K 12846 + LTBA 2, 12a (part of P346015)",
                     document.title
        assert_equal "akk", document.language
        assert_equal "catalogue of 2026-12-21", document.metadata["kept_copy"]
        suffixes = document.passages.map { |passage| passage.urn.delete_prefix("#{KEPT_URN}:") }
        assert_equal %w[o.frg.1.1' o.frg.1.2' o.frg.1.3' o.frg.1.4'], suffixes
      end
    end

    # The packet's proof: a rebuild (a full load from canonical alone) brings
    # the emptied tablet back from the kept copy with its passages intact,
    # retired upstream, and a second load changes nothing.
    def test_a_full_load_restores_the_emptied_tablet_from_its_kept_copy
      with_kept_rig do |workdir|
        catalog = store_test_db
        source = Nabu::Store::Source.create(
          slug: "oracc", name: "ORACC", adapter_class: "Nabu::Adapters::Oracc", license_class: "open"
        )
        load = -> { Nabu::Store::Loader.new(db: catalog, source: source).load_from(conformance_adapter, workdir: workdir, full: true) }
        load.call

        row = catalog[:documents].where(urn: KEPT_URN).first
        refute_nil row, "the emptied tablet must be in the catalogue"
        assert row.fetch(:retired_upstream), "…labelled retired upstream"
        refute row.fetch(:withdrawn)
        passages = catalog[:passages].where(document_id: row.fetch(:id)).order(:sequence)
        assert_equal ["#{KEPT_URN}:o.frg.1.1'", "#{KEPT_URN}:o.frg.1.2'",
                      "#{KEPT_URN}:o.frg.1.3'", "#{KEPT_URN}:o.frg.1.4'"], passages.map(:urn)
        assert_equal "x ik-ki-bu", passages.first.fetch(:text)
        assert_equal "x ik ki bu", passages.first.fetch(:text_normalized)

        counts = [catalog[:documents].count, catalog[:passages].count]
        revisions = catalog[:documents].select_map(%i[urn revision]).sort
        load.call
        assert_equal counts, [catalog[:documents].count, catalog[:passages].count]
        assert_equal revisions, catalog[:documents].select_map(%i[urn revision]).sort
      end
    end

    # If upstream republishes the tablet, the live file wins and the kept
    # copy goes quiet (superseded), as for any restored file; when the live
    # file is empty again, the kept copy answers and the still-served English
    # page aligns against it by its printed line labels.
    # A tablet that moves from one project to another leaves the first
    # project's copy in the attic under another address. Only an identical
    # text is a move: that attic copy goes quiet (superseded) beside its live
    # successor; a different text is the first project's own edition and
    # stays a retained document.
    def test_a_tablet_moved_to_another_project_loads_once_when_its_text_is_identical
      Dir.mktmpdir do |workdir|
        FileUtils.cp_r(File.join(FIXTURES, "rimanum"), File.join(workdir, "rimanum"))
        move_to_attic(workdir, "P405432", from: "etcsri")
        adapter = conformance_adapter

        superseded = []
        ids = adapter.discover_with_attic(workdir, on_superseded: ->(ref) { superseded << ref.id }).map(&:id)

        assert_includes ids, "urn:nabu:oracc:rimanum:P405432"
        refute_includes ids, "urn:nabu:oracc:etcsri:P405432", "the moved copy does not load twice"
        assert_equal ["urn:nabu:oracc:etcsri:P405432"], superseded
      end
    end

    def test_a_different_text_under_the_same_number_in_another_project_stays_retained
      Dir.mktmpdir do |workdir|
        FileUtils.cp_r(File.join(FIXTURES, "rimanum"), File.join(workdir, "rimanum"))
        move_to_attic(workdir, "P405432", from: "etcsri")
        File.write(File.join(workdir, "rimanum", "corpusjson", "P405432.json"),
                   File.read(File.join(workdir, "rimanum", "corpusjson", "P405134.json"))
                       .gsub("P405134", "P405432"))
        adapter = conformance_adapter

        refs = adapter.discover_with_attic(workdir).to_h { |ref| [ref.id, ref] }

        assert refs.fetch("urn:nabu:oracc:etcsri:P405432").metadata["retained"]
        assert refs.key?("urn:nabu:oracc:rimanum:P405432")
      end
    end

    def test_a_live_tablet_wins_over_its_kept_copy_and_the_english_page_follows_the_kept_copy
      Dir.mktmpdir do |workdir|
        FileUtils.cp_r(File.join(FIXTURES, "rimanum"), File.join(workdir, "rimanum"))
        FileUtils.mkdir_p(File.join(workdir, "html-en"))
        FileUtils.cp_r(File.join(FIXTURES, "html-en", "rimanum"), File.join(workdir, "html-en", "rimanum"))
        adapter = conformance_adapter
        live_ref = adapter.discover(workdir).find { |r| r.id == "urn:nabu:oracc:rimanum:P405432" }
        kept = File.join(workdir, ".attic", "rimanum", "kept", "P405432.json")
        live_urns = adapter.parse(live_ref).passages.map(&:urn)
        write_kept_copy(kept, adapter.parse(live_ref), project: "rimanum", textid: "P405432")

        superseded = []
        refs = adapter.discover_with_attic(workdir, on_superseded: ->(ref) { superseded << ref.id })
                      .to_h { |ref| [ref.id, ref] }
        refute refs.fetch("urn:nabu:oracc:rimanum:P405432").metadata["retained"], "the live file wins"
        assert_includes superseded, "urn:nabu:oracc:rimanum:P405432"

        File.truncate(File.join(workdir, "rimanum", "corpusjson", "P405432.json"), 0)
        refs = adapter.discover_with_attic(workdir).to_h { |ref| [ref.id, ref] }
        tablet = refs.fetch("urn:nabu:oracc:rimanum:P405432")
        assert tablet.metadata["retained"]
        assert_equal live_urns, adapter.parse(tablet).passages.map(&:urn)
        english = refs.fetch("urn:nabu:oracc:rimanum:P405432-en")
        assert_equal File.expand_path(kept), english.metadata["corpusjson"]
        assert english.metadata["retained"]
        suffixes = adapter.parse(english).passages.map { |p| p.urn.delete_prefix("#{english.id}:") }
        assert_equal %w[o.1 o.3 r.2 r.3], suffixes, "the English page aligns by its printed line labels"
      end
    end

    # A project unpacked into a nested folder (saao/saa01 → saao-saa01/saa01/)
    # keeps its catalogue-row copies at the project's attic root,
    # <attic>/saao-saa01/kept/. The tablet and its English page must find the
    # same kept copy whether or not the attic also holds byte copies under the
    # nested folder (which moves where the attic's project tree resolves).
    def test_a_nested_project_tablet_and_its_english_page_find_the_same_kept_copy
      [false, true].each do |attic_has_nested_bytes|
        Dir.mktmpdir do |workdir|
          FileUtils.cp_r(File.join(FIXTURES, "saao-saa01"), File.join(workdir, "saao-saa01"))
          FileUtils.mkdir_p(File.join(workdir, "html-en"))
          FileUtils.cp_r(File.join(FIXTURES, "html-en", "saao-saa01"), File.join(workdir, "html-en", "saao-saa01"))
          adapter = conformance_adapter
          live = File.join(workdir, "saao-saa01", "saa01", "corpusjson", "P224395.json")
          live_ref = adapter.discover(workdir).find { |r| r.id == "urn:nabu:oracc:saao-saa01:P224395" }
          kept = File.join(workdir, ".attic", "saao-saa01", "kept", "P224395.json")
          write_kept_copy(kept, adapter.parse(live_ref), project: "saao-saa01", textid: "P224395")
          if attic_has_nested_bytes
            other = File.join(workdir, ".attic", "saao-saa01", "saa01", "corpusjson", "P000001.json")
            FileUtils.mkdir_p(File.dirname(other))
            FileUtils.cp(live, other)
          end
          File.truncate(live, 0)

          refs = adapter.discover_with_attic(workdir).to_h { |ref| [ref.id, ref] }
          label = attic_has_nested_bytes ? "with nested attic bytes" : "with no nested attic bytes"
          tablet = refs["urn:nabu:oracc:saao-saa01:P224395"]
          refute_nil tablet, "the kept tablet is discovered (#{label})"
          assert_equal File.expand_path(kept), tablet.path, label
          english = refs["urn:nabu:oracc:saao-saa01:P224395-en"]
          refute_nil english, "the English page is kept beside its tablet (#{label})"
          assert_equal File.expand_path(kept), english.metadata["corpusjson"], label
        end
      end
    end

    def test_a_byte_copy_in_the_attic_wins_over_kept_rows_for_the_same_text
      Dir.mktmpdir do |workdir|
        FileUtils.cp_r(File.join(FIXTURES, "rimanum"), File.join(workdir, "rimanum"))
        adapter = conformance_adapter
        live = File.join(workdir, "rimanum", "corpusjson", "P405432.json")
        attic = File.join(workdir, ".attic", "rimanum", "corpusjson", "P405432.json")
        FileUtils.mkdir_p(File.dirname(attic))
        FileUtils.cp(live, attic)
        kept = File.join(workdir, ".attic", "rimanum", "kept", "P405432.json")
        write_kept_copy(kept, adapter.parse(adapter.discover(workdir).find { |r| r.id.end_with?(":P405432") }),
                        project: "rimanum", textid: "P405432")
        File.truncate(live, 0)

        refs = adapter.discover_with_attic(workdir).select { |ref| ref.id == "urn:nabu:oracc:rimanum:P405432" }
        assert_equal [File.expand_path(attic)], refs.map(&:path), "upstream's bytes beat the catalogue's rows"
      end
    end

    def test_fetch_trips_the_mass_deletion_breaker_before_any_tree_change
      Dir.mktmpdir do |root|
        stub_project_zips(root)
        workdir = File.join(root, "work")
        adapter = conformance_adapter
        adapter.fetch(workdir)

        # Post-crawl the tree holds 8 ingestible documents (5 tablets + the
        # 3 crawled -en siblings); dropping 2 = 25% > the 20% threshold.
        stub_project_zips(root, drop: ["rimanum/corpusjson/P405432.json",
                                       "rimanum/corpusjson/P405134.json"])
        assert_raises(Nabu::SyncAborted) { adapter.fetch(workdir) }
        assert File.file?(File.join(workdir, "rimanum", "corpusjson", "P405432.json")),
               "a tripped breaker must leave the tree byte-unchanged"

        # --force proceeds: the text is atticked and rediscovered as retained.
        report = adapter.fetch(workdir, force: true)
        assert_match(/atticked/, report.notes)
        attic_ref = adapter.discover_with_attic(workdir)
                           .find { |ref| ref.id == "urn:nabu:oracc:rimanum:P405432" }
        refute_nil attic_ref, "the atticked text must be rediscovered"
        assert attic_ref.metadata["retained"]
      end
    end

    def test_fetch_wraps_http_failure_in_fetch_error
      Dir.mktmpdir do |root|
        # P46-3: only BOTH hosts failing aborts — the primary 500 alone now
        # fails over to the mirror.
        stub_request(:get, RIMANUM_URL).to_return(status: 500)
        stub_request(:get, "#{Nabu::Adapters::Oracc::MIRROR_ZIP_BASE_URL}/rimanum.zip")
          .to_return(status: 500)
        assert_raises(Nabu::FetchError) { conformance_adapter.fetch(File.join(root, "work")) }
      end
    end

    # -- helpers ---------------------------------------------------------------

    # A workdir holding the kept-copy rig: the emptied dcclt tree live, the
    # kept copy in the attic (the fixture's attic/ lands as .attic/).
    def with_kept_rig
      Dir.mktmpdir do |workdir|
        FileUtils.cp_r(File.join(KEPT_RIG, "dcclt"), File.join(workdir, "dcclt"))
        FileUtils.cp_r(File.join(KEPT_RIG, "attic"), File.join(workdir, ".attic"))
        yield workdir
      end
    end

    # The attic copy project +from+ held of the live rimanum tablet +id+
    # before upstream moved it: the same file, naming its own project
    # (string surgery on the real file, never a hand-written one).
    def move_to_attic(workdir, id, from:)
      attic = File.join(workdir, ".attic", from, "corpusjson")
      FileUtils.mkdir_p(attic)
      live = File.read(File.join(workdir, "rimanum", "corpusjson", "#{id}.json"))
      File.write(File.join(attic, "#{id}.json"), live.sub('"project": "rimanum"', %("project": "#{from}")))
    end

    # Writes +document+ in the kept-copy form (OraccKeptCopy), as the
    # catalogue would hold it.
    def write_kept_copy(path, document, project:, textid:)
      FileUtils.mkdir_p(File.dirname(path))
      data = {
        "format" => Nabu::Adapters::OraccKeptCopy::FORMAT,
        "kept_copy" => { "origin" => "catalogue of 2026-12-21" },
        "project" => project, "textid" => textid,
        "document" => { "urn" => document.urn, "title" => document.title, "language" => document.language,
                        "license_override" => document.license_override, "metadata" => document.metadata },
        "passages" => document.passages.map do |passage|
          { "urn" => passage.urn, "sequence" => passage.sequence, "language" => passage.language,
            "text" => passage.text, "annotations" => passage.annotations }
        end
      }
      File.write(path, JSON.generate(data))
    end

    LAST_MODIFIED = "Fri, 28 Jun 2024 12:46:36 GMT"

    # Zip the checked-in fixture projects (real upstream payloads) into
    # <root>/zips and stub every project URL with the recorded response shape
    # (200, application/zip, Last-Modified), plus the two stage-1 crawl
    # endpoints. +drop+ omits entries (path(s) relative to the zips root),
    # simulating upstream deletions in the next build; +empty+ ships entries
    # as 0-byte files (a build that empties held tablets). +zip_base+ /
    # +fragment_base+ repoint the stubs at the mirror host (the P46-3
    # failover test); the default is the primary.
    def stub_project_zips(root, drop: [], empty: [], zip_base: Nabu::Adapters::Oracc::ZIP_BASE_URL,
                          fragment_base: "https://oracc.museum.upenn.edu")
      drops = Array(drop)
      empties = Array(empty)
      variant = if drops.any? then "dropped"
                elsif empties.any? then "emptied"
                else "full"
                end
      zips = File.join(root, "zips-#{variant}")
      Nabu::Adapters::Oracc::PROJECTS.each do |project|
        slug = project.tr("/", "-")
        body = if FIXTURED_PROJECTS.include?(project)
                 fixtured_zip_body(zips, slug, drops, empties)
               else
                 envelope_zip_body(slug)
               end
        stub_request(:get, "#{zip_base}/#{slug}.zip").to_return(
          status: 200, body: body,
          headers: { "Content-Type" => "application/zip", "Last-Modified" => LAST_MODIFIED }
        )
      end
      stub_fragments(fragment_base)
    end

    def fixtured_zip_body(zips, slug, drops, empties = [])
      staging = File.join(zips, slug)
      FileUtils.mkdir_p(File.dirname(staging))
      FileUtils.cp_r(File.join(FIXTURES, slug), staging)
      trim_tr_en!(staging, slug)
      drops.each { |dropped| FileUtils.rm_f(File.join(zips, dropped)) if dropped.start_with?("#{slug}/") }
      empties.each { |emptied| File.truncate(File.join(zips, emptied), 0) if emptied.start_with?("#{slug}/") }
      zip_path = File.join(zips, "#{slug}.zip")
      Nabu::Shell.run("zip", "-q", "-r", zip_path, slug, chdir: zips)
      File.binread(zip_path)
    end

    # The envelope-only projects (no corpus fixture) zip to IDENTICAL bodies
    # across tests, so the ~100 `zip` forks per stubbed fetch are paid once
    # per suite, not once per test.
    ENVELOPE_ZIP_CACHE = {} # rubocop:disable Style/MutableConstant -- a deliberate suite-lifetime cache

    def envelope_zip_body(slug)
      ENVELOPE_ZIP_CACHE[slug] ||= Dir.mktmpdir do |staging_root|
        staging = File.join(staging_root, slug)
        stub_envelope_project(staging)
        zip_path = File.join(staging_root, "#{slug}.zip")
        Nabu::Shell.run("zip", "-q", "-r", zip_path, slug, chdir: staging_root)
        File.binread(zip_path)
      end
    end

    def stub_fragments(fragment_base)
      stub_request(:get, "#{fragment_base}/saao/saa01/P224395/html").to_return(
        status: 200, body: File.binread(File.join(FIXTURES, "html-en", "saao-saa01", "P224395.html")),
        headers: { "Content-Type" => "text/html; charset=utf-8" }
      )
      stub_request(:get, "#{fragment_base}/saao/saa01/P224485/html").to_return(
        status: 200, body: "404\n", headers: { "Content-Type" => "text/html; charset=utf-8" }
      )
      %w[P405134 P405432].each do |id|
        stub_request(:get, "#{fragment_base}/rimanum/#{id}/html").to_return(
          status: 200, body: File.binread(File.join(FIXTURES, "html-en", "rimanum", "#{id}.html")),
          headers: { "Content-Type" => "text/html; charset=utf-8" }
        )
      end
    end

    # Stage-2 crawl scope (the full project list) meets the checked-in
    # fixtures: the PRISTINE rimanum/etcsri metadata carry their real
    # 378/1448-id tr-en lists, which the crawl would request wholesale. Test
    # plumbing (the same discipline as stub_envelope_project): the STAGED
    # copy's tr-en is trimmed to the texts with checked-in fragments —
    # rimanum to its two, etcsri to none (no etcsri fragments; nothing
    # invented). The checked-in fixtures stay real upstream samples; saa01's
    # was already trimmed at snapshot (P13-4).
    def trim_tr_en!(staging, slug)
      trims = { "rimanum" => %w[P405134 P405432], "etcsri" => [] }
      return unless trims.key?(slug)

      path = File.join(staging, "metadata.json")
      metadata = JSON.parse(File.read(path))
      metadata["formats"]["tr-en"] = trims.fetch(slug)
      File.write(path, JSON.generate(metadata))
    end

    # No corpus fixture: ship only a real CC0 metadata.json (the license gate
    # the adapter reads) with its formats lists REMOVED — a valid, empty
    # project envelope with nothing for the translation crawl to request; no
    # cdl data invented.
    def stub_envelope_project(staging)
      FileUtils.mkdir_p(staging)
      metadata = JSON.parse(File.read(File.join(FIXTURES, "rimanum", "metadata.json")))
      metadata.delete("formats")
      File.write(File.join(staging, "metadata.json"), JSON.generate(metadata))
    end

    # A workdir whose rimanum metadata.json declares +license+ instead of CC0.
    def with_doctored_license(license)
      Dir.mktmpdir do |root|
        workdir = File.join(root, "work")
        FileUtils.mkdir_p(workdir)
        FileUtils.cp_r(File.join(FIXTURES, "rimanum"), File.join(workdir, "rimanum"))
        FileUtils.cp_r(File.join(FIXTURES, "etcsri"), File.join(workdir, "etcsri"))
        metadata_path = File.join(workdir, "rimanum", "metadata.json")
        metadata = JSON.parse(File.read(metadata_path))
        metadata["license"] = license
        File.write(metadata_path, JSON.generate(metadata))
        yield workdir
      end
    end
  end
end
