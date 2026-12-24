# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Universal Dependencies adapter tests (P3-3). The adapter composes ConlluParser
# with UD's git-repo-per-treebank layout: discover walks <slug>/*.conllu (one
# DocumentRef per file), parse delegates to ConlluParser, fetch clones/pulls
# each treebank repo. Includes the shared AdapterConformance suite against the
# checked-in UD fixtures. No network: fetch is exercised against a local git
# repo in a tmpdir plus a Shell-failure path.
class UniversalDependenciesTest < Minitest::Test
  include AdapterConformance
  include StoreTestDB
  include ClassTemplateFiles

  FIXTURES = File.expand_path("../fixtures/ud", __dir__)

  EXPECTED_URNS = [
    "urn:nabu:ud:akkadian-pisandub:akk_pisandub-ud-test-head50",
    "urn:nabu:ud:akkadian-riao:akk_riao-ud-test-head50",
    "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-test-head50",
    "urn:nabu:ud:avestan-old:ae_old-ud-test",
    "urn:nabu:ud:classical-armenian-caval:xcl_caval-ud-test-head50",
    "urn:nabu:ud:classical-chinese-kyoto:lzh_kyoto-ud-dev-slices",
    "urn:nabu:ud:classical-chinese-kyoto:lzh_kyoto-ud-test-head50",
    "urn:nabu:ud:classical-chinese-tuecl:lzh_tuecl-ud-test-head50",
    "urn:nabu:ud:coptic-bohairic:cop_bohairic-ud-test-head50",
    "urn:nabu:ud:egyptian-pc:egy_pc-ud-test-head50",
    "urn:nabu:ud:erzya-jr:myv_jr-ud-test-head20",
    "urn:nabu:ud:estonian-edt:et_edt-ud-test-head20",
    "urn:nabu:ud:estonian-ewt:et_ewt-ud-test-head20",
    "urn:nabu:ud:finnish-ftb:fi_ftb-ud-test-head20",
    "urn:nabu:ud:finnish-ood:fi_ood-ud-test-head20",
    "urn:nabu:ud:finnish-pud:fi_pud-ud-test-head20",
    "urn:nabu:ud:finnish-tdt:fi_tdt-ud-test-head20",
    "urn:nabu:ud:gothic-proiel:got_proiel-ud-test-head50",
    "urn:nabu:ud:greek-proiel:grc_proiel-ud-test-head50",
    "urn:nabu:ud:greek-ptnk:grc_ptnk-ud-test-head50",
    "urn:nabu:ud:guarani-oldtudet:gn_oldtudet-ud-test",
    "urn:nabu:ud:hebrew-ptnk:hbo_ptnk-ud-test-head50",
    "urn:nabu:ud:hittite-hittb:hit_hittb-ud-test-head50",
    "urn:nabu:ud:hungarian-szeged:hu_szeged-ud-test-head20",
    "urn:nabu:ud:icelandic-icepahc:is_icepahc-ud-dev-head50",
    "urn:nabu:ud:italian-old:it_old-ud-test-head50",
    "urn:nabu:ud:japanese-modern:ja_modern-ud-test-slices",
    "urn:nabu:ud:karelian-kkpp:krl_kkpp-ud-test-head20",
    "urn:nabu:ud:komi-permyak-uh:koi_uh-ud-test-head20",
    "urn:nabu:ud:komi-zyrian-ikdp:kpv_ikdp-ud-test-head20",
    "urn:nabu:ud:komi-zyrian-lattice:kpv_lattice-ud-test-head20",
    "urn:nabu:ud:latin-circse:la_circse-ud-test-slices",
    "urn:nabu:ud:latin-ittb:la_ittb-ud-test-head50+mwt",
    "urn:nabu:ud:latin-llct:la_llct-ud-test-head50",
    "urn:nabu:ud:latin-perseus:la_perseus-ud-test-head50",
    "urn:nabu:ud:latin-udante:la_udante-ud-test-head50",
    "urn:nabu:ud:livvi-kkpp:olo_kkpp-ud-test-head20",
    "urn:nabu:ud:manchu-gdud:mnc_gdud-ud-test",
    "urn:nabu:ud:middle-armenian-armtdp:axm_armtdp-ud-test",
    "urn:nabu:ud:middle-french-altm:frm_altm-ud-test-head20",
    "urn:nabu:ud:middle-french-profiterole:frm_profiterole-ud-test-head50",
    "urn:nabu:ud:moksha-jr:mdf_jr-ud-test-head20",
    "urn:nabu:ud:nenets-tundra:yrk_tundra-ud-test-head20",
    "urn:nabu:ud:north-sami-giella:sme_giella-ud-test-head20",
    "urn:nabu:ud:old-east-slavic-birchbark:orv_birchbark-ud-test-head50",
    "urn:nabu:ud:old-east-slavic-rnc:orv_rnc-ud-test-head50",
    "urn:nabu:ud:old-east-slavic-ruthenian:orv_ruthenian-ud-test-head50",
    "urn:nabu:ud:old-french-altm:fro_altm-ud-test-head20",
    "urn:nabu:ud:old-french-profiterole:fro_profiterole-ud-test-head50",
    "urn:nabu:ud:old-georgian-glc:oge_glc-ud-test-head20",
    "urn:nabu:ud:old-georgian-midglauro:oge_midglauro-ud-test-head20",
    "urn:nabu:ud:old-georgian-oglauro:oge_oglauro-ud-test-head20",
    "urn:nabu:ud:old-irish-dipsgg:incomplete-head10",
    "urn:nabu:ud:old-irish-dipsgg:sga_dipsgg-ud-test-head50",
    "urn:nabu:ud:old-irish-dipwbg:sga_dipwbg-ud-test",
    "urn:nabu:ud:old-occitan-corag:pro_corag-ud-test-slices",
    "urn:nabu:ud:old-occitan-cronoc:pro_cronoc-ud-test-head20",
    "urn:nabu:ud:ottoman-boun:ota_boun-ud-test-head50",
    "urn:nabu:ud:ottoman-dudu:ota_dudu-ud-test-head50",
    "urn:nabu:ud:pali-palicanon:pi_palicanon-ud-test-head20",
    "urn:nabu:ud:phrygian-kul:xpg_kul-ud-test-head50",
    "urn:nabu:ud:prakrit-dipi:pra_dipi-ud-test",
    "urn:nabu:ud:romanian-nonstandard:ro_nonstandard-ud-test-head50",
    "urn:nabu:ud:sanskrit-ufal:sa_ufal-ud-test-head20",
    "urn:nabu:ud:sanskrit-vedic:sa_vedic-ud-test-head50",
    "urn:nabu:ud:skolt-sami-giellagas:sms_giellagas-ud-test-head20",
    "urn:nabu:ud:swedish-modern:sv_modern-ud-test-head20",
    "urn:nabu:ud:tangut-mica:txg_mica-ud-test-head20",
    "urn:nabu:ud:tupinamba-tudet:tpn_tudet-ud-test-head50",
    "urn:nabu:ud:ukrainian-zhelekhivka:uk_zhelekhivka-ud-test-slices",
    "urn:nabu:ud:umbrian-ikuvina:xum_ikuvina-ud-test-head20",
    "urn:nabu:ud:veps-vwt:vep_vwt-ud-test-head20"
  ].freeze

  # --- AdapterConformance hooks -------------------------------------------

  def conformance_adapter
    Nabu::Adapters::UniversalDependencies.new
  end

  def conformance_workdir
    FIXTURES
  end

  def conformance_expected_source_id
    "ud"
  end

  # --- manifest -----------------------------------------------------------

  def test_manifest
    manifest = Nabu::Adapters::UniversalDependencies.manifest
    assert_equal "ud", manifest.id
    assert_equal "Universal Dependencies treebanks", manifest.name
    assert_equal "nc", manifest.license_class
    assert_equal "https://github.com/UniversalDependencies", manifest.upstream_url
    assert_equal "conllu", manifest.parser_family
  end

  def test_instance_manifest_agrees_with_class_manifest
    assert_equal Nabu::Adapters::UniversalDependencies.manifest,
                 Nabu::Adapters::UniversalDependencies.new.manifest
  end

  # --- dedup guard (P10-2) -------------------------------------------------

  # The UD repo ships CONVERSIONS of data Nabu already ingests natively:
  # UD_Church_Slavonic-PROIEL (slug would be chu-proiel) re-exports the PROIEL
  # OCS canon the `proiel` source syncs, and UD_Old_East_Slavic-TOROT
  # (orv-torot) re-exports the `torot` source. Adding either to TREEBANKS would
  # DOUBLE-LOAD the same sentences under a second urn scheme — the survey's
  # named hazard (.docs/surveys/slavic-survey.md §1). This test freezes their exclusion:
  # the two orv treebanks we DO add (Birchbark, RNC) are RNC-scheme conversions
  # with no PROIEL/TOROT overlap, so they are safe; the two below are not.
  def test_treebanks_excludes_the_chu_proiel_and_orv_torot_conversions
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    repos = treebanks.values.map { |tb| tb[:repo] }

    # The two UD repos that are CONVERSIONS of data Nabu already ingests
    # natively — UD_Church_Slavonic-PROIEL re-exports the PROIEL OCS canon the
    # `proiel` source syncs, UD_Old_East_Slavic-TOROT re-exports the `torot`
    # source. Adding either would attest every OCS sentence twice (once natively,
    # once under urn:nabu:ud:…), inflating the lemma index and corpus counts.
    # The two orv treebanks we DO add (Birchbark, RNC) are RNC-scheme
    # conversions with no PROIEL/TOROT overlap, so they are safe. Guard both by
    # repo name and — because Church Slavonic is served ONLY natively — by the
    # `chu` language tag, so no future chu-PROIEL slips in under a renamed slug.
    [
      "https://github.com/UniversalDependencies/UD_Church_Slavonic-PROIEL",
      "https://github.com/UniversalDependencies/UD_Old_East_Slavic-TOROT"
    ].each do |conversion_repo|
      refute_includes repos, conversion_repo,
                      "TREEBANKS must exclude #{conversion_repo}: it re-loads the native " \
                      "proiel/torot sync (double-load hazard, .docs/surveys/slavic-survey.md §1)"
    end

    chu = treebanks.select { |_slug, tb| tb[:language] == "chu" }.keys
    assert_empty chu,
                 "no TREEBANKS entry may carry language chu — the OCS canon is served only " \
                 "natively via proiel/torot; a chu UD treebank would double-load it. Found: #{chu.inspect}"
  end

  # --- registration pins (P31-6) -------------------------------------------
  #
  # The two Perseus treebanks (UD conversions of the native AGDT/LDT v2.1,
  # 02-sources row 17's UD half). The chu-PROIEL re-export guard does NOT
  # apply: nabu has never synced the native AGLDT — there is no double-load.
  # And no overlap with greek-proiel/latin-ittb (different upstream data).
  def test_treebanks_registers_the_two_perseus_treebanks
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    grc = treebanks.fetch("ancient-greek-perseus")
    assert_equal "https://github.com/UniversalDependencies/UD_Ancient_Greek-Perseus", grc[:repo]
    assert_equal "grc", grc[:language]
    lat = treebanks.fetch("latin-perseus")
    assert_equal "https://github.com/UniversalDependencies/UD_Latin-Perseus", lat[:repo]
    assert_equal "lat", lat[:language]
  end

  # --- registration pins (P32-0) -------------------------------------------
  #
  # The two Classical Chinese treebanks — the Sino axis's UD entry point.
  # classical-chinese-kyoto (UD_Classical_Chinese-Kyoto) is the Kyoto
  # University treebank: 86,239 sentences / 433,169 words across 論語, 孟子,
  # 禮記, 十八史略, 楚辭, 戰國策, 唐詩三百首 and three sutras;
  # classical-chinese-tuecl (UD_Classical_Chinese-TueCL) is the Tübingen
  # 100-sentence Zhuangzi 逍遥游 rider, test-set only (the DipWBG shape).
  # No re-export guard concern: neither converts a source nabu syncs.
  def test_treebanks_registers_the_two_classical_chinese_treebanks
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    kyoto = treebanks.fetch("classical-chinese-kyoto")
    assert_equal "https://github.com/UniversalDependencies/UD_Classical_Chinese-Kyoto", kyoto[:repo]
    assert_equal "lzh", kyoto[:language]
    tuecl = treebanks.fetch("classical-chinese-tuecl")
    assert_equal "https://github.com/UniversalDependencies/UD_Classical_Chinese-TueCL", tuecl[:repo]
    assert_equal "lzh", tuecl[:language]
  end

  # --- registration pin (P40-1) --------------------------------------------
  #
  # The one Icelandic treebank — the Germanic axis's IcePaHC entry point
  # (UD_Icelandic-IcePaHC, a rule-based UD conversion of the Icelandic Parsed
  # Historical Corpus). DIACHRONIC HONESTY: the corpus spans the 12th to the
  # 21st century (Old Norse sagas to modern prose), yet UD files it under the
  # ONE modern ISO 639 tag `is` — the same one-tag-per-treebank practice as
  # RNC's Middle Russian under `orv` (P10-2), recorded not hidden. No
  # re-export guard concern: nabu syncs no source IcePaHC converts.
  def test_treebanks_registers_the_icelandic_icepahc_treebank
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    icepahc = treebanks.fetch("icelandic-icepahc")
    assert_equal "https://github.com/UniversalDependencies/UD_Icelandic-IcePaHC", icepahc[:repo]
    assert_equal "is", icepahc[:language]
  end

  # --- registration + license pins (P43-1, the historical wave) ------------
  #
  # The eleven treebanks of the historical wave: four brand-new language lanes
  # (xcl/fro/frm/ota) and seven under languages the library already hosts
  # (grc/hbo/akk/cop/egy). Config-only, one .conllu fixture each. Repo + language
  # pinned here; licenses (read verbatim 2026-07-23) asserted in the override
  # tests below. Unlike the legacy nc treebanks (which stay bare and inherit the
  # source class), EVERY wave entry carries an EXPLICIT license_class — the nc
  # ones because their nc is a real per-treebank grant (BY-NC-SA / BY-NC),
  # sometimes conflicting across LICENSE.txt vs README, worth recording verbatim.
  P43_WAVE = {
    "classical-armenian-caval" => %w[UD_Classical_Armenian-CAVaL xcl nc],
    "old-french-profiterole" => %w[UD_Old_French-PROFITEROLE fro nc],
    "middle-french-profiterole" => %w[UD_Middle_French-PROFITEROLE frm nc],
    "ottoman-boun" => %w[UD_Ottoman_Turkish-BOUN ota attribution],
    "ottoman-dudu" => %w[UD_Ottoman_Turkish-DUDU ota attribution],
    "greek-ptnk" => %w[UD_Ancient_Greek-PTNK grc attribution],
    "hebrew-ptnk" => %w[UD_Ancient_Hebrew-PTNK hbo nc],
    "akkadian-riao" => %w[UD_Akkadian-RIAO akk attribution],
    "akkadian-pisandub" => %w[UD_Akkadian-PISANDUB akk attribution],
    "coptic-bohairic" => %w[UD_Coptic-Bohairic cop attribution],
    "egyptian-pc" => %w[UD_Egyptian-PC egy attribution]
  }.freeze

  # The verbatim license STRING per wave entry (scout-read 2026-07-23; the
  # file's plain-short-name idiom, conflict nuance in the adapter comments).
  P43_LICENSE_STRINGS = {
    "classical-armenian-caval" => "CC BY-NC-SA 4.0",
    "old-french-profiterole" => "CC BY-NC-SA 3.0",
    "middle-french-profiterole" => "CC BY-NC-SA 4.0",
    "ottoman-boun" => "CC BY-SA 4.0",
    "ottoman-dudu" => "CC BY-SA 4.0",
    "greek-ptnk" => "CC BY-SA 4.0",
    "hebrew-ptnk" => "CC BY-NC 4.0",
    "akkadian-riao" => "CC BY-SA 3.0",
    "akkadian-pisandub" => "CC BY-SA 4.0",
    "coptic-bohairic" => "CC BY 4.0",
    "egyptian-pc" => "CC BY-SA 4.0"
  }.freeze

  def test_p43_wave_registers_repo_and_language_for_all_eleven
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    P43_WAVE.each do |slug, (repo, language, _class)|
      entry = treebanks.fetch(slug)
      assert_equal "https://github.com/UniversalDependencies/#{repo}", entry[:repo], slug
      assert_equal language, entry[:language], slug
    end
  end

  # Every wave entry carries an explicit license_class + verbatim license string
  # (both the nc and attribution cases, unlike the legacy bare-nc treebanks).
  def test_p43_wave_carries_explicit_license_class_and_string
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    P43_WAVE.each do |slug, (_repo, _language, license_class)|
      assert_equal license_class, treebanks.fetch(slug)[:license_class], slug
      assert_equal P43_LICENSE_STRINGS.fetch(slug), treebanks.fetch(slug)[:license], slug
    end
  end

  # The license_class rides through parse to Document#license_override — the
  # nc entries surface "nc", the BY-SA/BY entries "attribution" (the P10-4
  # mechanics, now exercised for the explicit-nc case too).
  def test_p43_wave_parse_surfaces_the_explicit_license_override
    adapter = Nabu::Adapters::UniversalDependencies.new
    by_slug = adapter.discover(FIXTURES)
                     .select { |ref| P43_WAVE.key?(ref.metadata["treebank"]) }
                     .to_h { |ref| [ref.metadata["treebank"], adapter.parse(ref)] }
    P43_WAVE.each do |slug, (_repo, _language, license_class)|
      assert_equal license_class, by_slug.fetch(slug).license_override, slug
    end
    # The SOURCE class is unchanged — the most-restrictive present stays nc.
    assert_equal "nc", Nabu::Adapters::UniversalDependencies.manifest.license_class
  end

  # Round-trip each wave fixture: 50 sentence blocks, the declared language, the
  # opening passage urn (sent_id verbatim, colons and all) and a distinctive
  # real token. Hebrew is NFC-EXEMPT — its passage text is asserted byte-equal
  # to the source `# text` line (byte-honesty holds through ConlluParser with
  # no parser change, because the PTNK text ships already in NFC order).
  P43_OPENERS = {
    "classical-armenian-caval" => ["MATT_6.1", "Զգոյշ"],
    "old-french-profiterole" => ["633", "Se il fust vif"],
    "middle-french-profiterole" => %w[30 Morvillier],
    "ottoman-boun" => %w[nes_tn_76 Musahabeme],
    "ottoman-dudu" => %w[kan_1013 güderleridi],
    "greek-ptnk" => ["Septuagint-Genesis-19:1-grc", "ἄγγελοι"],
    "akkadian-riao" => %w[Q006048-1 Aššur-dan],
    "akkadian-pisandub" => %w[babylon7_amel-marduk_1_01 KÁ-DINGIR-RA-KI],
    "coptic-bohairic" => %w[bohairic_mark-bohairic_Mark_01_s0001 ⲉⲩⲁⲅⲅⲉⲗⲓⲟⲛ],
    "egyptian-pc" => %w[PT_Sethe_23_16a_Unas Wśr]
  }.freeze

  def test_p43_wave_round_trips_each_fixture
    adapter = Nabu::Adapters::UniversalDependencies.new
    by_slug = adapter.discover(FIXTURES)
                     .select { |ref| P43_WAVE.key?(ref.metadata["treebank"]) }
                     .to_h { |ref| [ref.metadata["treebank"], adapter.parse(ref)] }

    P43_WAVE.each do |slug, (_repo, language, _class)|
      document = by_slug.fetch(slug)
      assert_equal 50, document.size, "#{slug} must parse 50 sentence blocks"
      assert_equal language, document.language, slug
    end

    P43_OPENERS.each do |slug, (sent_id, token)|
      document = by_slug.fetch(slug)
      opening = document.passages.first
      assert_equal "#{document.urn}:#{sent_id}", opening.urn, slug
      assert_includes opening.text, token, slug
    end

    # Hebrew PTNK (hbo) — NFC-exempt, byte-verbatim. The opening passage text
    # must equal the source `# text` line exactly (Masoretic cantillation and
    # combining-mark order preserved).
    hbo_doc = by_slug.fetch("hebrew-ptnk")
    hbo = hbo_doc.passages.first
    assert_equal "#{hbo_doc.urn}:Masoretic-Genesis-19:1-hbo", hbo.urn
    assert_equal first_source_text("hebrew-ptnk"), hbo.text
    assert hbo.text.valid_encoding?, "hbo text must be well-formed UTF-8"
  end

  # --- registration + license pins (P45-1, the Romance pack) ---------------
  #
  # The three treebanks of the Romance pack (licenses read verbatim from each
  # repo's LICENSE.txt/README on 2026-07-25): two new Latin lanes — LLCT (Late
  # Latin charters, Tuscany AD 774–897) and UDante (Dante's literary Medieval
  # Latin) — and the library's first ro lane (UAIC-RoDia Old Romanian /
  # nonstandard registers, Alba Iulia New Testament 1648 &c under UD's one
  # modern `ro` tag — the IcePaHC/RNC diachronic honesty). The fourth Romance
  # survey candidate, Old French PROFITEROLE, landed at P43-1 already (its
  # license fork has an open upstream ask) — pinned above, not re-registered here.
  # NB: UDante's grant CONFLICTS (LICENSE.txt BY-SA 4.0 vs README BY-NC-SA
  # 3.0) — the PROFITEROLE fork shape exactly, conservative nc ruling.
  P45_WAVE = {
    "latin-llct" => %w[UD_Latin-LLCT lat attribution],
    "latin-udante" => %w[UD_Latin-UDante lat nc],
    "romanian-nonstandard" => %w[UD_Romanian-Nonstandard ro attribution]
  }.freeze

  P45_LICENSE_STRINGS = {
    "latin-llct" => "CC BY-SA 4.0",
    "latin-udante" => "CC BY-NC-SA 3.0",
    "romanian-nonstandard" => "CC BY-SA 4.0"
  }.freeze

  def test_p45_wave_registers_repo_language_license_class_and_string
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    P45_WAVE.each do |slug, (repo, language, license_class)|
      entry = treebanks.fetch(slug)
      assert_equal "https://github.com/UniversalDependencies/#{repo}", entry[:repo], slug
      assert_equal language, entry[:language], slug
      assert_equal license_class, entry[:license_class], slug
      assert_equal P45_LICENSE_STRINGS.fetch(slug), entry[:license], slug
    end
  end

  # Round-trip each Romance-pack fixture: 50 sentence blocks, the declared
  # language, the opening passage urn (sent_id verbatim) and a distinctive real
  # token; the license_class rides through parse to Document#license_override.
  # UDante's head-50 carries 7 MWT range lines (first: `2-3 quare` → qua + re,
  # sent DVE-19) — the ITTB essetque machinery on a third Latin treebank.
  P45_OPENERS = {
    "latin-llct" => %w[test-s1 Karolus],
    "latin-udante" => %w[DVE-1 eloquentie],
    "romanian-nonstandard" => %w[test-1 LEAGEA]
  }.freeze

  def test_p45_wave_round_trips_each_fixture
    adapter = Nabu::Adapters::UniversalDependencies.new
    by_slug = adapter.discover(FIXTURES)
                     .select { |ref| P45_WAVE.key?(ref.metadata["treebank"]) }
                     .to_h { |ref| [ref.metadata["treebank"], adapter.parse(ref)] }

    P45_WAVE.each do |slug, (_repo, language, license_class)|
      document = by_slug.fetch(slug)
      assert_equal 50, document.size, "#{slug} must parse 50 sentence blocks"
      assert_equal language, document.language, slug
      assert_equal license_class, document.license_override, slug
    end

    P45_OPENERS.each do |slug, (sent_id, token)|
      opening = by_slug.fetch(slug).passages.first
      assert_equal "#{by_slug.fetch(slug).urn}:#{sent_id}", opening.urn, slug
      assert_includes opening.text, token, slug
    end

    # The first MWT sentence of UDante's head-50 must parse (2-3 quare).
    mwt = by_slug.fetch("latin-udante").passages.find { |p| p.urn.end_with?(":DVE-19") }
    refute_nil mwt, "the first MWT sentence of the UDante head-50 must parse"

    # The SOURCE class is unchanged — the most-restrictive present stays nc.
    assert_equal "nc", Nabu::Adapters::UniversalDependencies.manifest.license_class
  end

  # P77-3: Old Italian — the Commedia treebank (romance2 survey; license
  # verified 2026-08-13, BY-SA both grants, no fork). UD's one-tag
  # practice files it under `it` (recorded on the entry).
  def test_p77_italian_old_registers_and_round_trips
    entry = Nabu::Adapters::UniversalDependencies::TREEBANKS.fetch("italian-old")
    assert_equal "https://github.com/UniversalDependencies/UD_Italian-Old", entry[:repo]
    assert_equal "it", entry[:language]
    assert_equal "attribution", entry[:license_class]
    assert_equal "CC BY-SA 4.0", entry[:license]

    adapter = Nabu::Adapters::UniversalDependencies.new
    ref = adapter.discover(FIXTURES).find { |r| r.metadata["treebank"] == "italian-old" }
    refute_nil ref, "the italian-old fixture must be discovered"
    document = adapter.parse(ref)
    assert_equal 50, document.size, "50 sentence blocks"
    assert_equal "it", document.language
    assert_equal "attribution", document.license_override
    opening = document.passages.first
    assert_equal "#{document.urn}:OldItalian_Dante_Inferno-1110", opening.urn
    assert_includes opening.text, "Tizio"
  end

  # P117-5 (the americas axis): the two colonial Tupí-Guaraní treebanks of
  # TuLaR — Tupinambá (Jesuit catechisms, Anchieta, the Camarão letters;
  # Gerardi's phonemic normalization) and Old Guaraní (Montoya, Restivo).
  # LICENSE.txt verbatim BY-SA 4.0 for both (read 2026-10-11) →
  # attribution; languages as UD files them (tpn, gn).
  def test_p117_colonial_tupi_guarani_pair_registers_and_round_trips
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    adapter = Nabu::Adapters::UniversalDependencies.new
    {
      "tupinamba-tudet" => ["https://github.com/UniversalDependencies/UD_Tupinamba-TuDeT", "tpn", 50],
      "guarani-oldtudet" => ["https://github.com/UniversalDependencies/UD_Guarani-OldTuDeT", "gn", 59]
    }.each do |slug, (repo, language, sentences)|
      assert_equal [repo, language, "CC BY-SA 4.0", "attribution"],
                   treebanks.fetch(slug).values_at(:repo, :language, :license, :license_class)
      ref = adapter.discover(FIXTURES).find { |r| r.metadata["treebank"] == slug } || flunk("#{slug} fixture")
      document = adapter.parse(ref)
      assert_equal sentences, document.size, "#{slug}: sentence blocks"
      assert_equal language, document.language
      assert_equal "attribution", document.license_override
    end
    tpn = adapter.parse(adapter.discover(FIXTURES).find { |r| r.metadata["treebank"] == "tupinamba-tudet" })
    assert_equal "urn:nabu:ud:tupinamba-tudet:tpn_tudet-ud-test-head50:0011.01", tpn.passages.first.urn
    assert tpn.passages.first.text.start_with?("Mokõj ojoirunɨk , oito , ʔara sɨkeme")
  end

  # UD_Phrygian-KUL: the Phrygian epigraphic corpus (Old, Middle and New
  # Phrygian, Trismegistos ids per token). LICENSE.txt verbatim BY-SA 4.0
  # and README metadata agree (read 2026-10-18) → attribution; language
  # `xpg` as UD files it. The fixture pins the first 50 of 203 blocks.
  def test_phrygian_kul_registers_and_round_trips
    treebank = Nabu::Adapters::UniversalDependencies::TREEBANKS.fetch("phrygian-kul")
    assert_equal ["https://github.com/UniversalDependencies/UD_Phrygian-KUL", "xpg", "CC BY-SA 4.0", "attribution"],
                 treebank.values_at(:repo, :language, :license, :license_class)
    adapter = Nabu::Adapters::UniversalDependencies.new
    ref = adapter.discover(FIXTURES).find { |r| r.metadata["treebank"] == "phrygian-kul" } || flunk("phrygian fixture")
    document = adapter.parse(ref)
    assert_equal 50, document.size, "sentence blocks in the head-50 trim"
    assert_equal "xpg", document.language
    assert_equal "attribution", document.license_override
    first = document.passages.first
    assert_equal "urn:nabu:ud:phrygian-kul:xpg_kul-ud-test-head50:TM756906-1", first.urn
    assert_equal "ates arkiaevais akenanogavos midai lavagtaei vanaktei edaes", first.text
  end

  # UD_Old_Georgian-GLC: 151 sentences sampled from the Old Georgian
  # Language Corpus (Lobzhanidze, Ilia State University), test split only,
  # Mkhedruli text with a `# translit` comment per sentence. LICENSE.txt
  # verbatim BY-SA 4.0 and README metadata agree (read 2026-10-21) →
  # attribution; language `oge` as UD files it. Fixture: first 20 blocks.
  def test_old_georgian_glc_registers_and_round_trips
    treebank = Nabu::Adapters::UniversalDependencies::TREEBANKS.fetch("old-georgian-glc")
    assert_equal ["https://github.com/UniversalDependencies/UD_Old_Georgian-GLC", "oge", "CC BY-SA 4.0", "attribution"],
                 treebank.values_at(:repo, :language, :license, :license_class)
    adapter = Nabu::Adapters::UniversalDependencies.new
    document = adapter.parse(ud_ref("urn:nabu:ud:old-georgian-glc:oge_glc-ud-test-head20"))
    assert_equal 20, document.size, "sentence blocks in the head-20 trim"
    assert_equal "oge", document.language
    assert_equal "attribution", document.license_override
    assert_equal %w[fiction], document.metadata["genres"], "the README Genre line"
    first = document.passages.first
    assert_equal "urn:nabu:ud:old-georgian-glc:oge_glc-ud-test-head20:OGLC_00001", first.urn
    assert first.text.start_with?("თითოეულნი ჩუენ შორისთა საქმეთაგანნი"), first.text
  end

  # UD_Middle_Armenian-ArmTDP: the Middle Armenian slice of ArmTDP v3.0
  # (Yerevan State University), test split only in the v2.18 release —
  # 27 sentences in two newdoc runs (a law code, a medical treatise).
  # LICENSE.txt verbatim BY-SA 4.0 and README metadata agree (read
  # 2026-10-21) → attribution; language `axm`. Fixture: the whole file.
  def test_middle_armenian_armtdp_registers_and_round_trips
    treebank = Nabu::Adapters::UniversalDependencies::TREEBANKS.fetch("middle-armenian-armtdp")
    assert_equal ["https://github.com/UniversalDependencies/UD_Middle_Armenian-ArmTDP", "axm", "CC BY-SA 4.0",
                  "attribution"], treebank.values_at(:repo, :language, :license, :license_class)
    adapter = Nabu::Adapters::UniversalDependencies.new
    document = adapter.parse(ud_ref("urn:nabu:ud:middle-armenian-armtdp:axm_armtdp-ud-test"))
    assert_equal 27, document.size, "every sentence of the released test split"
    assert_equal "axm", document.language
    assert_equal "attribution", document.license_override
    assert_equal %w[legal medical], document.metadata["genres"], "the README Genre line"
    first = document.passages.first
    assert_equal "urn:nabu:ud:middle-armenian-armtdp:axm_armtdp-ud-test:legal-00AA-00010IDB", first.urn
    assert first.text.start_with?("Չէ իրավունք որ թագաւոր անպսակ"), first.text
    # The `# doc_title` work titles (opening each newdoc run beside its id)
    # ride every sentence of their run as the "title" annotation.
    assert_equal %w[Դատաստանագիրք legal-00AA], first.annotations.values_at("title", "newdoc_id")
    medical = document.passages.find { |p| p.annotations["newdoc_id"] == "medical-00AB" } || flunk("medical run")
    assert_equal "Քննութիւն բնութեան մարդոյ եւ նորին ցաւոց (Դուռն վասն օձից խայթելոյն նշանացն)",
                 medical.annotations["title"]
    assert_equal "Դատաստանագիրք", document.passages[1].annotations["title"], "document-scoped, not block-scoped"
  end

  # The UD v2.19 bundle (released 2026-11-15; every fact read at the r2.19
  # tag 2026-11-16): six treebanks, all test split only except CronOc
  # (train/dev/test). slug => [repo, language, license, license_class,
  # fixture urn, blocks in the fixture, README Genre line, opening sent_id,
  # opening text prefix]. OGLauRo's grants FORK (LICENSE.txt BY-SA 4.0 vs
  # README metadata BY-NC-SA 4.0) — the PROFITEROLE/UDante conservative nc
  # ruling; the other five agree on BY-SA 4.0 → attribution. Languages:
  # UD's own tags, with pi/ae carried as the library's 639-3 pli/ave lanes
  # (the sa → san precedent); MidGLauRo is Middle Georgian filed by UD
  # under oge (the RNC-under-orv one-tag precedent).
  UD_219 = {
    "old-georgian-oglauro" => ["UD_Old_Georgian-OGLauRo", "oge", "CC BY-NC-SA 4.0", "nc",
                               "oge_oglauro-ud-test-head20", 20, %w[bible], "Ezra_1_1",
                               "პირველსა მას წელსა კჳროს მეფისა სპარსთაჲსა"],
    "old-georgian-midglauro" => ["UD_Old_Georgian-MidGLauRo", "oge", "CC BY-SA 4.0", "attribution",
                                 "oge_midglauro-ud-test-head20", 20, %w[fiction], "amirandarejaniani_5_1",
                                 "ისმენდი, მეფეთ-მეფეო, ცხოვნდი უკუნისამდე!"],
    "pali-palicanon" => ["UD_Pali-PaliCanon", "pli", "CC BY-SA 4.0", "attribution",
                         "pi_palicanon-ud-test-head20", 20, %w[nonfiction], "dn14:1.4.1",
                         "Ito so bhikkhave ekanavutikappe yaṃ vipassī bhagavā"],
    "tangut-mica" => ["UD_Tangut-MiCA", "txg", "CC BY-SA 4.0", "attribution",
                      "txg_mica-ud-test-head20", 20, %w[nonfiction poetry], "lotus_sutra_0001",
                      "𗤓𗹙𗤻𗑗𗖰𗚩𗯨𗙏𘝯𘋢𗥤𗫡𘗠𘄿。"],
    "old-occitan-cronoc" => ["UD_Old_Occitan-CronOc", "pro", "CC BY-SA 4.0", "attribution",
                             "pro_cronoc-ud-test-head20", 20, %w[fiction], "13th_Lagrasse_1397",
                             "e encara mays Borrelh cuiec a Rotlan tolre"],
    "avestan-old" => ["UD_Avestan-Old", "ave", "CC BY-SA 4.0", "attribution",
                      "ae_old-ud-test", 24, %w[poetry], "GY28.0.0",
                      "yānīm. manō. yānīm. vacō. yānīm."]
  }.freeze

  def test_ud_219_bundle_registers_and_round_trips_all_six
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    adapter = Nabu::Adapters::UniversalDependencies.new
    UD_219.each do |slug, (repo, language, license, license_class, stem, blocks, genres, sent_id, opening)|
      assert_equal ["https://github.com/UniversalDependencies/#{repo}", language, license, license_class],
                   treebanks.fetch(slug).values_at(:repo, :language, :license, :license_class), slug
      urn = "urn:nabu:ud:#{slug}:#{stem}"
      document = adapter.parse(ud_ref(urn))
      assert_equal blocks, document.size, "#{slug}: sentence blocks in the fixture"
      assert_equal language, document.language, slug
      assert_equal license_class, document.license_override, slug
      assert_equal genres, document.metadata["genres"], "#{slug}: the README Genre line"
      first = document.passages.first
      assert_equal "#{urn}:#{sent_id}", first.urn, slug
      assert first.text.start_with?(Nabu::Normalize.nfc(opening)), "#{slug}: #{first.text}"
    end
    assert_equal "nc", Nabu::Adapters::UniversalDependencies.manifest.license_class
  end

  # The translation comments already on the ConlluParser whitelist ride
  # through: MiCA's `# text_en` and the Avestan `# translation`. Pali's MWT
  # compounds (ekanavutikappe → ekanavuti + kappe) split like the ITTB
  # essetque case. (OGLauRo's gk_text/arm_text parallels and MiCA's
  # text_lzh are NOT on the whitelist — declared coarseness on the entries.)
  def test_ud_219_translations_and_mwt_ride_through
    adapter = Nabu::Adapters::UniversalDependencies.new
    lotus = adapter.parse(ud_ref("urn:nabu:ud:tangut-mica:txg_mica-ud-test-head20")).passages.first
    assert_equal "The Universal Gate of World-Voice-Perceiver Bodhisattva",
                 lotus.annotations.dig("translations", "text_en")

    gatha = adapter.parse(ud_ref("urn:nabu:ud:avestan-old:ae_old-ud-test")).passages.first
    assert gatha.annotations.dig("translations", "translation").start_with?("The thought to request")

    pali = adapter.parse(ud_ref("urn:nabu:ud:pali-palicanon:pi_palicanon-ud-test-head20")).passages.first
    forms = pali.annotations["tokens"].map { |token| token["form"] }
    assert_includes forms, "ekanavuti"
    assert_includes forms, "kappe"
  end

  # The four historical v2.19 newcomers (facts read at the r2.19 tag
  # 2026-11-26), all test split only, all LICENSE.txt + README metadata
  # agreeing on CC BY-SA 4.0 → attribution. Same tuple shape as UD_219.
  # Languages are UD's own file prefixes, carried verbatim: pra (the 639-2
  # Prakrit collective — Ashokan edicts), mnc, sv (Modern Swedish 1526–1880,
  # today only the 1526 New Testament's Mark) and uk (Ukrainian in the
  # Zhelekhivka orthography). Prakrit and Manchu are WHOLE files; Ukrainian
  # is the first five blocks of each of its three newdoc runs.
  UD_219_HISTORICAL = {
    "prakrit-dipi" => ["UD_Prakrit-DIPI", "pra", "CC BY-SA 4.0", "attribution",
                       "pra_dipi-ud-test", 84, %w[nonfiction news], "girnar-1-1",
                       "iyaṃ dhaṃma-lipī Devānaṃpriyena Priyadasinā rāña lekhāpitā"],
    "manchu-gdud" => ["UD_Manchu-GDUD", "mnc", "CC BY-SA 4.0", "attribution",
                      "mnc_gdud-ud-test", 81, %w[grammar-examples], "Manchu_grammar_1",
                      "bi tere niyalma emgi gene-he"],
    "swedish-modern" => ["UD_Swedish-Modern", "sv", "CC BY-SA 4.0", "attribution",
                         "sv_modern-ud-test-head20", 20, %w[bible], "swedish-modern-nt1526-1",
                         "Första Capitel."],
    "ukrainian-zhelekhivka" => ["UD_Ukrainian-Zhelekhivka", "uk", "CC BY-SA 4.0", "attribution",
                                "uk_zhelekhivka-ud-test-slices", 15, %w[news],
                                "Vischovannja_pro_XX_vik_1892-1", "Віщовання про XX. вік."]
  }.freeze

  def test_ud_219_historical_four_register_and_round_trip
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    adapter = Nabu::Adapters::UniversalDependencies.new
    UD_219_HISTORICAL.each do |slug, (repo, language, license, license_class, stem, blocks, genres, sent_id, opening)|
      assert_equal ["https://github.com/UniversalDependencies/#{repo}", language, license, license_class],
                   treebanks.fetch(slug).values_at(:repo, :language, :license, :license_class), slug
      urn = "urn:nabu:ud:#{slug}:#{stem}"
      document = adapter.parse(ud_ref(urn))
      assert_equal blocks, document.size, "#{slug}: sentence blocks in the fixture"
      assert_equal language, document.language, slug
      assert_equal license_class, document.license_override, slug
      assert_equal genres, document.metadata["genres"], "#{slug}: the README Genre line"
      first = document.passages.first
      assert_equal "#{urn}:#{sent_id}", first.urn, slug
      assert first.text.start_with?(Nabu::Normalize.nfc(opening)), "#{slug}: #{first.text}"
    end
  end

  # Five historical treebanks of release 2.19 the earlier passes left out
  # (facts read at the r2.19 tag 2026-12-12; each master is the tag plus an
  # eval.log only). Every LICENSE.txt is the identical BY-SA 4.0 grant and
  # every README metadata says `License: CC BY-SA 4.0` → attribution. All
  # test split only except CorAG (train/dev/test). Same tuple shape as
  # UD_219. Languages: UD's file prefixes, sa carried as san (the
  # sanskrit-vedic precedent). CorAG's fixture is the first two blocks of
  # each of its seven texts; the other four are head-20 trims.
  UD_219_RIDERS = {
    "umbrian-ikuvina" => ["UD_Umbrian-IKUVINA", "xum", "CC BY-SA 4.0", "attribution",
                          "xum_ikuvina-ud-test-head20", 20, %w[nonfiction], "IKUVINA-I-1",
                          "este persklum aves anzeriates enetu pernaies pusnaes"],
    "old-occitan-corag" => ["UD_Old_Occitan-CorAG", "pro", "CC BY-SA 4.0", "attribution",
                            "pro_corag-ud-test-slices", 14, %w[legal], "1214-1342_Deux_1_1_7_115_5",
                            "loquau mort sens heretey, sa molher esposet"],
    "old-french-altm" => ["UD_Old_French-ALTM", "fro", "CC BY-SA 4.0", "attribution",
                          "fro_altm-ud-test-head20", 20, %w[legal], "1314_Atir_1_1_1_1_1",
                          "Premierement, l' en doit savoir que un homme"],
    "middle-french-altm" => ["UD_Middle_French-ALTM", "frm", "CC BY-SA 4.0", "attribution",
                             "frm_altm-ud-test-head20", 20, %w[legal], "1425_Style_1_1_1_1_1",
                             "Il est à noter que l' en ne plaide"],
    "sanskrit-ufal" => ["UD_Sanskrit-UFAL", "san", "CC BY-SA 4.0", "attribution",
                        "sa_ufal-ud-test-head20", 20, %w[fiction], "panc0.s1",
                        "पञ्चतन्त्रम् कथामुखम्"]
  }.freeze

  def test_ud_219_riders_register_and_round_trip
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    adapter = Nabu::Adapters::UniversalDependencies.new
    UD_219_RIDERS.each do |slug, (repo, language, license, license_class, stem, blocks, genres, sent_id, opening)|
      assert_equal ["https://github.com/UniversalDependencies/#{repo}", language, license, license_class],
                   treebanks.fetch(slug).values_at(:repo, :language, :license, :license_class), slug
      urn = "urn:nabu:ud:#{slug}:#{stem}"
      document = adapter.parse(ud_ref(urn))
      assert_equal blocks, document.size, "#{slug}: sentence blocks in the fixture"
      assert_equal language, document.language, slug
      assert_equal license_class, document.license_override, slug
      assert_equal genres, document.metadata["genres"], "#{slug}: the README Genre line"
      first = document.passages.first
      assert_equal "#{urn}:#{sent_id}", first.urn, slug
      assert first.text.start_with?(Nabu::Normalize.nfc(opening)), "#{slug}: #{first.text}"
    end
  end

  # What rides from the riders: the Pañcatantra's transliteration (`#
  # translit`, a READING_COMMENTS key) and the MWT splits of the Umbrian
  # enclitic chains and the Sanskrit sandhi compounds.
  def test_ud_219_riders_layers_ride_through
    adapter = Nabu::Adapters::UniversalDependencies.new
    sanskrit = adapter.parse(ud_ref("urn:nabu:ud:sanskrit-ufal:sa_ufal-ud-test-head20")).passages
    assert_equal "pañcatantram kathāmukham", sanskrit.first.annotations["translit"]
    compound = sanskrit.find { |passage| passage.urn.end_with?(":panc0.s2b") } || flunk("panc0.s2b")
    assert_equal [%w[1-2 महाकविभ्यो], %w[1 महा], %w[2 कविभ्यो]],
                 compound.annotations["tokens"].first(3).map { |token| token.values_at("id", "form") },
                 "the compound is the MWT range, its members the words"

    umbrian = adapter.parse(ud_ref("urn:nabu:ud:umbrian-ikuvina:xum_ikuvina-ud-test-head20")).passages
    split = umbrian.find { |passage| passage.text.include?("preveres") } || flunk("preveres")
    assert_equal [%w[1-2 preveres], %w[1 pre], %w[2 veres]],
                 split.annotations["tokens"].first(3).map { |token| token.values_at("id", "form") },
                 "the postposed pre- (ablative + case marker) splits off as its own word"
  end

  # UD_Latin-CIRCSE: Seneca's four tragedies and Tacitus' Germania, LASLA's
  # tokens, lemmas and morphology with CIRCSE's hand-made trees. One split
  # file mixes the five texts; the sent_id names each (the same-sentence
  # identity and the dating lane read it). The dramatic `# speaker`
  # comment is not whitelisted.
  def test_latin_circse_registers_and_round_trips
    treebank = Nabu::Adapters::UniversalDependencies::TREEBANKS.fetch("latin-circse")
    assert_equal ["https://github.com/UniversalDependencies/UD_Latin-CIRCSE", "lat", "CC BY-SA 4.0", "attribution"],
                 treebank.values_at(:repo, :language, :license, :license_class)
    urn = "urn:nabu:ud:latin-circse:la_circse-ud-test-slices"
    document = Nabu::Adapters::UniversalDependencies.new.parse(ud_ref(urn))
    assert_equal 15, document.size, "three sentence blocks of each of the five texts"
    assert_equal "lat", document.language
    assert_equal "attribution", document.license_override
    assert_equal %w[fiction poetry], document.metadata["genres"]
    assert_equal %w[Latin_SenecaYounger_HercF_poetry Latin_SenecaYounger_Ag_poetry TacGerma-Q-01
                    Latin_SenecaYounger_Oedip_poetry SenPhoen-P-17],
                 document.passages.map { |passage| passage.urn.split(":").last.sub(/[-_]\d+\z/, "") }.uniq
    first = document.passages.first
    assert_equal "#{urn}:Latin_SenecaYounger_HercF_poetry-307", first.urn
    assert first.text.start_with?("postquam est ad oras Taenari uentum"), first.text
    assert_equal %w[postquam postquam SCONJ], first.annotations["tokens"].first.values_at("form", "lemma", "upos")
    refute first.annotations.key?("speaker"), "the speaker attribution is not a whitelisted comment"
  end

  # UD_Japanese-Modern: six articles of the Meiroku zasshi (1874–1875)
  # from NINJAL's Corpus of Historical Japanese, BCCWJ-DepPara annotation
  # converted to UD; test split only. Its README is README.txt (the TDT
  # shape), its licence CC BY-NC-ND 3.0 (LICENSE.txt and README agree) →
  # nc. Language: UD's `ja` carried as the registry anchor `jpn`.
  def test_japanese_modern_registers_and_round_trips
    treebank = Nabu::Adapters::UniversalDependencies::TREEBANKS.fetch("japanese-modern")
    assert_equal ["https://github.com/UniversalDependencies/UD_Japanese-Modern", "jpn", "CC BY-NC-ND 3.0", "nc"],
                 treebank.values_at(:repo, :language, :license, :license_class)
    urn = "urn:nabu:ud:japanese-modern:ja_modern-ud-test-slices"
    document = Nabu::Adapters::UniversalDependencies.new.parse(ud_ref(urn))
    assert_equal 18, document.size, "the first three sentence blocks of each of the six articles"
    assert_equal "jpn", document.language
    assert_equal "nc", document.license_override
    assert_equal %w[nonfiction], document.metadata["genres"], "the README.txt Genre line"
    assert_equal((1..6).map { |article| "#{article}-o_yo" },
                 document.passages.map { |passage| passage.urn.split(":").last.sub(/-\d+\z/, "") }.uniq)
    title = document.passages[1]
    assert_equal "#{urn}:1-o_yo-2", title.urn
    assert_equal "洋字を以て國語を書するの論", title.text, "Nishi Amane's essay of the first issue, kyūjitai kept"
    assert_equal %w[以 以つ VERB 動詞-一般], title.annotations["tokens"][2].values_at("form", "lemma", "upos", "xpos")
  end

  # The Uralic treebanks of release 2.19 (every fact read at the r2.19 tag;
  # each master is the tag plus eval.log commits, TDT's README.txt prose
  # aside): slug => [repo, language, license, license_class, fixture stem,
  # blocks, README genres, first sent_id, opening of its text]. Languages
  # are UD's own prefixes, each a registry anchor (fi, et, hu by the
  # two-letter alias; the rest by identity).
  URALIC = {
    "finnish-tdt" => ["UD_Finnish-TDT", "fi", "CC BY-SA 4.0", "attribution", "fi_tdt-ud-test-head20", 20,
                      %w[news wiki blog legal fiction grammar-examples], "b104.1", "Taas teatteriin"],
    "finnish-ftb" => ["UD_Finnish-FTB", "fi", "CC BY 4.0", "attribution", "fi_ftb-ud-test-head20", 20,
                      %w[grammar-examples], "g5il0-7", "kun sais tän groban kuntoon"],
    "finnish-ood" => ["UD_Finnish-OOD", "fi", "CC BY-SA 4.0", "attribution", "fi_ood-ud-test-head20", 20,
                      %w[medical web social poetry], "cl001.1", "pitkävuoro"],
    "finnish-pud" => ["UD_Finnish-PUD", "fi", "CC BY-SA 4.0", "attribution", "fi_pud-ud-test-head20", 20,
                      %w[news wiki], "n01001011", "”Vaikka Yhdysvaltojen siirtyminen"],
    "estonian-edt" => ["UD_Estonian-EDT", "et", "CC BY-NC-SA 3.0", "nc", "et_edt-ud-test-head20", 20,
                       %w[fiction news nonfiction academic], "aja_ee199920_1971", "Palju olulisi komponente"],
    "estonian-ewt" => ["UD_Estonian-EWT", "et", "CC BY-NC-SA 4.0", "nc", "et_ewt-ud-test-head20", 20,
                       %w[blog web social], "ewtb1_010703_1", "Tipptennis"],
    "hungarian-szeged" => ["UD_Hungarian-Szeged", "hu", "CC BY-NC-SA 3.0", "nc", "hu_szeged-ud-test-head20", 20,
                           %w[news], "test-1", "Az ezredfordulós szilveszter"],
    "north-sami-giella" => ["UD_North_Sami-Giella", "sme", "CC BY-SA 4.0", "attribution",
                            "sme_giella-ud-test-head20", 20, %w[nonfiction news], "2", "Stueng háliidii ge"],
    "skolt-sami-giellagas" => ["UD_Skolt_Sami-Giellagas", "sms", "CC BY-SA 4.0", "attribution",
                               "sms_giellagas-ud-test-head20", 20, %w[nonfiction news spoken],
                               "NA2_00635_1az::0:39:13", "Ij kuuʹǩǩ leämmaž mieʹccest"],
    "veps-vwt" => ["UD_Veps-VWT", "vep", "CC BY-SA 4.0", "attribution", "vep_vwt-ud-test-head20", 20,
                   %w[grammar-examples], "vepkar_1", "Vepsän mal eläba"],
    "karelian-kkpp" => ["UD_Karelian-KKPP", "krl", "CC BY-SA 4.0", "attribution", "krl_kkpp-ud-test-head20", 20,
                        %w[nonfiction news web], "vepkar-1774.1", "“Kalevala” kuččuu ativoih."],
    "livvi-kkpp" => ["UD_Livvi-KKPP", "olo", "CC BY-SA 4.0", "attribution", "olo_kkpp-ud-test-head20", 20,
                     %w[nonfiction news web], "vepkar-1820.1", "“Karjalan nuorus” Anuksen piiris"],
    "erzya-jr" => ["UD_Erzya-JR", "myv", "CC BY-SA 4.0", "attribution", "myv_jr-ud-test-head20", 20,
                   %w[fiction], "AnoshkinV_ValskenjGudok_1936:0", "Партизантнэ мольсть мельга"],
    "moksha-jr" => ["UD_Moksha-JR", "mdf", "CC BY-SA 4.0", "attribution", "mdf_jr-ud-test-head20", 20,
                    %w[nonfiction news], "MishaninaValentina_LiendenyOchkonyasa_Moksha-1972-No2-pp38-39:11",
                    "Мон седишкада ванондан"],
    "komi-zyrian-lattice" => ["UD_Komi_Zyrian-Lattice", "kpv", "CC BY-SA 4.0", "attribution",
                              "kpv_lattice-ud-test-head20", 20, %w[fiction],
                              "kpv_1-7_Vyl_tujod_1939_09_10_0001.001", "Бур урожай воис таво"],
    "komi-zyrian-ikdp" => ["UD_Komi_Zyrian-IKDP", "kpv", "CC BY-SA 4.0", "attribution",
                           "kpv_ikdp-ud-test-head20", 20, %w[spoken],
                           "kpv_izva19591100-05582_1az-04", "Миян семяын дас морт."],
    "komi-permyak-uh" => ["UD_Komi_Permyak-UH", "koi", "CC BY-SA 4.0", "attribution", "koi_uh-ud-test-head20", 20,
                          %w[fiction], "koi_four_battles.196", "Только ылын веськытлань"],
    "nenets-tundra" => ["UD_Nenets-Tundra", "yrk", "CC BY-SA 4.0", "attribution", "yrk_tundra-ud-test-head20", 20,
                        %w[spoken], "yrk_s_MapTask_001_1", "<p> марядʼ нёʼ сивня"]
  }.freeze

  def test_uralic_treebanks_register_and_round_trip
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    adapter = Nabu::Adapters::UniversalDependencies.new
    URALIC.each do |slug, (repo, language, license, license_class, stem, blocks, genres, sent_id, opening)|
      assert_equal ["https://github.com/UniversalDependencies/#{repo}", language, license, license_class],
                   treebanks.fetch(slug).values_at(:repo, :language, :license, :license_class), slug
      urn = "urn:nabu:ud:#{slug}:#{stem}"
      document = adapter.parse(ud_ref(urn))
      assert_equal blocks, document.size, "#{slug}: sentence blocks in the fixture"
      assert_equal language, document.language, slug
      assert_equal license_class, document.license_override, slug
      assert_equal genres, document.metadata["genres"], "#{slug}: the README Genre line"
      first = document.passages.first
      assert_equal "#{urn}:#{sent_id}", first.urn, slug
      assert first.text.start_with?(Nabu::Normalize.nfc(opening)), "#{slug}: #{first.text}"
    end
  end

  # TDT and PUD ship their machine-readable block in README.txt (TDT's
  # header spelled "--- Machine readable metadata ---"); no README.md
  # beside it, so the Genre line is read from the .txt.
  def test_a_readme_txt_genre_line_rides_when_no_readme_md_exists
    %w[finnish-tdt finnish-pud].each do |slug|
      refute File.exist?(File.join(FIXTURES, slug, "README.md")), slug
      assert File.file?(File.join(FIXTURES, slug, "README.txt")), slug
    end
    adapter = Nabu::Adapters::UniversalDependencies.new
    tdt = adapter.parse(ud_ref("urn:nabu:ud:finnish-tdt:fi_tdt-ud-test-head20"))
    assert_equal %w[news wiki blog legal fiction grammar-examples], tdt.metadata["genres"]
  end

  # What rides from the Uralic treebanks: PUD's and Nenets's English
  # sentence translations (text_en, every block), Nenets's Latin
  # transliteration (translit) and its MapTask doc_title.
  def test_uralic_translations_and_readings_ride_through
    adapter = Nabu::Adapters::UniversalDependencies.new
    pud = adapter.parse(ud_ref("urn:nabu:ud:finnish-pud:fi_pud-ud-test-head20")).passages
    assert(pud.all? { |passage| passage.annotations.dig("translations", "text_en") })

    nenets = adapter.parse(ud_ref("urn:nabu:ud:nenets-tundra:yrk_tundra-ud-test-head20")).passages
    first = nenets.first
    assert first.annotations.dig("translations", "text_en").start_with?("I walked through the gate")
    assert first.annotations["translit"].start_with?("<p> maŕadʔ ńoʔ")
    assert_equal "MapTask_001", first.annotations["title"]
  end

  # What rides from the four: the Ukrainian and Swedish newdoc ids (the
  # dating lane's year source), the Ashokan Leiden-bracketed `# orig`
  # reading and the Prakrit MWT compounds, and Manchu's translations (80
  # `# text[eng]` blocks + one `# text_en`).
  def test_ud_219_historical_layers_ride_through
    adapter = Nabu::Adapters::UniversalDependencies.new
    zhelekhivka = adapter.parse(ud_ref("urn:nabu:ud:ukrainian-zhelekhivka:uk_zhelekhivka-ud-test-slices"))
    assert_equal %w[Vischovannja_pro_XX_vik_1892 Ivan_Rybchyn_Chym_e_Drahomanov_dla_ukrainskoi_molodizhi_1921
                    Stepan_Smal-Stockij_Omelan_Kaluzhnackij_1917],
                 zhelekhivka.passages.map { |passage| passage.annotations["newdoc_id"] }.uniq

    mark = adapter.parse(ud_ref("urn:nabu:ud:swedish-modern:sv_modern-ud-test-head20")).passages.first
    assert_equal "NT1526:MRK [Markus]", mark.annotations["newdoc_id"]

    edict = adapter.parse(ud_ref("urn:nabu:ud:prakrit-dipi:pra_dipi-ud-test")).passages.first
    forms = edict.annotations["tokens"].map { |token| token["form"] }
    assert_includes forms, "dhaṃma"
    assert_includes forms, "lipī"
    assert_equal "iy[aṃ] dhaṃma-lipī Devānaṃpriyena Priyadasinā rāña lekh[ā]pitā", edict.annotations["orig"]

    manchu = adapter.parse(ud_ref("urn:nabu:ud:manchu-gdud:mnc_gdud-ud-test")).passages
    assert_equal(1, manchu.count { |passage| passage.annotations.dig("translations", "text_en") })
    assert_equal(80, manchu.count { |passage| passage.annotations.dig("translations", "text[eng]") })
    assert(manchu.all? { |passage| passage.annotations["translations"] }, "every grammar example is translated")
  end

  # The Romance pack flows through the same unchanged annotation→index
  # plumbing: the two Latin treebanks contribute rows to the ALREADY
  # lemma-indexed lat lane (filtered by urn — latin-ittb/latin-perseus also
  # populate lat), and `ro` becomes a lemma-indexed language (its first
  # occupant; no other source mints ro today).
  def test_fixture_load_produces_p45_lemma_rows_via_existing_plumbing
    catalog = store_test_db
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    source = Nabu::Store::Source.create(
      slug: "ud", name: "Universal Dependencies",
      adapter_class: "Nabu::Adapters::UniversalDependencies", license_class: "nc"
    )
    Nabu::Store::Loader.new(db: catalog, source: source)
                       .load_from(conformance_adapter, workdir: FIXTURES, full: true)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)

    lemmas = LemmaUrnView.of(fulltext, catalog)

    # LLCT: the imperial dating clause of the opening charter — Karolus
    # (Charlemagne), lemmatized to the classicizing Carolus (the charters'
    # non-standard spelling is the corpus's whole point, kept verbatim in the
    # surface form).
    llct_urn = "urn:nabu:ud:latin-llct:la_llct-ud-test-head50:test-s1"
    llct_row = lemmas.where(language: "lat", urn: llct_urn, lemma_raw: "Carolus").first
    refute_nil llct_row, "expected a passage_lemmas row for the lat lemma Carolus"
    assert_includes llct_row[:surface_forms], "Karolus"

    # UDante: De vulgari eloquentia's opening sentence — eloquentia, attested
    # by the medieval-orthography genitive eloquentie.
    udante_urn = "urn:nabu:ud:latin-udante:la_udante-ud-test-head50:DVE-1"
    udante_row = lemmas.where(language: "lat", urn: udante_urn, lemma_raw: "eloquentia").first
    refute_nil udante_row, "expected a passage_lemmas row for the lat lemma eloquentia"
    assert_includes udante_row[:surface_forms], "eloquentie"

    # Romanian: the Alba Iulia New Testament title page — lege "law", attested
    # by the 1648 title-case form LEAGEA.
    assert_operator lemmas.where(language: "ro").count, :>, 0,
                    "the Romanian treebank must contribute passage_lemmas rows"
    ro_urn = "urn:nabu:ud:romanian-nonstandard:ro_nonstandard-ud-test-head50:test-1"
    ro_row = lemmas.where(language: "ro", urn: ro_urn, lemma_raw: "lege").first
    refute_nil ro_row, "expected a passage_lemmas row for the ro lemma lege"
    assert_includes ro_row[:surface_forms], "LEAGEA"
  ensure
    fulltext&.disconnect
  end

  # The first `# text = …` comment of a treebank's fixture file, verbatim
  # (used to pin the hbo byte-honesty assertion against upstream bytes).
  def first_source_text(slug)
    path = Dir.glob(File.join(FIXTURES, slug, "*.conllu")).first
    line = File.foreach(path, mode: "r:UTF-8").find { |l| l.start_with?("# text = ") }
    line.sub(/\A# text = /, "").chomp
  end

  # --- per-treebank license override (P10-4; extended P25-2) ---------------
  #
  # UD's SOURCE class is nc (most-restrictive present, correct for the PROIEL-
  # derived treebanks). The three Old East Slavic treebanks (Birchbark, RNC,
  # Ruthenian), Old Irish DipWBG (P25-2, verbatim "CC BY-SA 4.0") and
  # Hittite HitTB (P31-0, LICENSE.txt verbatim the same BY-SA 4.0 grant) are
  # CC BY-SA 4.0 → attribution: they carry a per-document license_override so
  # the shareable shelf labels them honestly, while the bare treebanks —
  # the four legacy ones plus Old Irish DipSGG (P25-2, verbatim
  # "CC BY-NC-SA 4.0") — inherit the source class nc (override NULL).
  # P31-6: both Perseus treebanks are verbatim CC BY-NC-SA 2.5 Generic
  # (LICENSE.txt + README metadata agree) → NonCommercial → bare, no override
  # (the DipSGG posture).
  # P32-0: both Classical Chinese treebanks carry the BY-SA 4.0 LICENSE.txt
  # grant verbatim → attribution override. NB Kyoto's README metadata says
  # `License: PD` — a real upstream discrepancy, recorded in the fixture
  # README; LICENSE.txt is authoritative (the Ruthenian NOASSERTION
  # precedent: the in-repo grant governs). TueCL's README agrees with its
  # LICENSE.txt.
  # P40-1: Icelandic IcePaHC carries the BY-SA 4.0 grant verbatim (LICENSE.txt
  # + README metadata agree, verified 2026-07-22) → attribution override, the
  # same mechanics; the diachronic-under-`is` honesty is a language note, not
  # a license one.
  OVERRIDE_SLUGS = %w[classical-chinese-kyoto classical-chinese-tuecl hittite-hittb
                      icelandic-icepahc
                      old-east-slavic-birchbark old-east-slavic-rnc
                      old-east-slavic-ruthenian old-irish-dipwbg
                      tupinamba-tudet guarani-oldtudet phrygian-kul
                      old-georgian-glc middle-armenian-armtdp
                      old-georgian-midglauro pali-palicanon tangut-mica
                      old-occitan-cronoc avestan-old
                      prakrit-dipi manchu-gdud swedish-modern ukrainian-zhelekhivka
                      umbrian-ikuvina old-occitan-corag old-french-altm middle-french-altm
                      sanskrit-ufal latin-circse
                      finnish-tdt finnish-ood finnish-pud north-sami-giella skolt-sami-giellagas
                      veps-vwt karelian-kkpp livvi-kkpp erzya-jr moksha-jr
                      komi-zyrian-lattice komi-zyrian-ikdp komi-permyak-uh nenets-tundra].freeze
  BARE_SLUGS = %w[ancient-greek-perseus gothic-proiel greek-proiel latin-ittb latin-perseus
                  sanskrit-vedic old-irish-dipsgg].freeze

  def test_treebanks_map_sets_attribution_only_on_the_by_sa_entries
    treebanks = Nabu::Adapters::UniversalDependencies::TREEBANKS
    OVERRIDE_SLUGS.each do |slug|
      assert_equal "attribution", treebanks.fetch(slug)[:license_class], "#{slug} must be attribution"
      assert_equal "CC BY-SA 4.0", treebanks.fetch(slug)[:license]
    end
    BARE_SLUGS.each do |slug|
      assert_nil treebanks.fetch(slug)[:license_class], "#{slug} must stay bare (source class applies)"
    end
  end

  def test_parse_surfaces_license_override_for_by_sa_and_nil_for_bare
    adapter = Nabu::Adapters::UniversalDependencies.new
    by_slug = adapter.discover(FIXTURES).to_h { |ref| [ref.metadata["treebank"], adapter.parse(ref)] }

    OVERRIDE_SLUGS.each { |slug| assert_equal "attribution", by_slug.fetch(slug).license_override }
    BARE_SLUGS.each { |slug| assert_nil by_slug.fetch(slug).license_override }
  end

  # End-to-end: after a fixture load, documents.license_override reads
  # attribution for the BY-SA treebanks and NULL for the bare ones,
  # while the source class remains nc.
  def test_fixture_load_writes_attribution_override_only_for_the_by_sa_treebanks
    catalog = store_test_db
    source = Nabu::Store::Source.create(
      slug: "ud", name: "Universal Dependencies",
      adapter_class: "Nabu::Adapters::UniversalDependencies", license_class: "nc"
    )
    Nabu::Store::Loader.new(db: catalog, source: source)
                       .load_from(conformance_adapter, workdir: FIXTURES, full: true)

    override_by_slug = Nabu::Store::Document.where(source_id: source.id).all.to_h do |doc|
      [doc.urn.split(":")[3], doc.license_override]
    end
    OVERRIDE_SLUGS.each { |slug| assert_equal "attribution", override_by_slug.fetch(slug) }
    BARE_SLUGS.each { |slug| assert_nil override_by_slug.fetch(slug) }
    assert_equal "nc", source.license_class, "the source class is unchanged"
  end

  # --- discover -----------------------------------------------------------

  def test_discover_finds_exactly_forty_seven_files_sorted_by_urn
    refs = Nabu::Adapters::UniversalDependencies.new.discover(FIXTURES).to_a
    assert_equal EXPECTED_URNS, refs.map(&:id)
  end

  # --- the README Genre line (upstream's own treebank classification) -----

  # Every UD treebank README's machine-readable block carries a `Genre:`
  # line of space-separated UD genre tags (all 36 held treebanks); each
  # document of the treebank carries them verbatim as "genres" (the
  # facet_map genre facet), at document grain — a treebank-level claim.
  def test_the_readme_genre_line_rides_every_document_of_the_treebank
    adapter = Nabu::Adapters::UniversalDependencies.new
    egyptian = adapter.parse(ud_ref("urn:nabu:ud:egyptian-pc:egy_pc-ud-test-head50"))
    assert_equal %w[bible fiction nonfiction government], egyptian.metadata["genres"]
    coptic = adapter.parse(ud_ref("urn:nabu:ud:coptic-bohairic:cop_bohairic-ud-test-head50"))
    assert_equal %w[bible fiction nonfiction], coptic.metadata["genres"],
                 "the README's own spelling of the block header varies; the Genre line does not"
    kyoto = adapter.discover(FIXTURES).select { |ref| ref.metadata["treebank"] == "classical-chinese-kyoto" }
    assert_equal 2, kyoto.size
    assert(kyoto.all? { |ref| adapter.parse(ref).metadata["genres"] == %w[nonfiction poetry] })
  end

  def test_a_treebank_without_a_readme_claims_no_genre
    adapter = Nabu::Adapters::UniversalDependencies.new
    refute adapter.parse(ud_ref("urn:nabu:ud:gothic-proiel:got_proiel-ud-test-head50")).metadata.key?("genres")
  end

  # --- DipSGG's unreleased layer (not-to-release/, granted 2026-10-14) -----

  DIPSGG_DRAFT = "urn:nabu:ud:old-irish-dipsgg:incomplete-head10"
  DIPSGG_RELEASE = "urn:nabu:ud:old-irish-dipsgg:sga_dipsgg-ud-test-head50"

  def ud_ref(urn)
    Nabu::Adapters::UniversalDependencies.new.discover(FIXTURES).find { |ref| ref.id == urn } || flunk("no #{urn}")
  end

  def test_dipsgg_unreleased_layer_is_discovered_and_flagged_only_there
    draft = ud_ref(DIPSGG_DRAFT)
    assert_equal "sga", draft.metadata["language"]
    assert_equal "draft-unproofed", draft.metadata["edition_status"]
    assert_equal "UD_Old_Irish-DipSGG (incomplete-head10, unreleased draft)", draft.metadata["title"]
    assert_nil ud_ref(DIPSGG_RELEASE).metadata["edition_status"]
  end

  def test_an_unreleased_subdir_on_a_treebank_without_the_key_is_ignored
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "old-irish-dipwbg", "not-to-release"))
      FileUtils.cp(File.join(FIXTURES, "old-irish-dipwbg", "sga_dipwbg-ud-test.conllu"),
                   File.join(root, "old-irish-dipwbg", "not-to-release", "x.conllu"))
      assert_empty Nabu::Adapters::UniversalDependencies.new.discover(root).to_a,
                   "only a treebank whose row names an unreleased-layer subdir reads one"
    end
  end

  def test_the_draft_document_carries_the_unproofed_mark_and_the_release_does_not
    adapter = Nabu::Adapters::UniversalDependencies.new
    draft = adapter.parse(ud_ref(DIPSGG_DRAFT))
    assert_equal "draft-unproofed", draft.metadata["edition_status"]
    assert_equal({ "value" => "draft-unproofed", "raw" => "not-to-release" },
                 draft.metadata.dig("facets", "edition_status"))
    assert_equal 10, draft.count
    first = draft.first
    assert_equal "#{DIPSGG_DRAFT}:21", first.urn
    assert_equal ".i. dligeth nimmognama rann", first.text
    refute(first.annotations["tokens"].any? { |t| t.key?("head") || t.key?("deprel") },
           "the unreleased layer has no dependency relations yet")
    assert_equal({}, adapter.parse(ud_ref(DIPSGG_RELEASE)).metadata,
                 "the proofed release stays unmarked (and byte-unchanged)")
  end

  def test_nabu_show_surfaces_the_draft_mark_at_query_time
    catalog = store_test_db
    source = Nabu::Store::Source.create(slug: "ud", name: "Universal Dependencies",
                                        adapter_class: "Nabu::Adapters::UniversalDependencies",
                                        license_class: "nc")
    Nabu::Store::Loader.new(db: catalog, source: source)
                       .load_from(conformance_adapter, workdir: FIXTURES, full: true)
    Nabu::Store::FacetBuilder.refresh_source!(catalog: catalog, slug: "ud")
    show = Nabu::Query::Show.new(catalog: catalog)
    draft = show.run(DIPSGG_DRAFT).facets
    assert_equal([%w[edition_status draft-unproofed]], draft.map { |f| [f.facet, f.value] })
    assert_empty show.run(DIPSGG_RELEASE).facets, "a released document shows no draft mark"
    passage = show.run("#{DIPSGG_DRAFT}:21")
    refute_nil passage
  ensure
    catalog&.disconnect
  end

  def test_discover_sets_source_id_language_treebank_and_absolute_path
    refs = Nabu::Adapters::UniversalDependencies.new.discover(FIXTURES).to_a
    by_urn = refs.to_h { |ref| [ref.id, ref] }

    expected_languages = {
      "urn:nabu:ud:akkadian-pisandub:akk_pisandub-ud-test-head50" => "akk",
      "urn:nabu:ud:akkadian-riao:akk_riao-ud-test-head50" => "akk",
      "urn:nabu:ud:classical-armenian-caval:xcl_caval-ud-test-head50" => "xcl",
      "urn:nabu:ud:coptic-bohairic:cop_bohairic-ud-test-head50" => "cop",
      "urn:nabu:ud:egyptian-pc:egy_pc-ud-test-head50" => "egy",
      "urn:nabu:ud:greek-ptnk:grc_ptnk-ud-test-head50" => "grc",
      "urn:nabu:ud:hebrew-ptnk:hbo_ptnk-ud-test-head50" => "hbo",
      "urn:nabu:ud:middle-french-profiterole:frm_profiterole-ud-test-head50" => "frm",
      "urn:nabu:ud:old-french-profiterole:fro_profiterole-ud-test-head50" => "fro",
      "urn:nabu:ud:ottoman-boun:ota_boun-ud-test-head50" => "ota",
      "urn:nabu:ud:ottoman-dudu:ota_dudu-ud-test-head50" => "ota",
      "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-test-head50" => "grc",
      "urn:nabu:ud:classical-chinese-kyoto:lzh_kyoto-ud-dev-slices" => "lzh",
      "urn:nabu:ud:classical-chinese-kyoto:lzh_kyoto-ud-test-head50" => "lzh",
      "urn:nabu:ud:classical-chinese-tuecl:lzh_tuecl-ud-test-head50" => "lzh",
      "urn:nabu:ud:gothic-proiel:got_proiel-ud-test-head50" => "got",
      "urn:nabu:ud:greek-proiel:grc_proiel-ud-test-head50" => "grc",
      "urn:nabu:ud:hittite-hittb:hit_hittb-ud-test-head50" => "hit",
      "urn:nabu:ud:icelandic-icepahc:is_icepahc-ud-dev-head50" => "is",
      "urn:nabu:ud:japanese-modern:ja_modern-ud-test-slices" => "jpn",
      "urn:nabu:ud:latin-circse:la_circse-ud-test-slices" => "lat",
      "urn:nabu:ud:latin-ittb:la_ittb-ud-test-head50+mwt" => "lat",
      "urn:nabu:ud:latin-llct:la_llct-ud-test-head50" => "lat",
      "urn:nabu:ud:latin-perseus:la_perseus-ud-test-head50" => "lat",
      "urn:nabu:ud:latin-udante:la_udante-ud-test-head50" => "lat",
      "urn:nabu:ud:romanian-nonstandard:ro_nonstandard-ud-test-head50" => "ro",
      "urn:nabu:ud:old-east-slavic-birchbark:orv_birchbark-ud-test-head50" => "orv",
      "urn:nabu:ud:old-east-slavic-rnc:orv_rnc-ud-test-head50" => "orv",
      "urn:nabu:ud:old-east-slavic-ruthenian:orv_ruthenian-ud-test-head50" => "orv",
      "urn:nabu:ud:old-irish-dipsgg:sga_dipsgg-ud-test-head50" => "sga",
      "urn:nabu:ud:old-irish-dipwbg:sga_dipwbg-ud-test" => "sga",
      "urn:nabu:ud:sanskrit-vedic:sa_vedic-ud-test-head50" => "san"
    }
    expected_languages.each do |urn, language|
      ref = by_urn.fetch(urn)
      assert_equal "ud", ref.source_id
      assert_equal language, ref.metadata["language"]
      assert File.absolute_path?(ref.path), "path must be absolute: #{ref.path.inspect}"
      assert File.file?(ref.path), "path must exist: #{ref.path.inspect}"
    end

    got = by_urn.fetch("urn:nabu:ud:gothic-proiel:got_proiel-ud-test-head50")
    assert_equal "gothic-proiel", got.metadata["treebank"]
    assert_equal "UD_Gothic-PROIEL (got_proiel-ud-test-head50)", got.metadata["title"]
  end

  def test_discover_skips_unknown_subdirectories
    Dir.mktmpdir do |root|
      FileUtils.mkdir_p(File.join(root, "gothic-proiel"))
      FileUtils.cp(
        File.join(FIXTURES, "gothic-proiel", "got_proiel-ud-test-head50.conllu"),
        File.join(root, "gothic-proiel")
      )
      # An unregistered treebank on disk must be ignored, not error.
      FileUtils.mkdir_p(File.join(root, "klingon-tng"))
      unknown = "# sent_id = 1\n# text = x\n1\tx\t_\t_\t_\t_\t0\troot\t_\t_\n\n"
      File.write(File.join(root, "klingon-tng", "tlh-ud-test.conllu"), unknown)

      refs = Nabu::Adapters::UniversalDependencies.new.discover(root).to_a
      assert_equal ["urn:nabu:ud:gothic-proiel:got_proiel-ud-test-head50"], refs.map(&:id)
    end
  end

  # --- parse round-trip ---------------------------------------------------

  def test_parse_delegates_to_conllu_parser_and_urn_matches_ref
    adapter = Nabu::Adapters::UniversalDependencies.new
    ref = adapter.discover(FIXTURES).find { |r| r.id.include?("gothic") }
    document = adapter.parse(ref)
    assert_equal ref.id, document.urn
    assert_equal 50, document.size
    assert_equal "got", document.language
  end

  # P31-6 round-trip on the two Perseus fixtures. The Latin head-50 carries
  # exactly one multiword-token range (`5-6 mecum` → `me` + `cum`, sent @66) —
  # the ITTB essetque machinery on a second treebank; the Greek test split has
  # no MWT ranges file-wide (see the fixture README).
  def test_parse_round_trips_the_perseus_fixtures
    adapter = Nabu::Adapters::UniversalDependencies.new
    by_slug = adapter.discover(FIXTURES)
                     .select { |r| r.metadata["treebank"].include?("perseus") }
                     .to_h { |r| [r.metadata["treebank"], adapter.parse(r)] }

    grc = by_slug.fetch("ancient-greek-perseus")
    assert_equal "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-test-head50", grc.urn
    assert_equal 50, grc.size
    assert_equal "grc", grc.language
    opening = grc.passages.first
    assert_equal "#{grc.urn}:tlg0008.tlg001.perseus-grc1.12.tb.xml@197", opening.urn
    assert_includes opening.text, "ζῶσι δὲ καὶ οὗτοι τὸν αὐτὸν τρόπον"

    lat = by_slug.fetch("latin-perseus")
    assert_equal "urn:nabu:ud:latin-perseus:la_perseus-ud-test-head50", lat.urn
    assert_equal 50, lat.size
    assert_equal "lat", lat.language
    mwt = lat.passages.find { |p| p.urn.end_with?(":phi0690.phi003.perseus-lat1.tb.xml@66") }
    refute_nil mwt, "the one MWT sentence of the head-50 must parse"
    assert_includes mwt.text, "animo mecum ante peregi"
  end

  # P32-0 round-trip on the two Classical Chinese fixtures. Neither test
  # split contains any MWT range or empty node file-wide (see the fixture
  # README — Classical Chinese is written character-per-word, no clitic
  # fusion). TueCL's free-form Chinese working-note comments (`# ???…`,
  # bare `# 北方的海里…` lines with no `=`) must ride through ignored —
  # only sent_id/text/source are interpreted by the parser.
  def test_parse_round_trips_the_classical_chinese_fixtures
    adapter = Nabu::Adapters::UniversalDependencies.new
    by_slug = adapter.discover(FIXTURES)
                     .select { |r| r.metadata["treebank"].start_with?("classical-chinese") }
                     .to_h { |r| [r.metadata["treebank"], adapter.parse(r)] }

    kyoto = by_slug.fetch("classical-chinese-kyoto")
    assert_equal "urn:nabu:ud:classical-chinese-kyoto:lzh_kyoto-ud-test-head50", kyoto.urn
    assert_equal 50, kyoto.size
    assert_equal "lzh", kyoto.language
    # The Analects opener (學而篇第一, sent KR1h0004_001_par1_3-7): 學而時習之
    # "to learn and in time practise it" — the head-50 is one newdoc,
    # KR1h0004_001 (論語 book 1).
    opening = kyoto.passages.find { |p| p.urn.end_with?(":KR1h0004_001_par1_3-7") }
    refute_nil opening, "the Analects 學而時習之 sentence must parse"
    assert_equal "學而時習之", opening.text

    tuecl = by_slug.fetch("classical-chinese-tuecl")
    assert_equal "urn:nabu:ud:classical-chinese-tuecl:lzh_tuecl-ud-test-head50", tuecl.urn
    assert_equal 50, tuecl.size
    assert_equal "lzh", tuecl.language
    # Zhuangzi 逍遥游 sentence 1: 北冥有魚 "In the Northern Ocean there is a
    # fish" — its block carries a bare no-`=` Chinese comment line.
    fish = tuecl.passages.first
    assert_equal "#{tuecl.urn}:1", fish.urn
    assert_equal "北冥有魚", fish.text
  end

  # P40-1 round-trip on the Icelandic IcePaHC fixture (the first-50 dev-split
  # trim). Census pins (see the fixture README): 50 sentences / 538 word
  # lines, exactly ONE multiword-token range in the head — `1-2 láttu` →
  # `lát`+`þú`, sent 1250.THETUBROT.NAR-SAG,39.39, the enclitic imperative —
  # so the Latin-ITTB essetque MWT machinery is exercised on a Germanic
  # treebank; no empty nodes. Language `is` (the diachronic-under-one-tag
  # note lives on the TREEBANKS entry).
  def test_parse_round_trips_the_icelandic_icepahc_fixture
    adapter = Nabu::Adapters::UniversalDependencies.new
    ref = adapter.discover(FIXTURES).find { |r| r.metadata["treebank"] == "icelandic-icepahc" }
    icepahc = adapter.parse(ref)

    assert_equal "urn:nabu:ud:icelandic-icepahc:is_icepahc-ud-dev-head50", icepahc.urn
    assert_equal 50, icepahc.size
    assert_equal "is", icepahc.language

    # The saga opener (Þáttr af Þóri, sent 1250.THETUBROT.NAR-SAG,1.1).
    opening = icepahc.passages.first
    assert_equal "#{icepahc.urn}:1250.THETUBROT.NAR-SAG,1.1", opening.urn
    assert_includes opening.text, "Nú fara fyrst sagði hann"

    # The one MWT sentence of the head-50 (láttu → lát + þú) must parse.
    mwt = icepahc.passages.find { |p| p.urn.end_with?(":1250.THETUBROT.NAR-SAG,39.39") }
    refute_nil mwt, "the one MWT sentence of the head-50 must parse"
    assert_equal "láttu mig heyra það.", mwt.text
  end

  # --- lemma plumbing for the orv treebanks (P10-2) -----------------------
  #
  # The acceptance gate: the CoNLL-U LEMMA column of the Old East Slavic
  # treebanks must flow through the UNCHANGED annotation→index plumbing
  # (ConlluParser "tokens"/"lemma"/"form" → Store::Indexer → passage_lemmas),
  # exactly as the existing treebanks do — no orv-specific code path.
  def test_fixture_load_produces_orv_lemma_rows_via_existing_plumbing
    catalog = store_test_db
    fulltext = Nabu::Store.connect_fulltext("sqlite::memory:")
    source = Nabu::Store::Source.create(
      slug: "ud", name: "Universal Dependencies",
      adapter_class: "Nabu::Adapters::UniversalDependencies", license_class: "nc"
    )
    Nabu::Store::Loader.new(db: catalog, source: source)
                       .load_from(conformance_adapter, workdir: FIXTURES, full: true)
    Nabu::Store::Indexer.rebuild!(catalog: catalog, fulltext: fulltext)

    lemmas = LemmaUrnView.of(fulltext, catalog)
    assert_operator lemmas.where(language: "orv").count, :>, 0,
                    "the orv treebanks must contribute passage_lemmas rows"

    # All three orv treebanks contribute (Birchbark, Middle-Russian RNC AND the
    # Ruthenian "prosta mova" added in P13-1b).
    assert_operator lemmas.where(Sequel.like(:urn, "%old-east-slavic-birchbark%")).count, :>, 0
    assert_operator lemmas.where(Sequel.like(:urn, "%old-east-slavic-rnc%")).count, :>, 0
    assert_operator lemmas.where(Sequel.like(:urn, "%old-east-slavic-ruthenian%")).count, :>, 0

    # A specific readable row: the birchbark NOUN lemma росомуха "wolverine"
    # (002-1), attested by the pristine surface form росомꙋха.
    row = lemmas.where(language: "orv", lemma_raw: "росомуха").first
    refute_nil row, "expected a passage_lemmas row for the orv lemma росомуха"
    assert_equal "urn:nabu:ud:old-east-slavic-birchbark:orv_birchbark-ud-test-head50:002-1", row[:urn]
    assert_includes row[:surface_forms], "росомꙋха"

    # And a Ruthenian readable row (P13-1b): the opening NOUN lemma артыкулъ
    # "article" of the Second Lithuanian Statute (StatutVKL1566-1), attested by
    # the pristine uppercase surface form АРТЫКУЛЪ.
    ruthenian_urn = "urn:nabu:ud:old-east-slavic-ruthenian:orv_ruthenian-ud-test-head50:StatutVKL1566-1"
    ruthenian_row = lemmas.where(language: "orv", urn: ruthenian_urn, lemma_raw: "артыкулъ").first
    refute_nil ruthenian_row, "expected a passage_lemmas row for the orv lemma артыкулъ"
    assert_includes ruthenian_row[:surface_forms], "АРТЫКУЛЪ"

    # P25-2: both Old Irish glosses treebanks flow through the same
    # unchanged plumbing — sga becomes a lemma-indexed language. A readable
    # row each: DipSGG gloss 1 "libardaib" lemmatized lebarda ("bookish"),
    # DipWBG gloss 1's airbág ("boasting", surface irbáig).
    assert_operator lemmas.where(language: "sga").count, :>, 0,
                    "the Old Irish treebanks must contribute passage_lemmas rows"
    sgg_row = lemmas.where(language: "sga", lemma_raw: "lebarda").first
    refute_nil sgg_row, "expected a passage_lemmas row for the sga lemma lebarda"
    assert_equal "urn:nabu:ud:old-irish-dipsgg:sga_dipsgg-ud-test-head50:1", sgg_row[:urn]
    assert_includes sgg_row[:surface_forms], "libardaib"
    wbg_row = lemmas.where(language: "sga", lemma_raw: "airbág").first
    refute_nil wbg_row, "expected a passage_lemmas row for the sga lemma airbág"
    assert_equal "urn:nabu:ud:old-irish-dipwbg:sga_dipwbg-ud-test:1", wbg_row[:urn]

    # P31-0: Hittite flows through the same unchanged plumbing — hit becomes
    # a lemma-indexed language. A readable row: Laws §10 (sent_id 5.7, the
    # KBo 6.2 i 16-17 example), verb ḫūnink- "injure", attested by the
    # transliterated surface form ḫu-ú-ni-ik-zi.
    assert_operator lemmas.where(language: "hit").count, :>, 0,
                    "the Hittite treebank must contribute passage_lemmas rows"
    hit_row = lemmas.where(language: "hit", lemma_raw: "ḫūnink-").first
    refute_nil hit_row, "expected a passage_lemmas row for the hit lemma ḫūnink-"
    assert_equal "urn:nabu:ud:hittite-hittb:hit_hittb-ud-test-head50:5.7", hit_row[:urn]
    assert_includes hit_row[:surface_forms], "ḫu-ú-ni-ik-zi"

    # P31-6: the two Perseus treebanks contribute lemma rows to the ALREADY
    # lemma-indexed grc/lat lanes through the same unchanged plumbing (filtered
    # by urn — greek-proiel/latin-ittb also populate those languages). Readable
    # rows: the Athenaeus opener's verb ζάω "live" (surface ζῶσι) and, from the
    # Aeneid MWT sentence (mecum → me + cum), the member-token lemma ego
    # (surface me) — MWT members index like plain words, the ITTB mechanics.
    grc_urn = "urn:nabu:ud:ancient-greek-perseus:grc_perseus-ud-test-head50:" \
              "tlg0008.tlg001.perseus-grc1.12.tb.xml@197"
    grc_row = lemmas.where(language: "grc", urn: grc_urn, lemma_raw: "ζάω").first
    refute_nil grc_row, "expected a passage_lemmas row for the grc lemma ζάω"
    assert_includes grc_row[:surface_forms], "ζῶσι"
    lat_urn = "urn:nabu:ud:latin-perseus:la_perseus-ud-test-head50:" \
              "phi0690.phi003.perseus-lat1.tb.xml@66"
    lat_row = lemmas.where(language: "lat", urn: lat_urn, lemma_raw: "ego").first
    refute_nil lat_row, "expected a passage_lemmas row for the lat lemma ego (MWT member)"
    assert_includes lat_row[:surface_forms], "me"

    # P32-0: both Classical Chinese treebanks flow through the same unchanged
    # plumbing — lzh becomes a lemma-indexed language (its first occupants:
    # no other source mints lzh today). Readable rows: the Analects
    # 學而時習之 verb lemma 學 "study" (Kyoto; lemma = surface, the
    # character-per-word norm) and the Zhuangzi opener's 魚 "fish" (TueCL).
    assert_operator lemmas.where(language: "lzh").count, :>, 0,
                    "the Classical Chinese treebanks must contribute passage_lemmas rows"
    kyoto_urn = "urn:nabu:ud:classical-chinese-kyoto:lzh_kyoto-ud-test-head50:KR1h0004_001_par1_3-7"
    kyoto_row = lemmas.where(language: "lzh", urn: kyoto_urn, lemma_raw: "學").first
    refute_nil kyoto_row, "expected a passage_lemmas row for the lzh lemma 學"
    assert_includes kyoto_row[:surface_forms], "學"
    tuecl_urn = "urn:nabu:ud:classical-chinese-tuecl:lzh_tuecl-ud-test-head50:1"
    tuecl_row = lemmas.where(language: "lzh", urn: tuecl_urn, lemma_raw: "魚").first
    refute_nil tuecl_row, "expected a passage_lemmas row for the lzh lemma 魚"
    assert_includes tuecl_row[:surface_forms], "魚"

    # P40-1: Icelandic IcePaHC flows through the same unchanged plumbing — `is`
    # becomes a lemma-indexed language (its first occupant; no other source
    # mints `is` today). Readable row from the head-50's one MWT sentence
    # (láttu → lát + þú): the member-token lemma láta "let" (surface lát) —
    # MWT members index like plain words, the ITTB/Perseus mechanics.
    assert_operator lemmas.where(language: "is").count, :>, 0,
                    "the Icelandic treebank must contribute passage_lemmas rows"
    icepahc_urn = "urn:nabu:ud:icelandic-icepahc:is_icepahc-ud-dev-head50:1250.THETUBROT.NAR-SAG,39.39"
    icepahc_row = lemmas.where(language: "is", urn: icepahc_urn, lemma_raw: "láta").first
    refute_nil icepahc_row, "expected a passage_lemmas row for the is lemma láta (MWT member)"
    assert_includes icepahc_row[:surface_forms], "lát"
  ensure
    fulltext&.disconnect
  end

  # --- fetch (local git only, no network) ---------------------------------

  def test_fetch_clones_each_treebank_then_pulls_and_returns_report
    Dir.mktmpdir do |root|
      upstreams = seed_upstreams(root)

      workdir = File.join(root, "work")
      adapter = ud_pointing_at(upstreams)

      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_instance_of Time, report.fetched_at

      # Every treebank was cloned into its own subdir.
      upstreams.each_key do |slug|
        assert File.directory?(File.join(workdir, slug, ".git")), "#{slug} must be cloned"
        head = git(upstreams[slug], "rev-parse", "HEAD")
        assert_includes report.notes, "#{slug}=#{head}"
      end

      # sha is the LAST treebank's HEAD; notes carries the whole summary.
      last_slug = upstreams.keys.last
      assert_equal git(upstreams[last_slug], "rev-parse", "HEAD"), report.sha

      # Second call → pull path, still succeeds and reports the same shas.
      assert_equal report.notes, adapter.fetch(workdir).notes
    end
  end

  # P6-3: the FetchReport carries per-repo pins { repo_url => head sha } so the
  # sync path can record one ledger pin per treebank. Keyed by the SAME
  # repo_url the remote probe reads (here the local tmpdirs the test points at).
  def test_fetch_reports_per_repo_pins_keyed_by_repo_url
    Dir.mktmpdir do |root|
      upstreams = seed_upstreams(root)
      adapter = ud_pointing_at(upstreams)

      report = adapter.fetch(File.join(root, "work"))

      expected = upstreams.values.to_h { |upstream| [upstream, git(upstream, "rev-parse", "HEAD")] }
      assert_equal expected, report.repos
      assert_equal report.sha, report.repos.values.last, "sha still pins the last treebank"
    end
  end

  def test_fetch_wraps_shell_failure_in_fetch_error
    Dir.mktmpdir do |root|
      workdir = File.join(root, "work")
      adapter = ud_pointing_at(Hash.new(File.join(root, "does-not-exist")))
      assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
    end
  end

  # --- retention across N repos (P5-2) -------------------------------------
  #
  # UD is the multi-repo shape: the breaker must see the deletions of ALL
  # treebanks before ANY repo merges (a trip in the last repo may not leave
  # the first repo already mutated), and atticked files land under the
  # source-level attic — <workdir>/.attic/<treebank>/<file> — so the
  # adapter's own discover finds them there.
  def test_fetch_guards_deletions_across_all_repos_before_any_merge_and_force_attics
    Dir.mktmpdir do |root|
      slugs = Nabu::Adapters::UniversalDependencies::TREEBANKS.keys
      upstreams = seed_upstreams(root)
      upstreams.each do |slug, upstream|
        File.write(File.join(upstream, "#{slug}.conllu"), conllu_stub(slug))
        git(upstream, "add", ".")
        git(upstream, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "conllu")
      end
      workdir = File.join(root, "work")
      adapter = ud_pointing_at(upstreams)
      adapter.fetch(workdir)

      # First repo gains a file; the LAST FIFTEEN repos each lose their only
      # treebank file. Re-derived at SEVENTY-ONE treebanks (Japanese-Modern
      # after the eighteen Uralic ones): the guard trips on strictly greater,
      # `doomed > 0.2 × ingestible`, so 15 > 0.2 × 71 = 14.2 trips while 14
      # does not — 15 stays the minimum tripping count (11 at fifty-two).
      first = slugs.first
      doomed = slugs.last(15)
      File.write(File.join(upstreams[first], "new.txt"), "new\n")
      git(upstreams[first], "add", ".")
      git(upstreams[first], "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "grow")
      doomed.each do |slug|
        git(upstreams[slug], "rm", "-q", "#{slug}.conllu")
        git(upstreams[slug], "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", "scrap")
      end

      assert_raises(Nabu::SyncAborted) { adapter.fetch(workdir) }
      doomed.each do |slug|
        assert File.file?(File.join(workdir, slug, "#{slug}.conllu")), "no repo merged on a trip"
      end
      refute File.exist?(File.join(workdir, first, "new.txt")),
             "the trip must precede EVERY repo's merge, not just the deleting one"
      refute Dir.exist?(File.join(workdir, ".attic"))

      report = adapter.fetch(workdir, force: true)
      assert_includes report.notes, "atticked 15"
      doomed.each do |slug|
        assert File.file?(File.join(workdir, ".attic", slug, "#{slug}.conllu")),
               "the attic preserves the <treebank>/<file> shape discover expects"
      end
      assert File.file?(File.join(workdir, first, "new.txt"))

      retained = adapter.discover_with_attic(workdir).select { |ref| ref.metadata["retained"] }
      assert_equal doomed.map { |slug| "urn:nabu:ud:#{slug}:#{slug}" }.sort, retained.map(&:id).sort
    end
  end

  # --- registry round-trip ------------------------------------------------

  def test_registry_resolves_ud_and_manifest_agrees
    registry = Nabu::SourceRegistry.load(File.expand_path("../../config/sources", __dir__))
    entry = registry["ud"]
    refute_nil entry, "ud must be registered in config/sources/"
    assert_equal Nabu::Adapters::UniversalDependencies, entry.adapter_class
    assert_equal "ud", entry.manifest.id
    assert_equal Nabu::Adapters::UniversalDependencies.manifest, entry.manifest
  end

  # --- the Kyoto↔Kanripo crosswalk rider (P33-3) ---------------------------

  def test_declares_the_kyoto_kanripo_crosswalk_reference_producer
    assert Nabu::Adapters::UniversalDependencies.reference_edges?,
           "the Kyoto treebank's own Kanripo newdoc ids mint kind=reference edges after each sync"
    producer = Nabu::Adapters::UniversalDependencies.reference_producer(catalog: nil, journal: nil)
    assert_instance_of Nabu::KyotoKanripoCrosswalk, producer
  end

  private

  # An adapter whose repo_url resolves to local git tmpdirs (Perseus test
  # pattern), keeping fetch entirely off the network.
  def ud_pointing_at(upstreams)
    adapter = Nabu::Adapters::UniversalDependencies.new
    adapter.define_singleton_method(:repo_url) { |slug| upstreams[slug] }
    adapter
  end

  # One seeded upstream repo per treebank at <root>/upstream-<slug>, in
  # TREEBANKS order. The ~90 git calls per set are paid once per class: the
  # repos are built into a class template and copied per test
  # (ClassTemplateFiles).
  def seed_upstreams(root)
    slugs = Nabu::Adapters::UniversalDependencies::TREEBANKS.keys
    class_template_files(:upstreams, into: root) do |template|
      slugs.each { |slug| make_git_repo(File.join(template, "upstream-#{slug}"), slug) }
    end
    slugs.to_h { |slug| [slug, File.join(root, "upstream-#{slug}")] }
  end

  def make_git_repo(dir, seed)
    FileUtils.mkdir_p(dir)
    git(dir, "init", "-q")
    File.write(File.join(dir, "#{seed}.txt"), "#{seed}\n")
    git(dir, "add", ".")
    git(dir, "-c", "user.email=t@t", "-c", "user.name=t", "commit", "-q", "-m", seed)
  end

  # Minimal CoNLL-U body — discover only globs filenames, so shape suffices.
  def conllu_stub(slug)
    "# sent_id = #{slug}-1\n# text = x\n1\tx\tx\tX\t_\t_\t0\troot\t_\t_\n\n"
  end

  def git(dir, *)
    Nabu::Shell.run("git", "-C", dir, *).strip
  end
end
