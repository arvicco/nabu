# frozen_string_literal: true

require "test_helper"
require "tmpdir"

module Store
  # Nabu::Store::TimelineBuilder::UdSentenceDates: the UD treebanks'
  # sentence-comment dates (birchbark date_created, rnc/ruthenian created
  # and date, egyptian-pc's dynasty dates + place) → passage-grain runs and
  # a document-grain envelope, projected from the catalog after the real
  # fixtures load through the adapter.
  class UdSentenceDatesTest < Minitest::Test
    include StoreTestDB

    FIXTURES = File.expand_path("../../fixtures/ud", __dir__)
    BIRCHBARK = "urn:nabu:ud:old-east-slavic-birchbark:orv_birchbark-ud-test-head50"
    RNC = "urn:nabu:ud:old-east-slavic-rnc:orv_rnc-ud-test-head50"
    EGYPTIAN = "urn:nabu:ud:egyptian-pc:egy_pc-ud-test-head50"
    RUTHENIAN = "urn:nabu:ud:old-east-slavic-ruthenian:orv_ruthenian-ud-test-head50"

    def lane = Nabu::Store::TimelineBuilder::UdSentenceDates

    # The four treebanks these claims live in (a workdir of links to the
    # real fixture dirs — the whole tree would load ~30 more documents).
    TREEBANKS = %w[old-east-slavic-birchbark old-east-slavic-rnc old-east-slavic-ruthenian egyptian-pc].freeze

    def load_fixtures
      @db = store_test_db
      source = Nabu::Store::Source.create(slug: "ud", name: "UD", adapter_class: "T", license_class: "nc")
      Dir.mktmpdir do |workdir|
        TREEBANKS.each { |slug| File.symlink(File.join(FIXTURES, slug), File.join(workdir, slug)) }
        Nabu::Store::Loader.new(db: @db, source: source)
                           .load_from(Nabu::Adapters::UniversalDependencies.new, workdir: workdir, full: true)
      end
    end

    def rows_for(urn)
      id = @db[:documents].where(urn: urn).get(:id)
      @db[:document_axes].where(document_id: id).order(:id).all
    end

    # Every birchbark letter (newdoc) keeps its own date as one run; the
    # document grain spans the earliest and latest letters.
    def test_birchbark_letters_become_runs_under_one_envelope
      load_fixtures
      counts = lane.build(catalog: @db)
      envelope, *runs = rows_for(BIRCHBARK)
      assert_equal [1160, 1430, "range", "1160-1180 … 1420-1430"],
                   envelope.values_at(:not_before, :not_after, :precision, :date_raw)
      assert_nil envelope[:passage_seq_from], "document grain"
      assert_equal 12, runs.size, "one run per dated letter in the head-50 trim"
      first = runs.first
      assert_equal [1360, 1380, "range", "1360-1380", 0], first.values_at(:not_before, :not_after, :precision,
                                                                          :date_raw, :passage_seq_from)
      assert(runs.all? { |row| row[:axis_source] == "ud-sentences" && row[:date_class] == "artifact" })
      assert_operator counts[:documents], :>=, 3
    end

    # rnc's created dates: an ISO day reads at year grain, the day riding raw.
    def test_rnc_creation_dates_read_at_year_grain
      load_fixtures
      lane.build(catalog: @db)
      envelope, *runs = rows_for(RNC)
      assert_equal [1637, 1698], envelope.values_at(:not_before, :not_after)
      assert_equal([[1698, 1698, "1698-05-02"], [1637, 1637, "1637"]],
                   runs.map { |row| row.values_at(:not_before, :not_after, :date_raw) })
    end

    # egyptian-pc's head-50 is all Unas: one claim covering every sentence
    # is the document's claim — the envelope alone, banded by the TLA
    # dynasty node, placed at Saqqara.
    def test_a_single_claim_over_the_whole_document_rows_once
      load_fixtures
      lane.build(catalog: @db)
      rows = rows_for(EGYPTIAN)
      assert_equal 1, rows.size
      assert_equal [-2520, -2364, "dynasty", "5th Dynasty", "Saqqara"],
                   rows.first.values_at(:not_before, :not_after, :precision, :date_raw, :place_name)
    end

    def test_undated_treebanks_mint_nothing
      load_fixtures
      lane.build(catalog: @db)
      assert_empty rows_for(RUTHENIAN), "the head-50 trim carries titles but no date comments"
    end

    def test_refresh_replaces_only_this_lane
      load_fixtures
      other = @db[:documents].where(urn: RUTHENIAN).get(:id)
      @db[:document_axes].insert(document_id: other, not_before: 1, not_after: 2, axis_source: "elsewhere")
      lane.build(catalog: @db)
      before = @db[:document_axes].where(axis_source: "ud-sentences").count
      assert_equal before, lane.refresh_source!(catalog: @db, slug: "ud")
      assert_equal before, @db[:document_axes].where(axis_source: "ud-sentences").count, "idempotent"
      assert_equal 1, @db[:document_axes].where(axis_source: "elsewhere").count
      assert_equal 0, lane.refresh_source!(catalog: @db, slug: "cdli")
    end

    def test_the_full_timeline_rebuild_runs_the_lane
      load_fixtures
      Dir.mktmpdir do |empty_canonical|
        summary = Nabu::Store::TimelineBuilder.rebuild!(catalog: @db, canonical_dir: empty_canonical)
        assert_equal 3, summary.ud_sentences[:documents], "birchbark · rnc · egyptian-pc"
        assert_equal summary.ud_sentences[:documents], summary.total
      end
    end

    # The treebank-level claims (UD v2.19): treebanks whose sentences carry
    # no date comment but whose upstream ids state one, or whose every
    # sentence is one dated, placed object.
    DERIVED = %w[ukrainian-zhelekhivka swedish-modern prakrit-dipi manchu-gdud].freeze
    ZHELEKHIVKA = "urn:nabu:ud:ukrainian-zhelekhivka:uk_zhelekhivka-ud-test-slices"
    SWEDISH = "urn:nabu:ud:swedish-modern:sv_modern-ud-test-head20"
    PRAKRIT = "urn:nabu:ud:prakrit-dipi:pra_dipi-ud-test"
    MANCHU = "urn:nabu:ud:manchu-gdud:mnc_gdud-ud-test"

    def load_derived_fixtures
      @db = store_test_db
      source = Nabu::Store::Source.create(slug: "ud", name: "UD", adapter_class: "T", license_class: "nc")
      Dir.mktmpdir do |workdir|
        DERIVED.each { |slug| File.symlink(File.join(FIXTURES, slug), File.join(workdir, slug)) }
        Nabu::Store::Loader.new(db: @db, source: source)
                           .load_from(Nabu::Adapters::UniversalDependencies.new, workdir: workdir, full: true)
      end
    end

    # Zhelekhivka's newdoc ids end in the article's year — each of the three
    # articles becomes a year-grain run under a 1892…1921 envelope.
    def test_zhelekhivka_articles_date_by_their_newdoc_year
      load_derived_fixtures
      lane.build(catalog: @db)
      envelope, *runs = rows_for(ZHELEKHIVKA)
      assert_equal [1892, 1921, "range"], envelope.values_at(:not_before, :not_after, :precision)
      columns = %i[not_before not_after precision passage_seq_from passage_seq_to]
      assert_equal([[1892, 1892, "year", 0, 4], [1921, 1921, "year", 5, 9], [1917, 1917, "year", 10, 14]],
                   runs.map { |row| row.values_at(*columns) })
      assert_equal "Vischovannja_pro_XX_vik_1892", runs.first[:date_raw], "the raw is upstream's own id"
    end

    # Swedish-Modern's one newdoc names the 1526 New Testament: one claim
    # over the whole document → the envelope alone.
    def test_swedish_modern_dates_by_the_1526_testament
      load_derived_fixtures
      lane.build(catalog: @db)
      rows = rows_for(SWEDISH)
      assert_equal 1, rows.size
      assert_equal [1526, 1526, "year", "NT1526:MRK [Markus]"],
                   rows.first.values_at(:not_before, :not_after, :precision, :date_raw)
    end

    # DIPI: every sentence is an Ashokan edict (README: "under the reign of
    # Ashoka (r. 268--232 BCE)"), its sent_id prefix the inscription's site —
    # one run per site, all inside the reign band.
    def test_ashokan_edicts_place_by_site_inside_the_reign
      load_derived_fixtures
      lane.build(catalog: @db)
      envelope, *runs = rows_for(PRAKRIT)
      assert_equal [-268, -232, "reign"], envelope.values_at(:not_before, :not_after, :precision)
      assert_equal "Girnar; Shahbazgarhi; Kalsi; Mansehra; Jaugada; Dhauli", envelope[:place_name]
      assert_equal([["Girnar", 0, 42], ["Shahbazgarhi", 43, 56], ["Kalsi", 57, 64],
                    ["Mansehra", 65, 72], ["Jaugada", 73, 80], ["Dhauli", 81, 83]],
                   runs.map { |row| row.values_at(:place_name, :passage_seq_from, :passage_seq_to) })
      assert(runs.all? { |row| row.values_at(:not_before, :not_after) == [-268, -232] })
    end

    # UD_Japanese-Modern: every sentence is from the Meiroku zasshi, which
    # ran 1874–1875 (README: "CHJ Meiji Era / Taishō Era Series I:
    # Magazines - Meiroku Zasshi samples"); the sent_ids name the article
    # only (1-o_yo-1), so the whole document takes the magazine's run —
    # one claim, the envelope alone, the printed text's date (no class).
    def test_japanese_modern_dates_by_the_magazines_run
      @db = store_test_db
      source = Nabu::Store::Source.create(slug: "ud", name: "UD", adapter_class: "T", license_class: "nc")
      Dir.mktmpdir do |workdir|
        File.symlink(File.join(FIXTURES, "japanese-modern"), File.join(workdir, "japanese-modern"))
        Nabu::Store::Loader.new(db: @db, source: source)
                           .load_from(Nabu::Adapters::UniversalDependencies.new, workdir: workdir, full: true)
      end
      lane.build(catalog: @db)
      rows = rows_for("urn:nabu:ud:japanese-modern:ja_modern-ud-test-slices")
      assert_equal 1, rows.size
      assert_equal [1874, 1875, "range", "Meiroku zasshi (1874–1875)", nil, nil],
                   rows.first.values_at(:not_before, :not_after, :precision, :date_raw, :place_name, :passage_seq_from)
    end

    def test_grammar_examples_stay_undated
      load_derived_fixtures
      lane.build(catalog: @db)
      assert_empty rows_for(MANCHU), "reference-grammar examples state no date or place"
    end

    # The v2.19 riders: CorAG's and ALTM's sent_ids open with the text's
    # own year (or year range) and short name — 1460_Bearn_1_1_254_1_5 —
    # the date each README gives its texts. IKUVINA and UFAL state none.
    SENT_ID_YEARS = %w[old-occitan-corag old-french-altm middle-french-altm umbrian-ikuvina sanskrit-ufal].freeze
    CORAG = "urn:nabu:ud:old-occitan-corag:pro_corag-ud-test-slices"
    ALTM_FRO = "urn:nabu:ud:old-french-altm:fro_altm-ud-test-head20"
    ALTM_FRM = "urn:nabu:ud:middle-french-altm:frm_altm-ud-test-head20"

    def load_sent_id_fixtures
      @db = store_test_db
      source = Nabu::Store::Source.create(slug: "ud", name: "UD", adapter_class: "T", license_class: "nc")
      Dir.mktmpdir do |workdir|
        SENT_ID_YEARS.each { |slug| File.symlink(File.join(FIXTURES, slug), File.join(workdir, slug)) }
        Nabu::Store::Loader.new(db: @db, source: source)
                           .load_from(Nabu::Adapters::UniversalDependencies.new, workdir: workdir, full: true)
      end
    end

    # CorAG's seven texts, two sentences each in the fixture: one run per
    # text — the Entre-Deux-Mers customs at their 1214–1342 range, the rest
    # at their year — under a 1214…1564 envelope; the raw is upstream's own
    # year_name prefix.
    def test_corag_texts_date_by_their_sent_id_year
      load_sent_id_fixtures
      lane.build(catalog: @db)
      envelope, *runs = rows_for(CORAG)
      assert_equal [1214, 1564, "range"], envelope.values_at(:not_before, :not_after, :precision)
      columns = %i[not_before not_after precision date_raw passage_seq_from passage_seq_to]
      assert_equal([[1214, 1342, "range", "1214-1342_Deux", 0, 1], [1251, 1251, "year", "1251_Bagn", 2, 3],
                    [1260, 1260, "year", "1260_Bagn", 4, 5], [1270, 1270, "year", "1270_Orthez", 6, 7],
                    [1278, 1278, "year", "1278_Herr", 8, 9], [1460, 1460, "year", "1460_Bearn", 10, 11],
                    [1564, 1564, "year", "1564_Stil", 12, 13]],
                   runs.map { |row| row.values_at(*columns) })
      assert(runs.all? { |row| row[:place_name].nil? }, "no place is read from the short names")
    end

    # Each ALTM treebank is one dated text: the envelope alone.
    def test_altm_texts_date_by_their_sent_id_year
      load_sent_id_fixtures
      lane.build(catalog: @db)
      assert_equal([[1314, 1314, "year", "1314_Atir"]],
                   rows_for(ALTM_FRO).map { |row| row.values_at(:not_before, :not_after, :precision, :date_raw) })
      assert_equal([[1425, 1425, "year", "1425_Style"]],
                   rows_for(ALTM_FRM).map { |row| row.values_at(:not_before, :not_after, :precision, :date_raw) })
    end

    def test_umbrian_and_pancatantra_stay_undated
      load_sent_id_fixtures
      lane.build(catalog: @db)
      assert_empty rows_for("urn:nabu:ud:umbrian-ikuvina:xum_ikuvina-ud-test-head20")
      assert_empty rows_for("urn:nabu:ud:sanskrit-ufal:sa_ufal-ud-test-head20")
    end

    # UD_Latin-CIRCSE: the sent_id names the text, and each text dates by
    # its author's life — Seneca the Younger (c. 4 BCE – 65 CE) for the
    # four tragedies, Tacitus (c. 56 – c. 120) for the Germania — a
    # lifetime-class claim (the author's life, not the work's date), one
    # run per text.
    CIRCSE = "urn:nabu:ud:latin-circse:la_circse-ud-test-slices"

    def test_circse_texts_date_by_their_authors_lives
      @db = store_test_db
      source = Nabu::Store::Source.create(slug: "ud", name: "UD", adapter_class: "T", license_class: "nc")
      Dir.mktmpdir do |workdir|
        File.symlink(File.join(FIXTURES, "latin-circse"), File.join(workdir, "latin-circse"))
        Nabu::Store::Loader.new(db: @db, source: source)
                           .load_from(Nabu::Adapters::UniversalDependencies.new, workdir: workdir, full: true)
      end
      lane.build(catalog: @db)
      envelope, *runs = rows_for(CIRCSE)
      assert_equal [-4, 120, "range", "lifetime"],
                   envelope.values_at(:not_before, :not_after, :precision, :date_class)
      seneca = "Seneca the Younger (c. 4 BCE – 65 CE)"
      tacitus = "Tacitus (c. 56 – c. 120)"
      columns = %i[not_before not_after date_raw passage_seq_from passage_seq_to date_class]
      assert_equal([[-4, 65, seneca, 0, 5, "lifetime"], [56, 120, tacitus, 6, 8, "lifetime"],
                    [-4, 65, seneca, 9, 14, "lifetime"]],
                   runs.map { |row| row.values_at(*columns) })
    end

    # Five Uralic treebanks (UD 2.19) name a text's year inside their own
    # sent_ids — each in its own scheme, read only where the README ties
    # the id to a dated source (or the id is a dated session or issue).
    URALIC = %w[erzya-jr moksha-jr komi-zyrian-lattice komi-zyrian-ikdp estonian-edt].freeze

    def load_uralic_fixtures
      @db = store_test_db
      source = Nabu::Store::Source.create(slug: "ud", name: "UD", adapter_class: "T", license_class: "nc")
      Dir.mktmpdir do |workdir|
        URALIC.each { |slug| File.symlink(File.join(FIXTURES, slug), File.join(workdir, slug)) }
        Nabu::Store::Loader.new(db: @db, source: source)
                           .load_from(Nabu::Adapters::UniversalDependencies.new, workdir: workdir, full: true)
      end
    end

    def test_uralic_texts_date_by_the_year_their_sent_ids_name
      load_uralic_fixtures
      lane.build(catalog: @db)
      columns = %i[not_before not_after precision date_raw]
      assert_equal([[1936, 1936, "year", "AnoshkinV_ValskenjGudok_1936"]],
                   rows_for("urn:nabu:ud:erzya-jr:myv_jr-ud-test-head20").map { |row| row.values_at(*columns) })
      assert_equal([[1972, 1972, "year", "MishaninaValentina_LiendenyOchkonyasa_Moksha-1972"]],
                   rows_for("urn:nabu:ud:moksha-jr:mdf_jr-ud-test-head20").map { |row| row.values_at(*columns) })
      assert_equal([[1939, 1939, "year", "kpv_1-7_Vyl_tujod_1939_09_10"]],
                   rows_for("urn:nabu:ud:komi-zyrian-lattice:kpv_lattice-ud-test-head20")
                     .map { |row| row.values_at(*columns) })
      assert_equal([[1999, 1999, "year", "aja_ee199920"]],
                   rows_for("urn:nabu:ud:estonian-edt:et_edt-ud-test-head20").map { |row| row.values_at(*columns) })
      envelope, *runs = rows_for("urn:nabu:ud:komi-zyrian-ikdp:kpv_ikdp-ud-test-head20")
      assert_equal [1959, 2014, "range"], envelope.values_at(:not_before, :not_after, :precision)
      assert_equal([[1959, 1959, "kpv_izva19591100", 0, 11], [2014, 2014, "kpv_izva20140325", 12, 19]],
                   runs.map do |row|
                     row.values_at(:not_before, :not_after, :date_raw, :passage_seq_from, :passage_seq_to)
                   end)
      assert(runs.all? { |row| row[:place_name].nil? }, "no place is read from the ids")
    end

    def claim(treebank, sent_id)
      rule = lane::DERIVED.fetch(treebank)
      lane.derived_claim({}, rule, "urn:nabu:ud:#{treebank}:split:#{sent_id}")&.values_at(:raw, :bounds)
    end

    def year(raw, year) = [raw, [year, year, "year"]]

    # The id schemes the rules read, and the ones they leave alone: the
    # grammar readers' examples (EKS:2011, MKS:2008, OKK:2000 — the
    # reader's year, not the quoted text's), the 2018 annotation batches,
    # and Kutorkin's novel (the id says 1976, the README 1967).
    def test_the_uralic_sent_id_rules
      assert_equal year("GluxovP_KedrovojPeshtj_1929", 1929), claim("erzya-jr", "GluxovP_KedrovojPeshtj_1929:12")
      assert_equal year("ProxorovP1989", 1989), claim("erzya-jr", "ErinaO1997:39:ProxorovP1989:EriamonjLuv:3")
      assert_equal year("KutorkinA1987", 1987), claim("erzya-jr", "ErinaO1997:40:KutorkinA1987")
      assert_nil claim("erzya-jr", "KutorkinAndrej_LazhnicyaSuraII_1976:5")
      assert_nil claim("erzya-jr", "JMR_brat_2018:1")
      assert_nil claim("erzya-jr", "EKS:2011:44:9b:K.Abramov")
      assert_nil claim("erzya-jr", "BryzhinskijMixail_Kirdazht_manu:7")
      assert_equal year("Gorjkij01011955", 1955),
                   claim("moksha-jr", "KehayovP2020:17:Gorjkij01011955:LomanjShireva:")
      assert_equal year("Mishanina1993", 1993), claim("moksha-jr", "KehayovP2020:9:Mishanina1993:OzksTumotjTaradonza")
      assert_equal year("PyanzinF:SedityTerdemancKoryas:1991", 1991),
                   claim("moksha-jr", "PyanzinF:SedityTerdemancKoryas:1991:42")
      assert_nil claim("moksha-jr", "MKS:2008:11:KirdiashkinT:2")
      assert_nil claim("moksha-jr", "LM_brat_2018:3")
      assert_equal year("uspensky1940a", 1940), claim("komi-zyrian-lattice", "uspensky1940a.17")
      assert_equal year("Minin:OjsjaCvettez", 1962), claim("komi-zyrian-lattice", "Minin:OjsjaCvettez:4.2")
      assert_nil claim("komi-zyrian-lattice", "OKK:2000:64:15:1")
      assert_nil claim("komi-zyrian-lattice", "kpv-brat_2018:4")
      assert_equal year("kpv_udo19420000", 1942),
                   claim("komi-zyrian-ikdp", "kpv_udo19420000SFOuVanejevMN-186.1")
      assert_nil claim("komi-zyrian-ikdp", "13756_2bz.4")
      assert_equal year("aja_pm20000218", 2000), claim("estonian-edt", "aja_pm20000218_12")
      assert_equal year("tea_eesti_arst_2004", 2004), claim("estonian-edt", "tea_eesti_arst_2004_31")
      assert_nil claim("estonian-edt", "ilu_kivirahk_44")
      assert_nil claim("estonian-edt", "arborest_12")
    end

    # Komi-Permyak UH: the README's References list the literary works
    # its ids name with their years (Fadeev 1965–1993, Fedoseev 1985,
    # Kanjukov 1994, Minin 1968/1988, Shadrin 1959) and Minin's "Ojsja
    # cvettez" as 1964 (the Komi-Zyrian Lattice README says 1962: each
    # treebank's own README dates its own text). The dialectology and the
    # grammars it quotes (Batalova 1975, Ponomareva 2016, Nekrasova &
    # Sergeeva 2018) and the 2018 annotation batch mint nothing.
    def test_the_komi_permyak_sent_id_rules
      assert_equal year("FadeevTP_1965", 1965), claim("komi-permyak-uh", "FadeevTP_1965:1")
      assert_equal year("FadeevTP_1993", 1993), claim("komi-permyak-uh", "FadeevTP_1993:4")
      assert_equal year("FedoseevSA_1985", 1985), claim("komi-permyak-uh", "FedoseevSA_1985:2")
      assert_equal year("KaniukovVI_1994", 1994), claim("komi-permyak-uh", "KaniukovVI_1994:1")
      assert_equal year("ShadrinI_1959", 1959), claim("komi-permyak-uh", "ShadrinI_1959:Dioma:12:1")
      assert_equal year("MininIA_1968", 1968), claim("komi-permyak-uh", "MininIA_1968:PanytUjisTolisj:1")
      assert_equal year("Minin:OjsjaCvettez", 1964), claim("komi-permyak-uh", "Minin:OjsjaCvettez:4.2")
      assert_nil claim("komi-permyak-uh", "BatalovaRM_1975:174:1")
      assert_nil claim("komi-permyak-uh", "PonomarevaLG_2016:205:1")
      assert_nil claim("komi-permyak-uh", "NekrasovaSergeeva2018:364:2")
      assert_nil claim("komi-permyak-uh", "PonomarevaLarisa_brat_2018:7")
      assert_nil claim("komi-permyak-uh", "koi_four_battles.196")
    end

    # The censused claim grammar.
    def test_claim_grammar
      assert_equal [1430, 1450, "range"], lane.claim_bounds("1430-1450")
      assert_equal [1630, 1635, "range"], lane.claim_bounds("1630—1635")
      assert_equal [1652, 1652, "year"], lane.claim_bounds("1652")
      assert_equal [1391, 1600, "range"], lane.claim_bounds("1391.08.25;1500-1600"),
                   "alternatives (an original's day; its copy's century) envelope"
      assert_equal [1400, nil, "range"], lane.claim_bounds("after 1400")
      assert_equal [nil, 1300, "range"], lane.claim_bounds("before 1300")
      assert_equal [-2363, -2233, "dynasty"], lane.claim_bounds("6th Dynasty")
      assert_nil lane.claim_bounds("1450-1400"), "a backwards range is not guessed"
      assert_nil lane.claim_bounds("Middle Kingdom"), "an unruled label mints no bounds"
      assert_nil lane.claim_bounds("1363-1389;sometime"), "every alternative must read"
    end
  end
end
