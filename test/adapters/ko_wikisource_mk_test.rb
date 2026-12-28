# frozen_string_literal: true

require "test_helper"
require "json"

# The ko-wikisource-mk adapter: the Middle Korean hangul prints on Korean
# Wikisource (the Yongbi ŏch'ŏn'ga, the Sŏkpo sangjŏl vols. 20, 21 and 23,
# the Wŏrin sŏkpo vol. 25, the Hunmin chŏngŭm ŏnhae, the Naehun, the
# Kugŭppang ŏnhae) and the 1632 Tusi ŏnhae, by a curated census.
# Document = one work page or one Tusi volume; passages per canto, keyed
# line, paragraph or scan page, split into the print's layers.
class KoWikisourceMkTest < Minitest::Test
  include AdapterConformance

  FIXTURES = Nabu::TestSupport.fixtures("ko-wikisource-mk")
  PREFIX = "urn:nabu:ko-wikisource-mk:"
  DOC_URN = "#{PREFIX}yongbieocheonga".freeze

  def adapter = Nabu::Adapters::KoWikisourceMk.new(delay: 0)

  def conformance_adapter = adapter
  def conformance_workdir = FIXTURES
  def conformance_expected_source_id = "ko-wikisource-mk"

  def documents
    @documents ||= adapter.discover(FIXTURES).to_h { |ref| [ref.id.delete_prefix(PREFIX), adapter.parse(ref)] }
  end

  def document = documents.fetch("yongbieocheonga")

  def passage(slug, unit)
    urn = "#{PREFIX}#{slug}:#{unit}"
    documents.fetch(slug).find { |p| p.urn == urn } or flunk "no passage #{urn}"
  end

  def urns(slug) = documents.fetch(slug).map { |p| p.urn.delete_prefix("#{PREFIX}#{slug}:") }

  # --- manifest -------------------------------------------------------------

  def test_manifest_carries_the_dual_grant
    manifest = adapter.manifest
    assert_equal "ko-wikisource-mk", manifest.id
    assert_equal "attribution", manifest.license_class,
                 "PD texts + CC BY-SA 4.0 transcription layer → attribution"
    assert_match(/PD/, manifest.license)
    assert_match(/Attribution-Share Alike 4\.0/, manifest.license)
    assert_equal "ko-wikisource", manifest.parser_family
    assert_match(/Wikisource/, manifest.credit)
  end

  def test_the_read_is_declared_for_the_run_register
    declaration = Nabu::Adapters::KoWikisourceMk.fetch_declaration
    assert_operator declaration[:requests], :>=, 30, "~35 requests: work pages, the Tusi listing, 50-title batches"
    assert_equal Nabu::WikiFetch::DELAY, declaration[:delay]
  end

  # --- discover ---------------------------------------------------------------

  def test_discover_yields_the_censused_documents
    assert_equal %w[gugeupbang-eonhae-ha gugeupbang-eonhae-sang hunmin-jeongeum-eonhae naehun-1 naehun-seo
                    seokbo-sangjeol-20 seokbo-sangjeol-23 tusi-eonhae-1632-01 yongbieocheonga],
                 adapter.discover(FIXTURES).map { |ref| ref.id.delete_prefix(PREFIX) }.sort
  end

  def test_discovery_census_counts_the_rule_skips_and_the_one_stray
    skips = adapter.discovery_skips(FIXTURES)
    # The fixture dir's manifest.yml is the ONE counted stray (it pins that
    # the census actually counts); pages/*.json and the README are known.
    assert_equal 1, skips.unrecognized
    assert_includes skips.notes, "non-corpus file: manifest.yml"
    # Skipped by rule, each with its pinned specimen: four scan pages
    # without text (quality 0) and one Tusi volume of scans only.
    assert_equal 5, skips.skipped_by_rule
    assert_includes skips.notes, "scan page without text (quality 0): 페이지:석보상절 제23.pdf/4"
    assert_includes skips.notes, "scan page without text (quality 0): 페이지:내훈 01 (규장각, 1611).pdf/2"
    assert_includes skips.notes, "scans only, no keyed page: tusi-eonhae-1632-13"
    envelopes = Dir.glob("pages/*.json", base: FIXTURES).size
    assert_equal envelopes - 1, adapter.discover(FIXTURES).count, "every envelope but the scans-only volume"
  end

  # --- the Yongbi ŏch'ŏn'ga (cantos) ----------------------------------------

  def test_document_is_the_work_in_middle_korean
    assert_equal DOC_URN, document.urn
    assert_equal "okm", document.language, "ISO 639-3 Middle Korean — the shelf's claim"
    assert_equal "용비어천가(龍飛御天歌)", document.title
  end

  def test_passages_are_per_canto_per_layer
    mk = document.select { |p| p.language == "okm" }
    hanmun = document.select { |p| p.language == "lzh" }
    assert_equal 125, mk.size, "the MK layer is complete across all 125 cantos"
    assert_equal 34, hanmun.size,
                 "34 cantos carry hanmun CONTENT (2026-08-18 census; 32–34 have empty 한문 headings)"
    assert_equal document.size, mk.size + hanmun.size, "no third passage language"
  end

  def test_the_mk_passage_carries_the_archaic_hangul_verbatim_nfc
    passage = document.find { |p| p.urn == "#{DOC_URN}:2" }
    assert_equal "okm", passage.language
    assert passage.text.start_with?("불휘〮 기픈〮 남ᄀᆞᆫ〮"), passage.text
    assert_includes passage.text, "ᆞ", "U+119E arae-a survives NFC byte-identical"
    assert_includes passage.text, "〮", "방점 tone marks ride verbatim"
    assert passage.text.unicode_normalized?(:nfc)
    assert_equal 2, passage.annotations["canto"]
  end

  def test_the_modern_rendering_rides_as_annotation_never_as_text
    passage = document.find { |p| p.urn == "#{DOC_URN}:2" }
    assert passage.annotations["modern"].start_with?("뿌리 깊은 나무는"),
           "the CC BY-SA modern rendering is carried — as a translation annotation"
    document.each do |p|
      refute_equal "ko", p.language, "modern Korean never masquerades as passage text"
    end
  end

  def test_the_hanmun_passage_precedes_its_mk_sibling_in_page_order
    hanmun = document.find { |p| p.urn == "#{DOC_URN}:2:hanmun" }
    mk = document.find { |p| p.urn == "#{DOC_URN}:2" }
    assert_equal "lzh", hanmun.language
    assert_equal "根深之木 風亦不扤 有灼其華 有蕡其實\n源遠之水 旱亦不竭 流斯爲川 于海必達", hanmun.text
    assert_equal "근심지목 풍역불올 유작기화 유분기실\n원원지수 한역불갈 유사위천 우해필달",
                 hanmun.annotations["reading"], "the wiki's reading gloss rides the hanmun passage"
    assert hanmun.sequence < mk.sequence, "page order: 한문 then 중세국어"
  end

  def test_a_bare_canto_mints_only_its_mk_passage
    assert(document.find { |p| p.urn == "#{DOC_URN}:113" })
    assert_nil(document.find { |p| p.urn == "#{DOC_URN}:113:hanmun" })
    passage = document.find { |p| p.urn == "#{DOC_URN}:113" }
    assert_nil passage.annotations["modern"]
  end

  def test_canto_47_plain_hanmun_carries_no_reading_annotation
    passage = document.find { |p| p.urn == "#{DOC_URN}:47:hanmun" }
    assert_includes passage.text, "大箭一發"
    assert_nil passage.annotations["reading"]
  end

  def test_document_metadata_carries_the_structured_date_for_the_timeline
    assert_equal({ "not_before" => 1447, "not_after" => 1447, "raw" => "1447" },
                 document.metadata["date"],
                 "머리말 연도 = 1447 through the MetadataDates :structured shape")
  end

  # --- the Sŏkpo sangjŏl, vol. 20 (keyed lines) -------------------------------

  def test_the_seokbo_sangjeol_keyed_lines_mint_known_urns
    assert_equal %w[1 2 3 4 4:note 5 5:note 6 7 7:note 8:note 9], urns("seokbo-sangjeol-20")
    assert_equal "석보상절 권20", documents.fetch("seokbo-sangjeol-20").title
  end

  # A known line, fixed from an edition: the Lotus Sutra's 藥王菩薩本事品
  # in Kumārajīva's Chinese (Taishō 262, ch. 23: "善男子！我以佛法囑累於汝，
  # 及諸菩薩大弟子，并阿耨多羅三藐三菩提法"), as the 1447 print renders it.
  # The hanja run is the passage text, bare — a reader finds
  # 阿耨多羅三藐三菩提 — and the keyed form, each hanja with its small-type
  # reading, rides "reading".
  def test_a_known_line_of_the_seokbo_sangjeol_reads_its_hanja_bare
    line = passage("seokbo-sangjeol-20", 5)
    assert_includes line.text, "喜見菩薩ᄃᆞ려〮 니ᄅᆞ샤〮ᄃᆡ〮 善男子아〮 내〮 佛法으〮로〮 너와〮 諸菩薩 大弟子ᄋᆡ〮그ᅌᅦ " \
                               "付屬호〮ᄃᆡ〮 阿耨多羅三藐三菩提法 조쳐〮 ᄒᆞ며〮"
    assert_includes line.annotations["reading"],
                    "阿ᅙᅡᆼ耨녹〮多당羅랑三삼藐막〮三삼菩뽕提똉法법〮 조쳐〮", "the keyed form, readings and tone dots in"
    assert_equal "okm", line.language
    assert_equal 5, line.annotations["line"]
  end

  def test_the_volume_opens_on_the_entrusting_of_the_dharma
    line = passage("seokbo-sangjeol-20", 2)
    assert line.text.start_with?("당羅三藐三菩提法을〮 닷가〮 니겨〮 오ᄂᆞᆯ〮 너희ᄃᆞᆯ〮ᄒᆡ〮그ᅌᅦ 付囑ᄒᆞ〮노니〮"), line.text
    assert line.annotations["reading"].start_with?("당羅랑三삼藐막〮三삼菩뽕提똉法법〮을〮"),
           "the reading of the hanja ending the line before (多 당) is kept where upstream breaks it"
  end

  def test_the_volume_colophon_is_its_own_line
    colophon = passage("seokbo-sangjeol-20", 9)
    assert_equal "釋譜詳節第二十", colophon.text
    assert_equal "釋셕〮譜봉〯詳쌰ᇰ節져ᇙ〮第똉〮二ᅀᅵᆼ〮十씹〮", colophon.annotations["reading"]
  end

  # Regression with the real bytes: an Old Hangul jamo sequence with its
  # tone dots passes through as keyed — "ᄉᆞᆯ〯ᄫᆞ〮샤ᄃᆡ〮" (line 6): s +
  # arae-a + l, the rising dot U+302F, ㅸ (U+112B) + arae-a, the single
  # dot U+302E, a modern syllable, t + arae-a-i (U+11A1), U+302E.
  def test_old_hangul_jamo_and_tone_dots_survive_byte_for_byte
    raw = JSON.parse(File.read(File.join(FIXTURES, "pages", "seokbo-sangjeol-20.json")))["wikitext"]
    word = "ᄉᆞᆯ〯ᄫᆞ〮샤ᄃᆡ〮"
    assert_equal "e1 84 89 e1 86 9e e1 86 af e3 80 af e1 84 ab e1 86 9e e3 80 ae ec 83 a4 e1 84 83 e1 86 a1 " \
                 "e3 80 ae", word.unpack1("H*").scan(/../).join(" "), "the specimen's own bytes"
    assert_includes raw, word, "upstream keys the word so"
    line = passage("seokbo-sangjeol-20", 6)
    assert_includes line.text, word, "stored byte for byte: NFC leaves the jamo and the dots as keyed"
    assert_equal word.unpack1("H*"), line.text[line.text.index(word), word.length].unpack1("H*")
    documents.fetch("seokbo-sangjeol-20").each { |p| assert p.text.unicode_normalized?(:nfc), p.urn }
  end

  def test_the_interlinear_commentary_is_kept_apart_from_the_main_text
    main = passage("seokbo-sangjeol-20", 4)
    note = passage("seokbo-sangjeol-20", "4:note")
    assert note.text.start_with?("녀〮나ᄆᆞᆫ〮 深妙ᄒᆞᆫ 法은〮 權敎 漸敎ᄅᆞᆯ〮"), note.text
    refute_includes main.text, "權敎", "the 【…】 commentary never mixes into the main text"
    refute_includes main.text, "【"
    assert_equal "okm", note.language
  end

  def test_a_commentary_running_across_a_line_end_stays_commentary
    assert_equal "잇〮ᄀᆞ자〮ᅌᆞᆫ〮 妙", passage("seokbo-sangjeol-20", "7:note").text
    assert_equal "音菩薩品이〮라〮", passage("seokbo-sangjeol-20", "8:note").text
  end

  # --- scan pages (the Sŏkpo sangjŏl vol. 23, the Hunmin chŏngŭm ŏnhae) ------

  def test_the_large_type_is_the_main_text_and_the_small_type_the_commentary
    title = passage("seokbo-sangjeol-23", 3)
    assert_equal "釋譜詳節 第卄三", title.text, "the volume's head title, as printed"
    assert_equal "釋셕〮譜봉〯詳쌰ᇰ節져ᇙ〮 第똉〮卄ᅀᅵᆸ〮三삼", title.annotations["reading"]
    assert_equal 3, title.annotations["page"]
    assert_equal "석보상절 제23.pdf", title.annotations["scan"]
    assert_equal %w[3 7 7:note], urns("seokbo-sangjeol-23"), "pages 4–6 are without text: nothing minted"
    assert_equal "檀딴ᄋᆞᆫ〮 布봉〮施싱오〮 越ᅌᅯᇙ은〮 걷〯낼〯씨〮니〮 貧빈窮꾸ᇰ海ᄒᆡᆼ〯ᄅᆞᆯ〮 걷〯낼〯씨〮라〮",
                 passage("seokbo-sangjeol-23", "7:note").text, "readings keyed inline (no template) stay as keyed"
    assert_includes passage("seokbo-sangjeol-23", 7).text, "信心檀越이 金銀七寶",
                    "the main text runs on around the commentary, never glued"
  end

  def test_the_hunmin_jeongeum_eonhae_splits_its_text_from_its_glosses
    main = passage("hunmin-jeongeum-eonhae", 3)
    assert_includes main.text, "나랏〮말〯ᄊᆞ미〮", "the famous opening, in large type"
    assert main.text.start_with?("世宗御製訓民正音\n國之語音이〮"), main.text
    assert main.annotations["reading"].start_with?("世솅〮宗조ᇰ御ᅌᅥᆼ〮製졩〮訓훈〮民민正져ᇰ〮音ᅙᅳᆷ")
    note = passage("hunmin-jeongeum-eonhae", "3:note")
    assert note.text.start_with?("製졩〮ᄂᆞᆫ〮글〮지ᅀᅳᆯ〮씨〮니〮"), note.text
    refute_includes main.text, "글〮지ᅀᅳᆯ〮씨〮니〮"
  end

  # --- the Naehun (kugyŏl lines, sections, a leaf keyed on the work page) ----

  def test_the_naehun_chinese_with_kugyeol_is_apart_from_the_vernacular
    hanmun = passage("naehun-1", "45:hanmun")
    assert_equal "lzh", hanmun.language
    assert hanmun.text.start_with?("孝親章 第二\n文王之爲世子애 朝於王季ᄒᆞ샤ᄃᆡ"), hanmun.text
    main = passage("naehun-1", 45)
    assert main.text.start_with?("즐교ᄆᆞᆯ 즐겨 ᄆᆞᆯᄀᆞ며"), main.text
    refute_includes main.text, "文王"
  end

  def test_a_leaf_of_two_sections_is_one_unit_and_the_sections_cut_the_page
    assert_equal %w[11:hanmun 45:hanmun 45], urns("naehun-1")
    # The preface takes only the contents section of page 11.
    assert_equal "四卷\n敦睦章 第六\n廉儉章 第七\n內訓 目錄", passage("naehun-seo", "11:hanmun").text
  end

  def test_a_leaf_the_scans_lack_is_keyed_on_the_work_page
    keyed = passage("naehun-seo", "k1")
    assert keyed.text.start_with?("ᄀᆞᄅᆞ치샤ᄆᆞᆯ 보디 몯ᄒᆞ고"), keyed.text
    assert_equal true, keyed.annotations["keyed_on_work_page"]
    assert_equal "영인본 누락 부분 다른 판본 참고하여 보충함.", keyed.annotations["editorial"],
                 "the wiki editors' note rides apart, never in the text"
    refute_includes keyed.text, "영인본"
    assert_equal %w[k1 9 11:hanmun 11:note], urns("naehun-seo"), "page 2 is without text"
    assert_equal "ᅘᆡᆨ [sic ᅘᅡᆨ]", passage("naehun-seo", 9).annotations["sic"]
  end

  # --- the Kugŭppang ŏnhae (paragraphs) ----------------------------------------

  def test_the_kugeuppang_prescription_and_its_rendering
    assert_equal "卒中風第一", passage("gugeupbang-eonhae-sang", "1:hanmun").text, "the chapter heading"
    hanmun = passage("gugeupbang-eonhae-sang", "2:hanmun")
    assert hanmun.text.start_with?("直指方治卒中法 圓白天南星濕紙裹煨南木香"), hanmun.text
    main = passage("gugeupbang-eonhae-sang", 2)
    assert main.text.start_with?("直띡〮指ᄌᆞᆼ〯方바ᇰ믄득〮 中듀ᇰ風보ᇰᄒᆞ니〮 고티〮ᄂᆞᆫ〮 法법〮은"), main.text
    assert_includes main.annotations["sic"], "법〮 [sic 빔〮]", "the keyer's reading kept, the print's form noted"
    assert_nil hanmun.annotations["sic"], "the sic forms ride the passage they concern"
  end

  def test_the_second_volume_sets_its_rendering_on_its_own_line
    main = passage("gugeupbang-eonhae-ha", 2)
    assert main.text.start_with?("사리 ᄲᅧ〮에마자〮"), main.text
    assert passage("gugeupbang-eonhae-ha", "2:hanmun").text.start_with?("聖惠方夫箭中於骨")
  end

  # --- the Tusi ŏnhae of 1632 ---------------------------------------------------

  def test_the_tusi_eonhae_splits_verse_gloss_and_rendering
    document = documents.fetch("tusi-eonhae-1632-01")
    assert_equal "ko", document.language, "1632: Early Modern Korean, never Middle Korean by default"
    assert_equal "두시언해 중간본 권1", document.title
    verse = passage("tusi-eonhae-1632-01", "9:hanmun")
    assert verse.text.start_with?("況我墮胡塵 及歸盡華髮\n經年至茅屋 妻子衣百結"), verse.text
    gloss = passage("tusi-eonhae-1632-01", "9:note")
    assert gloss.text.start_with?("墮胡塵ᄋᆞᆫ 卽 甫ㅣ 陷賊中ㅣ라"), gloss.text
    rendering = passage("tusi-eonhae-1632-01", 9)
    assert_includes rendering.text, "ᄒᆞᄆᆞᆯ며 내 胡塵에 ᄲᅡ뎟다니 도라오매 미천 머리 다 셰도다"
    refute_includes rendering.text, "○"
  end

  def test_a_tusi_block_across_the_page_break_stays_the_rendering
    assert passage("tusi-eonhae-1632-01", 10).text.start_with?("고ᄇᆡ ᄃᆞᆯ히 올마 잇ᄂᆞ니\n"),
           "page 10 opens inside the block page 9 left open, after its ○"
  end

  # --- dates --------------------------------------------------------------------

  def test_each_work_is_dated_from_its_own_date
    composition = lambda do |slug|
      date = documents.fetch(slug).metadata["date"]
      [date["not_before"], date["not_after"], date["class"]]
    end
    assert_equal [1447, 1447, "composition"], composition.call("seokbo-sangjeol-20")
    assert_equal [1446, 1459, "composition"], composition.call("hunmin-jeongeum-eonhae")
    assert_equal [1475, 1475, "composition"], composition.call("naehun-1")
    assert_equal [1466, 1466, "composition"], composition.call("gugeupbang-eonhae-sang")
    assert_equal [1632, 1632, nil], composition.call("tusi-eonhae-1632-01"),
                 "the Index's own year: no class, so the date band stages it ko:emod"
    assert_match(/1611/, documents.fetch("naehun-1").metadata["witness"])
  end

  # --- fetch (WebMock — no network in tests, ever) ----------------------------

  API_URL = "https://ko.wikisource.org/w/api.php"
  WORKS = Nabu::Adapters::KoWikisourceMkWorks

  def page_json(title, revid, wikitext)
    { "pageid" => revid, "ns" => title.start_with?("페이지:") ? 250 : 0, "title" => title,
      "revisions" => [{ "revid" => revid, "timestamp" => "2026-12-28T00:00:00Z",
                        "slots" => { "main" => { "*" => wikitext } } }] }
  end

  # A miniature wiki: every work page; the scan-page works name pages 1–2
  # of their Index, of which page 2 was never created; Tusi vol. 1 holds
  # one scan page.
  def wiki_wikitext(title)
    work = WORKS::WORKS.find { |w| w.title == title }
    return "{{머리말|제목=x}}\n<pages index=\"#{work.slug}.pdf\" from=1 to=2 />" if work&.grain == :pages
    return "== 제1장 ==\n{{옛한글 인라인|海東 六龍이〮}}\n" if work&.grain == :cantos

    "keyed text of #{title}"
  end

  def stub_wiki
    seen = []
    stub_request(:get, /#{Regexp.escape(API_URL)}/).to_return do |request|
      query = URI.decode_www_form(URI(request.uri.to_s).query).to_h
      seen << query
      body = if query["list"] == "allpages"
               { "query" => { "allpages" => [{ "title" => "페이지:#{format(WORKS::TUSI_INDEX, 1)}/5" }] } }
             else
               titles = query.fetch("titles").split("|")
               pages = titles.each_with_index.to_h do |title, i|
                 if title.end_with?(".pdf/2")
                   ["-#{i}", { "ns" => 250, "title" => title, "missing" => "" }]
                 else
                   text = title.start_with?("페이지:") ? "page text" : wiki_wikitext(title)
                   [i.to_s, page_json(title, 1000 + i, text)]
                 end
               end
               { "query" => { "pages" => pages } }
             end
      { status: 200, body: JSON.generate(body), headers: { "Content-Type" => "application/json" } }
    end
    seen
  end

  def test_fetch_writes_work_pages_scan_pages_and_the_tusi_volumes
    seen = stub_wiki
    Dir.mktmpdir do |workdir|
      report = adapter.fetch(workdir)
      assert_instance_of Nabu::FetchReport, report
      assert_match(/\A\h{64}\z/, report.sha)
      yongbi = JSON.parse(File.read(File.join(workdir, "pages", "yongbieocheonga.json")))
      assert_equal "용비어천가", yongbi["title"]
      assert_includes yongbi["wikitext"], "옛한글 인라인"
      naehun = JSON.parse(File.read(File.join(workdir, "pages", "naehun-1.json")))
      assert_equal(["페이지:naehun-1.pdf/1"], naehun["transcluded"].map { |page| page["title"] })
      assert_equal ["페이지:naehun-1.pdf/2"], naehun["absent"], "named by the tag, never created upstream"
      tusi = JSON.parse(File.read(File.join(workdir, "pages", "tusi-eonhae-1632-01.json")))
      assert_equal(["페이지:언역 분류두공부시 (001).pdf/5"], tusi["transcluded"].map { |page| page["title"] })
      empty = JSON.parse(File.read(File.join(workdir, "pages", "tusi-eonhae-1632-24.json")))
      assert_empty empty["transcluded"], "a volume of scans only is written empty — skipped by rule at discovery"
      state = JSON.parse(File.read(File.join(workdir, Nabu::Adapters::KoWikisourceMk::STATE_FILE)))
      assert_equal report.sha, state["sha256"]
      assert_operator seen.size, :<=, Nabu::Adapters::KoWikisourceMk.fetch_declaration[:requests]
      assert(seen.all? { |query| query.fetch("titles", "").split("|").size <= 50 }, "50 titles a request at most")
      skips = adapter.discovery_skips(workdir)
      assert_includes skips.notes, "scan page never created upstream: 페이지:naehun-1.pdf/2"
      assert_includes skips.notes, "scans only, no keyed page: tusi-eonhae-1632-24"
    end
  end

  def test_fetch_raises_when_a_curated_title_is_missing_upstream
    stub_request(:get, /#{Regexp.escape(API_URL)}/)
      .to_return(status: 200, body: JSON.generate({ "query" => { "pages" => {} } }),
                 headers: { "Content-Type" => "application/json" })
    Dir.mktmpdir do |workdir|
      error = assert_raises(Nabu::FetchError) { adapter.fetch(workdir) }
      assert_match(/용비어천가/, error.message)
    end
  end
end
